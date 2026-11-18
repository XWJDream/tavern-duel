extends SceneTree
## Verify the production scene, editor-authored overrides, restarts and the
## script-only compatibility path all use the same scene composition.
var failures: Array[String] = []
func _initialize():call_deferred("run")
func check(value:bool,message:String):
 if not value:
  failures.append(message)
  push_error(message)
func run():
 var game=load("res://main.tscn").instantiate()
 game.startup_mode="practice"
 var presentation=game.presentation
 presentation.player_hero.position += Vector2(3,2)
 presentation.friendly_row.position.y += 4
 presentation.board.position += Vector2(5,0)
 var board_position:Vector2=presentation.board.position
 root.add_child(game)
 check(game.world_canvas==presentation.world,"Game binds authored world canvas")
 check(game.original_board_bridge==presentation.board_bridge,"Game binds authored board viewport")
 check(game.source_phone_layout==presentation.layout,"Game binds authored layout resource")
 check(game.PLAYER_HERO==presentation.player_hero.position,"Hero anchor edits are applied")
 check(game.FRIEND_Y==presentation.friendly_row.position.y,"Row anchor edits are applied")
 check(game.font==presentation.body_font,"Fonts are scene resources")
 check(game.flow.audio==presentation.flow_audio,"Audio belongs to authored scene")
 check(game.native_combat==presentation.combat,"Combat belongs to authored scene")
 check(game.original_board_bridge.probe.build_complete,"Native board loads in production")
 check(game.original_board_bridge.get_child_count()==1,"Only one original board viewport")
 check(game.allies.size()==2 and game.enemies.size()==2,"Practice rules still initialize")
 await process_frame
 check(presentation.board.position==board_position,"Draw preserves editor-authored board position")
 game.input_router.active_touch_index = 4
 game.input_router.pointer_down = true
 game.start_match("practice")
 check(game.active_touch_index == -1 and not game.mouse_down,"Restart releases old hardware ownership")
 await process_frame
 await process_frame
 check(game.native_combat==presentation.combat,"Restart reuses scene services")
 check(game.original_board_bridge.get_child_count()==1,"Restart reuses authored viewport")
 check(game.original_board_bridge.probe.build_complete,"Restart restores native board")
 # The loading error is an actual responsive UI scene, usable without factories.
 presentation.show_loading_error("fixture",game.font)
 check(presentation.loading_error.visible and presentation.error_text.text.contains("fixture"),"Loading error scene is bound")
 presentation.loading_error.visible=false
 game.set_process(false)
 game.queue_free()
 await process_frame
 var script_game=load("res://scripts/game.gd").new()
 script_game.startup_mode="practice"
 root.add_child(script_game)
 check(script_game.presentation.scene_file_path=="res://scenes/presentation/match_presentation.tscn","Script-only path uses the production composition")
 script_game.set_process(false)
 script_game.queue_free()
 await process_frame
 # Main scene default remains the normal opening, not the practice fixture.
 check(change_scene_to_file("res://main.tscn")==OK,"Production main scene loads")
 await scene_changed
 check(current_scene.startup_mode=="normal" and current_scene.flow.mode=="normal","Normal opening remains default")
 current_scene.set_process(false)
 await root.get_node("SoundManager").shutdown_audio()
 current_scene.queue_free()
 await process_frame
 if failures.is_empty():print("MATCH_SCENE_COMPOSITION_PASS")
 quit(0 if failures.is_empty() else 1)
