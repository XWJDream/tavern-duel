extends SceneTree
const Layout = preload("res://scripts/source_phone_board_layout.gd")
const Policy = preload("res://scripts/source_board_camera_policy.gd")
const Hits = preload("res://scripts/native_phone_input_hitboxes.gd")
const Zone = preload("res://scripts/resources/board_zone.gd")
const Bounds = preload("res://scripts/resources/board_bounds.gd")
const Fixture = preload("res://tests/source_phone_controller_test.gd")

func _initialize(): call_deferred("run")

func run():
 var host = Fixture.Host.new()
 root.add_child(host)
 host.allies = [{"animating":false,"pos":Vector2.ZERO},{"animating":false,"pos":Vector2.ZERO},{"animating":false,"pos":Vector2.ZERO}]
 var controller = load("res://scenes/layout/source_phone_layout.tscn").instantiate()
 controller.layout_resource = Layout.DEFAULT_LAYOUT.duplicate(true)
 controller.camera_profile = Policy.DEFAULT_CAMERA.duplicate(true)
 host.add_child(controller)
 controller.setup(host)
 var profile = controller.layout_resource
 var signals = [0]
 profile.changed.connect(func(): signals[0] += 1)
 var builds: int = controller.layout_builds
 var data_builds: int = profile.data_builds
 for i in range(30): controller.refresh()
 assert(controller.layout_builds == builds and profile.data_builds == data_builds, "Idle refresh must reuse layout and compatibility data")
 var play = profile.find_zone(&"Zone_Friendly_Play")
 var previous: Vector3 = controller.source_items.friendly_play.actors[0].source_world_position
 play.pose.origin += Vector3(2, 0, 1)
 controller.refresh()
 var after: Vector3 = controller.source_items.friendly_play.actors[0].source_world_position
 assert(after.is_equal_approx(previous + Vector3(2, 0, 1)), "The zone pose must move its slots")
 var row: Dictionary = controller.source_items.friendly_play.source_row
 assert(Layout.vector(row.collider_bounds.center).is_equal_approx(play.pose * play.local_bounds.get_center()))
 var scale_before: Vector3 = controller.source_items.friendly_play.actors[0].source_scale
 play.pose.basis = play.pose.basis.scaled(Vector3.ONE * 1.2)
 controller.refresh()
 assert(controller.source_items.friendly_play.actors[0].source_scale.is_equal_approx(scale_before * 1.2), "Zone scale must also scale its child actors")
 # An edit to the same child resource must invalidate all data caches this frame.
 var box = profile.collider_profiles["Card_Play_Ally:7379369862269225637"][0]
 var corners: Array = controller.source_items.friendly_play.actors[0].hit_polygon_world
 box.bounds.size.x *= 0.7
 controller.refresh()
 assert(corners != controller.source_items.friendly_play.actors[0].hit_polygon_world)
 var slots: Array = controller.source_items.friendly_play.slots_world
 play.width_modifiers[3] += 0.1
 controller.refresh()
 assert(slots != controller.source_items.friendly_play.slots_world, "Packed-array edits must invalidate slot spacing")
 var extra = Zone.new()
 extra.zone_name = &"AdditionalAnchor"
 profile.zones.append(extra)
 controller.refresh()
 extra.pose.origin.x = 3
 var rows: Dictionary = Layout.source_data(Layout.SOURCE_PATH, profile).rows
 assert(rows.AdditionalAnchor.phone_world_position[0] == 3, "In-place collection edits must observe new child resources")
 var extra_box = Bounds.new()
 extra_box.bounds = AABB(Vector3.ZERO, Vector3.ONE)
 profile.collider_profiles["Card_Play_Ally:7379369862269225637"].append(extra_box)
 controller.refresh()
 assert(controller.source_items.friendly_play.actors[0].hit_polygon_world.size() == 16)
 var camera_before: Vector3 = controller.camera.position
 for i in range(3): controller.camera_profile.aspect_positions[i].x += 0.5
 controller.refresh()
 assert(not controller.camera.position.is_equal_approx(camera_before), "Camera packed-array edits must be applied this frame")
 assert(signals[0] >= 5)
 # Invalid editor configurations fail closed and recover without runtime errors.
 play.max_slots = 8
 controller.refresh()
 assert(not controller.snapshot.ready and not controller.blockers.is_empty())
 play.max_slots = 7
 controller.refresh()
 assert(controller.snapshot.ready)
 var middle: float = controller.camera_profile.aspect_anchors[1]
 controller.camera_profile.aspect_anchors[1] = controller.camera_profile.aspect_anchors[0]
 controller.refresh()
 assert(not controller.snapshot.ready)
 controller.camera_profile.aspect_anchors[1] = middle
 controller.refresh()
 assert(controller.snapshot.ready)
 controller.camera_profile = null
 controller.refresh()
 assert(not controller.snapshot.ready)
 controller.camera_profile = Policy.DEFAULT_CAMERA.duplicate(true)
 controller.refresh()
 assert(controller.snapshot.ready)
 # The button's zone is its only authored transform, including the legacy alias.
 var button = profile.find_zone(&"EndTurnButton")
 button.pose.origin.x += 1
 controller.refresh()
 assert(controller.source_items.end_turn.center_world.is_equal_approx(button.pose.origin))
 assert(profile.end_turn_pose == button.pose)
 # Input geometry observes nested edits without callers clearing the row cache.
 var input_profile = Hits.DEFAULT_PROFILE.duplicate(true)
 Hits.hitbox_profile = input_profile
 var field = input_profile.regions[0]
 var point: Vector3 = field.world_pose.origin
 var ray = {"origin":point + Vector3.UP * 20,"direction":Vector3.DOWN}
 assert(not Hits.hit_ray(ray, 12, {}, "BattlefieldHitbox").is_empty())
 var input_builds: int = input_profile.data_builds
 for i in range(30): Hits.hit_ray(ray, 12, {}, "BattlefieldHitbox")
 assert(input_profile.data_builds == input_builds)
 field.active_chain[0].active = false
 assert(Hits.hit_ray(ray, 12, {}, "BattlefieldHitbox").is_empty())
 field.active_chain[0].active = true
 field.colliders[0].enabled = false
 assert(Hits.hit_ray(ray, 12, {}, "BattlefieldHitbox").is_empty())
 field.colliders[0].enabled = true
 field.world_pose.origin.x += 100
 assert(Hits.hit_ray(ray, 12, {}, "BattlefieldHitbox").is_empty())
 input_profile.regions.append(field.duplicate(true))
 assert(not input_profile.validation_errors().is_empty(), "Duplicate input identities must be rejected")
 Hits.hitbox_profile = Hits.DEFAULT_PROFILE
 host.free()
 print("LAYOUT_RESOURCE_REVISION_PASS pose-owned geometry, nested edits, in-place collections, cache reuse and validation recovery")
 quit()
