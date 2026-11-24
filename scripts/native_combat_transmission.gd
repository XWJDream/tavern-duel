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
const FIXED_SHADER_INPUTS := &"transmission_fixed_shader_inputs"
static var _shared_shader_cache: Dictionary = {}
var radiance_mode := false
var radiance_capture: Node
var _source_update_mode := SubViewport.UPDATE_ALWAYS
var _environment: Environment
var _environment_source: Environment
var _fixed_environment: Environment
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
var _prepared_material_sources: Dictionary = {}
var shader_cache: Dictionary = {}
var shader_uniform_cache: Dictionary = {}
var warnings: Array[String] = []
var frame_number := 0
var perf_measure_enabled := false
var perf_samples: Array=[]
var _material_seen: Dictionary = {}
var _fixed_material_seen: Dictionary = {}
var _fixed_shader_records: Dictionary = {}
var _uniform_values: Dictionary = {}
var _paired_radiance: Node
var _paired_source_ready := false
var _paired_geometry_seen: Dictionary = {}
var _shared_uniform_values: Dictionary = {}
var base_storage_cache_enabled := true
var _base_property_records: Dictionary = {}
var _base_source_values: Dictionary = {}
var _geometry_nodes:Array=[]
var _geometry_dirty:=true
var _geometry_source_id:=0
var _collection_includes_lights:=false
var _watched_geometry_root:Node
var _geometry_branches:Dictionary={}
var _geometry_sync_frame := -1
var _native_bindings: RefCounted = ClassDB.instantiate(&"TavernTransmissionBindings") if ClassDB.class_exists(&"TavernTransmissionBindings") else null
var _native_sources: Array[GeometryInstance3D] = []
var _native_targets: Array[GeometryInstance3D] = []
var _native_radiance_targets: Array[GeometryInstance3D] = []
var _native_fallbacks: Array[GeometryInstance3D] = []
var _native_source_ids := PackedInt64Array()
var _native_batch_dirty := true
var _native_pair_id := -1

class GeometryBranch:
	var geometry:Array=[]
	var lights:Array=[]
	var watched:Dictionary={}
	var collector:Node
	var changed:Callable
	var dirty:=true

	func mark_dirty() -> void:
		dirty=true
		collector._mark_geometry_dirty()

func _mark_geometry_dirty():
	_geometry_dirty=true

# The producer owns this contract for surface materials, including shared
# resources: shader parameters and metadata are bound once. Geometry, material
# replacement, visibility and texture pixels remain live. Overrides used for
# animation must use the normal polling path.
static func register_fixed_shader_inputs(mesh: MeshInstance3D) -> void:
	mesh.set_meta(FIXED_SHADER_INPUTS, true)

func _enter_tree() -> void:
	if radiance_mode and is_instance_valid(transmission_view) and not RenderingServer.frame_pre_draw.is_connected(_sync_label_transport):RenderingServer.frame_pre_draw.connect(_sync_label_transport)

func _ensure_radiance_capture() -> void:
	if is_instance_valid(radiance_capture):return
	radiance_capture = get_script().new()
	radiance_capture.radiance_mode = true
	add_child(radiance_capture)

func prepare_surface_material(source: Material, keep_until_seen := false) -> void:
	if source == null:return
	if ColorDomain.enabled() and not radiance_mode:
		_ensure_radiance_capture()
		_paired_radiance = radiance_capture
	transmission_material(source)
	if keep_until_seen:
		_prepared_material_sources[source.get_instance_id()] = weakref(source)
	if is_instance_valid(_paired_radiance):
		_paired_radiance.transmission_material(source)
		if keep_until_seen:
			_paired_radiance._prepared_material_sources[source.get_instance_id()] = weakref(source)
		_paired_radiance = null

