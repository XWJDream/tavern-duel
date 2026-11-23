extends RefCounted
## Drive seeded matches through the game actions, retaining real clocks, AI and FX.
## Pass the phase logger the same device monotonic timestamps as SurfaceFlinger.
const SpellInput = preload("res://scripts/native_phone_spell_input.gd")
var game
var clock
var log_line: Callable
var match_count := 0
var counters: Dictionary = {}
var max_board := 0
var terminal_since := 0
var next_action := 0
var hold_index := -1
var hold_age := 0
var hold_begin := Vector2.ZERO
var hold_target := Vector2.ZERO
var phase_changes: Array = []
var last_match := 0
var last_phase := ""
var last_endgame := ""
var last_fireball := false

func run(host: Node, monotonic_clock, logger: Callable, duration: float = 900.0) -> void:
	game = host
	clock = monotonic_clock
	log_line = logger
	game.scripted_pointer = true
	game.profile_frame_stages = false
	if game.flow.mode == "normal":
		match_count = 1
		_event("match_start")
	else:
		_start_match()
	log_line.call(["PHONEAUDIT SEED ", game.flow.seed_value])
	var begin := Time.get_ticks_usec()
	var segment := 0
	var segment_start: int = clock.nanoTime()
	var segment_wall := begin
	_observe_phase(segment_start)
	while Time.get_ticks_usec() - begin < duration * 1e6:
		await game.get_tree().process_frame
		_advance()
		_observe_phase()
		if Time.get_ticks_usec() - segment_wall >= 30_000_000:
			var now: int = clock.nanoTime()
			_record(segment, segment_start, now)
			segment_start = now
			segment_wall = Time.get_ticks_usec()
			segment += 1
	if Time.get_ticks_usec() - segment_wall > 100000:
		_record(segment, segment_start, clock.nanoTime())
	log_line.call(["PHONEAUDIT SOAK_DONE ", match_count])

func _record(segment: int, start: int, end: int) -> void:
	log_line.call(["PHONEAUDIT WINDOW ", JSON.stringify({"segment": segment, "start_ns": start, "end_ns": end, "actions": counters, "max_board": max_board, "match": match_count, "turn": game.turn, "phase": game.flow.phase, "phase_changes": phase_changes})])
	counters.clear()
	phase_changes.clear()
	max_board = 0

func _observe_phase(at_ns: int = 0) -> void:
	var phase: String = "loading" if game.native_initial_loading else game.flow.phase
	var endgame: String = game.native_endgame.state if is_instance_valid(game.native_endgame) else "idle"
	var fireball := false
	if is_instance_valid(game.native_combat) and is_instance_valid(game.native_combat.effect_player):
		for effect in game.native_combat.effect_player.effects:
			if str(effect.route_id).begins_with("CS2_029/"):
				fireball = true
				break
	_note_phase(phase, endgame, fireball, at_ns)

func _note_phase(phase: String, endgame: String, fireball: bool, at_ns: int = 0) -> void:
	if last_match == match_count and phase == last_phase and endgame == last_endgame and fireball == last_fireball:
		return
	last_match = match_count
	last_phase = phase
	last_endgame = endgame
	last_fireball = fireball
	phase_changes.append({"at_ns":str(at_ns if at_ns else clock.nanoTime()),
		"match":match_count, "phase":phase, "endgame":endgame, "fireball":fireball})

func _event(kind: String) -> void:
	counters[kind] = int(counters.get(kind, 0)) + 1

func _start_match() -> void:
	match_count += 1
	if last_match > 0:
		_note_phase("restart", "idle", false)
	game.start_match("normal", (match_count-1)%2, 5833 + match_count)
	hold_index = -1
	terminal_since = 0
	_event("match_start")

func _advance() -> void:
	var now := Time.get_ticks_usec()
	max_board = maxi(max_board,game.allies.size()+game.enemies.size())
	if game.native_initial_loading: return
	if game.game_over:
		if terminal_since == 0:
			terminal_since = now
			_event("terminal")
			log_line.call(["PHONEAUDIT TERMINAL ", JSON.stringify({"at_ns": str(clock.nanoTime()), "match": match_count, "outcome": game.native_endgame.result.get("outcome", ""), "health": game.health})])
		if now - terminal_since > 14_000_000: _start_match()
		return
	if game.flow.phase == "mulligan" and game.flow.phase_time > 0.5:
		game.flow.confirm_mulligan()
		return
	if hold_index >= 0:
		_drag(now)
		return
	if not game.player_turn or game.flow.phase != "playing" or now < next_action: return
	if not game.pending_battlecry.is_empty():
		if not game.pending_battlecry.get("releasing",false):
			game._resolve_target(game.source_phone_layout.snapshot.items.opposing_hero.center)
			next_action = now + 500000
			_event("battlecry_target")
		return
	if game.busy or not game.flow.accepts_actions(): return
	if game.cards.any(func(c): return c.get("drawing", false) or c.get("returning", false)): return
	next_action = now + 480000
	if _play() or _attack(): return
	if not game.power_used and game.mana >= 2:
		game.targeting_power = true
		game._begin_spell_audio_preview("CS2_034")
		game._resolve_target(game.source_phone_layout.snapshot.items.opposing_hero.center)
		if game.power_used:
			_event("hero_power")
			return
	game.end_turn()
	_event("end_turn")

func _play() -> bool:
	var center: Vector2 = game.source_phone_layout.snapshot.items.friendly_play.center
	for i in game.cards.size():
		var card: Dictionary = game.cards[i]
		var d: Dictionary = game.definitions[card.key]
		if d.cost > game.mana: continue
		if (d.kind == "minion" or card.key == "CS2_027") and game.allies.size() >= 7: continue
		var target := center
		if d.kind != "minion":
			if card.key == "GAME_005" and game.mana >= 10: continue
			if card.key in ["CS2_025","CS2_026","CS2_032"] and game.enemies.is_empty(): continue
			if game.rules.needs_target(card.key):
				var choice: Dictionary = game.rules.ai_target(card.key,0)
				if choice.is_empty() or not game.rules.legal_target(card.key, game.target_at(choice.pos,1), 0): continue
				target = choice.pos
			elif not SpellInput.over_playfield(game.source_projection,target): continue
		if d.kind == "minion" and card.has("source_world_position"):
			hold_begin = game.native_phone_hand.project(card.source_world_position)
			hold_target = target
			game.pointer = hold_begin
			game._begin_card_drag(i)
			if game.drag_index == i:
				hold_index = i
				hold_age = Time.get_ticks_usec()
				_event("drag")
				return true
		if game.play_card(i,target,game.allies.size()):
			_event("summon" if d.kind == "minion" else "spell")
			return true
	return false

func _drag(now: int) -> void:
	var t := clampf((now-hold_age)/350000.0,0,1)
	game.pointer = hold_begin.lerp(hold_target,t)
	if t < 1: return
	var old_count: int = game.cards.size()
	game._pointer_release()
	_event("summon" if game.cards.size()<old_count or not game.pending_battlecry.is_empty() else "drag_release")
	hold_index = -1
	next_action = now + 500000

func _attack() -> bool:
	for unit in game.allies:
		if not game.can_attack(unit): continue
		var target := {"type":"hero","side":1,"pos":game.source_phone_layout.snapshot.items.opposing_hero.center}
		for enemy in game.enemies:
			if not enemy.dead and game.definitions[enemy.key].keyword=="嘲讽":
				target = {"type":"unit","unit":enemy,"pos":enemy.pos}
				break
		if game.legal_attack(unit,target) and game.attack(unit,target):
			_event("attack")
			return true
	return false
