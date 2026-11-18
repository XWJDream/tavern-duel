extends RefCounted
## Legacy 2D card faces from resolved view facts. No IDs, rules or match host.
const View=preload("res://scripts/presentation/card_view_state.gd")
const Hover=preload("res://scripts/presentation/card_hover_label_state.gd")
const Staged=preload("res://scripts/presentation/staged_card_view_state.gd")
const Primitives=preload("res://scripts/presentation/draw_primitives.gd")
const Resources=preload("res://scripts/presentation/draw_resources.gd")
var _title_glyphs:Array[Dictionary]=[]
var _title_layout:Dictionary={"font":null,"size":13,"glyphs":_title_glyphs}

func draw_card(target:CanvasItem,view:View,primitives:Primitives,resources:Resources)->void:
	if not view.visible:return
	target.draw_set_transform_matrix(view.transform)
	if view.cached_texture!=null:
		target.draw_texture_rect(view.cached_texture,Rect2(-82,-121,164,242),false)
		target.draw_set_transform(view.reset_offset)
		return
	if view.is_minion:
		var rect=Rect2(-51,-112,102,136)
		if view.portrait_texture!=null:target.draw_texture_rect(view.portrait_texture,rect,false)
		else:
			primitives.ellipse(target,rect.get_center(),rect.size*.5,view.portrait_fallback.darkened(.4))
			primitives.ellipse(target,rect.get_center()+Vector2(0,-10),rect.size*Vector2(.22,.25),view.portrait_fallback)
			primitives.ellipse(target,rect.get_center()+Vector2(0,32),rect.size*Vector2(.34,.3),view.portrait_fallback.darkened(.2))
	else:target.draw_texture_rect(view.portrait_texture,Rect2(-65,-101,130,122),false)
	target.draw_texture_rect(view.frame_texture,Rect2(-78,-116,156,232),false,view.frame_tint)
	if view.missing_frame:primitives.text(target,resources,"职业框待补",Vector2(0,102),9,Color("873d4e"),true)
	if view.missing_portrait:primitives.text(target,resources,"原画待补",Vector2(0,-46),12,Color.WHITE,true)
	target.draw_texture_rect(view.name_texture,Rect2(-63,-6,126,34),false)
	card_title(target,view.title,Vector2(0,13),view.transform,view.is_minion,resources)
	var first_y=69 if view.description.size()<2 else 61
	for index in view.description.size():primitives.text(target,resources,view.description[index],Vector2(0,first_y+index*16),11,Color("29241e"),true)
	if view.has_race:
		target.draw_texture_rect(view.race_texture,Rect2(-46,94,92,17),false)
		primitives.stat_text(target,resources,view.race_text,Vector2(0,106),9,Color.WHITE)
	primitives.gem(target,resources,Vector2(-61,-88),15,Color("2263af"),view.cost_text,25)
	if view.is_minion:
		primitives.attack_badge(target,resources,Vector2(-62,99),16,view.attack_text)
		primitives.health_badge(target,resources,Vector2(62,99),16,view.health_text)
	target.draw_set_transform(view.reset_offset)

func draw_hover_label(target:CanvasItem,view:Hover,primitives:Primitives,resources:Resources)->void:
	if not view.visible:return
	primitives.panel(target,view.rect,Color("7faad0"),Color("494c45"),4,3)
	target.draw_line(view.rect.position+Vector2(6,4),view.rect.position+Vector2(182,4),Color("c1d1d4"),2,true)
	primitives.text(target,resources,view.text,view.text_position,25,Color("1f2834"),true,true)

func draw_staged(target:CanvasItem,view:Staged,primitives:Primitives,resources:Resources)->void:
	if view.card_view!=null:draw_card(target,view.card_view,primitives,resources)
	if view.has_shell:
		target.draw_set_transform_matrix(view.shell_transform)
		if view.shell_texture!=null:target.draw_texture_rect(view.shell_texture,Rect2(-82,-121,164,242),false,view.texture_tint)
		target.draw_colored_polygon(view.shell_outline,view.polygon_tint)
	if view.has_impact:
		target.draw_set_transform(view.impact_position)
		primitives.arc_ellipse(target,Vector2.ZERO,Vector2(51,66),Color(.30,.83,1.0,.22*view.impact_fraction),3*view.impact_fraction+1)
		primitives.arc_ellipse(target,Vector2(0,-1),Vector2(49,64),Color(.82,1.0,1.0,.16*view.impact_fraction),1)
	target.draw_set_transform(view.reset_offset)

func card_title(target:CanvasItem,label:String,baseline:Vector2,transform:Transform2D,is_minion:bool,resources:Resources)->void:
	var layout=title_layout(label,baseline,transform,is_minion,resources)
	for glyph in layout.glyphs:
		target.draw_set_transform_matrix(glyph.transform)
		target.draw_string_outline(layout.font,Vector2.ZERO,glyph.text,HORIZONTAL_ALIGNMENT_LEFT,-1,layout.size,2,Color("231d17"))
		target.draw_string(layout.font,Vector2.ZERO,glyph.text,HORIZONTAL_ALIGNMENT_LEFT,-1,layout.size,Color("fffbed"))
	target.draw_set_transform_matrix(transform)

## Borrowed scratch layout: sample and consume synchronously before the next
## call on this renderer. Stable glyph slots retain their dictionary identities.
func title_layout(label:String,baseline:Vector2,transform:Transform2D,is_minion:bool,resources:Resources)->Dictionary:
	var latin=label.to_utf8_buffer().size()==label.length()
	var font:Font=resources.stat_font if latin else resources.body_font
	var size=13
	while font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x>114 and size>9:size-=1
	var width=font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
	var x=-width*.5
	var previous_count=_title_glyphs.size()
	_title_glyphs.resize(label.length())
	for index in label.length():
		if index>=previous_count:_title_glyphs[index]={"text":"","transform":Transform2D.IDENTITY}
		var letter=label.substr(index,1)
		var advance=font.get_string_size(letter,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
		var amount=(x+advance*.5)/63.0
		var rise=-3.8*amount+3.2*amount*amount if is_minion else 3.0*amount*amount
		var slope=(-3.8+6.4*amount)/63.0 if is_minion else 6.0*amount/63.0
		var at=baseline+Vector2(x,rise)
		var glyph:Dictionary=_title_glyphs[index]
		glyph.text=letter
		glyph.transform=transform*Transform2D(atan(slope),at)
		x+=advance
	_title_layout.font=font
	_title_layout.size=size
	return _title_layout