func setup(view: SubViewport, scene_root: Node = null, fixed_environment: Environment = null, sync_immediately := true) -> void:
	if _fixed_environment != fixed_environment:
		_environment_source = null
		_fixed_environment = fixed_environment
	if is_instance_valid(radiance_capture) and is_instance_valid(source_view) and source_view!=view:
		source_view.render_target_update_mode=_source_update_mode
		_source_update_mode=view.render_target_update_mode
		view.render_target_update_mode=SubViewport.UPDATE_DISABLED
	source_view=view
	source_root=scene_root if scene_root!=null else view
	if is_instance_valid(transmission_view):
		if is_instance_valid(radiance_capture):radiance_capture.setup(view,source_root,fixed_environment)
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
		_ensure_radiance_capture()
		radiance_capture.setup(source_view,source_root,fixed_environment,sync_immediately)
		_source_update_mode=source_view.render_target_update_mode
		source_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
	if sync_immediately:sync()

func get_texture() -> ViewportTexture:
	return transmission_view.get_texture()

func get_color_texture() -> ViewportTexture:
	return radiance_capture.get_texture() if is_instance_valid(radiance_capture) else source_view.get_texture()

# Callers can read this snapshot after the source scene's sync in the same
# frame. The collection is owned by this renderer and is never edited by them.
func geometry_from_latest_sync(root: Node) -> Variant:
	if is_instance_valid(root) and root == source_root and root.get_instance_id() == _geometry_source_id and _geometry_sync_frame == Engine.get_process_frames():
		return _geometry_nodes
	return null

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
	var source_ready := _paired_source_ready
	_paired_source_ready=false
	if not source_ready:
		_material_seen.clear()
		_fixed_material_seen.clear()
		# Only a pair in the same source world can share observations.
		if is_instance_valid(radiance_capture) and radiance_capture.source_view==source_view and radiance_capture.source_root==source_root:
			_paired_radiance=radiance_capture
			_paired_radiance._material_seen.clear()
			_paired_radiance._fixed_material_seen.clear()
	for property in ["size","msaa_3d","screen_space_aa","use_debanding","scaling_3d_mode","scaling_3d_scale"]:
		var value=source_view.get(property)
		if transmission_view.get(property)!=value:transmission_view.set(property,value)
	var original_camera:=source_view.get_camera_3d()
	var has_camera:=original_camera!=null
	if camera.current!=has_camera:camera.current=has_camera
	if original_camera!=null:
		for property in ["projection","keep_aspect","fov","size","frustum_offset","near","far","h_offset","v_offset","cull_mask"]:
			var value=original_camera.get(property)
			if camera.get(property)!=value:camera.set(property,value)
		if camera.global_transform!=original_camera.global_transform:camera.global_transform=original_camera.global_transform
		if radiance_mode and camera.attributes!=original_camera.attributes:camera.attributes=original_camera.attributes
	var seen := _paired_geometry_seen
	_paired_geometry_seen={}
	if not source_ready:
		var include_lights := radiance_mode or is_instance_valid(_paired_radiance)
		if _geometry_dirty or _geometry_source_id!=source_root.get_instance_id() or _collection_includes_lights!=include_lights or not is_inside_tree():
			_rebuild_geometry(include_lights)
			_geometry_source_id=source_root.get_instance_id()
			_geometry_dirty=false
		_geometry_sync_frame=Engine.get_process_frames()
		_sync_geometry_batch(seen)
	if radiance_mode:
		_sync_radiance_environment(original_camera)
		_sync_lights()
	for key in mirrors.keys():
		if not seen.has(key):
			mirrors[key].queue_free()
			mirrors.erase(key)
	for key in material_cache.keys():
		if _material_seen.has(key) or _fixed_material_seen.has(key):
			_prepared_material_sources.erase(key)
			continue
		var prepared: WeakRef = _prepared_material_sources.get(key)
		if prepared != null and prepared.get_ref() != null:continue
		_prepared_material_sources.erase(key)
		material_cache.erase(key);_uniform_values.erase(key);_shared_uniform_values.erase(key);_invalidate_base_properties(key)
		_fixed_shader_records.erase(key)
	if is_instance_valid(radiance_capture):
		if _paired_radiance==radiance_capture:
			radiance_capture._paired_source_ready=true
			radiance_capture._paired_geometry_seen=seen
			radiance_capture._geometry_nodes=_geometry_nodes
			radiance_capture._light_nodes=_light_nodes
			# A standalone sync will rebuild rather than clearing shared arrays.
			radiance_capture._geometry_dirty=true
		_paired_radiance=null
		radiance_capture.sync()

	if perf_measure_enabled:
		perf_samples.append({"frame":Engine.get_process_frames(),"sync":frame_number,"usec":Time.get_ticks_usec()-perf_started,"geometry":mirrors.size(),"materials":material_cache.size(),"shader_records":_source_shader_records.size(),"viewport_size":transmission_view.size})
		if perf_samples.size()>120:perf_samples.pop_front()

