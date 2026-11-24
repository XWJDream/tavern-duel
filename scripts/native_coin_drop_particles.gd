extends "res://scripts/native_combat_particles.gd"
## Coin-only source Noise mathematical port inside the existing compatibility
## particle solver. Source field/coordinate semantics are independently audited.
## Fixed-step integration, shape RNG and rasterization remain Godot bridges.
const NoiseKernel=preload("res://scripts/native_coin_noise_kernel.gd")
const MIN_PARALLEL_PARTICLES := 64
var noise_kernel=NoiseKernel.new()
var strength_profile := CurveSampler.new()
var fast_steps := false
static var optimized_drop := OS.has_feature("android")
var motion := DropMotion.new()
var main_worker := TrackWorker.new(motion)
var noise_source:Dictionary={}
var noise_offset=Vector3.ZERO
var noise_gate=false
var noise_samples=0
var source_seed_provenance=""
var birth_job: RefCounted
var sample_follows_setup := false
var tracked_count := 0

func prepare_resources(spec: Dictionary, assets, parent_root: Node3D) -> void:
	super.prepare_resources(spec,assets,parent_root)
	# The coin animates the source meshes. This separate burst material is
	# bound once and is shared by all quads for the life of the emitter.
	preload("res://scripts/native_combat_transmission.gd").register_fixed_shader_inputs(mesh_instance)
	if raw.SizeModule.enabled:_draw_sampler(raw.SizeModule.curve,CurveSampler)
	if raw.ColorModule.enabled:_draw_sampler(raw.ColorModule.gradient,ColorSampler)

func setup(spec:Dictionary,assets,parent_root:Node3D,seed_value:int) -> void:
	_configure_noise(spec,seed_value)
	assert(not source_seed_provenance.is_empty(),"Noise requires explicit seed provenance")
	super.setup(spec,assets,parent_root,seed_value)
	unsupported.erase("NoiseModule")
	compatibility_notes.append("Noise: recovered original High derivative/curl/octave/seed mapping; auto-seed initial entropy is Godot runtime, source xorshift transition retained")
	compatibility_notes.append("Noise: source local coordinates and additive velocity; compatibility fixed step remains1/120, not Unity scheduling or pixel equivalence")

func _emit_births(count: int, at: float, now: float, current: Transform3D, local_scale: Vector3, maximum: int, use_capacity_bound: bool) -> void:
	var initial_burst := at == 0.0 and now == 0.0 and particles.is_empty() and count > 0 and count <= maximum
	if not initial_burst or not fast_steps or birth_job == null or not birth_job.ready or count != birth_job.births.size():
		super._emit_births(count,at,now,current,local_scale,maximum,use_capacity_bound)
		return
	var birth_basis := _motion_basis(current,local_scale)
	particles=birth_job.births
	for p in particles:
		p.birth_frame=current
		p.birth_scale=local_scale
		p.start=current*p.shape_point
		p.motion_basis=birth_basis
	emitted_count=count
	tracked_count=count
	_billboard_topology=birth_job.topology
	rng.state=birth_job.rng_after_births
	birth_job=null

func bind_ready_tracks() -> void:
	if birth_job!=null and birth_job.ready:
		if birth_job.bind(particles):tracked_count=particles.size()
		birth_job=null

func seek(seconds: float) -> void:
	if sample_follows_setup and seconds==0.0:
		sample_follows_setup=false
		# Activate at the authored pose. The caller draws the final pose of
		# this same frame, even when it lands exactly on the activation key.
		_advance_emission(0.0,_emitter_transform(),_emitter_scale())
		live_count=particles.size()
		_finish_seek(0.0)
		return
	super.seek(seconds)

func _configure_noise(spec: Dictionary, seed_value: int) -> void:
	noise_source=spec.system.data.get("NoiseModule",{})
	noise_gate=_verified_source_configuration(noise_source,spec.system.data)
	assert(noise_gate,"Refusing unverified Coin Noise configuration")
	source_seed_provenance=spec.get("source_seed_provenance","")

	noise_offset=NoiseKernel.source_seed_offset(seed_value)
	strength_profile.setup(noise_source.strength, Curves)
	var data: Dictionary = spec.system.data
	var limit: Dictionary = data.ClampVelocityModule
	fast_steps = optimized_drop and noise_gate and limit.enabled and not limit.separateAxis \
		and limit.drag.minMaxState == 0 and limit.drag.scalar == 0.0 \
		and data.InitialModule.gravityModifier.minMaxState == 0 and data.InitialModule.gravityModifier.scalar == 0.0
	if fast_steps:
		motion.noise_kernel=noise_kernel
		motion.noise_offset=noise_offset
		motion.strength_profile=strength_profile
		motion.speed_limit.setup(limit.magnitude, Curves)
		motion.spin_profile.setup(data.RotationModule.curve, Curves)
		motion.spinning = data.RotationModule.enabled
		motion.damping = clampf(limit.dampen,0.0,1.0)
		motion.frequency = maxf(noise_source.frequency,0.000001)
		motion.scroll_speed = noise_source.scrollSpeed.scalar
		motion.position_amount = noise_source.positionAmount.scalar

