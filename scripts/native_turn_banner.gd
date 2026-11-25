extends Node
# Original TurnIndicator geometry/UV plus Unity-sampled font57 glyph atlas; Godot renderer, not original runtime.
const BASE='res://assets/native_turn_banner/'
const STAGE_SIZE=Vector2i(3200,1800)
const COVERAGE_SIZE=Vector2i(1024,768)
# Godot SubViewport requires at least 2 pixels per axis. Logical stage layout never shrinks.
const IDLE_STAGE_SIZE=Vector2i(2,2)
const SOURCE_PIXELS_PER_UNIT=900.0/.72
var viewport:SubViewport
var frames=0
var audit={}
var text_targets=[]
var layer_targets={}
var banner_blend_targets={}
var presentation_targets={}
var cached_coverage:SubViewport
var rays_mask_links=[]
var shadow_materials=[]
var display_active=false
var timeline=preload("res://scripts/native_turn_timeline.gd").new()
var fade_materials=[]
var aa_mask_links=[]
var rays
var burst
var screen_sprite:Sprite2D
var font
var native_glyph_bundle={}
var keep_color_target_allocated:bool=false
var _keep_startup_targets := false
func setup(_game):
 viewport=_new_stage_rt(true)
 var root=Node3D.new();root.scale.z=-1;viewport.add_child(root)
 var data=JSON.parse_string(FileAccess.get_file_as_string(BASE+'-8390915935271638251.mesh.json'))
 var arrays=[];arrays.resize(Mesh.ARRAY_MAX);var ps=PackedVector3Array();var uv=PackedVector2Array();var indices=PackedInt32Array()
 for v in data.positions:ps.append(Vector3(v[0],v[1],v[2]))
 for v in data.uvs:uv.append(Vector2(v[0],1-v[1]))
 for sub in data.triangles:
  for t in sub:indices.append_array(PackedInt32Array([t[0],t[2],t[1]]))
 arrays[Mesh.ARRAY_VERTEX]=ps;arrays[Mesh.ARRAY_TEX_UV]=uv;arrays[Mesh.ARRAY_INDEX]=indices
 var mesh=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
 var mi=MeshInstance3D.new();mi.mesh=mesh;root.add_child(mi)
 var mat=ShaderMaterial.new();mat.shader=load('res://assets/native_cards/source_materials/original_opaque_back.gdshader');mat.set_shader_parameter('original_shader_kind',0);mat.set_shader_parameter('main_tex',load(BASE+'-2774723153666027043.png'));mi.material_override=mat
 var cam=Camera3D.new();cam.projection=Camera3D.PROJECTION_ORTHOGONAL;cam.size=float(STAGE_SIZE.x)/SOURCE_PIXELS_PER_UNIT;cam.keep_aspect=Camera3D.KEEP_WIDTH;cam.position=Vector3(0,0,1);cam.current=true;viewport.add_child(cam)
 # Project original local transforms through the explicitly application-owned orthographic mapping.
 # Camera KEEP_WIDTH preserves horizontal width .72; units-to-pixels=900/.72.
 var scale_px=900.0/.72
 var binding=JSON.parse_string(FileAccess.get_file_as_string(BASE+'banner_binding.json'))
 font=load('res://assets/native_cards/OriginalCards/Fonts/GLEI00M_t_Outline__4016971574774461928.ttf')
 var sample_path=BASE+'unity57/glyphs.json'
 if FileAccess.file_exists(sample_path):
  var sample=JSON.parse_string(FileAccess.get_file_as_string(sample_path));var glyphs={}
  for glyph in sample.glyphs:if glyph.available:glyphs[glyph.character]=glyph
  native_glyph_bundle={'sample':sample,'glyphs':glyphs,'atlas':load(BASE+'unity57/atlas_rgba.png')}
 else:
  push_error('Required native Unity57 sample missing; no substitute font rendering.');return
 var canvas=CanvasLayer.new();viewport.add_child(canvas)
 audit={'original_geometry':true,'vertices':ps.size(),'source_prefab':'TurnIndicator','source_build':binding.source_build,'source_base_blend':'One Zero','enemy_banner':false,'text':'你的回合','screen_projection':'application-owned 1250 pixels/local-unit, padded 3200x1800 RT; logical viewport unchanged','layers':[]}
 for entry in binding.layers:_build_text_layer(entry,canvas,scale_px)
 if ResourceLoader.exists('res://scripts/native_turn_rays.gd'):
  rays=load('res://scripts/native_turn_rays.gd').new();rays.setup(viewport,root)
 if ResourceLoader.exists("res://scripts/native_turn_burst.gd"):
  burst=load("res://scripts/native_turn_burst.gd").new();burst.setup(viewport,root)
 _setup_banner_blend(mi,cam)
 # Keeping the HDR target on Metal avoids rebuilding its 3D attachments on
 # each turn. The sprite samples it and the cached coverage directly.
 keep_color_target_allocated=cached_coverage!=null and OS.has_feature("macos") and RenderingServer.get_current_rendering_method()=="mobile" and DisplayServer.get_name()!="headless"
 RenderingServer.frame_pre_draw.connect(_sync_mask_materials)
 screen_sprite=Sprite2D.new();screen_sprite.position=Vector2(800,466);screen_sprite.scale=Vector2(.7,.7);screen_sprite.z_index=90;screen_sprite.visible=false
 var screen_material:=ShaderMaterial.new()
 if keep_color_target_allocated:
  screen_sprite.texture=viewport.get_texture()
  screen_material.shader=preload("res://assets/native_turn_banner/shaders/banner_direct_premul.gdshader")
  screen_material.set_shader_parameter("rgb_rt",viewport.get_texture())
  screen_material.set_shader_parameter("mask_rt",cached_coverage.get_texture())
 else:
  screen_sprite.texture=get_presentation_texture()
  screen_material.shader=preload("res://assets/native_turn_banner/shaders/banner_premul.gdshader")
 screen_sprite.material=screen_material;_game.world_canvas.add_child(screen_sprite)
 # Rays setup enables its parent viewport. All stage passes start dormant.
 _set_banner_redraw(false)

