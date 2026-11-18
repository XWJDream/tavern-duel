extends RefCounted
const State = preload("res://scripts/presentation/unit_view_state.gd")
const Primitives = preload("res://scripts/presentation/draw_primitives.gd")
const Resources = preload("res://scripts/presentation/draw_resources.gd")
## A synchronous 2D compatibility pass over final view data. The optional
## projected shadow operation is supplied explicitly by the composition layer.

func render_unit(target: CanvasItem, view: State, primitives: Primitives, resources: Resources, shadow := Callable()) -> void:
	if not view.body_visible:
		return
	if shadow.is_valid():
		shadow.call(target)
	target.draw_set_transform(view.origin, view.angle, Vector2.ONE * view.scale_factor)
	if view.ready_glow_visible:
		target.draw_texture_rect(view.ready_glow_texture, view.ready_glow_rect, false)
	if view.selected_outline_visible:
		primitives.arc_ellipse(target, Vector2.ZERO, Vector2(65, 80), Color(1, 0.78, 0.36, 0.9), 3)
	if view.target_outline_visible:
		primitives.arc_ellipse(target, Vector2.ZERO, view.target_radii + Vector2(2, 2), Color(1, 0.55, 0.1, 0.22), 8)
		primitives.arc_ellipse(target, Vector2.ZERO, view.target_radii, Color(1, 0.76, 0.29, 0.95 if view.target_hovered else 0.76), 3)
	if view.has_spatial_body:
		target.draw_set_transform(view.reset_offset)
		return
	if view.taunt_visible:
		target.draw_texture_rect(view.taunt_texture, Rect2(-100, -108, 200, 224), false)
	primitives.ellipse(target, Vector2(0, -1), Vector2(52, 67), Color("181d20"))
	primitives.portrait(target, resources, view.portrait_index, Rect2(-50.5, -67, 101, 132), view.portrait_fallback)
	target.draw_texture_rect(view.frame_texture, Rect2(-100, -108, 200, 224), false)
	if view.flash > 0:
		primitives.ellipse(target, Vector2.ZERO, Vector2(49, 63), Color(1, 0.94, 0.72, view.flash * 0.7))
	if view.frozen_visible:
		primitives.ellipse(target, Vector2.ZERO, Vector2(54, 69), Color(0.2, 0.7, 1, 0.3))
		_render_ice_lines(target, 0.7)
	if view.attack_label_visible:
		primitives.attack_badge(target, resources, Vector2(-40, 44), 14, view.attack_text)
	if view.health_label_visible:
		primitives.health_badge(target, resources, Vector2(40, 44), 14, view.health_text, view.health_color)
	_render_shared_status(target, view, primitives, resources)
	target.draw_set_transform(view.reset_offset)

func render_status(target: CanvasItem, view: State, primitives: Primitives, resources: Resources) -> void:
	if not view.status_visible:
		return
	target.draw_set_transform(view.origin, view.angle, Vector2.ONE * view.scale_factor)
	if view.frozen_visible:
		primitives.ellipse(target, Vector2.ZERO, Vector2(51, 67), Color(0.2, 0.7, 1, 0.22))
		_render_ice_lines(target, 0.72)
	if view.status_labels_visible and view.attack_label_visible:
		primitives.stat_text(target, resources, view.attack_text, Vector2(-34, 49), 27, Color.WHITE)
	if view.status_labels_visible and view.health_label_visible:
		primitives.stat_text(target, resources, view.health_text, Vector2(34, 49), 27, view.health_color)
	_render_shared_status(target, view, primitives, resources)
	target.draw_set_transform(view.reset_offset)

func _render_shared_status(target: CanvasItem, view: State, primitives: Primitives, resources: Resources) -> void:
	if view.deathrattle_visible:
		primitives.text(target, resources, "☠", Vector2(0, 79), 20, Color("f5e4bd"), true)
	for glyph in view.sleep_glyphs:
		target.draw_set_transform(glyph.origin, glyph.angle, Vector2.ONE * glyph.scale_factor)
		var font := resources.title_font
		var baseline := Vector2(-font.get_string_size("Z", HORIZONTAL_ALIGNMENT_LEFT, -1, 23).x * 0.5, 0)
		target.draw_string_outline(font, baseline, "Z", HORIZONTAL_ALIGNMENT_LEFT, -1, 23, 3, Color(0.08, 0.18, 0.035, glyph.alpha * 0.8))
		target.draw_string(font, baseline, "Z", HORIZONTAL_ALIGNMENT_LEFT, -1, 23, Color(0.60, 0.91, 0.24, glyph.alpha))

static func _render_ice_lines(target: CanvasItem, alpha: float) -> void:
	for i in range(6):
		var direction := Vector2(cos(i * PI / 3), sin(i * PI / 3))
		target.draw_line(-direction * 43, direction * 43, Color(0.7, 0.95, 1, alpha), 2, true)
