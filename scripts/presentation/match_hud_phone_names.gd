extends Node2D
## Compatibility artwork adapter: consumes only explicit HUD view data.
const State = preload("res://scripts/presentation/match_hud_state.gd")
const Banners = preload("res://scripts/native_phone_name_banner.gd")
var renderer := Banners.new()
var _key: Array = []
var _draw_offset := Vector2.ZERO

func apply_state(view: State) -> void:
 visible = view.phone_names_visible and not view.phone_name_mode.is_empty()
 if not visible: return
 var key := [view.phone_name_mode, view.friendly_name, view.opponent_name, view.friendly_class, view.opponent_class, view.canvas_size, view.presentation_offset]
 if key == _key: return
 _key = key
 _draw_offset = -view.presentation_offset
 renderer.prepare(view.phone_name_mode, {"friendly":view.friendly_name,"opponent":view.opponent_name}, view.canvas_size, {"friendly":view.friendly_class,"opponent":view.opponent_class})
 queue_redraw()

func _draw() -> void:
 renderer.draw(self, _draw_offset)
