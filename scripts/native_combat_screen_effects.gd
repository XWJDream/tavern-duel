extends Node
## Current-cardpool ScreenEffects camera chain, separate from ordinary RTT.
## Same-build ScreenEffectsPass 0x060162b9 / callbacks 0x060162c7.
## The two enabled Flamestrike ScreenEffectGlow components gate this graph.
## Existing Godot scene depth is rebuilt from depth-writing geometry only.
const GLOW = preload('res://shaders/native_combat_screen_glow.gdshader')
const COMBINE = preload('res://shaders/native_combat_r2t_combine.gdshader')
const MASK_RGB = preload('res://shaders/native_combat_screen_mask_rgb.gdshader')
const PREPASS = preload('res://shaders/native_combat_screen_mask_prepass.gdshader')
const ColorDomain = preload("res://scripts/legacy_color_domain.gd")
const ShaderCache = preload("res://scripts/immutable_shader_cache.gd")
const ALPHA_WRITE := "\\bALPHA\\s*="
const IDLE_VIEWPORT_SIZE := Vector2i(2, 2)
var game: Node
var assets
var registrations:Array=[]
var graph:Node
var views:Array=[]
var masks:Dictionary={}
var passes:Array=[]
var overlay:ColorRect
var helper
# Immutable shader variants and the pass setup can survive between casts.
var depth_shaders:Dictionary={}
var _shader_records: Dictionary = {}
var _uniform_pattern := RegEx.create_from_string('\\buniform\\s+\\w+\\s+([A-Za-z_][A-Za-z_0-9]*)')
var alpha_write := RegEx.create_from_string(ALPHA_WRITE)
var cardraycast_material: ShaderMaterial
var depth_materials:Dictionary={}
var glow_materials:Dictionary={}
var _source_layers: Dictionary = {}
var _summon_objects: Dictionary = {}

class DepthPair extends RefCounted:
	var color: ShaderMaterial
	var alpha: ShaderMaterial
	var shader_record: Dictionary
	var frame := -1
	var values: Dictionary = {}
var mirrors:Dictionary={}
var warnings:Array=[]
var active_components:Array=[]
var frame_serial:=0
var scope_serial:=0
var disposed:=false
var enabled:=false
var dimensions:=Vector2i.ZERO
var counters:Dictionary={}
var pipeline_preview: Node3D
var pipeline_preview_drawn := false
var pipelines_prepared := false
var pipeline_prepare_usec := 0
var _pipeline_prepare_started := 0
var capture_alpha_for_diagnostics := false

func setup(owner_game:Node,source_assets)->void:
	game=owner_game;assets=source_assets;disposed=false
	cardraycast_material=ShaderMaterial.new();cardraycast_material.shader=PREPASS
	for record in assets.objects.values():
		if record.get('class_name','')=='ScreenEffectGlow' and bool(record.data.get('m_Enabled',false)):
			registrations.append(record)
	if ResourceLoader.exists('res://scripts/native_combat_screen_materials.gd'):
		helper=load('res://scripts/native_combat_screen_materials.gd').new()
	# The original pass1 is base+blur with One/Zero. The production canvas has
	# already composed C+T*background and is opaque. One/(1-0) adds exactly the
	# recovered blur RGB after that composition, without multiplying it by T again.
	var shader:=Shader.new()
	shader.code='shader_type canvas_item; render_mode unshaded, blend_premul_alpha; uniform sampler2D glow_texture: filter_linear, repeat_disable; void fragment(){COLOR=vec4(texture(glow_texture,UV).rgb,0.0);}'
	var material:=ShaderMaterial.new();material.shader=shader
	overlay=ColorRect.new();overlay.name='OriginalScreenGlowAfterComposite';overlay.mouse_filter=Control.MOUSE_FILTER_IGNORE
	overlay.material=material;overlay.visible=false
	game.world_canvas.add_child(overlay)

