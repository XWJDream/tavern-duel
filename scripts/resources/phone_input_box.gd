@tool
extends Resource
## An input box in its region's local coordinate space.
@export var source_id: int
@export var collider_type: StringName = &"BoxCollider"
@export var enabled := true
@export var is_trigger := false
@export var bounds := AABB(Vector3(-0.5,-0.5,-0.5),Vector3.ONE)

func to_data() -> Dictionary:
 var center := bounds.get_center()
 var size := bounds.size
 return {"id":source_id,"type":str(collider_type),"enabled":enabled,"is_trigger":is_trigger,"bounds":bounds,"data":{"m_Center":{"x":center.x,"y":center.y,"z":center.z},"m_Size":{"x":size.x,"y":size.y,"z":size.z}}}
