extends SceneTree

const CameraPolicy = preload("res://scripts/source_board_camera_policy.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	CameraPolicy.qa_phone_platform = true
	var game = load("res://scripts/game.gd").new()
	root.add_child(game)
	game.set_process(false)
	game.sound_enabled = false
	game.headless = false # Enable the actor graph on the dummy rendering driver.
	game.allies.clear()
	game.enemies.clear()
	game.cards.clear()
	game.flow.phase = "playing"
	var attacker: Dictionary = game._new_unit("CS2_172", 0, Vector2(800, 450))
	var defender: Dictionary = game._new_unit("CS2_189", 1, Vector2(800, 450))
	game.allies.append(attacker)
	game.enemies.append(defender)
	game.source_phone_layout.refresh()
	game.source_phone_layout.update_units()
	game._setup_spatial_presentation()
	var spatial = game.spatial_scene
	spatial.sync_from_game()
	assert(spatial.phone_projection_active)

	# The replay owns the displayed pose, even when the caller has the live rules unit.
	game.combat_replay.begin()
	var shown: Dictionary = game.combat_replay.boards[0][0]
	shown.native_combat_position = Vector3(0.3, 0.1, -0.2)
	spatial.sync_from_game()
	var actor: Dictionary = spatial.pieces[attacker.id].actor
	var mesh: MeshInstance3D = actor.renderers.values()[0]
	var expected: AABB = mesh.global_transform * mesh.mesh.get_aabb()
	actor.root.position = Vector3.ZERO
	var other: Node3D = spatial.pieces[defender.id].actor.root
	var sentinel := Vector3(7, 8, 9)
	other.position = sentinel
	var target := {"type":"unit", "unit":defender, "pos":defender.pos}
	var entry := {"source_origin":attacker.source_world_position, "source_contact":defender.source_world_position}
	game.native_combat._contact_position(attacker, target, entry)
	assert(entry.source_bounds.position == [expected.position.x, expected.position.y, expected.position.z])
	assert(entry.source_bounds.size == [expected.size.x, expected.size.y, expected.size.z])
	assert(actor.root.position == shown.native_combat_position and other.position == sentinel)

	game.combat_replay.boards[0].clear()
	assert(spatial.pieces.has(attacker.id) and spatial.actor_for_attack_bounds(attacker.id).is_empty())
	game.combat_replay.playing = false
	spatial.phone_projection_active = false # First sync after a camera mode change.
	assert(is_same(spatial.actor_for_attack_bounds(attacker.id), actor))
	assert(spatial.phone_projection_active and other.position != sentinel)
	game.queue_free()
	await process_frame
	await process_frame
	print("ATTACK_CONTACT_BOUNDS_PASS")
	quit()