func _process(_delta):
 frames+=1
 if timeline.running:
  _apply_original_timeline(timeline.advance(_delta))

 for target in text_targets:
  if frames==target.freeze_frame:target.viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
 # Text caches warm independently of the animated passes.
func get_presentation_texture() -> Texture2D:
 # Callers that need the composited texture request this before sampling it
 # after a draw. The direct screen path needs only the two source textures.
 if presentation_targets.is_empty():return null
 var merged:SubViewport=presentation_targets.get("merged")
 if merged==null:
  merged=_merge_stage(presentation_targets.coverage)
  presentation_targets.merged=merged
  if display_active:_set_banner_redraw(true)
 return merged.get_texture()

func get_texture():
 # The source framebuffer-alpha view is used for explicit readbacks.
 if not is_instance_valid(viewport):return null
 if banner_blend_targets.is_empty():
  var mask := _build_mask_target(false)
  var merged := _merge_stage(mask)
  banner_blend_targets={'mask':mask,'merged':merged}
  if display_active:_set_banner_redraw(true)
 return banner_blend_targets.merged.get_texture()
func get_audit():
 var result=audit.duplicate(true)
 result.rays=rays.get_audit() if is_instance_valid(rays) else {}
 result.burst=burst.get_audit() if is_instance_valid(burst) else {}
 result.shadow_count=shadow_materials.size();result.display_active=display_active
 result.stage_targets=[];result.stage_pixels=0
 for target in _stage_targets():
  result.stage_targets.append({"id":target.get_instance_id(),"size":target.size,"update_mode":target.render_target_update_mode})
  result.stage_pixels+=target.size.x*target.size.y
 result.stage_lifecycle="Animated targets restore 3200x1800 before display and release to 2x2 while hidden. Mobile coverage is drawn once at native pixel density."
 if keep_color_target_allocated:
  result.stage_lifecycle="Metal Mobile presents the retained 3200x1800 color and cached coverage directly. Requested readback targets release to 2x2 while hidden."
 result.direct_presentation=keep_color_target_allocated
 result.timeline=timeline.get_audit();result.fade_semantics="recursive material _Color.a target, not final opacity"
 return result

