extends SceneTree
const Adapter=preload("res://scripts/presentation/card_view_adapter.gd")
const Renderer=preload("res://scripts/presentation/card_renderer.gd")
const View=preload("res://scripts/presentation/card_view_state.gd")
const Geometry=preload("res://scripts/presentation/card_geometry.gd")
const Primitives=preload("res://scripts/presentation/draw_primitives.gd")
const Resources=preload("res://scripts/presentation/draw_resources.gd")
const TITLE_HASH="10e33f54c9a347186e1f3d87ddf66050923a37ed4af805d5f974cca50dce1038"
const TITLE_HASH_LINUX_X86_64="1bd0f865eb8ad8a3c5cbcc563fc0d807ce4562b43fc495e55445fa1d24dfea46"
const POSE_HASH="a4b235025cc8277615bb1aab093ca22d3801394931f546863e9f016de1f2d9c0"

class MatchFacts extends Node:
	var face_render_mode:=false
	var spatial_scene:Node
	var shake_offset=Vector2(3,-2)
	var definitions:Dictionary={}
	var card_face_textures:Dictionary={}
	var portraits:Array[Texture2D]=[]
	var raw_portraits:Array[Texture2D]=[]
	var classic_ui:Dictionary={}
	var missing_portrait_indices:Array[int]=[]
	var reference_hand_costs:Dictionary={}
	var hover_card:=-1
	var drag_index:=-1
	var reference_fixture:=false
	var cards:Array=[]
	var elapsed:=.2
	var geometry=Geometry.new()
	func _card_surface_outline()->PackedVector2Array:return geometry.surface_outline()

class RecordingPrimitives extends Primitives:
	var events:Array=[]
	func text(_target:CanvasItem,_resources:DrawResources,txt,position,size,color,center=false,serif=false):events.append(["text",txt,position,size,color,center,serif])
	func stat_text(_target:CanvasItem,_resources:DrawResources,txt,position,size,color):events.append(["stat",txt,position,size,color])
	func gem(_target:CanvasItem,_resources:DrawResources,position,radius,color,label,size,text_color=Color.WHITE):events.append(["cost",label,position,radius,color,size,text_color])
	func attack_badge(_target:CanvasItem,_resources:DrawResources,position,radius,label):events.append(["attack",label,position,radius])
	func health_badge(_target:CanvasItem,_resources:DrawResources,position,radius,label,color=Color.WHITE):events.append(["health",label,position,radius,color])
	func panel(_target:CanvasItem,rect,color,border,radius,width):events.append(["panel",rect,color,border,radius,width])
	func arc_ellipse(_target:CanvasItem,position,radii,color,width):events.append(["impact",position,radii,color,width])
	func ellipse(_target:CanvasItem,position,radii,color):events.append(["ellipse",position,radii,color])

class SamplingRenderer extends Renderer:
	var sample_calls:=0
	func title_layout(label:String,baseline:Vector2,transform:Transform2D,is_minion:bool,resources:Resources)->Dictionary:
		sample_calls+=1
		return super.title_layout(label,baseline,transform,is_minion,resources)

class Surface extends Node2D:
	var renderer:RefCounted
	var resources:Resource
	var primitives:RefCounted
	var card:Resource
	var staged:Resource
	var hover:Resource
	var done:=false
	func _draw():
		if done:return
		if card!=null:renderer.draw_card(self,card,primitives,resources)
		if staged!=null:renderer.draw_staged(self,staged,primitives,resources)
		if hover!=null:renderer.draw_hover_label(self,hover,primitives,resources)
		done=true

func _initialize():call_deferred("_run")

func _view_bytes(view:Resource)->PackedByteArray:
	var values:Array=[]
	for property in view.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.usage & PROPERTY_USAGE_STORAGE:
			var value=view.get(property.name)
			if value is Texture2D:values.append(value.get_instance_id())
			elif value is Resource:values.append(_view_bytes(value))
			else:values.append(value)
	return var_to_bytes(values)

