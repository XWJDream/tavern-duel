extends RefCounted
## The composition boundary reduces match/card state to an ordered draw list.
const State = preload("res://scripts/presentation/post_spatial_render_state.gd")
var view := State.new()

func update(game: Node, spatial_already_drawn := false) -> State:
	view.has_spatial_layer = is_instance_valid(game.spatial_view)
	var composite=game.get("native_transmission")
	view.spatial_texture=null
	if view.has_spatial_layer and not spatial_already_drawn:
		view.spatial_texture=composite.get_color_texture() if is_instance_valid(composite) else game.spatial_view.get_texture()
	view.spatial_rect = Rect2(-game.presentation_offset, game.presentation_size) if game.source_projection != null else Rect2(0, 0, game.W, game.H)
	view.shake_offset = game.shake_offset
	if game.source_projection == null:
		view.units.assign(game._presentation_units())
	else:
		view.units.clear()
	view.particles = game.particles
	view.floats = game.floats
	view.ripples = game.ripples
	view.bolts = game.bolts
	view.card_entries.clear()
	if is_instance_valid(game.spatial_scene):
		return view
	if not game.pending_battlecry.is_empty():
		var preview: Dictionary = game.cards[game.pending_battlecry.index].duplicate()
		preview.pos = game.pending_battlecry.pos
		preview.scale = 0.72
		preview.angle = 0
		preview.lift = 20
		_append(preview, -3)
	for i in game.cards.size():
		var card: Dictionary = game.cards[i]
		if (game.pending_battlecry.is_empty() or i != game.pending_battlecry.index) and i != game.hover_card and i != game.drag_index and not card.get("drawing", false) and not card.get("returning", false):
			_append(card, i)
	if game.hover_card >= 0 and game.hover_card < game.cards.size() and game.hover_card != game.drag_index:
		_append(game.cards[game.hover_card], game.hover_card)
	for card in game.cards:
		if card.get("drawing", false) or card.get("returning", false):
			_append(card, -1)
	if game.drag_index >= 0 and game.drag_index < game.cards.size():
		_append(game.cards[game.drag_index], game.drag_index)
	return view

func _append(card: Dictionary, index: int) -> void:
	view.card_entries.append({"card": card, "index": index})
