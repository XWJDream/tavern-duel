extends SceneTree
## Loading the lightweight controller must not load both platforms' GPU assets.
const Policy=preload("res://scripts/source_board_camera_policy.gd")
const CONTROLLER="res://scenes/board/board_controller.tscn"
const DESKTOP="res://scenes/board/desktop_board.tscn"
const PHONE="res://scenes/board/phone_board.tscn"
var failures:Array[String]=[]

func _initialize():call_deferred("_run")
func check(value:bool,message:String):
 if not value:
  failures.append(message)
  push_error(message)
func _run():
 Policy.runtime_layout_verified=true
 var controller:PackedScene=load(CONTROLLER)
 check(not ResourceLoader.has_cached(DESKTOP),"Controller does not preload desktop assets")
 check(not ResourceLoader.has_cached(PHONE),"Controller does not preload phone assets")
 for phone in [false,true]:
  Policy.qa_phone_platform=phone
  var probe=controller.instantiate()
  probe.host_driven=true
  probe.interaction_audio_enabled=false
  root.add_child(probe)
  check(probe.build_complete,"Selected platform builds")
  check(probe.phone_variant==phone,"Platform gate selects expected board")
  check(ResourceLoader.has_cached(PHONE if phone else DESKTOP),"Selected platform scene is loaded")
  check(not ResourceLoader.has_cached(DESKTOP if phone else PHONE),"Other platform scene stays unloaded")
  probe.close_probe()
  probe.queue_free()
  await process_frame
  await process_frame
 Policy.qa_phone_platform=false
 if failures.is_empty():print("BOARD_LAZY_LOADING_PASS desktop and phone dependencies load separately")
 quit(0 if failures.is_empty() else 1)