func _rgba(d):return Color(d.r,d.g,d.b,d.a)
func _new_rt(size):
 var vp=SubViewport.new();vp.size=size;vp.disable_3d=true;vp.transparent_bg=true;vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS;add_child(vp);return vp
func _new_stage_rt(with_3d:bool):
 var vp=SubViewport.new();vp.size=IDLE_STAGE_SIZE;vp.disable_3d=not with_3d;vp.use_hdr_2d=with_3d and preload("res://scripts/legacy_color_domain.gd").enabled();vp.transparent_bg=true;vp.own_world_3d=with_3d;vp.render_target_update_mode=SubViewport.UPDATE_DISABLED;add_child(vp);return vp
func _build_text_layer(entry,canvas,scale_px):
 var spec=entry.ubertext;var width=float(spec.m_Width);var height=float(spec.m_Height)
 var rt_size=Vector2i(int(spec.m_Resolution),int(spec.m_Resolution*height/width))
 var char_size=float(spec.m_CharacterSize)*.01
 if not native_glyph_bundle.is_empty():char_size=float(native_glyph_bundle.sample.texts[0].characterSize)
 var min_char=float(spec.m_MinCharacterSize)*.01;var steps=0
 var native_bounds=native_glyph_bundle.sample.texts[0].localBounds.m_Extent
 var bounds=Vector2(float(native_bounds.x)*2.0/char_size/.1,float(native_bounds.y)*2.0/char_size/.1)
 var line_height=bounds.y
 while (bounds.x*char_size*.1>width or line_height*char_size*.1>height) and steps<40:
  char_size=maxf(min_char,char_size*.95);steps+=1
 var rgb=_new_rt(rt_size);var mask=_new_rt(rt_size)
 for pass_index in range(2):
  var target=rgb if pass_index==0 else mask
  var clear=ColorRect.new();clear.size=rt_size
  var clear_mat=ShaderMaterial.new();clear_mat.shader=load(BASE+'shaders/clear.gdshader')
  var clear_color=_rgba(spec.m_OutlineColor) if spec.m_Outline else _rgba(spec.m_TextColor)
  if pass_index==1:clear_color=Color(0,0,0,1)
  else:clear_color.a=0
  clear.color=clear_color;clear_mat.set_shader_parameter('clear_rgba',clear_color);clear.material=clear_mat;target.add_child(clear)
  var material=ShaderMaterial.new();material.shader=load(BASE+'shaders/glyph_rtt.gdshader')
  material.set_shader_parameter('outline_enabled',bool(spec.m_Outline));material.set_shader_parameter('outline_texels',spec.m_OutlineSize)
  material.set_shader_parameter('outline_color',_rgba(spec.m_OutlineColor));material.set_shader_parameter('text_tint',_rgba(spec.m_TextColor));material.set_shader_parameter('alpha_mask_pass',pass_index==1)
  _draw_glyph_source(target,material,rt_size,char_size,width,height)
  text_targets.append({'viewport':target,'freeze_frame':4})
 var merged=_new_rt(rt_size);var rect=TextureRect.new();rect.size=rt_size;rect.texture=rgb.get_texture();var merge=ShaderMaterial.new();merge.shader=load('res://assets/native_cards/source_alpha_merge.gdshader');merge.set_shader_parameter('rgb_rt',rgb.get_texture());merge.set_shader_parameter('mask_rt',mask.get_texture());rect.material=merge;merged.add_child(rect);text_targets.append({'viewport':merged,'freeze_frame':7})
 layer_targets[entry.name]={'rgb':rgb,'mask':mask,'merged':merged}
 var display=TextureRect.new();display.texture=merged.get_texture();display.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;display.size=Vector2(width,height)*scale_px
 var xform=entry.transform.m_LocalPosition;display.position=Vector2(STAGE_SIZE)*.5+Vector2(xform.x*scale_px,-xform.y*scale_px)-display.size*.5
 var aa=ShaderMaterial.new();aa.shader=load(BASE+'shaders/final_aa_gradient.gdshader');aa.set_shader_parameter('legacy_text_texture',merged.get_texture());aa.set_shader_parameter('aa_offset',Vector2.ONE/Vector2(rt_size)*float(spec.m_AntiAliasAmount));aa.set_shader_parameter('aa_edge',spec.m_AntiAliasEdge)
 fade_materials.append(aa)
 aa.set_shader_parameter('upper_color',_rgba(spec.m_GradientLowerColor));aa.set_shader_parameter('lower_color',_rgba(spec.m_GradientUpperColor));display.material=aa
 if spec.m_Shadow:_add_shadow(canvas,merged,spec,display.position,display.size,scale_px)
 canvas.add_child(display)
 audit.layers.append({'name':entry.name,'rt_size':rt_size,'font_size':57,'character_size':char_size,'resize_steps':steps,'outline_texels':spec.m_OutlineSize if spec.m_Outline else 0,'aa_amount':spec.m_AntiAliasAmount,'aa_edge':spec.m_AntiAliasEdge,'gradient_upper':spec.m_GradientUpperColor,'gradient_lower':spec.m_GradientLowerColor,'glyph_backend':'Unity6000.3.10f1 sampled CharacterInfo/atlas','font_sha256':native_glyph_bundle.sample.fontSha256,'shadow_status':'original Hidden/TextShadow eight-neighbor algebra, DstColor/OneMinusSrcAlpha; destination alpha unchanged' if spec.m_Shadow else 'disabled by source'})
