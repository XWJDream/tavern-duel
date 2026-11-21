extends RefCounted
const Curves=preload("res://scripts/native_summon_curves.gd")
var routes:Dictionary={}
var _recipes:Dictionary={}

func _init():
 for row in JSON.parse_string(FileAccess.get_file_as_string("res://references/death_v35/shader_routes.json")):
  routes[str(row.source_key)]=row

func build(key:String,assets,texture_override:Texture2D=null)->Material:
 var recipe:Dictionary=_recipes.get(key,{})
 if recipe.is_empty():
  recipe=_prepare(key,assets)
  if recipe.is_empty():return null
  _recipes[key]=recipe
 # Replay explicit assignments only. ShaderMaterial.duplicate() can turn
 # absent uniforms into stored defaults that affect later mirror sync.
 var material:=ShaderMaterial.new()
 material.shader=recipe.shader
 material.render_priority=recipe.priority
 for property in recipe.parameters:
  material.set_shader_parameter(property,recipe.parameters[property])
 if texture_override!=null and recipe.has_primary_texture:
  material.set_shader_parameter(&"_MainTex",texture_override)
 for name in recipe.metadata:
  var value:Variant=recipe.metadata[name]
  material.set_meta(name,value.duplicate(true) if value is Dictionary or value is Array else value)
 return material

func _prepare(key:String,assets)->Dictionary:
 var record:Dictionary=assets.objects.get(key,{})
 var shader_key:String=str(record.get("refs",{}).get(".m_Shader",""))
 if not routes.has(shader_key):return {}
 var route:Dictionary=routes[shader_key]
 var mat:=ShaderMaterial.new();mat.shader=preload("res://scripts/immutable_shader_cache.gd").load_shader(route.godot_shader)
 assets._bind_render_order(mat,record)
 assets._apply_source_samplers(mat,record)
 var parameters:Dictionary={}
 var source_shader:Dictionary=assets.objects.get(shader_key,{})
 for property in source_shader.get("data",{}).get("m_ParsedForm",{}).get("m_PropInfo",{}).get("m_Props",[]):
  var n:String=str(property.m_Name);var kind:int=int(property.m_Type)
  if kind in [2,3]:parameters[n]=float(property.get("m_DefValue[0]",0.0))
  elif kind==0:parameters[n]=Color(float(property.get("m_DefValue[0]",0.0)),float(property.get("m_DefValue[1]",0.0)),float(property.get("m_DefValue[2]",0.0)),float(property.get("m_DefValue[3]",0.0)))
  elif kind==1:parameters[n]=Vector4(float(property.get("m_DefValue[0]",0.0)),float(property.get("m_DefValue[1]",0.0)),float(property.get("m_DefValue[2]",0.0)),float(property.get("m_DefValue[3]",0.0)))
 var source:Dictionary=record.get("data",{}).get("m_SavedProperties",{})
 var floats:Dictionary={};var colors:Dictionary={}
 for entry in source.get("m_Floats",[]):floats[entry[0]]=entry[1];parameters[entry[0]]=entry[1]
 for entry in source.get("m_Colors",[]):colors[entry[0]]=Curves.color(entry[1]);parameters[entry[0]]=colors[entry[0]]
 var has_primary_texture:=false
 for i in range(source.get("m_TexEnvs",[]).size()):
  var entry=source.m_TexEnvs[i];var tex_key:String=str(record.refs.get(".m_SavedProperties.m_TexEnvs[%d][1].m_Texture"%i,""))
  var texture:Texture2D=assets.load_texture(tex_key)
  if entry[0]=="_MainTex":has_primary_texture=true
  if texture!=null:parameters[entry[0]]=texture
  var st:=Vector4(entry[1].m_Scale.x,entry[1].m_Scale.y,entry[1].m_Offset.x,1.0-float(entry[1].m_Scale.y)-float(entry[1].m_Offset.y))
  parameters[str(entry[0])+"_ST"]=st
 mat.set_meta("source_colors",colors);mat.set_meta("source_floats",floats);mat.set_meta("source_key",key)
 mat.set_meta("source_shader_route",route);mat.set_meta("source_blend",route.source_blend)
 mat.set_meta("source_base_shader_path",route.godot_shader)
 if str(route.suffix)=="death_self_illumin_diffuse":mat.set_meta("compatibility","Original lit arithmetic recovered; source scene SH/main/additional light globals not recovered")
 if int(route.get("source_colmask",15))==14:mat.set_meta("source_alpha_write",false)
 var metadata:Dictionary={}
 for name in mat.get_meta_list():metadata[name]=mat.get_meta(name)
 return {"shader":mat.shader,"priority":mat.render_priority,"metadata":metadata,"parameters":parameters,"has_primary_texture":has_primary_texture}
