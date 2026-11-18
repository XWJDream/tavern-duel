extends RefCounted
## Canvas drawing operations with explicit targets and font/texture bindings.
## No match or rule state. Retained draw resources belong to this instance.
const DrawResources = preload("res://scripts/presentation/draw_resources.gd")
var panel_styles: Dictionary = {}

func panel(target:CanvasItem, rect, color, border, radius, width):
	target.draw_style_box(panel_style(color,border,radius,width),rect)

func panel_style(color,border,radius,width)->StyleBoxFlat:
	# Internal immutable draw resources; rect/transform remain per-call inputs.
	# Bound animated-color/style diversity instead of retaining it indefinitely.
	var key=[color,border,int(radius),int(width)]
	var style:StyleBoxFlat=panel_styles.get(key)
	if style==null:
		if panel_styles.size()>=64:panel_styles.clear()
		style=StyleBoxFlat.new()
		style.bg_color=color;style.border_color=border
		style.set_corner_radius_all(radius);style.set_border_width_all(width)
		style.anti_aliasing=true;style.anti_aliasing_size=1.0
		panel_styles[key]=style
	return style

func text(target:CanvasItem, resources:DrawResources, txt, baseline, size, color, center = false, serif = false):
	var f = resources.text_font(txt,serif)
	var pos = baseline
	if center: pos.x -= f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x * 0.5
	# Tiny dark letterpress shadow keeps type crisp against illustrated textures.
	target.draw_string(f, pos + Vector2(0, 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.035, 0.02, 0.01, color.a * 0.65))
	target.draw_string(f, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)

func ellipse(target:CanvasItem, center, radii, color):
	var points=ellipse_points(center,radii)
	target.draw_colored_polygon(points,color)

func arc_ellipse(target:CanvasItem, center, radii, color, width):
	var points=ellipse_points(center,radii,true)
	target.draw_polyline(points,color,width,true)

func portrait(target:CanvasItem, resources:DrawResources, index, rect, fallback):
	if index < resources.portraits.size(): target.draw_texture_rect(resources.portraits[index], rect, false)
	else:
		ellipse(target, rect.get_center(), rect.size * 0.5, fallback.darkened(0.4))
		ellipse(target, rect.get_center() + Vector2(0, -10), rect.size * Vector2(0.22, 0.25), fallback)
		ellipse(target, rect.get_center() + Vector2(0, 32), rect.size * Vector2(0.34, 0.3), fallback.darkened(0.2))

func gem(target:CanvasItem, resources:DrawResources, p, radius, color, label, text_size, text_color = Color.WHITE):
	if resources.textures.has("cost-mana") and label != "?":
		target.draw_texture_rect(resources.textures["cost-mana"],Rect2(p-Vector2(radius,radius*1.04),Vector2(radius*2,radius*2.08)),false)
		stat_text(target, resources, label,p+Vector2(0,text_size*0.32),text_size,text_color)
		return
	target.draw_circle(p + Vector2(2, 3), radius + 2, Color(0.08, 0.04, 0.025, 0.65))
	target.draw_circle(p, radius + 1, Color("3d2d22"))
	target.draw_circle(p, radius - 1, Color("cbb583"))
	target.draw_circle(p, radius - 4, color)
	target.draw_arc(p, radius - 5, PI * 1.06, PI * 1.83, 24, color.lightened(0.4), 3, true)
	target.draw_circle(p + Vector2(-radius * 0.25, -radius * 0.35), radius * 0.22, Color(1, 1, 1, 0.12))
	text(target, resources, label, p + Vector2(0, text_size * 0.35), text_size, text_color, true, true)

func glow(target:CanvasItem, p, radius, color, alpha):
	for i in range(8, 0, -1):
		var ratio = i / 8.0
		target.draw_circle(p, radius * ratio, Color(color, alpha * (1 - ratio) * 0.3))

func card_back(target:CanvasItem, resources:DrawResources, rect):
	if resources.textures.has("cardback"): target.draw_texture_rect(resources.textures.cardback,rect,false)
	else: panel(target, rect,Color("385179"),Color("c3a14e"),7,3)

static func arch_shape(r):
	var pts=PackedVector2Array([Vector2(-r.x,r.y),Vector2(-r.x,-r.y*0.23)])
	for i in range(25):
		var a=PI+PI*i/24
		pts.append(Vector2(cos(a)*r.x,-r.y*0.23+sin(a)*r.y*0.77))
	pts.append(Vector2(r.x,r.y))
	return pts