func _rebuild_geometry(include_lights:bool) -> void:
	_native_batch_dirty = true
	_geometry_nodes=[]
	_light_nodes=[]
	_collection_includes_lights=include_lights
	if not is_inside_tree():
		var branch:=GeometryBranch.new()
		_collect_geometry(source_root,branch,{})
		_geometry_nodes=branch.geometry
		if include_lights: _light_nodes=branch.lights
		return
	if not is_instance_valid(_watched_geometry_root) or _watched_geometry_root!=source_root:
		_clear_geometry_branches()
		_watched_geometry_root=source_root
		_watched_geometry_root.child_order_changed.connect(_mark_geometry_dirty)
	_append_geometry(source_root,_geometry_nodes,_light_nodes)
	var next:Dictionary={}
	for child in source_root.get_children():
		if child is SubViewport: continue
		var id:int=child.get_instance_id()
		var branch:GeometryBranch=_geometry_branches.get(id)
		if branch==null:
			branch=GeometryBranch.new()
			branch.collector=self
			branch.changed=branch.mark_dirty
		if branch.dirty:
			var previous:=branch.watched
			branch.geometry=[]
			branch.lights=[]
			branch.watched={}
			_collect_geometry(child,branch,previous)
			_disconnect_geometry_parents(previous,branch.changed)
			branch.dirty=false
		next[id]=branch
		_geometry_nodes.append_array(branch.geometry)
		if include_lights: _light_nodes.append_array(branch.lights)
		_geometry_branches.erase(id)
	for branch in _geometry_branches.values(): _disconnect_geometry_parents(branch.watched,branch.changed)
	_geometry_branches=next
	if not include_lights: _light_nodes.clear()

func _collect_geometry(node:Node,branch:GeometryBranch,previous:Dictionary) -> void:
	# Nested viewports are independent glyph/card RTTs, not geometry in this world.
	if node is SubViewport and node!=source_root:return
	if branch.changed.is_valid():
		var id:=node.get_instance_id()
		if not previous.erase(id):node.child_order_changed.connect(branch.changed)
		branch.watched[id]=node
	_append_geometry(node,branch.geometry,branch.lights)
	for child in node.get_children():_collect_geometry(child,branch,previous)

func _append_geometry(node:Node,geometry:Array,lights:Array) -> void:
	if node is MeshInstance3D or node is MultiMeshInstance3D or node is Label3D:
		geometry.append(node)
	elif node is Light3D:
		lights.append(node)
	elif node is GeometryInstance3D:
		_warn_geometry("Unsupported transmission geometry: "+node.get_class()+" "+str(node.get_path()))

func _disconnect_geometry_parents(watched:Dictionary,callback:Callable) -> void:
	for node in watched.values():
		if is_instance_valid(node):node.child_order_changed.disconnect(callback)

