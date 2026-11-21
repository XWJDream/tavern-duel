extends "res://scripts/native_state_assets.gd"
## Exact death shader routing is added independently of the v31-v34 shaders.
const EndgameTextures=preload("res://scripts/native_endgame_textures.gd")
var portrait_by_card: Dictionary={}
var death_materials
var _particle_sources: Dictionary={}
func setup(card_renderer: Node=null,source_base: String="res://assets/original_death_v35/") -> void:
 super.setup(card_renderer,source_base)
 _particle_sources.clear()
 for key in objects:
  var record: Dictionary=objects[key]
  if record.type!="ParticleSystem":continue
  var source: Dictionary=record.data.duplicate(true)
  _freeze_source(source)
  _particle_sources[key]=source
 var bindings: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://references/death_v35/card_pool_bindings.json")).cards
 for card_id in bindings:
  var binding: Dictionary=bindings[card_id]
  if binding.has("portrait_texture_key"):portrait_by_card[card_id]=binding.portrait_texture_key
 if ResourceLoader.exists("res://scripts/native_death_materials.gd"):death_materials=load("res://scripts/native_death_materials.gd").new()

func _freeze_source(value: Variant) -> void:
 if value is Dictionary:
  for key in value:_freeze_source(value[key])
  value.make_read_only()
 elif value is Array:
  for entry in value:_freeze_source(entry)
  value.make_read_only()

func particle_source_data(record: Dictionary) -> Dictionary:
 var key: String=record.key
 if _particle_sources.has(key) and is_same(record,objects.get(key)):
  return _particle_sources[key]
 return record.data.duplicate(true)

func material(key: String,texture_override: Texture2D=null) -> Material:
 var result: Material
 if death_materials!=null:result=death_materials.build(key,self,texture_override)
 if result==null:result=super.material(key,texture_override)
 return result

func portrait_sampler_shaders(material: ShaderMaterial) -> Array[Shader]:
 # Resolve the import settings that SetMaterialTexture uses from the manifest.
 # A texture key identifies its pixels, while these settings determine the shader code.
 var shaders: Array[Shader]=[]
 var existing: Dictionary=material.get_meta("source_sampler_bindings",{})
 var original: Dictionary=existing.get("_MainTex",{}).duplicate()
 original.erase("source_key")
 var seen: Dictionary={}
 for texture_key in portrait_by_card.values():
  var settings:=EndgameTextures.sampler_spec(objects.get(texture_key,{}).get("data",{}))
  if settings.is_empty() or settings==original:continue
  var signature:=JSON.stringify(settings)
  if seen.has(signature):continue
  seen[signature]=true
  var bindings:=existing.duplicate()
  bindings["_MainTex"]={"source_key":texture_key}
  bindings["_MainTex"].merge(settings)
  var shader: Shader=samplers.variant(material.shader,bindings)
  if shader!=material.shader and not shaders.has(shader):shaders.append(shader)
 return shaders

func set_material_float(mat: Material,attribute: String,value: float) -> void:
 # Existing Actor gems use the v30 verified combined shader. Source clips still
 # name _tint/_Fade, so update its equivalent uniforms rather than unused names.
 if mat is ShaderMaterial and mat.has_meta("original_shader_id"):
  var bits:=attribute.split(".")
  var vector_name: String={"_tint":"scroll_tint","_Fade":"fade_rgb"}.get(bits[0],"")
  if vector_name!="" and bits.size()==2 and bits[1] in ["r","g","b"]:
   var color: Vector3=mat.get_shader_parameter(vector_name)
   color[["r","g","b"].find(bits[1])]=value;mat.set_shader_parameter(vector_name,color);return
 super.set_material_float(mat,attribute,value)

func load_texture(key: String) -> Texture2D:
 if texture_cache.has(key):return texture_cache[key]
 var record: Dictionary=objects.get(key,{})
 if record.get("files",{}).has("rgba8_mips"):
  var raw:=FileAccess.get_file_as_bytes(base_path+str(record.files.rgba8_mips))
  var image:=Image.create_from_data(int(record.data.m_Width),int(record.data.m_Height),true,Image.FORMAT_RGBA8,raw)
  var texture:=ImageTexture.create_from_image(image)
  texture.set_meta("original_texture_key",key);texture.set_meta("original_mip_count",int(record.data.m_MipCount))
  texture_cache[key]=texture;return texture
 var texture: Texture2D=super.load_texture(key)
 if texture!=null:texture.set_meta("original_texture_key",key)
 return texture
