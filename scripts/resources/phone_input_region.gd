@tool
extends Resource
## An editable oriented hit region in the board's recovered world coordinate space.
@export var source_key: StringName
@export var hierarchy := PackedStringArray()
@export var world_pose := Transform3D.IDENTITY
@export_range(0, 31) var layer := 12
@export var active_chain: Array[Resource] = []
@export var colliders: Array[Resource] = []

func to_data() -> Dictionary:
 var members := []
 for member in active_chain: members.append(member.to_data())
 var boxes := []
 for box in colliders: boxes.append(box.to_data())
 var b := world_pose.basis
 var p := world_pose.origin
 var scale := b.get_scale()
 return {"chain_child_to_root":Array(hierarchy),"world_pose":world_pose,"phone_world_matrix":[[b.x.x,b.y.x,b.z.x,p.x],[b.x.y,b.y.y,b.z.y,p.y],[b.x.z,b.y.z,b.z.z,p.z],[0,0,0,1]],"phone_world_position":[p.x,p.y,p.z],"phone_world_scale":[scale.x,scale.y,scale.z],"serialized_active_chain":members,"layer":layer,"colliders":boxes}
