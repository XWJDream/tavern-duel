extends Node
## Affine RGB transparency: destination = accumulated_C + RGB_T * background.
## C is the production scene, with actual blend_mul for colored source shaders.
## This node mirrors ONLY render geometry into a white transmission framebuffer.
## No scripts, input, audio, animations or game rules are duplicated.
## Call sync() after ALL production scene animation/particle updates each frame.
## Mobile renders independent bounded C/T mirrors; the original color target
## is disabled. Light nodes in C only carry the matched transport scale.

const COMPOSITE = preload("res://shaders/native_combat_transmission_composite.gdshader")
const ColorDomain = preload("res://scripts/legacy_color_domain.gd")
static var _shared_shader_cache: Dictionary = {}
var radiance_mode := false
var radiance_capture: Node
var _source_update_mode := SubViewport.UPDATE_ALWAYS
var _environment: Environment
var _environment_source: Environment
var _fallback_environment: Environment
var _environment_properties: Array = []
var _environment_values: Dictionary = {}
var _light_nodes: Array = []
var _light_mirrors: Dictionary = {}
var _implicit_black_material: StandardMaterial3D
var source_view: SubViewport
var source_root: Node
var transmission_view: SubViewport
var camera: Camera3D
var geometry_root: Node3D
var mirrors: Dictionary = {}
var material_cache: Dictionary = {}
var shader_cache: Dictionary = {}
var shader_uniform_cache: Dictionary = {}
var warnings: Array[String] = []
var frame_number := 0
var perf_measure_enabled := false
var perf_samples: Array=[]
var _material_seen: Dictionary = {}
var _uniform_values: Dictionary = {}
var base_storage_cache_enabled := true
var _base_property_records: Dictionary = {}
var _base_source_values: Dictionary = {}
var _geometry_nodes:Array=[]
var _geometry_dirty:=true
var _geometry_source_id:=0
var _watched_tree:SceneTree

func _mark_geometry_dirty():
	_geometry_dirty=true

func _enter_tree() -> void:
	if radiance_mode and not RenderingServer.frame_pre_draw.is_connected(_sync_label_transport):RenderingServer.frame_pre_draw.connect(_sync_label_transport)

func setup(view: SubViewport, scene_root: Node = null) -> void:
	if is_instance_valid(radiance_capture) and source_view!=view:
		if is_instance_valid(source_view):source_view.render_target_update_mode=_source_update_mode
		_source_update_mode=view.render_target_update_mode
		view.render_target_update_mode=SubViewport.UPDATE_DISABLED
	source_view=view
	source_root=scene_root if scene_root!=null else view
	if is_instance_valid(transmission_view):
		if is_instance_valid(radiance_capture):radiance_capture.setup(view,source_root)
		return
	name="NativeCombatRGBTransmission"
	transmission_view=SubViewport.new()
	if ColorDomain.enabled():ColorDomain.configure_capture(transmission_view)
	else:ColorDomain.configure(transmission_view)
	transmission_view.name="BoundedRadianceTarget" if radiance_mode else "RGBTransmissionTarget"
	transmission_view.own_world_3d=true
	transmission_view.transparent_bg=false
	transmission_view.render_target_update_mode=SubViewport.UPDATE_WHEN_VISIBLE if radiance_mode else SubViewport.UPDATE_ALWAYS
	transmission_view.render_target_clear_mode=SubViewport.CLEAR_MODE_ALWAYS
	add_child(transmission_view)
	var world:=WorldEnvironment.new()
	world.environment=Environment.new()
	world.environment.background_mode=Environment.BG_COLOR
	world.environment.background_color=Color.WHITE
	world.environment.tonemap_mode=Environment.TONE_MAPPER_LINEAR
	_environment=world.environment
	if ColorDomain.enabled():ColorDomain.configure_capture_environment(_environment,Color.BLACK if radiance_mode else Color.WHITE)
	transmission_view.add_child(world)
	geometry_root=Node3D.new()
	transmission_view.add_child(geometry_root)
	camera=Camera3D.new()
	transmission_view.add_child(camera)
	camera.current=true
	if radiance_mode and not RenderingServer.frame_pre_draw.is_connected(_sync_label_transport):RenderingServer.frame_pre_draw.connect(_sync_label_transport)
	if ColorDomain.enabled() and not radiance_mode:
		# Keep production nodes/materials as the animation source. Render C only
		# once, using independent bounded mirrors, alongside the existing T pass.
		radiance_capture=get_script().new()
		radiance_capture.radiance_mode=true
		add_child(radiance_capture)
		radiance_capture.setup(source_view,source_root)
		_source_update_mode=source_view.render_target_update_mode
		source_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
	sync()

