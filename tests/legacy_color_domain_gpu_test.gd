extends SceneTree
## Real GPU numeric/pixel regression. Requires the protected embedded launcher;
## refuses Dummy/headless and ordinary windowed launches. Not an FPS benchmark.
const Domain = preload("res://scripts/legacy_color_domain.gd")
var targets: Array = []
var cases: Array = []
var errors: Array = []
var canvas: SubViewport
var output: String
var paired_nodes:Array=[]
var fading_label:Label3D

func _initialize():
 call_deferred("run")

func require(ok: bool, message: String):
 if not ok:
  errors.append(message)
  push_error("LEGACY_COLOR_GPU_FAIL " + message)

func plane(view: SubViewport, value: Color, mode: String, order: int, texture: Texture2D = null):
 var shader := Shader.new()
 shader.code = """shader_type spatial;
#include "res://shaders/legacy_color_domain.gdshaderinc"
#include "res://original_board/shaders/source_backend_color.gdshaderinc"
render_mode unshaded, cull_disabled, fog_disabled, __MODE__;
uniform vec4 tint LEGACY_COLOR_VALUE = vec4(1.0);
uniform sampler2D _MainTex : LEGACY_SOURCE_COLOR filter_nearest;
void fragment() { ALBEDO=source_backend_inverse(__RGB__); __ALPHA__ }
""".replace("__MODE__", mode).replace("__RGB__", "texture(_MainTex,UV).rgb" if texture != null else "tint.rgb").replace("__ALPHA__", "" if mode == "depth_draw_opaque" else "ALPHA=LEGACY_COVERAGE(tint.a);")
 if view.get_meta("bounded_capture",false):shader.code=Domain.capture_shader_code(shader.code)
 var material := ShaderMaterial.new()
 material.shader = shader
 material.render_priority = order
 material.set_shader_parameter("tint", value)
 if texture != null: material.set_shader_parameter("_MainTex", texture)
 var mesh := MeshInstance3D.new()
 mesh.mesh = QuadMesh.new()
 mesh.mesh.size = Vector2(2, 2)
 mesh.position.z = order * 0.01
 mesh.material_override = material
 view.add_child(mesh)

func target(label: String, expected: Color, bounded: bool = false, clear: Color = Color.BLACK) -> SubViewport:
 var view := SubViewport.new()
 view.size = Vector2i(24, 24)
 view.own_world_3d = true
 view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
 if bounded:Domain.configure_capture(view)
 else:Domain.configure(view)
 view.set_meta("bounded_capture",bounded)
 root.add_child(view)
 var camera := Camera3D.new()
 camera.position.z = 2
 camera.projection = Camera3D.PROJECTION_ORTHOGONAL
 camera.size = 2
 camera.environment = Environment.new()
 camera.environment.background_mode = Environment.BG_COLOR
 if bounded:Domain.configure_capture_environment(camera.environment,clear)
 else:camera.environment.background_color = Domain.clear_color(clear)
 view.add_child(camera)
 var display := TextureRect.new()
 display.position.x = targets.size() * 24
 display.size = Vector2(24, 24)
 display.texture = view.get_texture()
 if bounded:
  var material:=ShaderMaterial.new()
  material.shader=preload("res://shaders/native_combat_r2t_combine.gdshader")
  material.set_shader_parameter("_MainTex",view.get_texture())
  material.set_shader_parameter("_AlphaTex",view.get_texture())
  material.set_shader_parameter("_LegacyBoundedCapture",Domain.enabled())
  display.material=material
 canvas.add_child(display)
 targets.append(view)
 cases.append({"case": label, "expected": [expected.r, expected.g, expected.b]})
 return view

func inspect_shaders(directory: String) -> int:
 var count := 0
 for filename in DirAccess.get_files_at(directory):
  if not filename.ends_with(".gdshader"): continue
  var shader: Shader = load(directory.path_join(filename))
  require(shader != null, "load " + filename)
  if shader != null:
   shader.get_shader_uniform_list() # Forces shader-language validation on RD/GL.
   count += 1
 return count

