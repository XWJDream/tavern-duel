extends Node3D
## The meshes are shared immutable snapshots in reflected, actor-local space.
## Dust uses the authored lifetime events recorded alongside those snapshots.

const Particle = preload("res://scripts/native_death_particles.gd")
const BoardProjection = preload("res://scripts/source_board_projection.gd")

var source_node: Node3D
var source_renderer: Dictionary
var mesh_instance: MeshInstance3D
var material: Material
var playback_speed := 1.0
var active := false
var _source_key: String
var _frames: Array
var _counts: PackedInt32Array
var _events: PackedVector4Array
var _fps: float
var _dust: Node3D
var _cursor := 0
var _emitted := 0
var _frame := -1

func setup(spec: Dictionary, dust_spec: Dictionary, clip: Dictionary, fps: float, assets, projection: Node3D, debris_material: Material) -> void:
	source_node = spec.node
	source_renderer = spec.renderer.data.duplicate()
	_source_key = spec.system.key
	_frames = clip.frames
	_counts = clip.live
	_events = clip.dust
	_fps = fps
	basis = BoardProjection.REFLECTION
	hide()
	projection.add_child(self)
	material = debris_material
	mesh_instance = MeshInstance3D.new()
	mesh_instance.mesh = _frames[0]
	mesh_instance.material_override = material
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh_instance)
	if is_instance_valid(dust_spec.get("gpu_death_dust")):
		_dust = Particle.DeathDustSource.new()
	else:
		_dust = Particle.new()
	_dust.setup(dust_spec, assets, self, int(clip.seed) + 104729)

func activate() -> void:
	if _dust is Particle:
		_dust.compatibility_basis = get_parent_node_3d().global_basis
		_dust.source_renderer.m_Enabled = bool(_dust.source_node.get_meta(&"source_renderer_enabled", true))
	show()

func seek(seconds: float) -> void:
	var age := maxf(0.0, seconds)
	var frame := mini(floori(age * _fps + 0.00001), _frames.size() - 1)
	if frame != _frame:
		mesh_instance.mesh = _frames[frame]
		_frame = frame
	var submitted := false
	while _cursor < _events.size() and _events[_cursor].w <= age + 0.000001:
		var event := _events[_cursor]
		_emitted += _dust.emit_death_from_parent(to_global(Vector3(event.x, event.y, event.z)), event.w)
		_cursor += 1
		submitted = true
	if submitted or _dust.active:
		_dust.seek(age)
	active = _counts[frame] > 0 or _cursor < _events.size() or _dust.active

func get_audit() -> Dictionary:
	return {"backend": "baked_mesh_animation", "source_key": _source_key,
		"original_count": _events.size(), "live_count": _counts[_frame] if _frame >= 0 else 0,
		"active": active, "death_events": _cursor, "subemitter_emitted": _emitted,
		"subemitter_audits": [_dust.get_audit()], "unsupported": []}