func get_texture() -> ViewportTexture:
	return transmission_view.get_texture()

func get_color_texture() -> ViewportTexture:
	return radiance_capture.get_texture() if is_instance_valid(radiance_capture) else source_view.get_texture()

func make_composite_material() -> ShaderMaterial:
	var material:=ShaderMaterial.new()
	material.shader=COMPOSITE
	material.set_shader_parameter("transmission_texture",get_texture())
	material.set_shader_parameter("bounded_color_texture",get_color_texture())
	material.set_shader_parameter("legacy_bounded_world",ColorDomain.enabled())
	return material

func sync() -> void:
	if not is_instance_valid(source_view) or not is_instance_valid(source_root):return
	if is_instance_valid(radiance_capture) and source_view.render_target_update_mode!=SubViewport.UPDATE_DISABLED:
		_source_update_mode=source_view.render_target_update_mode
		source_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
	var perf_started: int=Time.get_ticks_usec() if perf_measure_enabled else 0
	frame_number+=1
	_material_seen.clear()
	for property in ["size","msaa_3d","screen_space_aa","use_debanding","scaling_3d_mode","scaling_3d_scale"]:
		transmission_view.set(property,source_view.get(property))
	var original_camera:=source_view.get_camera_3d()
	camera.current=original_camera!=null
	if original_camera!=null:
		for property in ["projection","keep_aspect","fov","size","frustum_offset","near","far","h_offset","v_offset","cull_mask"]:
			camera.set(property,original_camera.get(property))
		camera.global_transform=original_camera.global_transform
		if radiance_mode:camera.attributes=original_camera.attributes
	var seen: Dictionary={}
	if is_inside_tree() and _watched_tree==null:
		_watched_tree=get_tree();_watched_tree.tree_changed.connect(_mark_geometry_dirty)
	if _geometry_dirty or _geometry_source_id!=source_root.get_instance_id() or not is_inside_tree():
		_geometry_nodes.clear();_light_nodes.clear();_collect_geometry(source_root)
		_geometry_source_id=source_root.get_instance_id();_geometry_dirty=false
	for source in _geometry_nodes:
		if is_instance_valid(source):_sync_geometry(source,seen)
	if radiance_mode:
		_sync_radiance_environment(original_camera)
		_sync_lights()
	for key in mirrors.keys():
		if not seen.has(key):
			mirrors[key].queue_free()
			mirrors.erase(key)
	for key in material_cache.keys():
		if not _material_seen.has(key):
			material_cache.erase(key);_uniform_values.erase(key);_invalidate_base_properties(key)
	if is_instance_valid(radiance_capture):radiance_capture.sync()

	if perf_measure_enabled:
		perf_samples.append({"frame":Engine.get_process_frames(),"sync":frame_number,"usec":Time.get_ticks_usec()-perf_started,"geometry":mirrors.size(),"materials":material_cache.size(),"shader_records":_source_shader_records.size(),"viewport_size":transmission_view.size})
		if perf_samples.size()>120:perf_samples.pop_front()

