extends RefCounted
## Choose one opponent action without spending mana, mutating cards or starting
## presentation. The caller supplies legal attackers and the match RNG.

func choose_action(state: Dictionary, rules, random: RandomNumberGenerator) -> Dictionary:
	var hand: Array = state.hand
	var definitions: Dictionary = state.definitions
	var board: Array = state.board
	var defenders: Array = state.defenders
	var mana: int = state.mana
	for i in range(hand.size()):
		var key: String = hand[i]
		var definition: Dictionary = definitions[key]
		if definition.cost > mana:
			continue
		if definition.kind == "minion" and board.size() < 7:
			var target := _hero(state.hero_position)
			if not defenders.is_empty():target = _unit(defenders[0])
			return {"kind": "minion", "index": i, "target": target}
		if definition.kind == "spell":
			if key == "CS2_027" and board.size() >= 7:
				continue
			if key == "GAME_005" and not hand.any(func(card):return card != "GAME_005" and definitions[card].cost == mana + 1):
				continue
			var target: Dictionary = rules.ai_target(key, 1)
			if rules.needs_target(key) and not rules.legal_target(key, target, 1):
				continue
			return {"kind": "spell", "index": i, "target": target}
	for attacker in state.attackers:
		var target := _hero(state.hero_position)
		for defender in defenders:
			if definitions[defender.key].keyword == "嘲讽":
				target = _unit(defender)
				break
		if target.type == "hero" and not defenders.is_empty() and random.randf() > 0.45:
			target = _unit(defenders[random.randi_range(0, defenders.size() - 1)])
		return {"kind": "attack", "unit": attacker, "target": target}
	if state.normal_match and mana >= 2 and not state.power_used:
		if state.hero_class == "WARLOCK" and (state.health <= 5 or hand.size() >= 9 or state.deck_count == 0):
			return {"kind": "end_turn"}
		return {"kind": "power"}
	return {"kind": "end_turn"}

func _hero(position: Vector2) -> Dictionary:
	return {"type": "hero", "side": 0, "pos": position}

func _unit(unit: Dictionary) -> Dictionary:
	return {"type": "unit", "unit": unit, "pos": unit.pos}