func _clear_geometry_branches() -> void:
	if is_instance_valid(_watched_geometry_root):
		_watched_geometry_root.child_order_changed.disconnect(_mark_geometry_dirty)
	_watched_geometry_root=null
	for branch in _geometry_branches.values():_disconnect_geometry_parents(branch.watched,branch.changed)
	_geometry_branches.clear()

func _geometry_target(source: GeometryInstance3D, key: int) -> GeometryInstance3D:
	var target: GeometryInstance3D=mirrors.get(key)
	if target==null:
		if source is MeshInstance3D:target=MeshInstance3D.new()
		elif source is MultiMeshInstance3D:target=MultiMeshInstance3D.new()
		else:target=Label3D.new()
		target.name="Transmission_"+str(key)
		geometry_root.add_child(target)
		mirrors[key]=target
		_native_batch_dirty = true
	return target

func _sync_geometry_batch(seen: Dictionary) -> void:
	if _native_bindings == null:
		for source in _geometry_nodes:
			if is_instance_valid(source):_sync_geometry(source, seen)
		return
	var paired := is_instance_valid(_paired_radiance)
	var pair_id: int = _paired_radiance.get_instance_id() if paired else -1
	if _native_batch_dirty or _native_pair_id != pair_id:
		_rebuild_native_batch(paired)
		_native_pair_id = pair_id
	for source in _native_fallbacks:
		if is_instance_valid(source):_sync_geometry(source, seen)
	if _native_sources.is_empty():return
	for id in _native_source_ids:seen[id] = true
	var visible: PackedInt32Array = _native_bindings.sync_geometry(_native_sources, _native_targets, 0xffffffff)
	if paired:_native_bindings.sync_geometry(_native_sources, _native_radiance_targets, 0xffffffff)
	for slot in visible:_sync_geometry(_native_sources[slot], seen, true)

func _rebuild_native_batch(paired: bool) -> void:
	_native_batch_dirty = false
	_native_sources.clear()
	_native_targets.clear()
	_native_radiance_targets.clear()
	_native_fallbacks.clear()
	_native_source_ids.clear()
	for source in _geometry_nodes:
		if not is_instance_valid(source):continue
		var id: int = source.get_instance_id()
		var target: GeometryInstance3D = mirrors.get(id)
		var radiance_target: GeometryInstance3D = _paired_radiance.mirrors.get(id) if paired else null
		if source is Label3D or target == null or (paired and radiance_target == null):
			_native_fallbacks.append(source)
			continue
		_native_source_ids.append(id)
		_native_sources.append(source)
		_native_targets.append(target)
		if paired:_native_radiance_targets.append(radiance_target)

