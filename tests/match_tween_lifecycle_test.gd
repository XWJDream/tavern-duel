extends SceneTree

func _initialize():
	call_deferred("run")

func run():
	var unrelated := root.create_tween()
	unrelated.tween_interval(60.0)
	var game = load("res://main.tscn").instantiate()
	game.startup_mode = "practice"
	root.add_child(game)
	game.set_process(false)
	assert(unrelated.is_valid(), "Starting a match must preserve unrelated UI tweens")
	var callbacks := {"resolved": false}
	var old_match: Tween = game._create_match_tween()
	old_match.tween_interval(0.01)
	old_match.tween_callback(func():callbacks.resolved = true)
	game.start_match("practice")
	assert(not old_match.is_valid(), "Restart cancels pending old-match resolution")
	assert(unrelated.is_valid(), "Restart must preserve unrelated UI tweens")
	var departing: Tween = game._create_match_tween()
	departing.tween_interval(60.0)
	game.queue_free()
	await process_frame
	await process_frame
	assert(not departing.is_valid(), "Leaving the match cancels its pending tweens")
	assert(not callbacks.resolved, "Old match callbacks must never resolve after restart")
	assert(unrelated.is_valid(), "Leaving the match must preserve unrelated UI tweens")
	unrelated.kill()
	await root.get_node("SoundManager").shutdown_audio()
	print("MATCH_TWEEN_LIFECYCLE_PASS match start/restart/exit preserve unrelated tweens and cancel stale callbacks")
	quit()
