extends SceneTree
const Adapter = preload("res://scripts/presentation/world_state_adapter.gd")
const Resources = preload("res://scripts/presentation/draw_resources.gd")

class Visuals extends RefCounted:
 var samples: Array[int] = []
 func mana_crystal_sample(index: int) -> Dictionary:
  samples.append(index)
  return {"pos":Vector2(1114 + index * 25, 831 + index),"angle":index * 0.1,"alpha":0.25 + index * 0.1}

class Flow extends RefCounted:
 var mode := "normal"
 var enemy_power_used := false
 var visuals := Visuals.new()

class Replay extends RefCounted:
 var playing := false
 var health := [3, 9]

class Endgame extends Node:
 var hero_body_visible := [true, false]
 var hero_details_visible := [false, true]

class MatchFacts extends Node:
 enum Interaction { IDLE, PLACEMENT_PREVIEW }
 var flow := Flow.new()
 var source_projection: RefCounted
 var shake_offset := Vector2(2, 3)
 var phone_hand := false
 var enemy_hand: Array = []
 var aiming := false
 var legal_sides := [false, true]
 var target_queries: Array[int] = []
 var PLAYER_HERO := Vector2(800, 684)
 var ENEMY_HERO := Vector2(800, 158)
 var native_endgame: Node
 var native_highlight: Node
 var reference_fixture := false
 var reference_secret := false
 var raw_portraits: Array[Texture2D] = []
 var combat_replay := Replay.new()
 var health := [-4, 17]
 var player_turn := true
 var mana := 2
 var max_mana := 4
 var enemy_mana := 3
 var enemy_max_mana := 5
 var power_used := false
 var busy := false
 var pointer := Vector2(1344, 539)
 var drag_index := -1
 var deck: Array = []
 var enemy_deck: Array = []
 var interaction_state := Interaction.PLACEMENT_PREVIEW
 var allies := [{"id":1}]
 var preview_position := Vector2(810, 496)
 var elapsed := 0.0
 var spatial_view: SubViewport
 var rows: Array[Dictionary] = [{"id":7,"animating":false},{"id":8,"animating":true},{"id":9,"animating":false}]
 var presentation_queries := 0
 func _phone_hand_enabled() -> bool: return phone_hand
 func _is_aiming() -> bool: return aiming
 func _target_is_legal(target: Dictionary) -> bool:
  target_queries.append(target.side)
  return legal_sides[target.side]
 func _presentation_units() -> Array:
  presentation_queries += 1
  return rows

func _initialize(): call_deferred("run")

