extends SceneTree
const Transmission=preload("res://scripts/native_combat_transmission.gd")
const CODE="shader_type spatial; uniform float amount=0.25; uniform sampler2D tex; void fragment(){ALBEDO=vec3(amount);ALPHA=0.5;}"
func _initialize():call_deferred("run")
func material(code=CODE):
 var m=ShaderMaterial.new();m.shader=Shader.new();m.shader.code=code;return m
func run():
 var view=SubViewport.new();view.size=Vector2i(128,128);root.add_child(view)
 var scene=Node3D.new();view.add_child(scene)
 var source=MeshInstance3D.new();source.mesh=QuadMesh.new();scene.add_child(source)
 var original=material();original.set_shader_parameter("amount",.6)
 var tex=GradientTexture1D.new();original.set_shader_parameter("tex",tex)
 var pass_material=material();pass_material.set_shader_parameter("amount",.8);original.next_pass=pass_material
 source.material_override=original
 var tx=Transmission.new();root.add_child(tx);tx.setup(view,scene)
 var key=source.get_instance_id();var material_key=original.get_instance_id()
 var mirror=tx.mirrors[key];var target=tx.material_cache[material_key]
 assert(target!=original and target.shader!=original.shader)
 assert(target.get_shader_parameter("amount")==.6 and target.get_shader_parameter("tex")==tex)
 assert(target.next_pass!=pass_material and target.next_pass.get_shader_parameter("amount")==.8)
 # A sentinel on the mirror proves idle sync did not repeat the setter.
 target.set_shader_parameter("amount",.77);tx.sync()
 assert(target.get_shader_parameter("amount")==.77)
 original.set_shader_parameter("amount",.2);tx.sync();assert(target.get_shader_parameter("amount")==.2)
 original.set_shader_parameter("amount",null);tx.sync()
 assert(target.get_shader_parameter("amount")==original.get_shader_parameter("amount"))
 var tex2=GradientTexture1D.new();original.set_shader_parameter("tex",tex2);tx.sync()
 assert(target.get_shader_parameter("tex")==tex2 and original.get_shader_parameter("tex")==tex2)
 pass_material.set_shader_parameter("amount",.4);tx.sync();assert(target.next_pass.get_shader_parameter("amount")==.4)
 original.next_pass=null;tx.sync();assert(target.next_pass==null)
 assert(original.shader.code==CODE and original.get_shader_parameter("amount")==target.get_shader_parameter("amount"))
 var replacement=Shader.new();replacement.code=CODE+"\n// distinct shader"
 original.shader=replacement;original.set_shader_parameter("amount",.9);tx.sync()
 var variant=target.shader;assert(target.get_shader_parameter("amount")==.9)
 replacement.code=CODE.replace("uniform float amount=0.25;","uniform float amount=0.25; uniform float extra=0.1;")
 original.set_shader_parameter("extra",.73);tx.sync()
 assert(target.shader!=variant and target.get_shader_parameter("extra")==.73)
 assert(original.shader==replacement and original.shader.code==replacement.code)
 # Hidden mirrors retain old geometry but cannot contribute. Reveal must update all.
 source.visible=false;tx.sync();assert(not mirror.visible)
 var new_mesh=SphereMesh.new();var new_material=material();new_material.set_shader_parameter("amount",.12)
 source.mesh=new_mesh;source.material_override=new_material;source.position=Vector3(3,2,1);source.layers=2
 tx.sync();assert(not mirror.visible and mirror.mesh!=new_mesh)
 source.visible=true;tx.sync()
 assert(mirror.visible and mirror.mesh==new_mesh and mirror.global_transform==source.global_transform and mirror.layers==2)
 assert(mirror.get_surface_override_material(0)==tx.material_cache[new_material.get_instance_id()])
 assert(mirror.get_surface_override_material(0).get_shader_parameter("amount")==.12)
 assert(source.material_override==new_material and new_material.shader.code==CODE and new_material.get_shader_parameter("amount")==.12)
 source.free();tx.sync();assert(not tx.mirrors.has(key) and tx.material_cache.is_empty() and tx._uniform_values.is_empty())
 base_material_values(tx)
 await geometry_lifecycle(tx,view,scene)
 zero_layer_lifecycle(tx,scene)
 prepared_mesh_lifecycle(tx,scene)
 prepared_capture_handoff()
 dormant_material_lifecycle(tx,scene)
 print("TRANSMISSION_SYNC_CACHE_PASS uniforms/null/texture/next-pass/shader edits, source immutability, hidden reveal and free cleanup")
 tx.queue_free();view.queue_free();quit()