func _make_graph(size:Vector2i,source_view:SubViewport)->void:
	graph=Node.new();graph.name='ScreenEffectsScope_%d'%scope_serial;add_child(graph)
	dimensions=size
	# The final glow uses only RGB, and both blur passes filter each channel
	# independently. Keep the decode pass and its LDR target for the same rounding.
	var capture_alpha := capture_alpha_for_diagnostics or not ColorDomain.enabled()
	for kind in (['color','alpha'] if capture_alpha else ['color']):
		var view:=SubViewport.new();ColorDomain.configure_capture(view);view.name='SE_Mask_'+kind;view.size=size;view.own_world_3d=true
		view.transparent_bg=false;view.msaa_3d=source_view.msaa_3d
		view.render_target_clear_mode=SubViewport.CLEAR_MODE_ALWAYS;view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
		graph.add_child(view);views.append(view)
		var world:=WorldEnvironment.new();world.environment=Environment.new()
		world.environment.background_mode=Environment.BG_COLOR
		ColorDomain.configure_capture_environment(world.environment,Color.BLACK if kind=='color' else Color.WHITE)
		view.add_child(world)
		var geometry:=Node3D.new();view.add_child(geometry)
		var camera:=Camera3D.new();view.add_child(camera);camera.current=true
		masks[kind]={'view':view,'geometry':geometry,'camera':camera}
	var mask_pass := _pass(COMBINE if capture_alpha else MASK_RGB,masks.color.view.get_texture(),'SE_Mask_RGBA')
	if capture_alpha:
		mask_pass.material.set_shader_parameter('_AlphaTex',masks.alpha.view.get_texture())
		mask_pass.material.set_shader_parameter('_AddAlpha',false)
	mask_pass.material.set_shader_parameter('_LegacyBoundedCapture',ColorDomain.enabled())
	var texture:Texture2D=mask_pass.view.get_texture()
	for i in range(2):
		var blur:=_pass(GLOW,texture,'SE_Blur_%d'%(i+1))
		blur.material.set_shader_parameter('_Pass',0);blur.material.set_shader_parameter('_BlurOffset',float(i+1));blur.material.set_shader_parameter('_MipLevel',0)
		blur.material.set_shader_parameter('_BlitTexture_TexelSize',Vector4(1.0/size.x,1.0/size.y,size.x,size.y))
		texture=blur.view.get_texture()
	overlay.material.set_shader_parameter('glow_texture',texture)

func _pass(shader:Shader,texture:Texture2D,label:String)->Dictionary:
	var view:=SubViewport.new();view.name=label;view.size=dimensions;view.disable_3d=true;view.transparent_bg=true
	view.render_target_clear_mode=SubViewport.CLEAR_MODE_ALWAYS;view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	graph.add_child(view);views.append(view)
	var quad:=ColorRect.new();quad.size=Vector2(dimensions);quad.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var material:=ShaderMaterial.new();material.shader=shader
	material.set_shader_parameter('_BlitTexture' if shader==GLOW else '_MainTex',texture)
	quad.material=material;view.add_child(quad)
	var result={'view':view,'material':material};passes.append(result);return result

