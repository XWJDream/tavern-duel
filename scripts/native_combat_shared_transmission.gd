extends "res://scripts/native_combat_transmission.gd"
## Compatibility prototype. Keep C and T in independent UNorm targets while
## drawing the same live geometry in the same World3D. A reserved camera mask
## selects the fragment result. Unsupported materials keep the replica path.
const DIRECT_LAYER := 1 << 28
const MIRROR_LAYER := 1 << 29
const TRANSMISSION_LAYERS := DIRECT_LAYER | MIRROR_LAYER
const SHARED_FRAGMENT = """
 if ((CAMERA_VISIBLE_LAYERS & 268435456u) != 0u) {
  ALBEDO = vec3(0.0);
  EMISSION = vec3(0.0);
 }
"""
const VIEW_PROPERTIES := [&"size", &"msaa_3d", &"screen_space_aa", &"use_debanding", &"scaling_3d_mode", &"scaling_3d_scale"]
const CAMERA_PROPERTIES := [&"projection", &"keep_aspect", &"fov", &"size", &"frustum_offset", &"near", &"far", &"h_offset", &"v_offset"]
var _geometry_on_shared_layer: Dictionary = {}
var _shader_routes: Dictionary = {}
var _shader_material_bindings: Dictionary = {}
var _masked_source_cameras: Dictionary = {}
var _material_checked: Dictionary = {}
var _shared_disabled := false
static var _active_transmitter: WeakRef
var _fallback_reason := &""
var _shared_this_frame := 0
var _mirrored_this_frame := 0
var _shared_total := 0
var _mirrored_total := 0
var _material_adaptations := 0
var _reason_counts: Dictionary = {}

static func requested() -> bool:
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return false
	var args := OS.get_cmdline_user_args()
	var setting := "render_quality/shared_world_transmission"
	var configured := ProjectSettings.has_setting(setting) and bool(ProjectSettings.get_setting_with_override(setting))
	return not args.has("--legacy-transmission-world") and (args.has("--shared-world-transmission") or configured)

func setup(view: SubViewport, scene_root: Node = null, change_sync: bool = false) -> void:
	source_view = view
	source_root = scene_root if scene_root != null else view
	if is_instance_valid(transmission_view):
		return
	# Resource materials can be shared between otherwise independent scenes.
	if _active_transmitter != null and is_instance_valid(_active_transmitter.get_ref()):
		_shared_disabled = true
		_fallback_reason = &"shared_material_owner_exists"
		super.setup(view, scene_root, change_sync)
		return
	_active_transmitter = weakref(self)
	name = "NativeCombatSharedRGBTransmission"
	transmission_view = SubViewport.new()
	transmission_view.name = "SharedRGBTransmissionTarget"
	transmission_view.world_3d = view.find_world_3d()
	transmission_view.transparent_bg = false
	transmission_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	transmission_view.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	add_child(transmission_view)
	geometry_root = Node3D.new()
	transmission_view.add_child(geometry_root)
	camera = Camera3D.new()
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color.WHITE
	camera.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	camera.cull_mask = TRANSMISSION_LAYERS
	transmission_view.add_child(camera)
	camera.make_current()
	_change_sync = change_sync
	sync()