func _collect_geometry(node: Node) -> void:
	# Nested viewports are independent glyph/card RTTs, not geometry in this world.
	if node is SubViewport and node!=source_root:return
	if node is MeshInstance3D or node is MultiMeshInstance3D or node is Label3D:
		_geometry_nodes.append(node)
	elif node is Light3D and radiance_mode:
		_light_nodes.append(node)
	elif node is GeometryInstance3D:
		_warn_once("Unsupported transmission geometry: "+node.get_class()+" "+str(node.get_path()))
	for child in node.get_children():_collect_geometry(child)

func _sync_geometry(source: GeometryInstance3D, seen: Dictionary) -> void:
	var key:=source.get_instance_id()
	seen[key]=true
	var target: GeometryInstance3D=mirrors.get(key)
	if target==null:
		if source is MeshInstance3D:target=MeshInstance3D.new()
		elif source is MultiMeshInstance3D:target=MultiMeshInstance3D.new()
		else:target=Label3D.new()
		target.name="Transmission_"+str(key)
		geometry_root.add_child(target)
		mirrors[key]=target
	# Hidden geometry cannot contribute; resync all values when it becomes visible.
	if not source.is_visible_in_tree():
		target.visible=false
		return
	target.global_transform=source.global_transform
	target.visible=source.is_visible_in_tree()
	target.layers=source.layers
	target.sorting_offset=source.sorting_offset
	target.sorting_use_aabb_center=source.sorting_use_aabb_center
	target.custom_aabb=source.custom_aabb
	target.extra_cull_margin=source.extra_cull_margin
	target.transparency=source.transparency
	target.visibility_range_begin=source.visibility_range_begin
	target.visibility_range_end=source.visibility_range_end
	target.visibility_range_begin_margin=source.visibility_range_begin_margin
	target.visibility_range_end_margin=source.visibility_range_end_margin
	target.visibility_range_fade_mode=source.visibility_range_fade_mode
	target.ignore_occlusion_culling=source.ignore_occlusion_culling
	target.cast_shadow=source.cast_shadow if radiance_mode else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if source is MeshInstance3D:
		target.mesh=source.mesh
		if source.mesh!=null:
			for surface in range(source.mesh.get_surface_count()):
				target.set_surface_override_material(surface,transmission_material(source.get_active_material(surface)))
			for blend in range(source.get_blend_shape_count()):target.set_blend_shape_value(blend,source.get_blend_shape_value(blend))
		if source.skin!=null:_warn_once("Skinned meshes require a mirrored Skeleton3D: "+str(source.get_path()))
	elif source is MultiMeshInstance3D:
		target.multimesh=source.multimesh
		target.material_override=transmission_material(source.material_override)
		if source.material_override==null and source.multimesh!=null and source.multimesh.mesh!=null:
			_warn_once("MultiMesh without material_override requires per-surface variants: "+str(source.get_path()))
	else:
		# Compatibility Label3D fallback. Native migrated glyphs are MeshInstance3D.
		for pname in _label_property_names(source):
			target.set(pname,source.get(pname))
		var tint: Color=source.modulate
		var outline: Color=source.outline_modulate
		target.modulate=tint if radiance_mode else Color(0,0,0,tint.a)
		target.outline_modulate=outline if radiance_mode else Color(0,0,0,outline.a)
		if not radiance_mode:target.shaded=false
	target.material_overlay=transmission_material(source.material_overlay) if source.material_overlay!=null else null