func _draw_glyph_source(target,material,rt_size,char_size,width,_height):
 _draw_native_glyphs(target,material,rt_size,char_size,width)

func set_startup_preview(active: bool) -> void:
 # Draw the first-turn banner behind the splash, retaining its attachments
 # until the actual first turn. Leave the timeline and its serial untouched.
 if active:
  _keep_startup_targets = true
  if is_instance_valid(burst):burst.restart(0)
  set_display(true,0.0)
 else:
  if is_instance_valid(burst):burst.cancel()
  set_display(false,0.0)

func show_original():
 _keep_startup_targets = false
 timeline.start()
 if is_instance_valid(burst):burst.restart()
 _apply_original_timeline(timeline.get_audit())

func cancel_original():
 var release_startup_targets := _keep_startup_targets and not display_active
 _keep_startup_targets = false
 timeline.cancel()
 if is_instance_valid(burst):burst.cancel()
 _apply_original_timeline(timeline.get_audit())
 if release_startup_targets:_set_banner_redraw(false)

func _apply_original_timeline(state):
 # Original _Color alpha is overwritten, not multiplied by serialized initial alpha.
 for material in fade_materials:material.set_shader_parameter("source_color_alpha",state.alpha)
 for material in shadow_materials:
  var color=material.get_shader_parameter("shadow_color")
  if color is Color: color.a=state.alpha
  else: color.w=state.alpha
  material.set_shader_parameter("shadow_color",color)
 if is_instance_valid(rays) and rays.material:
  var color=Vector4(.4339999855,.4130842984,.1690682769,state.alpha)
  rays.material.set_shader_parameter("original_color",color)
 if is_instance_valid(burst):
  burst.set_elapsed(float(state.elapsed))
  burst.material.set_shader_parameter("original_color",Vector4(1,1,1,state.alpha))
 set_display(state.visible,1.0)
 screen_sprite.scale=Vector2.ONE*.7*float(state.scale)/9.800000190734863
 # Source desktop anchor and world camera are not transplanted: retain project projection.
 # Original world drift (+x,+y,+z); project screen x/right,y/down using the same 900/.72 * .7/9.8 projection per world unit.
 screen_sprite.position=Vector2(800,466)+Vector2(state.position_delta.x,-state.position_delta.y)*(900.0/.72*.7/9.800000190734863)

