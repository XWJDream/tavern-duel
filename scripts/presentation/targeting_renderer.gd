extends RefCounted
const State = preload("res://scripts/presentation/targeting_view_state.gd")
const Cue = preload("res://scripts/presentation/targeting_cue.gd")
const ArrowGeometry = preload("res://scripts/presentation/targeting_arrow_geometry.gd")
## Compatibility targeting drawing from final view facts. Never changes transforms.

func draw(target: CanvasItem, view: State) -> void:
 if not view.enabled: return
 draw_cue(target, view.aim, view.elapsed)
 for rejection in view.rejections: draw_cue(target, rejection, view.elapsed)

func draw_cue(target: CanvasItem, cue: Cue, elapsed: float) -> void:
 if cue.arrow_visible: draw_segmented_arrow(target, cue.origin, cue.endpoint, cue.arrow_alpha, elapsed, cue.invalid, cue.locked)
 match cue.marker_kind:
  Cue.Marker.RETICLE: draw_target_reticle(target, cue.marker_position, cue.marker_alpha)
  Cue.Marker.PROHIBITED: draw_prohibited(target, cue.marker_position, cue.marker_alpha, cue.marker_scale)

func draw_target_reticle(target: CanvasItem, position: Vector2, alpha: float) -> void:
 for arc in reticle_arcs(position, alpha): _draw_arc(target, arc)

func draw_prohibited(target: CanvasItem, position: Vector2, alpha: float, scale_amount: float) -> void:
 var geometry := prohibited_geometry(position, alpha, scale_amount)
 target.draw_circle(position, geometry.background_radius, geometry.background_color)
 _draw_arc(target, geometry.arcs[0])
 target.draw_line(geometry.line[0], geometry.line[1], geometry.line_color, 8, true)
 _draw_arc(target, geometry.arcs[1])

func _draw_arc(target: CanvasItem, arc: Dictionary) -> void:
 target.draw_arc(arc.center, arc.radius, arc.start, arc.end, arc.points, arc.color, arc.width, true)

func draw_segmented_arrow(target: CanvasItem, origin: Vector2, endpoint: Vector2, alpha: float, elapsed: float, invalid: bool = false, locked: bool = false) -> void:
 var geometry := arrow_geometry(origin, endpoint, alpha, elapsed, invalid, locked)
 for i in geometry.segments.size():
  var polygon := geometry.segments[i]
  target.draw_colored_polygon(geometry.shadows[i], geometry.shadow_color)
  target.draw_colored_polygon(polygon, geometry.body_color)
  target.draw_polyline(polygon + PackedVector2Array([polygon[0]]), geometry.border_color, 2, true)
  target.draw_line(geometry.highlights[i][0], geometry.highlights[i][1], geometry.highlight_color, 3, true)
 if geometry.head.is_empty(): return
 var head := geometry.head
 target.draw_colored_polygon(head, geometry.body_color)
 target.draw_polyline(head + PackedVector2Array([head[0]]), geometry.border_color, 3, true)
 target.draw_line(head[0], head[1], geometry.head_highlight_color, 3, true)

static func arrow_geometry(origin: Vector2, endpoint: Vector2, alpha: float, elapsed: float, invalid: bool = false, locked: bool = false) -> ArrowGeometry:
 var geometry := ArrowGeometry.new()
 var delta := endpoint - origin
 if delta.length() < 38: return geometry
 var direction := delta.normalized()
 var normal := Vector2(-direction.y, direction.x)
 var count := maxi(0, int((delta.length() - 80) / 51))
 var flow := fmod(elapsed * 1.6, 1.0)
 geometry.body_color = Color("a52c25") if invalid else Color("cf3d29")
 geometry.body_color.a = alpha
 geometry.border_color = Color(0.29, 0.1, 0.055, alpha)
 geometry.shadow_color = Color(0.28, 0.055, 0.025, alpha)
 geometry.highlight_color = Color(1, 0.48, 0.25, alpha)
 geometry.head_highlight_color = Color(1, 0.69, 0.4, alpha)
 for i in range(count):
  var t := (float(i) + flow) / maxf(count, 1)
  var p := origin + delta.normalized() * (20 + (i + flow) * (delta.length() - 90) / maxf(count, 1)) + normal * sin(t * PI) * 12
  var width := lerpf(24, 15, t)
  var polygon := PackedVector2Array([p - direction * 17 - normal * width, p + direction * 17 - normal * width, p + direction * 17 + normal * width, p - direction * 17 + normal * width])
  var shadow := PackedVector2Array()
  for point in polygon: shadow.append(point + Vector2(3, 5))
  geometry.segments.append(polygon)
  geometry.shadows.append(shadow)
  geometry.highlights.append(PackedVector2Array([p - direction * 14 - normal * (width - 2), p + direction * 14 - normal * (width - 2)]))
 var tip := endpoint - direction * 27 if locked else endpoint
 geometry.head = PackedVector2Array([tip + direction * 8, tip - direction * 29 + normal * 26, tip - direction * 18, tip - direction * 29 - normal * 26])
 return geometry

static func reticle_arcs(position: Vector2, alpha: float) -> Array[Dictionary]:
 return [
  {"center":position + Vector2(3,4),"radius":32,"start":0.0,"end":TAU,"points":48,"color":Color(0.25,0.07,0.03,alpha*0.7),"width":9},
  {"center":position,"radius":32,"start":0.0,"end":TAU,"points":48,"color":Color(0.8,0.13,0.08,alpha),"width":8},
  {"center":position + Vector2(-1,-1),"radius":32,"start":PI,"end":PI*1.8,"points":24,"color":Color(1,0.39,0.18,alpha),"width":2},
  {"center":position,"radius":12,"start":0.0,"end":TAU,"points":32,"color":Color(0.88,0.2,0.12,alpha),"width":3}
 ]

static func prohibited_geometry(position: Vector2, alpha: float, scale_amount: float) -> Dictionary:
 var radius := 29 * scale_amount
 return {
  "background_radius":radius + 5,"background_color":Color(0.13,0.035,0.02,0.92*alpha),
  "arcs":[
   {"center":position,"radius":radius,"start":0.0,"end":TAU,"points":48,"color":Color(1,0.24,0.15,alpha),"width":5},
   {"center":position + Vector2(-1,-1),"radius":radius,"start":PI,"end":PI*1.55,"points":12,"color":Color(1,0.72,0.45,alpha),"width":2}
  ],
  "line":PackedVector2Array([position + Vector2(-radius*0.7,radius*0.7),position + Vector2(radius*0.7,-radius*0.7)]),
  "line_color":Color(1,0.69,0.51,alpha)
 }
