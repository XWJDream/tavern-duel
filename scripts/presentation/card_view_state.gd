extends Resource
## A fully resolved legacy card face. Asset IDs and match visibility decisions
## are adapter concerns; the renderer consumes only these presentation facts.
@export var visible := false
@export var transform := Transform2D.IDENTITY
@export var reset_offset := Vector2.ZERO
@export var cached_texture: Texture2D
@export var is_minion := false
@export var portrait_texture: Texture2D
@export var portrait_fallback := Color.WHITE
@export var frame_texture: Texture2D
@export var frame_tint := Color.WHITE
@export var missing_frame := false
@export var missing_portrait := false
@export var name_texture: Texture2D
@export var title := ""
@export var description := PackedStringArray()
@export var has_race := false
@export var race_texture: Texture2D
@export var race_text := ""
@export var cost_text := ""
@export var attack_text := ""
@export var health_text := ""
