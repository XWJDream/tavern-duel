extends SceneTree
const Layout = preload("res://scripts/source_phone_board_layout.gd")
const Policy = preload("res://scripts/source_board_camera_policy.gd")
const Scene = preload("res://scenes/layout/source_phone_layout.tscn")

func _initialize(): call_deferred("run")

func run():
 # Compare migrated native transforms and geometry with the archived extraction.
 var old_zones = JSON.parse_string(FileAccess.get_file_as_string(Layout.SOURCE_PATH)).rows
 var asset = preload("res://resources/layout/phone_board_layout.tres")
 var old_interaction = JSON.parse_string(FileAccess.get_file_as_string(Layout.INTERACTION_PATH))
 for zone in asset.zones:
  var old_pose = old_interaction.end_turn.world_matrix if zone.zone_name == &"EndTurnButton" else old_zones[str(zone.zone_name)].phone_world_matrix
  assert(zone.pose.is_equal_approx(Layout.matrix(old_pose)))
  if str(zone.zone_name).ends_with("_Play"):
   var old_bounds = old_zones[str(zone.zone_name)].collider_bounds
   var current = zone.to_row().collider_bounds
   assert(current.center.is_equal_approx(Layout.vector(old_bounds.center)))
   assert(current.size.is_equal_approx(Layout.vector(old_bounds.size)))
 for key in asset.collider_profiles:
  var boxes = asset.collider_profiles[key]
  for i in range(boxes.size()):
   var original = old_interaction.colliders[key][i]
   assert(boxes[i].relative_pose.is_equal_approx(Layout.matrix(original.relative_matrix)))
   assert(boxes[i].bounds.get_center().is_equal_approx(Layout.vector(original.local_center)))
   assert(boxes[i].bounds.size.is_equal_approx(Layout.vector(original.local_size)))
 var old_visuals = JSON.parse_string(FileAccess.get_file_as_string(Layout.VISUAL_PATH)).profiles
 for key in asset.visual_profiles:
  var boxes = asset.visual_profiles[key]
  for i in range(boxes.size()):
   var original = old_visuals[key][i]
   assert(boxes[i].relative_pose.is_equal_approx(Layout.matrix(original.actor_relative_matrix)))
   assert(boxes[i].bounds.get_center().is_equal_approx(Layout.vector(original.mesh_local_bounds.center)))
   assert(boxes[i].bounds.size.is_equal_approx(Layout.vector(original.mesh_local_bounds.size)))
 assert(asset.mana.friendly_counter_pose.is_equal_approx(Layout.matrix(old_interaction.mana.friendly_large_resource.root_world_matrix)))
 assert(asset.mana.opposing_counter_pose.is_equal_approx(Layout.matrix(old_interaction.mana.opposing_large_resource.root_world_matrix)))
 assert(asset.mana.gem_pose.is_equal_approx(Layout.matrix(old_interaction.mana["ManaGemBone:7409025516337681387"].world_matrix)))
 # Inspector edits must be used in the actual layout, rather than cached JSON.
 var edited = asset.duplicate(true)
 var hero: Resource
 for zone in edited.zones:
  if zone.zone_name == &"Zone_Friendly_Hero": hero = zone
 var original_pose: Transform3D = hero.pose
 hero.pose.origin += Vector3(2, 0, 0)
 var normal = Layout.recovered_items(3, 3)
 var changed = Layout.recovered_items(3, 3, {}, edited)
 assert(changed.friendly_hero.center_world.is_equal_approx(original_pose.origin + Vector3(2, 0, 0)))
 assert(normal.friendly_hero.center_world.is_equal_approx(original_pose.origin))
 var old_camera = JSON.parse_string(FileAccess.get_file_as_string(Policy.PHONE_PATH))
 var camera_asset = Policy.DEFAULT_CAMERA
 assert(camera_asset.root_transform.is_equal_approx(Policy.raw_transform(old_camera.root_transform)))
 assert(camera_asset.camera_transform.is_equal_approx(Policy.raw_transform(old_camera.camera_transform)))
 var registration = Scene.instantiate()
 root.add_child(registration)
 var viewport: SubViewport = registration.get_node("RegistrationViewport")
 viewport.size = Vector2i(1600, 900)
 var rig: Node3D = viewport.get_node("CameraRig")
 var camera: Camera3D = rig.get_node("Camera3D")
 var custom_camera = camera_asset.duplicate(true)
 custom_camera.field_of_view = 50.0
 Policy.apply(camera, rig, {}, Vector2(1600, 900), true, custom_camera)
 assert(is_equal_approx(camera.fov, 50.0))
 assert(registration.layout_resource == asset)
 assert(registration.camera_profile == camera_asset)
 registration.free()
 print("BOARD_LAYOUT_RESOURCE_PASS archived geometry equivalence, editable zone pose, editable camera FOV, native camera scene")
 quit()
