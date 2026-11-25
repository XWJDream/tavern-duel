extends Node
## Same-build original opening hierarchy, clips, source-camera cards and audio.
## Unity font rasterization, particle simulation and local-server readiness are
## explicit compatibility boundaries, not a claim of client pixel equivalence.
const Audio=preload("res://scripts/source_opening_audio.gd")
const Shake=preload("res://scripts/source_opening_camera_shake.gd")
const Lighting=preload("res://scripts/source_opening_lighting.gd")
const IntroAudio=preload("res://scripts/source_opening_intro_audio.gd")
const Assets=preload("res://scripts/source_opening_assets.gd")
const Timeline=preload("res://scripts/source_opening_timeline.gd")
const Hit=preload("res://scripts/source_opening_hit.gd")
const Motion=preload("res://scripts/source_opening_motion.gd")
const Curves=preload("res://scripts/native_summon_curves.gd")
const Rotation=preload("res://scripts/source_itween_rotation.gd")
const SourceProjection=preload("res://scripts/source_board_projection.gd")
const CameraPolicy=preload("res://scripts/source_board_camera_policy.gd")
const BoardProbe=preload("res://original_board/scripts/board_probe.gd")
const SourceManifest=preload("res://scripts/native_source_manifest.gd")
const ParticleSolver=preload("res://scripts/native_combat_particles.gd")
const PREFIX="cab-69c88b234dfa427e02d1fcee9337ae34:"
const OPENING_PHASES=["intro","deal","mulligan","replace","coin","gather"]
const WELD_LINE_MATERIAL := "cab-3563ba8b89db13ca6eb196aa111591f1:-2139291312852994735"
const MULLIGAN_REPLACE_MATERIAL := "cab-3563ba8b89db13ca6eb196aa111591f1:-3574521398674857064"
const DISMISS_EMITTER := PREFIX+"5083806127347241517"
enum Preparation { ASSETS, VIEWPORTS, TOOLTIP_VIEWPORT, WELD, HERO_LABELS, VERSUS, BANNER, INTERFACE, READY }
var preparation:=Preparation.ASSETS
var disposed:=false
var standby := false
var game
var assets
var layout:Dictionary={}
var roots:Dictionary={}
var camera_config:Dictionary={}
var _fallback_deck_top:Vector3
var last_late_composite_frame:=-1
var mobile:=true
var viewport:SubViewport
var camera_root:Node3D
var camera:Camera3D
var world:Node3D
var sprite:Sprite2D
var background_copy:BackBufferCopy
var transmission:Node
var tooltip_viewport:SubViewport
var tooltip_world:Node3D
var tooltip_camera:Camera3D
var tooltip_sprite:Sprite2D
var tooltip_transmission:Node
var _tooltip_requested := false
var _tooltip_dirty := false
var ui:Dictionary={}
var cards:Dictionary={}
var particles:Array=[]
var _deal_particle_cursor:=0
var _deal_particle_rng:=RandomNumberGenerator.new()
var _prepared_deal_particles:Dictionary={}
var _deal_particles_ready := false
var _deal_banner_prepared := false
var _prepared_dismissal: Node3D
var _dismissal_candidate: Array = []
var _dismissal_prepared_snapshot: Array = []
var _dismissal_stable_frame := 0
var _preview_particle_meshes: Array[MeshInstance3D] = []
var _generated_mirror_shader_step := 0
var phase:=""
var match_time:=0.0
var phase_frames:=0
var choices_age:=0.0
var coin_motion_age:=0.0
var replacement_choices_age:=0.0
var replacement_launch_positions:Dictionary={}
var button_birth_age:=-1.0
var button_original_position:=Vector3.ZERO
var hero_saved:Dictionary={}
var hero_labels:Node
var intro_audio:Node
var starting_taunts:Node
var weld:Node
var weld_started:=false
var shake_started:=false
var shake_finished:=false
var shake_capture:=Vector3.ZERO
var deal_started_at:=-1.0
var intro_extension:float=IntroAudio.intro_extension()
var audio_bindings:Dictionary={}
var played:Dictionary={}
var cosmetic=RandomNumberGenerator.new()
var highlight_source:Dictionary={}
var highlight_materials:Dictionary={}
var audit:Dictionary={"build":"37.0.0.255130.254477","compatibility":["Godot source-camera/shader bridge","Godot original-font rasterization, not Unity glyph parity","source ParticleSystem modules on compatibility solver","announcer and START scheduling uses decoded duration, not original SoundManager frame-polling","START option12 enabled as local presentation setting; START actor-light fade not ported","Godot cosmetic RNG differs from Unity global RNG"]}

func setup(host):
 begin_setup(host)
 while not prepare_step():pass

func begin_setup(host):
 game=host;mobile=CameraPolicy.is_phone();cosmetic.randomize()
 set_process(false)

func prepare_step()->bool:
 match preparation:
  Preparation.ASSETS:_setup_assets()
  Preparation.VIEWPORTS:_setup_world()
  Preparation.TOOLTIP_VIEWPORT:_setup_tooltip_pass()
  Preparation.WELD:
   weld=preload("res://scripts/source_opening_weld.gd").new();add_child(weld);weld.setup(game,assets,world);weld.play_source_audio=game.sound_enabled
  Preparation.HERO_LABELS:
   hero_labels=preload("res://scripts/source_opening_hero_labels.gd").new();add_child(hero_labels);hero_labels.setup(game,assets,world,not standby);hero_labels.fade_out_start=.6+intro_extension
  Preparation.VERSUS:
   ui.vs=assets.instantiate_opening(roots.versus,world,mobile);ui.vs.root.position=anchor("VS_Position")
  Preparation.BANNER:
   ui.banner=assets.instantiate_opening(roots.mulliganChooseBannerPrefab,world,mobile);ui.banner.root.position=anchor("ChoiceBanner")
  Preparation.INTERFACE:_setup_interface()
  Preparation.READY:return true
 preparation = (preparation + 1) as Preparation
 # This call did work. Let the caller start the next subsystem on another tick.
 return false