func transmission_material(source: Material) -> Material:
	if source==null:
		# Godot's implicit material is opaque, thus T=0 with the same geometry/depth.
		if _implicit_black_material==null:
			_implicit_black_material=StandardMaterial3D.new()
			if not radiance_mode:
				_implicit_black_material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
				_implicit_black_material.albedo_color=Color.BLACK
		return _implicit_black_material
	var key:=source.get_instance_id()
	if _material_seen.has(key) and material_cache.has(key):return material_cache[key]
	_material_seen[key]=true
	var target: Material=material_cache.get(key)
	if target==null:
		# ShaderMaterial's shallow duplicate can share parameter storage while the
		# render backend compiles/replaces the shader. Never mutate that path:
		# source materials belong to the visible C scene and its animation system.
		target=ShaderMaterial.new() if source is ShaderMaterial else source.duplicate(false)
		material_cache[key]=target
	if source is ShaderMaterial:
		if source.shader==null:return target
		var record: Dictionary=_source_shader_record(source.shader)
		if target.shader!=record.variant:
			target.shader=record.variant;_uniform_values.erase(key)
		if not _uniform_values.has(key):_uniform_values[key]={}
		var previous:Dictionary=_uniform_values[key]
		for parameter in record.uniforms:
			# Null removes an override; skipping it would retain a stale animated
			# value when the production material resets to the shader default.
			var value=source.get_shader_parameter(parameter)
			if not previous.has(parameter) or previous[parameter]!=value:
				target.set_shader_parameter(parameter,value)
				previous[parameter]=value.duplicate(true) if value is Array or value is Dictionary else value
	elif source is BaseMaterial3D:
		# Preserve texture/vertex alpha, alpha scissor/hash, depth and culling.
		if base_storage_cache_enabled and source.get_script()==null and target.get_script()==null:
			var names:=_base_storage_names(source)
			if not _base_source_values.has(key):_base_source_values[key]={}
			var previous: Dictionary=_base_source_values[key]
			for property in names:
				var value=source.get(property)
				if not previous.has(property) or previous[property]!=value:
					target.set(property,value)
					# Cache the SOURCE value, before transmission-only overrides below.
					previous[property]=value.duplicate(true) if value is Array or value is Dictionary else value
		else:
			# Script properties can have side effects or dynamic storage semantics.
			_invalidate_base_properties(key)
			for property in source.get_property_list():
				if (int(property.usage)&PROPERTY_USAGE_STORAGE)!=0 and property.name not in ["next_pass","resource_path","resource_name","script"]:
					target.set(property.name,source.get(property.name))
		if radiance_mode:
			# Unshaded built-ins bypass lighting; lit built-ins receive doubled
			# light/ambient energy instead, preserving their BRDF and specular.
			target.albedo_color=_scaled_builtin_color(source.albedo_color) if source.shading_mode==BaseMaterial3D.SHADING_MODE_UNSHADED else source.albedo_color
			target.emission_energy_multiplier=source.emission_energy_multiplier*2.0
		else:
			target.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
			target.emission_enabled=false
		if not radiance_mode and source.blend_mode==BaseMaterial3D.BLEND_MODE_MUL:
			# MIX previously blackened the target even when the source color did
			# not change. Restoring MUL must restore its RGB independently.
			target.albedo_color=_scaled_builtin_color(source.albedo_color) if ColorDomain.enabled() else source.albedo_color
		elif not radiance_mode:
			var tint: Color=source.albedo_color
			target.albedo_color=Color(0,0,0,tint.a)
	else:
		_warn_once("Unsupported transmission material: "+source.get_class())
	for meta_name in source.get_meta_list():target.set_meta(meta_name,source.get_meta(meta_name))
	target.render_priority=source.render_priority
	target.next_pass=transmission_material(source.next_pass) if source.next_pass!=null else null
	return target

# Cache only derived source-shader metadata. Animated uniforms are still copied
# on every sync. Resource.changed invalidates the record, including same-object edits.
var _source_shader_records: Dictionary = {}
func _invalidate_source_shader(id: int) -> void:
	var record: Dictionary=_source_shader_records.get(id,{})
	var source_shader=record.reference.get_ref() if record.has("reference") else null
	var invalidate: Callable=_invalidate_source_shader.bind(id)
	if is_instance_valid(source_shader) and source_shader.changed.is_connected(invalidate):source_shader.changed.disconnect(invalidate)
	_source_shader_records.erase(id)

