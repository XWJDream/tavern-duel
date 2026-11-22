extends SceneTree
## One-shot migration tool. Never called by the game or the editor on import.
## godot --headless --path . --script res://tools/import_board_scenes.gd
const Probe = preload("res://original_board/scripts/board_probe.gd")
const Definition = preload("res://original_board/scripts/board_definition.gd")
const BoardScene = preload("res://original_board/scripts/board_scene.gd")
const OUTPUT = "res://scenes/board/"

func _initialize():
 call_deferred("_run")

func _run():
 for phone in [false, true]:
  var error = _bake(phone)
  if error != OK:
   push_error("Board scene import failed: " + error_string(error))
   quit(1)
   return
 print("BOARD_SCENES_IMPORT_PASS")
 quit()

func _own(node: Node, scene_root: Node):
 for child in node.get_children():
  child.owner = scene_root
  _own(child, scene_root)

func _bake(phone: bool) -> Error:
 var variant = "phone" if phone else "desktop"
 var folder = OUTPUT + variant + "/"
 DirAccess.make_dir_recursive_absolute(folder + "meshes")
 DirAccess.make_dir_recursive_absolute(folder + "materials")
 DirAccess.make_dir_recursive_absolute(folder + "textures")
 var probe = Probe.new()
 probe.build_on_ready = false
 root.add_child(probe)
 probe.phone_variant = phone
 probe.data = JSON.parse_string(FileAccess.get_file_as_string(Probe.PHONE_DATA_PATH if phone else Probe.DATA_PATH))
 probe.config = JSON.parse_string(FileAccess.get_file_as_string(Probe.CONFIG_PATH))
 probe.source_root = Node3D.new()
 probe.source_root.name = "Geometry"
 probe.add_child(probe.source_root)
 for row in probe.data.nodes:
  var node = Node3D.new()
  node.name = _safe_name(row.name) + "__" + str(probe.source_nodes.size())
  node.set_meta("source_id", row.id)
  node.set_meta("source_transform", row.transform_id)
  node.set_meta("source_layer", int(row.layer))
  node.set_meta("source_active_self", row.active)
  probe.source_nodes[row.id] = node
  if str(row.parent).is_empty():
   probe.source_root.add_child(node)
  else:
   probe.source_nodes[row.parent].add_child(node)
  node.transform = Probe.source_transform(row.position, row.rotation, row.scale)
  node.visible = bool(row.active)
  for component in row.components:
   if component.type not in ["GameObject", "Transform", "MeshFilter", "MeshRenderer", "Light"]:
    probe.audit.omitted_components.append({"id":component.id,"node":row.id,"class":component.class,"status":"Source metadata"})
 _camera(probe, phone)
 _light(probe)
 probe.material_factory = load("res://original_board/scripts/board_materials.gd").new()
 probe.material_factory.setup(probe)
 for key in probe.data.meshes:
  var mesh = probe._build_mesh(key)
  var mesh_path = folder + "meshes/" + str(key).sha256_text().substr(0,16) + ".res"
  mesh.take_over_path(mesh_path)
  var save_error = ResourceSaver.save(mesh, mesh_path, ResourceSaver.FLAG_COMPRESS)
  if save_error != OK:return save_error
  probe.meshes[key] = mesh
 for key in probe.data.materials:
  probe.materials[key] = probe.material_factory.build(key)
 # Save runtime PNG payloads as native texture resources with the same pixels.
 # Keep them external so scenes and materials remain small and editable.
 for key in probe.textures:
  var texture_path = folder + "textures/" + str(key).sha256_text().substr(0,16) + ".res"
  probe.textures[key].take_over_path(texture_path)
  var save_error = ResourceSaver.save(probe.textures[key], texture_path, ResourceSaver.FLAG_COMPRESS)
  if save_error != OK:return save_error
 for key in probe.materials:
  var material = probe.materials[key]
  if material == null:continue
  material.resource_local_to_scene = true
  var material_path = folder + "materials/" + str(key).sha256_text().substr(0,16) + ".tres"
  material.take_over_path(material_path)
  var save_error = ResourceSaver.save(material, material_path)
  if save_error != OK:return save_error
 for row in probe.data.nodes:
  for renderer in row.renderers:
   _build_renderer(probe, row, renderer)
 var definition = Definition.new()
 definition.source_data = probe.data
 definition.camera_config = probe.config
 definition.import_audit = probe.audit
 definition.meshes = probe.meshes
 definition.materials = probe.materials
 definition.textures = probe.textures
 definition.interaction_profile = JSON.parse_string(FileAccess.get_file_as_string(Probe.PHONE_INTERACTIONS_PATH)) if phone else {}
 definition.resource_local_to_scene = true
 definition.take_over_path(folder + "definition.tres")
 var definition_error = ResourceSaver.save(definition, definition.resource_path)
 if definition_error != OK:return definition_error
 var scene_root = BoardScene.new()
 scene_root.name = "PhoneBoard" if phone else "DesktopBoard"
 scene_root.definition = definition
 probe.remove_child(probe.source_root)
 scene_root.add_child(probe.source_root)
 probe.remove_child(probe.camera_root)
 scene_root.add_child(probe.camera_root)
 scene_root.light_path = scene_root.get_path_to(probe.source_light)
 _own(scene_root, scene_root)
 var packed = PackedScene.new()
 var error = packed.pack(scene_root)
 if error == OK:error = ResourceSaver.save(packed, OUTPUT + variant + "_board.tscn")
 scene_root.free()
 probe.free()
 print("Imported ", variant, " board")
 return error

