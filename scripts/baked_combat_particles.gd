extends Node3D
## Finite local-space particle clips baked using the compatibility solver.
## Every instance shares the geometry and trajectory textures.

const RESOURCE_PATH := "res://resources/animations/combat_particle_clips.res"
const VERTEX_FUNCTION := "void vertex() {"
const BAKED_VERTEX_FUNCTION := """
#include "res://shaders/baked_combat_particle.gdshaderinc"
void vertex() {
	sample_baked_particle(VERTEX_ID, MODELVIEW_MATRIX, PROJECTION_MATRIX, VERTEX, UV, COLOR);
"""
const SpellGpuParticles = preload("res://scripts/spell_gpu_particles.gd")

static var _tracks: Dictionary
static var _textures: Dictionary
static var _shaders: Dictionary
static var _fps: float
static var _pipelines_ready := false

var source_node: Node3D
var source_renderer: Dictionary
var mesh_instance: MeshInstance3D
var material: Material
var playback_speed := 1.0
var active := false
var _layers: Array
var _renderers: Array[Dictionary]
var _duration: float
var _elapsed := 0.0
var _play_origin := 0.0
var _frame := -1
var _restarts := 0
var _previous_emitted := 0

static func enabled(game: Node) -> bool:
	var presentation: Node = game.get("presentation")
	return (
		bool(ProjectSettings.get_setting("render_quality/baked_combat_particles", true))
		and is_instance_valid(presentation) and presentation.direct_match_rendering
		and RenderingServer.get_current_rendering_method() in ["mobile", "forward_plus"]
	)

static func prepare(game: Node) -> void:
	if _pipelines_ready: return
	if _tracks.is_empty():
		var resource := load(RESOURCE_PATH)
		_tracks = resource.get_meta(&"tracks")
		_fps = float(resource.get_meta(&"fps"))
		for track in _tracks.values():
			for clip in track.clips:
				for layer in clip.layers:
					if layer.has("image"):
						_textures[layer.image] = ImageTexture.create_from_image(layer.image)
	var camera: Camera3D = game.spatial_view.get_camera_3d()
	if camera == null: return
	var preview := Node3D.new()
	var seen := {}
	for track in _tracks.values():
		for controller in [game.native_combat, game.native_death, game.native_status]:
			if not controller.assets.objects.has(track.root): continue
			for layer in track.clips[0].layers:
				if not layer.has("image"): continue
				var draw_material := _material_for_layer(controller.assets, layer)
				if draw_material == null or seen.has(draw_material.shader): continue
				seen[draw_material.shader] = true
				var mesh := _mesh_for_layer(layer, draw_material)
				mesh.custom_aabb = AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))
				preview.add_child(mesh)
			break
	game.spatial_scene.add_child(preview)
	preview.global_transform = camera.global_transform.translated_local(Vector3(0, 0, -3))
	# Compile the real transparent mesh pipelines in the match viewport while
	# the startup splash covers it. Creating Shader RIDs only compiles shaders.
	await RenderingServer.frame_post_draw
	if is_instance_valid(preview):
		preview.queue_free()
		_pipelines_ready = true

static func find_clip(game: Node, effect: Dictionary, system_key: String) -> Dictionary:
	if not enabled(game): return {}
	if effect.get("route_id", "") == "CS2_189/impact" and not game.presentation.shared_world: return {}
	var track: Dictionary = _tracks.get(system_key, {})
	if track.is_empty() or track.root != effect.root_key: return {}
	var variants: Array = track.clips
	return variants[posmod(int(effect.serial) - 1, variants.size())]

func setup_clip(spec: Dictionary, clip: Dictionary, effect: Dictionary, assets) -> bool:
	source_node = spec.node
	source_renderer = spec.renderer.data.duplicate()
	source_renderer.m_Enabled = bool(source_node.get_meta(&"source_renderer_enabled", source_renderer.get("m_Enabled", true)))
	_layers = clip.layers
	_duration = clip.duration
	mesh_instance = MeshInstance3D.new()
	add_child(mesh_instance)
	for layer in _layers:
		if not layer.has("image"): continue
		var anchor: Node3D = effect.state.nodes[layer.source_object]
		if SpellGpuParticles._captured_by_effect(anchor, effect.state.nodes, assets.rendertexture_records):
			return false
		var source := _material_for_layer(assets, layer)
		if source == null: return false
		var mesh := _mesh_for_layer(layer, source, mesh_instance if anchor == source_node else null)
		if mesh != mesh_instance: add_child(mesh)
		_renderers.append({"node": mesh, "anchor": anchor, "data": layer.renderer.data, "samples": layer.samples})
		if anchor == source_node: material = source
	if material == null:
		material = assets.material(spec.renderer.refs.get(".m_Materials[0]", ""))
	effect.projection.add_child(self)
	return true

