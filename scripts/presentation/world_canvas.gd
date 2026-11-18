extends Node2D
## Scene-owned draw lifecycle; only presentation data crosses into this canvas.
const State = preload("res://scripts/presentation/world_render_state.gd")
const Hooks = preload("res://scripts/presentation/world_draw_hooks.gd")
const Renderer = preload("res://scripts/presentation/world_renderer.gd")
const Primitives = preload("res://scripts/presentation/draw_primitives.gd")
var view: State
var hooks := Hooks.new()
var primitives := Primitives.new()
var renderer := Renderer.new()
signal view_requested

func _draw() -> void:
	view_requested.emit()
	if view != null:
		renderer.draw_world(self, view, primitives, hooks)
