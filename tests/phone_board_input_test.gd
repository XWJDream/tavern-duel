extends SceneTree

func _initialize():
	call_deferred("_run")

func _touch(game, point: Vector2, down: bool, canceled := false):
	var event := InputEventScreenTouch.new()
	event.index = 0
	event.position = game.board_to_screen(point)
	event.pressed = down
	event.canceled = canceled
	game._unhandled_input(event)

func _tap(game, point: Vector2):
	_touch(game, point, true)
	_touch(game, point, false)

func _drag(game, point: Vector2):
	var event := InputEventScreenDrag.new()
	event.index = 0
	event.position = game.board_to_screen(point)
	game._unhandled_input(event)
	game._update_interaction()
	game.native_targeting.sync_from_game()

func _check_crowded_targets(game, power: Vector2, defender: Dictionary):
	for i in 6:
		game.enemies.append(game._new_unit("CS2_182", 1, Vector2.ZERO))
	game.source_phone_layout.refresh()
	game.source_phone_layout.update_units(1.0)
	var edge := Vector2(0, -80)
	_touch(game, power, true)
	for index in [2, 3]:
		var unit: Dictionary = game.enemies[index]
		var point: Vector2 = unit.pos + edge
		assert(Geometry2D.is_point_in_polygon(point, unit.source_hit_polygon))
		_drag(game, point)
		game._process(1.0 / 60.0)
		assert(game.native_targeting.active.target.unit.id == unit.id and game.hover_unit == unit.id)
		for enemy in game.enemies:
			var glow: int = game.native_highlight.state_audit["unit:%d" % enemy.id].state
			assert(glow == (27 if enemy.id == unit.id else 26))
	game.target_queries = 0
	for frame in 120:
		game._process(1.0 / 60.0)
	assert(game.target_queries == 120, "The reticle and highlights share one enemy hit per frame")
	var minion_hp: int = defender.hp
	# The release can arrive on another target without an intervening motion event.
	_touch(game, defender.pos + edge, false)
	game.native_combat.advance(8.0)
	assert(defender.hp == minion_hp - 1 and game.enemies[3].hp == minion_hp)
	assert(game.power_used and game.mana == 1 and not game.targeting_power)

