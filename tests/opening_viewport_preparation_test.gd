extends SceneTree

const Opening = preload("res://scripts/native_opening_presentation.gd")

class Host extends Node:
	var world_canvas := Node2D.new()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var host := Host.new()
	root.add_child(host)
	host.add_child(host.world_canvas)
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://original_board/references/minimum_scene_config.json"))
	for stop_after_main in [true, false]:
		var opening := Opening.new()
		host.add_child(opening)
		opening.begin_setup(host)
		opening.camera_config = config
		opening.preparation = Opening.Preparation.VIEWPORTS
		assert(not opening.prepare_step())
		assert(opening.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED and not opening.sprite.visible)
		assert(opening.tooltip_viewport == null)
		if not stop_after_main:
			assert(not opening.prepare_step())
			assert(opening.preparation == Opening.Preparation.WELD)
			assert(opening.tooltip_viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED and not opening.tooltip_sprite.visible)
			opening._set_tooltip_active(true)
			assert(not opening.tooltip_sprite.visible)
			assert(opening.tooltip_transmission.transmission_view.render_target_update_mode == SubViewport.UPDATE_DISABLED)
		opening.dispose()
		opening.free()
		await process_frame
		assert(host.world_canvas.get_child_count() == 0)
	host.free()
	print("OPENING_VIEWPORT_PREPARATION_PASS")
	quit()
