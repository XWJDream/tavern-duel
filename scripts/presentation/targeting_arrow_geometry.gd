extends RefCounted
## Geometry of one sampled arrow, independently testable without a CanvasItem.
var segments: Array[PackedVector2Array] = []
var shadows: Array[PackedVector2Array] = []
var highlights: Array[PackedVector2Array] = []
var head := PackedVector2Array()
var body_color := Color.WHITE
var border_color := Color.WHITE
var shadow_color := Color.WHITE
var highlight_color := Color.WHITE
var head_highlight_color := Color.WHITE
