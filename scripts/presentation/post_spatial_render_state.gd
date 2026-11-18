extends Resource
## Final post-spatial presentation facts. The adapter owns filtering, preview
## construction and card ordering; actor/card dictionaries stay opaque here.
@export var has_spatial_layer := false
@export var spatial_texture: Texture2D
@export var spatial_rect := Rect2(0,0,1600,900)
@export var shake_offset := Vector2.ZERO
var units: Array[Dictionary] = []
## Entries contain {card: Dictionary, index: int}; negative indexes retain the
## existing preview/drawing conventions. Repeated cards are not deduplicated.
var card_entries: Array[Dictionary] = []
var particles: Array = []
var floats: Array = []
var ripples: Array = []
var bolts: Array = []
