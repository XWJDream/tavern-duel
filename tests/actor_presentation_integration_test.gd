extends SceneTree

class Surface extends Node2D:
	var game: Node
	var sentinel: CanvasItem
	var done := false
	func _draw():
		if done: return
		var presentation = game.presentation
		var projection = game.source_projection
		var targeting = game.native_targeting
		var interaction = game.interaction_state
		var selected = game.selected_unit
		var feedback: Dictionary = game.target_feedback
		var previous_target: CanvasItem = game.draw_target
		game.draw_target = sentinel
		game.source_projection = null
		var unit: Dictionary = game.allies[0]
		var before := var_to_bytes([game.cards, game.allies, game.enemies])
		presentation.world.hooks.unit.call(self, unit)
		presentation.post_spatial.hooks.unit_status.call(self, unit)
		presentation.post_spatial.hooks.card.call(self, game.cards[0], 0)
		presentation.post_spatial.hooks.hover_type_label.call(self)
		presentation.world.hooks.hand_underlay.call(self)
		var staged: Dictionary = game.cards[0].duplicate()
		staged.phase = "card"
		staged.phase_t = 0.2
		staged.release_started = game.elapsed - 0.15
		game.staged_cards.append(staged)
		presentation.world.hooks.staged_ground_shadows.call(self)
		presentation.post_spatial.hooks.staged_cards.call(self)
		game.staged_cards.clear()
		game.native_targeting = null
		game.interaction_state = game.Interaction.ATTACK_AIM
		game.selected_unit = unit.id
		game.target_feedback = {"status": "valid", "pos": game.ENEMY_HERO}
		presentation.post_spatial.hooks.targeting.call(self)
		assert(game.draw_target == sentinel, "Actor hooks draw into their explicit target without changing the game's compatibility target")
		assert(var_to_bytes([game.cards, game.allies, game.enemies]) == before, "Production actor hooks leave match records unchanged")
		game.draw_target = previous_target
		game.source_projection = projection
		game.native_targeting = targeting
		game.interaction_state = interaction
		game.selected_unit = selected
		game.target_feedback = feedback
		done = true

func _initialize(): call_deferred("run")

func run():
	var game = load("res://main.tscn").instantiate()
	game.startup_mode = "practice"
	root.add_child(game)
	game.set_process(false)
	var sentinel := Node2D.new()
	root.add_child(sentinel)
	var surface := Surface.new()
	surface.game = game
	surface.sentinel = sentinel
	root.add_child(surface)
	await process_frame
	await process_frame
	assert(surface.done)
	await root.get_node("SoundManager").shutdown_audio()
	surface.queue_free()
	sentinel.queue_free()
	game.queue_free()
	await process_frame
	print("ACTOR_PRESENTATION_INTEGRATION_PASS production hooks, explicit targets, fallback actors and unchanged match records")
	quit()