func _sync_geometry(source: GeometryInstance3D, seen: Dictionary, geometry_synced := false) -> void:
	var key:=source.get_instance_id()
	if not geometry_synced:seen[key]=true
	var paired := is_instance_valid(_paired_radiance)
	# Local captures and silhouette extraction still use the source hierarchy.
	# A zero layer mask excludes this source from both world cameras.
	if not geometry_synced and source.layers == 0:
		var existing: GeometryInstance3D = mirrors.get(key)
		if existing != null and existing.visible:
			existing.visible = false
		if paired:
			var existing_radiance: GeometryInstance3D = _paired_radiance.mirrors.get(key)
			if existing_radiance != null and existing_radiance.visible:
				existing_radiance.visible = false
		return
	var target: GeometryInstance3D = mirrors[key] if geometry_synced else _geometry_target(source, key)
	var radiance_target: GeometryInstance3D
	if paired:
		radiance_target = _paired_radiance.mirrors[key] if geometry_synced else _paired_radiance._geometry_target(source, key)
	# Hidden geometry cannot contribute; resync all values when it becomes visible.
	if not geometry_synced and not source.is_visible_in_tree():
		if target.visible:target.visible=false
		if radiance_target!=null and radiance_target.visible:radiance_target.visible=false
		return
	if not geometry_synced:_sync_geometry_properties(source,target,radiance_target)
	var cast_shadow:=source.cast_shadow if radiance_mode else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if target.cast_shadow!=cast_shadow:target.cast_shadow=cast_shadow
	if radiance_target!=null and radiance_target.cast_shadow!=source.cast_shadow:radiance_target.cast_shadow=source.cast_shadow
	if source is MeshInstance3D:
		var source_mesh:Mesh=source.mesh
		if not geometry_synced:
			if target.mesh!=source_mesh:target.mesh=source_mesh
			if radiance_target!=null and radiance_target.mesh!=source_mesh:radiance_target.mesh=source_mesh
		if source_mesh!=null:
			var fixed_inputs := bool(source.get_meta(FIXED_SHADER_INPUTS, false))
			var surface_count := source_mesh.get_surface_count()
			if surface_count == 0 and fixed_inputs and source.material_override != null:
				# A prepared burst has its material before its first triangles.
				# Resolve both capture materials while the mesh is still empty.
				transmission_material(source.material_override, true)
			for surface in range(surface_count):
				var original: Material=source.get_active_material(surface)
				var material:=transmission_material(original, fixed_inputs)
				if target.get_surface_override_material(surface)!=material:
					target.set_surface_override_material(surface,material)
				if radiance_target!=null:
					var radiance: Material=_paired_radiance.transmission_material(original, fixed_inputs)
					if radiance_target.get_surface_override_material(surface)!=radiance:
						radiance_target.set_surface_override_material(surface,radiance)
			if not geometry_synced:
				for blend in range(source.get_blend_shape_count()):
					var weight: float=source.get_blend_shape_value(blend)
					target.set_blend_shape_value(blend,weight)
					if radiance_target!=null:radiance_target.set_blend_shape_value(blend,weight)
		if source.skin!=null:_warn_geometry("Skinned meshes require a mirrored Skeleton3D: "+str(source.get_path()))
	elif source is MultiMeshInstance3D:
		var multimesh: MultiMesh=source.multimesh
		var original := source.material_override
		if not geometry_synced and target.multimesh!=multimesh:target.multimesh=multimesh
		var material:=transmission_material(original)
		if target.material_override!=material:target.material_override=material
		if radiance_target!=null:
			if not geometry_synced and radiance_target.multimesh!=multimesh:radiance_target.multimesh=multimesh
			var radiance: Material=_paired_radiance.transmission_material(original)
			if radiance_target.material_override!=radiance:radiance_target.material_override=radiance
		if original==null and multimesh!=null and multimesh.mesh!=null:
			_warn_geometry("MultiMesh without material_override requires per-surface variants: "+str(source.get_path()))
	else:
		_sync_label(source,target,radiance_target)
	var source_overlay:=source.material_overlay
	var overlay:=transmission_material(source_overlay) if source_overlay!=null else null
	if target.material_overlay!=overlay:target.material_overlay=overlay
	if radiance_target!=null:
		var radiance_overlay: Material=_paired_radiance.transmission_material(source_overlay) if source_overlay!=null else null
		if radiance_target.material_overlay!=radiance_overlay:radiance_target.material_overlay=radiance_overlay