func health_badge(target:CanvasItem, resources:DrawResources, p,r,label,col=Color.WHITE):
	if resources.textures.has("health"):
		target.draw_texture_rect(resources.textures["health"],Rect2(p-Vector2(r*0.85,r*1.38),Vector2(r*1.7,r*2.45)),false)
		badge_number(target, resources, label,p+Vector2(0,r*0.54),r,col)
		return
	# Classic health reads as an upward-pointed drop, with a full rounded base.
	# Smooth curves and directional vertex colours give the small gem real volume.
	var edge=stat_drop_contour(p,r)
	var inset=stat_drop_contour(p,r*0.86)
	var shadow=PackedVector2Array()
	for v in edge: shadow.append(v+Vector2(r*0.07,r*0.12))
	target.draw_colored_polygon(shadow,Color(0.04,0.025,0.018,0.72))
	target.draw_colored_polygon(edge,Color("20221c"))
	stat_bevel_ring(target, edge,inset,p,r,Color("c6b894"),Color("343b30"))
	stat_domed_face(target, inset,p+Vector2(-r*0.16,r*0.16),Color("fa4e26"),Color("7b1014"),Color("a91814"),p,r)
	# A darker ruby tip and a soft amber reflection low on the left, as in the
	# reference's sculpted gem; neither is an independent animated state effect.
	var shine=PackedVector2Array()
	for i in range(29,43): shine.append(inset[i])
	target.draw_polyline(shine,Color(1.0,0.53,0.23,0.72),maxf(0.9,r*0.075),true)
	var glint=PackedVector2Array()
	for i in range(34,39): glint.append(inset[i]+Vector2(r*0.055,0))
	target.draw_polyline(glint,Color(1.0,0.86,0.55,0.8),maxf(0.8,r*0.055),true)
	badge_number(target, resources, label,p+Vector2(0,r*0.54),r,col)

func attack_badge(target:CanvasItem, resources:DrawResources, p,r,label):
	if resources.textures.has("attack-minion"):
		target.draw_texture_rect(resources.textures["attack-minion"],Rect2(p-Vector2(r*1.07,r*1.2),Vector2(r*2.14,r*2.4)),false)
		badge_number(target, resources, label,p+Vector2(0,r*0.54),r,Color.WHITE)
		return
	# Rounded gold medallion with the two diagonal metal spurs visible on the
	# classic icon. The old eight-point flat star deliberately is not reused.
	var edge=PackedVector2Array()
	var inset=PackedVector2Array()
	for i in range(64):
		var a=TAU*i/64.0
		edge.append(p+Vector2(cos(a),sin(a)*0.98)*r)
		inset.append(p+Vector2(cos(a),sin(a)*0.98)*r*0.79)
	ellipse(target, p+Vector2(r*0.08,r*0.12),Vector2(r*1.04,r),Color(0.045,0.03,0.018,0.76))
	target.draw_colored_polygon(edge,Color("24271d"))
	stat_bevel_ring(target, edge,inset,p,r,Color("c2b993"),Color("434632"))
	stat_domed_face(target, inset,p+Vector2(-r*0.22,r*0.14),Color("fff3a1"),Color("bc8416"),Color("e9b82c"),p,r)
	# Convex inner gold reflection, with an irregularly lit dark-gold bezel.
	target.draw_arc(p,r*0.72,PI*0.70,PI*1.06,16,Color(1.0,0.91,0.39,0.92),maxf(1.1,r*0.10),true)
	target.draw_arc(p,r*0.72,-PI*0.42,-PI*0.08,16,Color(0.50,0.31,0.055,0.76),maxf(0.9,r*0.065),true)
	for flip in [-1.0,1.0]:
		var spur=PackedVector2Array([p+Vector2(0.58,0.42)*r*flip,p+Vector2(0.96,0.35)*r*flip,p+Vector2(1.02,1.03)*r*flip,p+Vector2(0.42,0.81)*r*flip])
		target.draw_colored_polygon(spur,Color("24271e"))
		var a=p+Vector2(0.61,0.48)*r*flip
		var b=p+Vector2(0.89,0.42)*r*flip
		var tip=p+Vector2(0.92,0.92)*r*flip
		var c=p+Vector2(0.50,0.76)*r*flip
		target.draw_polygon(PackedVector2Array([a,b,tip]),PackedColorArray([Color("d2c9a8"),Color("8c8d73"),Color("bfc2a3")]))
		target.draw_polygon(PackedVector2Array([a,tip,c]),PackedColorArray([Color("aea98b"),Color("565e4d"),Color("3d4436")]))
	badge_number(target, resources, label,p+Vector2(0,r*0.54),r,Color.WHITE)