static func _material_for_layer(assets, layer: Dictionary) -> ShaderMaterial:
	var source := assets.material(layer.renderer.refs[".m_Materials[0]"]) as ShaderMaterial
	if source == null or source.shader == null: return null
	var shader := _baked_shader(source.shader)
	if shader == null: return null
	if not source.has_meta(&"source_base_shader_path"):
		source.set_meta(&"source_base_shader_path", source.shader.resource_path)
	source.shader = shader
	source.set_shader_parameter(&"baked_particle_frames", _textures[layer.image])
	source.set_shader_parameter(&"baked_particle_stretched", layer.stretched)
	source.set_shader_parameter(&"baked_particle_max_size", float(layer.renderer.data.m_MaxParticleSize))
	return source

static func _mesh_for_layer(layer: Dictionary, source: ShaderMaterial, instance: MeshInstance3D = null) -> MeshInstance3D:
	var mesh := instance if instance != null else MeshInstance3D.new()
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.mesh = layer.mesh
	mesh.material_override = source
	return mesh

static func _baked_shader(source: Shader) -> Shader:
	var code := source.code
	if not _shaders.has(code):
		if not code.contains(VERTEX_FUNCTION): return null
		var shader := Shader.new()
		shader.code = code.replace(VERTEX_FUNCTION, BAKED_VERTEX_FUNCTION)
		_shaders[code] = shader
	return _shaders[code]

func seek(seconds: float) -> void:
	_elapsed = maxf(0.0, seconds)
	var frame := mini(floori(maxf(0.0, _elapsed - _play_origin) * _fps + 0.00001), _layers[0].samples.size() - 1)
	if frame != _frame:
		for renderer in _renderers:
			var mesh: MeshInstance3D = renderer.node
			if renderer.samples[frame].x > 0.0:
				mesh.set_instance_shader_parameter(&"baked_particle_frame", frame)
		_frame = frame
	for renderer in _renderers:
		var mesh: MeshInstance3D = renderer.node
		var anchor: Node3D = renderer.anchor
		# The source runner gates directly played emitters by their source
		# hierarchy. Event-only children also keep their renderer flag.
		var enabled_in_source := anchor == source_node or bool(anchor.get_meta(&"source_renderer_enabled", renderer.data.m_Enabled))
		var drawable: bool = enabled_in_source and anchor.is_visible_in_tree() and renderer.samples[frame].x > 0.0
		if mesh.visible != drawable: mesh.visible = drawable
	active = frame < _layers[0].samples.size() - 1

func source_play(seconds: float) -> void:
	# Taunt Birth and Death share the same one-shot emitter. A Play while it
	# is still active keeps the existing burst, as on the source path.
	seek(seconds)
	if _elapsed > _play_origin + _duration and _layers[0].samples[_frame].x == 0.0:
		_previous_emitted += int(_layers[0].samples[_frame].y)
		_play_origin = _elapsed
		_restarts += 1
		seek(seconds)

func get_audit() -> Dictionary:
	var result := _audit_layer(_layers[0])
	var children := []
	for index in range(1, _layers.size()):
		children.append(_audit_layer(_layers[index]))
	result.subemitter_audits = children
	result.active = active
	result.elapsed = _elapsed
	result.play_restarts = _restarts
	result.original_count += _previous_emitted
	return result

func _audit_layer(layer: Dictionary) -> Dictionary:
	var result: Dictionary = layer.audit.duplicate()
	var sample: Vector4 = layer.samples[maxi(_frame, 0)]
	result.backend = "baked_particle_clip"
	result.live_count = int(sample.x)
	result.original_count = int(sample.y)
	result.death_events = int(sample.z)
	result.subemitter_emitted = int(sample.w)
	return result
