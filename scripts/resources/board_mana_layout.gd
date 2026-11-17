@tool
extends Resource
## Editable mana anchors and tray animation settings in board coordinates.
@export var friendly_counter_pose := Transform3D.IDENTITY
@export var opposing_counter_pose := Transform3D.IDENTITY
@export var friendly_counter_animation: Dictionary
@export var opposing_counter_animation: Dictionary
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

func to_data() -> Dictionary:
 return {
  "friendly_large_resource":{"root_world_matrix":friendly_counter_pose,"animation":friendly_counter_animation},
  "opposing_large_resource":{"root_world_matrix":opposing_counter_pose,"animation":opposing_counter_animation},
  "ManaGemBone:7409025516337681387":{"world_matrix":gem_pose,"world_position":gem_pose.origin,"local_position":gem_local_position,"local_rotation":[gem_local_rotation.x,gem_local_rotation.y,gem_local_rotation.z,gem_local_rotation.w],"local_scale":gem_local_scale},
  "crystal_placement":{"phone_spacing_world_z":crystal_spacing},
  "tray_animation":{"shown":tray_reference_position,"show_duration":show_duration,"hide_duration":hide_duration,"show_ease":show_ease,"hide_ease":hide_ease,"aspect_position_bones":{"ManaTrayShownBone":aspect_data(tray_shown_positions),"ManaTrayHiddenBone":aspect_data(tray_hidden_positions)}}
 }
