extends RefCounted
const State = preload("res://scripts/presentation/world_render_state.gd")
const Hooks = preload("res://scripts/presentation/world_draw_hooks.gd")
const Primitives = preload("res://scripts/presentation/draw_primitives.gd")
const Resources = preload("res://scripts/presentation/draw_resources.gd")
const Hand = preload("res://scripts/presentation/world_hand_view.gd")
const Hero = preload("res://scripts/presentation/world_hero_view.gd")
const Mana = preload("res://scripts/presentation/world_mana_view.gd")
const Deck = preload("res://scripts/presentation/world_deck_view.gd")
const DropZone = preload("res://scripts/presentation/world_drop_zone_view.gd")
const Tooltip = preload("res://scripts/presentation/world_tooltip_view.gd")
## Ordered world drawing from view data. No match, rule, input or entity lookup.

func draw_world(target: CanvasItem, view: State, primitives: Primitives, hooks: Hooks) -> void:
 target.draw_set_transform(view.shake_offset)
 draw_opponent_hand(target, view.opponent_hand, view.resources, primitives, view.shake_offset)
 for hero in view.heroes: draw_hero(target, hero, view.resources, primitives, view.shake_offset)
 draw_mana(target, view.mana, view.resources, primitives)
 for deck in view.decks: draw_deck(target, deck, view.resources, primitives, view.shake_offset)
 if hooks.turn_ui.is_valid(): hooks.turn_ui.call(target)
 draw_drop_zone(target, view.drop_zone, primitives)
 if hooks.staged_ground_shadows.is_valid(): hooks.staged_ground_shadows.call(target)
 if hooks.unit.is_valid():
  for row in view.settled_units: hooks.unit.call(target, row)
  for row in view.animating_units: hooks.unit.call(target, row)
 if view.has_spatial_layer:
  if hooks.hand_underlay.is_valid(): hooks.hand_underlay.call(target)
 elif hooks.post_spatial.is_valid(): hooks.post_spatial.call(target)

func draw_opponent_hand(target: CanvasItem, view: Hand, resources: Resources, p: Primitives, shake: Vector2) -> void:
 if not view.visible: return
 for i in view.card_count:
  var off := i - (view.card_count - 1) * 0.5
  target.draw_set_transform(Vector2(800 + off * 50, 8 + off * off * 4), off * -0.09, Vector2(0.57, 0.57))
  p.card_back(target, resources, Rect2(-78, -110, 156, 222))
 target.draw_set_transform(shake)

func draw_hero(target: CanvasItem, view: Hero, resources: Resources, p: Primitives, shake: Vector2) -> void:
 if not view.visible: return
 if view.body_visible:
  target.draw_set_transform(view.position + shake)
  var outline: PackedVector2Array = Primitives.arch_shape(Vector2(64, 77))
  var uv := PackedVector2Array()
  for point in outline: uv.append((point + Vector2(70, 84)) / Vector2(140, 168))
  if view.portrait_texture != null:
   target.draw_polygon(outline, PackedColorArray([Color("dad4bd")]), uv, view.portrait_texture)
  if view.frame_texture != null: target.draw_texture_rect(view.frame_texture, Rect2(-76, -79, 152, 165), false)
  if view.target_outline_visible: target.draw_polyline(outline + PackedVector2Array([outline[0]]), Color(1, 0.74, 0.26, 0.85), 6, true)
  if view.details_visible:
   p.health_badge(target, resources, Vector2(60, 66), 22, "")
   p.stat_text(target, resources, view.health_text, Vector2(59, 73), 29, Color.WHITE)
 target.draw_set_transform(shake)
 if not view.details_visible: return
 target.draw_set_transform(view.power_position + shake)
 if view.power_ready:
  for i in range(7, 0, -1): p.arc_ellipse(target, Vector2.ZERO, Vector2(54 + i, 54 + i), Color(0.28, 1.0, 0.08, 0.035), 3.0)
 if view.power_portrait_visible: p.portrait(target, resources, view.power_portrait_index, Rect2(-43, -42, 88, 88), Color.WHITE)
 if view.power_frame_texture != null: target.draw_texture_rect(view.power_frame_texture, Rect2(-72, -84, 144, 144), false)
 if not view.power_cost_text.is_empty(): p.stat_text(target, resources, view.power_cost_text, Vector2(0, -49), 25, Color.WHITE)
 target.draw_set_transform(shake)
 if view.secret_texture != null:
  target.draw_texture_rect(view.secret_texture, Rect2(view.position - Vector2(85, 91), Vector2(170, 170)), false)
  p.stat_text(target, resources, "?", view.position + Vector2(-3, -62), 24, Color.WHITE)
 draw_tooltip(target, view.tooltip, resources, p)

