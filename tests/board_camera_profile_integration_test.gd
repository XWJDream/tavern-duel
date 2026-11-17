extends SceneTree
const Policy = preload("res://scripts/source_board_camera_policy.gd")

func _initialize(): call_deferred("run")

func run():
 Policy.qa_phone_platform = true
 var game = load("res://main.tscn").instantiate()
 var registration = game.find_child("SourcePhoneLayout", true, false)
 assert(registration != null)
 var profile = Policy.DEFAULT_CAMERA.duplicate(true)
 profile.field_of_view = 46.0
 for i in profile.aspect_positions.size(): profile.aspect_positions[i].x += 0.8
 registration.camera_profile = profile
 root.add_child(game)
 await process_frame
 game.set_process(false)
 var bridge = game.original_board_bridge
 assert(bridge.probe.camera_profile == profile)
 for canvas in [Vector2(1600, 900), Vector2(2000, 900)]:
  game.presentation_size = canvas
  game.presentation_offset = (canvas - Vector2(1600, 900)) * 0.5
  game.board_render_target_size = Vector2i(canvas)
  registration.refresh()
  game.source_projection = registration.context
  bridge.set_render_size(Vector2i(canvas))
  assert(is_equal_approx(bridge.probe.camera.fov, 46.0))
  assert(bridge.probe.camera.global_transform.is_equal_approx(registration.camera.global_transform))
  for uv in [Vector2(.2, .3), Vector2(.5, .5), Vector2(.8, .7)]:
   var pixel = uv * canvas
   assert(bridge.probe.camera.project_ray_origin(pixel).is_equal_approx(registration.camera.project_ray_origin(pixel)))
   assert(bridge.probe.camera.project_ray_normal(pixel).is_equal_approx(registration.camera.project_ray_normal(pixel)))
  assert(registration.context.apply_camera_source_offset(Vector3(.2, .1, .05)))
  bridge.sync_source_camera()
  assert(bridge.probe.camera.global_transform.is_equal_approx(registration.camera.global_transform))
 print("BOARD_CAMERA_PROFILE_INTEGRATION_PASS shared Inspector camera profile drives board, input, resize and shake")
 game.queue_free()
 quit()