func _safe_name(value):
 return str(value).replace('/','_').replace(':','_').replace('@','_').replace('.','_')

func _mapped_mask(probe, mask:int)->int:
 var result=0
 for layer in probe.data.layer_map:
  if mask & (1<<int(layer)):result|=int(probe.data.layer_map[layer])
 return result

func _camera(probe, phone:bool):
 var policy = preload("res://scripts/source_board_camera_policy.gd")
 probe.camera_root = Node3D.new()
 probe.camera_root.name = "Cameras"
 probe.add_child(probe.camera_root)
 probe.camera = Camera3D.new()
 probe.camera.name = "Camera3D"
 probe.camera_root.add_child(probe.camera)
 policy.apply(probe.camera, probe.camera_root, probe.config, Vector2(1600,900), phone)
 var c = policy.settings(probe.config, phone)
 probe.camera.cull_mask = _mapped_mask(probe, int(c.m_CullingMask.m_Bits))
 probe.camera.current = true
 var camera_source = "phone-prefab:1e862adebb4fd4fca8b24249d32f8d86" if phone else str(probe.config.unity_camera.key)
 probe.camera.set_meta("source_id", camera_source)
 var environment = Environment.new()
 environment.background_mode = Environment.BG_COLOR
 environment.background_color = Color(0,0,0,0)
 environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
 environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
 environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
 probe.camera.environment = environment
 probe.audit.camera = {"source_id":camera_source,"source_trs":policy.phone_data().camera_transform if phone else probe.config.unity_camera.transform,"fov":probe.camera.fov,"near":probe.camera.near,"far":probe.camera.far,"source_mask":c.m_CullingMask.m_Bits,"mapped_mask":probe.camera.cull_mask,"layer_map":probe.data.layer_map,"projection":"source perspective","source_settings":c}

func _light(probe):
 var light:Dictionary = probe.data.light
 var settings:Dictionary = light.data
 probe.source_light = DirectionalLight3D.new()
 probe.source_light.name = "DirectionalLight3D"
 probe.source_nodes[light.game_object].add_child(probe.source_light)
 probe.source_light.set_meta("source_id", light.id)
 probe.source_light.light_color = Color(settings.m_Color.r,settings.m_Color.g,settings.m_Color.b)
 probe.source_light.light_energy = float(probe.config.lighting.directional_intensity_normal_play_target)
 probe.source_light.light_cull_mask = _mapped_mask(probe, int(settings.m_CullingMask.m_Bits))
 probe.source_light.shadow_enabled = false
 probe.audit.light = {"source_id":light.id,"source_settings":settings,"source_transform":probe.config.unity_light_transform,"normal_play_energy":probe.source_light.light_energy,"serialized_energy":settings.m_Intensity,"source_ambient":probe.config.lighting.ambient_target_raw_rgba}

func _build_renderer(probe,row,r):
 if not probe.meshes.has(r.mesh):probe.audit.errors.append('Missing mesh for renderer '+r.id);return
 var mi=MeshInstance3D.new();mi.name='SourceMeshRenderer';mi.mesh=probe.meshes[r.mesh];probe.source_nodes[row.id].add_child(mi);mi.layers=int(probe.data.layer_map[str(int(row.layer))]);mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 mi.set_meta('source_renderer',r.id);mi.set_meta('source_mesh',r.mesh);mi.set_meta('source_node',row.id);mi.set_meta('source_materials',r.materials)
 var slots=[];var unsupported=false
 for i in range(mi.mesh.get_surface_count()):
  if i>=r.materials.size():probe.audit.errors.append('Unbound source submesh '+r.id+':'+str(i));unsupported=true;continue
  var key=r.materials[i];var mat=probe.materials.get(key)
  if mat==null:unsupported=true
  else:mi.set_surface_override_material(i,mat)
  slots.append({'surface':i,'material':key,'route':probe.material_factory.routes.get(key,{})})
 mi.visible=bool(r.enabled) and not unsupported;probe.renderer_nodes[r.id]=mi
 probe.audit.renderers.append({'source_id':r.id,'node':row.id,'node_path':str(mi.get_path()),'mesh':r.mesh,'source_enabled':r.enabled,'rendered':mi.visible,'visibility_in_tree':mi.is_visible_in_tree(),'reason':'unsupported shader/material omitted explicitly' if unsupported else 'static source MeshRenderer','source_layer':row.layer,'mapped_layer':mi.layers,'slots':slots,'source_settings':r.source_settings})