func _setup_assets():
 var deck:=SourceManifest.load_source_dictionary("res://assets/native_cards/phone_deck_runtime.json")
 _fallback_deck_top=array_vector(deck.rows["Zone_Friendly_Deck:m_TicknessFullTopOfDeck"].phone_world_position)
 intro_audio=IntroAudio.new();add_child(intro_audio);intro_audio.setup(game);intro_audio.muted=not game.sound_enabled
 starting_taunts=preload("res://scripts/source_opening_starting_taunts.gd").new();add_child(starting_taunts);starting_taunts.setup(game);starting_taunts.muted=not game.sound_enabled
 # Opening meshes, texture decoding and source tables belong to the match
 # renderer. Each presentation still instantiates its own actors and materials.
 if game.has_meta(&"opening_source_library"):
  var library: Dictionary = game.get_meta(&"opening_source_library")
  assets=library.assets
  assets.renderer=game.native_card_renderer
  roots=assets.manifest.root_labels
  layout=library.layout
  audio_bindings=library.audio
  highlight_source=library.highlights
  highlight_materials=library.materials
  camera_config=library.camera
  return
 assets=Assets.new();assets.setup(game.native_card_renderer)
 roots=assets.manifest.root_labels
 layout=JSON.parse_string(FileAccess.get_file_as_string("res://assets/original_opening/layout.json"))
 audio_bindings=JSON.parse_string(FileAccess.get_file_as_string("res://assets/original_opening/data/opening_audio_bindings.json"))
 var source=JSON.parse_string(FileAccess.get_file_as_string("res://assets/native_cards/OriginalCards/highlight_selection_evidence.json"))
 for profile in source.profiles:highlight_source[profile.label]=profile
 highlight_materials=JSON.parse_string(FileAccess.get_file_as_string("res://assets/native_cards/opening_highlight_materials.json"))
 camera_config=JSON.parse_string(FileAccess.get_file_as_string("res://original_board/references/minimum_scene_config.json"))
 game.set_meta(&"opening_source_library",{"assets":assets,"layout":layout,"audio":audio_bindings,"highlights":highlight_source,"materials":highlight_materials,"camera":camera_config})

func _setup_world():
 viewport=SubViewport.new();preload("res://scripts/legacy_color_domain.gd").configure(viewport);viewport.name="OriginalOpeningViewport";viewport.own_world_3d=true;viewport.transparent_bg=true;viewport.msaa_3d=Viewport.MSAA_2X;add_child(viewport)
 var config:=camera_config
 camera_root=Node3D.new();camera_root.transform=BoardProbe.raw_transform(config.unity_camera_root.data);viewport.add_child(camera_root)
 camera=Camera3D.new();camera_root.add_child(camera);camera.transform=BoardProbe.raw_transform(config.unity_camera.transform)
 var c=config.unity_camera.data;camera.fov=float(c["field of view"]);camera.near=float(c["near clip plane"]);camera.far=float(c["far clip plane"]);camera.current=true;camera.keep_aspect=Camera3D.KEEP_HEIGHT
 camera.set_meta("source_base_fov",camera.fov)
 var env=Environment.new();env.background_mode=Environment.BG_COLOR;env.background_color=Color(0,0,0,0);env.tonemap_mode=Environment.TONE_MAPPER_LINEAR;camera.environment=env
 world=Node3D.new();world.basis=SourceProjection.REFLECTION;viewport.add_child(world)
 transmission=preload("res://scripts/native_combat_transmission.gd").new();add_child(transmission);transmission.setup(viewport,world)
 background_copy=BackBufferCopy.new();background_copy.copy_mode=BackBufferCopy.COPY_MODE_VIEWPORT;background_copy.z_index=4;game.world_canvas.add_child(background_copy)
 sprite=Sprite2D.new();sprite.name="OriginalOpeningPresentation";sprite.texture=transmission.get_color_texture();sprite.z_index=4;sprite.material=transmission.make_composite_material();sprite.modulate=Color(1,1,1,2);game.world_canvas.add_child(sprite)
 set_active(false)

func _setup_interface():
 ui.confirm=assets.instantiate_opening(roots.confirm,world,mobile)
 button_original_position=ui.confirm.nodes[PREFIX+"-8031207015573253587"].position
 for state in ui.values():state.root.visible=false
 refresh_layout();process_priority=101

func prepare_card_step()->bool:
 for index in game.flow.first_hand_count:
  if cards.has(index):continue
  cards[index]=_source_card(game.flow.opening_hand[index])
  cards[index].root.hide()
  _selection_nodes(index)
  return false
 return true

func prepare_deal_banner_step() -> bool:
 if _deal_banner_prepared:return true
 _prepare_mesh_materials(ui.banner.renderers.values())
 _deal_banner_prepared=true
 return false

func _prepare_mesh_materials(meshes: Array) -> void:
 for mesh: MeshInstance3D in meshes:
  for surface in mesh.mesh.get_surface_count():
   transmission.prepare_surface_material(mesh.get_active_material(surface),true)
  if mesh.material_overlay!=null:transmission.prepare_surface_material(mesh.material_overlay,true)

func prepare_deal_particle_step()->bool:
 if _deal_particles_ready:return true
 # Cards consume cosmetic randomness while loading. Preview the same emitter
 # seeds once they are ready, and consume the real draws only when dealing.
 if _deal_particle_cursor==0:
  _deal_particle_rng.state=cosmetic.state
  # The last intro frame starts the camera shake. Its three draws precede
  # the next frame's deal even though the flow has already changed phase.
  if SourceProjection.from_game(game)!=null:
   Shake.draw_offset(0.0,_deal_particle_rng.randf_range)
 var sources:Array=ui.banner.particles.values()
 while _deal_particle_cursor<sources.size():
  var spec:Dictionary=sources[_deal_particle_cursor]
  _deal_particle_cursor+=1
  if spec.renderer.is_empty():continue
  var particle_seed:=_deal_particle_rng.randi()
  var system:Dictionary=spec.system.data
  if bool(system.get("SubModule",{}).get("enabled",false)) or bool(system.get("CollisionModule",{}).get("enabled",false)):continue
  var player:=_create_particle(spec,particle_seed,true)
  transmission.prepare_surface_material(player.material,true)
  _prepared_deal_particles[spec.system.key]=player
  return false
 _deal_particles_ready=true
 return true