func sync() -> void:
	if _shared_disabled:
		super.sync()
		return
	if benchmark_freeze_sync or not is_instance_valid(source_view) or not is_instance_valid(source_root):
		return
	var started := Time.get_ticks_usec() if perf_measure_enabled else 0
	frame_number += 1
	_shared_this_frame = 0
	_mirrored_this_frame = 0
	_material_seen.clear()
	_fixed_material_seen.clear()
	_material_checked.clear()
	_change_sync_hits = 0
	_change_sync_copies = 0
	for property in VIEW_PROPERTIES:
		var value = source_view.get(property)
		if transmission_view.get(property) != value:
			transmission_view.set(property, value)
	var source_camera := source_view.get_camera_3d()
	var visible_layers := 0
	if source_camera != null:
		# Existing cameras usually only have bits 0..19. Honor any future mask
		# changes by reserving the two renderer lanes from the source camera.
		visible_layers = source_camera.cull_mask & ~TRANSMISSION_LAYERS
		if source_camera.cull_mask != visible_layers:
			var source_camera_id := source_camera.get_instance_id()
			_masked_source_cameras[source_camera_id] = weakref(source_camera)
			RenderingServer.camera_set_cull_mask(source_camera.get_camera_rid(), visible_layers)
		for property in CAMERA_PROPERTIES:
			var value = source_camera.get(property)
			if camera.get(property) != value:
				camera.set(property, value)
		var source_pose := source_camera.global_transform
		if camera.global_transform != source_pose:
			camera.global_transform = source_pose
	if camera.cull_mask != TRANSMISSION_LAYERS:
		camera.cull_mask = TRANSMISSION_LAYERS
	if is_inside_tree() and _watched_tree == null:
		_watched_tree = get_tree()
		_watched_tree.tree_changed.connect(_mark_geometry_dirty)
	if _geometry_dirty or _geometry_source_id != source_root.get_instance_id() or not is_inside_tree():
		_geometry_nodes.clear()
		_collect_geometry(source_root)
		_geometry_dirty = false
		_geometry_source_id = source_root.get_instance_id()
		_purge_stale_adaptations()
	var seen := {}
	for source in _geometry_nodes:
		if not is_instance_valid(source):
			continue
		if (source.layers & TRANSMISSION_LAYERS) != 0:
			_fallback_to_isolated_world(&"authored_layer_collision")
			super.sync()
			return
		_sync_shared_geometry(source, seen, visible_layers)
	for key in mirrors.keys():
		if not seen.has(key):
			mirrors[key].queue_free()
			mirrors.erase(key)
	for key in _geometry_on_shared_layer.keys():
		if not seen.has(key):
			_restore_source_layer(_geometry_on_shared_layer[key].get_ref(), key)
	for key in material_cache.keys():
		if not _material_seen.has(key) and not _fixed_material_seen.has(key):
			_forget_fixed_shader_material(key)
			material_cache.erase(key)
			_uniform_values.erase(key)
			_invalidate_base_properties(key)
	_change_sync_hits_total += _change_sync_hits
	_change_sync_copies_total += _change_sync_copies
	_shared_total += _shared_this_frame
	_mirrored_total += _mirrored_this_frame
	if perf_measure_enabled:
		perf_samples.append({
			"frame": Engine.get_process_frames(), "sync": frame_number, "usec": Time.get_ticks_usec() - started,
			"geometry": mirrors.size(), "materials": material_cache.size(), "shader_records": _shader_routes.size(),
			"viewport_size": transmission_view.size, "change_sync_hits": _change_sync_hits, "change_sync_copies": _change_sync_copies,
			"shared_geometry": _shared_this_frame, "mirrored_geometry": _mirrored_this_frame,
		})
		if perf_samples.size() > 120:
			perf_samples.pop_front()

func _sync_shared_geometry(source: GeometryInstance3D, seen: Dictionary, visible_layers: int) -> void:
	var key := source.get_instance_id()
	seen[key] = true
	var prior: GeometryInstance3D = mirrors.get(key)
	if not source.is_visible_in_tree() or (source.layers & visible_layers) == 0:
		_restore_source_layer(source, key)
		if is_instance_valid(prior) and prior.visible:
			prior.hide()
		return
	if _supports_shared_geometry(source):
		_shared_this_frame += 1
		if not _geometry_on_shared_layer.has(key):
			_geometry_on_shared_layer[key] = weakref(source)
		# A producer may hide/restore the same authored mask between syncs.
		# Reassert the backend mask without changing the producer's property.
		# The RenderingServer ignores an unchanged mask.
		RenderingServer.instance_set_layer_mask(source.get_instance(), source.layers | DIRECT_LAYER)
		if is_instance_valid(prior) and prior.visible:
			prior.hide()
		return
	_mirrored_this_frame += 1
	_restore_source_layer(source, key)
	_sync_geometry(source, seen, visible_layers)
	var replica: GeometryInstance3D = mirrors.get(key)
	if is_instance_valid(replica):
		# The original script's assignment to layers now describes the authored
		# layer mask. This server-only lane remains exclusive to the T camera.
		RenderingServer.instance_set_layer_mask(replica.get_instance(), MIRROR_LAYER)

