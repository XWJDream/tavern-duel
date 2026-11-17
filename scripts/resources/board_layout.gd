@tool
extends "res://scripts/resources/revisioned_resource.gd"
## Native layout asset. Generated compatibility dictionaries are cached per revision.
const Zone = preload("res://scripts/resources/board_zone.gd")
const Bounds = preload("res://scripts/resources/board_bounds.gd")
const Mana = preload("res://scripts/resources/board_mana_layout.gd")
const REQUIRED_ZONES = ["Zone_Friendly_Play","Zone_Opposing_Play","Zone_Friendly_Hero","Zone_Opposing_Hero","Zone_Friendly_HeroPower","Zone_Opposing_HeroPower","Zone_Friendly_Deck","Zone_Opposing_Deck","EndTurnButton"]
const REQUIRED_COLLIDERS = ["EndTurnButton:-4134783282888560028","Card_Play_HeroPower:-8408782285185036916","Card_Play_Hero:-2507336562026496370","Card_Play_Ally:7379369862269225637"]
@export var zones: Array[Zone] = []
@export var collider_profiles: Dictionary = {}
@export var visual_profiles: Dictionary = {}
@export_multiline var end_turn_state_contract := ""
@export var mana: Mana
var end_turn_pose: Transform3D:
 get:
  var zone := find_zone(&"EndTurnButton")
  return zone.pose if zone != null else Transform3D.IDENTITY
 set(value):
  var zone := find_zone(&"EndTurnButton")
  if zone != null: zone.pose = value
var data_builds := 0
var _cache_revision := -1
var _data_cache: Dictionary = {}
var _errors := PackedStringArray()

func find_zone(name: StringName) -> Zone:
 for zone in zones:
  if zone != null and zone.zone_name == name: return zone
 return null

func _revision_state() -> Array:
 return [zones, collider_profiles, visual_profiles, end_turn_state_contract, mana]

func _revision_children() -> Array[Resource]:
 var result: Array[Resource] = []
 for zone in zones:
  if zone != null: result.append(zone)
 for profiles in [collider_profiles, visual_profiles]:
  for boxes in profiles.values():
   if boxes is Array:
    for box in boxes:
     if box is Bounds: result.append(box)
 if mana != null: result.append(mana)
 return result

func _refresh_cache(revision: int = -1) -> void:
 if revision < 0: revision = get_revision()
 if revision == _cache_revision: return
 _cache_revision = revision
 _data_cache.clear()
 _errors = _validate()

func validation_errors(revision: int = -1) -> PackedStringArray:
 _refresh_cache(revision)
 return _errors.duplicate()

func _validate() -> PackedStringArray:
 var errors := PackedStringArray()
 var names := {}
 for zone in zones:
  if zone == null: errors.append("Board zones cannot contain null");continue
  errors.append_array(zone.validation_errors())
  if names.has(zone.zone_name): errors.append("Duplicate board zone: " + str(zone.zone_name))
  names[zone.zone_name] = true
 for required in REQUIRED_ZONES:
  if not names.has(StringName(required)): errors.append("Missing board zone: " + required)
 for required in REQUIRED_COLLIDERS:
  if not collider_profiles.has(required): errors.append("Missing collider profile: " + required)
 for required in ["minion_in_play","hero_in_play","hero_power"]:
  if not visual_profiles.has(required): errors.append("Missing visual profile: " + required)
 for profiles in [collider_profiles, visual_profiles]:
  for key in profiles:
   var boxes = profiles[key]
   if not boxes is Array or boxes.is_empty(): errors.append("Empty or invalid box profile: " + str(key));continue
   for box in boxes:
    if not box is Bounds: errors.append("Profile needs board box resources: " + str(key))
    else: errors.append_array(box.validation_errors())
 if mana == null: errors.append("Missing mana layout")
 else: errors.append_array(mana.validation_errors())
 return errors

func zone_data(revision: int = -1) -> Dictionary:
 _refresh_cache(revision)
 if not _data_cache.has("zones"):
  var rows := {}
  for zone in zones:
   if zone != null: rows[str(zone.zone_name)] = zone.to_row()
  _data_cache.zones = {"rows":rows}
  data_builds += 1
 return _data_cache.zones

func interaction_data(revision: int = -1) -> Dictionary:
 _refresh_cache(revision)
 if not _data_cache.has("interaction"):
  var colliders := {}
  for key in collider_profiles:
   var boxes := []
   for box in collider_profiles[key]: boxes.append(box.collider_data())
   colliders[key] = boxes
  _data_cache.interaction = {"colliders":colliders,"end_turn":{"world_matrix":end_turn_pose,"enabled_rule":end_turn_state_contract},"mana":mana.to_data() if mana != null else {}}
  data_builds += 1
 return _data_cache.interaction

func visual_data(revision: int = -1) -> Dictionary:
 _refresh_cache(revision)
 if not _data_cache.has("visual"):
  var profiles := {}
  for key in visual_profiles:
   var boxes := []
   for box in visual_profiles[key]: boxes.append(box.visual_data())
   profiles[key] = boxes
  _data_cache.visual = {"profiles":profiles}
  data_builds += 1
 return _data_cache.visual
