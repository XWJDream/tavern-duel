@tool
extends "res://scripts/resources/revisioned_resource.gd"
## Active state of one member in an input region's inherited hierarchy.
@export var member_name: StringName
@export var active := true
@export_range(0, 31) var layer := 0

func to_data() -> Dictionary:
 return {"name":str(member_name),"active":active,"layer":layer}

func _revision_state() -> Array:
 return [member_name, active, layer]

func validation_errors() -> PackedStringArray:
 var errors := PackedStringArray()
 if member_name.is_empty(): errors.append("Input activity member needs a name")
 if layer < 0 or layer > 31: errors.append("Input member layer must be 0..31")
 return errors