func _restore_source_layer(source: GeometryInstance3D, key: int) -> void:
	if not _geometry_on_shared_layer.erase(key):
		return
	if is_instance_valid(source):
		RenderingServer.instance_set_layer_mask(source.get_instance(), source.layers)

func _supports_shared_geometry(source: GeometryInstance3D) -> bool:
	if source.material_overlay != null and not _adapt_material(source.material_overlay):
		return false
	if source is MeshInstance3D:
		if source.skin != null:
			_record_reason(&"skinned")
			return false
		if source.mesh == null or source.mesh.get_surface_count() == 0:
			return true
		if source.material_override != null:
			return _adapt_material(source.material_override)
		for surface in source.mesh.get_surface_count():
			if not _adapt_material(source.get_active_material(surface)):
				return false
		return true
	if source is MultiMeshInstance3D:
		return _adapt_material(source.material_override)
	_record_reason(&"label_or_other_geometry")
	return false

func _adapt_material(material: Material) -> bool:
	if not material is ShaderMaterial:
		_record_reason(&"native_material")
		return false
	var key := material.get_instance_id()
	if _material_checked.has(key):
		return bool(_material_checked[key])
	var supported := _bind_shared_material(material, key)
	_material_checked[key] = supported
	return supported

func _bind_shared_material(material: ShaderMaterial, key: int) -> bool:
	var shader := material.shader
	if shader == null or material.get_script() != null:
		_record_reason(&"native_material")
		return false
	if material.next_pass != null and not _adapt_material(material.next_pass):
		return false
	var route := _get_shader_route(shader)
	if not route.supported:
		_record_reason(route.reason)
		return false
	var variant: Shader = route.variant
	if variant == null:
		# The original unshaded RGB multiplier already computes the T blend.
		return true
	var binding: Dictionary = _shader_material_bindings.get(key, {})
	if binding.get("variant") == variant and binding.reference.get_ref() == material:
		return true
	_restore_material_binding(key)
	# Leave the Resource's shader/code/parameters intact for the source
	# animation and offscreen captures. The GLES material retains params
	# across shader assignment, and animation writes still target this RID.
	RenderingServer.material_set_shader(material.get_rid(), variant.get_rid())
	_shader_material_bindings[key] = {"reference": weakref(material), "source_shader_id": shader.get_instance_id(), "variant": variant}
	material.changed.connect(_restore_material_binding.bind(key), CONNECT_ONE_SHOT)
	_material_adaptations += 1
	return true

func _restore_material_binding(key: int) -> void:
	var binding: Dictionary = _shader_material_bindings.get(key, {})
	if binding.is_empty():
		return
	_shader_material_bindings.erase(key)
	_material_checked.erase(key)
	var material: ShaderMaterial = binding.reference.get_ref()
	if not is_instance_valid(material):
		return
	var invalidate := _restore_material_binding.bind(key)
	if material.changed.is_connected(invalidate):
		material.changed.disconnect(invalidate)
	var shader := material.shader
	RenderingServer.material_set_shader(material.get_rid(), shader.get_rid() if shader != null else RID())