func prepared_capture_handoff():
 var tx := Transmission.new()
 root.add_child(tx)
 var original = material()
 original.set_shader_parameter("amount", 0.12)
 tx.prepare_surface_material(original)
 var id: int = original.get_instance_id()
 var warm: Material = tx.material_cache[id]
 var color: Material
 if tx.radiance_capture != null:
  color = tx.radiance_capture.material_cache[id]
  assert(tx.radiance_capture.transmission_view == null)
 assert(tx.transmission_view == null)
 var view := SubViewport.new()
 view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
 root.add_child(view)
 var scene := Node3D.new()
 view.add_child(scene)
 var source := MeshInstance3D.new()
 source.mesh = QuadMesh.new()
 source.material_override = original
 scene.add_child(source)
 original.set_shader_parameter("amount", 0.71)
 tx.setup(view, scene, null, false)
 tx.sync()
 var key := source.get_instance_id()
 assert(tx.mirrors[key].get_surface_override_material(0) == warm)
 assert(is_equal_approx(warm.get_shader_parameter("amount"), 0.71))
 if color != null:
  assert(tx.radiance_capture.mirrors[key].get_surface_override_material(0) == color)
  assert(is_equal_approx(color.get_shader_parameter("amount"), 0.71))
 tx.free()
 assert(view.render_target_update_mode == SubViewport.UPDATE_ALWAYS)
 view.free()

func dormant_material_lifecycle(tx: Transmission, scene: Node3D) -> void:
 var source := MeshInstance3D.new()
 source.mesh = QuadMesh.new()
 source.material_override = material()
 var id := source.material_override.get_instance_id()
 tx.prepare_surface_material(source.material_override, true)
 var warmed: Material = tx.material_cache[id]
 for frame in 3:tx.sync()
 assert(tx.material_cache[id] == warmed)
 source.material_override.set_shader_parameter("amount", 0.42)
 scene.add_child(source)
 tx.sync()
 assert(tx.mirrors[source.get_instance_id()].get_surface_override_material(0) == warmed)
 assert(is_equal_approx(warmed.get_shader_parameter("amount"), 0.42))
 assert(not tx._prepared_material_sources.has(id))
 source.free()
 tx.sync()
 assert(not tx.material_cache.has(id))
 var abandoned: Material = material()
 id = abandoned.get_instance_id()
 tx.prepare_surface_material(abandoned, true)
 abandoned = null
 tx.sync()
 assert(not tx.material_cache.has(id))

func prepared_mesh_lifecycle(tx,scene):
 var source := MeshInstance3D.new()
 var mesh := ArrayMesh.new()
 source.mesh = mesh
 source.material_override = material()
 Transmission.register_fixed_shader_inputs(source)
 scene.add_child(source)
 tx.sync()
 var key := source.material_override.get_instance_id()
 assert(tx.material_cache.has(key) and mesh.get_surface_count() == 0)
 var prepared: Material = tx.material_cache[key]
 mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, QuadMesh.new().get_mesh_arrays())
 tx.sync()
 assert(tx.mirrors[source.get_instance_id()].get_surface_override_material(0) == prepared)
 source.free()
 tx.sync()
 assert(not tx.material_cache.has(key))