func _verified_source_configuration(n:Dictionary,system:Dictionary) -> bool:
	# This subclass adds Noise after base integration. It must never be used
	# with collision or velocity multipliers requiring a different ordering.
	for key in system:
		var module=system[key]
		if module is Dictionary and bool(module.get("enabled",false)) and key not in ["InitialModule","ShapeModule","EmissionModule","SizeModule","RotationModule","ColorModule","ClampVelocityModule","NoiseModule"]:return false
	if int(system.get("ShapeModule",{}).get("type",-1)) not in [0,10]:return false
	if not bool(n.get("enabled",false)) or int(n.get("quality",-1))!=2:return false
	if int(n.get("octaves",-1))!=2 or float(n.get("octaveMultiplier",-1.0))!=1.0 or float(n.get("octaveScale",-1.0))!=1.0:return false
	if not bool(n.get("damping",false)):return false
	if bool(n.get("separateAxes",true)) or bool(n.get("remapEnabled",true)):return false
	if int(system.get("moveWithTransform",-1))!=0:return false
	if int(n.get("strength",{}).get("minMaxState",-1))!=1:return false
	for field in ["scrollSpeed","positionAmount","rotationAmount","sizeAmount"]:
		if int(n.get(field,{}).get("minMaxState",-1))!=0:return false
	if float(n.rotationAmount.scalar)!=0.0 or float(n.sizeAmount.scalar)!=0.0:return false
	return true
func _integrate(p:Dictionary,state:Dictionary,dt:float) -> Dictionary:
	if fast_steps:
		return _integrate_drop(p,state,dt)
	var result=super._integrate(p,state,dt)
	if not noise_gate:return result
	var normalized=maxf(0.0,float(state.age)/float(p.life))
	var source_frequency=maxf(float(noise_source.frequency),0.000001)
	var scroll=(float(p.birth)+float(state.age)+dt)*float(noise_source.scrollSpeed.scalar)
	var field=noise_kernel.curl_at_source_position(p.shape_point+state.position,noise_offset,scroll,source_frequency,int(noise_source.octaves),float(noise_source.octaveMultiplier),float(noise_source.octaveScale))
	var strength := strength_profile.sample(normalized,0.0)
	if bool(noise_source.damping):strength/=source_frequency
	field*=strength*float(noise_source.positionAmount.scalar)
	# Native worker adds temporary velocity(c0/e0/100); integration then adds
	# (base+temporary)*dt to position. Never accumulate Noise into base velocity.
	result.position+=field*dt
	result.render_velocity+=field
	noise_samples+=1
	return result
func _particle_state(p: Dictionary, age: float) -> Dictionary:
	if not p.has("coin_track"): return super._particle_state(p,age)
	var state := main_worker._particle_state(p,age)
	noise_samples+=main_worker.samples
	main_worker.samples=0
	return state

func _can_snapshot_draw() -> bool:
	return fast_steps

class TrackedSeek extends QueuedSeek:
	var kernels: Array[TrackWorker]=[]

func queue_leaf_seek(seconds: float) -> QueuedSeek:
	if live_count < MIN_PARALLEL_PARTICLES or tracked_count != particles.size() or retain_screen_depth_surface:
		return null
	if source_destroyed or not is_instance_valid(source_node) or source_node.is_queued_for_deletion():
		return null
	var pending := TrackedSeek.new()
	_sample_seek(seconds,pending)
	return pending

func finish_leaf_seek(pending: QueuedSeek) -> void:
	super.finish_leaf_seek(pending)
	for kernel in (pending as TrackedSeek).kernels:noise_samples+=kernel.samples

func _integrate_drop(p: Dictionary, state: Dictionary, dt: float) -> Dictionary:
	noise_samples+=1
	return motion.step(p,state,dt)

