extends SceneTree

func _initialize():
	call_deferred("_run")

func _touch(game, point: Vector2, pressed: bool):
	var event := InputEventScreenTouch.new()
	event.index = 0
	event.position = game.board_to_screen(point)
	event.pressed = pressed
	game._unhandled_input(event)

func _point_at_card(hand) -> Vector2:
	return hand.project(hand.source_pose(0, 1).position)

func _drag_to(game, point: Vector2):
	var motion := InputEventScreenDrag.new()
	motion.index = 0
	motion.position = game.board_to_screen(point)
	game._unhandled_input(motion)
	game._update_interaction()
	game.native_targeting.sync_from_game()

func _run():
	root.size = Vector2i(1600, 900)
	await process_frame
	preload("res://scripts/source_board_camera_policy.gd").qa_phone_platform = true
	var game = load("res://scripts/game.gd").new()
	root.add_child(game)
	game.set_process(false)
	game.flow.phase = "playing"
	game.flow.timeout_pending = false
	game.player_turn = true
	game.busy = false
	game.game_over = false
	game.cards.clear()
	game.allies.clear()
	game.enemies.clear()
	game.mana = 10
	game._add_card("CS2_022", false) # Polymorph can hit a minion, but never a hero.
	var card_id: int = game.cards[0].source_presentation_id
	var minion: Dictionary = game._new_unit("CS2_182", 1, Vector2.ZERO)
	game.enemies.append(minion)
	game.source_phone_layout.refresh()
	game._update_units(0)
	game._update_hand(1.0)
	var hand = game.native_phone_hand
	var empty: Vector2 = game.source_projection.source_to_screen(Vector3(-10, .054217, -4))
	var hero: Vector2 = game.source_phone_layout.snapshot.items.opposing_hero.center
	var card := _point_at_card(hand)
	_touch(game, card, true)
	_touch(game, card, false)
	game._update_hand(0.6)
	assert(hand.enlarged)

	# Cover never choosing a target and lifting away from the last valid hover.
	for gesture in [[empty, empty], [minion.pos, empty], [minion.pos, hero]]:
		var hover: Vector2 = gesture[0]
		var drop: Vector2 = gesture[1]
		_touch(game, _point_at_card(hand), true)
		_drag_to(game, hover)
		assert(game.spell_aim_latched and game.native_targeting.active.bullseye == (hover == minion.pos))
		assert(game._target_feedback_at(drop).status == ("none" if drop == empty else "invalid"))
		var rejections_before: int = game.rejections.size()
		_touch(game, drop, false)
		assert(game.interaction_state == game.Interaction.IDLE, "A touch release without a legal spell target must end aiming")
		assert(game.drag_index == -1 and not game.spell_aim_latched)
		assert(game.native_targeting.active.is_empty() and game._audio_spell_preview.is_empty())
		assert(game.native_combat.prepared_spell.is_empty())
		assert(hand.enlarged and game.cards[0].returning)
		assert(game.rejections.size() == rejections_before + (0 if drop == empty else 1))
		if drop == hero: assert(game.toast == "该法术不能选择此目标")
		_touch(game, minion.pos, true)
		_touch(game, minion.pos, false)
		assert(game.mana == 10 and not game.busy and minion.key == "CS2_182")
		assert(game.cards.size() == 1 and game.cards[0].source_presentation_id == card_id)
		game._update_hand(0.6)
		assert(not game.cards[0].returning)
		# Tapping the board after cancel folded the hand again.
		card = _point_at_card(hand)
		_touch(game, card, true)
		_touch(game, card, false)
		game._update_hand(0.6)
		assert(hand.enlarged)

	_touch(game, _point_at_card(hand), true)
	_drag_to(game, empty)
	assert(game.spell_aim_latched and not game.native_targeting.active.bullseye)
	_touch(game, minion.pos, false)
	assert(game.cards.is_empty() and game.mana == 6 and game.busy)
	game.native_combat.advance(8.0)
	assert(minion.key == "CS2_tk1" and not game.busy)
	assert(game.interaction_state == game.Interaction.IDLE and game.native_targeting.active.is_empty())
	await root.get_node("SoundManager").shutdown_audio()
	game.queue_free()
	await process_frame
	await process_frame
	print("PHONE_SPELL_RELEASE_PASS")
	quit()
