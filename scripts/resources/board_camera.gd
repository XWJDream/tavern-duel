@tool
extends "res://scripts/resources/revisioned_resource.gd"
## Camera transforms are Godot transforms (the source Z reflection is baked).
@export var root_transform := Transform3D.IDENTITY
@export var camera_transform := Transform3D.IDENTITY
@export_range(1, 179) var field_of_view := 34.870445251464844
@export var near_clip := 1.0
@export var far_clip := 30.0
@export var orthographic := false
@export var orthographic_size := 100.0
@export var aspect_anchors := PackedFloat64Array([1.5, 1.7777777910232544, 2.0399999618530273])
@export var aspect_positions := PackedVector3Array()
@export_flags_3d_render var source_cull_mask := 16367875
@export var source_object_id: int = -1214386359195962092
const REFLECTION = Basis(Vector3.RIGHT, Vector3.UP, -Vector3.BACK)

static func source_transform(value: Transform3D) -> Dictionary:
 var basis := REFLECTION * value.basis * REFLECTION
 var q := basis.orthonormalized().get_rotation_quaternion()
 var p := REFLECTION * value.origin
 var s := basis.get_scale()
 return {"m_LocalPosition":{"x":p.x,"y":p.y,"z":p.z},"m_LocalRotation":{"x":q.x,"y":q.y,"z":q.z,"w":q.w},"m_LocalScale":{"x":s.x,"y":s.y,"z":s.z}}

func to_data() -> Dictionary:
 var positions := {}
 for i in range(3):
  var p := REFLECTION * aspect_positions[i]
  positions[["m_minLocalPosition","m_wideLocalPosition","m_extraWideLocalPosition"][i]]={"x":p.x,"y":p.y,"z":p.z}
 return {"root_transform":source_transform(root_transform),"camera_transform":source_transform(camera_transform),"aspect_positions":positions,"aspect_anchors":aspect_anchors,"camera":{"field of view":field_of_view,"near clip plane":near_clip,"far clip plane":far_clip,"orthographic":orthographic,"orthographic size":orthographic_size,"m_GameObject":{"m_PathID":source_object_id},"m_CullingMask":{"m_Bits":source_cull_mask}}}

func _revision_state() -> Array:
 return [root_transform, camera_transform, field_of_view, near_clip, far_clip, orthographic, orthographic_size, aspect_anchors, aspect_positions, source_cull_mask, source_object_id]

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
 if not root_transform.is_finite() or is_zero_approx(root_transform.basis.determinant()) or not camera_transform.is_finite() or is_zero_approx(camera_transform.basis.determinant()): errors.append("Camera transforms must be finite and invertible")
 if not is_finite(field_of_view) or field_of_view <= 0 or field_of_view >= 180: errors.append("Camera FOV must be between 0 and 180 degrees")
 if not is_finite(near_clip) or not is_finite(far_clip) or near_clip <= 0 or far_clip <= near_clip: errors.append("Camera clips must satisfy 0 < near < far")
 if not is_finite(orthographic_size) or orthographic_size <= 0: errors.append("Orthographic camera size must be positive")
 if aspect_anchors.size() != 3 or aspect_positions.size() != 3:
  errors.append("Camera needs three aspect anchors and positions")
 else:
  for i in range(3):
   if not is_finite(aspect_anchors[i]) or aspect_anchors[i] <= 0 or not aspect_positions[i].is_finite(): errors.append("Invalid camera aspect anchor")
   if i > 0 and aspect_anchors[i] <= aspect_anchors[i-1]: errors.append("Camera aspect anchors must increase strictly")
 return errors