func prepare_generated_mirror_shader_step() -> bool:
 # These shaders are generated from the source material records. Compiling
 # a file shader here would omit the material's original blend state.
 if not is_instance_valid(transmission.radiance_capture): return true
 var material: ShaderMaterial
 var renderer: Node
 match _generated_mirror_shader_step:
  0:
   material = weld.assets.material(WELD_LINE_MATERIAL) as ShaderMaterial
   renderer = transmission
  1:
   material = assets.material(MULLIGAN_REPLACE_MATERIAL) as ShaderMaterial
   renderer = tooltip_transmission
  _: return true
 _generated_mirror_shader_step += 1
 if material != null and material.shader != null:
  renderer.prepare_shader_variant(material.shader)
  renderer.radiance_capture.prepare_shader_variant(material.shader)
 return false

func _setup_tooltip_pass():
 # Original HS_ForwardPerspectiveRenderer (globalgamemanagers.assets:7801)
 # ends with TooltipRenderObjects (:7784): Event500, ClearDepth=1,
 # LayerMask=16384. X and replacement-label renderers are source layer14.
 # A separate source-camera framebuffer restores that cleared-depth pass.
 # Keep source geometry, ZTest and ZWrite, rather than lifting X over cards.
 tooltip_viewport=SubViewport.new();preload("res://scripts/legacy_color_domain.gd").configure(tooltip_viewport);tooltip_viewport.name="OriginalTooltipPass"
 tooltip_viewport.own_world_3d=true;tooltip_viewport.transparent_bg=true
 tooltip_viewport.msaa_3d=viewport.msaa_3d
 tooltip_viewport.render_target_clear_mode=SubViewport.CLEAR_MODE_ALWAYS
 tooltip_viewport.set_meta("source_render_event",500)
 tooltip_viewport.set_meta("source_clear_depth",true)
 tooltip_viewport.set_meta("source_layer_mask",16384)
 add_child(tooltip_viewport)
 tooltip_camera=Camera3D.new();tooltip_viewport.add_child(tooltip_camera)
 tooltip_camera.current=true;tooltip_camera.environment=camera.environment
 tooltip_world=Node3D.new();tooltip_world.basis=SourceProjection.REFLECTION
 tooltip_viewport.add_child(tooltip_world)
 tooltip_transmission=preload("res://scripts/native_combat_transmission.gd").new()
 add_child(tooltip_transmission);tooltip_transmission.setup(tooltip_viewport,tooltip_world)
 tooltip_sprite=Sprite2D.new();tooltip_sprite.name="OriginalOpeningTooltipPresentation"
 tooltip_sprite.texture=tooltip_transmission.get_color_texture();tooltip_sprite.z_index=6
 tooltip_sprite.region_enabled=true
 var overlay := ShaderMaterial.new()
 overlay.shader=preload("res://shaders/opening_selection_overlay.gdshader")
 overlay.set_shader_parameter("transmission_texture",tooltip_transmission.get_texture())
 overlay.set_shader_parameter("bounded_color_texture",tooltip_sprite.texture)
 overlay.set_shader_parameter("legacy_bounded_world",preload("res://scripts/legacy_color_domain.gd").enabled())
 tooltip_sprite.material=overlay
 tooltip_sprite.hide()
 game.world_canvas.add_child(tooltip_sprite)
 _set_tooltip_capture_mode(SubViewport.UPDATE_DISABLED)

func _sync_tooltip_camera():
 if tooltip_viewport.size!=viewport.size:
  tooltip_viewport.size=viewport.size
  _tooltip_dirty=true
 tooltip_sprite.position=sprite.position;tooltip_sprite.scale=sprite.scale
 for property in ["projection","keep_aspect","fov","size","frustum_offset","near","far","h_offset","v_offset"]:
  var value=camera.get(property)
  if tooltip_camera.get(property)!=value:
   tooltip_camera.set(property,value)
   _tooltip_dirty=true
 if not tooltip_camera.global_transform.is_equal_approx(camera.global_transform):
  tooltip_camera.global_transform=camera.global_transform
  _tooltip_dirty=true

static func array_vector(value:Array)->Vector3:return Vector3(value[0],value[1],value[2])
func anchor(key:String)->Vector3:return array_vector(layout[key]["phone" if mobile else "desktop"].position)
func row_position(index:int,initial:bool=false)->Vector3:
 return Motion.row_position(index,game.flow.first_hand_count,anchor("StartingHandZone"),float(layout.StartingHandZone["phone" if mobile else "desktop"].bounds_size[0]),anchor("Zone_Friendly_Hand").y,mobile,initial)
static func intro_duration()->float:return 1.57+IntroAudio.intro_extension()
static func deal_delay(index:int)->float:return Timeline.bonus_card_launch() if index==3 else Timeline.base_card_launch(index)
static func deal_duration(first_side:int)->float:return Timeline.deal_duration(first_side==0)
func refresh_layout():
 viewport.size=game.board_render_target_size;sprite.position=Vector2(800,450);sprite.scale=game.presentation_size/Vector2(viewport.size)
 CameraPolicy.apply(camera,camera_root,camera_config,game.presentation_size,mobile)
 _sync_tooltip_camera()
func owns_late_composite()->bool:
 # A node enabled during the host's callback may join the process list
 # on the following frame. Keep the host sync until the late pass has run.
 return not disposed and is_processing() and can_process() and is_instance_valid(sprite) and sprite.visible and game.flow.phase in OPENING_PHASES and last_late_composite_frame==Engine.get_process_frames()-1
func _process(_delta:float):
 if disposed or not is_instance_valid(sprite) or not sprite.visible:return
 # finish_opening runs after visuals.tick and creates the real hand this frame.
 # Hide clones before the late source-camera presentation pass, not next tick.
 if not game.flow.phase in OPENING_PHASES:
  set_active(false);dispose();return
 var projection=SourceProjection.from_game(game)
 _apply_intro_shake(projection)
 if projection!=null:projection.copy_camera(camera)
 if is_instance_valid(hero_labels):hero_labels.sample(match_time)
 _sample_heroes()
 if match_time>=1.52+intro_extension and not weld_started:
  weld_started=true
  if is_instance_valid(game.spatial_scene.phone_board_actors):
   weld.play_source_audio=Audio.permitted(game);weld.begin()
 if weld_started:weld.advance(match_time-1.52-intro_extension)
 if is_instance_valid(game.spatial_scene):game.spatial_scene._sync_projection_camera()
 if is_instance_valid(game.flow.visuals.source_coin):game.flow.visuals.source_coin.sync_composite()
 if is_instance_valid(game.native_transmission):game.native_transmission.sync()
 transmission.sync()
 if _tooltip_requested:
  _sync_tooltip_camera()
  if _tooltip_dirty:
   tooltip_transmission.sync()
   _fit_tooltip_sprite()
   _set_tooltip_capture_mode(SubViewport.UPDATE_ONCE)
   _tooltip_dirty=false
   if not tooltip_sprite.visible and not RenderingServer.frame_post_draw.is_connected(_show_captured_tooltip):
    RenderingServer.frame_post_draw.connect(_show_captured_tooltip,CONNECT_ONE_SHOT)
 last_late_composite_frame=Engine.get_process_frames()