func zero_layer_lifecycle(tx,scene):
 var source:=MeshInstance3D.new()
 source.mesh=QuadMesh.new()
 source.material_override=material()
 source.layers=0
 scene.add_child(source);tx.sync()
 var id:=source.get_instance_id()
 assert(not tx.mirrors.has(id))
 assert(tx.geometry_from_latest_sync(scene).has(source),"Independent captures still need the source geometry")
 source.layers=2;tx.sync()
 var mirror:MeshInstance3D=tx.mirrors[id]
 assert(mirror.visible and mirror.layers==2 and mirror.mesh==source.mesh)
 source.layers=0;tx.sync()
 assert(tx.mirrors[id]==mirror and not mirror.visible)
 var replacement:=BoxMesh.new()
 var updated:ShaderMaterial=material()
 updated.set_shader_parameter("amount",.8)
 source.mesh=replacement;source.material_override=updated;source.position=Vector3(0,1,2)
 tx.sync()
 assert(mirror.mesh!=replacement and not tx.material_cache.has(updated.get_instance_id()))
 source.layers=4;tx.sync()
 assert(tx.mirrors[id]==mirror and mirror.visible and mirror.layers==4)
 assert(mirror.mesh==replacement and mirror.global_transform==source.global_transform)
 assert(mirror.get_surface_override_material(0).get_shader_parameter("amount")==.8)
 source.free();tx.sync()
 assert(not tx.mirrors.has(id))
 print("TRANSMISSION_ZERO_LAYER_PASS initial skip, hidden resync, restored layer and mirror lifetime")
func geometry_lifecycle(tx,view,scene):
 # Begin from a settled cache, then mutate the source hierarchy in place.
 tx.sync();await process_frame;tx.sync();tx.sync()
 var parent=Node3D.new();scene.add_child(parent)
 var mesh=MeshInstance3D.new();mesh.mesh=QuadMesh.new();parent.add_child(mesh)
 var id=mesh.get_instance_id();tx.sync();assert(tx.mirrors.has(id))
 tx.sync();await process_frame;tx.sync();tx.sync()
 assert(not tx._geometry_dirty)
 parent.visible=false;tx.sync();assert(not tx.mirrors[id].visible)
 mesh.position=Vector3(2,3,4);parent.position=Vector3(1,0,0)
 parent.visible=true;tx.sync()
 assert(tx.mirrors[id].visible and tx.mirrors[id].global_transform==mesh.global_transform)
 var nested=SubViewport.new();scene.add_child(nested)
 var rtt_mesh=MeshInstance3D.new();rtt_mesh.mesh=QuadMesh.new();nested.add_child(rtt_mesh)
 tx.sync();assert(not tx.mirrors.has(rtt_mesh.get_instance_id()))
 var cached_geometry=tx.geometry_from_latest_sync(scene)
 var independent_node=Node.new();root.add_child(independent_node)
 var unrelated=MeshInstance3D.new();independent_node.add_child(unrelated)
 var another_rtt_mesh=MeshInstance3D.new();nested.add_child(another_rtt_mesh)
 assert(not tx._geometry_dirty)
 tx.sync()
 assert(is_same(tx.geometry_from_latest_sync(scene),cached_geometry),"Independent trees and nested RTTs keep the source collection")
 independent_node.free()
 # Preserve depth-first order within and across branches.
 var sibling=MeshInstance3D.new();sibling.mesh=QuadMesh.new();parent.add_child(sibling)
 var other_branch=Node3D.new();scene.add_child(other_branch)
 var cousin=MeshInstance3D.new();cousin.mesh=QuadMesh.new();other_branch.add_child(cousin)
 tx.sync();assert(tx.geometry_from_latest_sync(scene)==[mesh,sibling,cousin])
 parent.move_child(sibling,0);scene.move_child(other_branch,0)
 tx.sync();assert(tx.geometry_from_latest_sync(scene)==[cousin,sibling,mesh])
 mesh.reparent(other_branch);tx.sync()
 assert(tx.geometry_from_latest_sync(scene)==[cousin,mesh,sibling])
 mesh.reparent(parent);sibling.free();other_branch.free();tx.sync()
 # Reparent a previously mirrored node into an independent RTT and back.
 mesh.reparent(nested);tx.sync();assert(not tx.mirrors.has(id))
 mesh.reparent(parent);tx.sync();assert(tx.mirrors.has(id))
 var geometry_changes={"sorting_offset":2.5,"sorting_use_aabb_center":false,"custom_aabb":AABB(Vector3(-2,-2,-2),Vector3(4,4,4)),"extra_cull_margin":3.0,"transparency":.3,"visibility_range_begin":2.0,"visibility_range_end":50.0,"visibility_range_begin_margin":1.0,"visibility_range_end_margin":4.0,"visibility_range_fade_mode":GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF,"ignore_occlusion_culling":true}
 for prop in geometry_changes:
  mesh.set(prop,geometry_changes[prop]);tx.sync()
  assert(tx.mirrors[id].get(prop)==mesh.get(prop),str(prop))
 var other=Node3D.new();view.add_child(other)
 mesh.reparent(other);tx.sync();assert(not tx.mirrors.has(id))
 tx.setup(view,other);tx.sync();assert(tx.mirrors.has(id) and tx.mirrors.size()==1)
 tx.setup(view,scene);tx.sync();assert(not tx.mirrors.has(id))
 mesh.reparent(parent);tx.sync();assert(tx.mirrors.has(id))
 mesh.free();tx.sync();assert(not tx.mirrors.has(id))
 # Signal subscription belongs to the node's tree lifetime, including re-entry.
 var callback=Callable(tx,"_mark_geometry_dirty")
 assert(scene.child_order_changed.is_connected(callback))
 root.remove_child(tx)
 assert(not scene.child_order_changed.is_connected(callback) and tx._watched_geometry_root==null)
 assert(tx._geometry_branches.is_empty())
 root.add_child(tx);tx.sync()
 assert(scene.child_order_changed.is_connected(callback))
 var fresh=MeshInstance3D.new();fresh.mesh=QuadMesh.new();parent.add_child(fresh)
 tx.sync();assert(tx.mirrors.has(fresh.get_instance_id()))
 tx.sync();await process_frame;tx.sync();tx.sync()
 root.remove_child(tx);assert(not scene.child_order_changed.is_connected(callback))
 root.add_child(tx);tx.sync();assert(tx.mirrors.has(fresh.get_instance_id()),"Re-entering tree must rebuild cleared geometry list")
 fresh.free();tx.sync();assert(tx.mirrors.is_empty())
 print("TRANSMISSION_GEOMETRY_CACHE_PASS add/free/reparent/RTT/ancestor visibility/root replacement/signal lifecycle")
