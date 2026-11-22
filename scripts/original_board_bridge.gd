extends Node
## Stage A: original perspective board rendered once behind 2.5D game actors.
## All visible content is moved by the host WorldPresentation, not this camera.
@export var board_scene: PackedScene = preload("res://scenes/board/board_controller.tscn")
var game
var source_opening=preload("res://scripts/source_phone_board_opening.gd").new()
const RenderResolution = preload("res://scripts/render_resolution_policy.gd")
var render_size := Vector2i(1600,900)

func set_render_size(value:Vector2i):
 render_size=value
 if is_instance_valid(viewport) and is_instance_valid(probe):
  viewport.size=render_size
  _sync_camera_extent()
 if is_instance_valid(game) and is_instance_valid(game.board_sprite):game.board_sprite.scale=game.presentation_size/Vector2(render_size)
var viewport:SubViewport
var probe
var building_probe
var active_board_scene: PackedScene
var closed=false
var match_count=0
var advance_count=0
var accepted_clicks=0
var audio_enabled=true
var generation=0
var reset_pending=false
var waiting_for_cache=false
var ready_cache_frames=0
var build_wait_frames=0
var last_cache_gate={}
func setup(host):
 game=host
 render_size=host.board_render_target_size
 viewport=get_node_or_null("OriginalBoardViewport")
 if viewport==null:
  var scene=load("res://scenes/presentation/original_board_view.tscn").instantiate()
  viewport=scene.get_node("OriginalBoardViewport");scene.remove_child(viewport);scene.free();add_child(viewport)
 audio_enabled=host.sound_enabled and DisplayServer.get_name()!="headless"
 _request_build()
func _request_build():
 active_board_scene=board_scene
 if DisplayServer.get_name()=="headless":
  _build_probe();return
 waiting_for_cache=true;ready_cache_frames=0
 building_probe=board_scene.instantiate()
 if game.native_initial_loading and building_probe.has_method("request_scene_load") and building_probe.build_on_ready:
  building_probe.staged_build=true
func _build_probe():
 waiting_for_cache=false;ready_cache_frames=0
 preload("res://scripts/legacy_color_domain.gd").configure(viewport)
 viewport.size=render_size;viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
 if not is_instance_valid(building_probe):building_probe=board_scene.instantiate()
 building_probe.host_driven=true
 building_probe.interaction_audio_enabled=audio_enabled
 if is_instance_valid(game.source_phone_layout):building_probe.camera_profile=game.source_phone_layout.camera_profile
 viewport.add_child(building_probe)
 if building_probe.get("staged_build")!=true or building_probe.build_complete:_publish_probe()

func _publish_probe():
 probe=building_probe
 building_probe=null
 viewport.size=render_size
 generation+=1
 _sync_camera_extent()
 source_opening.bind(probe)
 _sync_opening_board(0.0)
func _sync_camera_extent():
 if not is_instance_valid(probe) or not is_instance_valid(probe.camera):return
 if is_instance_valid(game.source_phone_layout):probe.camera_profile=game.source_phone_layout.camera_profile
 probe.refresh_source_camera(game.presentation_size)
 sync_source_camera()
func get_texture():return viewport.get_texture() if is_instance_valid(viewport) else null
static func card_cache_ready(cards:Dictionary,pending_freezes:Dictionary,draw_pending:bool,retired_count:int)->bool:
 if cards.is_empty() or not pending_freezes.is_empty() or draw_pending or retired_count>0:return false
 for state in cards.values():
  if not state.get("rt_cache_baked",false) or state.get("rt_cache_dirty",true):return false
 return true
func _cache_gate()->Dictionary:
 if is_instance_valid(game) and game.native_card_loader.has_pending():return {"ready":false,"reason":"waiting_for_serial_card_queue"}
 if not is_instance_valid(game) or not is_instance_valid(game.native_card_renderer):return {"ready":false,"reason":"waiting_for_card_renderer"}
 var renderer=game.native_card_renderer
 var controller=renderer.texture_cache_controller
 if not is_instance_valid(controller) or not controller.enabled or not controller.auto_bake:return {"ready":false,"reason":"card_cache_disabled"}
 var is_ready=card_cache_ready(renderer.cards,renderer.pending_freezes,controller.draw_pending,game.retired_native_renderers.size())
 return {"ready":is_ready,"cards":renderer.cards.size(),"pending_freezes":renderer.pending_freezes.size(),"retired_renderers":game.retired_native_renderers.size(),"draw_pending":controller.draw_pending,"reason":"ready" if is_ready else "waiting_for_completed_card_cache"}
func advance(dt,defer_particles:=false):
 if closed:return
 if waiting_for_cache:
  build_wait_frames+=1;last_cache_gate=_cache_gate()
  ready_cache_frames=ready_cache_frames+1 if last_cache_gate.ready else 0
  # Cache signals precede RT shrink inside frame_post_draw. Two host frames
  # avoid overlapping the first board allocation with the attachment release.
  if ready_cache_frames>=2:
   if building_probe.get("staged_build")==true:
    if ready_cache_frames==2:building_probe.request_scene_load()
    if not building_probe.scene_load_ready():return
   _build_probe()
 elif is_instance_valid(building_probe):
  building_probe.advance_build()
  if building_probe.build_complete:_publish_probe()
 if not is_instance_valid(probe):return
 _sync_opening_board(minf(maxf(dt,0.0),0.05))
 advance_count+=1;probe.advance_host(maxf(dt,0.0),defer_particles)
 sync_source_camera()
