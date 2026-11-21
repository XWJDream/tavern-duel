extends SceneTree
const Base=preload("res://scripts/native_combat_particles.gd")
const Death=preload("res://scripts/native_death_particles.gd")
const Effects=preload("res://scripts/native_death_effects.gd")
const Assets=preload("res://scripts/native_death_assets.gd")
var failed:=false
var checks:=0
var meshes:=0
var native_samples:=0
var reused_samples:=0
func require(ok:bool,label:String):
 if not ok:failed=true;push_error("DEATH_INITIAL_GEOMETRY_FAIL "+label)
func compare(a,b,label:String,geometry:bool=true):
 require(var_to_bytes(a.particles)==var_to_bytes(b.particles),label+" particles")
 require(a.rng.state==b.rng.state and a.death_rng.state==b.death_rng.state,label+" RNG")
 for field in ["emitted_count","live_count","active","collision_count","screen_size_clamped","simulation_time","stop_time","death_events","subemitter_emitted","pending_events","speed_segments","last_emitter","last_local_scale"]:
  require(var_to_bytes(a.get(field))==var_to_bytes(b.get(field)),label+" "+field)
 if geometry:
  require(a.mesh.get_surface_count()==b.mesh.get_surface_count(),label+" surfaces")
  for i in mini(a.mesh.get_surface_count(),b.mesh.get_surface_count()):
   require(var_to_bytes(a.mesh.surface_get_arrays(i))==var_to_bytes(b.mesh.surface_get_arrays(i)),label+" mesh");meshes+=1
  require(a.mesh_instance.visible==b.mesh_instance.visible,label+" visibility")
 require(a.subemitter_templates.size()==b.subemitter_templates.size(),label+" templates")
 for i in mini(a.subemitter_templates.size(),b.subemitter_templates.size()):compare(a.subemitter_templates[i].solver,b.subemitter_templates[i].solver,label+" child",true)
 checks+=1
func _initialize():call_deferred("run")
func compare_prepared_resources(spec:Dictionary,assets,world:Node3D,effects:Node,state:Dictionary):
 var source:Node3D=spec.node
 source.set_meta("source_renderer_enabled",false)
 var resource_spec:=spec.duplicate()
 resource_spec.source_scope_nodes=state.nodes
 var prepared=Death.new()
 prepared.prepare_resources(resource_spec,assets,world)
 require(prepared.get_parent()==null and prepared.mesh.get_surface_count()==0,"prepared emitter stays detached")
 require(prepared.particles.is_empty() and prepared.emitted_count==0,"preparation does not emit")
 var original_position:=world.position
 world.position+=Vector3(.375,-.5,.125)
 source.set_meta("source_renderer_enabled",true)
 var eager=Death.new()
 var effect:Dictionary={"projection":world,"serial":29,"particles":{},"state":state,"_sampling_particle_setup":true}
 effects._setup_particle(eager,spec,effect)
 effects._setup_particle(prepared,spec,effect)
 compare(eager,prepared,str(spec.system.key)+" prepared activation")
 for age in [0.0,.017,.5,.9,.21,1.2]:
  eager.seek(age);prepared.seek(age)
  compare(eager,prepared,str(spec.system.key)+" prepared seek "+str(age))
 eager.free();prepared.free()
 world.position=original_position

func compare_native_numeric(spec:Dictionary,assets,world:Node3D,key:String):
 var reference=Death.new();var candidate=Death.new();var fallback=Death.new()
 reference.setup(spec,assets,world,314159);candidate.setup(spec,assets,world,314159);fallback.setup(spec,assets,world,314159)
 if not reference.collision_planes.is_empty() and not reference.subemitter_templates.is_empty():
  fallback._native_numeric_plane_count=fallback.collision_planes.size()
  var times:Array[float]=[0.0,0.002,0.021,0.009]
  for frame in range(1,91):times.append(float(frame)/60.0+0.003)
  times.append_array([0.125,0.93,2.99,3.1])
  for age in times:
   world.position=Vector3(sin(age)*0.12,cos(age)*0.07,0.15)
   Base.native_numeric_mode=Base.NativeNumericMode.DISABLED
   reference.seek(age)
   Base.native_numeric_mode=Base.NativeNumericMode.DEATH_ONLY
   Base.profile_seek=true
   candidate.seek(age)
   native_samples+=candidate._native_numeric_samples
   fallback.seek(age)
   require(fallback._native_numeric_samples==0,"native kernel unavailable")
   Base.profile_seek=false
   compare(reference,candidate,key+" native numeric "+str(age))
   compare(reference,fallback,key+" fallback "+str(age))
  Base.native_numeric_mode=Base.NativeNumericMode.DISABLED
 world.position=Vector3.ZERO
 reference.free();candidate.free();fallback.free()