func _sync_geometry_properties(source: GeometryInstance3D, target: GeometryInstance3D, radiance_target: GeometryInstance3D) -> void:
	if not target.visible:target.visible=true
	if radiance_target!=null and not radiance_target.visible:radiance_target.visible=true
	var global_transform:=source.global_transform
	if target.global_transform!=global_transform:target.global_transform=global_transform
	if radiance_target!=null and radiance_target.global_transform!=global_transform:radiance_target.global_transform=global_transform
	var layers:=source.layers
	if target.layers!=layers:target.layers=layers
	if radiance_target!=null and radiance_target.layers!=layers:radiance_target.layers=layers
	var sorting_offset:=source.sorting_offset
	if target.sorting_offset!=sorting_offset:target.sorting_offset=sorting_offset
	if radiance_target!=null and radiance_target.sorting_offset!=sorting_offset:radiance_target.sorting_offset=sorting_offset
	var sorting_use_aabb_center:=source.sorting_use_aabb_center
	if target.sorting_use_aabb_center!=sorting_use_aabb_center:target.sorting_use_aabb_center=sorting_use_aabb_center
	if radiance_target!=null and radiance_target.sorting_use_aabb_center!=sorting_use_aabb_center:radiance_target.sorting_use_aabb_center=sorting_use_aabb_center
	var custom_aabb:=source.custom_aabb
	if target.custom_aabb!=custom_aabb:target.custom_aabb=custom_aabb
	if radiance_target!=null and radiance_target.custom_aabb!=custom_aabb:radiance_target.custom_aabb=custom_aabb
	var extra_cull_margin:=source.extra_cull_margin
	if target.extra_cull_margin!=extra_cull_margin:target.extra_cull_margin=extra_cull_margin
	if radiance_target!=null and radiance_target.extra_cull_margin!=extra_cull_margin:radiance_target.extra_cull_margin=extra_cull_margin
	var transparency:=source.transparency
	if target.transparency!=transparency:target.transparency=transparency
	if radiance_target!=null and radiance_target.transparency!=transparency:radiance_target.transparency=transparency
	var visibility_range_begin:=source.visibility_range_begin
	if target.visibility_range_begin!=visibility_range_begin:target.visibility_range_begin=visibility_range_begin
	if radiance_target!=null and radiance_target.visibility_range_begin!=visibility_range_begin:radiance_target.visibility_range_begin=visibility_range_begin
	var visibility_range_end:=source.visibility_range_end
	if target.visibility_range_end!=visibility_range_end:target.visibility_range_end=visibility_range_end
	if radiance_target!=null and radiance_target.visibility_range_end!=visibility_range_end:radiance_target.visibility_range_end=visibility_range_end
	var visibility_range_begin_margin:=source.visibility_range_begin_margin
	if target.visibility_range_begin_margin!=visibility_range_begin_margin:target.visibility_range_begin_margin=visibility_range_begin_margin
	if radiance_target!=null and radiance_target.visibility_range_begin_margin!=visibility_range_begin_margin:radiance_target.visibility_range_begin_margin=visibility_range_begin_margin
	var visibility_range_end_margin:=source.visibility_range_end_margin
	if target.visibility_range_end_margin!=visibility_range_end_margin:target.visibility_range_end_margin=visibility_range_end_margin
	if radiance_target!=null and radiance_target.visibility_range_end_margin!=visibility_range_end_margin:radiance_target.visibility_range_end_margin=visibility_range_end_margin
	var visibility_range_fade_mode:=source.visibility_range_fade_mode
	if target.visibility_range_fade_mode!=visibility_range_fade_mode:target.visibility_range_fade_mode=visibility_range_fade_mode
	if radiance_target!=null and radiance_target.visibility_range_fade_mode!=visibility_range_fade_mode:radiance_target.visibility_range_fade_mode=visibility_range_fade_mode
	var ignore_occlusion_culling:=source.ignore_occlusion_culling
	if target.ignore_occlusion_culling!=ignore_occlusion_culling:target.ignore_occlusion_culling=ignore_occlusion_culling
	if radiance_target!=null and radiance_target.ignore_occlusion_culling!=ignore_occlusion_culling:radiance_target.ignore_occlusion_culling=ignore_occlusion_culling

func _sync_label(source: Label3D, target: Label3D, radiance_target: Label3D) -> void:
	# Compatibility Label3D fallback. Native migrated glyphs are MeshInstance3D.
	for property in _label_property_names(source):
		var value=source.get(property)
		target.set(property,value)
		if radiance_target!=null:radiance_target.set(property,value)
	var tint:=source.modulate
	var outline:=source.outline_modulate
	target.modulate=tint if radiance_mode else Color(0,0,0,tint.a)
	target.outline_modulate=outline if radiance_mode else Color(0,0,0,outline.a)
	if not radiance_mode:target.shaded=false
	if radiance_target!=null:
		radiance_target.modulate=tint
		radiance_target.outline_modulate=outline

