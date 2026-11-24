extends "res://scripts/native_combat_assets.gd"
## The end-game bundle has its own material identities and vertex-input metadata.
## All unchanged source shaders keep the already verified combat translation.
var endgame_materials
var endgame_textures=preload("res://scripts/native_endgame_textures.gd").new()
var _texture_requests: Dictionary = {}

func is_portrait_material(material: Material) -> bool:
 var key: String = material.get_meta("source_key", "")
 return str(objects.get(key, {}).get("name", "")).contains("portrait")

func prefetch_prefab_textures(prefab_key: String) -> void:
 for key in descendants(prefab_key):
  for renderer_type in ["MeshRenderer", "ParticleSystemRenderer", "TrailRenderer"]:
   var refs: Dictionary = component(key, renderer_type).get("refs", {})
   for field in refs:
    if str(field).begins_with(".m_Materials["):
     for texture_key in _material_textures(refs[field]):
      prefetch_texture(texture_key)

func _material_textures(key: String) -> Array[String]:
 var textures: Array[String] = []
 var refs: Dictionary = objects.get(key, {}).get("refs", {})
 for field in refs:
  if str(field).begins_with(".m_SavedProperties.m_TexEnvs[") and str(field).ends_with(".m_Texture"):
   textures.append(refs[field])
 return textures

func prefetch_texture(key: String) -> void:
 if texture_cache.has(key) or _texture_requests.has(key) or endgame_textures.has_original_mips(key, self):return
 var file: String = objects.get(key, {}).get("files", {}).get("png", "")
 if file.is_empty():return
 var path := base_path + file
 if ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path, "Texture2D") == OK:
  _texture_requests[key] = path

func texture_ready(key: String) -> bool:
 return not _texture_requests.has(key) or ResourceLoader.load_threaded_get_status(_texture_requests[key]) != ResourceLoader.THREAD_LOAD_IN_PROGRESS

func collect_prefetched_textures() -> bool:
 for key in _texture_requests.keys():
  if texture_ready(key):load_texture(key)
 return _texture_requests.is_empty()

func result_node_textures_ready(key: String) -> bool:
 return _renderer_textures_ready(component(key, "MeshRenderer"))

func result_particle_textures_ready(key: String) -> bool:
 return _renderer_textures_ready(component(key, "ParticleSystemRenderer"))

func _renderer_textures_ready(renderer: Dictionary) -> bool:
 for field in renderer.get("refs", {}):
  if not str(field).begins_with(".m_Materials["):continue
  for texture_key in _material_textures(renderer.refs[field]):
   if not texture_ready(texture_key):return false
 return true

func queue_result_prefab(key: String, parent: Node3D, pending: Array) -> Dictionary:
 var state := _new_prefab_state(key)
 pending.append({"key":key, "parent":parent, "path":"", "state":state})
 return state

func build_result_node(pending: Array) -> void:
 var work: Dictionary = pending.pop_back()
 var children: Array = []
 _build_node(work.key, work.parent, work.path, work.state, [], children)
 # Match the synchronous prefab's depth-first traversal and particle insertion order.
 children.reverse()
 pending.append_array(children)

func setup(card_renderer: Node=null,source_base: String="res://assets/original_endgame_v33/") -> void:
 super.setup(card_renderer,source_base)
 # UberText assigns both renderer.sortingOrder and a relative material queue.
 # Recover the domain from every source text, including inactive account UI.
 for record in objects.values():
  if record.get("class_name","")=="UberText":
   var order: int=int(record.data.get("m_RenderQueue",0))
   var queue: int=clampi(3000+order,1,5000)
   if not source_sorting_orders.has(order):source_sorting_orders.append(order)
   if not source_render_queues.has(queue):source_render_queues.append(queue)
 source_sorting_orders.sort();source_render_queues.sort()
 if FileAccess.file_exists(source_base+"data/mesh_color_channels.json"):
  var metadata=JSON.parse_string(FileAccess.get_file_as_string(source_base+"data/mesh_color_channels.json"))
  mesh_color_channels.merge(metadata.get("meshes",metadata),true)
 if ResourceLoader.exists("res://scripts/native_endgame_materials.gd"):
  endgame_materials=load("res://scripts/native_endgame_materials.gd").new()
func load_texture(key: String) -> Texture2D:
 if texture_cache.has(key):return texture_cache[key]
 if _texture_requests.has(key):
  var path: String = _texture_requests[key]
  _texture_requests.erase(key)
  var loaded := ResourceLoader.load_threaded_get(path) as Texture2D
  if loaded != null:
   texture_cache[key] = loaded
   return loaded
 var original: Texture2D=endgame_textures.load_source_texture(key,self)
 if original!=null:
  texture_cache[key]=original;return original
 return super.load_texture(key)

func material(key: String,texture_override: Texture2D=null) -> Material:
 var translated: Material
 if endgame_materials!=null:translated=endgame_materials.build(key,self,texture_override)
 if translated==null:translated=super.material(key,texture_override)
 if texture_override!=null:endgame_textures.bind_source_sampler(translated,"_MainTex",texture_override,self)
 return translated
