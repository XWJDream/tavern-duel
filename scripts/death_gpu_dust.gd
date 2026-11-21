extends Node3D
## The parent solver still decides when and where a fragment expires.
## The dust renderer is shared by child sources with the same curves.

var active := false
var start_delay := 0.0
var _source: Node3D
var _emitter: GPUParticles3D
var _source_key: String
var _burst_size: int
var _submitted := 0
var _expires_at := -1.0

func prepare_resources(spec: Dictionary, _assets, _parent_root: Node3D) -> void:
	_source = spec.node
	_source_key = spec.system.key
	_burst_size = burst_size(spec)
	_emitter = emitter_for(spec.gpu_death_dust, _burst_size)

static func burst_size(spec: Dictionary) -> int:
	return int(spec.system.data.EmissionModule.m_Bursts[0].countCurve.scalar)

static func emitter_for(group: Node3D, count: int) -> GPUParticles3D:
	return group.get_node("FrameDust" if count == 1 else "DebrisDust") as GPUParticles3D

static func submit(emitter: GPUParticles3D, source: Node3D, position: Vector3, count: int) -> void:
	if not emitter.visible and source.is_visible_in_tree() and bool(source.get_meta("source_renderer_enabled", false)):
		emitter.show()
	var local_transform := Transform3D(Basis.IDENTITY, emitter.to_local(position))
	for _index in count:
		emitter.emit_particle(local_transform, Vector3.ZERO, Color.WHITE, Color.TRANSPARENT, GPUParticles3D.EMIT_FLAG_POSITION)

func setup(spec: Dictionary, assets, parent_root: Node3D, _seed: int) -> void:
	if _source_key.is_empty():
		prepare_resources(spec, assets, parent_root)
	if get_parent() != parent_root:
		parent_root.add_child(self)

func emit_death_from_parent(position: Vector3, wall_seconds: float) -> int:
	if not is_instance_valid(_source) or not is_instance_valid(_emitter):
		return 0
	submit(_emitter, _source, position, _burst_size)
	_submitted += _burst_size
	_expires_at = wall_seconds + _emitter.lifetime
	return _burst_size

func seek(wall_seconds: float) -> void:
	active = wall_seconds < _expires_at

func set_playback_speed(value: float, _at_seconds: float = -1.0) -> void:
	if is_instance_valid(_emitter) and _emitter.speed_scale != value:
		_emitter.speed_scale = value

func source_destroy() -> void:
	_source = null
	_expires_at = -1.0
	active = false

func get_audit() -> Dictionary:
	return {"source_key": _source_key, "backend": "GPUParticles3D", "active": active,
		"original_count": _submitted, "source_destroyed": not is_instance_valid(_source), "unsupported": []}
