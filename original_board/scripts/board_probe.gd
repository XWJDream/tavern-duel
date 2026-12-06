extends Node3D
## Auditable source scene and explicitly ported controllers, not the official runtime or pixel equivalence.
const CameraPolicy=preload("res://scripts/source_board_camera_policy.gd")
const DATA_PATH='res://original_board/assets/scene.json'
const PHONE_DATA_PATH='res://original_board/assets/phone/scene_phone.json'
const PHONE_INTERACTIONS_PATH='res://original_board/assets/phone/interaction_profile.json'
const CONFIG_PATH='res://original_board/references/minimum_scene_config.json'
const REFLECTION=Basis(Vector3(1,0,0),Vector3(0,1,0),Vector3(0,0,-1))
@export var build_on_ready := true
@export var camera_profile:Resource=preload("res://resources/layout/phone_camera.tres")
# Optional scene overrides load eagerly only when explicitly assigned. Default
# platform paths defer large mesh/texture dependencies until the variant is known.
@export var desktop_scene:PackedScene
@export var phone_scene:PackedScene
@export_file("*.tscn") var desktop_scene_path := "res://scenes/board/desktop_board.tscn"
@export_file("*.tscn") var phone_scene_path := "res://scenes/board/phone_board.tscn"
# Explicit desktop order matches the source controllers' dependencies.
const DESKTOP_INTERACTIONS = [
 ["door_interaction","MillDoorInteraction",preload("mill_door_interaction.gd")],
 ["window_lamp_interaction","WindowLampInteraction",preload("window_lamp_interaction.gd")],
 ["arch_interactions","ArchInteractions",preload("arch_interactions.gd")],
 ["kite_interactions","OriginalKiteInteractions",preload("kite_interactions.gd")],
 ["water_particles","OriginalWaterParticles",preload("source_particles.gd")],
 ["pumpkin_interaction","OriginalPumpkinInteractions",preload("pumpkin_interaction.gd")],
 ["bush_interactions","OriginalBushInteractions",preload("bush_interactions.gd")],
 ["water_interactions","OriginalWaterInteractions",preload("water_interactions.gd")]
]
var staged_build := false
var build_steps:Array[Callable]=[]
var requested_path := ""
var native_scene:Node3D
var authored_camera_transform:=Transform3D.IDENTITY
var authored_camera_fov:=50.0
var host_driven=false
var phone_variant=false
var data:Dictionary={}
var config:Dictionary={}
var source_root:Node3D
var camera_root:Node3D
var camera:Camera3D
var source_light:DirectionalLight3D
var source_nodes:Dictionary={}
var meshes:Dictionary={}
var materials:Dictionary={}
var textures:Dictionary={}
var renderer_nodes:Dictionary={}
var audit:Dictionary={'errors':[],'materials':[],'meshes':[],'renderers':[],'omitted_components':[]}
var closed=false
# Scene-authored state before any interaction has run. Capture once per board.
var initial_poses:Dictionary={}
var initial_renderers:Dictionary={}
var build_complete=false
var elapsed_seconds=0.0
var material_factory
var board_state
var interaction_audio_enabled=true
var door_interaction
var window_lamp_interaction
var arch_interactions
var water_particles
var water_interactions
var pumpkin_interaction
var bush_interactions
var kite_interactions
var audit_path=''
var quit_after_frames=0
var process_count=0
static func v3(d):return Vector3(d.x,d.y,d.z)
static func source_vector(d):return REFLECTION*v3(d)
static func source_transform(p,q,s):
 var rot=REFLECTION*Basis(Quaternion(q.x,q.y,q.z,q.w).normalized())*REFLECTION
 return Transform3D(Basis(rot.x*s.x,rot.y*s.y,rot.z*s.z),source_vector(p))
