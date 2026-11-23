extends RefCounted
## The two finite coin bursts have no collision or world-space forces. Their
## seeded emitter-local checkpoints can be prepared while the coin is spinning.
const STEP := 1.0/120.0
const EPSILON := 1e-8
var original: Dictionary
var system_seed: int
var task: int
var ready := false
var signatures: Array = []
var tracks: Array = []

func start(spec: Dictionary, seed_value: int) -> void:
	original=spec
	system_seed=seed_value
	task=WorkerThreadPool.add_task(_generate.bind(self),false,"Prepare coin trajectories")

func _generate(_owner: RefCounted) -> void:
	var solver = load("res://scripts/native_coin_drop_particles.gd").new()
	solver.raw=original.system.data
	solver._configure_noise(original,system_seed)
	if solver.fast_steps and not solver.raw.looping and not solver.raw.prewarm:
		solver.duration=solver.raw.lengthInSec
		solver.rng.seed=system_seed
		solver.start_delay=solver.Curves.minmax(solver.raw.startDelay,0.0,solver.rng.randf())
		solver._build_emission_period()
		solver._emit_until(0.0,Transform3D.IDENTITY,Vector3.ONE)
		for particle in solver.particles:
			signatures.append(_signature(particle))
			tracks.append(_record(solver,particle))
	solver.free()
	_publish.call_deferred(self)

func _publish(_owner: RefCounted) -> void:
	WorkerThreadPool.wait_for_task_completion(task)
	ready=true

static func _signature(p: Dictionary) -> Array:
	return [p.birth,p.life,p.shape_point,p.velocity,p.rotation,p.rotation_mix,p.limit_mix]

func bind(particles: Array) -> bool:
	if not ready or particles.is_empty() or particles.size()!=signatures.size(): return false
	for i in particles.size():
		if _signature(particles[i])!=signatures[i]: return false
	for i in particles.size(): particles[i].coin_track=tracks[i]
	return true

static func _record(solver, particle: Dictionary) -> Dictionary:
	var positions:=PackedVector3Array()
	var speeds:=PackedVector3Array()
	var render_speeds:=PackedVector3Array()
	var spins:=PackedFloat64Array()
	var count:=ceili(float(particle.life)/STEP)+1
	positions.resize(count)
	speeds.resize(count)
	render_speeds.resize(count)
	spins.resize(count)
	var state:Dictionary={"age":0.0,"position":Vector3.ZERO,"velocity":particle.velocity,"render_velocity":particle.velocity,"rotation":particle.rotation}
	for i in count:
		positions[i]=state.position
		speeds[i]=state.velocity
		render_speeds[i]=state.render_velocity
		spins[i]=state.rotation
		if i+1<count: state=solver._integrate_drop(particle,state,STEP)
	return {"positions":positions,"speeds":speeds,"render_speeds":render_speeds,"spins":spins}
