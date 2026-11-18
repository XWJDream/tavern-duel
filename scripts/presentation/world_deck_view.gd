extends Resource
const Tooltip = preload("res://scripts/presentation/world_tooltip_view.gd")
## Deck count and mode have already been reduced to visual stack height and text.
@export var visible := false
@export var position := Vector2.ZERO
@export var stack_height := 0
@export var tooltip: Tooltip = Tooltip.new()
