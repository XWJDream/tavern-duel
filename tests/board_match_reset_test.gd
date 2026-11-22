extends SceneTree

const Policy = preload("res://scripts/source_board_camera_policy.gd")
var failures: Array[String] = []

func _initialize():
 call_deferred("_run")

func check(ok: bool, message: String):
 if not ok:
  failures.append(message)
  push_error(message)

func _run():
 for phone in [false, true]:
  Policy.qa_phone_platform = phone
  var game = load("res://main.tscn").instantiate()
  root.add_child(game)
  game.set_process(false)
  var bridge = game.original_board_bridge
  var probe = bridge.probe
  var scene = probe.native_scene
  var wheel = probe.water_interactions
  var door = probe.door_interaction
  var particles = probe.water_particles
  var mesh: MeshInstance3D = probe.renderer_nodes.values()[0]
  var original_mesh = mesh.mesh
  var original_id = mesh.get_meta("source_mesh")
  var original_visibility = mesh.visible
  var wheel_node = probe.source_nodes[wheel.systems.mill_wheel.rotation_node]
  var original_wheel_pose: Transform3D = wheel_node.transform
  var initial_gens: int = particles.generation
  var initial_lights: int = probe.material_factory.lighting_materials.size()
  var flower = probe.bush_interactions.systems.BushFlower01
  var initial_flower: String = flower.state
  for repeat_index in 3:
   door._start("opening")
   probe.arch_interactions.click_kind("gong")
   probe.bush_interactions.click_kind("BushFlower01")
   wheel.click_kind("mill_wheel")
   probe.advance_host(0.15, true)
   if phone:
    probe.set_mulligan_lighting()
    probe.combined_surface()
    probe.raise_lights()
   mesh.visible = not original_visibility
   mesh.mesh = null
   mesh.set_meta("source_mesh","changed")
   game.start_match("practice")
   check(bridge.probe == probe and probe.native_scene == scene, "Static board reused")
   check(bridge.generation == 2+repeat_index, "Exactly one reset per match")
   check(probe.elapsed_seconds == 0 and wheel.elapsed == 0 and door.state == "closed", "Fresh clocks and door")
   check(wheel_node.transform.is_equal_approx(original_wheel_pose), "Wheel transform restored")
   check(mesh.mesh == original_mesh and mesh.visible == original_visibility and mesh.get_meta("source_mesh") == original_id, "Renderer restored")
   check(probe.bush_interactions.systems.BushFlower01.state == initial_flower, "Fresh flower FSM")
   check(particles.generation == initial_gens and particles.elapsed == 0 and not particles._advance_pending, "Emitters restarted and pending jobs drained")
   check(probe.material_factory.lighting_materials.size() <= initial_lights+particles.material_cache.size(), "No per-restart material accumulation")
   if phone:check(not probe.board_state.raised_lights and not probe.board_state.tween_active, "Fresh opening lighting")
  game.queue_free()
  await process_frame
  await process_frame
 Policy.qa_phone_platform=false
 if failures.is_empty():print("BOARD_MATCH_RESET_PASS desktop and phone restarts reuse the board and reset interaction state")
 quit(0 if failures.is_empty() else 1)