func _invalidate_base_properties(id: int) -> void:
	var record: Dictionary=_base_property_records.get(id,{})
	var source=record.reference.get_ref() if record.has("reference") else null
	var callback:=_invalidate_base_properties.bind(id)
	if is_instance_valid(source) and source.property_list_changed.is_connected(callback):
		source.property_list_changed.disconnect(callback)
	_base_property_records.erase(id)
	_base_source_values.erase(id)

func _base_storage_names(source: BaseMaterial3D) -> Array:
	var id:=source.get_instance_id()
	if _base_property_records.has(id):
		if _base_property_records[id].reference.get_ref()==source:
			return _base_property_records[id].names
		_invalidate_base_properties(id)
	var names: Array=[]
	for property in source.get_property_list():
		if (int(property.usage)&PROPERTY_USAGE_STORAGE)!=0 and property.name not in ["next_pass","resource_path","resource_name","script"]:
			names.append(property.name)
	_base_property_records[id]={"reference":weakref(source),"names":names}
	var callback:=_invalidate_base_properties.bind(id)
	if not source.property_list_changed.is_connected(callback):
		source.property_list_changed.connect(callback)
	return names

func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_sync_label_transport):RenderingServer.frame_pre_draw.disconnect(_sync_label_transport)
	if is_instance_valid(radiance_capture) and is_instance_valid(source_view):source_view.render_target_update_mode=_source_update_mode
	_environment_source=null;_environment_properties.clear();_environment_values.clear()
	for id in _base_property_records.keys():_invalidate_base_properties(id)
	if is_instance_valid(_watched_tree) and _watched_tree.tree_changed.is_connected(_mark_geometry_dirty):_watched_tree.tree_changed.disconnect(_mark_geometry_dirty)
	_watched_tree=null;_geometry_nodes.clear();_geometry_dirty=true;_geometry_source_id=0
	for id in _label_property_records.keys():_invalidate_label_properties(id)
	for id in _source_shader_records.keys():_invalidate_source_shader(id)

func _source_shader_record(source_shader: Shader) -> Dictionary:
	var id: int=source_shader.get_instance_id()
	if _source_shader_records.has(id):
		if _source_shader_records[id].reference.get_ref()==source_shader:return _source_shader_records[id]
		_invalidate_source_shader(id)
	var code: String=source_shader.code
	if not shader_cache.has(code):
		var transformed_code: String=_transmission_shader(code)
		if not _shared_shader_cache.has(transformed_code):
			var variant:=Shader.new()
			variant.code=transformed_code
			_shared_shader_cache[transformed_code]=variant
		shader_cache[code]=_shared_shader_cache[transformed_code]
		shader_uniform_cache[code]=_source_uniform_names(source_shader)
	var record: Dictionary={"variant":shader_cache[code],"uniforms":shader_uniform_cache[code],"reference":weakref(source_shader)}
	# Bounded lookup cache, independent of original code-keyed asset cache.
	if _source_shader_records.size()>=256:
		for old_id in _source_shader_records.keys():_invalidate_source_shader(old_id)
	_source_shader_records[id]=record
	var invalidate: Callable=_invalidate_source_shader.bind(id)
	if not source_shader.changed.is_connected(invalidate):source_shader.changed.connect(invalidate)
	return record

# Cache only the enumerated names, not any label value. Property-list changes
# invalidate synchronously; fades, text, fonts and all values still copy every sync.
var _label_property_records: Dictionary={}
func _invalidate_label_properties(id: int) -> void:
	var record: Dictionary=_label_property_records.get(id,{})
	var label=record.reference.get_ref() if record.has("reference") else null
	var callback: Callable=_invalidate_label_properties.bind(id)
	if is_instance_valid(label) and label.property_list_changed.is_connected(callback):label.property_list_changed.disconnect(callback)
	_label_property_records.erase(id)