func finish_particles():
 if is_instance_valid(probe) and is_instance_valid(probe.water_particles):
  probe.water_particles.finish_advance()
func try_pointer_press(board_position:Vector2)->bool:
 if closed or not is_instance_valid(probe) or not Rect2(Vector2.ZERO,Vector2(1600,900)).has_point(board_position):return false
 var event=InputEventMouseButton.new();event.button_index=MOUSE_BUTTON_LEFT;event.pressed=true;event.position=(board_position+game.presentation_offset)*Vector2(viewport.size)/game.presentation_size
 var accepted=probe.handle_host_input(event)
 if accepted:accepted_clicks+=1
 return accepted
func set_audio(enabled:bool):
 audio_enabled=enabled
 var board=probe if is_instance_valid(probe) else building_probe
 if not is_instance_valid(board):return
 board.interaction_audio_enabled=enabled
 for controller in [board.door_interaction,board.window_lamp_interaction,board.arch_interactions,board.kite_interactions,board.pumpkin_interaction,board.bush_interactions,board.water_interactions]:
  if is_instance_valid(controller):controller.audio_enabled=enabled
 # Existing and new players are routed through host SFX bus. Host owns mute/gain.
func reset_for_match():
 match_count+=1
 if match_count==1 or closed:return
 # A pending first build is already a fresh board and has never been played.
 if reset_pending or is_instance_valid(building_probe):return
 if active_board_scene==board_scene and is_instance_valid(probe) and probe.has_method("can_reset_for_match") and probe.can_reset_for_match():
  probe.reset_for_match()
  source_opening.bind(probe)
  _sync_camera_extent()
  generation+=1
  return
 reset_pending=true
 if is_instance_valid(probe):
  if is_instance_valid(probe.camera):probe.camera.current=false
  probe.close_probe();probe.queue_free()
 probe=null;source_opening.bind(null)
 viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED;viewport.size=Vector2i(2,2)
 waiting_for_cache=false;ready_cache_frames=0
 call_deferred("_finish_reset")
func _finish_reset():
 if closed or not reset_pending:return
 reset_pending=false
 _request_build()
func get_audit():
 return {"closed":closed,"waiting_for_cache":waiting_for_cache,"build_wait_frames":build_wait_frames,"last_cache_gate":last_cache_gate,"generation":generation,"advance_count":advance_count,"accepted_clicks":accepted_clicks,"viewports":1 if is_instance_valid(viewport) else 0,"host_driven":is_instance_valid(probe) and probe.host_driven,"camera_offset_applied":false,"stage":"A: original board perspective; actors remain existing 2.5D","source":probe.get_audit() if is_instance_valid(probe) and not closed else {},"opening_board":source_opening.get_audit()}
func close():
 if closed:return
 closed=true;waiting_for_cache=false
 if is_instance_valid(building_probe):
  building_probe.close_probe()
  if building_probe.is_inside_tree():building_probe.queue_free()
  else:building_probe.free()
  building_probe=null
 if is_instance_valid(game) and is_instance_valid(game.board_sprite):game.board_sprite.texture=null
 if is_instance_valid(probe):probe.close_probe();probe.queue_free()
 probe=null;source_opening.bind(null)
 if is_instance_valid(viewport):viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED;viewport.queue_free()
 viewport=null
func _exit_tree():close()

func sync_source_camera()->bool:
 # Host calls after its one shake sample. The board is a camera follower when
 # the phone controller owns registration; never shake board geometry itself.
 if not is_instance_valid(probe) or not is_instance_valid(probe.camera):return false
 var context=preload("res://scripts/source_board_projection.gd").from_game(game)
 return context!=null and context.copy_camera(probe.camera)

func _sync_opening_board(delta:float):
 if not is_instance_valid(game):return
 var flow=game.get("flow")
 if flow==null:return
 var coin_active=false
 var visuals=flow.get("visuals")
 var coin=visuals.get("source_coin") if visuals!=null else null
 var player=coin.get("player") if is_instance_valid(coin) else null
 if is_instance_valid(player) and player.has_method("is_coin_object_active"):
  coin_active=player.is_coin_object_active()
 source_opening.sync({"mode":flow.get("mode"),"phase":flow.get("phase"),"phase_time":flow.get("phase_time"),"first_side":flow.get("first_side"),"coin_object_active":coin_active,"loading":game.get("native_initial_loading")==true,"game_over":game.get("game_over")==true},delta)
func skip_source_mulligan_board():
 # Explicit source SkipMulligan presentation hook. It does not skip local rules.
 source_opening.skip_mulligan()
