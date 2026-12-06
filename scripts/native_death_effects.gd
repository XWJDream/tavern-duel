extends "res://scripts/native_combat_effects.gd"
## Source ordinary-death FSM. External Actor references deliberately remain
## distinct from this Spell's own hierarchy, including Actor/Spells damage UI.
var controller: Node
static var prepare_emitters_enabled := true
static var shared_direct_dust_enabled := true
static var baked_debris_enabled := true
static var prepare_scenes_enabled := true
const PREPARED_MINION_SCENES := 14 # Two full rows.
const CardArt = preload("res://assets/card_art/collection.tres")
const ACTOR="__death_actor"
const BODY="__death_body"
const MESH="__death_mesh"
const FRAME_DEBRIS_MATERIAL := "cab-3563ba8b89db13ca6eb196aa111591f1:7232558909440811483"
const DUST_MATERIAL := "cab-3563ba8b89db13ca6eb196aa111591f1:7340926934710486225"
const DEBRIS_ANCHOR := "cab-69c88b234dfa427e02d1fcee9337ae34:-2462271060576946375"
const DeathDust = preload("res://scenes/presentation/death_dust.tscn")
const BakedDebris = preload("res://scripts/baked_minion_debris.gd")
const DebrisAnimation = preload("res://resources/animations/minion_debris.res")
var _dust_material: Material
var _debris_tracks: Dictionary
var _debris_fps: float

func setup_death(owner_game: Node,source_assets,owner_controller: Node,source_routes: Dictionary):
 controller=owner_controller;super.setup(owner_game,source_assets);routes=source_routes
 particle_script=preload("res://scripts/native_death_particles.gd")
 if baked_debris_enabled and not game.headless:
  _debris_tracks = DebrisAnimation.get_meta(&"tracks")
  _debris_fps = float(DebrisAnimation.get_meta(&"fps"))

func gpu_dust_enabled() -> bool:
 return (
  bool(ProjectSettings.get_setting("render_quality/native_death_gpu_dust", false))
  and is_instance_valid(game.presentation) and game.presentation.direct_match_rendering
  and RenderingServer.get_current_rendering_method() in ["mobile", "forward_plus"]
 )

func prepare_gpu_dust() -> void:
 var preview := _make_dust_group(game.spatial_scene, 0)
 if preview == null:return
 preview.position = Vector3(0, -100, 0)
 for child in preview.get_children():
  var dust := child as GPUParticles3D
  dust.show()
  dust.emit_particle(Transform3D.IDENTITY, Vector3.ZERO, Color.WHITE, Color.TRANSPARENT, GPUParticles3D.EMIT_FLAG_POSITION)
 await RenderingServer.frame_post_draw
 preview.queue_free()

func _make_dust_group(anchor: Node3D, dust_seed: int) -> Node3D:
 if not is_instance_valid(anchor):return null
 if _dust_material == null:_dust_material = assets.material(DUST_MATERIAL)
 if _dust_material == null:return null
 var group := DeathDust.instantiate() as Node3D
 for child in group.get_children():
  var dust := child as GPUParticles3D
  dust.material_override = _dust_material
  dust.seed = dust_seed + dust.get_index()
 anchor.add_child(group)
 return group

func can_prepare_death_scene() -> bool:
 return prepare_scenes_enabled and not game.headless and is_instance_valid(game.presentation) and game.presentation.direct_match_rendering and routes.has("minion_death/root")

func prepare_death_scene() -> bool:
 if not can_prepare_death_scene():return false
 var root_key: String=routes["minion_death/root"].root_key
 if _prepared_spell_scenes.get(root_key,[]).size()>=PREPARED_MINION_SCENES:return false
 if not prepare_spell_scene(root_key):return false
 var prepared: Dictionary=_prepared_spell_scenes[root_key].back()
 for materials in prepared.state.materials.values():
  for material in materials:game.native_damage._compensate_reflected_culling(material)
 if gpu_dust_enabled():
  prepared.gpu_death_dust=_make_dust_group(prepared.state.nodes.get(DEBRIS_ANCHOR),0)
 return true

func _uses_shared_dust(effect: Dictionary, spec: Dictionary) -> bool:
 return shared_direct_dust_enabled and is_instance_valid(effect.get("gpu_death_dust")) and spec.system.key in particle_script.DUST_SYSTEMS

