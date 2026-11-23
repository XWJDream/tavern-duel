extends SceneTree

func _initialize():
	call_deferred("_run")

func _run():
	var game = load("res://tests/card_cost_sync_fixture.gd").new()
	root.add_child(game)
	game.set_process(false)
	game.start_match("normal", 0, 5834)
	game.flow.phase = "playing"
	game.flow.test_clock_delta = 0
	var renderer = load("res://scenes/presentation/card_renderer.tscn").instantiate()
	game.add_child(renderer)
	game.native_card_renderer = renderer
	var spell := "CS2_029"
	var minion := "CS2_189"
	game._build_one_native_card(spell)
	game._build_one_native_card(minion)
	var minion_glyph: int = renderer.cards[minion].cost_native.node.get_instance_id()
	game.cost_scans = 0
	for frame in 120: game._process(1.0 / 60)
	assert(game.cost_scans == 0)
	game.reference_hand_costs[spell] = 0
	game._process(1.0 / 60)
	assert(renderer.cards[spell].cost == 0 and renderer.cards[spell].number_equations.cost.color == [0.0, 1.0, 0.0, 1.0])
	assert(renderer.cards[minion].cost_native.node.get_instance_id() == minion_glyph)
	game.reference_hand_costs[spell] = 12
	game._process(1.0 / 60)
	assert(renderer.cards[spell].cost == 12 and renderer.cards[spell].number_equations.cost.color == [1.0, 0.0, 0.0, 1.0])
	var before: int = game.cost_scans
	for frame in 120: game._process(1.0 / 60)
	assert(game.cost_scans == before)
	game.reference_hand_costs.clear()
	game.reference_hand_costs["CS2_024"] = 1
	game._process(1.0 / 60)
	assert(renderer.cards[spell].cost == game.definitions[spell].cost and renderer.cards[spell].number_equations.cost.color == [1.0, 1.0, 1.0, 1.0])
	game._build_one_native_card("CS2_024")
	assert(renderer.cards["CS2_024"].cost == 1)
	game.reference_hand_costs.clear()
	game._process(1.0 / 60)
	assert(renderer.cards["CS2_024"].cost == game.definitions["CS2_024"].cost)
	# A retained face also follows base costs when the match catalog changes.
	game.card_catalog = game.card_catalog.duplicate(true)
	game.card_catalog.practice_definitions[spell].cost = 3
	game.start_match("practice")
	assert(renderer.cards[spell].cost == 3)
	await root.get_node("SoundManager").shutdown_audio()
	game.queue_free()
	await process_frame
	await process_frame
	print("CARD_COST_SYNC_PASS")
	quit()
