@tool
extends Resource
## Native Godot layout asset. JSON extraction is an offline migration input only.
@export var zones: Array[Resource] = []
@export var collider_profiles: Dictionary = {}
@export var visual_profiles: Dictionary = {}
@export var end_turn_pose := Transform3D.IDENTITY
@export_multiline var end_turn_state_contract := ""
@export var mana: Resource

func zone_data() -> Dictionary:
 var rows := {}
 for zone in zones: rows[str(zone.zone_name)] = zone.to_row()
 return {"rows":rows}

func interaction_data() -> Dictionary:
 var colliders := {}
 for key in collider_profiles:
  var boxes := []
  for box in collider_profiles[key]: boxes.append(box.collider_data())
  colliders[key] = boxes
 return {"colliders":colliders,"end_turn":{"world_matrix":end_turn_pose,"enabled_rule":end_turn_state_contract},"mana":mana.to_data()}

func visual_data() -> Dictionary:
 var profiles := {}
 for key in visual_profiles:
  var boxes := []
  for box in visual_profiles[key]: boxes.append(box.visual_data())
  profiles[key] = boxes
 return {"profiles":profiles}
