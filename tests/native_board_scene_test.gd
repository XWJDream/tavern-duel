extends SceneTree
## Migration contract: native scene state matches the source import, while edits
## survive runtime setup and mutable materials belong to each scene instance.
const Probe = preload("res://original_board/scripts/board_probe.gd")
const Policy = preload("res://scripts/source_board_camera_policy.gd")
var failures: Array[String] = []
var checks := 0

func _initialize():call_deferred("_run")

func check(value:bool, message:String):
 checks += 1
 if not value:
  failures.append(message)
  push_error(message)

func _collect(node:Node, source_nodes:Dictionary, renderers:Dictionary):
 if node.has_meta("source_transform"):source_nodes[str(node.get_meta("source_id"))]=node
 if node is MeshInstance3D and node.has_meta("source_renderer"):
  renderers[str(node.get_meta("source_renderer"))]=node
 for child in node.get_children():_collect(child,source_nodes,renderers)

func _has_uniform(material:ShaderMaterial,uniform_name:String)->bool:
 for uniform in material.shader.get_shader_uniform_list():
  if str(uniform.name)==uniform_name:return true
 return false

func _author_unique_materials(scene:Node3D,renderers:Dictionary)->Array[NodePath]:
 for renderer in renderers.values():
  for index in renderer.mesh.get_surface_count():
   var material=renderer.get_active_material(index)
   if not material is ShaderMaterial or not _has_uniform(material,"_SourceTime"):continue
   # The same source ID has two distinct Inspector-authored instances, one
   # through a surface override and one through material_override.
   var surface_unique=material.duplicate(false)
   surface_unique.resource_local_to_scene=true
   renderer.set_surface_override_material(index,surface_unique)
   var other:MeshInstance3D=renderer.duplicate()
   other.name="UniqueMaterialInstance"
   other.set_meta("source_renderer",str(renderer.get_meta("source_renderer"))+"__unique")
   renderer.get_parent().add_child(other)
   other.owner=scene
   other.material_override=material.duplicate(false)
   other.material_override.resource_local_to_scene=true
   other.visible=false
   return [scene.get_path_to(renderer),scene.get_path_to(other)]
 return []

func _unique_count(items:Array)->int:
 var unique:Dictionary={}
 for item in items:unique[item.get_instance_id()]=true
 return unique.size()

