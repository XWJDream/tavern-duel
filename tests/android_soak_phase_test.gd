extends SceneTree

const Soak = preload("res://tests/android_match_soak.gd")

class Host extends Node:
	var native_initial_loading := false
	var flow := {"phase":"playing"}
	var native_endgame: Node
	var native_combat: Node

class Combat extends Node:
	var effect_player

class Effects extends Node:
	var effects: Array = []

class Endgame extends Node:
	var state := "idle"

class TestClock extends RefCounted:
	var calls := 0
	func nanoTime() -> int:
		calls += 1
		return 200 + calls

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var host := Host.new()
	root.add_child(host)
	var combat := Combat.new()
	var effects := Effects.new()
	combat.effect_player = effects
	combat.add_child(effects)
	host.add_child(combat)
	host.native_combat = combat
	var endgame := Endgame.new()
	host.add_child(endgame)
	host.native_endgame = endgame
	var soak := Soak.new()
	soak.game = host
	var clock := TestClock.new()
	soak.clock = clock
	soak.match_count = 1
	soak._observe_phase(100)
	for i in 60: soak._observe_phase()
	assert(clock.calls == 0 and soak.phase_changes.size() == 1)
	effects.effects = [{"route_id":"CS2_024/impact"}, {"route_id":"CS2_029/impact"}]
	soak._observe_phase()
	assert(soak.phase_changes.back().fireball)
	endgame.state = "heroes"
	soak._observe_phase()
	assert(soak.phase_changes.back().endgame == "heroes")
	effects.effects.clear()
	endgame.state = "result"
	soak._observe_phase()
	assert(not soak.phase_changes.back().fireball and soak.phase_changes.back().endgame == "result")
	assert(clock.calls == 3)
	soak.match_count = 2
	soak._note_phase("restart", "idle", false)
	endgame.state = "idle"
	host.native_initial_loading = true
	soak._observe_phase()
	assert(soak.phase_changes[-2].phase == "restart" and soak.phase_changes[-2].match == 2)
	assert(soak.phase_changes.back().phase == "loading")
	host.native_initial_loading = false
	host.flow.phase = "intro"
	soak._observe_phase()
	assert(soak.phase_changes.back().phase == "intro" and clock.calls == 6)
	host.free()
	print("ANDROID_SOAK_PHASE_PASS")
	quit()
