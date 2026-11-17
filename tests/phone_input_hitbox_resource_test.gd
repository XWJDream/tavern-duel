extends SceneTree
const Hits = preload("res://scripts/native_phone_input_hitboxes.gd")
const Layout = preload("res://scripts/source_phone_board_layout.gd")

func _initialize(): call_deferred("run")

func run():
 var original: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/native_cards/phone_input_hitboxes.json")).rows
 var native_rows: Dictionary = Hits.source_rows()
 var asset = Hits.DEFAULT_PROFILE
 assert(asset.regions.size() == original.size())
 for region in asset.regions:
  var old: Dictionary = original[str(region.source_key)]
  assert(region.world_pose.is_equal_approx(Layout.matrix(old.phone_world_matrix)))
  assert(region.layer == int(old.layer))
  assert(Array(region.hierarchy) == old.chain_child_to_root)
  for i in range(region.active_chain.size()):
   var member = region.active_chain[i]
   assert(str(member.member_name) == old.serialized_active_chain[i].name)
   assert(member.active == old.serialized_active_chain[i].active)
   assert(member.layer == int(old.serialized_active_chain[i].layer))
  for i in range(region.colliders.size()):
   var box = region.colliders[i]
   var before: Dictionary = old.colliders[i]
   assert(box.enabled == before.enabled and box.is_trigger == before.is_trigger)
   assert(str(box.collider_type) == before.type)
   assert(box.bounds.get_center().is_equal_approx(Layout.vector(before.data.m_Center)))
   assert(box.bounds.size.is_equal_approx(Layout.vector(before.data.m_Size)))
 var checks := 0
 # Compare actual hit selection and hit points, including rotated overlapping OBBs.
 for x in range(-28, 25, 3):
  for z in range(-20, 17, 3):
   var ray = {"origin":Vector3(x, 40, z),"direction":Vector3.DOWN}
   for layer in [12, 16]:
    for overrides in [{}, {"HeroHitboxForPhone":true}, {"Colliders":false}]:
     for filter_name in ["", "BattlefieldHitbox", "HeroHitboxForPhone", "PassActionArea", "DeckActionArea", "TargettingSlushZoneForPhone"]:
      Hits.rows = original
      var before = Hits.hit_ray(ray, layer, overrides, filter_name)
      Hits.rows = native_rows
      var after = Hits.hit_ray(ray, layer, overrides, filter_name)
      assert(before.is_empty() == after.is_empty())
      if not before.is_empty():
       assert(before.name == after.name and before.layer == after.layer)
       assert(before.position.distance_to(after.position) < 0.0001)
      checks += 1
 # Inspector edits to pose, layer and inherited activity must control picking.
 var edited = asset.duplicate(true)
 var field = edited.regions[0]
 field.world_pose.origin.x += 100
 field.layer = 7
 Hits.hitbox_profile = edited
 var point: Vector3 = field.world_pose.origin
 var moved_ray = {"origin":point + Vector3.UP * 30,"direction":Vector3.DOWN}
 assert(not Hits.hit_ray(moved_ray, 7, {}, "BattlefieldHitbox").is_empty())
 assert(Hits.hit_ray(moved_ray, 12, {}, "BattlefieldHitbox").is_empty())
 field.active_chain[0].active = false
 Hits.rows.clear()
 assert(Hits.hit_ray(moved_ray, 7, {}, "BattlefieldHitbox").is_empty())
 assert(not Hits.hit_ray(moved_ray, 7, {"BattlefieldHitbox":true}, "BattlefieldHitbox").is_empty())
 field.colliders[0].enabled = false
 Hits.rows.clear()
 assert(Hits.hit_ray(moved_ray, 7, {"BattlefieldHitbox":true}, "BattlefieldHitbox").is_empty())
 Hits.hitbox_profile = asset
 print("PHONE_INPUT_HITBOX_RESOURCE_PASS ", checks, " archived/native ray comparisons, rotated OBBs, layers, active overrides and editable geometry")
 quit()