func prepare_shader_variant(source_shader: Shader) -> void:
	var variant: Shader = _source_shader_record(source_shader).variant
	variant.get_rid()

func transmission_material(source: Material, fixed_inputs := false) -> Material:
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
	var fixed_shader := fixed_inputs and source is ShaderMaterial and source.get_script()==null and source.next_pass==null
	if fixed_shader:
		if _fixed_material_seen.has(key): return material_cache[key]
		var shader: Shader = source.shader
		if shader != null:
			var cached := _fixed_shader_target(source, key, shader)
			if cached != null and (not is_instance_valid(_paired_radiance) or _paired_radiance._fixed_shader_target(source, key, shader) != null):
				# Only fixed callers can use the recorded result. A live use of
				# the same source this frame must still poll both destinations.
				_fixed_material_seen[key] = true
				if is_instance_valid(_paired_radiance): _paired_radiance._fixed_material_seen[key] = true
				return cached
	var target:=_material_target(source,key)
	var radiance_target: ShaderMaterial
	if source is ShaderMaterial:
		if is_instance_valid(_paired_radiance) and source.get_script()==null:
			radiance_target=_paired_radiance._material_target(source,key)
		var shader: Shader=source.shader
		if shader==null:return target
		var record:=_source_shader_record(shader)
		var previous:=_prepare_uniform_copy(target,key,record.variant)
		var radiance_previous: Dictionary
		if radiance_target!=null:
			var radiance_record: Dictionary = _paired_radiance._source_shader_record(shader)
			radiance_previous=_paired_radiance._prepare_uniform_copy(radiance_target,key,radiance_record.variant,true)
			if fixed_shader: _paired_radiance._fixed_shader_records[key] = radiance_record
		if radiance_target == null and _native_bindings != null:
			_native_bindings.sync_uniforms(source, target, record.uniforms, previous)
		elif radiance_target==null or is_same(previous,radiance_previous):
			for parameter in record.uniforms:
				var value=source.get_shader_parameter(parameter)
				if previous.has(parameter) and previous[parameter]==value:continue
				target.set_shader_parameter(parameter,value)
				if radiance_target!=null:radiance_target.set_shader_parameter(parameter,value)
				previous[parameter]=value.duplicate(true) if value is Array or value is Dictionary else value
		else:
			# Reconcile both destinations when a material is new, a shader was
			# replaced, or one half of the pair has synchronized independently.
			for parameter in record.uniforms:
				var value=source.get_shader_parameter(parameter)
				if not previous.has(parameter) or previous[parameter]!=value:target.set_shader_parameter(parameter,value)
				if not radiance_previous.has(parameter) or radiance_previous[parameter]!=value:radiance_target.set_shader_parameter(parameter,value)
				var snapshot=value.duplicate(true) if value is Array or value is Dictionary else value
				previous[parameter]=snapshot
			_paired_radiance._uniform_values[key]=previous
			_paired_radiance._shared_uniform_values[key]=true
		if fixed_shader: _fixed_shader_records[key] = record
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
	for meta_name in source.get_meta_list():
		var value=source.get_meta(meta_name)
		target.set_meta(meta_name,value)
		if radiance_target!=null:radiance_target.set_meta(meta_name,value)
	var next_source:=source.next_pass
	var priority:=source.render_priority
	if target.render_priority!=priority:target.render_priority=priority
	var next_target:=transmission_material(next_source) if next_source!=null else null
	if target.next_pass!=next_target:target.next_pass=next_target
	if radiance_target!=null:
		if radiance_target.render_priority!=priority:radiance_target.render_priority=priority
		var next_radiance: Material=_paired_radiance.transmission_material(next_source) if next_source!=null else null
		if radiance_target.next_pass!=next_radiance:radiance_target.next_pass=next_radiance
	return target