func _run():
 Policy.runtime_layout_verified=true
 for phone in [false,true]:
  var packed:PackedScene=load("res://scenes/board/phone_board.tscn" if phone else "res://scenes/board/desktop_board.tscn")
  var first=packed.instantiate()
  var second=packed.instantiate()
  var nodes:Dictionary={}
  var renderers:Dictionary={}
  _collect(first,nodes,renderers)
  var evidence:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Probe.PHONE_DATA_PATH if phone else Probe.DATA_PATH))
  check(nodes.size()==evidence.nodes.size(),"All source nodes are serialized")
  for row in evidence.nodes:
   var node:Node3D=nodes[row.id]
   check(node.transform.is_equal_approx(Probe.source_transform(row.position,row.rotation,row.scale)),"Imported transform "+row.id)
   check(node.visible==bool(row.active),"Imported visibility "+row.id)
   check(node.owner==first,"Scene owns editable source node "+row.id)
   for renderer in row.renderers:
    check(renderers.has(renderer.id),"Serialized renderer "+renderer.id)
    if not renderers.has(renderer.id):continue
    var mesh:MeshInstance3D=renderers[renderer.id]
    check(mesh.mesh==first.definition.meshes[renderer.mesh],"Shared immutable mesh binding")
    check(mesh.layers==int(evidence.layer_map[str(int(row.layer))]),"Renderer layer binding")
    for index in mini(mesh.mesh.get_surface_count(),renderer.materials.size()):
     check(mesh.get_surface_override_material(index)==first.definition.materials.get(renderer.materials[index]),"Scene material binding")
  for key in first.definition.materials:
   if first.definition.materials[key]!=null:
    check(first.definition.materials[key]!=second.definition.materials[key],"Mutable materials are isolated across instances")
  # Author a changed layout, then use it as the game's board scene.
  var changed:Node3D=nodes[evidence.nodes[0].id]
  changed.position += Vector3(0.02,0.03,0.04)
  var authored:Transform3D=changed.transform
  var light:DirectionalLight3D=first.get_node(first.light_path)
  light.light_energy=0.7
  light.light_color=Color(0.8,0.7,0.6)
  var unique_paths=_author_unique_materials(first,renderers)
  check(unique_paths.size()==2,"Fixture includes two independently authored animated materials")
  var custom=PackedScene.new()
  check(custom.pack(first)==OK,"Edited scene can be repacked")
  Policy.qa_phone_platform=phone
  var probe=Probe.new()
  probe.desktop_scene=custom
  probe.phone_scene=custom
  probe.host_driven=true
  probe.interaction_audio_enabled=false
  root.add_child(probe)
  check(probe.build_complete,"Runtime native board setup completes")
  check(probe.audit.errors.is_empty(),"Runtime native board has no binding errors")
  check(is_equal_approx(probe.material_factory.source_directional_intensity,0.7),"Runtime uses authored light intensity")
  check(probe.material_factory.source_light_color.is_equal_approx(Vector3(0.8,0.7,0.6)),"Runtime uses authored light color")
  check(probe.source_nodes[evidence.nodes[0].id].transform.is_equal_approx(authored),"Runtime preserves authored transform")
  probe.data.nodes[0].name="runtime-only"
  probe.audit.runtime_only=true
  check(first.definition.source_data.nodes[0].name==evidence.nodes[0].name,"Nested metadata does not leak into the packed scene template")
  check(second.definition.source_data.nodes[0].name==evidence.nodes[0].name,"Nested metadata remains isolated across instances")
  check(not first.definition.import_audit.has("runtime_only"),"Runtime audit does not leak into the template")
  probe.material_factory.apply_source_lighting(Color(0.2,0.3,0.4),0.4)
  probe.advance_host(0.016)
  for path in unique_paths:
   var renderer:MeshInstance3D=probe.native_scene.get_node(path)
   for index in renderer.mesh.get_surface_count():
    var material=renderer.get_active_material(index)
    if not material is ShaderMaterial or not _has_uniform(material,"_SourceTime"):continue
    check(is_equal_approx(float(material.get_shader_parameter("_SourceTime")),probe.elapsed_seconds),"Make Unique material receives board animation time")
    if _has_uniform(material,"_UnitySHW"):
     check(material.get_shader_parameter("_UnitySHW").is_equal_approx(Vector3(0.2,0.3,0.4)),"Make Unique material receives board ambient light")
    if _has_uniform(material,"_MainLightColor"):
     check(material.get_shader_parameter("_MainLightColor").is_equal_approx(Vector3(0.8,0.7,0.6)*0.4),"Make Unique material receives board directional light")
  check(probe.material_factory.animated.size()==_unique_count(probe.material_factory.animated),"Animation updates deduplicate shared material instances")
  check(probe.source_nodes[evidence.nodes[0].id].transform.is_equal_approx(authored),"Controllers preserve authored static transform")
  for renderer in probe.renderer_nodes.values():
   if not renderer.has_meta("source_materials"):continue
   var keys:Array=renderer.get_meta("source_materials")
   for index in mini(keys.size(),renderer.mesh.get_surface_count()):
    var mat=renderer.get_active_material(index)
    if mat is ShaderMaterial:
     check(probe.material_factory.lighting_materials.any(func(row):return row.material==mat),"Runtime lighting registers every actual scene material")
  probe.close_probe()
  probe.queue_free()
  first.free()
  second.free()
  await process_frame
 Policy.qa_phone_platform=false
 if failures.is_empty():print("NATIVE_BOARD_SCENE_PASS checks=",checks)
 quit(0 if failures.is_empty() else 1)
