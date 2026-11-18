extends RefCounted
## Resolves compatibility indexes, definitions and native-layer ownership into
## final drawing data. Preparation never mutates a hand or staged-card record.
## Returned views are borrowed scratch resources: prepare, then draw immediately.
## A later prepare of the same family invalidates the previous view; preparing a
## card/outline staged view also borrows the card-face scratch resource.
const View=preload("res://scripts/presentation/card_view_state.gd")
const Hover=preload("res://scripts/presentation/card_hover_label_state.gd")
const Staged=preload("res://scripts/presentation/staged_card_view_state.gd")
const Geometry=preload("res://scripts/presentation/card_geometry.gd")
var _card_view:=View.new()
var _hover_view:=Hover.new()
var _staged_view:=Staged.new()

func prepare(game:Node,card:Dictionary,index:int)->View:
	var view=_card_view
	view.visible=false
	view.transform=Transform2D.IDENTITY
	view.reset_offset=game.shake_offset
	view.cached_texture=null
	view.is_minion=false
	view.portrait_texture=null
	view.portrait_fallback=Color.WHITE
	view.frame_texture=null
	view.frame_tint=Color.WHITE
	view.missing_frame=false
	view.missing_portrait=false
	view.name_texture=null
	view.title=""
	view.description.clear()
	view.has_race=false
	view.race_texture=null
	view.race_text=""
	view.cost_text=""
	view.attack_text=""
	view.health_text=""
	if not game.face_render_mode and is_instance_valid(game.spatial_scene) and index>=-1:return view
	view.visible=true
	var definition:Dictionary=game.definitions[card.key]
	var pose=selected_card_face_pose(card) if card.has("phase") else {"pos":card.pos,"scale":Vector2.ONE*card.scale,"angle":card.angle}
	view.transform=Transform2D(pose.angle,Geometry.CARD_FACE_SCALE*pose.scale,0.0,pose.pos+(Geometry.CARD_FACE_OFFSET*pose.scale).rotated(pose.angle)+game.shake_offset)
	if not game.face_render_mode and game.card_face_textures.has(card.key):
		view.cached_texture=game.card_face_textures[card.key]
		return view
	view.is_minion=definition.kind=="minion"
	var art:int=definition.art
	view.portrait_fallback=definition.color
	if view.is_minion:
		if art<game.portraits.size():view.portrait_texture=game.portraits[art]
	else:view.portrait_texture=game.raw_portraits[art]
	var frame=definition.get("frame","frame-minion-neutral" if view.is_minion else "frame-spell-mage")
	view.missing_frame=not game.classic_ui.has(frame)
	view.frame_texture=game.classic_ui["frame-minion-neutral" if view.is_minion else "frame-spell-neutral"] if view.missing_frame else game.classic_ui[frame]
	view.frame_tint=Color("b99bc7") if view.missing_frame else Color.WHITE
	view.missing_portrait=game.missing_portrait_indices.has(art)
	view.name_texture=game.classic_ui["name-banner-minion" if view.is_minion else "name-banner-spell"]
	view.title=definition.name
	view.description=PackedStringArray(definition.desc)
	view.has_race=definition.has("race_name")
	if view.has_race:
		view.race_texture=game.classic_ui["race-banner"]
		view.race_text=definition.race_name
	view.cost_text=str(game.reference_hand_costs.get(card.key,definition.cost))
	if view.is_minion:
		view.attack_text=str(definition.atk)
		view.health_text=str(definition.hp)
	return view

func prepare_hover(game:Node)->Hover:
	var view=_hover_view
	view.visible=false
	view.rect=Rect2()
	view.text_position=Vector2.ZERO
	view.text=""
	if game.hover_card<0 or game.hover_card>=game.cards.size() or game.drag_index>=0:return view
	var card:Dictionary=game.cards[game.hover_card]
	if card.scale<1.7:return view
	var definition:Dictionary=game.definitions[card.key]
	var position:Vector2=card.pos+Vector2(0,(116*Geometry.CARD_FACE_SCALE.y+Geometry.CARD_FACE_OFFSET.y)*card.scale+3)
	view.visible=true
	view.rect=Rect2(position+Vector2(-94,0),Vector2(188,30))
	view.text_position=position+Vector2(0,24)
	view.text=("Minion" if definition.kind=="minion" else "Spell") if game.reference_fixture else ("随从" if definition.kind=="minion" else "法术")
	return view

func prepare_staged(game:Node,card:Dictionary)->Staged:
	var view=_staged_view
	view.reset_offset=game.shake_offset
	view.card_view=null
	view.has_shell=false
	view.shell_transform=Transform2D.IDENTITY
	view.shell_texture=null
	view.texture_tint=Color.WHITE
	view.polygon_tint=Color.WHITE
	view.shell_outline.clear()
	view.has_impact=false
	view.impact_position=Vector2.ZERO
	view.impact_fraction=0.0
	var phase:String=card.phase
	var amount:float=card.phase_t
	if phase in ["card","outline","morph"]:
		if phase in ["card","outline"]:view.card_view=prepare(game,card,-3)
		var pose=selected_card_face_pose(card)
		view.has_shell=true
		view.shell_transform=Transform2D(pose.angle,pose.scale,0.0,pose.pos+game.shake_offset)
		view.shell_texture=game.card_face_textures.get(card.key)
		view.shell_outline=game._card_surface_outline()
		if phase in ["card","outline"]:
			var age=maxf(0.0,game.elapsed-float(card.get("release_started",game.elapsed)))
			var light=smoothstep(0.06,0.28,age)
			view.texture_tint=Color(0.78,1.40,1.75,light)
			view.polygon_tint=Color(0.10,0.53,1.0,0.12*light)
		else:
			view.texture_tint=Color(0.60,0.95,1.0,0.08*(1-amount))
			view.polygon_tint=Color(0.70,0.98,1.0,0.025*(1-amount))
	elif phase=="impact":
		view.has_impact=true
		view.impact_position=card.pos+game.shake_offset
		view.impact_fraction=1-amount
	return view

static func selected_card_face_pose(card:Dictionary)->Dictionary:
	if card.has("source_held_face_pose") and not card.has("phase"):return card.source_held_face_pose
	var staged=float(card.get("phase_t",0.0)) if card.get("phase","")=="card" else (1.0 if card.has("phase") else 0.0)
	var amount=clampf(staged,0.0,1.0)
	return {"pos":card.pos+Vector2(-1.2,2.75).lerp(Vector2(-2.8,7.5),amount),
		"scale":Vector2(0.95,0.97).lerp(Vector2(0.92,1.0),amount)*float(card.scale),"angle":float(card.angle)*0.4}