func _exit_tree():dispose()
func dispose():
 if disposed:return
 disposed=true;set_process(false)
 if is_instance_valid(sprite):set_active(false)
 Audio.stop_tree(self)
 if is_instance_valid(intro_audio):intro_audio.reset()
 if is_instance_valid(starting_taunts):starting_taunts.reset()
 if is_instance_valid(hero_labels):hero_labels.clear()
 if is_instance_valid(weld):weld.clear()
 var projection=SourceProjection.from_game(game)
 if projection!=null and shake_started and not shake_finished:projection.camera.global_position=SourceProjection.source_to_render(shake_capture)
 _restore_heroes()
 if is_instance_valid(sprite):sprite.texture=null;sprite.queue_free()
 if is_instance_valid(background_copy):background_copy.queue_free()
 if is_instance_valid(tooltip_sprite):tooltip_sprite.texture=null;tooltip_sprite.queue_free()
func set_active(value:bool):
 if sprite.visible!=value:
  set_process(value)
  sprite.visible=value;background_copy.visible=value
  var mode:=SubViewport.UPDATE_ALWAYS if value else SubViewport.UPDATE_DISABLED
  viewport.render_target_update_mode=mode
  transmission.transmission_view.render_target_update_mode=mode
 if not value and is_instance_valid(tooltip_sprite):_set_tooltip_active(false)

func set_startup_preview(active: bool) -> void:
 # Draw the prepared opening geometry behind the splash without advancing
 # the opening clock, emitting particles or starting audio.
 if active:
  refresh_layout()
  var projection = SourceProjection.from_game(game)
  if projection != null: projection.copy_camera(camera)
  _place_confirm()
  set_active(true)
  set_process(false)
 for state in [ui.vs,ui.banner,ui.confirm]: state.root.visible=active
 for index in cards:
  var card: Dictionary=cards[index]
  card.root.position=row_position(index) if active else Vector3.ZERO
  card.root.visible=active
 # Draw the prepared particles through the same opening and transmission
 # viewports once. Restore its dormant owner before the intro becomes visible.
 for player in _prepared_deal_particles.values():
  if not is_instance_valid(player.mesh_instance):continue
  if active:
   if player.get_parent()!=world:player.reparent(world,false)
   player.show()
   # The initial hidden banner also hid its mesh at time zero. Both
   # mirrors need a visible surface to exercise the actual draw pipeline.
   var mesh: MeshInstance3D = player.mesh_instance
   if not mesh.visible and player.source_renderer.get("m_Enabled",true) and player.source_node.is_visible_in_tree():
    _preview_particle_meshes.append(mesh)
    mesh.show()
  else:
   player.hide()
   if player.get_parent()!=self:player.reparent(self,false)
 if not active:
  for mesh in _preview_particle_meshes:
   if is_instance_valid(mesh):mesh.hide()
  _preview_particle_meshes.clear()
 weld.set_startup_preview(active)
 if active: transmission.sync()
 else: set_active(false)

func _set_tooltip_active(value:bool):
 if _tooltip_requested==value:return
 _tooltip_requested=value
 _tooltip_dirty=value
 if value:return
 if RenderingServer.frame_post_draw.is_connected(_show_captured_tooltip):
  RenderingServer.frame_post_draw.disconnect(_show_captured_tooltip)
 tooltip_sprite.hide()
 _set_tooltip_capture_mode(SubViewport.UPDATE_DISABLED)

func _set_tooltip_capture_mode(mode:SubViewport.UpdateMode):
 var radiance=tooltip_transmission.radiance_capture
 if is_instance_valid(radiance):
  radiance.transmission_view.render_target_update_mode=mode
 else:
  tooltip_viewport.render_target_update_mode=mode
 tooltip_transmission.transmission_view.render_target_update_mode=mode

func _show_captured_tooltip():
 if _tooltip_requested and not _tooltip_dirty and not disposed:tooltip_sprite.show()

func _fit_tooltip_sprite():
 # Only cover the meshes and glyphs of selected cards on the canvas. Keep
 # coordinates in capture pixels so resizing and the source camera agree.
 var full:=Rect2(Vector2.ZERO,Vector2(tooltip_viewport.size))
 var pixels:=Rect2()
 var have_point:=false
 for mesh in tooltip_transmission.geometry_from_latest_sync(tooltip_world):
  if not mesh.is_visible_in_tree():continue
  var box:AABB=mesh.get_aabb()
  if not box.has_surface():continue
  for corner in 8:
   var point:Vector3=mesh.global_transform*box.get_endpoint(corner)
   if tooltip_camera.is_position_behind(point):
    tooltip_sprite.region_rect=full
    tooltip_sprite.offset=Vector2.ZERO
    return
   var pixel:=tooltip_camera.unproject_position(point)
   pixels=pixels.expand(pixel) if have_point else Rect2(pixel,Vector2.ZERO)
   have_point=true
 var region:=pixels.grow(2.0).intersection(full) if have_point else full
 # Use whole texels so the cropped sprite samples the original pixel grid.
 region=Rect2(region.position.floor(),region.end.ceil()-region.position.floor())
 tooltip_sprite.region_rect=region
 tooltip_sprite.offset=region.get_center()-full.get_center()

func _source_card(key:String)->Dictionary:
 var actor:Dictionary=game.native_card_renderer.clone_world_hand(key)
 # Original Actor.SetCard resets Actor and RootObject under the physical Card.
 actor.root.transform=Transform3D.IDENTITY
 if actor.paths.has("RootObject"):actor.paths.RootObject.transform=Transform3D.IDENTITY
 var outer=Node3D.new();world.add_child(outer);outer.add_child(actor.root)
 var data={"key":key,"root":outer,"actor":actor,"pose":{},"highlights":{},"highlight":null}
 _add_highlights(data)
 return data
