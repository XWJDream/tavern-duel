extends RefCounted
## The two finite coin bursts have no collision or world-space forces. Their
## seeded emitter-local checkpoints can be prepared while the coin is spinning.
const STEP := 1.0/120.0
const EPSILON := 1e-8
var system_seed: int
var task := -1
var ready := false
var signatures: Array = []
var tracks: Array = []
var births: Array = []
var rng_after_births: int
var topology := preload("res://scripts/particle_parallel_billboards.gd").Topology.new()

func _init(seed_value: int) -> void:
	system_seed=seed_value

func start(original: Dictionary) -> void:
	# Node construction, seed selection and renderer resources stay on the
	# main thread. Prepare one emitter per update while the coin is spinning.
	var solver = preload("res://scripts/native_coin_drop_particles.gd").new()
	solver.raw=original.system.data
	solver._configure_noise(original,system_seed)
	if solver.fast_steps and not solver.raw.looping and not solver.raw.prewarm:
		solver.duration=solver.raw.lengthInSec
		solver.rng.seed=system_seed
		solver.start_delay=solver.Curves.minmax(solver.raw.startDelay,0.0,solver.rng.randf())
		solver._build_emission_period()
		solver._emit_until(0.0,Transform3D.IDENTITY,Vector3.ONE)
	var points: Array = solver.particles
	var motion = solver.motion
	var single_burst: bool = solver.period_events.size()==1 and solver.period_events[0].has("burst") and solver.period_events[0].at==0.0 and solver.dropped_at_capacity==0
	rng_after_births=solver.rng.state
	solver.free()
	task=WorkerThreadPool.add_task(_generate.bind(self,points,motion,single_burst),false,"Prepare coin trajectories")

func _generate(_owner: RefCounted, points: Array, motion: RefCounted, single_burst: bool) -> void:
	for particle in points:
		signatures.append(_signature(particle))
		tracks.append(_record(motion,particle))
	if single_burst:
		births=points
		topology.reserve(births.size())
		for i in births.size():births[i].coin_track=tracks[i]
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

static func _record(motion: RefCounted, particle: Dictionary) -> Dictionary:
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
		if i+1<count: state=motion.step(particle,state,STEP)
	return {"positions":positions,"speeds":speeds,"render_speeds":render_speeds,"spins":spins}
