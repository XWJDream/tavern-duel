@tool
extends "res://scripts/resources/revisioned_resource.gd"
## An editable oriented hit region in the board's recovered world coordinate space.
@export var source_key: StringName
@export var hierarchy := PackedStringArray()
@export var world_pose := Transform3D.IDENTITY
@export_range(0, 31) var layer := 12
const Member = preload("res://scripts/resources/phone_input_member.gd")
const Box = preload("res://scripts/resources/phone_input_box.gd")
@export var active_chain: Array[Member] = []
@export var colliders: Array[Box] = []

func to_data() -> Dictionary:
 var members := []
 for member in active_chain: members.append(member.to_data())
 var boxes := []
 for box in colliders: boxes.append(box.to_data())
 var b := world_pose.basis
 var p := world_pose.origin
 var scale := b.get_scale()
 return {"chain_child_to_root":Array(hierarchy),"world_pose":world_pose,"phone_world_matrix":[[b.x.x,b.y.x,b.z.x,p.x],[b.x.y,b.y.y,b.z.y,p.y],[b.x.z,b.y.z,b.z.z,p.z],[0,0,0,1]],"phone_world_position":[p.x,p.y,p.z],"phone_world_scale":[scale.x,scale.y,scale.z],"serialized_active_chain":members,"layer":layer,"colliders":boxes}

func _revision_state() -> Array:
 return [source_key, hierarchy, world_pose, layer, active_chain, colliders]

func _revision_children() -> Array[Resource]:
 var children: Array[Resource] = []
 for member in active_chain:
  if member != null: children.append(member)
 for box in colliders:
  if box != null: children.append(box)
 return children

func validation_errors() -> PackedStringArray:
 var errors := PackedStringArray()
 if source_key.is_empty() or hierarchy.is_empty(): errors.append("Input region needs a key and hierarchy")
 if layer < 0 or layer > 31: errors.append("Input region layer must be 0..31")
 if not world_pose.is_finite() or is_zero_approx(world_pose.basis.determinant()): errors.append("Input region pose must be finite and invertible")
 for member in active_chain:
  if member == null: errors.append("Input activity chain cannot contain null")
  else: errors.append_array(member.validation_errors())
 if colliders.is_empty(): errors.append("Input region needs a collider")
 for box in colliders:
  if box == null: errors.append("Input colliders cannot contain null")
  else: errors.append_array(box.validation_errors())
 return errors
