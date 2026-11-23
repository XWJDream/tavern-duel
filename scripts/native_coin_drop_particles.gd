extends "res://scripts/native_combat_particles.gd"
## Coin-only source Noise mathematical port inside the existing compatibility
## particle solver. Source field/coordinate semantics are independently audited.
## Fixed-step integration, shape RNG and rasterization remain Godot bridges.
const NoiseKernel=preload("res://scripts/native_coin_noise_kernel.gd")
var noise_kernel=NoiseKernel.new()
var strength_profile := CurveSampler.new()
var speed_limit := CurveSampler.new()
var spin_profile := CurveSampler.new()
var fast_steps := false
static var optimized_drop := OS.has_feature("android")
var damping: float
var frequency: float
var scroll_speed: float
var position_amount: float
var spinning: bool
var noise_source:Dictionary={}
var noise_offset=Vector3.ZERO
var noise_gate=false
var noise_samples=0
var source_seed_provenance=""
func setup(spec:Dictionary,assets,parent_root:Node3D,seed_value:int) -> void:
	_configure_noise(spec,seed_value)
	assert(not source_seed_provenance.is_empty(),"Noise requires explicit seed provenance")
	super.setup(spec,assets,parent_root,seed_value)
	unsupported.erase("NoiseModule")
	compatibility_notes.append("Noise: recovered original High derivative/curl/octave/seed mapping; auto-seed initial entropy is Godot runtime, source xorshift transition retained")
	compatibility_notes.append("Noise: source local coordinates and additive velocity; compatibility fixed step remains1/120, not Unity scheduling or pixel equivalence")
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
		speed_limit.setup(limit.magnitude, Curves)
		spin_profile.setup(data.RotationModule.curve, Curves)
		spinning = data.RotationModule.enabled
		damping = clampf(limit.dampen,0.0,1.0)
		frequency = maxf(noise_source.frequency,0.000001)
		scroll_speed = noise_source.scrollSpeed.scalar
		position_amount = noise_source.positionAmount.scalar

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
	var track: Dictionary=p.coin_track
	var i:=clampi(floori((age+EPSILON)/STEP),0,track.spins.size()-1)
	var at:=i*STEP
	var previous: float=p.sim_age
	p.sim_age=at
	p.displacement=track.positions[i]
	p.sim_velocity=track.speeds[i]
	p.sim_render_velocity=track.render_speeds[i]
	p.sim_rotation=track.spins[i]
	var state:Dictionary={"age":at,"position":p.displacement,"velocity":p.sim_velocity,"render_velocity":p.sim_render_velocity,"rotation":p.sim_rotation,"kill_age":INF,"collision_hits":0,"collision_loss":0.0}
	noise_samples+=maxi(0,roundi((at-(previous if previous<=at else 0.0))/STEP))
	if age>at+EPSILON: state=_integrate_drop(p,state,age-at)
	return state

func _can_snapshot_draw() -> bool:
	return fast_steps

func _integrate_drop(p: Dictionary, state: Dictionary, dt: float) -> Dictionary:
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
	noise_samples+=1
	return {"age":next_age,"position":(previous+velocity*dt)+field*dt,"velocity":velocity,
		"render_velocity":velocity+field,"rotation":spin,"kill_age":INF,"collision_loss":0.0,"collision_hits":0}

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
