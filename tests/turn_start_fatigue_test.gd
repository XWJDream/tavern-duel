extends SceneTree

class TurnBanner extends Node:
	var timeline = preload("res://scripts/native_turn_timeline.gd").new()
	func show_original(): timeline.start()
	func cancel_original(): timeline.cancel()

func _initialize():
	call_deferred("_run")

func _run():
	var game = load("res://scripts/game.gd").new()
	root.add_child(game)
	game.set_process(false)
	var banner := TurnBanner.new()
	game.add_child(banner)
	game.native_turn_banner = banner
	for mode in ["normal", "practice"]:
		for side in [0, 1]:
			for starting_hp in [1, 2]:
				game.start_match(mode, 0, 5834)
				game.flow.phase = "playing"
				game.player_turn = side == 1
				game.deck.clear()
				game.enemy_deck.clear()
				game.health[side] = starting_hp
				banner.show_original()
				var serial: int = banner.timeline.serial
				if side == 0: game._begin_player_turn()
				else: game.end_turn()
				assert(game.health[side] == starting_hp - 1 and game.fatigue[side] == 1)
				assert(game.game_over == (starting_hp == 1))
				if game.game_over:
					assert(banner.timeline.serial == serial and not banner.timeline.running)
					assert(game.banner_time == 0 and not game.native_banner_pending)
				elif side == 0:
					assert(banner.timeline.serial == serial + 1 and banner.timeline.running)
					assert(game.banner_time > 0 and game.flow.accepts_actions())
	await root.get_node("SoundManager").shutdown_audio()
	game.queue_free()
	await process_frame
	await process_frame
	print("TURN_START_FATIGUE_PASS")
	quit()
