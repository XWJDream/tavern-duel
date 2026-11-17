extends RefCounted
## Original phone prefab + AspectRatioDependentPosition.Awake interpolation.
## Resize reapplication is a Godot adapter, not verified original live resize.
const PHONE_PATH="res://original_board/references/phone_camera.json"
const REFLECTION=Basis(Vector3.RIGHT,Vector3.UP,-Vector3.BACK)
static var runtime_layout_verified:=false
# QA harness may request the original phone branch without pretending to be Android.
static var qa_phone_platform:=false
static func phone_platform_requested()->bool:
 return OS.has_feature("android") or OS.has_feature("ios") or qa_phone_platform
static func is_phone()->bool:
 # Gate the coupled scene migration until all gameplay anchors/hit tests agree.
 return runtime_layout_verified and phone_platform_requested() and bool(ProjectSettings.get_setting("native_mobile/source_camera_enabled",false)) and bool(ProjectSettings.get_setting("native_mobile/source_consumers_verified",false))
const DEFAULT_CAMERA = preload("res://resources/layout/phone_camera.tres")
static func phone_data(profile:Resource=DEFAULT_CAMERA)->Dictionary:
 return profile.to_data()
static func raw_transform(t:Dictionary)->Transform3D:
 var p=t.m_LocalPosition;var q=t.m_LocalRotation;var s=t.m_LocalScale
 var b=REFLECTION*Basis(Quaternion(q.x,q.y,q.z,q.w).normalized())*REFLECTION
 return Transform3D(Basis(b.x*s.x,b.y*s.y,b.z*s.z),REFLECTION*Vector3(p.x,p.y,p.z))
static func phone_position(aspect:float,profile:Resource=DEFAULT_CAMERA)->Vector3:
 var anchors=profile.aspect_anchors
 var indices=aspect_indices(anchors,aspect)
 return REFLECTION*profile.aspect_positions[indices.x].lerp(profile.aspect_positions[indices.y],aspect_weight(anchors,aspect,indices))
static func aspect_position(poses:Dictionary,aspect:float,profile:Resource=DEFAULT_CAMERA)->Vector3:
 var anchors=profile.aspect_anchors
 var values=[poses.m_minLocalPosition,poses.m_wideLocalPosition,poses.m_extraWideLocalPosition]
 var indices=aspect_indices(anchors,aspect)
 var a=values[indices.x];var b=values[indices.y]
 return Vector3(a.x,a.y,a.z).lerp(Vector3(b.x,b.y,b.z),aspect_weight(anchors,aspect,indices))
static func aspect_indices(anchors:PackedFloat64Array,aspect:float)->Vector2i:
 if anchors.size()<2:return Vector2i.ZERO
 for i in range(anchors.size()):
  if float(anchors[i])>aspect:return Vector2i(maxi(0,i-1),i if i>0 else 1)
 return Vector2i(0,anchors.size()-1)
static func aspect_weight(anchors:PackedFloat64Array,aspect:float,indices:Vector2i)->float:
 if anchors.size()<2:return 0.0
 var span=float(anchors[indices.y])-float(anchors[indices.x])
 return clampf((aspect-float(anchors[indices.x]))/span,0.0,1.0) if span>0.0 else 0.0
static func settings(config:Dictionary,mobile:bool,profile:Resource=DEFAULT_CAMERA)->Dictionary:
 return phone_data(profile).camera if mobile else config.unity_camera.data
static func apply(camera:Camera3D,camera_root:Node3D,config:Dictionary,canvas:Vector2,mobile:bool,profile:Resource=DEFAULT_CAMERA)->void:
 if mobile:
  if not profile.validation_errors().is_empty():
   camera.set_meta("native_phone_registered",false)
   return
  camera_root.transform=profile.root_transform
  camera.transform=profile.camera_transform
  camera.position=REFLECTION*phone_position(canvas.x/maxf(canvas.y,0.001),profile)
  camera.fov=profile.field_of_view
  camera.projection=Camera3D.PROJECTION_ORTHOGONAL if profile.orthographic else Camera3D.PROJECTION_PERSPECTIVE
  camera.size=profile.orthographic_size
  camera.near=profile.near_clip;camera.far=profile.far_clip
 else:
  var c=settings(config,false)
  camera_root.transform=raw_transform(config.unity_camera_root.data)
  camera.transform=raw_transform(config.unity_camera.transform)
  camera.fov=rad_to_deg(2.0*atan(tan(deg_to_rad(float(c['field of view']))*0.5)*canvas.y/900.0))
  camera.projection=Camera3D.PROJECTION_ORTHOGONAL if c.orthographic else Camera3D.PROJECTION_PERSPECTIVE
  camera.near=float(c['near clip plane']);camera.far=float(c['far clip plane'])
 camera.keep_aspect=Camera3D.KEEP_HEIGHT
 camera.set_meta("source_camera_platform","phone" if mobile else "desktop")
 camera.set_meta("native_phone_registered",mobile)
 camera.set_meta("source_unshaken_global_transform",camera.global_transform)
 camera.set_meta("source_camera_shake_offset",Vector3.ZERO)
