extends RefCounted
## Shared screen-space geometry for hit testing, legacy cards, spatial cards and
## shadow drawing. No match, input or rule dependencies.
const CARD_FACE_SCALE = Vector2(0.975, 0.938)
const CARD_FACE_OFFSET = Vector2(0, -7.192)
const GROUND_SHADOW_COLOR = Color(0.13, 0.115, 0.065)
const GROUND_SHADOW_LAYERS = 12
var _card_surface_base := PackedVector2Array()
var unit_shadow_meshes: Dictionary = {}
var hand_shadow_meshes: Dictionary = {}

func surface_outline(factor=1.0) -> PackedVector2Array:
	# Compute the fixed frame/offset once; native packed-array scaling returns
	# caller-owned points without caching unbounded animated lift factors.
	if _card_surface_base.is_empty():
		var points = PackedVector2Array([Vector2(-78.000,-90.840), Vector2(-77.112,-94.351), Vector2(-76.224,-96.398), Vector2(-75.040,-97.569), Vector2(-73.560,-99.032), Vector2(-72.080,-100.202), Vector2(-69.120,-101.665), Vector2(-66.159,-102.250), Vector2(-63.199,-102.250), Vector2(-60.239,-102.250), Vector2(-57.279,-102.250), Vector2(-54.319,-102.250), Vector2(-51.359,-102.250), Vector2(-48.398,-102.250), Vector2(-45.438,-102.250), Vector2(-42.478,-102.250), Vector2(-39.518,-102.250), Vector2(-36.558,-102.250), Vector2(-33.598,-102.250), Vector2(-30.638,-102.250), Vector2(-27.677,-104.883), Vector2(-24.717,-107.516), Vector2(-21.757,-109.271), Vector2(-18.797,-111.026), Vector2(-15.837,-112.489), Vector2(-12.877,-113.367), Vector2(-9.917,-114.537), Vector2(-6.956,-115.122), Vector2(-3.996,-115.415), Vector2(-1.036,-115.707), Vector2(1.924,-115.707), Vector2(4.884,-115.122), Vector2(7.844,-114.830), Vector2(10.805,-113.952), Vector2(13.765,-113.074), Vector2(16.725,-112.197), Vector2(19.685,-110.441), Vector2(22.645,-108.979), Vector2(25.605,-106.931), Vector2(28.565,-104.590), Vector2(31.526,-102.250), Vector2(34.486,-102.250), Vector2(37.446,-102.250), Vector2(40.406,-102.250), Vector2(43.366,-102.250), Vector2(46.326,-102.250), Vector2(49.287,-101.079), Vector2(52.247,-102.250), Vector2(55.207,-102.250), Vector2(58.167,-102.250), Vector2(61.127,-102.250), Vector2(64.087,-102.250), Vector2(67.047,-102.250), Vector2(70.008,-102.250), Vector2(72.968,-100.787), Vector2(74.448,-99.032), Vector2(75.928,-97.276), Vector2(77.112,-94.936), Vector2(77.704,-47.541), Vector2(77.704,-31.743), Vector2(77.112,107.516), Vector2(75.928,110.149), Vector2(74.448,112.197), Vector2(72.968,113.952), Vector2(70.008,114.830), Vector2(67.047,115.415), Vector2(64.087,115.415), Vector2(61.127,115.415), Vector2(58.167,115.415), Vector2(55.207,115.415), Vector2(52.247,115.415), Vector2(49.287,115.415), Vector2(46.326,115.415), Vector2(43.366,115.415), Vector2(40.406,115.415), Vector2(37.446,115.415), Vector2(34.486,115.415), Vector2(31.526,115.415), Vector2(28.565,115.415), Vector2(25.605,115.415), Vector2(22.645,115.415), Vector2(19.685,115.415), Vector2(16.725,115.415), Vector2(13.765,115.415), Vector2(10.805,115.415), Vector2(7.844,115.415), Vector2(4.884,115.415), Vector2(1.924,115.415), Vector2(-1.036,115.122), Vector2(-3.996,115.122), Vector2(-6.956,115.122), Vector2(-9.917,115.122), Vector2(-12.877,115.122), Vector2(-15.837,115.122), Vector2(-18.797,115.122), Vector2(-21.757,114.537), Vector2(-24.717,115.122), Vector2(-27.677,115.122), Vector2(-30.638,115.122), Vector2(-33.598,115.122), Vector2(-36.558,115.122), Vector2(-39.518,115.122), Vector2(-42.478,115.122), Vector2(-45.438,115.122), Vector2(-48.398,115.122), Vector2(-51.359,115.122), Vector2(-54.319,115.122), Vector2(-57.279,115.122), Vector2(-60.239,115.122), Vector2(-63.199,115.122), Vector2(-66.159,115.122), Vector2(-69.120,114.245), Vector2(-72.080,113.074), Vector2(-73.560,112.197), Vector2(-75.040,110.734), Vector2(-76.224,109.271), Vector2(-77.112,107.516), Vector2(-78.000,92.010)])
		for i in range(points.size()):points[i]=points[i]*CARD_FACE_SCALE+CARD_FACE_OFFSET
		_card_surface_base=points
	return Transform2D(Vector2(factor,0),Vector2(0,factor),Vector2.ZERO)*_card_surface_base

