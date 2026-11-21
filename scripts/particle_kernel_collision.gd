extends "res://scripts/particle_kernel_combat.gd"
# Main-thread snapshots only. No Node, Resource, RNG or scene access in tasks.
var emitter_frame:=Transform3D.IDENTITY
var emitter_motion:=Basis.IDENTITY
var plane_samples:Array=[]
var _world_space: bool
var _inverse_motion: Basis
var _has_inverse: bool
var _max_scale: float
var _radius_scale: float
var _interior: bool
var _min_speed: float
var _max_speed: float
var _size_curve: RefCounted
var _dampen_curve: RefCounted
var _bounce_curve: RefCounted
var _loss_curve: RefCounted

func prepare()->void:
	super.prepare()
	_size_curve = null
	_dampen_curve = null
	if not allow_curve_limit_and_birth_velocity or not _constant_plan.valid or not _constant_plan.fraction_valid:
		_constant_plan=null

func snapshot_collision_frame(frame: Transform3D, motion: Basis, planes: Array) -> void:
	collision_planes = [true]
	emitter_frame = frame
	emitter_motion = motion
	plane_samples = planes
	_world_space = int(raw.get("moveWithTransform", 0)) == 1
	if not _world_space:
		var determinant := motion.determinant()
		_has_inverse = is_finite(determinant) and determinant != 0.0
		if _has_inverse: _inverse_motion = motion.inverse()
		_max_scale = maxf(motion.x.length(), maxf(motion.y.length(), motion.z.length()))
	if _dampen_curve != null:return
	var collision: Dictionary = raw.get("CollisionModule", {})
	_radius_scale = float(collision.get("radiusScale", 1.0))
	_interior = bool(collision.get("interiorCollisions", true))
	_min_speed = float(collision.get("minKillSpeed", 0.0))
	_max_speed = float(collision.get("maxKillSpeed", INF))
	var size: Dictionary = raw.get("SizeModule", {})
	if bool(size.get("enabled", false)):
		_size_curve = CurveSampler.new()
		_size_curve.setup(size.curve, Curves)
	_dampen_curve = CurveSampler.new()
	_dampen_curve.setup(collision.get("m_Dampen", {}), Curves)
	_bounce_curve = CurveSampler.new()
	_bounce_curve.setup(collision.get("m_Bounce", {}), Curves)
	_loss_curve = CurveSampler.new()
	_loss_curve.setup(collision.get("m_EnergyLossOnCollision", {}), Curves)

func _particle_state(p: Dictionary, age: float) -> Dictionary:
	if _constant_plan != null:return super._particle_state(p, age)
	var previous_linear: bool = _constant_zero_linear
	var previous_spatial: bool = _constant_zero_spatial
	_constant_zero_linear = _linear_zero
	_constant_zero_spatial = _spatial_zero
	if _constant_zero_linear and _world_velocity and (not is_finite(p.motion_basis.determinant()) or absf(p.motion_basis.determinant()) <= EPSILON): _constant_zero_linear = false
	if age + EPSILON < float(p.sim_age):
		p.sim_age = 0.0; p.displacement = Vector3.ZERO; p.sim_velocity = p.velocity + _velocity_over_life(p, 0.0) + _inherit_velocity(p, 0.0); p.sim_rotation = p.rotation; p.sim_render_velocity = p.sim_velocity + _spatial_velocity(p, Vector3.ZERO, 0.0); p.kill_age = INF; p.collision_loss = 0.0; p.collision_hits = 0
	var state: Dictionary = {"age": p.sim_age, "position": p.displacement, "velocity": p.sim_velocity, "rotation": p.sim_rotation, "render_velocity": p.sim_render_velocity, "kill_age": p.kill_age, "collision_loss": p.collision_loss, "collision_hits": p.collision_hits}
	while float(state.age) + STEP <= age + EPSILON:
		state = _integrate_step(p, state, STEP, true) if collision_planes.is_empty() else _integrate(p, state, STEP)
	p.sim_age = state.age; p.displacement = state.position; p.sim_velocity = state.velocity; p.sim_rotation = state.rotation; p.sim_render_velocity = state.get("render_velocity", state.velocity); p.kill_age = state.kill_age; p.collision_loss = state.collision_loss; p.collision_hits = state.collision_hits
	if age > float(state.age) + EPSILON: state = _integrate(p, state, age - float(state.age))
	_constant_zero_linear = previous_linear; _constant_zero_spatial = previous_spatial
	return state

func _resolve_collisions(p: Dictionary, previous: Dictionary, next: Dictionary, normalized: float) -> Dictionary:
	if collision_planes.is_empty(): return next
	var motion: Basis = p.motion_basis if _world_space else emitter_motion
	var origin: Vector3 = p.start if _world_space else emitter_frame * p.shape_point
	var center: Vector3 = origin + motion * next.position
	var velocity: Vector3 = motion * next.velocity
	var size: float = p.size
	if _size_curve != null: size *= _size_curve.sample(normalized, p.size_mix)
	var max_scale := maxf(motion.x.length(), maxf(motion.y.length(), motion.z.length())) if _world_space else _max_scale
	var radius := absf(size) * 0.5 * max_scale * _radius_scale
	for plane_data in plane_samples:
		var normal: Vector3 = plane_data.normal
		var plane_position: Vector3 = plane_data.position
		var signed_distance := normal.dot(center - plane_position)
		if signed_distance >= radius: continue
		var approach := normal.dot(velocity)
		if approach >= 0.0: continue
		if not _interior:
			var old_center: Vector3 = origin + motion * previous.position
			if normal.dot(old_center - plane_position) < -radius: continue
		center += normal * (radius - signed_distance)
		var dampen := clampf(_dampen_curve.sample(normalized, p.limit_mix), 0.0, 1.0)
		var bounce: float = _bounce_curve.sample(normalized, p.limit_mix)
		var normal_velocity := normal * velocity.dot(normal)
		velocity = (velocity - normal_velocity) * (1.0 - dampen) - normal_velocity * bounce
		var loss := clampf(_loss_curve.sample(normalized, p.limit_mix), 0.0, 1.0)
		next.collision_loss += loss
		next.kill_age = minf(next.kill_age, float(p.life) * maxf(0.0, 1.0 - float(next.collision_loss)))
		var speed := velocity.length()
		if speed < _min_speed or speed > _max_speed: next.kill_age = float(next.age)
		next.collision_hits += 1
	var inverse := _inverse_motion if _has_inverse else motion.inverse()
	next.position = inverse * (center - origin)
	var velocity_delta: Vector3 = inverse * velocity - next.velocity
	next.velocity += velocity_delta
	next.render_velocity = next.get("render_velocity", next.velocity) + velocity_delta
	return next


