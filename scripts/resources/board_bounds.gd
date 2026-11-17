@tool
extends "res://scripts/resources/revisioned_resource.gd"
## Local box geometry used by projection and picking; no pixel coordinates.
@export var relative_pose := Transform3D.IDENTITY
@export var bounds := AABB()
@export var enabled := true
@export var trigger := false

func collider_data() -> Dictionary:
 return {"relative_matrix":relative_pose,"local_center":bounds.get_center(),"local_size":bounds.size,"serialized_enabled":enabled,"is_trigger":trigger}

func visual_data() -> Dictionary:
 return {"actor_relative_matrix":relative_pose,"mesh_local_bounds":{"center":bounds.get_center(),"size":bounds.size}}

func _revision_state() -> Array:
 return [relative_pose, bounds, enabled, trigger]

func validation_errors() -> PackedStringArray:
 var errors := PackedStringArray()
 if not relative_pose.is_finite() or is_zero_approx(relative_pose.basis.determinant()): errors.append("Box pose must be finite and invertible")
 if not bounds.position.is_finite() or not bounds.size.is_finite() or bounds.size.x < 0 or bounds.size.y < 0 or bounds.size.z < 0: errors.append("Box bounds must be finite with nonnegative size")
 return errors
