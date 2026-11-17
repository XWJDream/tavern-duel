@tool
extends "res://scripts/resources/revisioned_resource.gd"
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

func _revision_state() -> Array:
 return [source_id, collider_type, enabled, is_trigger, bounds]

func validation_errors() -> PackedStringArray:
 var errors := PackedStringArray()
 if collider_type != &"BoxCollider": errors.append("Only box input colliders are supported")
 if not bounds.position.is_finite() or not bounds.size.is_finite() or bounds.size.x <= 0 or bounds.size.y <= 0 or bounds.size.z <= 0: errors.append("Input box bounds must have finite positive size")
 return errors
