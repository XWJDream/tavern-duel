@tool
extends Resource
## Camera transforms are Godot transforms (the source Z reflection is baked).
@export var root_transform := Transform3D.IDENTITY
@export var camera_transform := Transform3D.IDENTITY
@export_range(1, 179) var field_of_view := 34.870445251464844
@export var near_clip := 1.0
@export var far_clip := 30.0
@export var orthographic := false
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
 return {"root_transform":source_transform(root_transform),"camera_transform":source_transform(camera_transform),"aspect_positions":positions,"aspect_anchors":aspect_anchors,"camera":{"field of view":field_of_view,"near clip plane":near_clip,"far clip plane":far_clip,"orthographic":orthographic,"m_GameObject":{"m_PathID":source_object_id},"m_CullingMask":{"m_Bits":source_cull_mask}}}