static func raw_transform(t):return source_transform(t.m_LocalPosition,t.m_LocalRotation,t.m_LocalScale)
func _ready():
 if not build_on_ready:return
 if host_driven:
  build_scene();set_process(false);set_process_unhandled_input(false);set_process_unhandled_key_input(false);return
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with('--audit='):audit_path=arg.substr(8)
  if arg.begins_with('--quit-after-frames='):quit_after_frames=int(arg.substr(20))
 build_scene()
 if not audit_path.is_empty():write_audit(audit_path)
func request_scene_load():
 if not requested_path.is_empty():return
 var phone=CameraPolicy.is_phone()
 if (phone_scene if phone else desktop_scene)!=null:return
 var path:String=phone_scene_path if phone else desktop_scene_path
 if ResourceLoader.load_threaded_request(path,"PackedScene")==OK:requested_path=path

func scene_load_ready() -> bool:
 return requested_path.is_empty() or ResourceLoader.load_threaded_get_status(requested_path)!=ResourceLoader.THREAD_LOAD_IN_PROGRESS

func scene_loading_percent() -> int:
 if requested_path.is_empty():return -1
 var progress: Array = []
 ResourceLoader.load_threaded_get_status(requested_path, progress)
 return -1 if progress.is_empty() else roundi(float(progress[0]) * 100.0)

func _take_requested_scene():
 if requested_path.is_empty():return
 var scene=ResourceLoader.load_threaded_get(requested_path) as PackedScene
 if requested_path==phone_scene_path and phone_scene==null:phone_scene=scene
 if requested_path==desktop_scene_path and desktop_scene==null:desktop_scene=scene
 requested_path=""

func build_scene():
 _take_requested_scene()
 phone_variant=CameraPolicy.is_phone()
 var scene:PackedScene=phone_scene if phone_variant else desktop_scene
 if scene==null:
  scene=load(phone_scene_path if phone_variant else desktop_scene_path) as PackedScene
  if phone_variant:phone_scene=scene
  else:desktop_scene=scene
 if scene==null:
  audit.errors.append('Missing Godot board scene');return
 native_scene=scene.instantiate()
 add_child(native_scene)
 var definition=native_scene.definition
 if definition==null:
  audit.errors.append('Missing Godot board definition');return
 # Local-to-scene Resources already own independent nested containers. Keep a
 # defensive copy for explicitly shared custom definitions only.
 data=definition.source_data if definition.resource_local_to_scene else definition.source_data.duplicate(true)
 config=definition.camera_config if definition.resource_local_to_scene else definition.camera_config.duplicate(true)
 audit=definition.import_audit if definition.resource_local_to_scene else definition.import_audit.duplicate(true)
 audit.board_variant={'phone':phone_variant,'scene_path':scene.resource_path,'data_path':PHONE_DATA_PATH if phone_variant else DATA_PATH,'guid':data.get('guid','9f0d73a0bf8e4c44da32b6e24707678f'),'selection':'Godot PackedScene platform variant','runtime_state':'Editable native scene; source metadata retained for interaction adapters'}
 source_root=native_scene.get_node(native_scene.geometry_path)
 camera_root=native_scene.get_node(native_scene.camera_rig_path)
 camera=native_scene.get_node(native_scene.camera_path)
 source_light=native_scene.get_node(native_scene.light_path)
 authored_camera_transform=camera.transform
 authored_camera_fov=camera.fov
 meshes=definition.meshes.duplicate()
 materials=definition.materials.duplicate()
 textures=definition.textures.duplicate()
 _bind_scene_nodes(source_root)
 if host_driven:
  for node in source_nodes.values():
   initial_poses[node]=[node.transform,node.visible]
  for renderer in renderer_nodes.values():
   initial_renderers[renderer]=[renderer.mesh,renderer.visible,renderer.get_meta('source_mesh')]
 config.lighting.directional_intensity_normal_play_target=source_light.light_energy
 data.light.data.m_Color.r=source_light.light_color.r
 data.light.data.m_Color.g=source_light.light_color.g
 data.light.data.m_Color.b=source_light.light_color.b
 if phone_variant:data.board.data.m_DirectionalLightIntensity=source_light.light_energy
 material_factory=load('res://original_board/scripts/board_materials.gd').new()
 material_factory.setup(self)
 for record in audit.materials:
  material_factory.routes[record.source_id]=record
  var material=materials.get(record.source_id)
  if material is ShaderMaterial:
   material_factory.register_lighting_material(material)
 _register_scene_materials(source_root)
 if data.get('runtime_roles',{}).has('drag_plane'):
  var plane:Dictionary=data.runtime_roles.drag_plane
  set_meta('source_drag_plane_id',str(plane.node_id));set_meta('source_drag_plane_mesh_file',str(plane.mesh_file))
 refresh_source_camera(get_viewport().get_visible_rect().size)
 if phone_variant:
  board_state=load('res://original_board/scripts/source_board_state.gd').new();board_state.setup(self)
  var profile:Dictionary=native_scene.definition.interaction_profile
  for field in ['door_interaction','arch_interactions','water_particles','bush_interactions','water_interactions']:
   if not profile.has(field):
    audit.errors.append('Missing verified PHONE interaction '+field)
    continue
   var entry:Dictionary=profile[field]
   build_steps.append(_setup_controller.bind(field,field,load(entry.script),entry.get('options',{})))
  audit.board_variant.interactions='Phone data/IDs/colliders; desktop-only controllers are not created'
 else:
  for entry in DESKTOP_INTERACTIONS:
   build_steps.append(_setup_controller.bind(entry[0],entry[1],entry[2],{}))
 build_steps.append(_finish_build)
 if not staged_build:
  while not build_steps.is_empty():advance_build()

