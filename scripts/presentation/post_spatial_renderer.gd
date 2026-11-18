extends RefCounted
## Ordered composition and overlays from final view data. No match host or
## retained callbacks; each call supplies its target, resources and hooks.
const State=preload("res://scripts/presentation/post_spatial_render_state.gd")
const Hooks=preload("res://scripts/presentation/post_spatial_draw_hooks.gd")
const Primitives=preload("res://scripts/presentation/draw_primitives.gd")
const Resources=preload("res://scripts/presentation/draw_resources.gd")
const Effects=preload("res://scripts/presentation/transient_effects_view.gd")

func draw_post_spatial(target:CanvasItem,view:State,primitives:Primitives,resources:Resources,hooks:Hooks,effects:Effects)->void:
	if view.has_spatial_layer:
		target.draw_set_transform(Vector2.ZERO)
		if view.spatial_texture!=null:
			target.draw_texture_rect(view.spatial_texture,view.spatial_rect,false,Color(1,1,1,2))
		if hooks.unit_status.is_valid():
			for row in view.units:hooks.unit_status.call(target,row)
	effects.draw_back(target,primitives,resources,view.ripples,view.bolts,view.shake_offset)
	if hooks.staged_cards.is_valid():hooks.staged_cards.call(target)
	if hooks.card.is_valid():
		for entry in view.card_entries:hooks.card.call(target,entry.card,entry.index)
	target.draw_set_transform(view.shake_offset)
	if hooks.hover_type_label.is_valid():hooks.hover_type_label.call(target)
	if hooks.targeting.is_valid():hooks.targeting.call(target)
	effects.draw_front(target,primitives,resources,view.particles,view.floats,view.shake_offset)
	if hooks.flow_ui.is_valid():hooks.flow_ui.call(target)