func run():
 var facts := MatchFacts.new()
 facts.enemy_hand.resize(14)
 facts.deck.resize(7)
 for i in range(59): facts.raw_portraits.append(ImageTexture.new())
 var resources := Resources.new()
 for key in ["hero_frame","hero_power","hero_power_exhausted","secret_hunter"]: resources.textures[key] = ImageTexture.new()
 var adapter := Adapter.new()
 var view = adapter.update(facts, resources)
 assert(view.resources == resources and view.shake_offset == facts.shake_offset)
 assert(view.opponent_hand.visible and view.opponent_hand.card_count == 10)
 var enemy = view.heroes[0]
 var friendly = view.heroes[1]
 assert(enemy.position == facts.ENEMY_HERO and friendly.position == facts.PLAYER_HERO)
 assert(enemy.portrait_texture == facts.raw_portraits[56] and friendly.portrait_texture == facts.raw_portraits[0])
 assert(enemy.health_text == "17" and friendly.health_text == "0")
 assert(enemy.power_portrait_index == 57 and friendly.power_portrait_index == 21)
 assert(friendly.power_ready and friendly.power_cost_text == "2")
 assert(view.mana.friendly_text == "2/4" and view.mana.opposing_text == "3/5")
 assert(view.mana.crystals.size() == 4 and facts.flow.visuals.samples == [0,1,2,3])
 assert(view.mana.crystals[0].position == Vector2(1114,831))
 assert(is_equal_approx(view.mana.crystals[3].angle,0.3) and is_equal_approx(view.mana.crystals[3].alpha,0.55))
 assert(view.mana.crystals[0].glow_visible and not view.mana.crystals[2].glow_visible)
 assert(view.mana.crystals[0].tint == Color("a1efff") and view.mana.crystals[2].tint == Color("38536c"))
 assert(is_equal_approx(view.mana.crystals[0].glow_alpha,0.09))
 assert(view.decks[0].stack_height == 3 and view.decks[1].stack_height == 0)
 assert(view.decks[0].tooltip.visible and view.decks[0].tooltip.lines == PackedStringArray(["剩余 7 张"]))
 assert(view.drop_zone.visible and view.drop_zone.position == facts.preview_position and is_equal_approx(view.drop_zone.alpha,0.62))
 assert(view.settled_units == [facts.rows[0],facts.rows[2]] and view.animating_units == [facts.rows[1]])
 assert(facts.presentation_queries == 1)
 # Repeated updates reuse each typed resource, and actor payloads remain opaque.
 var hero_id: int = friendly.get_instance_id()
 var gem_id: int = view.mana.crystals[0].get_instance_id()
 var deck_id: int = view.decks[0].get_instance_id()
 assert(adapter.update(facts,resources) == view)
 assert(view.heroes[1].get_instance_id() == hero_id and view.mana.crystals[0].get_instance_id() == gem_id and view.decks[0].get_instance_id() == deck_id)
 assert(facts.presentation_queries == 2)
 facts.aiming = true
 adapter.update(facts,resources)
 assert(facts.target_queries == [1,0])
 assert(enemy.target_outline_visible and not friendly.target_outline_visible)
 facts.native_highlight = Node.new()
 adapter.update(facts,resources)
 assert(not enemy.target_outline_visible)
 facts.native_highlight.free()
 facts.native_highlight = null
 facts.native_endgame = Endgame.new()
 facts.combat_replay.playing = true
 adapter.update(facts,resources)
 assert(not enemy.body_visible and enemy.details_visible and friendly.body_visible and not friendly.details_visible)
 assert(enemy.health_text == "9" and friendly.health_text == "3")
 facts.native_endgame.free()
 facts.native_endgame = null
 facts.power_used = true
 facts.flow.enemy_power_used = true
 adapter.update(facts,resources)
 assert(not friendly.power_ready and friendly.power_cost_text.is_empty())
 assert(not enemy.power_portrait_visible and enemy.power_frame_texture == resources.textures.hero_power_exhausted)
 facts.flow.mode = "practice"
 facts.power_used = false
 facts.pointer = Vector2(948,690)
 adapter.update(facts,resources)
 assert(view.opponent_hand.card_count == 9)
 assert(enemy.portrait_texture == facts.raw_portraits[1] and enemy.power_portrait_index == 22 and enemy.power_portrait_visible)
 assert(view.decks[1].stack_height == 11 and not view.decks[0].tooltip.visible)
 assert(friendly.tooltip.visible and friendly.tooltip.title == "火焰冲击")
 facts.drag_index = 0
 adapter.update(facts,resources)
 assert(not friendly.tooltip.visible)
 facts.drag_index = -1
 facts.reference_fixture = true
 facts.reference_secret = true
 adapter.update(facts,resources)
 assert(friendly.portrait_texture == facts.raw_portraits[17] and enemy.portrait_texture == facts.raw_portraits[18])
 assert(friendly.power_portrait_index == 19 and enemy.power_portrait_index == 20)
 assert(not enemy.power_portrait_visible and enemy.power_cost_text.is_empty())
 assert(enemy.secret_texture == resources.textures.secret_hunter and friendly.secret_texture == null)
 assert(not friendly.tooltip.visible)
 facts.reference_fixture = false
 facts.reference_secret = false
 facts.mana = 12
 facts.max_mana = 10
 facts.elapsed = PI / 10.0
 adapter.update(facts,resources)
 assert(view.mana.crystals.size() == 10 and view.mana.friendly_text == "12/10")
 assert(is_equal_approx(view.drop_zone.alpha,0.72))
 # Native board ownership and phone-hand ownership use distinct original gates.
 facts.source_projection = RefCounted.new()
 facts.flow.visuals.samples.clear()
 adapter.update(facts,resources)
 assert(view.opponent_hand.visible and not enemy.visible and not friendly.visible)
 assert(not view.mana.visible and not view.decks[0].visible and not view.drop_zone.visible)
 assert(facts.flow.visuals.samples.is_empty())
 facts.phone_hand = true
 adapter.update(facts,resources)
 assert(not view.opponent_hand.visible)
 facts.spatial_view = SubViewport.new()
 adapter.update(facts,resources)
 assert(view.has_spatial_layer)
 facts.spatial_view.free()
 facts.spatial_view = null
 facts.source_projection = null
 facts.phone_hand = false
 facts.flow.mode = "normal"
 facts.allies.clear()
 for count in [0,1,3,4,33,34]:
  facts.deck.resize(count)
  adapter.update(facts,resources)
  assert(view.decks[0].stack_height == clampi(ceili(count/3.0),0,11))
 assert(not view.drop_zone.visible and not view.has_spatial_layer)
 facts.free()
 print("WORLD_STATE_ADAPTER_PASS normal/practice/reference/phone gates, replay/endgame/highlight, sampled mana, deck bounds, drop cue and object reuse")
 quit()