func _setup_controller(field:String,node_name:String,script:Script,options:Dictionary):
 if phone_variant and field=="water_particles" and OS.has_feature("android") and ProjectSettings.get_setting("render_quality/android_full_effects_60",true):
  options=options.duplicate()
  options.render_quality_level=2
  options.render_quality_source="Android full-effects 60 FPS mode"
 var controller=script.new()
 controller.name=node_name
 add_child(controller)
 set(field,controller)
 if field!='water_particles':controller.audio_enabled=interaction_audio_enabled
 if staged_build and script in [preload("pumpkin_interaction.gd"),preload("bush_interactions.gd")]:
  controller.begin_setup(self,options)
  var kinds:Array=controller.source_kinds()
  for i in range(kinds.size()-1,-1,-1):
   build_steps.push_front(controller.setup_kind.bind(kinds[i]))
 elif phone_variant:controller.setup(self,options)
 else:controller.setup(self)

func advance_build():
 if not build_steps.is_empty():
  var step:Callable=build_steps.pop_front()
  step.call()

func _finish_build():
 build_complete=true
 audit.compatibility=data.limitations.duplicate()
 audit.compatibility.append('Geometry, visibility and material bindings are authored in Godot scenes; JSON is import evidence only.')
 audit.compatibility.append('Source config earlier proposed reversing triangles after reflection; corrected against native Godot PlaneMesh and exported normal/winding audit: reflect positions/normals but retain a,b,c indices.')
 audit.compatibility.append('Unity layer IDs compactly remapped into Godot 20-bit mask; original camera/light membership preserved.')
 audit.compatibility.append('Phone camera uses source aspect endpoints when phone gate is enabled; desktop compatibility camera otherwise. No new mana root offset.')
 audit.compatibility.append('Single source door controller added with original legacy curves/audio; no card renderer, SubViewport, particle substitute or screenshot backdrop.')
func can_reset_for_match() -> bool:
 if closed or not build_complete or initial_poses.is_empty() or phone_variant!=CameraPolicy.is_phone():return false
 for controller in [door_interaction,window_lamp_interaction,arch_interactions,kite_interactions,water_particles,pumpkin_interaction,bush_interactions,water_interactions]:
  if is_instance_valid(controller) and not controller.has_method("reset_for_match"):return false
 return true

