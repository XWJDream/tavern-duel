extends SceneTree
## Independent legacy draw-list expectations, without starting a match scene.
const Adapter=preload("res://scripts/presentation/post_spatial_state_adapter.gd")

class FakeViewport extends Node:
	var texture:Texture2D
	func get_texture()->Texture2D:return texture

class FakeComposite extends FakeViewport:
	func get_color_texture()->Texture2D:return texture

class MatchFacts extends Node:
	const W=1600.0
	const H=900.0
	var spatial_view:Node
	var spatial_scene:Node
	var native_transmission:Node
	var source_projection:RefCounted
	var presentation_offset=Vector2(120,10)
	var presentation_size=Vector2(1840,920)
	var shake_offset=Vector2(3,-2)
	var cards:Array=[]
	var pending_battlecry:Dictionary={}
	var hover_card=-1
	var drag_index=-1
	var units:Array[Dictionary]=[{"id":22},{"id":11}]
	var particles:Array=[{"life":.5}]
	var floats:Array=[{"life":.6}]
	var ripples:Array=[{"life":.7}]
	var bolts:Array=[{"life":.8}]
	func _presentation_units()->Array[Dictionary]:return units

func _initialize():call_deferred("_run")

func _entries(view)->Array:
	var result:Array=[]
	for entry in view.card_entries:result.append([entry.card.key,entry.index])
	return result

func _facts_bytes(game:MatchFacts)->PackedByteArray:
	return var_to_bytes([game.cards,game.units,game.particles,game.floats,game.ripples,game.bolts])

func _run():
	var adapter=Adapter.new()
	var game=MatchFacts.new()
	game.cards=[
		{"key":"A","pos":Vector2(10,20),"scale":1.1,"angle":.1,"lift":2},
		{"key":"B","pos":Vector2(30,40),"scale":1.2,"angle":.2,"lift":3,"extra":{"tag":"shared"}},
		{"key":"C","drawing":true,"pos":Vector2(50,60)},
		{"key":"D","returning":true},
		{"key":"E"},
	]
	var before=_facts_bytes(game)
	game.hover_card=1
	game.drag_index=4
	var view=adapter.update(game)
	assert(_entries(view)==[["A",0],["B",1],["C",-1],["D",-1],["E",4]],"Resting cards, hover, drawing/returning, then dragged card")
	assert(not view.has_spatial_layer and view.spatial_texture==null)
	assert(view.spatial_rect==Rect2(0,0,1600,900),"Desktop composition uses the legacy logical rectangle")
	assert(view.shake_offset==game.shake_offset)
	assert(not is_same(view.units,game.units),"The view owns its ordered unit slot list")
	for index in game.units.size():assert(is_same(view.units[index],game.units[index]),"Actor payloads remain opaque shared records")
	assert(is_same(view.particles,game.particles) and is_same(view.floats,game.floats))
	assert(is_same(view.ripples,game.ripples) and is_same(view.bolts,game.bolts),"Effect arrays retain their host-owned identities")
	for entry in view.card_entries:
		assert(game.cards.any(func(card):return is_same(card,entry.card)),"Ordinary draws retain card record identity")
	assert(_facts_bytes(game)==before,"Building the draw list never changes game/effect records")
	# These duplicate passes are deliberate legacy behavior: hovering a drawing
	# card does not remove its drawing pass, nor does dragging a returning card.
	game.hover_card=2
	assert(adapter.update(game)==view,"The adapter reuses its view resource")
	assert(_entries(view)==[["A",0],["B",1],["C",2],["C",-1],["D",-1],["E",4]])
	game.drag_index=3
	adapter.update(game)
	assert(_entries(view)==[["A",0],["B",1],["E",4],["C",2],["C",-1],["D",-1],["D",3]])
	game.drag_index=2
	adapter.update(game)
	assert(_entries(view)==[["A",0],["B",1],["E",4],["C",-1],["D",-1],["C",2]],"Hover equal to drag is not drawn as a separate hover")
	game.hover_card=99
	game.drag_index=99
	adapter.update(game)
	assert(_entries(view)==[["A",0],["B",1],["E",4],["C",-1],["D",-1]],"Out-of-range hover/drag values do not add invalid entries")
	# A pending battlecry suppresses the ordinary hand card. Its screen-space
	# preview is a shallow copy with the exact former preview pose and index -3.
	game.hover_card=-1
	game.drag_index=-1
	game.pending_battlecry={"index":1,"pos":Vector2(800,400)}
	adapter.update(game)
	assert(_entries(view)==[["B",-3],["A",0],["E",4],["C",-1],["D",-1]])
	var preview:Dictionary=view.card_entries[0].card
	assert(not is_same(preview,game.cards[1]) and is_same(preview.extra,game.cards[1].extra))
	assert(preview.pos==Vector2(800,400) and preview.scale==.72 and preview.angle==0 and preview.lift==20)
	assert(_facts_bytes(game)==before,"Preview overrides do not mutate the source card")
	# The original hover loop remains independent of pending-card exclusion.
	game.hover_card=1
	adapter.update(game)
	assert(_entries(view)==[["B",-3],["A",0],["E",4],["B",1],["C",-1],["D",-1]])
	game.hover_card=-1
	game.spatial_scene=Node.new()
	adapter.update(game)
	assert(_entries(view).is_empty(),"Native spatial actors own the hand and pending preview")
	var viewport=FakeViewport.new()
	var image=Image.create(2,2,false,Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	viewport.texture=ImageTexture.create_from_image(image)
	game.spatial_view=viewport
	game.source_projection=RefCounted.new()
	adapter.update(game)
	assert(view.has_spatial_layer and view.spatial_texture==viewport.texture)
	var composite:=FakeComposite.new()
	var bounded_image:=Image.create(2,2,false,Image.FORMAT_RGBA8);bounded_image.fill(Color.GREEN)
	composite.texture=ImageTexture.create_from_image(bounded_image)
	game.native_transmission=composite;adapter.update(game)
	assert(view.spatial_texture==composite.texture and viewport.texture!=composite.texture,"Draw the selected color output without sampling the disabled source target")
	game.native_transmission=null;composite.free();adapter.update(game)
	assert(view.spatial_texture==viewport.texture,"A host without a compositor retains its original viewport output")
	assert(view.spatial_rect==Rect2(-120,-10,1840,920),"Source projection expands the composite around the presentation offset")
	assert(view.units.is_empty(),"Phone actors own their status presentation")
	adapter.update(game, true)
	assert(view.has_spatial_layer and view.spatial_texture==null,"The board already draws the shared viewport")
	assert(view.units.is_empty(),"Phone actors still own their status in the shared viewport")
	game.source_projection=null
	adapter.update(game)
	assert(view.spatial_rect==Rect2(0,0,1600,900),"Removing projection restores the desktop rectangle")
	game.cards=[]
	game.pending_battlecry={}
	game.units.assign([{"id":33}])
	adapter.update(game)
	assert(view.card_entries.is_empty() and view.units.size()==1 and view.units[0].id==33,"Repeated update clears stale draw entries")
	game.spatial_scene.free()
	viewport.free()
	game.free()
	print("POST_SPATIAL_STATE_ADAPTER_PASS legacy card id/index lists, duplicate rules, isolated pending preview, spatial modes/rectangles and shared payload identities")
	quit()
