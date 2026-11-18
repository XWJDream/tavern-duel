extends SceneTree
const State = preload("res://scripts/presentation/targeting_view_state.gd")
const Adapter = preload("res://scripts/presentation/targeting_view_adapter.gd")
const Renderer = preload("res://scripts/presentation/targeting_renderer.gd")

class MatchFacts extends Node:
 var native_targeting: Node
 var elapsed := 0.3125
 var aiming := true
 var pointer := Vector2(500, 400)
 var target_feedback := {"status":"valid","pos":Vector2(316,20)}
 var rejections: Array[Dictionary] = []
 var aim_queries := 0
 var origin_queries := 0
 func _is_aiming() -> bool:
  aim_queries += 1
  return aiming
 func _aim_origin() -> Vector2:
  origin_queries += 1
  return Vector2(10,20)

class Surface extends Node2D:
 var draw_pass: Callable
 func _draw():
  if draw_pass.is_valid(): draw_pass.call(self)

class RecordingRenderer extends Renderer:
 var cue_ids: Array[int] = []
 func draw_cue(target:CanvasItem,cue:Cue,elapsed:float)->void:
  cue_ids.append(cue.get_instance_id())
  super.draw_cue(target,cue,elapsed)

func _initialize(): call_deferred("run")

func check_points(actual: PackedVector2Array, expected: PackedVector2Array) -> void:
 assert(actual.size() == expected.size())
 for i in actual.size(): assert(actual[i].distance_to(expected[i]) < 0.0001, "%s != %s" % [actual[i],expected[i]])

func golden_geometry() -> void:
 # Fixed numeric fixtures for the legacy sine ribbon, trapezoids and arrowheads.
 var geometry = Renderer.arrow_geometry(Vector2(10,20),Vector2(316,20),0.6,0.3125)
 assert(geometry.segments.size() == 4)
 check_points(geometry.segments[0],PackedVector2Array([Vector2(40,1.7172012),Vector2(74,1.7172012),Vector2(74,47.4672012),Vector2(40,47.4672012)]))
 check_points(geometry.segments[1],PackedVector2Array([Vector2(94,10.461554),Vector2(128,10.461554),Vector2(128,51.711554),Vector2(94,51.711554)]))
 check_points(geometry.segments[2],PackedVector2Array([Vector2(148,12.711554),Vector2(182,12.711554),Vector2(182,49.461554),Vector2(148,49.461554)]))
 check_points(geometry.segments[3],PackedVector2Array([Vector2(202,8.4672012),Vector2(236,8.4672012),Vector2(236,40.7172012),Vector2(202,40.7172012)]))
 check_points(geometry.shadows[0],PackedVector2Array([Vector2(43,6.7172012),Vector2(77,6.7172012),Vector2(77,52.4672012),Vector2(43,52.4672012)]))
 check_points(geometry.highlights[0],PackedVector2Array([Vector2(43,3.7172012),Vector2(71,3.7172012)]))
 check_points(geometry.head,PackedVector2Array([Vector2(324,20),Vector2(287,46),Vector2(298,20),Vector2(287,-6)]))
 assert(geometry.body_color.is_equal_approx(Color(Color("cf3d29"),0.6)))
 assert(geometry.border_color.is_equal_approx(Color(0.29,0.1,0.055,0.6)))
 assert(geometry.shadow_color.is_equal_approx(Color(0.28,0.055,0.025,0.6)))
 assert(geometry.highlight_color.is_equal_approx(Color(1,0.48,0.25,0.6)))
 assert(geometry.head_highlight_color.is_equal_approx(Color(1,0.69,0.4,0.6)))
 var locked = Renderer.arrow_geometry(Vector2(10,20),Vector2(316,20),0.6,0.3125,false,true)
 check_points(locked.head,PackedVector2Array([Vector2(297,20),Vector2(260,46),Vector2(271,20),Vector2(260,-6)]))
 var period = Renderer.arrow_geometry(Vector2(10,20),Vector2(316,20),0.6,0.9375)
 for i in range(4): check_points(period.segments[i],geometry.segments[i])
 var vertical = Renderer.arrow_geometry(Vector2(-30,8),Vector2(-30,-145),1.0,0.0,true)
 assert(vertical.segments.size() == 1)
 check_points(vertical.segments[0],PackedVector2Array([Vector2(-54,5),Vector2(-54,-29),Vector2(-6,-29),Vector2(-6,5)]))
 check_points(vertical.head,PackedVector2Array([Vector2(-30,-153),Vector2(-4,-116),Vector2(-30,-127),Vector2(-56,-116)]))
 assert(vertical.body_color == Color("a52c25"))
 assert(Renderer.arrow_geometry(Vector2.ZERO,Vector2(37.99,0),1,0).head.is_empty())
 var minimum = Renderer.arrow_geometry(Vector2.ZERO,Vector2(38,0),1,0)
 assert(minimum.segments.is_empty())
 check_points(minimum.head,PackedVector2Array([Vector2(46,0),Vector2(9,26),Vector2(20,0),Vector2(9,-26)]))
 var arcs = Renderer.reticle_arcs(Vector2(100,200),0.4)
 assert(arcs.size() == 4)
 assert(arcs[0].center == Vector2(103,204) and arcs[0].radius == 32 and arcs[0].width == 9 and arcs[0].points == 48)
 assert(arcs[0].color.is_equal_approx(Color(0.25,0.07,0.03,0.28)))
 assert(arcs[1].center == Vector2(100,200) and arcs[1].width == 8 and arcs[1].points == 48)
 assert(arcs[2].center == Vector2(99,199) and arcs[2].start == PI and arcs[2].end == PI*1.8 and arcs[2].points == 24 and arcs[2].width == 2)
 assert(arcs[3].radius == 12 and arcs[3].points == 32 and arcs[3].width == 3)
 var prohibited = Renderer.prohibited_geometry(Vector2(100,200),0.4,1.25)
 assert(prohibited.background_radius == 41.25 and prohibited.background_color.is_equal_approx(Color(0.13,0.035,0.02,0.368)))
 assert(prohibited.arcs[0].radius == 36.25 and prohibited.arcs[0].width == 5 and prohibited.arcs[0].points == 48)
 assert(prohibited.arcs[1].center == Vector2(99,199) and prohibited.arcs[1].end == PI*1.55 and prohibited.arcs[1].width == 2 and prohibited.arcs[1].points == 12)
 check_points(prohibited.line,PackedVector2Array([Vector2(74.625,225.375),Vector2(125.375,174.625)]))
 assert(prohibited.line_color.is_equal_approx(Color(1,0.69,0.51,0.4)))

