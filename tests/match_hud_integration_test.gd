extends SceneTree

func _initialize():call_deferred("run")

func run():
 var game = load("res://main.tscn").instantiate()
 game.startup_mode = "practice"
 root.add_child(game)
 game.set_process(false)
 var presentation = game.presentation
 var hud = presentation.hud
 var tooltip: Panel = hud.get_node("%UnitTooltip")
 game.show_toast("测试提示")
 game.demo_caption = "演示说明"
 game.hover_unit = game.allies[0].id
 presentation.update_hud(game)
 assert(hud.get_node("%ToastText").text == "测试提示" and hud.get_node("%ToastText").visible)
 assert(hud.get_node("%CaptionText").text == "演示说明")
 assert(tooltip.visible and hud.get_node("%TooltipTitle").text == game.definitions[game.allies[0].key].name)
 var definition: Dictionary = game.definitions[game.allies[0].key]
 definition.name = "编辑后的名称"
 definition.desc.append("同帧更新")
 presentation.update_hud(game)
 assert(hud.get_node("%TooltipTitle").text == "编辑后的名称")
 assert(hud.get_node("%TooltipRows").get_child_count() == definition.desc.size()+2)
 game.interaction_state = game.Interaction.ATTACK_AIM
 presentation.update_hud(game)
 assert(not tooltip.visible)
 game.reference_fixture = true
 presentation.update_hud(game)
 assert(hud.get_node("%FriendlyName").get_node("TextBaseline/Text").text == "HexFrog")
 var native_endgame = game.native_endgame
 game.native_endgame = null
 game.game_over = true;game.won = true
 presentation.update_hud(game)
 assert(hud.get_node("%ResultFallback").visible and hud.get_node("%ResultTitle").text == "胜利！")
 game.combat_replay.playing = true
 presentation.update_hud(game)
 assert(not hud.get_node("%ResultFallback").visible)
 game.combat_replay.playing = false;game.native_endgame = native_endgame
 game.toast_time = 0.0;game.demo_caption = ""
 presentation.update_hud(game)
 assert(not hud.get_node("%ToastText").visible and not hud.get_node("%Caption").visible)
 await root.get_node("SoundManager").shutdown_audio()
 game.queue_free()
 await process_frame
 print("MATCH_HUD_INTEGRATION_PASS match-to-view state, hover/aim, edits, captions, result gating and names")
 quit()