func sync(effects:Array,source_camera:Camera3D)->void:
	if disposed or not is_instance_valid(game) or not is_instance_valid(source_camera):return
	frame_serial+=1;active_components.clear()
	var selected:Array=[]
	var needs_capture := false
	for effect in effects:
		var state:Dictionary=effect.get('state',{})
		var render_texture: Node = effect.get('rendertexture')
		for registration in registrations:
			var key:String=registration.refs.get('.m_GameObject','')
			var owner_node:Node3D=state.get('nodes',{}).get(key)
			if not is_instance_valid(owner_node) or not owner_node.is_visible_in_tree():continue
			active_components.append(registration.key)
			# The current two original components remain on Default (RenderGlowOnly=false).
			var source:MeshInstance3D=state.get('renderers',{}).get(key)
			if not is_instance_valid(source) or not source.is_visible_in_tree() or source.layers==0 or source.mesh==null:continue
			selected.append(source)
			if not needs_capture:
				needs_capture = not is_instance_valid(render_texture) or not render_texture.can_skip_glow(source)
	# Black RGB contributes zero to the composite. Keep all selected planes in
	# the depth pass whenever any of them can contribute glow.
	if active_components.is_empty() or (not needs_capture and not capture_alpha_for_diagnostics):
		if enabled:_park_graph()
		return
	if helper==null:
		_warn('Original screen-pass material factory is unavailable');_disable();return
	var source_view:=source_camera.get_viewport() as SubViewport
	if source_view==null:_warn('Source camera has no SubViewport target');_disable();return
	var capture_alpha := capture_alpha_for_diagnostics or not ColorDomain.enabled()
	if is_instance_valid(graph) and (dimensions!=source_view.size or masks.color.view.msaa_3d!=source_view.msaa_3d or masks.has('alpha')!=capture_alpha):
		var registered:=active_components.duplicate();clear();active_components=registered
	if not is_instance_valid(graph):_make_graph(source_view.size,source_view)
	if not enabled:
		for view in views:
			if view.size!=dimensions:view.size=dimensions
			view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
		enabled=true
	var projected := game.get('source_projection')!=null
	var overlay_size:Vector2 = game.presentation_size if projected else Vector2(1600,900)
	var overlay_position:Vector2 = -game.presentation_offset if projected else Vector2.ZERO
	if overlay.size!=overlay_size:overlay.size=overlay_size
	if overlay.position!=overlay_position:overlay.position=overlay_position
	overlay.visible=true
	var color_camera: Camera3D = masks.color.camera
	var alpha_camera: Camera3D = masks.alpha.camera if masks.has('alpha') else null
	for property in [&'projection',&'keep_aspect',&'fov',&'size',&'frustum_offset',&'near',&'far',&'h_offset',&'v_offset',&'cull_mask']:
		var value: Variant = source_camera.get(property)
		if color_camera.get(property) != value: color_camera.set(property, value)
		if alpha_camera != null and alpha_camera.get(property) != value: alpha_camera.set(property, value)
	var camera_transform := source_camera.global_transform
	if color_camera.global_transform != camera_transform: color_camera.global_transform = camera_transform
	if alpha_camera != null and alpha_camera.global_transform != camera_transform: alpha_camera.global_transform = camera_transform
	var seen:Dictionary={};counters={'depth_surfaces':0,'cardraycast_surfaces':0,'glow_surfaces':0,'hidden_excluded':0}
	_source_layers.clear()
	_summon_objects = game.native_summon.assets.objects if is_instance_valid(game.native_summon) else {}
	var geometry: Variant
	var transmission: Node = game.native_transmission
	if is_instance_valid(transmission): geometry = transmission.geometry_from_latest_sync(game.spatial_scene)
	if geometry == null:
		geometry = []
		_collect(game.spatial_scene, geometry)
	_sync_depth(geometry,source_camera.cull_mask,seen)
	_sync_glow(selected,source_camera.cull_mask,seen)
	for key in mirrors.keys():
		if not seen.has(key):mirrors[key].queue_free();mirrors.erase(key)

func _sync_depth(geometry:Array,cull_mask:int,seen:Dictionary)->void:
	for source in geometry:
		if not source is MeshInstance3D: continue
		if not source.is_visible_in_tree() or (source.layers&cull_mask)==0:
			counters.hidden_excluded+=1;continue
		if source.mesh==null:continue
		var layer:=_source_layer(source)
		for surface in range(source.mesh.get_surface_count()):
			var material:Material=source.get_active_material(surface)
			if layer==8:
				for kind in masks:_mirror(source,surface,cardraycast_material,kind,'cardraycast',seen)
				counters.cardraycast_surfaces+=1
			elif _writes_depth(material):
				var pair := _depth_pair(material)
				if pair != null:
					_mirror(source,surface,pair.color,'color','depth',seen)
					if pair.alpha != null: _mirror(source,surface,pair.alpha,'alpha','depth',seen)
				counters.depth_surfaces+=1

func _sync_glow(selected:Array,cull_mask:int,seen:Dictionary)->void:
	for source in selected:
		if (source.layers&cull_mask)==0 or source.mesh==null:continue
		var layer:=_source_layer(source)
		if not layer in [0,23]:continue
		for surface in range(source.mesh.get_surface_count()):
			var original:Material=source.get_active_material(surface)
			for kind in masks:
				var material:Material=helper.glow_material(original,'GlowAdditive',kind=='alpha')
				if material!=null:_mirror(source,surface,_glow_depth_override(material),kind,'glow',seen)
			counters.glow_surfaces+=1