func _get_shader_route(shader: Shader) -> Dictionary:
	var key := shader.get_instance_id()
	var cached: Dictionary = _shader_routes.get(key, {})
	if not cached.is_empty() and cached.reference.get_ref() == shader:
		return cached
	var code := shader.code
	var mode_start := code.find("render_mode")
	var mode_end := code.find(";", mode_start)
	var mode := code.substr(mode_start, mode_end - mode_start) if mode_start >= 0 else ""
	var route := {"reference": weakref(shader), "supported": false, "reason": &"shader_modes", "variant": null}
	_shader_routes[key] = route
	if not shader.changed.is_connected(_forget_shader_route.bind(key)):
		shader.changed.connect(_forget_shader_route.bind(key))
	if shader.get_mode() != Shader.MODE_SPATIAL or not mode.contains("unshaded"):
		return route
	if code.contains("CAMERA_VISIBLE_LAYERS") or code.contains("hint_screen_texture") or code.contains("hint_depth_texture") or code.contains("hint_normal_roughness_texture") or code.contains("#include"):
		route.reason = &"camera_dependent_shader"
		return route
	var effect_code := _transmission_shader(code)
	if mode.contains("blend_mul") and effect_code == code:
		route.supported = true
		return route
	# The original RGB expression must survive completely unchanged for C.
	# Reject a different render mode or an ambiguous fragment declaration.
	var tail := "\n // Transmission pass: remove only the source radiance term.\n ALBEDO=vec3(0.0); EMISSION=vec3(0.0);\n"
	if effect_code.count(tail) != 1 or effect_code.replace(tail, "") != code:
		route.reason = &"shader_entry"
		return route
	# Resource defaults are not material uniforms. The current shared
	# routes use declared defaults, or parameters bound on the material.
	# A serialized default texture would need an explicit resource adapter.
	for property in shader.get_shader_uniform_list():
		if int(property.type) == TYPE_OBJECT and shader.get_default_texture_parameter(property.name) != null:
			route.reason = &"shader_resource_texture"
			return route
	var variant := Shader.new()
	variant.code = effect_code.replace(tail, SHARED_FRAGMENT)
	route.variant = variant
	route.supported = true
	return route

func _forget_shader_route(key: int) -> void:
	var route: Dictionary = _shader_routes.get(key, {})
	if route.is_empty():
		return
	_shader_routes.erase(key)
	var shader: Shader = route.reference.get_ref()
	var invalidate := _forget_shader_route.bind(key)
	if is_instance_valid(shader) and shader.changed.is_connected(invalidate):
		shader.changed.disconnect(invalidate)
	for material_id in _shader_material_bindings.keys():
		if _shader_material_bindings[material_id].source_shader_id == key:
			_restore_material_binding(material_id)

func _record_reason(reason: StringName) -> void:
	if not perf_measure_enabled:
		return
	_reason_counts[reason] = int(_reason_counts.get(reason, 0)) + 1

func _purge_stale_adaptations() -> void:
	for key in _shader_material_bindings.keys():
		if not is_instance_valid(_shader_material_bindings[key].reference.get_ref()):
			_shader_material_bindings.erase(key)
	for key in _shader_routes.keys():
		if not is_instance_valid(_shader_routes[key].reference.get_ref()):
			_shader_routes.erase(key)

func change_sync_audit() -> Dictionary:
	var result := super.change_sync_audit()
	result.merge({
		"shared_world": not _shared_disabled, "world_fallback_reason": _fallback_reason,
		"shared_geometry": _shared_this_frame, "mirrored_geometry": _mirrored_this_frame,
		"shared_geometry_total": _shared_total, "mirrored_geometry_total": _mirrored_total,
		"material_adaptations": _material_adaptations, "material_fallback_reasons": _reason_counts,
	})
	return result

func _fallback_to_isolated_world(reason: StringName) -> void:
	_shared_disabled = true
	_fallback_reason = reason
	_release_shared_bindings()
	transmission_view.world_3d = null
	transmission_view.own_world_3d = true
	# The inherited synchronizer compares node properties first. Undo the
	# server-only lane even when a replica already has the correct property.
	for target: GeometryInstance3D in mirrors.values():
		if is_instance_valid(target):
			RenderingServer.instance_set_layer_mask(target.get_instance(), target.layers)
	_geometry_dirty = true

func _release_shared_bindings() -> void:
	for key in _geometry_on_shared_layer.keys():
		_restore_source_layer(_geometry_on_shared_layer[key].get_ref(), key)
	for key in _shader_material_bindings.keys():
		_restore_material_binding(key)
	for key in _shader_routes.keys():
		_forget_shader_route(key)
	for camera_ref: WeakRef in _masked_source_cameras.values():
		var source_camera := camera_ref.get_ref() as Camera3D
		if is_instance_valid(source_camera):
			RenderingServer.camera_set_cull_mask(source_camera.get_camera_rid(), source_camera.cull_mask)
	_masked_source_cameras.clear()

func _exit_tree() -> void:
	if _active_transmitter != null and _active_transmitter.get_ref() == self:
		_active_transmitter = null
	_release_shared_bindings()
	super._exit_tree()