func reset_for_match():
 if is_instance_valid(water_particles):water_particles.finish_advance()
 if board_state!=null:board_state.reset_for_board_load()
 for node in initial_poses:
  var pose:Array=initial_poses[node]
  if node.transform!=pose[0]:node.transform=pose[0]
  if node.visible!=pose[1]:node.visible=pose[1]
 for renderer in initial_renderers:
  var original:Array=initial_renderers[renderer]
  if renderer.mesh!=original[0]:renderer.mesh=original[0]
  if renderer.visible!=original[1]:renderer.visible=original[1]
  if renderer.get_meta('source_mesh')!=original[2]:renderer.set_meta('source_mesh',original[2])
 elapsed_seconds=0.0
 process_count=0
 material_factory.advance(0.0)
 # Start in the same order as initial construction. Later FSMs can send
 # events to earlier ones and issue commands to the particle controller.
 for controller in [door_interaction,window_lamp_interaction,arch_interactions,kite_interactions,water_particles,pumpkin_interaction,bush_interactions,water_interactions]:
  if is_instance_valid(controller):controller.reset_for_match()

func unregister_source_lighting_material(mat:ShaderMaterial):
 if material_factory!=null:material_factory.unregister_lighting_material(mat)

func advance_board_lighting(dt:float):
 if board_state!=null and not closed:board_state.advance(dt)
func set_mulligan_lighting():
 if board_state!=null and not closed:board_state.set_mulligan_lighting()
func combined_surface()->bool:
 return board_state.combined_surface() if board_state!=null and not closed else false
func split_surface()->bool:
 return board_state.split_surface() if board_state!=null and not closed else false
func raise_lights(speed:float=1.0)->bool:
 return board_state.raise_lights(speed) if board_state!=null and not closed else false
func raise_lights_quickly()->bool:
 return raise_lights(5.0)
func reset_board_state_for_load():
 if board_state!=null and not closed:board_state.reset_for_board_load()
func register_source_lighting_material(mat:ShaderMaterial):
 if material_factory!=null and not closed:material_factory.register_lighting_material(mat)
func get_source_lighting()->Dictionary:
 return material_factory.get_source_lighting() if material_factory!=null else {}
func _bind_scene_nodes(node:Node):
 if node.has_meta('source_transform'):source_nodes[str(node.get_meta('source_id'))]=node
 if node is MeshInstance3D and node.has_meta('source_renderer'):
  renderer_nodes[str(node.get_meta('source_renderer'))]=node
  meshes[str(node.get_meta('source_mesh'))]=node.mesh
  var source_materials:Array=node.get_meta('source_materials',[])
  for index in mini(source_materials.size(),node.mesh.get_surface_count()):
   var material=node.get_surface_override_material(index)
   if material!=null:materials[str(source_materials[index])]=material
 for child in node.get_children():_bind_scene_nodes(child)
func _register_scene_materials(node:Node):
 # Source IDs identify compatibility records, not material instances. Inspector
 # Make Unique and material_override may add instances with the same source ID.
 if node is MeshInstance3D and node.mesh!=null:
  for index in node.mesh.get_surface_count():
   var material=node.get_active_material(index)
   if material is ShaderMaterial:material_factory.register_lighting_material(material)
 for child in node.get_children():_register_scene_materials(child)
func refresh_source_camera(canvas:Vector2):
 if not is_instance_valid(camera):return
 # Phone rendering and input projection share one inspector-editable profile.
 # Desktop keeps the authored camera transform and scales only its framing.
 if phone_variant:
  CameraPolicy.apply(camera,camera_root,config,canvas,true,camera_profile)
 else:
  camera.transform=authored_camera_transform
  camera.fov=rad_to_deg(2.0*atan(tan(deg_to_rad(authored_camera_fov)*0.5)*canvas.y/900.0))
 camera.set_meta('source_camera_platform','phone' if phone_variant else 'desktop')
 camera.set_meta('native_phone_registered',phone_variant)
 camera.set_meta('source_unshaken_global_transform',camera.global_transform)
 camera.set_meta('source_camera_shake_offset',Vector3.ZERO)