func _add_highlights(card:Dictionary):
 var renderer=game.native_card_renderer
 var kind="minion_in_hand" if game.definitions[card.key].kind=="minion" else "spell_in_hand"
 var prof:Dictionary=renderer.profiles[kind]
 var record:Dictionary=highlight_source[kind].highlight_state_component
 var refs:Dictionary={}
 for ref in record.references:refs[ref.field]=ref.get("key","")
 var mask_key:String=refs.get("/m_StaticSilouetteTexture","")
 for render in prof.renderers:
  if not render.get("readyHighlight",false):continue
  var node_path=""
  for n in prof.nodes:
   if str(n.id)==str(render.nodeId):node_path=str(n.path).trim_prefix(str(prof.nodes[0].path)).trim_prefix("/");break
  var parent=card.actor.paths.get(node_path)
  if not is_instance_valid(parent):continue
  var plane=MeshInstance3D.new();plane.mesh=renderer._geometry(renderer.meshes[render.meshKey]);parent.add_child(plane);plane.visible=false;plane.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
  for index in record.data.m_HighlightStates.size():
   var state_id=int(record.data.m_HighlightStates[index].m_StateType)
   if state_id not in [5,7]:continue
   var key:String=refs.get("/m_HighlightStates/%d/m_Material"%index,"")
   if not highlight_materials.has(key):continue
   var md:Dictionary=highlight_materials[key]
   var mat=ShaderMaterial.new();mat.shader=load("res://shaders/native_summon_highlight.gdshader")
   for value in md.floats:mat.set_shader_parameter(value.name,float(value.value))
   for value in md.colors:mat.set_shader_parameter(value.name,renderer.col(value.value))
   for value in md.textures:
    if renderer.textures.has(value.key):mat.set_shader_parameter(value.name,renderer.textures[value.key])
   mat.set_shader_parameter("_MainTex",renderer.textures.get(mask_key));mat.set_shader_parameter("_Seed",cosmetic.randf());mat.set_meta("source_blend","SrcAlpha OneMinusSrcAlpha");mat.set_meta("source_base_shader_path",mat.shader.resource_path)
   card.highlights[state_id]=mat
  card.highlight=plane
  return
func _apply_pose(card:Dictionary,pose:Dictionary):
 card.pose=pose
 var b:Basis=Basis(pose.quaternion) if pose.has("quaternion") else Rotation.source_basis(pose.rotation);var s:Vector3=pose.scale
 card.root.transform=Transform3D(Basis(b.x*s.x,b.y*s.y,b.z*s.z),pose.position)
 card.root.visible=bool(pose.get("visible",true))
func _deck_top()->Vector3:
 if is_instance_valid(game.spatial_scene.phone_deck_renderer):return game.spatial_scene.phone_deck_renderer.top_of_deck(0)
 return _fallback_deck_top

func advance(delta:float):
 if disposed:return
 while not prepare_step():pass
 if viewport.size!=game.board_render_target_size:refresh_layout()
 var next:String=game.flow.phase
 if not next in OPENING_PHASES:set_active(false);_restore_heroes();return
 set_active(true)
 if next!=phase:_enter_phase(next)
 var t:float=game.flow.phase_time+delta
 if phase=="mulligan":choices_age=t
 if phase=="coin":coin_motion_age=t
 if phase=="intro":match_time=t
 else:match_time+=delta
 intro_audio.muted=not game.sound_enabled;intro_audio.sample(match_time)
 if deal_started_at>=0 and bool(ProjectSettings.get_setting("native_mobile/source_opening_start_taunts",true)):
  starting_taunts.muted=not game.sound_enabled;starting_taunts.sample(match_time-deal_started_at)
 for sequence in [intro_audio,starting_taunts]:
  for audio in sequence.players:
   if is_instance_valid(audio):audio.volume_db=0.0 if game.sound_enabled else -80.0
 ui.vs.root.visible=match_time<1.4666667+intro_extension
 # GameStartVsLetters.Awake0x06013bf0 caches GetComponentInChildren<Animation>.
 # Empty-path tracks are local to this child, never the VS_Position outer root.
 assets.sample_clip(ui.vs,"GameStart_VS_Letters_Edit",maxf(0.0,match_time-1.2-intro_extension),"GameStart_VS_Letters_Root")
 phase_frames+=1
 if phase=="mulligan" and phase_frames>=2 and button_birth_age<0:
  button_birth_age=t;play_audio("button_birth");_start_particles(ui.confirm,.2,"floatymotes")
 ui.banner.root.visible=phase in ["deal","mulligan"]
 ui.confirm.root.visible=(phase=="mulligan" and button_birth_age>=0) or (phase=="replace" and t<1.5)
 _button_sample(t-button_birth_age if phase=="mulligan" else t)
 var queued_seeks: Dictionary={}
 if phase=="deal" and particles.size()>1:
  # The banner emitters are independent. Queue their numerical work once
  # their source poses are final, then publish their meshes in source order.
  for row in particles:
   var age: float=match_time-float(row.start)
   if age<0.0:continue
   var player: ParticleSolver=row.node
   player.show()
   var pending:=player.queue_leaf_seek_with_foreground(age)
   if pending!=null:queued_seeks[player]=pending
 var added_hidden_card := false
 for i in game.flow.first_hand_count:
  if not cards.has(i):
   # Deal reveals the cards only after the intro. Create them in original hand
   # order across the invisible interval when a new hand hasn't been prepared.
   if phase=="intro" and added_hidden_card and t<1.0:break
   cards[i]=_source_card(game.flow.opening_hand[i])
   if phase=="intro":_prepare_mesh_materials(cards[i].actor.renderers.values())
   added_hidden_card=true
  var card:Dictionary=cards[i]
  var pose:Dictionary=_card_pose(i,t)
  var wanted:String=pose.get("key",game.flow.opening_hand[i])
  if card.key!=wanted:
   card.root.queue_free();cards[i]=_source_card(wanted);card=cards[i]
  _apply_pose(card,pose)
  if is_instance_valid(card.highlight):
   card.highlight.visible=phase=="mulligan" and not game.flow.selected.has(i)
   if card.highlight.visible:
    var state_id=7 if game.is_pointer_hover_allowed() and card_contains(i,game.pointer) else 5
    var material: ShaderMaterial=card.highlights.get(state_id)
    if card.highlight.material_override!=material:card.highlight.material_override=material
    if material!=null:material.set_shader_parameter("_ShaderTime",fmod(float(game.elapsed)/20.0,65535.0))
  _selection(i,card)
 if phase=="intro" and not added_hidden_card and not _deal_particles_ready and not shake_started:
  if prepare_deal_banner_step():prepare_deal_particle_step()
 if phase=="mulligan" and button_birth_age>=0 and not game.mouse_down:
  _prepare_dismissal_particle()
 _set_tooltip_active(phase=="mulligan" and not game.flow.selected.is_empty())
 _audio_tick(t)
 # Run one slice per emitter on this thread while the background slices
 # are active. Join them only after all of this work is complete.
 for player: ParticleSolver in queued_seeks:
  player.run_queued_foreground(queued_seeks[player])
 for row in particles:
  var player: ParticleSolver=row.node
  var age: float=match_time-float(row.start)
  player.visible=age>=0.0
  if not player.visible:continue
  var pending: ParticleSolver.QueuedSeek=queued_seeks.get(player)
  if pending!=null:player.finish_leaf_seek(pending)
  else:player.seek(age)
  if player.material is ShaderMaterial:player.material.set_shader_parameter("_UnityTimeX",float(game.elapsed)/20.0)