func _prepare_worker_states(now: float, frame: Transform3D, local_scale: Vector3, pending: QueuedSeek = null) -> void:
	super._prepare_worker_states(now,frame,local_scale,pending)
	if not fast_steps or retain_screen_depth_surface or _worker_indices.size() < MIN_PARALLEL_PARTICLES or tracked_count != particles.size():
		return
	# Tracks are bound to the whole burst at once. Snapshot the camera on the
	# main thread; each worker writes a disjoint range in emission order.
	var draw := _prepare_parallel_billboards(now,frame,local_scale,false,MIN_PARALLEL_PARTICLES)
	if draw==null:return
	var batch := ParticleBatch.new()
	batch.particles=particles
	batch.indices=_worker_indices
	_worker_states.resize(_worker_indices.size())
	batch.states=_worker_states
	batch.time=now
	var count := mini(4,ceili(_worker_indices.size()/40.0))
	var tasks: Array[int]=[]
	var chunks: Array[ParallelBillboards.Chunk]=[]
	var kernels: Array[TrackWorker]=[]
	for i in count:
		var chunk := ParallelBillboards.Chunk.new()
		var kernel := TrackWorker.new(motion)
		chunks.append(chunk)
		kernels.append(kernel)
		if pending==null and i+1==count:
			batch.integrate_billboards(i,count,kernel,draw,chunk,profile_seek)
		else:
			tasks.append(WorkerThreadPool.add_task(batch.integrate_billboards.bind(i,count,kernel,draw,chunk,profile_seek),true,"Coin burst billboards"))
	if pending!=null:
		pending.batch=batch
		pending.jobs=tasks
		pending.draw=draw
		pending.chunks=chunks
		(pending as TrackedSeek).kernels=kernels
		return
	_collect_worker_states(tasks,draw,chunks,Time.get_ticks_usec() if profile_seek else 0)
	for kernel in kernels:noise_samples+=kernel.samples

func get_audit() -> Dictionary:
	var report=super.get_audit()
	report.noise_source_math_verified=noise_gate
	report.noise_samples=noise_samples
	report.noise_source_seed=instance_seed
	report.noise_seed_provenance=source_seed_provenance
	report.noise_coordinate_space="original emitter-local particle position"
	report.noise_application="temporary additive velocity, not force or accumulated acceleration"
	report.noise_numeric_reference="256 derivative +16 curl +8 seed vectors"
	return report

# Thread jobs only read this configuration. Particle checkpoint cursors and
# output arrays belong to a single worker for the duration of a sample.
class DropMotion extends RefCounted:
	var noise_kernel: RefCounted
	var strength_profile: RefCounted
	var noise_offset: Vector3
	var speed_limit := CurveSampler.new()
	var spin_profile := CurveSampler.new()
	var damping: float
	var frequency: float
	var scroll_speed: float
	var position_amount: float
	var spinning: bool

	func sample(p: Dictionary, age: float) -> Dictionary:
		var track: Dictionary=p.coin_track
		var i:=clampi(floori((age+EPSILON)/STEP),0,track.spins.size()-1)
		var at:=i*STEP
		p.sim_age=at
		p.displacement=track.positions[i]
		p.sim_velocity=track.speeds[i]
		p.sim_render_velocity=track.render_speeds[i]
		p.sim_rotation=track.spins[i]
		var state:Dictionary={"age":at,"position":p.displacement,"velocity":p.sim_velocity,"render_velocity":p.sim_render_velocity,"rotation":p.sim_rotation,"kill_age":INF,"collision_hits":0,"collision_loss":0.0}
		if age>at+EPSILON: state=step(p,state,age-at)
		return state

	func step(p: Dictionary, state: Dictionary, dt: float) -> Dictionary:
		var age: float = state.age
		var next_age := age + dt
		var phase := clampf(next_age/float(p.life),0.0,1.0)
		var velocity: Vector3 = state.velocity
		var cap := maxf(0.0,speed_limit.sample(phase,p.limit_mix))
		var speed := velocity.length()
		if speed > cap:
			var amount := 1.0 - pow(1.0-damping, dt/STEP)
			velocity *= lerpf(speed,cap,amount)/speed
		var spin: float = state.rotation
		if spinning: spin += spin_profile.sample(phase,p.rotation_mix)*dt
		var previous: Vector3 = state.position
		var scroll := (float(p.birth)+age+dt)*scroll_speed
		var field: Vector3 = noise_kernel.curl_at_source_position(p.shape_point+previous,noise_offset,scroll,frequency,2,1.0,1.0)
		field *= (strength_profile.sample(maxf(0.0,age/float(p.life)),0.0)/frequency)*position_amount
		return {"age":next_age,"position":(previous+velocity*dt)+field*dt,"velocity":velocity,
			"render_velocity":velocity+field,"rotation":spin,"kill_age":INF,"collision_loss":0.0,"collision_hits":0}

class TrackWorker extends RefCounted:
	var motion: DropMotion
	var samples := 0

	func _init(config: DropMotion) -> void:
		motion=config

	func _particle_state(p: Dictionary, age: float) -> Dictionary:
		var previous: float=p.sim_age
		var state := motion.sample(p,age)
		var at: float=p.sim_age
		samples+=maxi(0,roundi((at-(previous if previous<=at else 0.0))/STEP))
		if age>at+EPSILON:samples+=1
		return state