# Compatibility importer for the legacy pumpkin interaction's lazy mesh only.
# Static board meshes are native .res assets loaded through the PackedScene.
func _build_mesh(key):
 var descriptor=data.meshes[key];var d=JSON.parse_string(FileAccess.get_file_as_string(descriptor.file));var mesh=ArrayMesh.new()
 var vertices=PackedVector3Array();var normals=PackedVector3Array();var uv=PackedVector2Array();var uv2=PackedVector2Array();var colors=PackedColorArray();var tangents=PackedFloat32Array()
 for v in d.vertices:vertices.append(Vector3(v[0],v[1],-v[2]))
 for v in d.get('normals',[]) if d.get('normals') is Array else []:normals.append(Vector3(v[0],v[1],-v[2]))
 for v in d.get('uv0',[]) if d.get('uv0') is Array else []:uv.append(Vector2(v[0],v[1]))
 for v in d.get('uv1',[]) if d.get('uv1') is Array else []:uv2.append(Vector2(v[0],v[1]))
 var color_divisor=255.0 if d.get('vertex_channels',[]).size()>3 and int(d.vertex_channels[3].format)==2 else 1.0
 for v in d.get('colors',[]) if d.get('colors') is Array else []:colors.append(Color(v[0]/color_divisor,v[1]/color_divisor,v[2]/color_divisor,v[3]/color_divisor))
 for v in d.get('tangents',[]) if d.get('tangents') is Array else []:tangents.append_array(PackedFloat32Array([v[0],v[1],-v[2],-v[3]]))
 var tris=0
 for sub in d.triangles:
  var arrays=[];arrays.resize(Mesh.ARRAY_MAX);arrays[Mesh.ARRAY_VERTEX]=vertices
  if normals.size()==vertices.size():arrays[Mesh.ARRAY_NORMAL]=normals
  if uv.size()==vertices.size():arrays[Mesh.ARRAY_TEX_UV]=uv
  if uv2.size()==vertices.size():arrays[Mesh.ARRAY_TEX_UV2]=uv2
  if colors.size()==vertices.size():arrays[Mesh.ARRAY_COLOR]=colors
  if tangents.size()==vertices.size()*4:arrays[Mesh.ARRAY_TANGENT]=tangents
  var indices=PackedInt32Array()
  for tri in sub:indices.append_array(PackedInt32Array([int(tri[0]),int(tri[1]),int(tri[2])]))
  arrays[Mesh.ARRAY_INDEX]=indices;mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays);tris+=sub.size()
 audit.meshes.append({'source_id':key,'name':descriptor.name,'vertices':vertices.size(),'surfaces':mesh.get_surface_count(),'triangles':tris,'uv0_count':uv.size(),'uv1_count':uv2.size(),'normals_count':normals.size(),'colors_count':colors.size(),'source_color_divisor':color_divisor,'source_file':descriptor.file,'coordinates':'S reflection; source winding retained (a,b,c) because native Godot front-face convention has negative geometric-normal dot; raw UV, sample V flipped after ST','unsupported_channels':'UV2..7/bone channels retained in raw source file but not used by static MeshRenderer routes'})
 return mesh
func _process(dt):
 if host_driven:return
 advance_host(dt)
func advance_host(dt,defer_particles:=false):
 if closed:return
 elapsed_seconds+=dt;process_count+=1
 if material_factory!=null:material_factory.advance(elapsed_seconds)
 if is_instance_valid(door_interaction):door_interaction.advance(dt)
 if is_instance_valid(window_lamp_interaction):window_lamp_interaction.advance(dt)
 if is_instance_valid(arch_interactions):arch_interactions.advance(dt)
 if is_instance_valid(kite_interactions):kite_interactions.advance(dt)
 if is_instance_valid(pumpkin_interaction):pumpkin_interaction.advance(dt)
 if is_instance_valid(bush_interactions):bush_interactions.advance(dt)
 if is_instance_valid(water_interactions):water_interactions.advance(dt)
 if is_instance_valid(water_particles):water_particles.advance(dt,defer_particles)
 if quit_after_frames>0 and process_count>=quit_after_frames:
  if not audit_path.is_empty():write_audit(audit_path)
  close_probe();await get_tree().process_frame;get_tree().quit()