func _enter_phase(next:String):
 if next=="replace":
  replacement_choices_age=choices_age;replacement_launch_positions.clear()
  for rank in game.flow.selected.size():
   var index:int=game.flow.selected[rank]
   # Source MoveTo starts at the physical current pose. Later staggered launches
   # see the continuing first-player spread, not a snap at confirmation.
   replacement_launch_positions[index]=cards[index].pose.position if rank==0 and cards.has(index) else _choices_position(index,choices_age+rank*.5)
 phase=next;phase_frames=0;played.clear()
 if phase=="deal":
  deal_started_at=match_time;_start_particles(ui.banner,0.0)
 elif phase=="mulligan":
  choices_age=0.0;button_birth_age=-1.0;_place_confirm()
 elif phase=="replace":
  for row in particles:
   if is_instance_valid(row.node):row.node.queue_free()
  particles.clear()
  play_audio("dismiss")
  _start_particles(ui.confirm,0.2,"FX_Evaporate")
func _place_confirm():
 # DealStartingCards0x6005c90:0dfb-0e6e overwrites prefab position/Euler.
 var hero_z:float=game.source_phone_layout.snapshot.items.friendly_hero.source_pose.origin.z
 if is_instance_valid(game.spatial_scene.phone_board_actors):
  var entry:Dictionary=game.spatial_scene.phone_board_actors.actors.get("hero:0",{})
  if not entry.is_empty():hero_z=SourceProjection.render_to_source(entry.actor.root.global_position).z
 var scale_value:Vector3=ui.confirm.root.scale
 ui.confirm.root.transform=Transform3D(Rotation.source_basis(Vector3(90,90,90)).scaled(scale_value),Vector3(anchor("StartingHandZone").x,anchor("Zone_Friendly_Hand").y,hero_z))

func _prepare_dismissal_particle() -> void:
 var spec: Dictionary=ui.confirm.particles.get(DISMISS_EMITTER,{})
 if spec.is_empty() or spec.renderer.is_empty():return
 var snapshot := [cosmetic.state,spec.node.global_basis,spec.node.scale]
 if snapshot==_dismissal_prepared_snapshot:return
 if snapshot!=_dismissal_candidate:
  _dismissal_candidate=snapshot
  _dismissal_stable_frame=phase_frames+2
  return
 # Let hover and selection settle before preparing a new seeded sample.
 if phase_frames<_dismissal_stable_frame:return
 if is_instance_valid(_prepared_dismissal):_prepared_dismissal.queue_free()
 _deal_particle_rng.state=cosmetic.state
 _prepared_dismissal=_create_particle(spec,_deal_particle_rng.randi(),true)
 transmission.prepare_surface_material(_prepared_dismissal.material,true)
 _dismissal_prepared_snapshot=snapshot

func _start_particles(state:Dictionary,start:float,filter:String=""):
 for key in state.particles:
  var spec:Dictionary=state.particles[key]
  if filter!="":
   var accepted=false
   var ancestor:Node=spec.node
   while is_instance_valid(ancestor) and ancestor!=state.root:
    if str(ancestor.name).to_lower().contains(filter.to_lower()):accepted=true;break
    ancestor=ancestor.get_parent()
   if not accepted:continue
  if spec.renderer.is_empty():continue
  var particle_seed:=cosmetic.randi()
  var player: Node3D
  if key==DISMISS_EMITTER:
   player=_prepared_dismissal
   _prepared_dismissal=null
  else:
   player=_prepared_deal_particles.get(spec.system.key)
   _prepared_deal_particles.erase(spec.system.key)
  if is_instance_valid(player):
   # An intervening cosmetic event or a changed emitter pose needs a fresh
   # exact time-zero sample. The hidden preview has never entered the timeline.
   var frame: Transform3D=spec.node.global_transform
   if player.instance_seed!=particle_seed or player.source_node!=spec.node or player.last_local_scale!=spec.node.scale or player.compatibility_basis!=world.global_basis:
    player.queue_free()
    player=null
   elif player.last_emitter!=frame:
    if key==DISMISS_EMITTER and player.last_emitter.basis.is_equal_approx(frame.basis):
     _relocate_dismissal(player,frame)
    else:
     player.queue_free()
     player=null
  if player==null:
   player=_create_particle(spec,particle_seed,false)
  else:
   # Preparation already sampled age zero with this seed and emitter pose.
   player.reparent(world,false)
   player.show()
  particles.append({"node":player,"start":match_time+start})

func _relocate_dismissal(player: Node3D, frame: Transform3D) -> void:
 # Hover translates the emitter under the button. This collisionless local
 # burst keeps its sampled motion and draws at the new pose after the delay.
 var motion: Basis=player._motion_basis(frame,player.last_local_scale)
 for particle in player.particles:
  particle.birth_frame=frame
  particle.start=frame*particle.shape_point
  particle.motion_basis=motion
 player.last_emitter=frame
 player.source_transform=frame

