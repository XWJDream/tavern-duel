extends RefCounted
## Compatibility shadows consume visual records and shared geometry only.
## No match state, rules, clocks, random numbers or retained draw targets.
const Geometry = preload("res://scripts/presentation/card_geometry.gd")
const Primitives = preload("res://scripts/presentation/draw_primitives.gd")

func draw_card(target: CanvasItem, card: Dictionary, geometry: Geometry, offset: Vector2) -> void:
	var pose := geometry.card_shadow_pose(card)
	target.draw_set_transform(pose.center + offset)
	var alpha := 1.0 - pow(1.0 - pose.opacity, 1.0 / Geometry.GROUND_SHADOW_LAYERS)
	for layer in range(Geometry.GROUND_SHADOW_LAYERS, 0, -1):
		var spread: float = pose.softness * (2.0 * float(layer - 1) / float(Geometry.GROUND_SHADOW_LAYERS - 1) - 1.0)
		target.draw_colored_polygon(geometry.projected_card_outline(pose, spread), Color(Geometry.GROUND_SHADOW_COLOR, alpha))
	target.draw_set_transform(offset)

static func unit_mesh_eligible(unit: Dictionary, pose: Dictionary, enabled: bool = true) -> bool:
	return enabled and float(unit.get("lift", 0.0)) == 0.0 and float(unit.get("scale", 1.0)) == 1.0 and pose.radii == Vector2(49, 61) and pose.softness == 2.0

func draw_unit(target: CanvasItem, unit: Dictionary, geometry: Geometry, primitives: Primitives, offset: Vector2, mesh_enabled: bool = true) -> void:
	if unit.get("native_summon_hidden", false) or unit.has("native_summon_position") or unit.get("hidden", false): return
	var pose := geometry.unit_shadow_pose(unit)
	target.draw_set_transform(pose.center + offset, pose.angle)
	var alpha := 1.0 - pow(1.0 - pose.opacity, 1.0 / Geometry.GROUND_SHADOW_LAYERS)
	var cached := unit_mesh_eligible(unit, pose, mesh_enabled)
	for layer in range(Geometry.GROUND_SHADOW_LAYERS, 0, -1):
		if cached:
			target.draw_mesh(geometry.unit_shadow_mesh(layer), null, Transform2D.IDENTITY, Color(Geometry.GROUND_SHADOW_COLOR, alpha))
		else:
			var spread: float = pose.softness * float(layer) / Geometry.GROUND_SHADOW_LAYERS
			primitives.ellipse(target, Vector2.ZERO, pose.radii + Vector2.ONE * spread, Color(Geometry.GROUND_SHADOW_COLOR, alpha))
	target.draw_set_transform(offset)

func draw_hand(target: CanvasItem, cards: Array, excluded_index: int, dragged_index: int, geometry: Geometry, offset: Vector2) -> void:
	for i in cards.size():
		if i == excluded_index: continue
		var card: Dictionary = cards[i]
		if i == dragged_index or card.get("returning", false):
			draw_card(target, card, geometry, offset)
		else:
			var lift: float = card.get("lift", 0.0)
			target.draw_set_transform(card.pos + Vector2(7 + lift * 0.24, 8 + lift * 0.32) + offset, card.angle, Vector2.ONE * card.scale)
			for layer in range(5, 0, -1):
				if lift == 0.0:
					target.draw_mesh(geometry.hand_shadow_mesh(layer), null, Transform2D.IDENTITY, Color(0.018, 0.015, 0.012, 0.035))
				else:
					target.draw_colored_polygon(geometry.surface_outline(1 + layer * 0.018 + lift * 0.0005), Color(0.018, 0.015, 0.012, 0.035))
		target.draw_set_transform(card.pos + offset, card.angle, Vector2.ONE * card.scale)
	target.draw_set_transform(offset)