func run():
 golden_geometry()
 var facts := MatchFacts.new()
 var adapter := Adapter.new()
 var view = adapter.prepare(facts)
 assert(view.enabled and view.aim.arrow_visible and view.aim.locked and not view.aim.invalid)
 assert(view.aim.origin == Vector2(10,20) and view.aim.endpoint == Vector2(316,20))
 assert(view.aim.marker_kind == State.Cue.Marker.RETICLE and view.aim.marker_position == view.aim.endpoint)
 var aim_id: int = view.aim.get_instance_id()
 facts.target_feedback.status = "invalid"
 facts.elapsed = PI/18.0
 adapter.prepare(facts)
 assert(view.aim.get_instance_id() == aim_id and view.aim.endpoint == facts.pointer)
 assert(view.aim.marker_kind == State.Cue.Marker.PROHIBITED and view.aim.invalid and not view.aim.locked)
 assert(is_equal_approx(view.aim.marker_alpha,0.85) and is_equal_approx(view.aim.marker_scale,1.04))
 facts.target_feedback.status = ""
 adapter.prepare(facts)
 assert(not view.aim.locked and not view.aim.invalid and view.aim.marker_kind == State.Cue.Marker.NONE)
 assert(view.aim.endpoint == facts.pointer)
 facts.rejections.assign([
  {"origin":Vector2(10,20),"p":Vector2(314,82),"life":0.75,"max":1.0},
  {"origin":Vector2.ZERO,"p":Vector2(200,200),"life":0.5,"max":1.0}
 ])
 facts.aiming = false
 adapter.prepare(facts)
 assert(not view.aim.arrow_visible and view.aim.marker_kind == State.Cue.Marker.NONE)
 assert(view.rejections[0].arrow_visible and view.rejections[0].invalid and not view.rejections[0].locked)
 assert(view.rejections[0].endpoint.is_equal_approx(Vector2(76.5,33.5625)))
 assert(is_equal_approx(view.rejections[0].arrow_alpha,0.4875))
 assert(view.rejections[0].marker_position.is_equal_approx(Vector2(313.6054566,82)))
 assert(is_equal_approx(view.rejections[0].marker_alpha,0.75) and is_equal_approx(view.rejections[0].marker_scale,1.1767766953))
 assert(not view.rejections[1].arrow_visible and is_equal_approx(view.rejections[1].marker_scale,1.25))
 var rejection_id: int = view.rejections[0].get_instance_id()
 facts.rejections[0].life = 0.5
 adapter.prepare(facts)
 assert(view.rejections[0].get_instance_id() == rejection_id and not view.rejections[0].arrow_visible)
 # Draw all branches with real CanvasItem commands, preserving the caller transform.
 var surface := Surface.new()
 root.add_child(surface)
 var renderer := RecordingRenderer.new()
 surface.draw_pass = func(target:CanvasItem):
  target.draw_set_transform(Vector2(7,9),0.2,Vector2(1.2,0.8))
  renderer.draw(target,view)
 for status in ["valid","invalid",""]:
  renderer.cue_ids.clear()
  facts.aiming = true
  facts.elapsed = 0.3125
  facts.target_feedback.status = status
  facts.rejections[0].life = 0.75
  adapter.prepare(facts)
  surface.queue_redraw()
  await process_frame
  await process_frame
  assert(renderer.cue_ids == [aim_id,view.rejections[0].get_instance_id(),view.rejections[1].get_instance_id()])
 # Native targeting suppresses both active aim and rejections before sampling.
 facts.native_targeting = Node.new()
 var aim_queries := facts.aim_queries
 var origin_queries := facts.origin_queries
 facts.rejections[0].max = 0.0
 adapter.prepare(facts)
 assert(not view.enabled and facts.aim_queries == aim_queries and facts.origin_queries == origin_queries)
 renderer.cue_ids.clear()
 surface.queue_redraw()
 await process_frame
 await process_frame
 assert(renderer.cue_ids.is_empty())
 facts.native_targeting.free()
 facts.native_targeting = null
 facts.rejections.clear()
 facts.aiming = false
 adapter.prepare(facts)
 assert(view.enabled and not view.aim.arrow_visible and view.rejections.is_empty())
 surface.free()
 facts.free()
 print("TARGETING_VIEW_PASS numeric arrow/reticle/prohibited goldens, final-state adapter, rejection lifecycle/order, native no-op and real headless Canvas branches")
 quit()
