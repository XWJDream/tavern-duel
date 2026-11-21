extends SceneTree
## CPU lifecycle/source-isolation checks. Pixel semantics have a separate GPU test.
const Domain=preload("res://scripts/legacy_color_domain.gd")
const Transmission=preload("res://scripts/native_combat_transmission.gd")
const CODE="shader_type spatial; render_mode unshaded; uniform float tint=0.2; void fragment(){ALBEDO=vec3(tint);ALPHA=0.5;}"

func _initialize():call_deferred("run")

func run():
 var view:=SubViewport.new();view.size=Vector2i(128,128)
 view.render_target_update_mode=SubViewport.UPDATE_ALWAYS;root.add_child(view)
 var scene:=Node3D.new();view.add_child(scene)
 var camera:=Camera3D.new();scene.add_child(camera);camera.current=true
 var environment:=Environment.new();environment.background_mode=Environment.BG_COLOR
 environment.background_color=Domain.clear_color(Color(.2,.3,.4))
 environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
 environment.ambient_light_energy=.3;camera.environment=environment
 var light:=DirectionalLight3D.new();light.light_energy=.7;scene.add_child(light)
 var mesh:=MeshInstance3D.new();mesh.mesh=QuadMesh.new();scene.add_child(mesh)
 var source:=StandardMaterial3D.new();source.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
 source.albedo_color=Color(.3,.4,.5,.6);mesh.material_override=source
 var pair:=Transmission.new();root.add_child(pair);pair.setup(view,scene)
 if Domain.enabled():
  assert(pair.radiance_capture!=null and view.render_target_update_mode==SubViewport.UPDATE_DISABLED)
  var capture=pair.radiance_capture
  var label_transport:=Callable(capture,"_sync_label_transport")
  assert(RenderingServer.frame_pre_draw.is_connected(label_transport))
  assert(not capture.transmission_view.use_hdr_2d and not pair.transmission_view.use_hdr_2d)
  var material=capture.material_cache[source.get_instance_id()]
  assert(material is StandardMaterial3D and material!=source)
  var original_color:=source.albedo_color
  assert(material.albedo_color!=original_color and source.albedo_color==original_color)
  assert(is_equal_approx(capture._environment.ambient_light_energy,.6))
  assert(is_equal_approx(capture._light_mirrors[light.get_instance_id()].node.light_energy,1.4))
  # Native environment setters emit no Resource.changed; polling must see them.
  environment.ambient_light_energy=.45;environment.tonemap_exposure=.8
  light.light_energy=.4;light.position=Vector3(1,2,3)
  source.shading_mode=BaseMaterial3D.SHADING_MODE_PER_PIXEL
  source.emission_enabled=true;source.emission_energy_multiplier=.3
  pair.sync()
  assert(is_equal_approx(capture._environment.ambient_light_energy,.9))
  assert(is_equal_approx(capture._environment.tonemap_exposure,.4))
  assert(is_equal_approx(capture._light_mirrors[light.get_instance_id()].node.light_energy,.8))
  assert(capture._light_mirrors[light.get_instance_id()].node.global_transform==light.global_transform)
  assert(material.albedo_color==source.albedo_color and is_equal_approx(material.emission_energy_multiplier,.6))
  assert(source.albedo_color==original_color and is_equal_approx(source.emission_energy_multiplier,.3))
  assert(is_equal_approx(light.light_energy,.4) and is_equal_approx(environment.ambient_light_energy,.45))
  var shader_material:=ShaderMaterial.new();shader_material.shader=Shader.new()
  shader_material.shader.code=CODE;shader_material.set_shader_parameter("tint",.7)
  mesh.material_override=shader_material;pair.sync()
  var shader_copy=capture.material_cache[shader_material.get_instance_id()]
  var transmission_copy=pair.material_cache[shader_material.get_instance_id()]
  assert(shader_copy.shader!=shader_material.shader and shader_material.shader.code==CODE)
  assert(shader_copy!=transmission_copy and shader_copy.shader!=transmission_copy.shader)
  assert(shader_copy.get_shader_parameter("tint")==.7 and transmission_copy.get_shader_parameter("tint")==.7)
  shader_material.set_shader_parameter("tint",.4);pair.sync()
  assert(shader_copy.get_shader_parameter("tint")==.4 and transmission_copy.get_shader_parameter("tint")==.4)
  shader_material.set_shader_parameter("tint",.6);capture.sync()
  assert(shader_copy.get_shader_parameter("tint")==.6 and transmission_copy.get_shader_parameter("tint")==.4)
  pair.sync()
  assert(shader_copy.get_shader_parameter("tint")==.6 and transmission_copy.get_shader_parameter("tint")==.6)
  var next:=ShaderMaterial.new();next.shader=shader_material.shader
  next.set_shader_parameter("tint",.9);shader_material.next_pass=next
  pair.sync()
  assert(shader_copy.next_pass!=transmission_copy.next_pass)
  assert(shader_copy.next_pass.get_shader_parameter("tint")==.9 and transmission_copy.next_pass.get_shader_parameter("tint")==.9)
  shader_material.next_pass=null;shader_material.set_shader_parameter("tint",null);pair.sync()
  assert(shader_copy.next_pass==null and transmission_copy.next_pass==null)
  var default_tint=shader_material.get_shader_parameter("tint")
  assert(shader_copy.get_shader_parameter("tint")==default_tint and transmission_copy.get_shader_parameter("tint")==default_tint)
  assert(shader_material.shader.code==CODE)
  mesh.custom_aabb=AABB(Vector3.ONE,Vector3.ONE);mesh.position=Vector3(1,2,3);pair.sync()
  for target in [pair.mirrors[mesh.get_instance_id()],capture.mirrors[mesh.get_instance_id()]]:
   assert(target.custom_aabb==mesh.custom_aabb and target.global_transform==mesh.global_transform)
  # A source-root replacement must update C and T and retire old light mirrors.
  var other:=Node3D.new();view.add_child(other)
  var replacement:=MeshInstance3D.new();replacement.mesh=QuadMesh.new();other.add_child(replacement)
  pair.setup(view,other);pair.sync()
  assert(capture.source_root==other and capture.mirrors.size()==1 and capture.mirrors.has(replacement.get_instance_id()))
  assert(capture._light_mirrors.is_empty())
  root.remove_child(pair)
  assert(view.render_target_update_mode==SubViewport.UPDATE_ALWAYS)
  assert(not RenderingServer.frame_pre_draw.is_connected(label_transport))
  root.add_child(pair);pair.sync()
  assert(view.render_target_update_mode==SubViewport.UPDATE_DISABLED)
  assert(RenderingServer.frame_pre_draw.is_connected(label_transport))
  # Replacing the whole viewport restores the old owner's update mode too.
  var another:=SubViewport.new();another.size=Vector2i(64,64)
  another.render_target_update_mode=SubViewport.UPDATE_ONCE;root.add_child(another)
  pair.setup(another);pair.sync()
  assert(view.render_target_update_mode==SubViewport.UPDATE_ALWAYS)
  assert(another.render_target_update_mode==SubViewport.UPDATE_DISABLED)
  assert(capture._environment_source!=environment and capture._environment.background_color==Color(0,0,0,0))
  assert(not capture.camera.current and not pair.camera.current,"A camera-less replacement must not render through the previous camera")
  pair.free();assert(another.render_target_update_mode==SubViewport.UPDATE_ONCE)
  another.queue_free()
 else:
  assert(pair.radiance_capture==null and view.render_target_update_mode==SubViewport.UPDATE_ALWAYS)
  pair.free()
 view.queue_free();await process_frame
 print("BOUNDED_WORLD_LIFECYCLE_PASS source isolation, dynamic materials/lights/environment, root/viewport replacement and tree re-entry")
 quit()