func pair_world(view:SubViewport, background=null):
 var display:TextureRect=canvas.get_child(canvas.get_child_count()-1)
 if background!=null:
  var clear:=ColorRect.new();clear.position=display.position;clear.size=display.size;clear.color=background
  canvas.add_child(clear);canvas.move_child(clear,display.get_index())
  var copy:=BackBufferCopy.new();copy.copy_mode=BackBufferCopy.COPY_MODE_VIEWPORT
  canvas.add_child(copy);canvas.move_child(copy,display.get_index())
 var pair=preload("res://scripts/native_combat_transmission.gd").new()
 root.add_child(pair);pair.setup(view,view)
 display.material=pair.make_composite_material()
 display.texture=pair.get_color_texture()
 display.modulate=Color(1,1,1,2)
 paired_nodes.append(pair)

func builtin_plane(view:SubViewport,lit:bool):
 var material:=StandardMaterial3D.new()
 material.shading_mode=BaseMaterial3D.SHADING_MODE_PER_PIXEL if lit else BaseMaterial3D.SHADING_MODE_UNSHADED
 material.albedo_color=Domain.clear_color(Color(.25,.5,.75))
 material.cull_mode=BaseMaterial3D.CULL_DISABLED
 material.metallic_specular=0
 var mesh:=MeshInstance3D.new();mesh.mesh=QuadMesh.new();mesh.mesh.size=Vector2(2,2)
 mesh.material_override=material;view.add_child(mesh)
 if lit:
  var environment:Environment=view.get_camera_3d().environment
  environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
  environment.ambient_light_color=Color.WHITE;environment.ambient_light_energy=1
  environment.ambient_light_sky_contribution=0
 return material

