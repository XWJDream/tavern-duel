extends Resource
## A presentation snapshot assembled by the match adapter, with no game objects.
@export var toast_visible := false
@export var toast_text := ""
@export var caption_text := ""
@export var tooltip_visible := false
@export var tooltip_title := ""
@export var tooltip_lines := PackedStringArray()
@export var result_visible := false
@export var result_title := ""
@export var desktop_names_visible := true
@export var friendly_name := "旅店法师"
@export var opponent_name := "酒馆老友"
@export var names_use_serif := false
@export var wide_nameplates := false
@export var phone_names_visible := false
@export var phone_name_mode := "" # Empty, mulligan or gameplay.
@export var friendly_class := "法师"
@export var opponent_class := "术士"
@export var canvas_size := Vector2(1600, 900)
@export var presentation_offset := Vector2.ZERO
