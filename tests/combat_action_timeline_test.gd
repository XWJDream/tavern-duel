extends SceneTree

class SummonTrace extends "res://scripts/native_summon_player.gd":
	var order: Array[String] = []

	func _sample(entry: Dictionary):
		if entry.settled:order.append("sample")
		super._sample(entry)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.set_process(false)
	var combat = game.native_combat
	var presentation = combat.effect_player
	var unit: Dictionary = game._new_unit("CS2_189", 0, Vector2(890, game.FRIEND_Y))
	var target: Dictionary = {"type":"hero", "side":1, "pos":game.ENEMY_HERO}
	game.allies.append(unit)

	# Dropping an active action's visual owner must leave its rule deadlines
	# intact, including a tick that crosses contact and completion at once.
	var actions: Array[String] = []
	combat.begin_attack(unit, target, func(): actions.append("attack_hit"), func(): actions.append("attack_finished"))
	var attack: Dictionary = combat.instances.back()
	combat.effect_player = null
	combat.advance(float(attack.contact_time) - 0.00001)
	assert(actions.is_empty() and unit.animating)
	combat.advance(2.0)
	assert(actions == ["attack_hit", "attack_finished"] and not unit.animating)
	var events: Array = attack.events.map(func(event): return event.event)
	assert(events == ["ready", "launch", "contact", "spell_finished", "return_finished"])
	combat.effect_player = presentation

	actions.clear()
	combat.begin_attack(unit, target, func(): actions.append("cancelled_hit"), func(): actions.append("cancelled_finished"))
	unit.dead = true
	combat.advance(2.0)
	assert(actions == ["cancelled_finished"] and not unit.animating)
	unit.dead = false

	actions.clear()
	combat.begin_spell("CS2_029", game.PLAYER_HERO, target, 0,
		func(): actions.append("spell_hit"), func(): actions.append("spell_finished"),
		func(): actions.append("spell_impact"), func(): actions.append("spell_launch"))
	combat.effect_player = null
	combat.advance(5.0)
	combat.advance(5.0)
	assert(actions == ["spell_launch", "spell_impact", "spell_hit", "spell_finished"])
	combat.effect_player = presentation
	combat.cancel_all()

	var before: int = game.health[1]
	game._resolve_battlecry(unit, target)
	var shot: Dictionary = combat.archer_shots[0]
	presentation._dispose(shot.missile_effect)
	combat.effect_player = null
	combat.advance(float(shot.route.impact_time) - 0.00001)
	assert(game.health[1] == before and game.busy)
	combat.advance(0.00001)
	assert(game.health[1] == before - 1 and not game.busy and combat.archer_shots.is_empty())
	combat.effect_player = presentation
	combat.cancel_all()

	# Arcane Missiles already resolves atomically. Its timeline exposes each
	# recorded result without repeating rules, even across one large delta.
	game.enemies.clear()
	before = game.health[1]
	game._cast_dual_spell("EX1_277", {}, 0, game.PLAYER_HERO)
	var missiles: Dictionary = combat.instances.back()
	assert(game.health[1] == before - 3 and game.combat_replay.health[1] == before)
	combat.effect_player = null
	combat.advance(10.0)
	assert(game.health[1] == before - 3 and not game.combat_replay.playing and not game.busy)
	events = missiles.events.map(func(event): return event.event)
	assert(events == ["missile_launch_0", "missile_arrival_0", "visible_damage_0", "missile_launch_1",
		"missile_arrival_1", "visible_damage_1", "missile_launch_2", "missile_arrival_2", "visible_damage_2", "finished"])
	combat.effect_player = presentation
	combat.cancel_all()
	_check_summon(game)
	print("COMBAT_ACTION_TIMELINE_PASS attack, spell, Archer, replay and summon rule events retain original phase order")
	game.queue_free()
	quit()

func _check_summon(game: Node) -> void:
	var player := SummonTrace.new()
	game.add_child(player)
	player.setup(game)
	var unit: Dictionary = game._new_unit("CS2_189", 0, Vector2(890, game.FRIEND_Y))
	game.allies.append(unit)
	player.begin(unit, {}, "hand", func():
		assert(not unit.hidden and not unit.animating)
		player.order.append("rule_completion"))
	var entry: Dictionary = player.instances.back()
	assert(not entry.has("on_settle") and not is_instance_valid(entry.container))
	var deadline := float(entry.config.out_duration) + float(entry.config.in_duration)
	player.advance(deadline - 0.00001)
	assert(entry.stage == "in" and not entry.settled and unit.animating and player.order.is_empty())
	player.advance(0.00002)
	assert(entry.settled and player.order == ["rule_completion", "sample"])
	player.advance(2.0)
	assert(player.order.count("rule_completion") == 1)
	player.begin(unit, {}, "hand", func(): player.order.append("cancelled_completion"))
	player.cancel_unit(int(unit.id))
	player.advance(10.0)
	assert(not player.order.has("cancelled_completion") and player.instances.is_empty())