func compare_reused_collision(spec: Dictionary, assets, world: Node3D) -> void:
 var reference = Death.new()
 reference.setup(spec, assets, world, 314159)
 if reference.collision_planes.is_empty() or reference.subemitter_templates.size() != 1 or int(reference.subemitter_templates[0].type) != 2:
  reference.free()
  return
 var candidate = Death.new()
 candidate.setup(spec, assets, world, 314159)
 var times: Array[float] = [0.0, 0.003, 0.027, 0.009]
 for frame in range(1, 91):times.append(float(frame) / 60.0 + 0.003)
 times.append_array([0.125, 0.93, 1.99, 2.1])
 for age in times:
  world.position = Vector3(sin(age) * 0.12, cos(age) * 0.07, 0.15)
  Base.reuse_death_collision_samples = false
  reference.seek(age)
  Base.reuse_death_collision_samples = true
  candidate.seek(age)
  reused_samples += candidate._death_draw_states.size()
  compare(reference, candidate, str(spec.system.key) + " reused collision " + str(age))
 world.position = Vector3.ZERO
 reference.free();candidate.free()
func run():
 var assets=Assets.new();assets.setup(null,"res://assets/original_death_v35/")
 var world:=Node3D.new();root.add_child(world)
 var state:Dictionary=assets.instantiate("cab-69c88b234dfa427e02d1fcee9337ae34:5210564580019615545",world)
 var effects=Effects.new();root.add_child(effects);effects.assets=assets
 var count:=0
 for key in state.particles:
  var spec:Dictionary=state.particles[key]
  spec.node.set_meta("source_renderer_enabled",true)
  for scenario in ["normal","speed","stop","destroy"]:
   var a=Death.new();var b=Death.new()
   Base.death_initial_geometry_defer_enabled=false
   effects._setup_particle(a,spec,{"projection":world,"serial":71,"particles":{},"_sampling_particle_setup":true})
   Base.death_initial_geometry_defer_enabled=true
   effects._setup_particle(b,spec,{"projection":world,"serial":71,"particles":{},"_sampling_particle_setup":true})
   require(b.mesh.get_surface_count()==0,"initial geometry deferred")
   require(not b.defer_initial_geometry and not b._skip_initial_geometry,"one-shot reset")
   compare(a,b,key+" setup",false)
   if scenario=="speed":a.set_playback_speed(.7,0.0);b.set_playback_speed(.7,0.0)
   if scenario=="stop":a.stop_emitting(0.0);b.stop_emitting(0.0)
   if scenario=="destroy":a.source_destroy();b.source_destroy()
   for age in [0.0,.017,.5,.9,.21,1.2]:
    a.seek(age);b.seek(age);compare(a,b,key+scenario+str(age))
   a.free();b.free()
  # Enabled global flag alone must never defer independent setup or spawn.
  var direct=Death.new();var eager=Death.new()
  Base.death_initial_geometry_defer_enabled=false;direct.setup(spec,assets,world,99)
  Base.death_initial_geometry_defer_enabled=true
  effects._setup_particle(eager,spec,{"projection":world,"serial":0,"particles":{}})
  var spawn_reference=Death.new();Base.death_initial_geometry_defer_enabled=false;spawn_reference.setup(spec,assets,world,0)
  Base.death_initial_geometry_defer_enabled=true;compare(spawn_reference,eager,"spawn outside sample")
  spawn_reference.free()
  var independent=Death.new();independent.setup(spec,assets,world,99)
  compare(direct,independent,"independent")
  require(not eager.defer_initial_geometry and not eager._skip_initial_geometry,"outside sample not armed")
  direct.free();eager.free();independent.free();count+=1
  compare_prepared_resources(spec,assets,world,effects,state)
  compare_native_numeric(spec,assets,world,key)
  compare_reused_collision(spec,assets,world)
 # The caller helper must not arm a derived/unknown particle adapter.
 var derived:=GDScript.new();derived.source_code='extends "res://scripts/native_death_particles.gd"\n'
 require(derived.reload()==OK,"unknown subclass compiles")
 var unknown=derived.new();var unknown_reference=derived.new()
 var first:Dictionary=state.particles.values()[0]
 Base.death_initial_geometry_defer_enabled=false;unknown_reference.setup(first,assets,world,391)
 Base.death_initial_geometry_defer_enabled=true
 effects._setup_particle(unknown,first,{"projection":world,"serial":1,"particles":{},"_sampling_particle_setup":true})
 compare(unknown_reference,unknown,"unknown subclass fallback")
 unknown.free();unknown_reference.free()
 Base.death_initial_geometry_defer_enabled=false
 if ClassDB.class_exists(&"TavernParticleKernel") and ClassDB.class_has_method(&"TavernParticleKernel",&"advance_effect_states") and ClassDB.class_has_method(&"TavernParticleKernel",&"prepare_effect_simulation"):
  require(native_samples>0,"native numeric coverage")
 world.free();effects.free()
 require(reused_samples > 0, "reused collision coverage")
 if not failed:print("DEATH_INITIAL_GEOMETRY_PASS sources=",count," checks=",checks," meshes=",meshes," native_samples=",native_samples," reused_samples=",reused_samples)
 quit(1 if failed else 0)