func _fixed_shader_target(source: ShaderMaterial, key: int, shader: Shader) -> ShaderMaterial:
	var record: Dictionary = _fixed_shader_records.get(key, {})
	if record.is_empty() or not is_same(_source_shader_records.get(shader.get_instance_id()), record):
		return null
	var target: ShaderMaterial = material_cache.get(key)
	if target == null or target.shader != record.variant or target.next_pass != null or target.render_priority != source.render_priority:
		return null
	return target

func _material_target(source: Material,key: int) -> Material:
	_material_seen[key]=true
	var target: Material=material_cache.get(key)
	if target==null:
		# Each pass owns its shader parameter storage, independent of the source.
		target=ShaderMaterial.new() if source is ShaderMaterial else source.duplicate(false)
		material_cache[key]=target
	return target

func _prepare_uniform_copy(target: ShaderMaterial,key: int,variant: Shader,paired: bool=false) -> Dictionary:
	if target.shader!=variant:
		target.shader=variant
		_uniform_values.erase(key)
		_shared_uniform_values.erase(key)
	if not paired and _shared_uniform_values.erase(key):
		# The color pass can be used independently. Keep its copy from
		# advancing the transmission pass's idea of what has been written.
		_uniform_values[key]=_uniform_values[key].duplicate()
	return _uniform_values.get_or_add(key,{})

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
	_paired_radiance=null;_paired_source_ready=false;_paired_geometry_seen={}
	_fixed_material_seen.clear()
	_fixed_shader_records.clear()
	for id in _base_property_records.keys():_invalidate_base_properties(id)
	_clear_geometry_branches()
	_geometry_sync_frame=-1
	_geometry_nodes=[];_light_nodes=[];_geometry_dirty=true;_geometry_source_id=0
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

func _source_uniform_names(shader: Shader) -> Array[StringName]:
	# On the first frame the renderer's reflected list may still be empty.
	# Source declarations are available synchronously, including texture/ST and
	# animated parameters. Reflection is supplementary, never the sole source.
	var names: Array[StringName]=[]
	var comments:=RegEx.new()
	comments.compile("(?s)/\\*.*?\\*/|//[^\\n]*")
	var code:=comments.sub(shader.code,"",true)
	var declarations:=RegEx.new()
	declarations.compile("\\buniform\\s+(?:(?:lowp|mediump|highp)\\s+)?[A-Za-z_][A-Za-z_0-9]*\\s+([A-Za-z_][A-Za-z_0-9]*)")
	for declaration in declarations.search_all(code):
		var uniform_name:=StringName(declaration.get_string(1))
		if not names.has(uniform_name):names.append(uniform_name)
	for parameter in shader.get_shader_uniform_list():
		var uniform_name: StringName=parameter.name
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
	# The result scene owns a fixed environment. A camera override remains live.
	if source!=null and source==_fixed_environment and source==_environment_source:return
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

func _warn_geometry(message: String) -> void:
	_warn_once(message)
	if is_instance_valid(_paired_radiance):_paired_radiance._warn_once(message)

func audit() -> Dictionary:
	var labels:=0
	for mirror in mirrors.values():
		if mirror is Label3D:labels+=1
	return {"geometry_count":mirrors.size(),"label_count":labels,"light_count":_light_mirrors.size(),"material_count":material_cache.size(),"shader_count":shader_cache.size(),"warnings":warnings.duplicate(),"frame":frame_number,"equation":"C + RGB_T * background","copies_game_logic":false,"bounded":ColorDomain.enabled(),"radiance_mode":radiance_mode,"radiance":radiance_capture.audit() if is_instance_valid(radiance_capture) else {}}

