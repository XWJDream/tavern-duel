extends SceneTree
const State = preload("res://scripts/presentation/world_render_state.gd")
const Renderer = preload("res://scripts/presentation/world_renderer.gd")
const Hooks = preload("res://scripts/presentation/world_draw_hooks.gd")
const Primitives = preload("res://scripts/presentation/draw_primitives.gd")

class Surface extends Node2D:
 var draw_pass: Callable
 func _draw():
  if draw_pass.is_valid(): draw_pass.call(self)

class RecordingPrimitives extends Primitives:
 var events: Array[Dictionary] = []
 func panel(_target:CanvasItem,rect,color,border,radius,width): events.append({"kind":"panel","rect":rect,"color":color,"border":border,"radius":radius,"width":width})
 func text(_target:CanvasItem,_resources:DrawResources,txt,baseline,size,color,center=false,serif=false): events.append({"kind":"text","text":txt,"position":baseline,"size":size,"color":color,"center":center,"serif":serif})
 func ellipse(_target:CanvasItem,center,radii,color): events.append({"kind":"ellipse","center":center,"radii":radii,"color":color})
 func arc_ellipse(_target:CanvasItem,center,radii,color,width): events.append({"kind":"arc","center":center,"radii":radii,"color":color,"width":width})
 func portrait(_target:CanvasItem,_resources:DrawResources,index,rect,_fallback): events.append({"kind":"portrait","index":index,"rect":rect})
 func glow(_target:CanvasItem,position,radius,_color,alpha): events.append({"kind":"glow","position":position,"radius":radius,"alpha":alpha})
 func card_back(_target:CanvasItem,_resources:DrawResources,rect): events.append({"kind":"card_back","rect":rect})
 func health_badge(_target:CanvasItem,_resources:DrawResources,position,radius,label,_color=Color.WHITE): events.append({"kind":"health","position":position,"radius":radius,"text":label})
 func stat_text(_target:CanvasItem,_resources:DrawResources,txt,position,size,_color): events.append({"kind":"stat","text":txt,"position":position,"size":size})

func _initialize(): call_deferred("run")

func event_index(events:Array[Dictionary], kind:String, text:String="") -> int:
 for i in events.size():
  if events[i].kind == kind and (text.is_empty() or events[i].get("text","") == text): return i
 return -1

func draw_frame(surface: Surface, view: State, renderer: Renderer, primitives: Primitives, hooks: Hooks):
 surface.draw_pass = func(target:CanvasItem): renderer.draw_world(target, view, primitives, hooks)
 surface.queue_redraw()
 await process_frame
 await process_frame