func _handle_shared_particle(effect: Dictionary, key: String, play: bool) -> bool:
 var spec: Dictionary = effect.state.particles[key]
 if not _uses_shared_dust(effect, spec):return false
 # These four sources have one unconditional burst at time zero. StopEmitting
 # leaves the already spawned particles alive.
 var started: Dictionary = effect.direct_gpu_dust
 if play and not started.has(key):
  var anchor: Node3D = spec.node
  if not is_instance_valid(anchor):return false
  var dust = particle_script.DeathDustSource
  var count: int = dust.burst_size(spec)
  dust.submit(dust.emitter_for(effect.gpu_death_dust, count), anchor, anchor.global_position, count)
  started[key] = count
 return true

func _particle_seed(effect: Dictionary) -> int:
 return super._particle_seed(effect) + effect.get("direct_gpu_dust", {}).size()

func _setup_particle(node, spec: Dictionary, effect: Dictionary):
 if node is BakedDebris:
  if node.get_parent() == null:_prepare_baked_emitter(node, spec, effect)
  node.activate()
  return
 var screen: Node = game.get("native_screen_effects") if is_instance_valid(game) else null
 if is_instance_valid(screen) and screen.enabled:
  var renderer: Dictionary = spec.renderer
  # Its mask uses mesh position and fixed color. Normals repacked by Godot
  # after an ArrayMesh readback do not affect this material's depth output.
  node.retain_screen_depth_surface = renderer.get("refs", {}).get(".m_Materials[0]") == FRAME_DEBRIS_MATERIAL
 var source_nodes: Dictionary = effect.get("state", {}).get("nodes", {})
 if not source_nodes.is_empty() and node._uses_standard_sampling():
  spec = spec.duplicate()
  spec.source_scope_nodes = source_nodes
  spec.gpu_death_dust = effect.get("gpu_death_dust")
 super._setup_particle(node, spec, effect)

func _prepare_baked_emitter(node: Node3D, spec: Dictionary, effect: Dictionary) -> void:
 var track: Dictionary = _debris_tracks[spec.system.key]
 var clips: Array = track.variants
 var clip: Dictionary = clips[posmod(int(effect.serial) - 1, clips.size())]
 var dust: Dictionary = effect.state.particles[track.dust_source].duplicate()
 dust.autoplay = false
 dust.source_scope_nodes = effect.state.nodes
 dust.gpu_death_dust = effect.gpu_death_dust
 dust.compatibility_basis = effect.projection.global_basis
 if not effect.has("debris_material"):effect.debris_material = assets.material(FRAME_DEBRIS_MATERIAL)
 node.setup(spec, dust, clip, _debris_fps, assets, effect.projection, effect.debris_material)

func begin(record: Dictionary,actor: Dictionary,owner_serial: int) -> Dictionary:
 var unit: Dictionary=record.unit
 var effect: Dictionary=_spawn(str(routes["minion_death/root"].root_key),unit.pos,"minion_death/root",owner_serial)
 if effect.is_empty():return effect
 effect.actor=actor;effect.follow_unit=unit;effect.unit_id=int(unit.id);effect.card_id=str(unit.key);effect.side=int(unit.side)
 effect.context={"key":unit.key,"side":unit.side,"source":unit.pos,"target":{"type":"unit","unit":unit,"pos":unit.pos}}
 effect.source_origin=record.start;effect.actor_clip={};effect.source_moves=[];effect.source_shakes=[];effect.renderer_visibility={};effect.body_hidden=false
 effect.gpu_death_dust=null
 if gpu_dust_enabled():
  var dust_seed:=int(effect.serial)*391
  var prepared_dust: Node3D=effect.get("prepared_scene",{}).get("gpu_death_dust")
  if is_instance_valid(prepared_dust):
   for child in prepared_dust.get_children():child.seed=dust_seed+child.get_index()
   effect.gpu_death_dust=prepared_dust
  else:
   effect.gpu_death_dust=_make_dust_group(effect.state.nodes.get(DEBRIS_ANCHOR),dust_seed)
 effect.direct_gpu_dust = {}
 if not actor.is_empty():
  var body: Node3D=actor.paths.get("RootObject")
  effect.body=body;effect.body_origin=body.position if is_instance_valid(body) else Vector3.ZERO
  var mesh_node: Node3D=actor.paths.get("RootObject/Card_InPlay_Ally/Mesh")
  effect.actor_mesh_key=mesh_node.get_meta("source_key","") if is_instance_valid(mesh_node) else ""
  var mesh: MeshInstance3D=actor.renderers.get(effect.actor_mesh_key)
  if is_instance_valid(mesh):
   var material: Material=mesh.get_surface_override_material(0)
   if material is ShaderMaterial:
    effect.portrait=material.get_shader_parameter("_MainTex")
    if effect.portrait==null:effect.portrait=material.get_shader_parameter("main_tex")
   elif material is StandardMaterial3D:effect.portrait=material.albedo_texture
  if not effect.has("prepared_scene"):
   for materials in effect.state.materials.values():
    for material in materials:game.native_damage._compensate_reflected_culling(material)
 _project(effect)
 _start_event(effect,"__start__",0.0)
 _start_event(effect,"Birth",0.0)
 if prepare_emitters_enabled and not game.headless:
  _plan_emitter_preparation(effect)
 return effect

