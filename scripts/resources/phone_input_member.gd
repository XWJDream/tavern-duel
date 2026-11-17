@tool
extends Resource
## Active state of one member in an input region's inherited hierarchy.
@export var member_name: StringName
@export var active := true
@export_range(0, 31) var layer := 0

func to_data() -> Dictionary:
 return {"name":str(member_name),"active":active,"layer":layer}
