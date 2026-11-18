extends Resource
const CardView = preload("res://scripts/presentation/card_view_state.gd")
@export var reset_offset := Vector2.ZERO
@export var card_view: CardView
@export var has_shell := false
@export var shell_transform := Transform2D.IDENTITY
@export var shell_texture: Texture2D
@export var texture_tint := Color.WHITE
@export var polygon_tint := Color.WHITE
@export var shell_outline := PackedVector2Array()
@export var has_impact := false
@export var impact_position := Vector2.ZERO
@export var impact_fraction := 0.0