func _plan_emitter_preparation(effect: Dictionary) -> void:
 var sources: Dictionary = effect.state.particles
 var keys: Dictionary = {}
 var deadline := INF
 for schedule in effect.schedules:
  for index in range(int(schedule.cursor), schedule.data.size()):
   var step: Dictionary = schedule.data[index]
   var age := float(schedule.start) + float(step.get("at", step.get("at_seconds_nominal", 0.0)))
   if age <= 0.0: continue
   for action in step.actions:
    if action.class_name != "ParticlePlayAction" or not bool(action.get("enabled", true)): continue
    var target := _target_key(effect, action)
    var targets := _descendants(target) if bool(_value(effect, action.params.get("m_IncludeChildren"), false)) else [target]
    for key in targets:
     if sources.has(key) and not effect.particles.has(key) and not _uses_shared_dust(effect, sources[key]):
      if not BakedParticles.find_clip(game, effect, sources[key].system.key).is_empty(): continue
      keys[key] = true
      deadline = minf(deadline, age)
 if not keys.is_empty():
  effect.emitter_preparation = {"keys": keys.keys(), "cursor": 0, "deadline": deadline, "prepared": {}}

func prepare_emitters(effect: Dictionary, slots: int) -> int:
 if not effect.has("emitter_preparation"): return 0
 var work: Dictionary = effect.emitter_preparation
 if float(effect.age) <= 0.0000001 or float(effect.age) + 0.0000001 >= float(work.deadline): return 0
 var used := 0
 while used < slots and int(work.cursor) < work.keys.size():
  var key: String = work.keys[work.cursor]
  work.cursor += 1
  if effect.particles.has(key): continue
  var original: Dictionary = effect.state.particles.get(key, {})
  if original.is_empty() or not is_instance_valid(original.node): continue
  var solver: Node3D
  if _debris_tracks.has(original.system.key):
   solver = BakedDebris.new()
   _prepare_baked_emitter(solver, original, effect)
  else:
   solver = particle_script.new()
   var spec := original.duplicate()
   spec.source_scope_nodes = effect.state.nodes
   spec.gpu_death_dust = effect.gpu_death_dust
   solver.prepare_resources(spec, assets, effect.projection)
  work.prepared[key] = solver
  used += 1
 return used

func _new_particle(key: String, effect: Dictionary) -> Node3D:
 if effect.has("emitter_preparation"):
  var prepared: Dictionary = effect.emitter_preparation.prepared
  var solver: Node3D = prepared.get(key)
  if solver != null:
   prepared.erase(key)
   if solver.source_node == effect.state.particles[key].node:
    return solver
   solver.free()
 if _debris_tracks.has(effect.state.particles[key].system.key):
  return BakedDebris.new()
 return super._new_particle(key, effect)

func _free_prepared_emitters(effect: Dictionary) -> void:
 if not effect.has("emitter_preparation"): return
 for solver in effect.emitter_preparation.prepared.values():
  solver.free()
 effect.erase("emitter_preparation")

func _dispose(effect: Dictionary):
 _free_prepared_emitters(effect)
 super._dispose(effect)

func _exit_tree():
 for effect in effects:
  _free_prepared_emitters(effect)
 super._exit_tree()

func _target_key(effect: Dictionary,action: Dictionary) -> String:
 var params: Dictionary=action.params
 var target: Dictionary=params.get("gameObject",params.get("m_GameObject",{}))
 var value=_value(effect,target.get("gameObject",{}))
 if value is String:return value
 if action.get("target_object_key")!=null:return str(action.target_object_key)
 return effect.root_key if int(target.get("ownerOption",0))==0 else ""

