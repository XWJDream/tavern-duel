@tool
extends Resource
## Local box geometry used by projection and picking; no pixel coordinates.
@export var relative_pose := Transform3D.IDENTITY
@export var bounds := AABB()
@export var enabled := true
@export var trigger := false

func collider_data() -> Dictionary:
 return {"relative_matrix":relative_pose,"local_center":bounds.get_center(),"local_size":bounds.size,"serialized_enabled":enabled,"is_trigger":trigger}

func visual_data() -> Dictionary:
 return {"actor_relative_matrix":relative_pose,"mesh_local_bounds":{"center":bounds.get_center(),"size":bounds.size}}
