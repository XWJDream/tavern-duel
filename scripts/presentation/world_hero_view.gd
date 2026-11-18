extends Resource
const Tooltip = preload("res://scripts/presentation/world_tooltip_view.gd")
## Already selected assets and visibility. No entity or targeting rules are retained.
@export var visible := false
@export var position := Vector2.ZERO
@export var body_visible := true
@export var details_visible := true
@export var portrait_texture: Texture2D
@export var frame_texture: Texture2D
@export var target_outline_visible := false
@export var health_text := ""
@export var power_position := Vector2.ZERO
@export var power_ready := false
@export var power_portrait_visible := false
@export var power_portrait_index := 0
@export var power_frame_texture: Texture2D
@export var power_cost_text := ""
@export var secret_texture: Texture2D
@export var tooltip: Tooltip = Tooltip.new()
