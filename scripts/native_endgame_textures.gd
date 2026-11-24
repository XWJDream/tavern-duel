extends RefCounted
## Original BC1/BC3 endpoints and mip levels, losslessly row/index flipped for
## the existing PNG/mesh-UV convention. No recompression or generated mipmaps.
var rows:Dictionary={}
var loaded:Dictionary={}
var _uniform_names: Dictionary = {}
func has_original_mips(key: String, assets) -> bool:
 if rows.is_empty():
  var path: String = assets.base_path + "data/original_oriented_mips.json"
  if FileAccess.file_exists(path):rows = JSON.parse_string(FileAccess.get_file_as_string(path))
 return rows.has(key)

func load_source_texture(key:String,assets)->Texture2D:
 if loaded.has(key):return loaded[key]
 if not has_original_mips(key, assets):return null
 var r:Dictionary=rows[key]
 var bytes=FileAccess.get_file_as_bytes(assets.base_path+str(r.file))
 assert(bytes.size()==int(r.bytes))
 var image:=Image.create_from_data(int(r.width),int(r.height),true,Image.FORMAT_DXT1 if int(r.format)==10 else Image.FORMAT_DXT5,bytes)
 assert(image!=null and not image.is_empty())
 var texture:=ImageTexture.create_from_image(image)
 texture.set_meta("original_texture_key",key)
 texture.set_meta("original_mip_count",int(r.mip_count))
 texture.set_meta("original_oriented_sha256",r.sha256)
 loaded[key]=texture
 return texture
func bind_source_sampler(material:Material,slot:String,texture:Texture2D,assets):
 if not material is ShaderMaterial or texture==null or not texture.has_meta("original_texture_key"):return
 var key:String=str(texture.get_meta("original_texture_key"))
 var data:Dictionary=assets.objects.get(key,{}).get("data",{})
 var comparable:=sampler_spec(data)
 if comparable.is_empty():return
 var bindings:Dictionary=material.get_meta("source_sampler_bindings",{}).duplicate(true)
 bindings[slot]={"source_key":key}
 bindings[slot].merge(comparable)
 var previous:Dictionary=material.get_meta("source_sampler_bindings",{}).get(slot,{})
 var prior:Dictionary=previous.duplicate(true);prior.erase("source_key")
 if prior==comparable:
  material.set_meta("source_sampler_bindings",bindings);material.set_shader_parameter(slot,texture);return
 if not material.has_meta("source_base_shader_path") and not material.shader.resource_path.is_empty():material.set_meta("source_base_shader_path",material.shader.resource_path)
 material.set_meta("source_sampler_bindings",bindings)
 # Preserve every current material override across the generated shader swap.
 var values:Dictionary={}
 var shader: Shader = material.shader
 if not _uniform_names.has(shader):
  var expression:=RegEx.new();expression.compile("(?m)^\\s*uniform\\s+\\w+\\s+(\\w+)")
  var names := PackedStringArray()
  for found in expression.search_all(shader.code):names.append(found.get_string(1))
  _uniform_names[shader] = names
 for name in _uniform_names[shader]:values[name]=material.get_shader_parameter(name)
 material.shader=assets.samplers.variant(material.shader,bindings)
 for n in values:material.set_shader_parameter(n,values[n])
 material.set_shader_parameter(slot,texture)

static func sampler_spec(data: Dictionary) -> Dictionary:
 if data.is_empty():return {}
 var settings: Dictionary=data.m_TextureSettings
 return {"filter":int(settings.m_FilterMode),"wrap_u":int(settings.m_WrapU),
  "wrap_v":int(settings.m_WrapV),"mip_count":int(data.m_MipCount),"bias":float(settings.m_MipBias)}
