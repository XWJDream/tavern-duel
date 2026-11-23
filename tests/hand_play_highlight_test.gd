extends SceneTree

const CARDS := ["CS2_182", "CS2_189", "GAME_005", "CS2_029", "CS2_024"]

class CountedRules extends "res://scripts/dual_class_rules.gd":
	var target_checks := 0

	func has_legal_target(key: String, side: int) -> bool:
		target_checks += 1
		return super.has_legal_target(key, side)

func _initialize() -> void:
	call_deferred("_run")

func _visible_cards(renderer: Node) -> Array:
	var visible := []
	for piece in renderer.pieces:
		if piece.root.visible and piece.highlight.visible: visible.append(piece.key)
	return visible

func _run() -> void:
	preload("res://scripts/source_board_camera_policy.gd").qa_phone_platform = true
	var game = load("res://scripts/game.gd").new()
	root.add_child(game)
	game.set_process(false)
	game.cards.clear()
	game.allies.clear()
	game.enemies.clear()
	game.flow.phase = "playing"
	game.player_turn = true
	game.busy = false
	game.game_over = false
	game.mana = 5
	game.max_mana = 5
	var faces := preload("res://scripts/native_card_renderer.gd").new()
	game.native_card_renderer = faces
	game.add_child(faces)
	for key in CARDS:
		var definition: Dictionary = game.definitions[key]
		faces.build_card(key, definition, game.raw_portraits[int(definition.art)])
		game._add_card(key, false)
	game.source_phone_layout.refresh()
	game._update_hand(1.0)
	var selector := preload("res://scripts/native_hand_highlight.gd").new()
	game.add_child(selector)
	selector.setup(game)
	var renderer := preload("res://scripts/native_phone_hand_renderer.gd").new()
	game.add_child(renderer)
	renderer.setup(game, selector)
	renderer.sync()
	assert(_visible_cards(renderer) == CARDS)
	var drop: Vector2 = game.source_phone_layout.snapshot.items.friendly_play.center
	assert(game.play_card(0, drop, 0) and game.busy and game.mana == 1)
	renderer.sync()
	assert(_visible_cards(renderer) == ["CS2_189", "GAME_005"])
	assert(not game.play_card(1, drop) and game.mana == 1 and game.cards.size() == 4)
	game.native_summon.advance(8.0)
	renderer.sync()
	assert(not game.busy and _visible_cards(renderer) == ["CS2_189", "GAME_005"])
	assert(game.play_card(1, drop) and game.busy)
	game.native_combat.advance(8.0)
	renderer.sync()
	assert(not game.busy and game.mana == 2 and _visible_cards(renderer) == ["CS2_189", "CS2_024"])

	# Two copies share a target check during one sync. Same-frame board changes
	# must take effect on the very next sync, including while an action resolves.
	var rules := CountedRules.new()
	rules.game = game
	game.rules = rules
	game.busy = true
	game.mana = 10
	game.cards.clear()
	var key := "CS2_063" # Corruption requires a living enemy minion.
	faces.build_card(key, game.definitions[key], game.raw_portraits[int(game.definitions[key].art)])
	for i in 2: game._add_card(key, false)
	game._update_hand(0.0)
	renderer.sync()
	assert(rules.target_checks == 1 and _visible_cards(renderer).is_empty())
	game.enemies.append(game._new_unit("CS2_182", 1, Vector2(800, 300)))
	renderer.sync()
	assert(rules.target_checks == 2 and _visible_cards(renderer) == [key, key])
	game.enemies[0].dead = true
	renderer.sync()
	assert(rules.target_checks == 3 and _visible_cards(renderer).is_empty())
	game.busy = false
	game.power_used = true
	var visuals = game.flow.visuals
	assert(visuals.button_source_state() == "green" and rules.target_checks == 4)
	game.enemies[0].dead = false
	assert(visuals.button_source_state() == "yellow")
	game.cards.clear()
	game.allies.clear()
	for i in 7:
		game.allies.append(game._new_unit("CS2_182", 0, Vector2(800, 545)))
	game._add_card("CS2_027", false)
	assert(visuals.button_source_state() == "green")
	game.allies[0].ready = true
	game.allies[0].summoning_sick = false
	assert(visuals.button_source_state() == "yellow")
	game.allies[0].ready = false
	game.power_used = false
	assert(visuals.button_source_state() == "yellow")
	game.power_used = true
	game.allies.pop_back()
	assert(visuals.button_source_state() == "yellow")
	game.queue_free()
	await process_frame
	await process_frame
	print("HAND_PLAY_HIGHLIGHT_PASS")
	quit()
