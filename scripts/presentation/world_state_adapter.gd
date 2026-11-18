extends RefCounted
const State = preload("res://scripts/presentation/world_render_state.gd")
const DrawResources = preload("res://scripts/presentation/draw_resources.gd")
## Match-to-view composition boundary. Only this adapter reads live match facts.
## Resources and sample objects are reused; the renderer sees no match/rule host.
var _state := State.new()

func _init() -> void:
 _state.heroes.assign([State.Hero.new(), State.Hero.new()])
 _state.decks.assign([State.Deck.new(), State.Deck.new()])
 var friendly = _state.heroes[1]
 friendly.tooltip.rect = Rect2(1030, 685, 207, 93)
 friendly.tooltip.title = "火焰冲击"
 friendly.tooltip.lines = PackedStringArray(["英雄技能 · 2 费", "造成 1 点伤害。"])
 for deck in _state.decks: deck.tooltip.title = "牌库"

func update(game: Node, resources: DrawResources) -> State:
 _state.resources = resources
 _state.shake_offset = game.shake_offset
 var normal: bool = game.flow != null and game.flow.mode == "normal"
 var legacy: bool = game.source_projection == null
 _state.opponent_hand.visible = not game._phone_hand_enabled()
 _state.opponent_hand.card_count = mini(game.enemy_hand.size(), 10 if normal else 9)
 var aiming: bool = game._is_aiming()
 _update_hero(_state.heroes[0], game, resources, 1, legacy, normal, aiming)
 _update_hero(_state.heroes[1], game, resources, 0, legacy, normal, aiming)
 _update_mana(game, legacy)
 _update_deck(_state.decks[0], game, 0, legacy, normal)
 _update_deck(_state.decks[1], game, 1, legacy, normal)
 _state.drop_zone.visible = legacy and game.interaction_state == game.Interaction.PLACEMENT_PREVIEW and not game.allies.is_empty()
 if _state.drop_zone.visible:
  _state.drop_zone.position = game.preview_position
  _state.drop_zone.alpha = 0.62 + sin(game.elapsed * 5) * 0.10
 _state.has_spatial_layer = is_instance_valid(game.spatial_view)
 _state.settled_units.clear()
 _state.animating_units.clear()
 for row in game._presentation_units():
  if row.animating: _state.animating_units.append(row)
  else: _state.settled_units.append(row)
 return _state

func _update_hero(view: State.Hero, game: Node, resources: DrawResources, side: int, legacy: bool, normal: bool, aiming: bool) -> void:
 view.visible = legacy
 if not legacy: return
 view.position = game.PLAYER_HERO if side == 0 else game.ENEMY_HERO
 view.body_visible = not is_instance_valid(game.native_endgame) or game.native_endgame.hero_body_visible[side]
 view.details_visible = not is_instance_valid(game.native_endgame) or game.native_endgame.hero_details_visible[side]
 var target: bool = aiming and game._target_is_legal({"type":"hero","side":side,"pos":view.position})
 view.target_outline_visible = target and not is_instance_valid(game.native_highlight)
 var portrait_index: int = (17 if side == 0 else 18) if game.reference_fixture else ((0 if side == 0 else 56) if normal else side)
 view.portrait_texture = game.raw_portraits[portrait_index] if portrait_index < game.raw_portraits.size() else null
 view.frame_texture = resources.textures.get("hero_frame")
 view.health_text = str(maxi(0, int(game.combat_replay.health[side] if game.combat_replay.playing else game.health[side])))
 view.power_position = Vector2(948, 690) if side == 0 else Vector2(948, 196)
 view.power_ready = side == 0 and game.player_turn and game.mana >= 2 and not game.power_used and not game.busy
 var exhausted: bool = (game.reference_fixture and side == 1) or (side == 0 and game.power_used) or (side == 1 and normal and game.flow.enemy_power_used)
 view.power_portrait_visible = not exhausted
 view.power_portrait_index = (19 if side == 0 else 20) if game.reference_fixture else (21 if side == 0 else (57 if normal else 22))
 view.power_frame_texture = resources.textures.get("hero_power_exhausted" if exhausted else "hero_power")
 view.power_cost_text = "" if exhausted else "2"
 view.secret_texture = resources.textures.get("secret_hunter") if game.reference_fixture and side == 1 and game.reference_secret else null
 view.tooltip.visible = side == 0 and game.pointer.distance_to(view.power_position) < 52 and game.drag_index < 0 and not game.reference_fixture

func _update_mana(game: Node, legacy: bool) -> void:
 var view := _state.mana
 view.visible = legacy
 if not legacy: return
 view.friendly_text = str(game.mana) + "/" + str(game.max_mana)
 view.opposing_text = str(game.enemy_mana) + "/" + str(game.enemy_max_mana)
 var count: int = mini(10, maxi(game.max_mana, game.mana))
 view.crystals.resize(count)
 for i in count:
  if view.crystals[i] == null: view.crystals[i] = State.Mana.Gem.new()
  var gem := view.crystals[i]
  var sample: Dictionary = game.flow.visuals.mana_crystal_sample(i)
  gem.position = sample.pos
  gem.angle = sample.angle
  gem.alpha = sample.alpha
  gem.tint = Color("a1efff") if i < game.mana else Color("38536c")
  gem.glow_visible = i < game.mana
  gem.glow_alpha = 0.36 * sample.alpha

func _update_deck(view: State.Deck, game: Node, side: int, legacy: bool, normal: bool) -> void:
 view.visible = legacy
 if not legacy: return
 view.position = Vector2(1344, 539 if side == 0 else 286)
 var count: int = game.deck.size() if side == 0 else game.enemy_deck.size()
 view.stack_height = clampi(ceili(count / 3.0), 0, 11) if normal else 11
 view.tooltip.visible = normal and game.pointer.distance_to(view.position) < 80
 view.tooltip.rect = Rect2(view.position + Vector2(-185, -35), Vector2(165, 75))
 var text := "剩余 %d 张" % count
 if view.tooltip.lines.is_empty(): view.tooltip.lines.append(text)
 elif view.tooltip.lines[0] != text: view.tooltip.lines[0] = text
