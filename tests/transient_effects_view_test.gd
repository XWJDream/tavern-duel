extends SceneTree
const Effects = preload("res://scripts/presentation/transient_effects_view.gd")
const Primitives = preload("res://scripts/presentation/draw_primitives.gd")
const Resources = preload("res://scripts/presentation/draw_resources.gd")

class PrimitiveProbe extends RefCounted:
	var calls: Array = []
	func glow(_target, position, radius, color, alpha):
		calls.append([&"glow", position, radius, color, alpha])
	func stat_text(_target, resources, text, baseline, size, color):
		calls.append([&"text", resources, text, baseline, size, color])

class Canvas extends Node2D:
	var effects = Effects.new()
	var primitives = PrimitiveProbe.new()
	var resources := Resource.new()
	var particles: Array = []
	var floats: Array = []
	var ripples: Array = []
	var bolts: Array = []
	var passes: Array[String] = []
	func _draw():
		effects.draw_back(self, primitives, resources, ripples, bolts, Vector2(3, -2))
		passes.append("back")
		effects.draw_front(self, primitives, resources, particles, floats, Vector2(3, -2))
		passes.append("front")

func _initialize():
	call_deferred("run")

func run():
	var effects := Effects.new()
	var particle := {"p": Vector2(10, 20), "v": Vector2(100, -40), "gravity": 90.0, "life": 1.0, "max": 1.0, "size": 3.0, "color": Color.RED}
	var particles: Array = [particle, {"p": Vector2.ZERO, "v": Vector2.ZERO, "gravity": 0, "life": 0.05}]
	var floats: Array = [{"p": Vector2(5, 7), "text": "+3", "life": 2.0, "max": 2.0, "color": Color.GREEN}, {"life": 0.05}]
	var ripples: Array = [{"p": Vector2(20, 30), "radius": 100.0, "color": Color.BLUE, "life": 0.55, "max": 0.55}, {"life": 0.05}]
	var bolt := {"start": Vector2(100, 200), "end": Vector2(300, 200), "life": 0.5, "max": 1.0, "color": Color.YELLOW}
	var bolts: Array = [bolt, {"life": 0.05}]
	effects.advance(0.1, particles, floats, ripples, bolts)
	assert(particles.size() == 1 and floats.size() == 1 and ripples.size() == 1 and bolts.size() == 1)
	assert(is_same(particles[0], particle), "Advance preserves record identity for replay consumers")
	assert(particle.p.is_equal_approx(Vector2(20, 16)), "Position uses pre-gravity velocity")
	assert(particle.v.is_equal_approx(Vector2(100, -31) * pow(0.985, 6)), "Gravity precedes velocity damping")
	assert(is_equal_approx(particle.life, 0.9) and is_equal_approx(floats[0].life, 1.9))
	assert(is_equal_approx(ripples[0].life, 0.45) and is_equal_approx(bolt.life, 0.4))
	var snapshot := [particles, floats, ripples, bolts].duplicate(true)
	effects.advance(0.0, particles, floats, ripples, bolts)
	assert([particles, floats, ripples, bolts] == snapshot)
	var middle := {"start": Vector2(100, 200), "end": Vector2(300, 200), "life": 0.5, "max": 1.0}
	assert(Effects.bolt_position(middle).is_equal_approx(Vector2(200, 100)))
	assert(Effects.bolt_position(middle, 1.0).is_equal_approx(middle.start), "Trails clamp to the launch point")
	var rising := {"p": Vector2(50, 60), "life": 0.25, "max": 1.0}
	var pose := Effects.float_pose(rising, Vector2(3, -2))
	assert(pose.origin.is_equal_approx(Vector2(53, 52.75)))
	assert(pose.get_scale().is_equal_approx(Vector2.ONE * 0.88))
	var canvas := Canvas.new()
	canvas.particles = particles
	canvas.floats = floats
	canvas.ripples = ripples
	canvas.bolts = bolts
	root.add_child(canvas)
	await process_frame
	await process_frame
	assert(canvas.passes == ["back", "front"], "Only the external pipeline schedules effect passes")
	assert(canvas.primitives.calls.size() == 2)
	assert(canvas.primitives.calls[0][0] == &"glow")
	assert(canvas.primitives.calls[1] == [&"text", canvas.resources, "+3", Vector2(0, 12), 32, Color.GREEN])
	assert([particles, floats, ripples, bolts] == snapshot, "Rendering must not advance or mutate effect data")
	var shared_canvas := Canvas.new()
	shared_canvas.primitives = Primitives.new()
	var resources := Resources.new()
	resources.body_font = load("res://assets/title.ttf")
	resources.title_font = resources.body_font
	resources.stat_font = resources.body_font
	shared_canvas.resources = resources
	shared_canvas.particles = particles
	shared_canvas.floats = floats
	shared_canvas.ripples = ripples
	shared_canvas.bolts = bolts
	root.add_child(shared_canvas)
	await process_frame
	await process_frame
	assert(shared_canvas.passes == ["back", "front"], "The production primitive interface renders both passes")
	shared_canvas.queue_free()
	effects.advance(3.0, particles, floats, ripples, bolts)
	assert(particles.is_empty() and floats.is_empty() and ripples.is_empty() and bolts.is_empty())
	canvas.queue_free()
	await process_frame
	print("TRANSIENT_EFFECTS_VIEW_PASS particle integration, independent lifetimes, replay identity, trajectory/text poses, ordered passes and read-only drawing")
	quit()