func _create_particle(source:Dictionary,particle_seed:int,dormant:bool)->Node3D:
 var player=ParticleSolver.new()
 player.visible=not dormant
 var spec:=source.duplicate()
 spec.autoplay=true
 spec.source_scope_root=world
 spec.compatibility_basis=world.global_basis
 player.setup(spec,assets,world,particle_seed)
 # The paired worlds discover the emitter when its renderer is attached
 # during the deal, in the same order as an event-time allocation.
 if dormant:player.reparent(self,false)
 return player
func _button_sample(t:float):
 var enabled=ui.confirm.nodes.get(PREFIX+"-990170164037840339")
 var disabled=ui.confirm.nodes.get(PREFIX+"8618818023545999917")
 if is_instance_valid(enabled):enabled.visible=phase=="mulligan" and t>=0.2
 if is_instance_valid(disabled):disabled.visible=false
 var echo=ui.confirm.nodes.get(PREFIX+"2957582161440772653")
 if is_instance_valid(echo):
  var path:String=ui.confirm.root.get_path_to(echo)
  assets.sample_clip(ui.confirm,"AllyInHandScryLines",t*(1.5 if phase=="mulligan" else 2.0),path)
 var alpha=clampf((t-.2)/.4,0,1) if phase=="mulligan" else 1.0-clampf(t/.3,0,1)
 assets.set_labels_alpha(ui.confirm,alpha)
 var button:Node3D=ui.confirm.nodes[PREFIX+"-8031207015573253587"]
 var bone:Node3D=ui.confirm.nodes[PREFIX+"8981422828628578861"]
 if phase=="mulligan" and game.is_pointer_hover_allowed() and confirm_contains(game.pointer):button.global_position=bone.global_position
 else:button.position=button_original_position
func _selection_nodes(index:int)->Dictionary:
 var id="selection:"+str(index)
 if not ui.has(id):
  ui[id]={"x":assets.instantiate_opening(roots.mulliganXlabelPrefab,tooltip_world,mobile),"text":assets.instantiate_opening(roots.mulliganReplaceLabelPrefab,tooltip_world,mobile)}
  ui[id].x.root.hide()
  ui[id].text.root.hide()
  if mobile:ui[id].text.root.scale=Vector3.ONE*.9
 return ui[id]
func _selection(index:int,card:Dictionary):
 var row:=_selection_nodes(index)
 var selected=phase=="mulligan" and game.flow.selected.has(index)
 if selected:
  var basis:=Rotation.source_basis(card.pose.rotation).scaled(Vector3.ONE*(1.700000047683716 if mobile else 1.91))
  var mark:=Transform3D(basis,card.pose.position)
  var caption:Vector3=card.pose.position+Vector3(0,.1,-1.1 if mobile else -float(layout.StartingHandZone.desktop.bounds_size[2])/2.6)
  if row.x.root.transform!=mark or row.text.root.position!=caption:
   row.x.root.transform=mark
   row.text.root.position=caption
   _tooltip_dirty=true
 if row.x.root.visible!=selected:
  row.x.root.visible=selected
  row.text.root.visible=selected
  _tooltip_dirty=true

func _choices_position(index:int,age:float)->Vector3:
 var target:Vector3=row_position(index)
 if game.flow.first_hand_count!=3:return target
 return Motion.spread_position(row_position(index,true),target,Timeline.deal_age_during_choices(age,true)-Timeline.spread_start())

func _card_pose(index:int,t:float)->Dictionary:
 # Motion helper owns the source spline/ease contract. The local match already
 # resolves replacement IDs synchronously; no visual timer chooses any card.
 var count:int=game.flow.first_hand_count
 var target:Vector3=row_position(index)
 var pose={"position":target,"rotation":Vector3.ZERO,"scale":Motion.card_scale(mobile),"visible":phase!="intro","key":game.flow.opening_hand[index]}
 if phase=="deal":
  var local:float=t-deal_delay(index)
  var initial:Vector3=row_position(index,count==3)
  pose.position=Motion.deal_position(_deck_top(),initial,local)
  pose.rotation=Motion.deal_rotation(Motion.DECK_EULER,local)
  pose.scale=Motion.deal_scale(Motion.DECK_SCALE,local,mobile)
  pose.visible=local>=0
  if count==3 and t>=Timeline.spread_start():pose.position=Motion.spread_position(initial,target,t-Timeline.spread_start())
  return pose
 if phase=="mulligan":pose.position=_choices_position(index,t)
 if phase=="replace":pose.position=_choices_position(index,replacement_choices_age+t)
 if phase=="replace" and game.flow.selected.has(index):
  var rank:int=game.flow.selected.find(index);var out_start:float=rank*.5;var in_start:float=game.flow.selected.size()*.5+rank*.5
  var history:Dictionary=game.flow.replacement_history[rank]
  if t<game.flow.selected.size()*.5:
   pose.key=history.old
   if t>=out_start:
    var start:Vector3=replacement_launch_positions.get(index,target)
    pose.position=Motion.replacement_out_position(start,anchor("MulliganedCardsPosition"),anchor("Zone_Friendly_Deck"),t-out_start)
    _replacement_clip(pose,maxf(0,t-out_start),false)
  else:
   pose.key=history.new;pose.position=Motion.replacement_in_position(_deck_top(),anchor("MulliganedCardsPosition"),target,t-in_start);pose.visible=t>=in_start
   _replacement_clip(pose,maxf(0,t-in_start),true)
 if phase in ["coin","gather"] and game.get("native_phone_hand")!=null:
  var rest:Dictionary=game.native_phone_hand.source_pose(index,count+(1 if game.flow.first_side==1 else 0),false)
  var age=t if phase=="coin" else coin_motion_age+t
  # The short exponential tween puts most of the phone card displacement into
  # its first few frames. A shared ease keeps the fan motion readable at 60 Hz.
  var travel := smoothstep(0.0, 0.5, age) if mobile else Rotation.ease_out_expo_progress(age,.5)
  var shape := travel if mobile else Rotation.ease_out_expo_progress(age,.25)
  pose.position=target.lerp(rest.position,travel)
  pose.rotation=Rotation.interpolate(Vector3.ZERO,rest.rotation,shape)
  pose.scale=pose.scale.lerp(rest.scale,shape)
 return pose