func _draw(view:Resource,resources:Resource,primitives:Primitives,staged:Resource=null,hover:Resource=null)->void:
	var surface=Surface.new()
	surface.renderer=SamplingRenderer.new()
	surface.resources=resources
	surface.primitives=primitives
	surface.card=view
	surface.staged=staged
	surface.hover=hover
	var card_bytes=_view_bytes(view) if view!=null else PackedByteArray()
	var staged_bytes=_view_bytes(staged) if staged!=null else PackedByteArray()
	var hover_bytes=_view_bytes(hover) if hover!=null else PackedByteArray()
	root.add_child(surface)
	await process_frame
	await process_frame
	assert(surface.done,"Resolved view draws through a real CanvasItem _draw")
	if view!=null and view.visible and view.cached_texture==null:
		assert(surface.renderer.sample_calls>0,"Actual title drawing consumes the same sampler covered by the legacy golden")
	if view!=null:assert(_view_bytes(view)==card_bytes,"Card rendering does not mutate view data")
	if staged!=null:assert(_view_bytes(staged)==staged_bytes,"Staged rendering does not mutate view data")
	if hover!=null:assert(_view_bytes(hover)==hover_bytes,"Hover rendering does not mutate view data")
	surface.queue_free()
	await process_frame

func _run():
	var resources=Resources.new()
	resources.body_font=load("res://assets/native_cards/OriginalCards/Fonts/BlizzardGlobal__2407746389514081280.ttf")
	resources.stat_font=load("res://assets/original_classic_v14/Belwe-Bold-official-web.ttf")
	resources.title_font=load("res://assets/title.ttf")
	# Independent goldens came from the old game.gd helpers before delegation.
	var renderer=Renderer.new()
	var ctx=HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for label in ["森金持盾卫士","奥术智慧","Mogu'shan Warden","Longer title for tiny characters"]:
		for minion in [false,true]:
			for sample in range(4):
				var transform=Transform2D(sample*.17,Vector2(.7+sample*.13,.8+sample*.11),0.0,Vector2(220,350))
				var layout=renderer.title_layout(label,Vector2(0,13),transform,minion,resources)
				assert(layout.font==(resources.stat_font if label.to_utf8_buffer().size()==label.length() else resources.body_font))
				ctx.update(var_to_bytes([layout.size,layout.glyphs]))
	# The legacy layout serializes different float bytes on Linux x86_64.
	var title_hash := TITLE_HASH_LINUX_X86_64 if OS.has_feature("linux") and OS.has_feature("x86_64") else TITLE_HASH
	assert(ctx.finish().hex_encode()==title_hash,"Legacy title font sizing and every curved glyph transform are exact")
	var scratch=renderer.title_layout("ABC",Vector2.ZERO,Transform2D.IDENTITY,true,resources)
	var glyph:Dictionary=scratch.glyphs[0]
	var next=renderer.title_layout("XYZ",Vector2(3,4),Transform2D(.3,Vector2(10,20)),false,resources)
	assert(is_same(scratch,next) and is_same(glyph,next.glyphs[0]),"Stable layout/glyph slots do not allocate fresh dictionaries")
	assert(glyph.text=="X" and next.glyphs[1].text=="Y" and next.glyphs[2].text=="Z","Each glyph slot keeps distinct content")
	for text in ["A","A longer title","", "中文"]:
		var sampled=renderer.title_layout(text,Vector2.ZERO,Transform2D.IDENTITY,true,resources)
		assert(is_same(sampled,scratch) and sampled.glyphs.size()==text.length(),"Scratch resizes exactly without stale trailing glyphs")
	var poses:Array=[]
	for phase in ["unphased","card","outline","morph","impact"]:
		for amount in [-.3,0.0,.5,1.0,1.3]:
			var sample={"pos":Vector2(200,300),"scale":1.3,"angle":.37}
			if phase!="unphased":sample.phase=phase;sample.phase_t=amount
			poses.append(Adapter.selected_card_face_pose(sample))
	assert(var_to_bytes(poses).hex_encode().sha256_text()==POSE_HASH,"Legacy selected/staged face poses are exact")
	var held={"pos":Vector2(1,2),"scale":Vector2(.9,1),"angle":.2}
	var held_card={"pos":Vector2.ZERO,"scale":1.0,"angle":.5,"source_held_face_pose":held}
	assert(is_same(Adapter.selected_card_face_pose(held_card),held),"Unphased held source pose keeps the original reference")
	var game=MatchFacts.new()
	var image=Image.create(4,4,false,Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var texture=ImageTexture.create_from_image(image)
	game.portraits.assign([texture])
	game.raw_portraits.assign([texture])
	for key in ["frame-minion-neutral","frame-spell-mage","frame-spell-neutral","name-banner-minion","name-banner-spell","race-banner"]:game.classic_ui[key]=texture
	game.definitions={"M":{"kind":"minion","art":0,"color":Color.BLUE,"name":"森金持盾卫士","desc":["第一行","第二行"],"cost":4,"atk":3,"hp":5,"race_name":"野兽"},"S":{"kind":"spell","art":0,"color":Color.RED,"name":"Fireball","desc":["Deal 6 damage."],"cost":4}}
	resources.bind(resources.body_font,resources.title_font,resources.stat_font,game.classic_ui,game.portraits)
	var adapter=Adapter.new()
	var card={"key":"M","pos":Vector2(200,300),"angle":.5,"scale":1.5}
	var original=var_to_bytes(card)
	game.card_face_textures.M=texture
	game.spatial_scene=Node.new()
	assert(not adapter.prepare(game,card,0).visible and not adapter.prepare(game,card,-1).visible,"The native spatial layer owns ordinary card faces")
	var cached=adapter.prepare(game,card,-3)
	assert(cached.visible and cached.cached_texture==texture,"Staged previews still draw their cached face")
	var expected=Transform2D(.5,Vector2(.975,.938)*1.5,0.0,Vector2(200,300)+(Vector2(0,-7.192)*1.5).rotated(.5)+Vector2(3,-2))
	assert(cached.transform==expected)
	var recorder=RecordingPrimitives.new()
	await _draw(cached,resources,recorder)
	assert(recorder.events.is_empty(),"Cached faces bypass all procedural text and badges")
	game.face_render_mode=true
	game.reference_hand_costs.M=7
	game.missing_portrait_indices.assign([0])
	game.definitions.M.frame="missing-frame"
	var procedural=adapter.prepare(game,card,0)
	assert(procedural==cached,"Card-face preparation reuses one scratch Resource")
	assert(procedural.visible and procedural.cached_texture==null,"Face baking bypasses both native ownership and the cached face")
	assert(procedural.is_minion and procedural.portrait_texture==texture and procedural.frame_texture==texture and procedural.name_texture==texture)
	assert(procedural.missing_frame and procedural.frame_tint==Color("b99bc7") and procedural.missing_portrait)
	assert(procedural.cost_text=="7" and procedural.attack_text=="3" and procedural.health_text=="5")
	await _draw(procedural,resources,recorder)
	assert(recorder.events.any(func(event):return event[0]=="cost" and event[1]=="7"))
	assert(recorder.events.any(func(event):return event[0]=="attack" and event[1]=="3"))
	assert(recorder.events.any(func(event):return event[0]=="health" and event[1]=="5"))
	assert(recorder.events.any(func(event):return event[0]=="stat" and event[1]=="野兽"))
	assert(recorder.events.any(func(event):return event[0]=="text" and event[1]=="第一行" and event[2]==Vector2(0,61)))
	assert(recorder.events.any(func(event):return event[0]=="text" and event[1]=="第二行" and event[2]==Vector2(0,77)))
	assert(recorder.events.any(func(event):return event[0]=="text" and event[1]=="职业框待补"))
	assert(recorder.events.any(func(event):return event[0]=="text" and event[1]=="原画待补"))
	assert(var_to_bytes(card)==original,"Adapter never changes source card poses")
	# Draw an independently authored spell view: no match, identity key or rules.
	var spell=View.new()
	spell.visible=true
	spell.transform=Transform2D(0,Vector2(500,300))
	spell.portrait_texture=texture
	spell.frame_texture=texture
	spell.name_texture=texture
	spell.title="Fireball"
	spell.description=PackedStringArray(["Deal 6 damage."])
	spell.cost_text="4"
	recorder.events.clear()
	await _draw(spell,resources,recorder)
	assert(not recorder.events.any(func(event):return event[0] in ["attack","health"]))
	assert(recorder.events.any(func(event):return event[0]=="text" and event[2]==Vector2(0,69)))
	# Minion portrait fallback is also resolved data, with no asset-id lookup.
	procedural.portrait_texture=null
	recorder.events.clear()
	await _draw(procedural,resources,recorder)
	assert(recorder.events.filter(func(event):return event[0]=="ellipse").size()==3)
	game.cards=[card]
	game.hover_card=0
	card.scale=1.7
	var hover=adapter.prepare_hover(game)
	assert(hover.visible and hover.text=="随从" and hover.rect.size==Vector2(188,30))
	recorder.events.clear()
	await _draw(null,resources,recorder,null,hover)
	assert(recorder.events[0][0]=="panel" and recorder.events[1][1]=="随从")
	game.reference_fixture=true
	assert(adapter.prepare_hover(game)==hover and hover.text=="Minion","Hover preparation reuses one scratch Resource")
	game.drag_index=0
	assert(not adapter.prepare_hover(game).visible)
	assert(hover.text.is_empty() and hover.rect==Rect2(),"Hidden hover clears prior visible content")
	game.drag_index=-1
	card.scale=1.699
	assert(not adapter.prepare_hover(game).visible)
	# Staged overlays preserve their separate face/shell transforms and timing.
	game.face_render_mode=false
	var hidden=adapter.prepare(game,card,0)
	assert(hidden==procedural and not hidden.visible)
	assert(hidden.cached_texture==null and hidden.portrait_texture==null and hidden.frame_texture==null and hidden.name_texture==null)
	assert(hidden.title.is_empty() and hidden.description.is_empty() and not hidden.has_race and hidden.race_texture==null)
	var reset_cached=adapter.prepare(game,card,-3)
	assert(reset_cached==hidden and reset_cached.cached_texture==texture)
	assert(not reset_cached.missing_frame and not reset_cached.missing_portrait and reset_cached.cost_text.is_empty())
	var previous_staged:Resource=null
	for phase in ["card","outline","morph","impact","unknown"]:
		var staged_card={"key":"M","pos":Vector2(200,300),"angle":.5,"scale":1.5,"phase":phase,"phase_t":.25,"release_started":0.0}
		var source_before=var_to_bytes(staged_card)
		var staged=adapter.prepare_staged(game,staged_card)
		if previous_staged!=null:assert(staged==previous_staged,"Staged preparation reuses one scratch Resource")
		previous_staged=staged
		assert((staged.card_view!=null)==(phase in ["card","outline"]))
		assert(staged.has_shell==(phase in ["card","outline","morph"]))
		assert(staged.has_impact==(phase=="impact"))
		if phase in ["card","outline"]:
			var light=smoothstep(.06,.28,.2)
			assert(staged.texture_tint==Color(.78,1.40,1.75,light) and staged.polygon_tint==Color(.10,.53,1.0,.12*light))
		elif phase=="morph":assert(staged.texture_tint==Color(.60,.95,1.0,.08*.75))
		elif phase in ["impact","unknown"]:
			assert(staged.card_view==null and not staged.has_shell and staged.shell_texture==null and staged.shell_outline.is_empty(),"Non-shell phases clear all previous face/shell state")
		if phase=="unknown":assert(not staged.has_impact and staged.impact_fraction==0.0,"Unknown phase clears prior impact state")
		recorder.events.clear()
		await _draw(null,resources,recorder,staged)
		if phase=="impact":
			assert(recorder.events.size()==2 and recorder.events[0][0]=="impact")
			assert(recorder.events[0][4]==3.25)
		assert(var_to_bytes(staged_card)==source_before)
	game.spatial_scene.free()
	game.free()
	print("CARD_RENDERER_PASS legacy title/pose goldens, native ownership, cached/baked/procedural faces, final assets/badges, hover/staged timing and immutable real Canvas draws")
	quit()
