extends RefCounted
## Resolved material inputs for the lifetime of an instantiated effect.
const STATE_KEY := &"combat_material_frame"
const AMBIENT_COLOR := Color("e3e4e3")

var _clocks: Array[ShaderMaterial] = []
var _wrapped_clocks: Array[ShaderMaterial] = []
var _scene_materials: Array[Dictionary] = []
var _lit_materials := false
var _projected_materials := false
var _main_light_materials := false
var _scene_initialized := false
var _clock := INF
var _light_position := Vector4.INF
var _light_color := Vector4.INF
var _view_projection: Projection
var _additional: Array = []
var _camera_objects: Dictionary[ShaderMaterial, Vector3] = {}

static func invalidate(state: Dictionary) -> void:
	state.erase(STATE_KEY)

static func shader_uniforms(shader: Shader, uniform_cache: Dictionary) -> Dictionary:
	if not uniform_cache.has(shader):
		var declared := {}
		for uniform in shader.get_shader_uniform_list():
			declared[StringName(uniform.name)] = true
		uniform_cache[shader] = declared
	return uniform_cache[shader]

func bind(state: Dictionary, scene_inputs := true, uniform_cache: Dictionary = {}) -> void:
	var nodes: Dictionary = state.get("nodes", {})
	var renderers: Dictionary = state.get("renderers", {})
	var materials: Dictionary = state.get("materials", {})
	var ambient := AMBIENT_COLOR.srgb_to_linear() * 0.33
	for key in materials:
		var node: Node3D = renderers.get(key, nodes.get(key))
		for material in materials[key]:
			if not material is ShaderMaterial or material.shader == null:
				continue
			var uniforms := shader_uniforms(material.shader, uniform_cache)
			if uniforms.has(&"_UnityTimeX"):
				_clocks.append(material)
			if not scene_inputs and uniforms.has(&"_ShaderTime"):
				_wrapped_clocks.append(material)
			if not scene_inputs or not is_instance_valid(node):
				continue
			var path: String = material.get_meta("source_base_shader_path", material.shader.resource_path)
			var world := path.contains("addmultiply_world")
			var fresnel := path.contains("fresnel")
			var simple_lit := path.contains("urp_simple_lit")
			if uniforms.has(&"_UnitySHW"):
				material.set_shader_parameter(&"_UnitySHW", Vector3(ambient.r, ambient.g, ambient.b))
			if simple_lit:
				material.set_shader_parameter(&"_UnitySHAr", Vector4(0, 0, 0, ambient.r))
				material.set_shader_parameter(&"_UnitySHAg", Vector4(0, 0, 0, ambient.g))
				material.set_shader_parameter(&"_UnitySHAb", Vector4(0, 0, 0, ambient.b))
			if world and uniforms.has(&"_GodotToSourceWorld"):
				material.set_shader_parameter(&"_GodotToSourceWorld", Transform3D.IDENTITY)
			if fresnel and uniforms.has(&"_GodotToSourceObject"):
				material.set_shader_parameter(&"_GodotToSourceObject", Transform3D.IDENTITY)

			var projected := world and uniforms.has(&"_SourceViewProjection")
			fresnel = fresnel and uniforms.has(&"_SourceCameraObject")
			var lit := (simple_lit or path.contains("diffuse")) and uniforms.has(&"_SourceAdditionalCount")
			var main_position := uniforms.has(&"_MainLightPosition")
			var main_color := uniforms.has(&"_MainLightColor")
			if not (projected or fresnel or lit or main_position or main_color):
				continue
			_projected_materials = _projected_materials or projected
			_lit_materials = _lit_materials or lit
			_main_light_materials = _main_light_materials or main_position or main_color
			_scene_materials.append({
				"material": material, "node": node, "projected": projected,
				"fresnel": fresnel, "simple_lit": simple_lit, "lit": lit,
				"main_position": main_position, "main_color": main_color,
			})

func append_particle_material(key: String, material: Material, state: Dictionary, uniform_cache: Dictionary) -> void:
	# Use the same binding rules as a fresh frame. Already registered materials
	# retain their bindings and only the new inputs need initialization.
	bind({"nodes":state.get("nodes", {}), "renderers":state.get("renderers", {}),
		"materials":{key:[material]}}, true, uniform_cache)
	_clock = INF
	_scene_initialized = false
	_light_position = Vector4.INF
	_light_color = Vector4.INF