func run():
 var args := OS.get_cmdline_user_args()
 if DisplayServer.get_name() != "embedded" or OS.get_environment("GUARD_READY_PATH").is_empty():
  push_error("Use the fail-closed guard + monitor + embedded launcher documented in ci/mobile-visual-restoration.md")
  quit(2)
  return
 if args.is_empty() or not args[0].is_absolute_path():
  push_error("Expected an absolute output prefix")
  quit(2)
  return
 output = args[0]
 # Direction/ST/SH are numeric vectors. Marking them as Color silently loses
 # serialized Vector4 overrides during scene instantiation on RD.
 var board_material: ShaderMaterial = load("res://scenes/board/phone/materials/419e7cc0b5941b24.tres")
 board_material.shader.get_shader_uniform_list()
 var direction = board_material.get_shader_parameter("_MainLightPosition")
 require(direction is Vector4,"serialized light direction keeps Vector4 type")
 if direction is Vector4:
  require(direction.is_equal_approx(Vector4(.5749193,.7460574,.33595565,0)),"serialized light direction survives shader hints")
 require(board_material.get_shader_parameter("_MainTex_ST") is Vector4,"texture transform keeps Vector4 type")
 canvas = SubViewport.new()
 canvas.disable_3d = true
 canvas.transparent_bg = true # Explicit zero background for C + T * background.
 canvas.size = Vector2i(720, 24)
 canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS
 root.add_child(canvas)
 plane(target("Color_uniform_and_numeric_mask", Color(.25,.5,.75)), Color(.25,.5,.75,1), "depth_draw_opaque", 0)
 var tex_image := Image.create(1,1,false,Image.FORMAT_RGBA8)
 tex_image.fill(Color(.25,.5,.75))
 plane(target("encoded_texture",tex_image.get_pixel(0,0)),Color.WHITE,"depth_draw_opaque",0,ImageTexture.create_from_image(tex_image))
 var alpha := target("alpha_overlap",Color(.3,.4,.5))
 plane(alpha,Color(.2,.3,.4),"depth_draw_opaque",0)
 plane(alpha,Color(.6,.7,.8,.25),"blend_mix,depth_draw_never",1)
 var add := target("add_overlap",Color(.35,.35,.35))
 plane(add,Color(.2,.2,.2),"depth_draw_opaque",0)
 plane(add,Color(.3,.3,.3,.5),"blend_add,depth_draw_never",1)
 var mul := target("multiply_overlap",Color(.2,.2,.2))
 plane(mul,Color(.4,.4,.4),"depth_draw_opaque",0)
 plane(mul,Color(.5,.5,.5,1),"blend_mul,depth_draw_never",1)
 var over_alpha := target("UNorm_source_alpha_above_one",Color(.6,.6,.6))
 plane(over_alpha,Color(.2,.2,.2),"depth_draw_opaque",0)
 plane(over_alpha,Color(.6,.6,.6,2),"blend_mix,depth_draw_never",1)
 var source_rgb := target("UNorm_source_RGB_above_one",Color(.5,.5,.5))
 plane(source_rgb,Color(0,0,0),"depth_draw_opaque",0)
 plane(source_rgb,Color(1.5,1.5,1.5,1),"blend_add,depth_draw_never",1)
 plane(source_rgb,Color(.5,.5,.5,1),"blend_mul,depth_draw_never",2)
 var bright := target("KNOWN_RESIDUAL_saturating_add_then_multiply",Color(.8,.8,.8) if Domain.enabled() else Color(.5,.5,.5))
 plane(bright,Color(.8,.8,.8),"depth_draw_opaque",0)
 plane(bright,Color(.8,.8,.8,1),"blend_add,depth_draw_never",1)
 plane(bright,Color(.5,.5,.5,1),"blend_mul,depth_draw_never",2)
 # The production bounded-capture path must also match destination saturation,
 # unlike the independently retained HDR-world counterexample above.
 plane(target("bounded_Color_uniform",Color(.25,.5,.75),true),Color(.25,.5,.75),"depth_draw_opaque",0)
 plane(target("bounded_encoded_texture",tex_image.get_pixel(0,0),true),Color.WHITE,"depth_draw_opaque",0,ImageTexture.create_from_image(tex_image))
 target("bounded_numeric_clear",Color(.25,.5,.75),true,Color(.25,.5,.75))
 var bounded_alpha:=target("bounded_alpha_overlap",Color(.3,.4,.5),true)
 plane(bounded_alpha,Color(.2,.3,.4),"depth_draw_opaque",0)
 plane(bounded_alpha,Color(.6,.7,.8,.25),"blend_mix,depth_draw_never",1)
 var bounded_add:=target("bounded_add_overlap",Color(.35,.35,.35),true)
 plane(bounded_add,Color(.2,.2,.2),"depth_draw_opaque",0)
 plane(bounded_add,Color(.3,.3,.3,.5),"blend_add,depth_draw_never",1)
 var bounded_mul:=target("bounded_multiply_overlap",Color(.2,.2,.2),true)
 plane(bounded_mul,Color(.4,.4,.4),"depth_draw_opaque",0)
 plane(bounded_mul,Color(.5,.5,.5),"blend_mul,depth_draw_never",1)
 var bounded_alpha_range:=target("bounded_source_alpha_above_one",Color(.6,.6,.6),true)
 plane(bounded_alpha_range,Color(.2,.2,.2),"depth_draw_opaque",0)
 plane(bounded_alpha_range,Color(.6,.6,.6,2),"blend_mix,depth_draw_never",1)
 var bounded_rgb_range:=target("bounded_source_RGB_above_one",Color(.5,.5,.5),true)
 plane(bounded_rgb_range,Color.BLACK,"depth_draw_opaque",0)
 plane(bounded_rgb_range,Color(1.5,1.5,1.5),"blend_add,depth_draw_never",1)
 plane(bounded_rgb_range,Color(.5,.5,.5),"blend_mul,depth_draw_never",2)
 var bounded_bright:=target("bounded_saturating_add_then_multiply",Color(.5,.5,.5),true)
 plane(bounded_bright,Color(.8,.8,.8),"depth_draw_opaque",0)
 plane(bounded_bright,Color(.8,.8,.8),"blend_add,depth_draw_never",1)
 plane(bounded_bright,Color(.5,.5,.5),"blend_mul,depth_draw_never",2)
 var world_bright:=target("paired_world_saturating_add_then_multiply",Color(.5,.5,.5))
 plane(world_bright,Color(.8,.8,.8),"depth_draw_opaque",0)
 plane(world_bright,Color(.8,.8,.8),"blend_add,depth_draw_never",1)
 plane(world_bright,Color(.5,.5,.5),"blend_mul,depth_draw_never",2)
 pair_world(world_bright)
 var world_alpha:=target("paired_world_alpha_overlap",Color(.3,.4,.5))
 plane(world_alpha,Color(.2,.3,.4),"depth_draw_opaque",0)
 plane(world_alpha,Color(.6,.7,.8,.25),"blend_mix,depth_draw_never",1)
 pair_world(world_alpha)
 var world_multiply:=target("paired_world_multiply",Color(.2,.2,.2))
 plane(world_multiply,Color(.4,.4,.4),"depth_draw_opaque",0)
 plane(world_multiply,Color(.5,.5,.5),"blend_mul,depth_draw_never",1)
 pair_world(world_multiply)
 var world_builtin:=target("paired_builtin_unshaded",Color(.25,.5,.75))
 var unshaded_material=builtin_plane(world_builtin,false)
 var original_tint:Color=unshaded_material.albedo_color
 pair_world(world_builtin)
 var world_lit:=target("paired_builtin_ambient_lit",Color(.25,.5,.75))
 builtin_plane(world_lit,true);pair_world(world_lit)
 var transmitted_mix:=target("paired_transparent_over_colored_background",Color(.45,.525,.6))
 plane(transmitted_mix,Color(.6,.6,.6,.25),"blend_mix,depth_draw_never",1)
 pair_world(transmitted_mix,Color(.4,.5,.6))
 var transmitted_multiply:=target("paired_multiply_colored_background",Color(.2,.25,.3))
 plane(transmitted_multiply,Color(.5,.5,.5),"blend_mul,depth_draw_never",1)
 pair_world(transmitted_multiply,Color(.4,.5,.6))
 for fading in [false,true]:
  var label_view:=target("paired_Label3D_fade_rebuild" if fading else "paired_Label3D_numeric_color",Color(.125,.25,.375) if fading else Color(.25,.5,.75))
  var label:=Label3D.new();label.text="█";label.font_size=48;label.pixel_size=.04
  label.outline_size=2;label.outline_modulate=Color.BLACK;label.outline_render_priority=-1
  label.modulate=Color(.25,.5,.75)
  Domain.configure_label(label);label_view.add_child(label)
  pair_world(label_view)
  if fading:fading_label=label
 var underflow:=target("paired_world_subtract_underflow_then_add",Color(.5,.5,.5))
 plane(underflow,Color(.2,.2,.2),"depth_draw_opaque",0)
 plane(underflow,Color(.8,.8,.8),"blend_sub,depth_draw_never",1)
 plane(underflow,Color(.5,.5,.5),"blend_add,depth_draw_never",2)
 pair_world(underflow)
 var aa_view:=SubViewport.new();aa_view.size=Vector2i(24,24);aa_view.disable_3d=true
 aa_view.use_hdr_2d=Domain.enabled();aa_view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
 root.add_child(aa_view);targets.append(aa_view)
 var background:=ColorRect.new();background.size=Vector2(24,24)
 var background_material:=ShaderMaterial.new();background_material.shader=Shader.new()
 background_material.shader.code="shader_type canvas_item;render_mode blend_disabled;void fragment(){COLOR=vec4(.4,.5,.6,1.0);}"
 background.material=background_material;aa_view.add_child(background)
 var aa_quad:=ColorRect.new();aa_quad.size=Vector2(24,24)
 var aa_material:=ShaderMaterial.new();aa_material.shader=preload("res://assets/native_turn_banner/shaders/final_aa_gradient.gdshader")
 aa_material.set_shader_parameter("legacy_text_texture",ImageTexture.create_from_image(tex_image))
 aa_material.set_shader_parameter("aa_offset",Vector2.ZERO);aa_quad.material=aa_material;aa_view.add_child(aa_quad)
 var aa_display:=TextureRect.new();aa_display.position.x=27*24;aa_display.size=Vector2(24,24)
 aa_display.texture=aa_view.get_texture();canvas.add_child(aa_display)
 var expected_aa:Color=tex_image.get_pixel(0,0)
 cases.append({"case":"Canvas_AA_four_tap_alpha_above_one","expected":[expected_aa.r,expected_aa.g,expected_aa.b]})
 for shadow in [false,true]:
  var color_view:=SubViewport.new();color_view.size=Vector2i(24,24);color_view.disable_3d=true
  color_view.use_hdr_2d=Domain.enabled();color_view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
  root.add_child(color_view);targets.append(color_view)
  var quad:=ColorRect.new();quad.size=Vector2(24,24)
  var material:=ShaderMaterial.new()
  if shadow:
   material.shader=preload("res://assets/native_turn_banner/shaders/source_text_shadow.gdshader")
   material.set_shader_parameter("shadow_color",Color(.1,.2,.3,.5))
   var destination:=Image.create(1,1,false,Image.FORMAT_RGBA8);destination.fill(Color(.4,.5,.6))
   material.set_shader_parameter("destination_texture",ImageTexture.create_from_image(destination))
   var sampled:Color=destination.get_pixel(0,0)
   cases.append({"case":"Canvas_shadow_numeric_Color","expected":[sampled.r*.55,sampled.g*.6,sampled.b*.65]})
  else:
   material.shader=preload("res://assets/native_turn_banner/shaders/final_aa_gradient.gdshader")
   material.set_shader_parameter("legacy_text_texture",ImageTexture.create_from_image(tex_image))
   material.set_shader_parameter("upper_color",Color(.7,.6,.2))
   material.set_shader_parameter("lower_color",Color(.7,.6,.2))
   material.set_shader_parameter("aa_offset",Vector2.ZERO)
   cases.append({"case":"Canvas_AA_numeric_gradient_Color","expected":[expected_aa.r*.7,expected_aa.g*.6,expected_aa.b*.2]})
  quad.material=material;color_view.add_child(quad)
  var display:=TextureRect.new();display.position.x=(cases.size()-1)*24;display.size=Vector2(24,24)
  display.texture=color_view.get_texture();canvas.add_child(display)
 var shader_count := 0
 for directory in ["res://shaders","res://original_board/shaders","res://assets/native_cards","res://assets/native_cards/source_materials","res://assets/native_turn_banner","res://assets/native_turn_banner/shaders","res://assets/native_turn_burst"]:
  shader_count += inspect_shaders(directory)
 for i in 12:
  if i==6:fading_label.modulate.a=.5
  for pair in paired_nodes:pair.sync()
  await process_frame
 await RenderingServer.frame_post_draw
 require(unshaded_material.albedo_color==original_tint,"bounded mirrors preserve source built-in tint")
 for pair in paired_nodes:
  pair.sync()
  require(pair.warnings.is_empty(),"paired transmission warnings")
  if pair.radiance_capture!=null:require(pair.radiance_capture.warnings.is_empty(),"paired radiance warnings")
 var pixels := canvas.get_texture().get_image()
 for i in cases.size():
  var value: Color = pixels.get_pixel(i*24+12,12)
  var expected: Array = cases[i].expected
  var delta := maxf(absf(value.r-expected[0]),maxf(absf(value.g-expected[1]),absf(value.b-expected[2])))
  cases[i].observed = [value.r,value.g,value.b]
  cases[i].max_error = delta
  require(delta <= 3.0/255.0, str(cases[i]))
 require(pixels.save_png(output+".png") == OK,"save image")
 var file := FileAccess.open(output+".json",FileAccess.WRITE)
 file.store_string(JSON.stringify({"renderer":RenderingServer.get_current_rendering_method(),"shader_resources_checked":shader_count,"cases":cases,"errors":errors},"  "))
 file.close()
 print("LEGACY_COLOR_GPU_", "PASS" if errors.is_empty() else "FAIL", " shaders=",shader_count)
 for view in targets: view.queue_free()
 for pair in paired_nodes:pair.queue_free()
 canvas.queue_free()
 await process_frame
 quit(0 if errors.is_empty() else 1)