func run():
 # There is no match host. The pass receives only view resources and drawing hooks.
 var surface := Surface.new()
 root.add_child(surface)
 var renderer := Renderer.new()
 var recorder := RecordingPrimitives.new()
 var hooks := Hooks.new()
 hooks.turn_ui = func(target:CanvasItem):
  assert(target == surface)
  recorder.events.append({"kind":"turn_ui"})
 hooks.staged_ground_shadows = func(target:CanvasItem):
  assert(target == surface)
  recorder.events.append({"kind":"staged_shadows"})
 hooks.unit = func(target:CanvasItem,row:Dictionary):
  assert(target == surface)
  recorder.events.append({"kind":"unit","text":row.label})
 hooks.hand_underlay = func(_target:CanvasItem): recorder.events.append({"kind":"hand_underlay"})
 hooks.post_spatial = func(_target:CanvasItem): recorder.events.append({"kind":"post_spatial"})
 var view := State.new()
 view.shake_offset = Vector2(3, 2)
 view.opponent_hand.visible = true
 view.opponent_hand.card_count = 2
 var enemy := State.Hero.new()
 enemy.visible = true
 enemy.position = Vector2(800, 158)
 enemy.health_text = "enemy-health"
 enemy.power_position = Vector2(948, 196)
 enemy.power_cost_text = "2"
 var friendly := State.Hero.new()
 friendly.visible = true
 friendly.position = Vector2(800, 684)
 friendly.health_text = "friendly-health"
 friendly.power_position = Vector2(948, 690)
 friendly.power_cost_text = "2"
 friendly.power_ready = true
 friendly.power_portrait_visible = true
 friendly.power_portrait_index = 3
 friendly.tooltip.visible = true
 friendly.tooltip.rect = Rect2(1030, 685, 207, 93)
 friendly.tooltip.title = "Power tooltip"
 friendly.tooltip.lines = PackedStringArray(["Line one", "Line two"])
 view.heroes.assign([enemy, friendly])
 view.mana.visible = true
 view.mana.friendly_text = "4/4"
 view.mana.opposing_text = "3/3"
 var gem := State.Mana.Gem.new()
 gem.position = Vector2(1110, 832)
 gem.angle = 0.2
 gem.alpha = 0.7
 gem.tint = Color("a1efff")
 gem.glow_visible = true
 gem.glow_alpha = 0.252
 view.mana.crystals.append(gem)
 var friendly_deck := State.Deck.new()
 friendly_deck.visible = true
 friendly_deck.position = Vector2(1344, 539)
 friendly_deck.stack_height = 2
 friendly_deck.tooltip.visible = true
 friendly_deck.tooltip.rect = Rect2(1159, 504, 165, 75)
 friendly_deck.tooltip.title = "Deck tooltip"
 friendly_deck.tooltip.lines = PackedStringArray(["Remaining 6"])
 var empty_deck := State.Deck.new()
 empty_deck.visible = true
 empty_deck.position = Vector2(1344, 286)
 empty_deck.tooltip.visible = true
 empty_deck.tooltip.title = "Must not draw empty-deck tooltip"
 view.decks.assign([friendly_deck, empty_deck])
 view.drop_zone.visible = true
 view.drop_zone.position = Vector2(800, 496)
 view.drop_zone.alpha = 0.7
 view.has_spatial_layer = true
 # Partitioning belongs to the adapter, so the renderer ignores actor flags.
 view.settled_units.assign([{"label":"S1","animating":true},{"label":"S2"}])
 view.animating_units.assign([{"label":"A1","animating":false}])
 await draw_frame(surface, view, renderer, recorder, hooks)
 var events := recorder.events
 assert(event_index(events,"stat","enemy-health") < event_index(events,"stat","friendly-health"))
 assert(event_index(events,"stat","friendly-health") < event_index(events,"text","4/4"))
 assert(event_index(events,"text","3/3") < event_index(events,"text","Deck tooltip"))
 assert(event_index(events,"text","Deck tooltip") < event_index(events,"turn_ui"))
 assert(event_index(events,"turn_ui") < event_index(events,"ellipse"))
 assert(event_index(events,"ellipse") < event_index(events,"staged_shadows"))
 assert(event_index(events,"staged_shadows") < event_index(events,"unit","S1"))
 assert(event_index(events,"unit","S1") < event_index(events,"unit","S2"))
 assert(event_index(events,"unit","S2") < event_index(events,"unit","A1"))
 assert(events.back().kind == "hand_underlay" and event_index(events,"post_spatial") == -1)
 assert(event_index(events,"text",empty_deck.tooltip.title) == -1)
 var backs := events.filter(func(event:Dictionary): return event.kind == "card_back")
 assert(backs.size() == 3)
 assert(backs[0].rect == Rect2(-78,-110,156,222) and backs[2].rect == Rect2(-78,-116,156,232))
 var stack := events.filter(func(event:Dictionary): return event.kind == "panel" and event.color == Color("c5a744"))
 assert(stack.size() == 3 and stack[0].rect.is_equal_approx(Rect2(1330.8,472.2,38,129)))
 var glow: Dictionary = events[event_index(events,"glow")]
 assert(glow.position == gem.position and is_equal_approx(glow.alpha, 0.252))
 var arcs := events.filter(func(event:Dictionary): return event.kind == "arc")
 assert(arcs.size() == 9 and arcs[0].radii == Vector2(61,61))
 assert(arcs.back().radii == Vector2(48,16) and is_equal_approx(arcs.back().color.a,0.49))
 assert(events[event_index(events,"text","Line two")].position == Vector2(1046,758))
 # Phone/native actors explicitly suppress only these compatibility visuals.
 recorder.events.clear()
 view.opponent_hand.visible = false
 for hero in view.heroes: hero.visible = false
 view.mana.visible = false
 for deck in view.decks: deck.visible = false
 view.drop_zone.visible = false
 view.has_spatial_layer = false
 await draw_frame(surface, view, renderer, recorder, hooks)
 assert(recorder.events.map(func(event:Dictionary): return event.kind) == ["turn_ui","staged_shadows","unit","unit","unit","post_spatial"])
 # A disappearing hero's details gate also hides its power and tooltip.
 recorder.events.clear()
 friendly.visible = true
 friendly.details_visible = false
 await draw_frame(surface, view, renderer, recorder, hooks)
 assert(event_index(recorder.events,"health") == -1 and event_index(recorder.events,"portrait") == -1)
 assert(event_index(recorder.events,"text","Power tooltip") == -1)
 # Exercise real CanvasItem commands and real primitives in a headless draw pass.
 var image := Image.create(2,2,false,Image.FORMAT_RGBA8)
 image.fill(Color.WHITE)
 var texture := ImageTexture.create_from_image(image)
 view.resources.bind(load("res://assets/native_cards/OriginalCards/Fonts/BlizzardGlobal__2407746389514081280.ttf"),load("res://assets/title.ttf"),load("res://assets/original_classic_v14/Belwe-Bold-official-web.ttf"),{"cardback":texture,"health":texture,"mana_crystal":texture},[texture])
 friendly.details_visible = true
 friendly.health_text = "30"
 friendly.power_portrait_index = 0
 friendly.portrait_texture = texture
 friendly.frame_texture = texture
 friendly.power_frame_texture = texture
 friendly.secret_texture = texture
 friendly.target_outline_visible = true
 view.opponent_hand.visible = true
 view.mana.visible = true
 friendly_deck.visible = true
 view.drop_zone.visible = true
 await draw_frame(surface, view, renderer, Primitives.new(), Hooks.new())
 surface.free()
 print("WORLD_RENDERER_PASS typed view-only drawing, pass order, opaque actor callbacks, native suppression, hero details and real headless canvas commands")
 quit()