func set_display(active:bool,opacity:float):
 # Hide before releasing storage; restore the entire dependency graph before exposing it.
 if not active and is_instance_valid(screen_sprite):screen_sprite.visible=false
 if active!=display_active:_set_banner_redraw(active)
 display_active=active
 if is_instance_valid(screen_sprite):
  screen_sprite.visible=active;screen_sprite.material.set_shader_parameter('opacity',clampf(opacity,0,1))
func _exit_tree():
 if RenderingServer.frame_pre_draw.is_connected(_sync_mask_materials):RenderingServer.frame_pre_draw.disconnect(_sync_mask_materials)
 if is_instance_valid(screen_sprite):screen_sprite.queue_free()

func _draw_native_glyphs(target,material,rt_size,char_size,width):
 var glyphs=native_glyph_bundle.glyphs;var text='你的回合';var advance=0.0
 for ch in text:
  if not glyphs.has(ch):push_error('Native57 incomplete: '+ch);return
  advance+=float(glyphs[ch].advance)
 var factor=char_size*.1*float(rt_size.x)/width
 # Font hhea (same original GLEI): 1024 units, ascent900, descent-124, lineGap6.
 # MiddleCenter baseline formula verified for earlier sampled sizes; native57 is independently checked.
 var baseline_pixels=-57.0*900.0/1024.0+57.0*1030.0/1024.0/2.0
 var pen=-advance*.5
 var scale_y=char_size*.1*float(rt_size.y)/float(layer_height_for_native())
 for ch in text:
  var g=glyphs[ch];var vertices=PackedVector2Array();var uv=PackedVector2Array()
  for corner in ['BottomLeft','BottomRight','TopRight','TopLeft']:
   var x=g.minX if corner.ends_with('Left') else g.maxX
   var y=g.minY if corner.begins_with('Bottom') else g.maxY
   vertices.append(Vector2(rt_size.x*.5+(pen+x)*factor,rt_size.y*.5-(baseline_pixels+y)*scale_y))
   var u=g['uv'+corner];uv.append(Vector2(u.x*native_glyph_bundle.sample.atlasWidth,(1.0-u.y)*native_glyph_bundle.sample.atlasHeight))
  var quad=Polygon2D.new();quad.polygon=vertices;quad.uv=uv;quad.texture=native_glyph_bundle.atlas;quad.material=material;quad.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR;target.add_child(quad);pen+=g.advance
func layer_height_for_native():return .05000000074505806

func _setup_banner_blend(base:MeshInstance3D,source_camera:Camera3D):
 if preload("res://scripts/legacy_color_domain.gd").enabled():
  cached_coverage=_build_cached_coverage(base,source_camera)
 var coverage:=cached_coverage if cached_coverage!=null else _build_mask_target(true)
 presentation_targets={'coverage':coverage}
 audit.presentation='Separate destination attenuation: opaque coverage1, AA source alpha, rays source alpha, additive particles zero attenuation. Framebuffer alpha retained independently.'
 audit.final_blend='per-pass replay: opaque One/Zero, rays One/OneMinus, text AA SrcAlpha/OneMinus; RGB retained including emissive zero-alpha; mask red merged as output alpha'