static func stat_drop_contour(p,r):
	var pts=PackedVector2Array()
	var segments=[
		[Vector2(0.10,-1.43),Vector2(0.18,-0.93),Vector2(0.77,-0.39),Vector2(0.77,0.19)],
		[Vector2(0.77,0.19),Vector2(0.78,0.73),Vector2(0.43,0.96),Vector2(0.0,0.96)],
		[Vector2(0.0,0.96),Vector2(-0.49,0.96),Vector2(-0.79,0.72),Vector2(-0.77,0.19)],
		[Vector2(-0.77,0.19),Vector2(-0.76,-0.37),Vector2(-0.16,-0.98),Vector2(0.10,-1.43)]
	]
	for seg in segments:
		for i in range(12):
			var t=i/12.0
			var q=1.0-t
			pts.append(p+r*(seg[0]*q*q*q+3.0*seg[1]*q*q*t+3.0*seg[2]*q*t*t+seg[3]*t*t*t))
	return pts

func stat_bevel_ring(target:CanvasItem, edge,inset,p,r,light,shade):
	for i in range(edge.size()):
		var j=(i+1)%edge.size()
		var direction=((edge[i]+edge[j])*0.5-p).normalized()
		var lit=clampf((direction.dot(Vector2(-0.63,-0.78))+1.0)*0.5,0.0,1.0)
		var outer=shade.darkened(0.43).lerp(light,lit*0.77)
		var inner=shade.lerp(light,lit*0.56+0.17)
		target.draw_polygon(PackedVector2Array([edge[i],edge[j],inset[j],inset[i]]),PackedColorArray([outer,outer,inner,inner]))
	# Hairline inner crevice makes the metal rim sit above the coloured glass.
	target.draw_polyline(inset+PackedVector2Array([inset[0]]),Color(0.075,0.052,0.021,0.85),maxf(0.75,r*0.045),true)

func stat_domed_face(target:CanvasItem, edge,center,bright,dark,mid,p,r):
	# A triangle fan interpolates the highlights continuously rather than piling
	# up flat discs, so all scales retain the same softly rounded shading.
	for i in range(edge.size()):
		var j=(i+1)%edge.size()
		var ca=stat_face_edge(edge[i],p,r,dark,mid)
		var cb=stat_face_edge(edge[j],p,r,dark,mid)
		target.draw_polygon(PackedVector2Array([center,edge[i],edge[j]]),PackedColorArray([bright,ca,cb]))

static func stat_face_edge(v,p,r,dark,mid):
	var d=(v-p)/r
	var light=clampf(0.35-d.x*0.38+d.y*0.24,0.0,1.0)
	return dark.lerp(mid,light)

func badge_number(target:CanvasItem, resources:DrawResources, label,pos,r,col):
	var size=int(round(r*1.88))
	var f=resources.badge_font()
	while size>12 and f.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x>r*1.58:
		size-=1
	stat_text(target, resources, label,pos,size,col)

func stat_text(target:CanvasItem, resources:DrawResources, txt,pos,size,col):
	var f=resources.stat_text_font(txt)
	var sz=f.get_string_size(txt,HORIZONTAL_ALIGNMENT_LEFT,-1,size)
	var v=pos-Vector2(sz.x*0.5,0)
	var outline=maxi(2,int(round(size*0.07)))
	# Belwe from the official current website; not verified as the 2013 font file.
	# Dark relief, an ivory face, and a narrow upper lip keep the numbers legible.
	var face=Color("fff4d8") if col.is_equal_approx(Color.WHITE) else col
	face.a=col.a
	target.draw_string_outline(f,v+Vector2(0,size*0.045),txt,HORIZONTAL_ALIGNMENT_LEFT,-1,size,outline+1,Color(0.045,0.026,0.013,col.a))
	target.draw_string_outline(f,v,txt,HORIZONTAL_ALIGNMENT_LEFT,-1,size,outline,Color(0.075,0.040,0.019,col.a))
	target.draw_string(f,v,txt,HORIZONTAL_ALIGNMENT_LEFT,-1,size,face.darkened(0.28))
	target.draw_string(f,v+Vector2(-size*0.009,-size*0.025),txt,HORIZONTAL_ALIGNMENT_LEFT,-1,size,face)

static func ellipse_points(center:Vector2,radii:Vector2,closed:bool=false)->PackedVector2Array:
	var points=PackedVector2Array()
	for i in range(65 if closed else 64):
		var a=i*TAU/64
		points.append(center+Vector2(cos(a)*radii.x,sin(a)*radii.y))
	return points
