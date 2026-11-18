extends SceneTree
const State=preload("res://scripts/presentation/post_spatial_render_state.gd")
const Hooks=preload("res://scripts/presentation/post_spatial_draw_hooks.gd")
const Renderer=preload("res://scripts/presentation/post_spatial_renderer.gd")
const Primitives=preload("res://scripts/presentation/draw_primitives.gd")
const Resources=preload("res://scripts/presentation/draw_resources.gd")
const Effects=preload("res://scripts/presentation/transient_effects_view.gd")

class RecordingPrimitives extends Primitives:
	var events:Array[String]=[]
	func glow(_target:CanvasItem,_position,_radius,_color,_alpha):events.append("back_glow")
	func stat_text(_target:CanvasItem,_resources:DrawResources,_text,_position,_size,_color):events.append("front_text")

class RecordingEffects extends Effects:
	var events:Array[String]=[]
	func draw_back(target:CanvasItem,primitives,resources:Resource,ripples:Array,bolts:Array,offset:=Vector2.ZERO)->void:
		events.append("back")
		super.draw_back(target,primitives,resources,ripples,bolts,offset)
	func draw_front(target:CanvasItem,primitives,resources:Resource,particles:Array,floats:Array,offset:=Vector2.ZERO)->void:
		events.append("front")
		super.draw_front(target,primitives,resources,particles,floats,offset)

class Surface extends Node2D:
	var renderer:RefCounted
	var view:Resource
	var primitives:RefCounted
	var resources:Resource
	var hooks:RefCounted
	var effects:RefCounted
	var enabled:=false
	var draws:=0
	func _draw():
		if not enabled:return
		renderer.draw_post_spatial(self,view,primitives,resources,hooks,effects)
		draws+=1

func _initialize():call_deferred("_run")

func _draw_frame(surface:Surface,events:Array[String])->void:
	events.clear()
	var previous=surface.draws
	surface.enabled=true
	surface.queue_redraw()
	await process_frame
	await process_frame
	surface.enabled=false
	assert(surface.draws>previous,"Real CanvasItem _draw executes the composition pass")

func _snapshot(view:State)->PackedByteArray:
	return var_to_bytes([view.units,view.card_entries,view.particles,view.floats,view.ripples,view.bolts,view.shake_offset,view.spatial_rect])

func _run():
	var events:Array[String]=[]
	var primitives=RecordingPrimitives.new()
	primitives.events=events
	var effects=RecordingEffects.new()
	effects.events=events
	var hooks=Hooks.new()
	var view=State.new()
	var surface=Surface.new()
	surface.renderer=Renderer.new()
	surface.view=view
	surface.primitives=primitives
	surface.resources=Resources.new()
	surface.hooks=hooks
	surface.effects=effects
	root.add_child(surface)
	view.has_spatial_layer=true
	view.shake_offset=Vector2(3,-2)
	view.spatial_rect=Rect2(-120,-10,1840,920)
	var image=Image.create(4,4,false,Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	view.spatial_texture=ImageTexture.create_from_image(image)
	view.units.assign([{"id":2,"unread_flag":true},{"id":1}])
	# The adapter already chose the order. The renderer must not re-filter flags
	# or deduplicate a card that intentionally appears in multiple draw entries.
	var preview={"key":"preview","drawing":true,"pos":Vector2(800,400)}
	var resting={"key":"resting","returning":true}
	var hovered={"key":"hovered"}
	view.card_entries.assign([{"card":preview,"index":-3},{"card":resting,"index":2},{"card":hovered,"index":4},{"card":preview,"index":-1},{"card":hovered,"index":4}])
	view.ripples=[{"p":Vector2(50,60),"radius":30.0,"color":Color.BLUE,"life":.5,"max":1.0}]
	view.bolts=[{"start":Vector2(10,20),"end":Vector2(80,90),"color":Color.YELLOW,"life":.5,"max":1.0}]
	view.particles=[{"p":Vector2(20,30),"v":Vector2(4,5),"size":2.0,"color":Color.RED,"shape":2,"life":.5,"max":1.0}]
	view.floats=[{"p":Vector2(40,60),"text":"+3","color":Color.GREEN,"life":.5,"max":1.0}]
	hooks.unit_status=func(target:CanvasItem,row:Dictionary):
		assert(target==surface and (is_same(row,view.units[0]) or is_same(row,view.units[1])))
		events.append("status:"+str(row.id))
	hooks.staged_cards=func(target:CanvasItem):
		assert(target==surface)
		events.append("staged")
	hooks.card=func(target:CanvasItem,row:Dictionary,index:int):
		assert(target==surface and (is_same(row,preview) or is_same(row,resting) or is_same(row,hovered)))
		events.append("card:"+str(row.key)+":"+str(index))
	hooks.hover_type_label=func(target:CanvasItem):
		assert(target==surface)
		events.append("hover")
	hooks.targeting=func(target:CanvasItem):
		assert(target==surface)
		events.append("targeting")
	hooks.flow_ui=func(target:CanvasItem):
		assert(target==surface)
		events.append("flow")
	var before=_snapshot(view)
	await _draw_frame(surface,events)
	var ordered:Array[String]=["status:2","status:1","back","back_glow","staged","card:preview:-3","card:resting:2","card:hovered:4","card:preview:-1","card:hovered:4","hover","targeting","front","front_text","flow"]
	assert(events==ordered,"Spatial composite/status, back effects, staged cards, prepared hand, targeting, front effects, then flow UI")
	assert(_snapshot(view)==before,"Drawing preserves every view and effect record")
	view.has_spatial_layer=false
	await _draw_frame(surface,events)
	ordered.remove_at(0)
	ordered.remove_at(0)
	assert(events==ordered,"The non-spatial branch skips statuses but keeps every remaining pass")
	assert(_snapshot(view)==before,"Repeated non-spatial drawing does not age or reorder data")
	# Optional compatibility hooks can be omitted; renderer/effects need no game.
	var hooks_reference=weakref(hooks)
	surface.hooks=Hooks.new()
	hooks=null
	assert(hooks_reference.get_ref()==null,"Renderer does not retain supplied callbacks")
	view.bolts=[]
	view.floats=[]
	await _draw_frame(surface,events)
	assert(events==["back","front"],"Effects execute in both layers with empty compatibility hooks")
	surface.queue_free()
	await process_frame
	print("POST_SPATIAL_RENDERER_PASS exact pass order, spatial/no-spatial modes, opaque card order/identity, immutable effect data and callback lifetime")
	quit()
