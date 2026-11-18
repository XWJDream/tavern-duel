extends Control
## A desktop nameplate. The scene owns its polygon, text inset and baseline.
@export var wide_width := 138.0
@onready var _background: Polygon2D = $Background
@onready var _text_anchor: Control = $TextBaseline
@onready var text_label: Label = $TextBaseline/Text
var _regular_width := 112.0
var _regular_polygon := PackedVector2Array()
var _wide := false

func _ready() -> void:
 _regular_width = size.x
 _regular_polygon = _background.polygon.duplicate()

func apply_name(value: String, font: Font, wide: bool) -> void:
 if text_label.text != value: text_label.text = value
 if text_label.get_theme_font(&"font") != font: text_label.add_theme_font_override(&"font", font)
 if _wide == wide: return
 _wide = wide
 var width := wide_width if wide else _regular_width
 size.x = width
 _text_anchor.size.x = width - _text_anchor.position.x * 2.0
 var polygon := _regular_polygon.duplicate()
 for i in polygon.size():
  if polygon[i].x > _regular_width * 0.5: polygon[i].x += width - _regular_width
 _background.polygon = polygon
