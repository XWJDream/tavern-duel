@tool
extends "res://scripts/resources/revisioned_resource.gd"
## Editable mana anchors and tray animation settings in board coordinates.
@export var friendly_counter_pose := Transform3D.IDENTITY
@export var opposing_counter_pose := Transform3D.IDENTITY
@export_multiline var friendly_counter_animation := ""
@export_multiline var opposing_counter_animation := ""
@export var gem_pose := Transform3D.IDENTITY
@export var gem_local_position := Vector3.ZERO
@export var gem_local_rotation := Quaternion.IDENTITY
@export var gem_local_scale := Vector3.ONE
@export var crystal_spacing := 0.33
@export var tray_reference_position := Vector3.ZERO
@export var tray_shown_positions := PackedVector3Array()
@export var tray_hidden_positions := PackedVector3Array()
@export var show_duration := 0.5
@export var hide_duration := 0.25
@export var show_ease := "easeOutExpo16 (iTween.Defaults0x060000c7)"
@export var hide_ease := "linear21"

static func aspect_data(points: PackedVector3Array) -> Dictionary:
 var result := {}
 for i in range(3):
  var p := points[i]
  result[["m_minLocalPosition","m_wideLocalPosition","m_extraWideLocalPosition"][i]]={"x":p.x,"y":p.y,"z":p.z}
 return result

var _data_revision := -1
var _data: Dictionary = {}

func to_data() -> Dictionary:
 var revision := get_revision()
 if revision == _data_revision: return _data
 _data_revision = revision
 _data = {
  "friendly_large_resource":{"root_world_matrix":friendly_counter_pose,"animation":friendly_counter_animation},
  "opposing_large_resource":{"root_world_matrix":opposing_counter_pose,"animation":opposing_counter_animation},
  "ManaGemBone:7409025516337681387":{"world_matrix":gem_pose,"world_position":gem_pose.origin,"local_position":gem_local_position,"local_rotation":[gem_local_rotation.x,gem_local_rotation.y,gem_local_rotation.z,gem_local_rotation.w],"local_scale":gem_local_scale},
  "crystal_placement":{"phone_spacing_world_z":crystal_spacing},
  "tray_animation":{"shown":tray_reference_position,"show_duration":show_duration,"hide_duration":hide_duration,"show_ease":show_ease,"hide_ease":hide_ease,"aspect_position_bones":{"ManaTrayShownBone":aspect_data(tray_shown_positions),"ManaTrayHiddenBone":aspect_data(tray_hidden_positions)}}
 }
 return _data

func _revision_state() -> Array:
 return [friendly_counter_pose, opposing_counter_pose, friendly_counter_animation, opposing_counter_animation, gem_pose, gem_local_position, gem_local_rotation, gem_local_scale, crystal_spacing, tray_reference_position, tray_shown_positions, tray_hidden_positions, show_duration, hide_duration, show_ease, hide_ease]

var _validation_revision := -1
var _validation_errors := PackedStringArray()

func validation_errors() -> PackedStringArray:
 var revision := get_revision()
 if revision != _validation_revision:
  _validation_revision = revision
  _validation_errors = _validate()
 return _validation_errors.duplicate()

func _validate() -> PackedStringArray:
 var errors := PackedStringArray()
 if tray_shown_positions.size() != 3 or tray_hidden_positions.size() != 3: errors.append("Mana tray needs three shown and hidden aspect positions")
 for p in tray_shown_positions:
  if not p.is_finite(): errors.append("Mana shown position must be finite")
 for p in tray_hidden_positions:
  if not p.is_finite(): errors.append("Mana hidden position must be finite")
 if not is_finite(show_duration) or not is_finite(hide_duration) or show_duration <= 0 or hide_duration <= 0: errors.append("Mana animation durations must be positive")
 if not is_finite(crystal_spacing) or crystal_spacing <= 0: errors.append("Mana crystal spacing must be positive")
 for p in [friendly_counter_pose, opposing_counter_pose, gem_pose]:
  if not p.is_finite() or is_zero_approx(p.basis.determinant()): errors.append("Mana poses must be finite and invertible")
 return errors