func draw_mana(target: CanvasItem, view: Mana, resources: Resources, p: Primitives) -> void:
 if not view.visible: return
 p.panel(target, Rect2(1014, 813, 81, 33), Color("d8d9c8"), Color("6f7c7a"), 16, 2)
 p.panel(target, Rect2(1019, 817, 71, 25), Color("3682aa"), Color("a8e1ee"), 12, 2)
 p.text(target, resources, view.friendly_text, Vector2(1055, 838), 20, Color("eff9ff"), true, true)
 var texture: Texture2D = resources.textures.get("mana_crystal")
 for gem in view.crystals:
  target.draw_set_transform(gem.position, gem.angle)
  if texture != null: target.draw_texture_rect(texture, Rect2(-12, -16, 24, 32), false, Color(gem.tint, gem.alpha))
  target.draw_set_transform(Vector2.ZERO)
  if gem.glow_visible: p.glow(target, gem.position, 17, Color("71dfff"), gem.glow_alpha)
 p.panel(target, Rect2(980, 38, 76, 31), Color("d1d8ca"), Color("627b7d"), 14, 2)
 p.panel(target, Rect2(985, 42, 66, 23), Color("3b92bd"), Color("b0e3ed"), 11, 1)
 p.text(target, resources, view.opposing_text, Vector2(1018, 61), 18, Color("eff9ff"), true, true)

func draw_deck(target: CanvasItem, view: Deck, resources: Resources, p: Primitives, shake: Vector2) -> void:
 if not view.visible: return
 var position := view.position
 if view.stack_height == 0:
  p.panel(target, Rect2(position - Vector2(20, 65), Vector2(40, 130)), Color(0.12, 0.07, 0.03, 0.4), Color("806641"), 5, 1)
  return
 for i in range(view.stack_height, -1, -1):
  var x := position.x + float(i) * 2.4
  p.panel(target, Rect2(x - 18, position.y - 65 - i * 0.9, 38, 129), Color("c5a744"), Color("e3d36d"), 5, 1)
 target.draw_set_transform(position + shake, 0.0, Vector2(0.23, 0.55))
 p.card_back(target, resources, Rect2(-78, -116, 156, 232))
 target.draw_set_transform(shake)
 draw_tooltip(target, view.tooltip, resources, p)

func draw_drop_zone(target: CanvasItem, view: DropZone, p: Primitives) -> void:
 if not view.visible: return
 var position := view.position
 p.ellipse(target, position + Vector2(0, 44), Vector2(53, 18), Color(0.1, 0.24, 0.17, 0.18))
 p.ellipse(target, position, Vector2(49, 64), Color(0.38, 0.72, 0.9, 0.08))
 p.arc_ellipse(target, position, Vector2(52, 67), Color(0.53, 0.85, 1, view.alpha), 3)
 p.arc_ellipse(target, position + Vector2(0, 44), Vector2(48, 16), Color(0.61, 0.9, 1, view.alpha * 0.7), 2)

func draw_tooltip(target: CanvasItem, view: Tooltip, resources: Resources, p: Primitives) -> void:
 if view == null or not view.visible: return
 p.panel(target, view.rect, Color(0.12, 0.075, 0.045, 0.96), Color("caa56a").darkened(0.1), 10, 2)
 p.text(target, resources, view.title, view.rect.position + Vector2(16, 28), 17, Color("f5e4bd"))
 for i in view.lines.size(): p.text(target, resources, view.lines[i], view.rect.position + Vector2(16, 51 + i * 22), 13, Color("caa56a"))