func prepare_pipelines(source_camera:Camera3D)->bool:
	# Only the loading screen calls this. Stage real mask materials/geometry
	# without running any spell state, particle timeline, audio or rules.
	if pipelines_prepared or registrations.is_empty() or not is_instance_valid(source_camera) or helper==null:return true
	if is_instance_valid(pipeline_preview):
		if not pipeline_preview_drawn:return false
		pipeline_prepare_usec=Time.get_ticks_usec()-_pipeline_prepare_started
		pipelines_prepared=true
		_clear_pipeline_preview()
		active_components.clear()
		_park_graph()
		return true
	_pipeline_prepare_started=Time.get_ticks_usec()
	pipeline_preview=Node3D.new()
	add_child(pipeline_preview)
	var nodes:Dictionary={};var renderers:Dictionary={}
	for record in registrations:
		var key:String=record.refs.get('.m_GameObject','')
		var state:Dictionary=assets.instantiate(key,pipeline_preview,[key.get_slice(':',1)])
		var renderer:MeshInstance3D=state.renderers.get(key)
		if is_instance_valid(renderer):
			state.root.visible=true;renderer.visible=true
			state.root.global_transform=source_camera.global_transform.translated_local(Vector3(0,0,-2.0))
			nodes[key]=state.root;renderers[key]=renderer
	# This graph is independent of the live board; the loading canvas is still up.
	sync([{'state':{'nodes':nodes,'renderers':renderers}}],source_camera)
	overlay.visible=false
	if not is_instance_valid(graph):
		pipelines_prepared=true;clear();return true
	var minion:Dictionary=game.definitions.get('CS2_120',{})
	if not minion.is_empty() and is_instance_valid(game.native_card_renderer):
		var actor:Dictionary=game.native_card_renderer.build_world_minion('CS2_120',minion,game.raw_portraits[int(minion.art)])
		pipeline_preview.add_child(actor.root)
		actor.root.global_transform=source_camera.global_transform.translated_local(Vector3(0,0,-2.5))
		var geometry:Array=[];_collect(actor.root,geometry)
		_sync_depth(geometry,source_camera.cull_mask,{})
	RenderingServer.frame_post_draw.connect(_pipeline_preview_completed,CONNECT_ONE_SHOT)
	return false

func _pipeline_preview_completed()->void:
	pipeline_preview_drawn=true

func _source_layer(source: Node) -> int:
	if source == null: return -1
	var layer: int = _source_layers.get(source, -2)
	if layer != -2: return layer
	var key: String = source.get_meta(&'source_key', '')
	if assets.objects.has(key):
		layer = int(assets.objects[key].data.get('m_Layer', 0))
	elif _summon_objects.has(key):
		layer = int(_summon_objects[key].data.get('m_Layer', 0))
	else:
		layer = _source_layer(source.get_parent())
	_source_layers[source] = layer
	return layer

func _collect(node:Node,result:Array)->void:
	if node is SubViewport:return
	if node is MeshInstance3D:result.append(node)
	for child in node.get_children():_collect(child,result)

func _mirror(source:MeshInstance3D,surface:int,material,kind:String,role:String,seen:Dictionary)->void:
	var key='%d:%d:%s:%s'%[source.get_instance_id(),surface,kind,role];seen[key]=true
	var target:MeshInstance3D=mirrors.get(key)
	if target==null:
		target=MeshInstance3D.new();target.name='Screen_'+role+'_'+kind;target.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		masks[kind].geometry.add_child(target);mirrors[key]=target
	if target.get_meta('mesh_source',0)!=source.mesh.get_instance_id():
		var color_target: MeshInstance3D
		if kind == 'alpha':
			var color_key := '%d:%d:color:%s' % [source.get_instance_id(),surface,role]
			color_target = mirrors.get(color_key)
		if is_instance_valid(color_target) and color_target.get_meta('mesh_source',0)==source.mesh.get_instance_id():
			target.mesh=color_target.mesh
		else:
			target.mesh=_mask_surface(source.mesh,surface)
		target.set_meta('mesh_source',source.mesh.get_instance_id())
	var pose := source.global_transform
	if target.global_transform != pose: target.global_transform = pose
	var layers := source.layers
	if target.layers != layers: target.layers = layers
	var sorting_offset := source.sorting_offset
	if target.sorting_offset != sorting_offset: target.sorting_offset = sorting_offset
	var cull_margin := source.extra_cull_margin
	if target.extra_cull_margin != cull_margin: target.extra_cull_margin = cull_margin
	if source.skin!=null:_warn('Skinned depth geometry needs a mirrored skeleton: '+str(source.get_path()))
	if target.material_override!=material:target.material_override=material