func _replacement_clip(pose:Dictionary,age:float,reverse:bool):
 var node_name="MulliganCardFlipDownToDeck_iPhone" if mobile else "MulliganCardFlipDownToDeck"
 var data:Dictionary=assets.clips[node_name].data
 var duration:float=float(data.m_MuscleClip.m_StopTime)
 var t=clampf(duration-age if reverse else age,0,duration)
 for track in data.get("m_RotationCurves",[]):pose.quaternion=Curves.quaternion_curve(track.curve,t)
 for track in data.get("m_ScaleCurves",[]):pose.scale=Curves.vector_curve(track.curve,t,pose.scale)
func _audio_tick(t:float):
 if phase=="deal":
  for i in game.flow.first_hand_count:
   var node_name="deal:"+str(i)
   if t>=deal_delay(i)+.04 and not played.has(node_name):played[node_name]=true;play_audio("deal")
 elif phase=="replace":
  if t>=.2 and not played.has("button_death"):played.button_death=true;play_audio("button_death")
  for rank in game.flow.selected.size():
   var node_name="replace:"+str(rank)
   if t>=game.flow.selected.size()*.5+rank*.5+.5 and not played.has(node_name):played[node_name]=true;play_audio("replace")
func play_audio(event:String):
 if disposed or not Audio.permitted(game):return
 var paths={"keep":"keep_GM_ChatWarning.wav","reject":"reject_HeroDropItem1.wav","deal":"deal_FX_GameStart09_CardsOntoTable.wav","dismiss":"dismiss_FX_GameStart28_CardDismissWoosh2_v2.wav","replace":"replace_FX_GameStart30_CardReplaceSingle.wav","button_birth":"button_birth_floating_button_appears.wav","button_death":"button_death_floating_button_press.wav"}
 if not paths.has(event):return
 var player=AudioStreamPlayer.new();player.bus=&"SFX";add_child(player);player.stream=load("res://assets/original_opening/audio/"+paths[event]);player.pitch_scale=cosmetic.randf_range(.9,1.1) if event in ["keep","reject"] else 1.0;player.volume_db=linear_to_db(.5 if event.begins_with("button_") else 1.0);player.finished.connect(player.queue_free);player.play()
func project(point:Vector3)->Vector2:
 return camera.unproject_position(SourceProjection.REFLECTION*point)*game.presentation_size/Vector2(viewport.size)-game.presentation_offset
func card_contains(index:int,point:Vector2)->bool:
 if not cards.has(index) or cards[index].pose.is_empty():return false
 var pixel:Vector2=(point+game.presentation_offset)*Vector2(viewport.size)/game.presentation_size
 var origin:Vector3=SourceProjection.render_to_source(camera.project_ray_origin(pixel))
 var direction:Vector3=SourceProjection.render_to_source(camera.project_ray_normal(pixel))
 return Hit.ray_distance(origin,direction,cards[index].pose,game.definitions[cards[index].key].kind!="minion")>=0
func confirm_contains(point:Vector2)->bool:
 # DealStartingCards enables the root Collider directly. Use a ray/OBB hit,
 # not a screen rectangle or a second child collider from the visual prefab.
 var collider:Dictionary=assets.component(roots.confirm,"BoxCollider")
 if collider.is_empty():return false
 return _hit_box(ui.confirm.root,Curves.vec(collider.data.m_Center),Curves.vec(collider.data.m_Size),point)
func _hit_box(node:Node3D,center:Vector3,size:Vector3,point:Vector2)->bool:
 var pixel:Vector2=(point+game.presentation_offset)*Vector2(viewport.size)/game.presentation_size
 var inverse:Transform3D=node.global_transform.affine_inverse()
 var origin:Vector3=inverse*camera.project_ray_origin(pixel)
 var direction:Vector3=inverse.basis*camera.project_ray_normal(pixel)
 return AABB(center-size*.5,size).intersects_ray(origin,direction)!=null
func opening_position(index:int)->Vector2:
 return project(row_position(index))
func _sample_heroes():
 if not is_instance_valid(game.spatial_scene.phone_board_actors):return
 var holder=game.spatial_scene.phone_board_actors
 for side in range(2):
  var entry:Dictionary=holder.actors.get("hero:"+str(side),{})
  if entry.is_empty():continue
  var actor:Dictionary=entry.actor
  if match_time>=1.57+intro_extension:
   var blend:float=Lighting.blend(match_time-1.57-intro_extension)
   for material in actor.materials.get(PREFIX+"-5325575736001315186",[]):
    if material is ShaderMaterial:material.set_shader_parameter("_LightingBlend",blend)
  if not hero_saved.has(side):
   hero_saved[side]={"root":actor.root,"transform":actor.root.transform,"gems":[],"lighting":[]}
   for material in actor.materials.get(PREFIX+"-5325575736001315186",[]):
    if material is ShaderMaterial:hero_saved[side].lighting.append({"material":material,"value":material.get_shader_parameter("_LightingBlend")})
   for path in ["RootObject/DecorationRoot/HealthObject","RootObject/DecorationRoot/AttackObject"]:
    var gem=actor.paths.get(path)
    if is_instance_valid(gem):hero_saved[side].gems.append({"node":gem,"visible":gem.visible})
  # EndMulligan0x6005c50 shows health/attack immediately before hand layout.
  for gem in hero_saved[side].gems:gem.node.visible=gem.visible and phase in ["coin","gather"]
  if match_time<2.6333334+intro_extension:
   var clip=("hisheroAnimatesToPosition" if side==0 else "myheroAnimatesToPosition")+("_iPhone" if mobile else "")
   assets.sample_clip(actor,str(assets.objects[roots[clip]].name),maxf(0,match_time-1.1-intro_extension))
  else:actor.root.transform=hero_saved[side].transform
func _restore_heroes():
 for row in hero_saved.values():
  if is_instance_valid(row.root):row.root.transform=row.transform
  for gem in row.gems:
   if is_instance_valid(gem.node):gem.node.visible=gem.visible
  for lighting in row.lighting:
   if is_instance_valid(lighting.material):lighting.material.set_shader_parameter("_LightingBlend",lighting.value)
 hero_saved.clear()

func _apply_intro_shake(projection):
 if projection==null or shake_finished:return
 var age:float=match_time-1.57-intro_extension
 if age<0:return
 if not shake_started:
  shake_capture=SourceProjection.render_to_source(projection.camera.global_position);shake_started=true
 var offset:Vector3=Shake.draw_offset(age,cosmetic.randf_range)
 projection.camera.global_position=SourceProjection.source_to_render(shake_capture+offset)
 if age>=Shake.DURATION:shake_finished=true