func _unhandled_input(event):
 if host_driven:return
 if handle_host_input(event):get_viewport().set_input_as_handled()
func handle_host_input(event)->bool:
 for controller in [window_lamp_interaction,arch_interactions,door_interaction,kite_interactions,pumpkin_interaction,bush_interactions,water_interactions]:
  if is_instance_valid(controller) and controller.handle_input(event):
   return true
 return false
func _unhandled_key_input(event):
 if host_driven:return
 if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
  close_probe();get_tree().quit()
func get_audit():
 var result=audit.duplicate(true);result.build_complete=build_complete;result.closed=closed;result.elapsed_seconds=elapsed_seconds;result.source_manifest_sha256=data.get('source_manifest_sha256','');result.source_nodes=source_nodes.size();result.renderer_count=renderer_nodes.size();result.static_renderer_count=audit.renderers.size();result.skinned_renderer_count=renderer_nodes.size()-audit.renderers.size();result.texture_count=textures.size();result.material_count=materials.size();result.mesh_count=meshes.size();result.extra_subviewports=0
 if is_instance_valid(camera):result.camera.global_transform=str(camera.global_transform);result.camera.viewport_size=get_viewport().get_visible_rect().size
 if is_instance_valid(door_interaction):result.door=door_interaction.get_audit()
 if is_instance_valid(window_lamp_interaction):result.window_lamp=window_lamp_interaction.get_audit()
 if is_instance_valid(arch_interactions):result.arch=arch_interactions.get_audit()
 if is_instance_valid(kite_interactions):result.kite=kite_interactions.get_audit()
 if is_instance_valid(pumpkin_interaction):result.pumpkins=pumpkin_interaction.get_audit()
 if is_instance_valid(bush_interactions):result.bushes=bush_interactions.get_audit()
 if is_instance_valid(water_interactions):result.water=water_interactions.get_audit()
 if is_instance_valid(water_particles):result.water_particles=water_particles.get_audit()
 if board_state!=null:result.board_state=board_state.get_audit()
 if material_factory!=null:
  var live=material_factory.get_source_lighting()
  var a:Color=live.ambient
  result.light.current_ambient_rgba=[a.r,a.g,a.b,a.a];result.light.current_directional_intensity=live.directional_intensity
  result.light.registered_lighting_materials=live.registered_materials
 for row in result.renderers:
  var renderer=renderer_nodes.get(row.source_id)
  if is_instance_valid(renderer):row.visibility_in_tree=renderer.is_visible_in_tree();row.rendered=renderer.visible
 return result
func write_audit(path):
 DirAccess.make_dir_recursive_absolute(path.get_base_dir());var f=FileAccess.open(path,FileAccess.WRITE)
 if f:f.store_string(JSON.stringify(get_audit(),'  '))
func close_probe():
 if closed:return
 closed=true;set_process(false)
 build_steps.clear()
 _take_requested_scene()
 initial_poses.clear();initial_renderers.clear()
 if board_state!=null:board_state.close();board_state=null
 if material_factory!=null:material_factory.close()
 for controller in [water_interactions,bush_interactions,pumpkin_interaction,water_particles,kite_interactions,arch_interactions,window_lamp_interaction,door_interaction]:
  if is_instance_valid(controller):controller.close_interaction();controller.queue_free()
 if is_instance_valid(native_scene):native_scene.queue_free()
 renderer_nodes.clear();source_nodes.clear();materials.clear();meshes.clear();textures.clear();material_factory=null
