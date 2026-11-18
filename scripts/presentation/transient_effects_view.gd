extends RefCounted
## Compatibility effects as explicit data. The match creates records and owns
## the clock; the presentation pipeline chooses when to render each pass.
## This view never starts a timer, resolves rules or consumes random numbers.

var _float_star := _make_float_star()
var _float_border := _float_star + PackedVector2Array([_float_star[0]])

func advance(delta: float, particles: Array, floats: Array, ripples: Array, bolts: Array) -> void:
	for i in range(particles.size() - 1, -1, -1):
		var particle: Dictionary = particles[i]
		particle.life -= delta
		particle.p += particle.v * delta
		particle.v.y += particle.gravity * delta
		particle.v *= pow(0.985, delta * 60)
		if particle.life <= 0:
			particles.remove_at(i)
	_age(floats, delta)
	_age(ripples, delta)
	_age(bolts, delta)

func draw_back(target: CanvasItem, primitives, _resources: Resource, ripples: Array, bolts: Array, offset := Vector2.ZERO) -> void:
	target.draw_set_transform(offset)
	for ripple in ripples:
		var age: float = 1.0 - ripple.life / ripple.max
		var color: Color = ripple.color
		color.a = (1.0 - age) * 0.7
		target.draw_arc(ripple.p, 12 + ripple.radius * age, 0, TAU, 64, color, 5 * (1 - age) + 1, true)
	for bolt in bolts:
		var position := bolt_position(bolt)
		for i in range(7):
			var trail := bolt_position(bolt, i * 0.025)
			target.draw_circle(trail, 18 - i * 2, Color(bolt.color, 0.8 - i * 0.1))
		primitives.glow(target, position, 35, bolt.color, 0.5)
		target.draw_circle(position, 9, Color("fff7df"))

func draw_front(target: CanvasItem, primitives, resources: Resource, particles: Array, floats: Array, offset := Vector2.ZERO) -> void:
	target.draw_set_transform(offset)
	for particle in particles:
		var color: Color = particle.color
		color.a = particle.life / particle.max
		if particle.get("shape", 0) == 1:
			target.draw_line(particle.p, particle.p - particle.v.normalized() * particle.size * 3, color, 1.5, true)
		elif particle.get("shape", 0) == 2:
			var size: float = maxf(0.8, particle.size * (particle.life / particle.max))
			target.draw_colored_polygon(PackedVector2Array([particle.p + Vector2(-size, -size * 0.3), particle.p + Vector2(size, -size), particle.p + Vector2(size * 0.7, size), particle.p + Vector2(-size * 0.6, size)]), color)
		else:
			target.draw_circle(particle.p, particle.size * (0.5 + particle.life / particle.max * 0.5), color)
	for floating_text in floats:
		target.draw_set_transform_matrix(float_pose(floating_text, offset))
		var alpha: float = minf(1, floating_text.life * 4)
		target.draw_colored_polygon(_float_star, Color(0.92, 0.63, 0.16, alpha))
		target.draw_polyline(_float_border, Color(0.28, 0.16, 0.04, alpha), 3, true)
		primitives.stat_text(target, resources, floating_text.text, Vector2(0, 12), 32, Color(floating_text.color, alpha))
		target.draw_set_transform(offset)

static func bolt_position(bolt: Dictionary, trail_delay: float = -1.0) -> Vector2:
	var age: float = 1.0 - bolt.life / bolt.max
	if trail_delay >= 0:
		age = maxf(0.0, age - trail_delay)
	return bolt.start.lerp(bolt.end, age) + Vector2(0, -sin(age * PI) * 100)

static func float_pose(floating_text: Dictionary, offset := Vector2.ZERO) -> Transform2D:
	var age: float = 1.0 - floating_text.life / floating_text.max
	var position: Vector2 = floating_text.p + Vector2(0, -maxf(0, age - 0.6) * 35)
	var scale: float = 0.88 + sin(minf(1, age * 5) * PI) * 0.22
	return Transform2D(0.0, Vector2.ONE * scale, 0.0, position + offset)

static func _age(records: Array, delta: float) -> void:
	for i in range(records.size() - 1, -1, -1):
		records[i].life -= delta
		if records[i].life <= 0:
			records.remove_at(i)

static func _make_float_star() -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(16):
		var angle := i * TAU / 16
		points.append(Vector2(cos(angle), sin(angle)) * (40 if i % 2 == 0 else 29))
	return points
