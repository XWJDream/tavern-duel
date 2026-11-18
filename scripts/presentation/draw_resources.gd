@tool
extends Resource
## Explicit fonts and immutable texture bindings for one drawing configuration.
@export var body_font: Font
@export var title_font: Font
@export var stat_font: Font
@export var textures: Dictionary = {}
@export var portraits: Array[Texture2D] = []

func bind(body:Font,title:Font,stats:Font,ui:Dictionary,art:Array[Texture2D])->void:
	body_font=body
	title_font=title
	stat_font=stats
	textures=ui
	portraits=art

func text_font(text:String,serif:bool=false)->Font:
	return (stat_font if text.to_utf8_buffer().size()==text.length() else title_font) if serif else body_font

func badge_font()->Font:
	return stat_font if stat_font else title_font

func stat_text_font(text:String)->Font:
	return (body_font if text.to_utf8_buffer().size()!=text.length() else stat_font) if stat_font else title_font