func _mask_surface(mesh:Mesh,surface:int)->Mesh:
	if mesh.get_meta('immutable_source_mesh',false):
		# These source meshes are asset-cache entries. A material override can
		# bind the single surface directly without synchronously reading arrays.
		if mesh.get_surface_count()==1:return mesh
		var surfaces:Dictionary=mesh.get_meta('screen_mask_surfaces',{})
		if not surfaces.has(surface):
			surfaces[surface]=_copy_mask_surface(mesh,surface)
			mesh.set_meta('screen_mask_surfaces',surfaces)
		return surfaces[surface]
	# Runtime geometry keeps the same graph-local snapshot as before.
	return _copy_mask_surface(mesh,surface)

func _copy_mask_surface(mesh:Mesh,surface:int)->ArrayMesh:
	var single:=ArrayMesh.new()
	var primitive: int=mesh.surface_get_primitive_type(surface) if mesh is ArrayMesh else Mesh.PRIMITIVE_TRIANGLES
	var source_arrays: Dictionary = mesh.get_meta("screen_mask_source_arrays", {})
	if source_arrays.has(surface):
		single.add_surface_from_arrays(primitive, source_arrays[surface])
		source_arrays.erase(surface)
		if source_arrays.is_empty():
			mesh.remove_meta("screen_mask_source_arrays")
	else:
		single.add_surface_from_arrays(primitive, mesh.surface_get_arrays(surface))
	return single

func _writes_depth(material: Material) -> bool:
	if material is BaseMaterial3D:
		return material.depth_draw_mode!=BaseMaterial3D.DEPTH_DRAW_DISABLED and (material.transparency in [BaseMaterial3D.TRANSPARENCY_DISABLED,BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR] or material.depth_draw_mode==BaseMaterial3D.DEPTH_DRAW_ALWAYS)
	if not material is ShaderMaterial: return material == null
	var shader: Shader = material.shader
	if shader == null: return false
	var record := _source_shader_record(shader)
	if record.unsupported_depth:
		_warn('Unsupported source depth prepass/hash requires an exact alpha-depth bridge: '+shader.resource_path)
	return record.writes_depth

func _forget_shader(id: int) -> void:
	var record: Dictionary = _shader_records.get(id, {})
	if record.is_empty(): return
	var shader: Shader = record.reference.get_ref()
	var callback := _forget_shader.bind(id)
	if shader != null and shader.changed.is_connected(callback): shader.changed.disconnect(callback)
	_shader_records.erase(id)

func _source_shader_record(shader: Shader) -> Dictionary:
	var id := shader.get_instance_id()
	if _shader_records.has(id): return _shader_records[id]
	var code := shader.code
	var skipped := code.contains('depth_draw_never')
	var unsupported_depth := not skipped and (code.contains('depth_prepass_alpha') or code.contains('ALPHA_HASH_SCALE'))
	var uniforms: Array[StringName] = []
	for found in _uniform_pattern.search_all(code): uniforms.append(StringName(found.get_string(1)))
	var record := {
		'code': code,
		'reference': weakref(shader),
		'uniforms': uniforms,
		'unsupported_depth': unsupported_depth,
		'writes_depth': not skipped and not unsupported_depth and (code.contains('depth_draw_always') or not alpha_write.search(code)),
	}
	# Bound metadata for transient shaders while keeping compiled variants reusable.
	if _shader_records.size() >= 256:
		for old_id in _shader_records.keys(): _forget_shader(old_id)
	_shader_records[id] = record
	shader.changed.connect(_forget_shader.bind(id))
	return record

func _names(shader: Shader) -> Array:
	return _source_shader_record(shader).uniforms

func _copy(source:ShaderMaterial,target:ShaderMaterial)->void:
	for parameter in _names(source.shader):target.set_shader_parameter(parameter,source.get_shader_parameter(parameter))

func _glow_depth_override(source:Material)->Material:
	if not source is ShaderMaterial:return source
	var id:=source.get_instance_id()
	if not glow_materials.has(id):
		var shader:=ShaderCache.get_or_create(ColorDomain.capture_shader_code(source.shader.code.replace('depth_draw_never','depth_draw_always')))
		var material:=ShaderMaterial.new();material.shader=shader;material.render_priority=0;glow_materials[id]=material
	_copy(source,glow_materials[id]);glow_materials[id].render_priority=source.render_priority
	return glow_materials[id]

