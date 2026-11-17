@tool
extends "res://scripts/resources/revisioned_resource.gd"
## Native input geometry asset. Historical extraction JSON is offline evidence.
const Region = preload("res://scripts/resources/phone_input_region.gd")
@export var regions: Array[Region] = []

var data_builds := 0
var _cache_revision := -1
var _rows: Dictionary = {}
var _errors := PackedStringArray()

func _refresh_cache() -> void:
 var revision := get_revision()
 if revision == _cache_revision: return
 _cache_revision = revision
 _rows.clear()
 _errors.clear()
 if regions.is_empty(): _errors.append("Input geometry needs at least one region")
 var keys := {}
 for region in regions:
  if region == null: _errors.append("Input regions cannot contain null");continue
  _errors.append_array(region.validation_errors())
  if keys.has(region.source_key): _errors.append("Duplicate input region: " + str(region.source_key))
  keys[region.source_key] = true

func validation_errors() -> PackedStringArray:
 _refresh_cache()
 return _errors.duplicate()

func to_rows() -> Dictionary:
 _refresh_cache()
 if _rows.is_empty() and _errors.is_empty():
  for region in regions: _rows[str(region.source_key)] = region.to_data()
  data_builds += 1
 return _rows

func _revision_state() -> Array:
 return [regions]

func _revision_children() -> Array[Resource]:
 var children: Array[Resource] = []
 for region in regions:
  if region != null: children.append(region)
 return children
