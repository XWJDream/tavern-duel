extends SceneTree
const Renderer = preload("res://scripts/presentation/unit_renderer.gd")
const State = preload("res://scripts/presentation/unit_view_state.gd")
const Primitives = preload("res://scripts/presentation/draw_primitives.gd")
const Resources = preload("res://scripts/presentation/draw_resources.gd")

class Probe extends Primitives:
	var events: Array[String] = []
	func ellipse(_target, _center, _radii, _color): events.append("ellipse")
	func arc_ellipse(_target, _center, _radii, _color, _width): events.append("arc")
	func portrait(_target, _resources, _index, _rect, _fallback): events.append("portrait")
	func attack_badge(_target, _resources, _position, _radius, _text): events.append("attack_badge")
	func health_badge(_target, _resources, _position, _radius, _text, _color = Color.WHITE): events.append("health_badge")
	func stat_text(_target, _resources, text_value, _position, _size, _color): events.append("number:" + str(text_value))
	func text(_target, _resources, text_value, _position, _size, _color, _center = false, _serif = false): events.append("text:" + str(text_value))

class Surface extends Node2D:
	var draw_pass: Callable
	func _draw():
		if draw_pass.is_valid(): draw_pass.call(self)

func _initialize(): call_deferred("run")

func frame(surface: Surface, callback: Callable):
	surface.draw_pass = callback
	surface.queue_redraw()
	await process_frame
	await process_frame

func run():
	var renderer := Renderer.new()
	var resources := Resources.new()
	var texture := ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGBA8))
	var font: Font = load("res://assets/title.ttf")
	resources.bind(font, font, font, {}, [texture])
	var view := State.new()
	view.body_visible = true
	view.status_visible = true
	view.origin = Vector2(800, 480)
	view.angle = 0.1
	view.scale_factor = 0.9
	view.reset_offset = Vector2(3, -2)
	view.ready_glow_visible = true
	view.ready_glow_texture = texture
	view.ready_glow_rect = Rect2(-90, -97.2, 180, 201.6)
	view.selected_outline_visible = true
	view.target_outline_visible = true
	view.target_radii = Vector2(80, 103)
	view.target_hovered = true
	view.taunt_visible = true
	view.taunt_texture = texture
	view.frame_texture = texture
	view.portrait_index = 0
	view.flash = 0.4
	view.frozen_visible = true
	view.attack_label_visible = true
	view.health_label_visible = true
	view.status_labels_visible = true
	view.attack_text = "3"
	view.health_text = "2"
	view.health_color = Color("ffb5a0")
	view.deathrattle_visible = true
	var glyph := State.SleepGlyph.new()
	glyph.origin = Vector2(840, 420)
	glyph.angle = -0.11
	glyph.scale_factor = 0.62
	glyph.alpha = 0.5
	view.sleep_glyphs.append(glyph)
	var probe := Probe.new()
	var surface := Surface.new()
	root.add_child(surface)
	var shadow := func(target: CanvasItem):
		assert(target == surface)
		probe.events.append("shadow")
	var before := var_to_bytes([view.origin, view.angle, view.scale_factor, view.attack_text, view.health_text, glyph.origin, glyph.alpha])
	await frame(surface, func(target):renderer.render_unit(target, view, probe, resources, shadow))
	assert(probe.events == ["shadow", "arc", "arc", "arc", "ellipse", "portrait", "ellipse", "ellipse", "attack_badge", "health_badge", "text:☠"], "Shadow, ready/selection/target overlays, body, flash/ice, badges, then status")
	assert(var_to_bytes([view.origin, view.angle, view.scale_factor, view.attack_text, view.health_text, glyph.origin, glyph.alpha]) == before)
	probe.events.clear()
	view.has_spatial_body = true
	await frame(surface, func(target):renderer.render_unit(target, view, probe, resources, shadow))
	assert(probe.events == ["shadow", "arc", "arc", "arc"], "Spatial body preserves shadow/interaction overlays and suppresses 2D body/status")
	probe.events.clear()
	await frame(surface, func(target):renderer.render_status(target, view, probe, resources))
	assert(probe.events == ["ellipse", "number:3", "number:2", "text:☠"])
	probe.events.clear()
	view.status_labels_visible = false
	await frame(surface, func(target):renderer.render_status(target, view, probe, resources))
	assert(probe.events == ["ellipse", "text:☠"], "Native actor labels suppress compatibility numbers independently of status")
	probe.events.clear()
	view.body_visible = false
	view.status_visible = false
	await frame(surface, func(target):
		renderer.render_unit(target, view, probe, resources, shadow)
		renderer.render_status(target, view, probe, resources))
	assert(probe.events.is_empty(), "Source/hidden units render no shadow, body or status")
	view.body_visible = true
	view.status_visible = true
	view.has_spatial_body = false
	view.status_labels_visible = true
	# Exercise every real primitive and texture/glyph command without a match.
	await frame(surface, func(target):
		renderer.render_unit(target, view, Primitives.new(), resources)
		renderer.render_status(target, view, Primitives.new(), resources))
	assert(var_to_bytes([view.origin, view.angle, view.scale_factor, view.attack_text, view.health_text, glyph.origin, glyph.alpha]) == before)
	surface.queue_free()
	await process_frame
	print("UNIT_RENDERER_PASS shadow-first body order, independent status/native-label gates, hidden suppression, sleep glyphs and immutable real headless drawing")
	quit()
