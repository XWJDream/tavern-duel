extends SceneTree
## Run with a real display driver. Optional first user argument: capture path.
func _initialize():call_deferred("run")
func run():
 if OS.get_cmdline_user_args().has("--phone"):
  preload("res://scripts/source_board_camera_policy.gd").qa_phone_platform=true
 var game=load("res://main.tscn").instantiate()
 root.add_child(game)
 print("GRAPHICAL_SCENE_READY phone=",game.source_projection!=null)
 for frame in 1800:
  await process_frame
  if frame%120==0:print("GRAPHICAL_LOADING frame=",frame," pending=",game.native_card_loader.pending.size()," board=",is_instance_valid(game.original_board_bridge.probe))
  if not game.native_initial_loading:break
 assert(game.native_loading_error.is_empty(),game.native_loading_error)
 assert(not game.native_initial_loading,"Production scene must finish loading")
 assert(game.spatial_scene==game.presentation.actors)
 assert(game.spatial_view==game.presentation.actors_view)
 assert(game.native_turn_ui==game.presentation.turn_ui)
 assert(game.native_transmission==game.presentation.transmission)
 assert(game.original_board_bridge.probe.build_complete)
 assert(game.spatial_post.visible)
 for frame in 120:await process_frame
 await RenderingServer.frame_post_draw
 var args=OS.get_cmdline_user_args()
 if not args.is_empty():assert(root.get_texture().get_image().save_png(args[0])==OK)
 await root.get_node("SoundManager").shutdown_audio()
 game.queue_free()
 await process_frame
 print("MATCH_GRAPHICAL_SMOKE_PASS")
 quit()
