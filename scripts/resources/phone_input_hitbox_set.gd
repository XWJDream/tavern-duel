@tool
extends Resource
## Native input geometry asset. Historical extraction JSON is offline evidence.
@export var regions: Array[Resource] = []

func to_rows() -> Dictionary:
 var result := {}
 for region in regions: result[str(region.source_key)] = region.to_data()
 return result
