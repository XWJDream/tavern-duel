extends SceneTree

func _initialize():call_deferred("run")

func run():
 var game = load("res://tests/touch_input_fixture.gd").new()
 root.add_child(game)
 var router = game._ensure_input_router()
 assert(router.get_parent() == game)
 var down = InputEventScreenTouch.new()
 down.position = Vector2(700,850);down.pressed = true;down.index = 2
 root.push_input(down)
 assert(game.presses == 1 and game.active_touch_index == 2 and game.mouse_down, "Scene input must submit exactly once")
 var up = InputEventScreenTouch.new()
 up.position = down.position;up.index = down.index
 root.push_input(up)
 assert(game.releases == 1 and game.active_touch_index == -1 and not game.mouse_down)
 # Direct compatibility injection uses the same component and signal adapter.
 game._unhandled_input(down)
 assert(game.presses == 2)
 game._unhandled_input(up)
 assert(game.releases == 2)
 game.native_initial_loading = true
 assert(router.blocked)
 root.push_input(down)
 assert(game.presses == 2, "Loading must swallow input before it reaches rules")
 var escape = InputEventKey.new();escape.pressed = true;escape.keycode = KEY_ESCAPE
 root.push_input(escape)
 assert(game.cancels == 0, "Loading Esc without an error must not cancel match state")
 game.native_initial_loading = false
 assert(not router.blocked)
 root.push_input(down)
 assert(game.presses == 3)
 up.canceled = true
 root.push_input(up)
 assert(game.cancels == 1 and not game.mouse_down and game.active_touch_index == -1)
 # A release swallowed by the loading gate must not strand finger ownership.
 var before_loading: int = game.presses
 var before_cancel: int = game.cancels
 root.push_input(down)
 assert(game.presses == before_loading + 1)
 game.native_initial_loading = true
 assert(game.cancels == before_cancel + 1 and game.active_touch_index == -1 and not game.mouse_down)
 up.canceled = false
 root.push_input(up)
 game.native_initial_loading = false
 down.index = 3
 root.push_input(down)
 assert(game.presses == before_loading + 2 and game.active_touch_index == 3)
 up.index = 3
 root.push_input(up)
 var before_shutdown: int = game.presses
 await game.shutdown_presentation_audio()
 assert(not router.input_enabled)
 root.push_input(down)
 game._unhandled_input(down)
 assert(game.presses == before_shutdown, "Both scene input and fixture entry must stop at shutdown")
 game.queue_free()
 await process_frame
 print("MATCH_INPUT_ROUTING_PASS one scene event, compatibility dispatch, loading gates, cancellation and shutdown")
 quit()