func _label_property_names(label: Label3D) -> Array:
	var id: int=label.get_instance_id()
	if _label_property_records.has(id):
		if _label_property_records[id].reference.get_ref()==label:return _label_property_records[id].names
		_invalidate_label_properties(id)
	var names:Array=[]
	for property in label.get_property_list():
		var pname: String=property.name
		if (int(property.usage)&PROPERTY_USAGE_STORAGE)!=0 and pname not in ["script","material_override","material_overlay","name","owner","transform","position","rotation","rotation_degrees","quaternion","basis","scale","visible"]:names.append(pname)
	if _label_property_records.size()>=64:
		for old_id in _label_property_records.keys():_invalidate_label_properties(old_id)
	_label_property_records[id]={"reference":weakref(label),"names":names}
	var callback: Callable=_invalidate_label_properties.bind(id)
	if not label.property_list_changed.is_connected(callback):label.property_list_changed.connect(callback)
	return names

func _source_uniform_names(shader: Shader) -> Array[String]:
	# On the first frame the renderer's reflected list may still be empty.
	# Source declarations are available synchronously, including texture/ST and
	# animated parameters. Reflection is supplementary, never the sole source.
	var names: Array[String]=[]
	var comments:=RegEx.new()
	comments.compile("(?s)/\\*.*?\\*/|//[^\\n]*")
	var code:=comments.sub(shader.code,"",true)
	var declarations:=RegEx.new()
	declarations.compile("\\buniform\\s+(?:(?:lowp|mediump|highp)\\s+)?[A-Za-z_][A-Za-z_0-9]*\\s+([A-Za-z_][A-Za-z_0-9]*)")
	for declaration in declarations.search_all(code):
		var uniform_name:=declaration.get_string(1)
		if not names.has(uniform_name):names.append(uniform_name)
	for parameter in shader.get_shader_uniform_list():
		var uniform_name: String=parameter.name
		if not names.has(uniform_name):names.append(uniform_name)
	return names

func _transmission_shader(code: String) -> String:
	if radiance_mode:
		if code.contains("unshaded"):return ColorDomain.capture_shader_code(code)
		return ColorDomain.append_fragment(code,"EMISSION *= 2.0;")
	# T propagates through exactly the same fixed-function destination blend:
	# mix/premul: T*(1-alpha), additive/subtractive: T, opaque: 0, multiply: T*RGB.
	# Preserve ALL source calculations, vertex displacement, alpha and discard.
	# In particular, do not introduce ALPHA into an opaque source shader.
	var mode_at:=code.find("render_mode")
	var mode_end:=code.find(";",mode_at)
	var modes:=code.substr(mode_at,mode_end-mode_at) if mode_at>=0 else ""
	if not modes.contains("unshaded"):
		if mode_at>=0:code=code.insert(mode_at+"render_mode".length()," unshaded,")
		else:code=code.replace("shader_type spatial;","shader_type spatial;\nrender_mode unshaded;")
	if modes.contains("blend_mul"):return ColorDomain.capture_shader_code(code)
	var fragment_at:=code.find("void fragment()")
	if fragment_at<0:
		_warn_once("Source shader has no recognized fragment entry point")
		return code
	var open_at:=code.find("{",fragment_at)
	var depth:=1
	var close_at:=open_at+1
	while close_at<code.length() and depth>0:
		if code[close_at]=="{":depth+=1
		elif code[close_at]=="}":depth-=1
		close_at+=1
	if depth!=0:
		_warn_once("Could not locate source fragment closing brace")
		return code
	return code.insert(close_at-1,"\n // Transmission pass: remove only the source radiance term.\n ALBEDO=vec3(0.0); EMISSION=vec3(0.0);\n")

func _scaled_builtin_color(value: Color) -> Color:
	var linear:=value.srgb_to_linear()
	return Color(linear.r*2.0,linear.g*2.0,linear.b*2.0,value.a).linear_to_srgb()

