extends SceneTree
## CPU geometry golden captured from game.gd before extracting its helpers.
## Canvas smoke uses the dummy headless backend; no pixel-equivalence claim.
const Primitives=preload("res://scripts/presentation/draw_primitives.gd")
const Resources=preload("res://scripts/presentation/draw_resources.gd")
const GEOMETRY_HASH="616ce7e3dabb0df5fb0e72c28ee94218be859c54ebeec449345b230edf8602c4"

class DrawProbe extends Node2D:
	var primitives:RefCounted
	var resources:Resource
	var texture:Texture2D
	var done:=false
	func _draw():
		if done:return
		primitives.panel(self,Rect2(1,2,150,100),Color(.1,.2,.3,.4),Color(.7,.8,.9),6,2)
		primitives.text(self,resources,"ASCII",Vector2(80,30),20,Color.WHITE,true,true)
		primitives.text(self,resources,"中文",Vector2(80,50),18,Color(.8,.7,.6,.5),false,true)
		primitives.ellipse(self,Vector2(80,70),Vector2(10,20),Color.WHITE)
		primitives.arc_ellipse(self,Vector2(80,70),Vector2(20,10),Color.WHITE,2)
		primitives.portrait(self,resources,0,Rect2(20,100,50,70),Color.BLUE)
		primitives.portrait(self,resources,100,Rect2(80,100,50,70),Color.BLUE)
		primitives.glow(self,Vector2(120,100),25,Color.RED,.7)
		# Both the procedural fallback and texture bindings exercise the same API.
		resources.textures={}
		primitives.gem(self,resources,Vector2(80,200),20,Color.BLUE,"?",20)
		primitives.card_back(self,resources,Rect2(10,210,30,40))
		primitives.health_badge(self,resources,Vector2(130,200),20,"25",Color.WHITE)
		primitives.attack_badge(self,resources,Vector2(180,200),20,"3")
		resources.textures={"health":texture,"attack-minion":texture,"cost-mana":texture,"cardback":texture}
		primitives.gem(self,resources,Vector2(80,260),20,Color.BLUE,"5",20)
		primitives.card_back(self,resources,Rect2(10,270,30,40))
		primitives.health_badge(self,resources,Vector2(130,260),20,"25",Color.WHITE)
		primitives.attack_badge(self,resources,Vector2(180,260),20,"3")
		primitives.badge_number(self,resources,"123456789",Vector2(180,320),15,Color.WHITE)
		primitives.stat_text(self,resources,"中文",Vector2(180,350),20,Color.RED)
		done=true

func _initialize():call_deferred("_run")

func _run():
	var primitives=Primitives.new()
	var hash=HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	for i in range(127):
		var center=Vector2((i-63)*0.173,sin(i)*18.0)
		var radii=Vector2(0.15+i*0.713,0.37+i*0.419)
		for closed in [false,true]:hash.update(Primitives.ellipse_points(center,radii,closed).to_byte_array())
		hash.update(Primitives.arch_shape(radii).to_byte_array())
		hash.update(Primitives.stat_drop_contour(center,float(i)*.137).to_byte_array())
		hash.update(var_to_bytes(Primitives.stat_face_edge(center,Vector2(1,2),.1+i*.17,Color("7b1014"),Color("a91814"))))
	assert(hash.finish().hex_encode()==GEOMETRY_HASH,"Exact legacy ellipse, arch, health contour and bevel colors")
	var caller_owned=Primitives.stat_drop_contour(Vector2.ZERO,10)
	var original=caller_owned.duplicate()
	caller_owned[0]=Vector2(999,999)
	assert(Primitives.stat_drop_contour(Vector2.ZERO,10)==original)
	for index in range(130):
		var fill=Color(.1,.2,float(index)/130,.6)
		var edge=Color(.7,.4,.1,.9)
		var radius=index%8
		var width=index%4
		var style=primitives.panel_style(fill,edge,radius,width)
		assert(style==primitives.panel_style(fill,edge,radius,width),"Style reused across caller rectangles")
		assert(style.bg_color==fill and style.border_color==edge and style.anti_aliasing and style.anti_aliasing_size==1.0)
		for side in [SIDE_LEFT,SIDE_TOP,SIDE_RIGHT,SIDE_BOTTOM]:assert(style.get_border_width(side)==width)
		for corner in [CORNER_TOP_LEFT,CORNER_TOP_RIGHT,CORNER_BOTTOM_LEFT,CORNER_BOTTOM_RIGHT]:assert(style.get_corner_radius(corner)==radius)
		assert(primitives.panel_styles.size()<=64,"Animated style diversity remains bounded")
	assert(Primitives.new().panel_styles.is_empty(),"Independent components do not share mutable caches")
	var resources=Resources.new()
	var body:Font=load("res://assets/native_cards/OriginalCards/Fonts/BlizzardGlobal__2407746389514081280.ttf")
	var title:Font=load("res://assets/title.ttf")
	var stats:Font=load("res://assets/original_classic_v14/Belwe-Bold-official-web.ttf")
	var image=Image.create(4,4,false,Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var texture=ImageTexture.create_from_image(image)
	var portraits:Array[Texture2D]=[texture]
	resources.bind(body,title,stats,{},portraits)
	assert(resources.text_font("ASCII",false)==body and resources.text_font("中文",false)==body)
	assert(resources.text_font("ASCII",true)==stats and resources.text_font("中文",true)==title)
	assert(resources.stat_text_font("123")==stats and resources.stat_text_font("中文")==body)
	assert(resources.badge_font()==stats)
	resources.stat_font=null
	assert(resources.stat_text_font("123")==title and resources.stat_text_font("中文")==title)
	assert(resources.badge_font()==title and resources.text_font("123",true)==null,"Legacy missing-stat-font behavior remains explicit")
	resources.stat_font=stats
	var probe=DrawProbe.new()
	probe.primitives=primitives
	probe.resources=resources
	probe.texture=texture
	root.add_child(probe)
	for frame in range(5):await process_frame
	assert(probe.done,"Real CanvasItem draw API accepts all explicit-target operations")
	probe.queue_free()
	await process_frame
	print("DRAW_PRIMITIVES_PASS 127 legacy geometry samples, 130 cached styles, font fallbacks and headless CanvasItem smoke")
	quit()
