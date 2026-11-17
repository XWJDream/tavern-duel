@tool
extends Resource
## Revision of native properties, including edits made inside arrays/dictionaries.
## Reading a revision scans small resource properties, never generated layout geometry.
var _revision := 0
var _fingerprint := 0
var _has_fingerprint := false

func get_revision() -> int:
 var next := hash(_revision_state())
 for child in _revision_children():
  next = hash([next, child.get_instance_id(), child.get_revision()])
 if _has_fingerprint and next != _fingerprint:
  _revision += 1
  _fingerprint = next
  emit_changed()
 else:
  _fingerprint = next
  _has_fingerprint = true
 return _revision

func _revision_state() -> Array:
 return []

func _revision_children() -> Array[Resource]:
 return []

func validation_errors() -> PackedStringArray:
 return PackedStringArray()
