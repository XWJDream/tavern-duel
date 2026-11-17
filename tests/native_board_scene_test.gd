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
  probe.advance_host(0.016)
  check(probe.source_nodes[evidence.nodes[0].id].transform.is_equal_approx(authored),"Controllers preserve authored static transform")
  for renderer in probe.renderer_nodes.values():
   if not renderer.has_meta("source_materials"):continue
   var keys:Array=renderer.get_meta("source_materials")
   for index in mini(keys.size(),renderer.mesh.get_surface_count()):
    var mat=renderer.get_surface_override_material(index)
    if mat is ShaderMaterial:
     check(probe.materials[keys[index]]==mat,"Runtime lighting uses actual scene material")
  probe.close_probe()
  probe.queue_free()
  first.free()
  second.free()
  await process_frame
 Policy.qa_phone_platform=false
 if failures.is_empty():print("NATIVE_BOARD_SCENE_PASS checks=",checks)
 quit(0 if failures.is_empty() else 1)
