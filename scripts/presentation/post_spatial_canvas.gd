extends Node2D
## This authored canvas owns the composite draw pass, including the 2D fallback.
const State = preload("res://scripts/presentation/post_spatial_render_state.gd")
const Hooks = preload("res://scripts/presentation/post_spatial_draw_hooks.gd")
const Renderer = preload("res://scripts/presentation/post_spatial_renderer.gd")
const Primitives = preload("res://scripts/presentation/draw_primitives.gd")
const Resources = preload("res://scripts/presentation/draw_resources.gd")
const Effects = preload("res://scripts/presentation/transient_effects_view.gd")
var view: State
var hooks := Hooks.new()
var primitives := Primitives.new()
var resources := Resources.new()
var effects := Effects.new()
var renderer := Renderer.new()
signal view_requested

func _draw() -> void:
	draw_to(self)

func draw_to(target: CanvasItem) -> void:
	view_requested.emit()
	if view != null:
		renderer.draw_post_spatial(target, view, primitives, resources, hooks, effects)