func _build_cached_coverage(base:MeshInstance3D,source_camera:Camera3D)->SubViewport:
 # The rays' source texture alpha is 1, so their clamped coverage is zero.
 # Glyph coverage lies inside the opaque base, and the burst only adds RGB.
 # The full animated color pass still draws all four layers.
 var mask:=_new_stage_rt(true) as SubViewport
 mask.size=COVERAGE_SIZE
 var camera:=source_camera.duplicate() as Camera3D
 camera.size=float(COVERAGE_SIZE.x)/SOURCE_PIXELS_PER_UNIT
 mask.add_child(camera)
 camera.make_current()
 var opaque:=MeshInstance3D.new()
 opaque.mesh=base.mesh
 opaque.transform=base.get_parent_node_3d().transform*base.transform
 opaque.material_override=_mask_material(base.material_override,true)
 mask.add_child(opaque)
 mask.render_target_update_mode=SubViewport.UPDATE_ONCE
 return mask

func _build_mask_target(coverage:bool) -> SubViewport:
 var mask := _new_stage_rt(true) as SubViewport
 for source_child in viewport.get_children():
  var copy=source_child.duplicate()
  mask.add_child(copy)
  _mask_tree(copy,coverage)
 return mask

func _merge_stage(mask:SubViewport) -> SubViewport:
 var output := _new_stage_rt(false) as SubViewport
 var rect := ColorRect.new()
 rect.size=STAGE_SIZE
 var material := ShaderMaterial.new()
 material.shader=preload("res://assets/native_turn_banner/shaders/cached_coverage_merge.gdshader") if mask==cached_coverage else load('res://assets/native_cards/source_alpha_merge.gdshader')
 material.set_shader_parameter('rgb_rt',viewport.get_texture())
 material.set_shader_parameter('mask_rt',mask.get_texture())
 rect.material=material
 output.add_child(rect)
 return output

func _mask_tree(node,coverage=false):
 node.set_process(false)
 if node is CanvasItem and node.get_meta("source_shadow",false):node.visible=false;return
 if node is MeshInstance3D and node.mesh!=null:
  if coverage and node.material_override is ShaderMaterial and node.material_override.shader.code.contains("blend_add"):
   node.visible=false;return
  if node.material_override is ShaderMaterial:node.material_override=_mask_material(node.material_override,coverage)
  for surface in range(node.mesh.get_surface_count()):
   var mat=node.get_surface_override_material(surface)
   if mat is ShaderMaterial:node.set_surface_override_material(surface,_mask_material(mat,coverage))
 if node is CanvasItem and node.material is ShaderMaterial:node.material=_mask_material(node.material,coverage)
 for child in node.get_children():_mask_tree(child,coverage)
func _mask_material(source,coverage=false):
 var snapshot={}
 for uniform in source.shader.get_shader_uniform_list():
  var value=source.get_shader_parameter(uniform.name)
  if value is Color and int(uniform.type)==TYPE_VECTOR4:value=Vector4(value.r,value.g,value.b,value.a)
  if value!=null:snapshot[uniform.name]=value
 var material=source.duplicate();var code=source.shader.code
 if code.contains('uniform bool alpha_mask_pass'):
  if not coverage:
   material.set_shader_parameter('alpha_mask_pass',true);return material
  var opaque_shader=Shader.new();opaque_shader.code=code.insert(code.rfind('}'),'\n ALBEDO=vec3(1.0);\n');material.shader=opaque_shader
  for node_name in snapshot:material.set_shader_parameter(node_name,snapshot[node_name])
  return material
 if code.contains('shader_type spatial'):
  var original=FileAccess.get_file_as_string('res://assets/native_cards/source_materials/original_opaque_double.gdshader');var start=original.find('vec3 mask_backend_inverse(');var inverse=original.substr(start,original.find('void vertex()',start)-start)
  code=code.insert(code.find('void vertex()'),inverse)
  code=code.insert(code.rfind('}'),'\n ALBEDO=mask_backend_inverse(vec3(clamp(ALPHA,0.0,1.0)));\n')
  rays_mask_links.append({'source':source,'mask':material})
 else:
  code=code.insert(code.rfind('}'),'\n COLOR=vec4(vec3(1.0),COLOR.a);\n' if coverage else '\n COLOR=vec4(COLOR.a);\n')
  aa_mask_links.append({"source":source,"mask":material})
 var shader=Shader.new();shader.code=code;material.shader=shader
 # Assigning a new Shader resets overrides; preserve every original source parameter explicitly.
 for node_name in snapshot:material.set_shader_parameter(node_name,snapshot[node_name])
 return material

