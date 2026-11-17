extends SceneTree
const Policy = preload("res://scripts/match/opponent_policy.gd")

class Rules extends RefCounted:
	func ai_target(key: String, _side: int) -> Dictionary:
		return {} if key == "NO_TARGET" else {"type": "hero", "side": 0, "pos": Vector2(800, 684)}
	func needs_target(key: String) -> bool:
		return key in ["DAMAGE", "NO_TARGET"]
	func legal_target(_key: String, target: Dictionary, _side: int) -> bool:
		return not target.is_empty()

func _initialize():
	var policy := Policy.new()
	var rules := Rules.new()
	var random := RandomNumberGenerator.new()
	random.seed = 8372
	var state := {"hand": ["EXPENSIVE", "MINION", "DAMAGE"], "definitions": {
		"EXPENSIVE": {"kind": "minion", "cost": 8},
		"MINION": {"kind": "minion", "cost": 3, "keyword": ""},
		"DAMAGE": {"kind": "spell", "cost": 2},
		"NO_TARGET": {"kind": "spell", "cost": 1},
		"CS2_027": {"kind": "spell", "cost": 1},
		"GAME_005": {"kind": "spell", "cost": 0},
		"TAUNT": {"kind": "minion", "cost": 1, "keyword": "嘲讽"}},
		"mana": 3, "board": [], "attackers": [], "defenders": [],
		"hero_position": Vector2(800, 684), "normal_match": true,
		"power_used": false, "hero_class": "WARLOCK", "health": 30, "deck_count": 10}
	var before: Dictionary = state.duplicate(true)
	var random_before := random.state
	var action: Dictionary = policy.choose_action(state, rules, random)
	assert(action.kind == "minion" and action.index == 1)
	assert(state == before and random.state == random_before, "Card selection must not commit state or consume attack RNG")
	state.board = [{}, {}, {}, {}, {}, {}, {}]
	state.hand = ["MINION", "CS2_027", "NO_TARGET", "DAMAGE"]
	action = policy.choose_action(state, rules, random)
	assert(action.kind == "spell" and action.index == 3, "Full board and missing targets skip unusable cards")
	state.board = []
	state.mana = 2
	state.hand = ["GAME_005"]
	assert(policy.choose_action(state, rules, random).kind == "power")
	state.hand = ["GAME_005", "MINION"]
	assert(policy.choose_action(state, rules, random).index == 0, "Coin is played only when it enables a card")
	state.hand = []
	var attacker := {"key": "MINION", "pos": Vector2(800, 340)}
	var taunt := {"key": "TAUNT", "pos": Vector2(800, 496)}
	state.attackers = [attacker]
	state.defenders = [{"key": "MINION", "pos": Vector2(700, 496)}, taunt]
	action = policy.choose_action(state, rules, random)
	assert(action.kind == "attack" and is_same(action.unit, attacker) and is_same(action.target.unit, taunt))
	assert(random.state == random_before, "Taunt targeting must not advance the match RNG")
	state.defenders = []
	assert(policy.choose_action(state, rules, random).target.type == "hero")
	state.attackers = []
	for property in ["health", "deck_count"]:
		var original = state[property]
		state[property] = 5 if property == "health" else 0
		assert(policy.choose_action(state, rules, random).kind == "end_turn")
		state[property] = original
	state.hand.resize(9)
	state.hand.fill("EXPENSIVE")
	assert(policy.choose_action(state, rules, random).kind == "end_turn")
	state.hand = []
	state.hero_class = "MAGE"
	assert(policy.choose_action(state, rules, random).kind == "power")
	state.power_used = true
	assert(policy.choose_action(state, rules, random).kind == "end_turn")
	state.power_used = false
	state.normal_match = false
	assert(policy.choose_action(state, rules, random).kind == "end_turn")
	print("OPPONENT_POLICY_PASS legal card order, capacity/target/coin guards, taunt priority, RNG isolation, hero power safety")
	quit()