func _run():
	root.size = Vector2i(1600, 900)
	await process_frame
	preload("res://scripts/source_board_camera_policy.gd").qa_phone_platform = true
	var game = load("res://tests/phone_board_input_fixture.gd").new()
	root.add_child(game)
	game.set_process(false)
	game.flow.phase = "playing"
	game.flow.timeout_pending = false
	game.busy = false
	game.game_over = false
	game.player_turn = true
	game.cards.clear()
	game.allies.clear()
	game.enemies.clear()
	game.hero_classes[0] = "MAGE"
	game.power_used = false
	game.mana = 5
	var attacker: Dictionary = game._new_unit("CS2_182", 0, Vector2.ZERO)
	attacker.summoning_sick = false
	attacker.ready = true
	game.allies.append(attacker)
	var defender: Dictionary = game._new_unit("CS2_182", 1, Vector2.ZERO)
	game.enemies.append(defender)
	game.source_phone_layout.refresh()
	game._update_units(0.0)
	var items: Dictionary = game.source_phone_layout.snapshot.items
	var enemy_hero: Vector2 = items.opposing_hero.center
	var friendly_hero: Vector2 = items.friendly_hero.center
	var power: Vector2 = items.friendly_power.center
	var end_button: Vector2 = items.end_turn.center
	var hp: Array = game.health.duplicate()

	_touch(game, enemy_hero, true)
	game.native_highlight.sync_from_game()
	assert(game.native_highlight.state_audit["hero:1"].state == 2)
	_touch(game, enemy_hero, false)
	game.target_queries = 0
	for frame in 120:
		game.native_highlight.sync_from_game()
	assert(game.target_queries == 0 and game.native_highlight.state_audit["hero:1"].state == 1)
	game.input_router.allow_mouse_input = true
	var mouse := InputEventMouseMotion.new()
	mouse.position = game.board_to_screen(enemy_hero)
	game._unhandled_input(mouse)
	game.native_highlight.sync_from_game()
	assert(game.native_highlight.state_audit["hero:1"].state == 2)

	_touch(game, end_button, true)
	game.flow.visuals.tick(0.2)
	assert(game.flow.visuals.button_hover == 1 and game.flow.visuals.button_pressed)
	_touch(game, end_button, false, true)
	game.flow.visuals.tick(0.2)
	assert(game.flow.visuals.button_hover == 0 and game.player_turn)

	_tap(game, attacker.pos)
	assert(game.selected_unit == attacker.id)
	_tap(game, attacker.pos)
	assert(game.selected_unit == -1 and game.native_combat.prepared.is_empty())
	_tap(game, enemy_hero)
	assert(game.health == hp and attacker.ready and not game.busy)

	_touch(game, power, true)
	assert(game.targeting_power)
	game.native_highlight.sync_from_game()
	assert(game.native_highlight.state_audit["hero:0"].state == 26)
	assert(game.native_highlight.state_audit["hero:1"].state == 26)
	_touch(game, power, false)
	assert(not game.targeting_power and game._audio_spell_preview.is_empty(), "Tapping Fireblast must end aiming on release")
	var empty: Vector2 = game.source_projection.source_to_screen(Vector3(-10, .054217, -4))
	for drop in [empty, power]:
		_touch(game, power, true)
		_drag(game, enemy_hero)
		assert(game.native_targeting.active.bullseye and game.mana == 5 and not game.power_used)
		_touch(game, drop, false)
		assert(not game.targeting_power and game.native_targeting.active.is_empty() and not game.busy)
	_touch(game, power, true)
	_drag(game, attacker.pos)
	assert(game.native_targeting.active.bullseye)
	_touch(game, attacker.pos, false, true)
	_tap(game, enemy_hero)
	assert(game.mana == 5 and not game.power_used and not game.busy and game.health == hp)
	assert(game.rejections.is_empty())

	# A new finger must start on the power, even if a mouse left it selected.
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = game.board_to_screen(power)
	for down in [true, false]:
		click.pressed = down
		game._unhandled_input(click)
	assert(game.targeting_power)
	_tap(game, enemy_hero)
	assert(not game.targeting_power and not game.power_used and game.mana == 5)

	_touch(game, power, true)
	_drag(game, enemy_hero)
	_touch(game, friendly_hero, false)
	game.native_combat.advance(8.0)
	assert(game.health[0] == hp[0] - 1 and game.mana == 3 and game.power_used)
	assert(game.health[1] == hp[1] and not game.targeting_power)

	var waiting: Dictionary = game._new_unit("CS2_182", 0, Vector2.ZERO)
	waiting.summoning_sick = false
	waiting.ready = true
	game.allies.append(waiting)
	game.source_phone_layout.update_units(1.0)
	var attacker_glow := "unit:%d" % attacker.id
	var waiting_glow := "unit:%d" % waiting.id
	game.native_highlight.sync_from_game()
	assert(game.native_highlight.state_audit[waiting_glow].state == 6)
	_touch(game, attacker.pos, true)
	_drag(game, enemy_hero)
	game._process(1.0 / 60.0)
	assert(game.native_highlight.state_audit[waiting_glow].state == 1)
	_touch(game, enemy_hero, false)
	game._process(1.0 / 60.0)
	assert(game.busy and attacker.animating and game.health[1] == hp[1])
	assert(game.selected_unit == -1 and game.native_targeting.active.is_empty())
	assert(game.native_highlight.state_audit[attacker_glow].state == 1)
	assert(game.native_highlight.state_audit[waiting_glow].state == 6, "Other ready minions regain their green outline on release, before contact")
	_tap(game, waiting.pos)
	assert(game.selected_unit == -1 and not game.can_attack(waiting))
	var attack: Dictionary = game.native_combat.instances.back()
	game.native_combat.advance(float(attack.contact_time) - float(attack.age) + 0.001)
	game.native_highlight.sync_from_game()
	assert(attack.stage == "return" and game.busy and game.native_highlight.state_audit[waiting_glow].state == 6)
	game.native_combat.advance(8.0)
	assert(game.health[1] == hp[1] - attacker.atk and not attacker.ready and not game.busy)
	assert(game.can_attack(waiting))
	game.allies.erase(waiting)

	game.power_used = false
	_check_crowded_targets(game, power, defender)

	game.hero_classes[0] = "WARLOCK"
	game.deck = ["CS2_182", "CS2_189"]
	for canceled in [false, true]:
		game.power_used = false
		game.mana = 5
		var warlock_hp: int = game.health[0]
		var hand_size: int = game.cards.size()
		var top_card: String = game.deck.front()
		_touch(game, power, true)
		assert(game.power_used and game.busy and game.mana == 3 and not game.targeting_power)
		_touch(game, power, false, canceled)
		game.native_combat.advance(8.0)
		assert(not game.busy and game.health[0] == warlock_hp - 2 and game.mana == 3)
		assert(game.cards.size() == hand_size + 1 and game.cards.back().key == top_card)
	game.mana = 5
	_tap(game, power)
	assert(game.mana == 5 and not game.busy and game.cards.size() == 2)
	_tap(game, end_button)
	assert(not game.player_turn)
	await root.get_node("SoundManager").shutdown_audio()
	game.queue_free()
	await process_frame
	await process_frame
	print("PHONE_BOARD_INPUT_PASS")
	quit()
