extends Resource
## Final screen-space unit facts. Renderers never receive an entity or rules.
class SleepGlyph extends RefCounted:
	var origin := Vector2.ZERO
	var angle := 0.0
	var scale_factor := 1.0
	var alpha := 0.0

var body_visible := false
var status_visible := false
var has_spatial_body := false
var origin := Vector2.ZERO
var angle := 0.0
var scale_factor := 1.0
var reset_offset := Vector2.ZERO
var ready_glow_visible := false
var ready_glow_texture: Texture2D
var ready_glow_rect := Rect2()
var selected_outline_visible := false
var target_outline_visible := false
var target_radii := Vector2.ZERO
var target_hovered := false
var taunt_visible := false
var taunt_texture: Texture2D
var frame_texture: Texture2D
var portrait_index := -1
var portrait_fallback := Color.WHITE
var flash := 0.0
var frozen_visible := false
var attack_label_visible := false
var health_label_visible := false
var status_labels_visible := false
var attack_text := ""
var health_text := ""
var health_color := Color.WHITE
var deathrattle_visible := false
var sleep_glyphs: Array[SleepGlyph] = []
