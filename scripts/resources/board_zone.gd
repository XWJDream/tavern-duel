@tool
extends "res://scripts/resources/revisioned_resource.gd"
## A board anchor with local geometry. The pose owns all world placement.
@export var zone_name: StringName
@export var pose := Transform3D.IDENTITY
@export var local_bounds := AABB()
@export_range(1, 7) var max_slots := 7
@export var width_modifiers := PackedFloat64Array()
## Actor scale relative to the zone pose, like a child node scale.
@export var card_scale := Vector3.ONE

func _revision_state() -> Array:
 return [zone_name, pose, local_bounds, max_slots, width_modifiers, card_scale]

func validation_errors() -> PackedStringArray:
 var errors := PackedStringArray()
 if zone_name.is_empty(): errors.append("Board zone needs a name")
 if not pose.is_finite() or is_zero_approx(pose.basis.determinant()): errors.append(str(zone_name) + ": pose must be finite and invertible")
 if not local_bounds.position.is_finite() or not local_bounds.size.is_finite() or local_bounds.size.x < 0 or local_bounds.size.y < 0 or local_bounds.size.z < 0: errors.append(str(zone_name) + ": invalid local bounds")
 if str(zone_name).ends_with("_Play"):
  if max_slots < 1 or max_slots > 7: errors.append(str(zone_name) + ": supported slot count is 1..7")
  if width_modifiers.size() <= max_slots: errors.append(str(zone_name) + ": width modifiers must include entries 0..max_slots")
  if local_bounds.size.x <= 0: errors.append(str(zone_name) + ": play width must be positive")
  for value in width_modifiers:
   if not is_finite(value) or value <= -1.0: errors.append(str(zone_name) + ": invalid width modifier");break
 if not card_scale.is_finite() or card_scale.x <= 0 or card_scale.y <= 0 or card_scale.z <= 0: errors.append(str(zone_name) + ": card scale must be positive")
 return errors

func to_row() -> Dictionary:
 var world_bounds: AABB = pose * local_bounds
 return {"phone_world_matrix":pose,"phone_world_position":[pose.origin.x,pose.origin.y,pose.origin.z],"local_bounds":local_bounds,"collider_bounds":{"center":world_bounds.get_center(),"size":world_bounds.size},"spacing":{"max_slots":max_slots,"phone_width_modifiers":width_modifiers},"phone_card_target_scale":pose.basis.get_scale()*card_scale}
