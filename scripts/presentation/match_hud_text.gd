@tool
extends Label
## The parent Control marks the text baseline; its position stays editor-owned.
func _ready() -> void:
 _align_baseline()

func _notification(what: int) -> void:
 if what == NOTIFICATION_THEME_CHANGED and is_inside_tree(): _align_baseline()

func _align_baseline() -> void:
 var font := get_theme_font(&"font")
 var font_size := get_theme_font_size(&"font_size")
 offset_top = -font.get_ascent(font_size)
 offset_bottom = offset_top + font.get_height(font_size)
