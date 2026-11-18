extends Node
## Hardware input ownership and gesture measurements. Positions emitted by the
## router are viewport coordinates; touch thresholds use restored window pixels.
## Card selection, hit testing and rule permissions belong to signal consumers.

signal pointer_pressed(position: Vector2, touch: bool)
signal pointer_moved(position: Vector2, touch: bool)
signal pointer_released(position: Vector2, touch: bool)
signal pointer_cancelled(position: Vector2, touch: bool)
signal shortcut_requested(action: StringName)

@export var input_enabled := true:
	set(value):
		input_enabled = value
		if not value:
			reset_pointer()
@export var allow_mouse_input := not (OS.has_feature("android") or OS.has_feature("ios"))
@export_group("Gesture thresholds")
@export_range(0.0, 100.0, 1.0) var touch_deadzone_pixels := 20.0
@export_range(0.0, 300.0, 1.0) var touch_grab_pixels := 80.0
@export_range(0.0, 50.0, 1.0) var mouse_drag_distance := 7.0

var blocked := false:
	set(value):
		if blocked == value:
			return
		blocked = value
		if blocked and (pointer_down or active_touch_index >= 0):
			var touch := active_touch_index >= 0
			pointer_down = false
			pointer_cancelled.emit(_last_pointer_position, touch)
			active_touch_index = -1
var touch_input_active := OS.has_feature("android") or OS.has_feature("ios")
var active_touch_index := -1
var pointer_down := false
var touch_press_window_position := Vector2.ZERO
var _last_pointer_position := Vector2.ZERO

const SHORTCUTS := {
	KEY_ESCAPE: &"cancel", KEY_SPACE: &"end_turn", KEY_H: &"help",
	KEY_M: &"toggle_sfx", KEY_B: &"toggle_music",
	KEY_EQUAL: &"music_up", KEY_PLUS: &"music_up", KEY_KP_ADD: &"music_up",
	KEY_MINUS: &"music_down", KEY_KP_SUBTRACT: &"music_down",
	KEY_BRACKETLEFT: &"sfx_down", KEY_BRACKETRIGHT: &"sfx_up",
	KEY_R: &"restart", KEY_F12: &"screenshot"
}

func _unhandled_input(event: InputEvent) -> void:
	if route_event(event):
		get_viewport().set_input_as_handled()

func route_event(event: InputEvent) -> bool:
	if not input_enabled:
		return false
	if blocked:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			shortcut_requested.emit(&"cancel")
		return true
	if event is InputEventKey:
		if event.pressed and SHORTCUTS.has(event.keycode):
			shortcut_requested.emit(SHORTCUTS[event.keycode])
			return true
		return false
	if event is InputEventScreenTouch:
		touch_input_active = true
		if event.pressed:
			if active_touch_index >= 0:
				return false
			active_touch_index = event.index
			touch_press_window_position = viewport_to_window(event.position)
			_last_pointer_position = event.position
			pointer_down = true
			pointer_pressed.emit(event.position, true)
		elif event.index == active_touch_index:
			_last_pointer_position = event.position
			pointer_down = false
			if event.canceled:
				pointer_cancelled.emit(event.position, true)
			else:
				pointer_released.emit(event.position, true)
			# Consumers may query finger ownership while resolving the release.
			active_touch_index = -1
		return true
	if event is InputEventScreenDrag:
		if event.index != active_touch_index:
			return false
		_last_pointer_position = event.position
		pointer_moved.emit(event.position, true)
		return true
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		if event.device == InputEvent.DEVICE_ID_EMULATION or active_touch_index >= 0 or not allow_mouse_input:
			return false
		touch_input_active = false
		if event is InputEventMouseMotion:
			_last_pointer_position = event.position
			pointer_moved.emit(event.position, false)
			return true
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_last_pointer_position = event.position
			pointer_cancelled.emit(event.position, false)
			return true
		if event.button_index != MOUSE_BUTTON_LEFT:
			return false
		_last_pointer_position = event.position
		pointer_down = event.pressed
		if event.pressed:
			pointer_pressed.emit(event.position, false)
		else:
			pointer_released.emit(event.position, false)
		return true
	return false

func viewport_to_window(position: Vector2) -> Vector2:
	return get_viewport().get_stretch_transform() * position

func touch_grab_allowed(position: Vector2) -> bool:
	var delta := viewport_to_window(position) - touch_press_window_position
	if absf(delta.x) < touch_deadzone_pixels and absf(delta.y) < touch_deadzone_pixels:
		return false
	return -delta.y > touch_grab_pixels

func mouse_drag_allowed(position: Vector2, press_position: Vector2) -> bool:
	return position.distance_to(press_position) > mouse_drag_distance

func reset_touch_origin_y(position: Vector2) -> void:
	touch_press_window_position.y = viewport_to_window(position).y

func reset_pointer() -> void:
	active_touch_index = -1
	pointer_down = false