func set_clock(time_x: float) -> void:
	if _clock == time_x:
		return
	_clock = time_x
	for material in _clocks:
		material.set_shader_parameter("_UnityTimeX", time_x)
	if not _wrapped_clocks.is_empty():
		var wrapped := fmod(time_x, 65535.0)
		for material in _wrapped_clocks:
			material.set_shader_parameter("_ShaderTime", wrapped)

func sync_scene(scene: Node, lights: Dictionary) -> void:
	if _scene_materials.is_empty():
		return
	var camera: Camera3D = scene.camera
	var projection_changed := false
	if _projected_materials:
		var value := camera.get_camera_projection() * Projection(camera.get_camera_transform().affine_inverse())
		projection_changed = not _scene_initialized or _view_projection != value
		_view_projection = value
	var light_position_changed := false
	var light_color_changed := false
	if _main_light_materials:
		var main := scene.get_node_or_null("SoftWarmBoardLight") as DirectionalLight3D
		if is_instance_valid(main):
			var direction := main.global_basis.z.normalized()
			var color := main.light_color.srgb_to_linear() * main.light_energy
			var position := Vector4(direction.x, direction.y, direction.z, 0.0)
			var tint := Vector4(color.r, color.g, color.b, 1.0)
			light_position_changed = _light_position != position
			light_color_changed = _light_color != tint
			_light_position = position
			_light_color = tint
	var additional_changed := false
	if _lit_materials:
		var inputs := _additional if lights.is_empty() and not _additional.is_empty() and _additional[0] == 0 else _collect_additional_lights(lights)
		additional_changed = not _scene_initialized or inputs != _additional
		_additional = inputs
	for binding in _scene_materials:
		if not is_instance_valid(binding.node):
			continue
		var material: ShaderMaterial = binding.material
		if binding.projected and projection_changed:
			material.set_shader_parameter("_SourceViewProjection", _view_projection)
		if binding.fresnel:
			var camera_object: Vector3 = binding.node.to_local(camera.global_position)
			if _camera_objects.get(material, Vector3.INF) != camera_object:
				material.set_shader_parameter("_SourceCameraObject", camera_object)
				_camera_objects[material] = camera_object
		if binding.main_position and light_position_changed:
			material.set_shader_parameter("_MainLightPosition", _light_position)
		if binding.main_color and light_color_changed:
			var color: Variant = _light_color
			if not binding.simple_lit:
				color = Vector3(_light_color.x, _light_color.y, _light_color.z)
			material.set_shader_parameter("_MainLightColor", color)
		if binding.lit and additional_changed:
			material.set_shader_parameter("_SourceAdditionalCount", _additional[0])
			material.set_shader_parameter("_AdditionalLightsPosition", _additional[1])
			material.set_shader_parameter("_AdditionalLightsColor", _additional[2])
			material.set_shader_parameter("_AdditionalLightsAttenuation", _additional[3])
			material.set_shader_parameter("_AdditionalLightsSpotDir", _additional[4])
	_scene_initialized = true

func _collect_additional_lights(lights: Dictionary) -> Array:
	var positions := PackedVector4Array()
	var colors := PackedVector4Array()
	var attenuation := PackedVector4Array()
	var directions := PackedVector4Array()
	for light in lights.values():
		if not light is OmniLight3D or not light.is_visible_in_tree():
			continue
		var position: Vector3 = light.global_position
		var color: Color = light.light_color.srgb_to_linear() * light.light_energy
		var range_squared := pow(light.omni_range * light.global_basis.x.length(), 2.0)
		positions.append(Vector4(position.x, position.y, position.z, 1.0))
		colors.append(Vector4(color.r, color.g, color.b, 1.0))
		attenuation.append(Vector4(1.0 / maxf(range_squared, 0.000001), 0, 0, 1))
		directions.append(Vector4(0, 0, 1, 0))
		if positions.size() == 8:
			break
	var count := positions.size()
	positions.resize(8)
	colors.resize(8)
	attenuation.resize(8)
	directions.resize(8)
	return [count, positions, colors, attenuation, directions]