func prepare_depth_shader(source: Shader) -> bool:
	if disposed or source == null or registrations.is_empty(): return false
	var record := _source_shader_record(source)
	if not record.writes_depth: return false
	var variant := _depth_shader_for(record)
	return variant != null and variant.get_rid().is_valid()

func _depth_shader_for(record: Dictionary) -> Shader:
	if not record.has("depth_variant"):
		record.depth_variant = _translated_depth_shader(record.code)
	return record.depth_variant

func _depth_pair(source: Material) -> DepthPair:
	var key := source.get_instance_id() if source != null else 0
	var pair: DepthPair = depth_materials.get(key)
	if pair != null and pair.frame == frame_serial: return pair
	var record: Dictionary
	if source is ShaderMaterial:
		record = _source_shader_record(source.shader)
	if pair == null or (source is ShaderMaterial and not is_same(pair.shader_record, record)):
		var shader := _depth_shader_for(record) if source is ShaderMaterial else _builtin_depth_shader(source)
		if shader == null: return null
		pair = DepthPair.new()
		pair.shader_record = record
		pair.color = _make_depth_material(shader, 0.0)
		if masks.has('alpha'): pair.alpha = _make_depth_material(shader, 1.0)
		depth_materials[key] = pair
	pair.frame = frame_serial
	if source is ShaderMaterial:
		for parameter in record.uniforms:
			_set_depth_parameter(pair, parameter, source.get_shader_parameter(parameter))
	elif source is BaseMaterial3D:
		var texture: Texture2D = source.albedo_texture
		_set_depth_parameter(pair, &'source_texture', texture)
		_set_depth_parameter(pair, &'use_texture', texture != null)
		_set_depth_parameter(pair, &'depth_source_color', source.albedo_color)
		_set_depth_parameter(pair, &'clip_alpha', source.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR)
		_set_depth_parameter(pair, &'use_vertex_alpha', source.vertex_color_use_as_albedo)
		_set_depth_parameter(pair, &'clip_threshold', source.alpha_scissor_threshold)
		_set_depth_parameter(pair, &'source_uv', Vector4(source.uv1_scale.x,source.uv1_scale.y,source.uv1_offset.x,source.uv1_offset.y))
	return pair

func _set_depth_parameter(pair: DepthPair, parameter: StringName, value: Variant) -> void:
	if pair.values.has(parameter) and pair.values[parameter] == value: return
	pair.color.set_shader_parameter(parameter, value)
	if pair.alpha != null: pair.alpha.set_shader_parameter(parameter, value)
	pair.values[parameter] = value.duplicate(true) if value is Array or value is Dictionary else value