func card_shadow_pose(c: Dictionary) -> Dictionary:
	var height=maxf(0.0,float(c.get("lift",0.0)))
	var board_weight=1.0 if c.has("phase") else smoothstep(760.0,600.0,float(c.pos.y))
	var raised=clampf(height/55.0,0.0,1.0)
	var staged_raise=smoothstep(55.0,70.0,height)
	var hand_offset=Vector2(7+height*0.24,8+height*0.32)
	# The held source shadow leans; the raised full face becomes straighter and
	# shorter in table projection. A translated upright card made its crown
	# 11px (held) / 24px (staged) too high at the 960x540 comparison scale.
	var board_offset=Vector2(-2.05*height,14.0+height*0.98)
	board_offset+=Vector2(lerpf(6.7,9.2,staged_raise),lerpf(11.0,18.3,staged_raise))*raised
	var projection_weight=board_weight*raised
	var velocity: Vector2=c.get("spring",Vector2.ZERO)
	var motion_shear=clampf(velocity.y*0.0038,-0.18,0.18)
	return {"center":c.pos+hand_offset.lerp(board_offset,board_weight),
		"scale":Vector2(1.0,lerpf(1.0,lerpf(0.91,0.84,staged_raise),projection_weight))*float(c.scale),
		"angle":float(c.angle)*lerpf(1.0,0.3,projection_weight),"shear":motion_shear*projection_weight,
		"softness":lerpf(3.0,6.0,clampf(height/70.0,0.0,1.0)),
		"opacity":lerpf(0.17,0.24,board_weight),"height":height}

func card_shadow_outline(c: Dictionary, spread: float = 0.0) -> PackedVector2Array:
	return projected_card_outline(card_shadow_pose(c), spread)

func projected_card_outline(pose: Dictionary, spread: float = 0.0) -> PackedVector2Array:
	# The draw pass samples one pose for all layers; callers retain the old API.
	var path=surface_outline()
	# Apply the live card's in-plane tilt BEFORE the oblique table projection.
	# This preserves the frame silhouette while pitching/shearing the shadow;
	# it is neither an oval nor an enlarged upright rectangular sprite.
	for i in range(path.size()):
		var point=(path[i].rotated(pose.angle))*pose.scale
		point.x+=point.y*pose.shear
		if not is_zero_approx(spread):
			point*=Vector2(1.0+spread/(78.0*maxf(0.1,pose.scale.x)),1.0+spread/(116.0*maxf(0.1,pose.scale.y)))
		path[i]=point
	return path

func unit_shadow_pose(u: Dictionary) -> Dictionary:
	var height=maxf(0.0,float(u.get("lift",0.0)))
	var raised=clampf(height/54.0,0.0,1.0)
	# During the final descent the source oval briefly turns/narrows in projection.
	# Apply this only to a summon; ordinary attack recoil keeps a stable footprint.
	var descent=sin(PI*raised) if u.get("summon_shadow",false) else 0.0
	# The shadow stays out to the left while the physical body starts falling,
	# then runs into the contact point in the last frames (source +3.20–3.40s).
	var projected_height=54.0*pow(raised,0.25) if u.get("summon_shadow",false) else height
	var size=float(u.get("scale",1.0))
	return {"center":u.pos+Vector2(-5.0-projected_height*2.95,10.0+projected_height*0.96),
		"radii":Vector2(49.0-24.0*descent,61.0)*size,
		"angle":float(u.get("rotation",0.0))-0.95*descent,
		"softness":lerpf(2.0,5.5,raised),
		"opacity":lerpf(0.32,0.245,raised),"height":height}

func unit_shadow_mesh(layer:int)->ArrayMesh:
	assert(layer>=1 and layer<=GROUND_SHADOW_LAYERS)
	if unit_shadow_meshes.has(layer):return unit_shadow_meshes[layer]
	var spread=2.0*float(layer)/GROUND_SHADOW_LAYERS
	var radii=Vector2(49,61)+Vector2.ONE*spread
	var points=PackedVector2Array()
	for i in range(64):
		var a=i*TAU/64
		points.append(Vector2.ZERO+Vector2(cos(a)*radii.x,sin(a)*radii.y))
	var arrays=[];arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=points
	arrays[Mesh.ARRAY_INDEX]=Geometry2D.triangulate_polygon(points)
	var mesh=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},Mesh.ARRAY_FLAG_USE_2D_VERTICES)
	unit_shadow_meshes[layer]=mesh
	return mesh

func hand_shadow_mesh(layer:int)->ArrayMesh:
	assert(layer>=1 and layer<=5)
	if hand_shadow_meshes.has(layer):return hand_shadow_meshes[layer]
	var points=surface_outline(1+layer*0.018)
	var arrays=[];arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=points
	arrays[Mesh.ARRAY_INDEX]=Geometry2D.triangulate_polygon(points)
	var mesh=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},Mesh.ARRAY_FLAG_USE_2D_VERTICES)
	hand_shadow_meshes[layer]=mesh
	return mesh