func _sync_label_transport() -> void:
	# Label3D packs modulate/outline colors into its vertex buffer. Values >1
	# cannot transport a scale there. Each mirror owns its generated surface
	# materials, so apply the scale through their floating-point albedo uniform,
	# after deferred glyph mesh rebuilding and before the draw, instead.
	for source in _geometry_nodes:
		if not is_instance_valid(source) or not source is Label3D or source.shaded:continue
		var target:Label3D=mirrors.get(source.get_instance_id())
		if not is_instance_valid(target) or not target.visible:continue
		var mesh:RID=target.get_base()
		if not mesh.is_valid():continue
		for surface in RenderingServer.mesh_get_surface_count(mesh):
			var material:RID=RenderingServer.mesh_surface_get_material(mesh,surface)
			if material.is_valid():RenderingServer.material_set_param(material,"albedo",_scaled_builtin_color(Color.WHITE))

func _sync_radiance_environment(source_camera: Camera3D) -> void:
	var source:Environment=source_camera.environment if source_camera!=null else null
	if source==null:source=source_view.find_world_3d().environment
	if source==null:
		if _fallback_environment==null:
			_fallback_environment=Environment.new()
			_fallback_environment.background_mode=Environment.BG_COLOR
			_fallback_environment.background_color=Color(0,0,0,0)
		source=_fallback_environment
	if source!=_environment_source:
		_environment_source=source;_environment_properties.clear();_environment_values.clear()
		if source!=null:
			for property in source.get_property_list():
				if (int(property.usage)&PROPERTY_USAGE_STORAGE)!=0 and property.name not in ["resource_path","resource_name","script"]:_environment_properties.append(property.name)
	if source==null:return
	# Environment's native setters do not emit Resource.changed. Compare source
	# storage values, just like the material cache; never cache scaled overrides.
	var changed:=false
	for property in _environment_properties:
		var value=source.get(property)
		if not _environment_values.has(property) or _environment_values[property]!=value:
			_environment.set(property,value);_environment_values[property]=value;changed=true
	if not changed:return
	ColorDomain.configure_capture_environment(_environment,source.background_color.srgb_to_linear())
	_environment.tonemap_exposure=source.tonemap_exposure*0.5
	_environment.ambient_light_energy=source.ambient_light_energy*2.0
	_environment.background_energy_multiplier=source.background_energy_multiplier

func _sync_lights() -> void:
	var seen:Dictionary={}
	for source in _light_nodes:
		if not is_instance_valid(source):continue
		var id:int=source.get_instance_id();seen[id]=true
		if not _light_mirrors.has(id):
			var target:Light3D=ClassDB.instantiate(source.get_class())
			transmission_view.add_child(target)
			var names:Array=[]
			for property in source.get_property_list():
				if (int(property.usage)&PROPERTY_USAGE_STORAGE)!=0 and property.name not in ["script","owner","name","transform","position","rotation","rotation_degrees","quaternion","basis","scale"]:names.append(property.name)
			_light_mirrors[id]={"node":target,"names":names,"values":{}}
		var entry:Dictionary=_light_mirrors[id]
		for property in entry.names:
			var value=source.get(property)
			if not entry.values.has(property) or entry.values[property]!=value:
				entry.node.set(property,value);entry.values[property]=value
		entry.node.global_transform=source.global_transform
		entry.node.visible=source.is_visible_in_tree()
		entry.node.light_energy=source.light_energy*2.0
	for id in _light_mirrors.keys():
		if not seen.has(id):_light_mirrors[id].node.queue_free();_light_mirrors.erase(id)

func _warn_once(message: String) -> void:
	if not warnings.has(message):
		warnings.append(message)
		push_warning(message)

func audit() -> Dictionary:
	var labels:=0
	for mirror in mirrors.values():
		if mirror is Label3D:labels+=1
	return {"geometry_count":mirrors.size(),"label_count":labels,"light_count":_light_mirrors.size(),"material_count":material_cache.size(),"shader_count":shader_cache.size(),"warnings":warnings.duplicate(),"frame":frame_number,"equation":"C + RGB_T * background","copies_game_logic":false,"bounded":ColorDomain.enabled(),"radiance_mode":radiance_mode,"radiance":radiance_capture.audit() if is_instance_valid(radiance_capture) else {}}