func _action(effect: Dictionary,action: Dictionary,moment: float):
 if not bool(action.get("enabled",true)):return
 var params: Dictionary=action.params;var key: String=_target_key(effect,action)
 match str(action.class_name):
  "SpellInitActorVariables":
   for pair in [["m_actorObject",ACTOR],["m_rootObject",BODY],["m_rootObjectMesh",MESH]]:
    var node_name: String=str(params.get(pair[0],{}).get("name",""))
    if node_name!="":effect.variables[node_name]=pair[1]
  "GetCardPortraitTextureAction":
   var node_key: String=str(params.get("storedTexture",{}).get("name",""))
   var portrait: Texture2D = effect.get("portrait")
   if not game.headless:
    var selected: Texture2D = CardArt.texture(effect.card_id)
    if selected != null:portrait = selected
    elif assets.portrait_by_card.has(effect.card_id):
     portrait = assets.load_texture(str(assets.portrait_by_card[effect.card_id]))
   effect.variables[node_key] = portrait
   effect.events.append({"event":"source_portrait_read","card_id":effect.card_id,"time":moment})
  "SetMaterial":
   if key!=MESH:effect.unsupported.append("SetMaterial target "+key);return
   var source_key: String=str(action.get("reference_keys",{}).get("params.material.value",""))
   effect.death_material_key=source_key
   effect.events.append({"event":"source_material_replaced","source_key":source_key,"material_index":int(_value(effect,params.get("materialIndex",{}),0)),"time":moment})
   if game.headless:return
   var mesh: MeshInstance3D=effect.actor.renderers.get(effect.actor_mesh_key)
   if not is_instance_valid(mesh):effect.unsupported.append("Actor.GetRootObjectMesh unavailable");return
   var index: int=int(_value(effect,params.get("materialIndex",{}),0))
   var material: Material=assets.material(source_key)
   # This existing Actor portrait surface was winding-adapted by v31. Preserve
   # its geometry and backend convention; do not flip source indices again.
   mesh.set_surface_override_material(index,material);effect.actor.materials[effect.actor_mesh_key][index]=material
   effect.death_material=material
  "SetMaterialTexture":
   if key!=MESH:effect.unsupported.append("SetMaterialTexture target "+key);return
   var texture=_value(effect,params.get("texture",{}))
   var property: String=str(_value(effect,params.get("namedTexture",{}),"_MainTex"))
   if effect.get("death_material") is ShaderMaterial and texture is Texture2D:
    effect.death_material.set_shader_parameter(property,texture)
    assets.endgame_textures.bind_source_sampler(effect.death_material,property,texture,assets)
    effect.portrait_bound=true
   effect.events.append({"event":"source_portrait_bound","property":property,"card_id":effect.card_id,"time":moment})
  "AnimationPlaythroughAction":
   if key==ACTOR:
    effect.actor_clip={"name":str(_value(effect,params.get("m_AnimName",{}),"")),"start":moment}
    effect.events.append({"event":"source_actor_clip","clip":effect.actor_clip.name,"time":moment})
   else:super._action(effect,action,moment)
  "iTweenShakePosition":
   if key!=BODY:effect.unsupported.append("iTweenShakePosition target "+key);return
   effect.source_shakes.append({"start":moment+float(_value(effect,params.get("delay"),0.0)),"duration":float(_value(effect,params.get("time"),0.0)),"amount":Curves.vec(_value(effect,params.get("vector"),{})),"space":int(params.get("space",0)),"step":-1,"offset":Vector3.ZERO})
   effect.events.append({"event":"source_body_shake","time":moment,"duration":float(_value(effect,params.get("time"),0.0))})
  "iTweenMoveTo":
   var node: Node3D=effect.state.get("nodes",{}).get(key)
   if int(params.get("space",1))!=1:effect.unsupported.append("iTweenMoveTo nonlocal target "+key);return
   if is_instance_valid(node):effect.source_moves.append({"node":node,"origin":node.position,"destination":Curves.vec(_value(effect,params.get("vectorPosition"),{})),"start":moment+float(_value(effect,params.get("delay"),0.0)),"duration":float(_value(effect,params.get("time"),0.0)),"ease":int(params.get("easeType",21)),"stop_on_exit":bool(_value(effect,params.get("stopOnExit"),false))})
   effect.events.append({"event":"source_collision_plane_move","source_key":key,"time":moment,"begin":moment+float(_value(effect,params.get("delay"),0.0)),"duration":float(_value(effect,params.get("time"),0.0))})
  "SetVisibilityRecursiveAction":
   var visible: bool=bool(_value(effect,params.get("visible"),true))
   if key==BODY:
    effect.body_hidden=not visible
    if is_instance_valid(effect.get("body")):effect.body.visible=visible
    effect.events.append({"event":"source_body_visibility","visible":visible,"time":moment})
   else:
    for child_key in _descendants(key):
     effect.renderer_visibility[child_key]=visible
     var node: Node3D=effect.state.get("nodes",{}).get(child_key)
     if is_instance_valid(node):node.set_meta("source_renderer_enabled",visible)
     if effect.particles.has(child_key):effect.particles[child_key].node.source_renderer.m_Enabled=visible
    super._action(effect,action,moment)
  "AudioPlaythroughAction":
   controller.dispatch_body_audio(effect,moment)
   effect.events.append({"event":"source_audio_birth_dispatch","source_event":"@actor/type_5","unit_id":effect.unit_id,"time":moment})
  "InvokeMethod":
   if str(_value(effect,params.get("behaviour"),""))=="ProjectedShadow" and str(_value(effect,params.get("methodName"),""))=="DisableShadow":
    effect.events.append({"event":"source_projected_shadow_disable","source_key":key,"time":moment})
   else:super._action(effect,action,moment)
  _:super._action(effect,action,moment)