func base_material_values(tx):
 var source=StandardMaterial3D.new()
 var texture=GradientTexture1D.new()
 for i in 8:
  source.transparency=i%4
  source.blend_mode=i%5
  source.albedo_color=Color(.2+i*.05,.7,.4,.25+i*.07)
  source.albedo_texture=texture if i%2 else null
  source.emission_enabled=i%2==1
  source.emission=Color(.2,.3,.7)
  source.normal_enabled=i%2==0
  source.normal_scale=i*.1
  source.roughness=i*.1
  source.metallic=i*.1
  source.cull_mode=i%3
  source.uv1_scale=Vector3.ONE*(i+1)
  tx._material_seen.clear()
  var mirrored=tx.transmission_material(source)
  assert(mirrored!=source)
  assert(mirrored.albedo_texture==source.albedo_texture)
  assert(mirrored.shading_mode==BaseMaterial3D.SHADING_MODE_UNSHADED and not mirrored.emission_enabled)
  var color=source.albedo_color if source.blend_mode==BaseMaterial3D.BLEND_MODE_MUL else Color(0,0,0,source.albedo_color.a)
  if source.blend_mode==BaseMaterial3D.BLEND_MODE_MUL and preload("res://scripts/legacy_color_domain.gd").enabled():
   var linear=color.srgb_to_linear()
   color=Color(linear.r*2,linear.g*2,linear.b*2,color.a).linear_to_srgb()
  assert(mirrored.albedo_color==color)
  for property in source.get_property_list():
   if (int(property.usage)&PROPERTY_USAGE_STORAGE)==0 or property.name in ["next_pass","resource_path","resource_name","script","shading_mode","emission_enabled","albedo_color"]:continue
   assert(mirrored.get(property.name)==source.get(property.name),str(property.name))
  assert(source.shading_mode==BaseMaterial3D.SHADING_MODE_PER_PIXEL)
  assert(source.emission_enabled==(i%2==1))
 # Explicit invalidation must rebuild names without losing values.
 source.notify_property_list_changed();tx._material_seen.clear()
 assert(tx.transmission_material(source).roughness==source.roughness)
 print("TRANSMISSION_BASE_MATERIAL_PASS dynamic storage properties, flags, textures and source immutability")
