@tool
extends Resource
## A board anchor and its play-row spacing, in the recovered board coordinate space.
@export var zone_name: StringName
@export var pose := Transform3D.IDENTITY
@export var bounds := AABB()
@export_range(1, 20) var max_slots := 7
@export var width_modifiers := PackedFloat64Array()
@export var card_scale := Vector3.ONE

func to_row() -> Dictionary:
 return {"phone_world_matrix":pose,"phone_world_position":[pose.origin.x,pose.origin.y,pose.origin.z],"collider_bounds":{"center":bounds.get_center(),"size":bounds.size},"spacing":{"max_slots":max_slots,"phone_width_modifiers":width_modifiers},"phone_card_target_scale":card_scale}