func _sync_mask_materials():
 if not display_active:return
 for pair in rays_mask_links:
  if is_instance_valid(pair.source) and is_instance_valid(pair.mask):
   pair.mask.set_shader_parameter('elapsed_seconds',pair.source.get_shader_parameter('elapsed_seconds'))
   pair.mask.set_shader_parameter('original_color',pair.source.get_shader_parameter('original_color'))
 for pair in aa_mask_links:
  if is_instance_valid(pair.source) and is_instance_valid(pair.mask):pair.mask.set_shader_parameter('source_color_alpha',pair.source.get_shader_parameter('source_color_alpha'))

func _add_shadow(canvas,merged,spec,position,size,scale_px):
 assert(shadow_materials.is_empty(),'Recovered TurnIndicator contains one Bottom shadow; multiple shadows require separate ordered destination stages.')
 var shadow=TextureRect.new();shadow.texture=merged.get_texture();shadow.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;shadow.size=size
 # SetupShadow local vector=(-offset*.01,depth*.01,-offset*.01).
 # Shadow is a child of the plane, whose non-widget rotation is Rx(-90):
 # banner XY=(-offset,-offset), therefore screen XY=(-offset,+offset).
 shadow.position=position+Vector2(-float(spec.m_ShadowOffset)*.01,float(spec.m_ShadowOffset)*.01)*scale_px
 var material=ShaderMaterial.new()
 if preload("res://scripts/legacy_color_domain.gd").enabled():
  material.shader=preload("res://assets/native_turn_banner/shaders/source_text_shadow_multiply.gdshader")
 else:
  # Compatibility reads the 3D result before any glyphs.
  var copy := BackBufferCopy.new()
  copy.copy_mode=BackBufferCopy.COPY_MODE_RECT
  copy.rect=Rect2(shadow.position,shadow.size).grow(2.0)
  copy.set_meta(&"source_shadow",true)
  canvas.add_child(copy)
  canvas.move_child(copy,0)
  material.shader=load(BASE+'shaders/source_text_shadow.gdshader')
  material.set_shader_parameter('use_stage_backbuffer',true)
 material.set_shader_parameter('shadow_offset',Vector2.ONE/Vector2(merged.size)*float(spec.m_ShadowBlur))
 material.set_shader_parameter('shadow_color',_rgba(spec.m_ShadowColor))
 shadow.material=material
 shadow_materials.append(material)
 shadow.set_meta(&"source_shadow",true)
 canvas.add_child(shadow)

func _stage_targets() -> Array:
 var targets:Array=[]
 if is_instance_valid(viewport):targets.append(viewport)
 for target in banner_blend_targets.values():
  if is_instance_valid(target):targets.append(target)
 for target in presentation_targets.values():
  if is_instance_valid(target):targets.append(target)
 return targets

func _set_banner_redraw(active:bool):
 var targets=_stage_targets()
 if cached_coverage!=null:targets.erase(cached_coverage)
 # Resize every dependency before enabling any pass. No object or material is recreated.
 if not active:
  for target in targets:target.render_target_update_mode=SubViewport.UPDATE_DISABLED
 for target in targets:
  var keep_allocated:bool=keep_color_target_allocated and target==viewport
  target.size=STAGE_SIZE if active or keep_allocated or _keep_startup_targets else IDLE_STAGE_SIZE
 if active:
  for target in targets:target.render_target_update_mode=SubViewport.UPDATE_ALWAYS