func _project(effect: Dictionary):
 super._project(effect)
 if not is_instance_valid(effect.get("projection")) or effect.get("actor",{}).is_empty():return
 var actor: Node3D=effect.actor.root
 if is_instance_valid(actor):effect.projection.global_transform=actor.global_transform

func _sample_animations(effect: Dictionary,time: float):
 super._sample_animations(effect,time)
 for move in effect.get("source_moves",[]):
  if not is_instance_valid(move.node) or time<float(move.start):continue
  var t: float=clampf((time-float(move.start))/maxf(float(move.duration),0.000001),0.0,1.0)
  move.node.position=move.origin.lerp(move.destination,_ease(t,int(move.ease)))

func _sample(effect: Dictionary):
 super._sample(effect)
 if not effect.get("actor",{}).is_empty() and is_instance_valid(effect.actor.root):
  if not effect.get("actor_clip_finished", false) and not effect.actor_clip.is_empty():
   assets.sample_clip(effect.actor,str(effect.actor_clip.name),maxf(0.0,float(effect.age)-float(effect.actor_clip.start)))
   effect.actor_clip_finished = effect.body_hidden
  var body: Node3D=effect.get("body")
  if is_instance_valid(body):
   body.visible=not bool(effect.body_hidden)
   var source_world_offset: Vector3=_shake_offset(effect)
   var board_basis:=Basis(Vector3.RIGHT,Vector3(0,sin(PI/12.0),cos(PI/12.0)),Vector3(0,cos(PI/12.0),-sin(PI/12.0)))*PROJECTION_SCALE
   if SourceProjection.from_game(game)!=null:board_basis=SourceProjection.REFLECTION
   body.position=effect.body_origin+body.get_parent().global_basis.inverse()*(board_basis*source_world_offset)

func _shake_offset(effect: Dictionary) -> Vector3:
 var offset:=Vector3.ZERO
 for shake in effect.source_shakes:
  var age: float=float(effect.age)-float(shake.start)
  if age<0.0 or age>=float(shake.duration):continue
  # Native iTween random-frame sampling is replaced by a fixed visual-only
  # clock. Source amplitude/duration/decay are retained; never use game.rng.
  var step: int=int(floor(age*120.0))
  while int(shake.step)<step:
   shake.step+=1
   var amount: Vector3=shake.amount*(1.0-float(shake.step)/120.0/float(shake.duration))
   shake.offset=Vector3(visual_rng.randf_range(-amount.x,amount.x),visual_rng.randf_range(-amount.y,amount.y),visual_rng.randf_range(-amount.z,amount.z))
  offset+=shake.offset
 return offset

func _audit(effect: Dictionary) -> Dictionary:
 var result: Dictionary=super._audit(effect)
 result.direct_gpu_dust = effect.get("direct_gpu_dust", {}).duplicate()
 result.unit_id=effect.get("unit_id",-1);result.card_id=effect.get("card_id","");result.side=effect.get("side",-1);result.body_hidden=effect.get("body_hidden",false);result.portrait_bound=effect.get("portrait_bound",false);result.death_material_key=effect.get("death_material_key","")
 result.actor_clip=effect.get("actor_clip",{}).duplicate(true)
 if effect.get("death_material") is ShaderMaterial:
  result.portrait_parameters={"_ValueRange":effect.death_material.get_shader_parameter("_ValueRange"),"_Transistion":effect.death_material.get_shader_parameter("_Transistion"),"_Color":effect.death_material.get_shader_parameter("_Color")}
 for particle in result.particles:
  for issue in particle.get("unsupported",[]):
   var node_name: String="particle:"+str(particle.source_key)+":"+str(issue)
   if not result.unsupported.has(node_name):result.unsupported.append(node_name)
 return result

func release(effect: Dictionary):
 if is_instance_valid(effect.get("body")):effect.body.position=effect.get("body_origin",Vector3.ZERO)
 _dispose(effect)