func _make_depth_material(shader: Shader, depth_color: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.render_priority = -128
	material.set_shader_parameter(&'screen_depth_color', depth_color)
	return material

func _builtin_depth_shader(source: Material) -> Shader:
	var cull := 'cull_back'
	var no_depth_test := ''
	if source is BaseMaterial3D:
		cull = ['cull_back','cull_front','cull_disabled'][source.cull_mode]
		if source.no_depth_test: no_depth_test = ', depth_test_disabled'
	var code:='shader_type spatial; render_mode unshaded,depth_draw_opaque,'+cull+no_depth_test+'; uniform float screen_depth_color; uniform sampler2D source_texture:filter_linear; uniform vec4 depth_source_color=vec4(1); uniform bool use_texture=false; uniform bool clip_alpha=false; uniform bool use_vertex_alpha=false; uniform float clip_threshold=.5; uniform vec4 source_uv=vec4(1,1,0,0); varying float depth_vertex_alpha; void vertex(){depth_vertex_alpha=COLOR.a;} void fragment(){float a=depth_source_color.a*(use_texture?texture(source_texture,UV*source_uv.xy+source_uv.zw).a:1.0)*(use_vertex_alpha?depth_vertex_alpha:1.0);if(clip_alpha&&a<clip_threshold)discard;ALBEDO=vec3(screen_depth_color);}'
	return ShaderCache.get_or_create(ColorDomain.capture_shader_code(code))

func _translated_depth_shader(code:String)->Shader:
	if depth_shaders.has(code):return depth_shaders[code]
	var source_code:=code
	var transparent:=alpha_write.search(code)!=null
	var scissor:=code.contains('ALPHA_SCISSOR_THRESHOLD')
	if scissor:code=code.replace('ALPHA_SCISSOR_THRESHOLD','screen_depth_cutoff')
	var fragment:=code.find('void fragment()')
	if fragment<0:_warn('Depth source lacks a fragment entry');return null
	var begin:=code.find('{',fragment)
	if scissor:code=code.insert(begin+1,'\n float screen_depth_cutoff=0.0;\n')
	var end:=begin+1
	var nesting:=1
	while end<code.length() and nesting>0:
		if code[end]=='{':nesting+=1
		elif code[end]=='}':nesting-=1
		end+=1
	var final:='\n ALBEDO=vec3(screen_depth_color);\n'
	if transparent:
		if scissor:final+='if(ALPHA<screen_depth_cutoff)discard;\n'
		final+='ALBEDO=vec3(0.0); ALPHA=0.0;\n'
	code=code.insert(end-1,final).insert(fragment,'uniform float screen_depth_color;\n')
	if transparent:
		var blend:=RegEx.create_from_string('blend_(mix|add|sub|mul|premul_alpha)')
		code=blend.sub(code,'blend_premul_alpha',true)
		if not code.contains('blend_premul_alpha'):code=code.replace('render_mode','render_mode blend_premul_alpha,')
	var shader:=ShaderCache.get_or_create(ColorDomain.capture_shader_code(code))
	depth_shaders[source_code]=shader
	return shader

func _disable()->void:
	enabled=false
	if is_instance_valid(overlay):overlay.visible=false
	for view in views:
		if is_instance_valid(view):view.render_target_update_mode=SubViewport.UPDATE_DISABLED

func _release_scene_inputs()->void:
	for mirror in mirrors.values():
		if is_instance_valid(mirror):
			mirror.hide()
			mirror.material_override=null
			mirror.queue_free()
	mirrors.clear();depth_materials.clear();glow_materials.clear();_source_layers.clear();_summon_objects={}
	if helper!=null:helper.clear()

func _park_graph()->void:
	_disable()
	_release_scene_inputs()
	# Release full-size render attachments while keeping the pass setup.
	for view in views:view.size=IDLE_VIEWPORT_SIZE

func _clear_pipeline_preview()->void:
	if RenderingServer.frame_post_draw.is_connected(_pipeline_preview_completed):
		RenderingServer.frame_post_draw.disconnect(_pipeline_preview_completed)
	if is_instance_valid(pipeline_preview):pipeline_preview.queue_free()
	pipeline_preview=null;pipeline_preview_drawn=false

func clear()->void:
	_disable();scope_serial+=1;active_components.clear()
	_clear_pipeline_preview()
	# The overlay outlives its graph; do not keep its last ViewportTexture alive.
	if is_instance_valid(overlay):overlay.material.set_shader_parameter("glow_texture",null)
	_release_scene_inputs()
	if is_instance_valid(graph):graph.queue_free()
	graph=null;views.clear();masks.clear();passes.clear();dimensions=Vector2i.ZERO

func dispose()->void:
	if disposed:return
	clear();disposed=true
	depth_shaders.clear()
	for id in _shader_records.keys(): _forget_shader(id)
	if is_instance_valid(overlay):overlay.queue_free()
	helper=null;cardraycast_material=null

func _warn(message:String)->void:
	if not warnings.has(message):warnings.append(message)

func get_audit()->Dictionary:
	var backend_format := 'Godot Compatibility RGBA8, not original 10/10/10/2 precision'
	if ColorDomain.enabled():
		backend_format = 'Mobile RGB10 UNorm with decoded LDR transport'
		if masks.has('alpha'): backend_format += '; capture alpha uses RGB'
	return {'enabled':enabled,'disposed':disposed,'scope_serial':scope_serial,'frame_serial':frame_serial,'active_components':active_components.duplicate(),'dimensions':[dimensions.x,dimensions.y],'source_format':'ARGB2101010 (raw8)','backend_format':backend_format,'source_pass':'ScreenEffectsPass after transparents500, full-size 4tap offsets1/2, base+blur','depth_bridge':'Actual depth-writing production geometry mirrored with source visibility and clipping; no new board geometry','composite_bridge':'Glow RGB added after C+T*background exactly once, opaque final canvas alpha retained','counters':counters.duplicate(),'mirrors':mirrors.size(),'live_viewports':views.size(),'warnings':warnings.duplicate(),'native_pixel_equivalence':false}
