extends RefCounted
const State = preload("res://scripts/presentation/unit_view_state.gd")
## Composition boundary only. The reusable scratch view must be consumed
## synchronously before preparing the next unit; entity dictionaries are never
## retained by the renderer or stored in the resulting view.
var _view := State.new()

func prepare(game: Node, unit: Dictionary) -> State:
	var view := _view
	view.body_visible = game.source_projection == null and not unit.get("hidden", false)
	view.status_visible = view.body_visible and not unit.get("native_summon_hidden", false)
	view.sleep_glyphs.clear()
	if not view.body_visible:
		return view
	var definition: Dictionary = game.definitions[unit.key]
	var has_highlight := is_instance_valid(game.native_highlight)
	var has_status := is_instance_valid(game.native_status)
	view.has_spatial_body = is_instance_valid(game.spatial_scene)
	view.reset_offset = game.shake_offset
	view.origin = unit.pos + Vector2(0, -unit.get("lift", 0.0)) + game.shake_offset
	view.angle = unit.rotation
	view.scale_factor = unit.scale * 0.9
	view.ready_glow_visible = game.has_attack_ready_glow(unit) and not has_highlight
	view.selected_outline_visible = game.selected_unit == unit.id and not has_highlight
	view.target_outline_visible = game._is_aiming() and game._target_is_legal({"type": "unit", "unit": unit, "pos": unit.pos}) and not has_highlight
	view.taunt_visible = definition.keyword == "嘲讽"
	view.target_radii = Vector2(80, 103) if view.taunt_visible else Vector2(68, 85)
	view.target_hovered = game.hover_unit == unit.id
	if view.ready_glow_visible:
		view.ready_glow_texture = game.sculpted_glows[1 if view.taunt_visible else 0]
		var contour_scale := 0.90 if view.taunt_visible else 0.86
		view.ready_glow_rect = Rect2(Vector2(-100, -108) * contour_scale, Vector2(200, 224) * contour_scale)
	view.taunt_texture = game.sculpted_shield
	view.frame_texture = game.sculpted_frame
	view.portrait_index = definition.art
	view.portrait_fallback = definition.color
	view.flash = unit.flash
	view.frozen_visible = unit.frozen and not has_status
	view.status_labels_visible = not view.has_spatial_body or not game.spatial_scene.pieces.get(unit.id, {}).get("native_actor", false)
	var needs_labels := not view.has_spatial_body or (view.status_visible and view.status_labels_visible)
	view.attack_label_visible = needs_labels and game._unit_label_is_visible(unit.pos + Vector2(-36, 40))
	view.health_label_visible = needs_labels and game._unit_label_is_visible(unit.pos + Vector2(36, 40))
	view.attack_text = str(unit.atk)
	view.health_text = str(maxi(0, unit.hp))
	view.health_color = Color("ffb5a0") if unit.hp < unit.max_hp else Color.WHITE
	view.deathrattle_visible = definition.get("deathrattle", "") != "" and not has_status
	if not has_status and (not view.has_spatial_body or view.status_visible) and game.has_summoning_sleep(unit):
		for sample in game.sleep_z_samples(unit):
			if sample.alpha < 0.005:
				continue
			var glyph := State.SleepGlyph.new()
			glyph.origin = view.origin + sample.pos.rotated(view.angle) * view.scale_factor
			glyph.angle = view.angle + sample.tilt
			glyph.scale_factor = view.scale_factor * sample.scale
			glyph.alpha = sample.alpha
			view.sleep_glyphs.append(glyph)
	return view
