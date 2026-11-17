extends SceneTree

func _initialize():
	call_deferred("run")

func prepare(game):
	game.start_match("practice")
	game.player_turn = false
	game.enemy_mana = 10
	game.enemies.clear()
	game.allies.clear()
	game.enemy_hand.clear()
	game.flow.random.seed = 8372

func run():
	var game = load("res://scripts/game.gd").new()
	game.startup_mode = "practice"
	root.add_child(game)
	game.set_process(false)
	prepare(game)
	game.enemy_hand = ["CS2_120"]
	var cost: int = game.definitions.CS2_120.cost
	game._ai_action()
	assert(game.enemy_hand.is_empty() and game.enemies.size() == 1)
	assert(game.enemy_mana == 10 - cost and is_equal_approx(game.ai_timer, 1.1))
	assert(game.native_summon.instances.size() == 1)
	prepare(game)
	game.enemy_hand = ["CS2_029"]
	cost = game.definitions.CS2_029.cost
	game._ai_action()
	assert(game.enemy_hand.is_empty() and game.enemy_mana == 10 - cost)
	assert(game.busy and is_equal_approx(game.ai_timer, 1.1))
	assert(game.native_combat.instances.size() == 1)
	prepare(game)
	var attacker: Dictionary = game._new_unit("CS2_120", 1, Vector2(800, 340))
	attacker.ready = true
	attacker.summoning_sick = false
	game.enemies.append(attacker)
	game._ai_action()
	assert(game.busy and is_equal_approx(game.ai_timer, 0.85))
	assert(game.native_combat.instances.size() == 1)
	prepare(game)
	game.flow.mode = "normal"
	game.enemy_mana = 2
	game.enemy_deck = ["CS2_120"]
	game._ai_action()
	assert(game.flow.enemy_power_used and game.enemy_mana == 0)
	assert(game.busy and game.health[1] == 30 and game.enemy_hand.is_empty())
	game.native_combat.advance(10.0)
	assert(game.health[1] == 28 and game.enemy_hand == ["CS2_120"])
	assert(is_equal_approx(game.ai_timer, 1.0))
	prepare(game)
	game.enemy_mana = 0
	game._ai_action()
	assert(game.player_turn and game.turn == 2)
	var decisions: Array = []
	for seed_value in [7, 37, 3001, 8372, 255130, 5834]:
		prepare(game)
		game.flow.random.seed = seed_value
		var unit: Dictionary = game._new_unit("CS2_120", 1, Vector2(800, 340))
		unit.ready = true
		unit.summoning_sick = false
		game.enemies.append(unit)
		game.allies = [game._new_unit("CS2_120", 0, Vector2(710, 496)), game._new_unit("CS2_120", 0, Vector2(890, 496))]
		game._ai_action()
		assert(game.native_combat.instances.size() == 1)
		var target: Dictionary = game.native_combat.instances[0].target
		assert(game._valid_character(target))
		decisions.append({"seed": seed_value, "target": target.type, "id": target.unit.id if target.type == "unit" else target.side, "match_rng": game.flow.random.state, "cosmetic_rng": game.rng.state})
	print("OPPONENT_ACTION_STATE_SHA256=", JSON.stringify(decisions).sha256_text())
	game.queue_free()
	await process_frame
	await root.get_node("SoundManager").shutdown_audio()
	print("OPPONENT_ACTION_COMMIT_PASS minion/spell payment, summon/combat handoff, attack rhythm, life tap and turn handoff")
	quit()
