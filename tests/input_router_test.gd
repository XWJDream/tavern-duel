extends SceneTree
const RouterScene = preload("res://scenes/input/input_router.tscn")

var events: Array = []
var release_state: Dictionary = {}
var cancel_state: Dictionary = {}
var shortcuts: Array[StringName] = []

func _initialize():
	call_deferred("run")

func touch(position: Vector2, index: int = 0, pressed: bool = true) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.position = position
	event.index = index
	event.pressed = pressed
	return event

func run():
	var router = RouterScene.instantiate()
	root.add_child(router)
	router.pointer_pressed.connect(func(position, finger):events.append([&"press", position, finger]))
	router.pointer_moved.connect(func(position, finger):events.append([&"move", position, finger]))
	router.pointer_released.connect(func(position, finger):
		events.append([&"release", position, finger])
		release_state = {"index": router.active_touch_index, "down": router.pointer_down})
	router.pointer_cancelled.connect(func(position, finger):
		events.append([&"cancel", position, finger])
		cancel_state = {"index": router.active_touch_index, "down": router.pointer_down})
	router.shortcut_requested.connect(func(action):shortcuts.append(action))
	root.size = Vector2i(1600, 900)
	root.content_scale_size = Vector2i(1600, 900)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	await process_frame
	assert(router.route_event(touch(Vector2(700, 850))))
	assert(router.active_touch_index == 0 and router.touch_input_active and router.pointer_down)
	assert(not router.route_event(touch(Vector2(900, 850), 1)))
	var other_drag := InputEventScreenDrag.new()
	other_drag.index = 1
	assert(not router.route_event(other_drag) and events.size() == 1)
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	assert(not router.route_event(mouse), "A real mouse must not steal an active finger")
	assert(router.route_event(touch(Vector2(700, 700), 0, false)))
	assert(release_state == {"index": 0, "down": false})
	assert(router.active_touch_index == -1 and not router.pointer_down)
	mouse.device = InputEvent.DEVICE_ID_EMULATION
	assert(not router.route_event(mouse), "The mouse echo remains suppressed after touch release")
	var presses := events.size()
	var cancelled := touch(Vector2(600, 800), 4, false)
	cancelled.canceled = true
	router.route_event(touch(Vector2(600, 800), 4))
	router.route_event(cancelled)
	assert(events.size() == presses + 2 and events.back()[0] == &"cancel")
	assert(not router.pointer_down and router.active_touch_index == -1)
	for output in [Vector2i(800, 450), Vector2i(1600, 900), Vector2i(2400, 1080), Vector2i(3200, 1800)]:
		root.size = output
		await process_frame
		var to_viewport := root.get_stretch_transform().affine_inverse()
		var start := Vector2(500, 400)
		router.route_event(touch(to_viewport * start))
		assert(router.touch_press_window_position.is_equal_approx(start))
		for delta in [Vector2(0, -19), Vector2(240, 0), Vector2(240, -79), Vector2(0, -80), Vector2(0, -81), Vector2(0, 120)]:
			assert(router.touch_grab_allowed(to_viewport * (start + delta)) == (delta.y < -80))
		router.reset_touch_origin_y(to_viewport * Vector2(620, 350))
		assert(router.touch_press_window_position.is_equal_approx(Vector2(500, 350)))
		assert(not router.touch_grab_allowed(to_viewport * Vector2(620, 270)))
		assert(router.touch_grab_allowed(to_viewport * Vector2(620, 269)))
		router.reset_pointer()
	assert(not router.mouse_drag_allowed(Vector2(107, 100), Vector2(100, 100)))
	assert(router.mouse_drag_allowed(Vector2(108, 100), Vector2(100, 100)))
	mouse.device = 0
	router.allow_mouse_input = false
	assert(not router.route_event(mouse), "Mobile platform policy rejects desktop mouse events")
	router.allow_mouse_input = true
	assert(router.route_event(mouse) and not router.touch_input_active and router.pointer_down)
	mouse.pressed = false
	router.route_event(mouse)
	assert(not router.pointer_down and events.back()[0] == &"release")
	for keycode in [KEY_ESCAPE, KEY_SPACE, KEY_H, KEY_M, KEY_B, KEY_EQUAL, KEY_PLUS, KEY_KP_ADD, KEY_MINUS, KEY_KP_SUBTRACT, KEY_BRACKETLEFT, KEY_BRACKETRIGHT, KEY_R, KEY_F12]:
		var key_event := InputEventKey.new()
		key_event.pressed = true
		key_event.keycode = keycode
		assert(router.route_event(key_event))
	assert(shortcuts == [&"cancel", &"end_turn", &"help", &"toggle_sfx", &"toggle_music", &"music_up", &"music_up", &"music_up", &"music_down", &"music_down", &"sfx_down", &"sfx_up", &"restart", &"screenshot"])
	var count := events.size()
	router.blocked = true
	assert(events.size() == count, "Blocking an idle router must not emit a cancellation")
	assert(router.route_event(touch(Vector2.ZERO)) and events.size() == count)
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	assert(router.route_event(key) and shortcuts.back() == &"cancel")
	router.blocked = false
	var press_position := Vector2(120, 340)
	var move_position := Vector2(170, 210)
	router.route_event(touch(press_position, 6))
	var move := InputEventScreenDrag.new()
	move.index = 6
	move.position = move_position
	router.route_event(move)
	# An ignored second finger must not replace the cancellation coordinates.
	router.route_event(touch(Vector2(900, 850), 7))
	count = events.size()
	router.blocked = true
	assert(events.size() == count + 1 and events.back() == [&"cancel", move_position, true])
	assert(cancel_state == {"index": 6, "down": false})
	assert(router.active_touch_index == -1 and not router.pointer_down)
	router.blocked = true
	assert(events.size() == count + 1, "Repeated blocking must not repeat cancellation")
	router.route_event(touch(move_position, 6, false))
	assert(events.size() == count + 1, "The blocked release must not dispatch another action")
	router.blocked = false
	router.route_event(touch(press_position, 7))
	assert(router.active_touch_index == 7 and router.pointer_down)
	count = events.size()
	router.input_enabled = false
	assert(events.size() == count, "Shutdown clears ownership without dispatching game cancellation")
	assert(router.active_touch_index == -1 and not router.pointer_down)
	var shortcut_count := shortcuts.size()
	assert(not router.route_event(key) and shortcuts.size() == shortcut_count)
	# The same gate cancels a held mouse using its latest accepted coordinates.
	router.input_enabled = true
	mouse.position = press_position
	mouse.pressed = true
	router.route_event(mouse)
	var motion := InputEventMouseMotion.new()
	motion.position = move_position
	router.route_event(motion)
	router.blocked = true
	assert(events.back() == [&"cancel", move_position, false] and not router.pointer_down)
	assert(cancel_state == {"index": -1, "down": false})
	# Exercise scene-owned _unhandled_input and event consumption, not only the
	# direct injection method used by compatibility fixtures.
	router.input_enabled = true
	router.blocked = false
	key.keycode = KEY_H
	root.push_input(key)
	assert(shortcuts.size() == shortcut_count + 1 and shortcuts.back() == &"help")
	assert(root.is_input_handled())
	router.queue_free()
	await process_frame
	print("INPUT_ROUTER_PASS semantic events, finger ownership, cancellation order, emulation filter, window thresholds, shortcuts, loading interruption, silent shutdown and scene delivery")
	quit()
