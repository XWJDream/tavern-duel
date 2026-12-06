extends "res://scripts/native_combat_effects.gd"
## Only end-game-specific actions are added here. Source meshes/curves/particles,
## render-to-texture, material sampling and retirement keep the common renderer.
const PORTRAIT_RENDERERS_PER_FRAME := 4
var controller: Node
var profile_action_times := false
func setup_endgame(owner_game: Node,source_assets,owner_controller: Node,source_routes: Dictionary):
 controller=owner_controller
 super.setup(owner_game,source_assets)
 routes=source_routes

func prepare_hero_scene(route_id: String) -> void:
 while not prepare_hero_step(route_id):pass

func prepare_hero_step(route_id: String) -> bool:
 if not routes.has(route_id):return true
 var route: Dictionary = routes[route_id]
 var root_key: String = route.root_key
 if _prepared_spell_scenes.get(root_key, []).is_empty() and not prepare_spell_scene(root_key):return true
 var prepared: Dictionary = _prepared_spell_scenes[root_key].back()
 if prepared.has("particles"):
  if not prepared.has("remaining_particles"):
   var materials: Array = prepared.remaining_capture_materials
   if not materials.is_empty():_prepare_mesh_capture(materials.pop_back())
   return materials.is_empty()
  var key: String=prepared.remaining_particles.pop_back()
  var spec: Dictionary=prepared.state.particles[key].duplicate()
  spec.source_scope_nodes=prepared.state.nodes
  spec.firework_events = route_id == "endgame_win/root"
  var solver: Node3D=particle_script.new()
  prepared.projection.add_child(solver)
  solver.prepare_resources(spec,assets,prepared.projection)
  _prepare_particle_capture(solver)
  prepared.particles[key]=solver
  if prepared.remaining_particles.is_empty():prepared.erase("remaining_particles")
  return not prepared.has("remaining_particles") and prepared.remaining_capture_materials.is_empty()
 var sources: Dictionary = prepared.state.particles
 var playing := {}
 var clips := {}
 for key in sources:
  if bool(sources[key].system.data.get("playOnAwake", false)):playing[key] = true
 for step in route.event_schedules.Action.state_enter_schedule:
  for action in step.actions:
   if not bool(action.get("enabled", true)):continue
   match str(action.class_name):
    "ParticlePlayAction":
     var key: String = action.get("target_object_key", root_key)
     var targets: Array = _descendants(key) if bool(action.params.get("m_IncludeChildren", {}).get("value", false)) else [key]
     for target in targets:
      if sources.has(target):playing[target] = true
    "PlayAnimation":
     var clip: String = action.get("clip_key", action.params.get("animName", {}).get("value", ""))
     if assets.clips.has(clip):clips[clip] = true
 # Resolve source curves before the animation key can activate the explosion.
 for clip in clips:assets.clip_tracks(clip)
 _prepare_portrait_samplers(prepared.state)
 prepared.particles = {}
 prepared.remaining_capture_materials = []
 if route_id == "endgame_win/root" and is_instance_valid(game.native_transmission):
  for materials in prepared.state.materials.values():
   prepared.remaining_capture_materials.append_array(materials)
 if playing.is_empty():return prepared.remaining_capture_materials.is_empty()
 prepared.remaining_particles=playing.keys()
 prepared.remaining_particles.reverse()
 return false

func _prepare_mesh_capture(material: Material) -> void:
 var capture: Node = game.native_transmission
 if not is_instance_valid(capture):return
 game.native_damage._compensate_reflected_culling(material)
 _prepare_material_uniforms(material)
 capture.prepare_surface_material(material, true)

func _prepare_particle_capture(solver: Node3D) -> void:
 _prepare_material_uniforms(solver.material)
 var capture: Node = game.native_transmission
 if not is_instance_valid(capture):return
 capture.prepare_surface_material(solver.material, true)
 for template in solver.subemitter_templates:_prepare_particle_capture(template.solver)

func _prepare_material_uniforms(material: Material) -> void:
 if material is ShaderMaterial and material.shader != null:
  MaterialFrame.shader_uniforms(material.shader, _shader_uniforms)

func _prepare_portrait_samplers(state: Dictionary):
 var portraits: Array[Texture2D] = [controller.actor_portrait_texture("HERO_07"), controller.actor_portrait_texture("HERO_08")]
 for materials in state.materials.values():
  for material in materials:
   if not material is ShaderMaterial or not assets.is_portrait_material(material):continue
   game.native_damage._compensate_reflected_culling(material)
   for texture in portraits:
    if texture == null:continue
    # Prepare both sampler variants without changing the live portrait or its
    # per-instance uniforms. The source assignment still runs at its key.
    var preview: ShaderMaterial = material.duplicate()
    preview.set_shader_parameter("_MainTex", texture)
    assets.endgame_textures.bind_source_sampler(preview, "_MainTex", texture, assets)
    _prepare_material_uniforms(preview)
    var capture: Node = game.native_transmission
    if is_instance_valid(capture):
     capture.prepare_shader_variant(preview.shader)
     if is_instance_valid(capture.radiance_capture):capture.radiance_capture.prepare_shader_variant(preview.shader)

func _setup_particle(node, spec: Dictionary, effect: Dictionary):
 if effect.route_id == "endgame_win/root" or effect.get("sampling_hero_particles", false):
  spec = spec.duplicate()
  spec.firework_events = effect.route_id == "endgame_win/root"
  spec.defer_hero_initial_draw = effect.get("sampling_hero_particles", false)
 super._setup_particle(node, spec, effect)

func _sample(effect: Dictionary):
 if effect.has("hidden_portrait_root"):
  if controller.prepare_hidden_actor_portrait(effect, effect.hidden_portrait_root, PORTRAIT_RENDERERS_PER_FRAME):
   effect.erase("hidden_portrait_root")
 effect.sampling_hero_particles = true
 super._sample(effect)
 effect.erase("sampling_hero_particles")

func _spawn_route(route_id: String, anchor: Vector2, event: String, owner_serial: int, context: Dictionary={}) -> Dictionary:
 var effect: Dictionary = super._spawn_route(route_id, anchor, event, owner_serial, context)
 if effect.is_empty() or game.headless:return effect
 effect.append_particle_materials = true
 var prepared: Dictionary = effect.get("prepared_scene", {}).get("particles", {})
 if prepared.is_empty():return effect
 # Predict the next seeds from the source play order. The live solver takes a
 # prepared row only when its RNG state matches, including on match restart.
 var playing: Dictionary = effect.particles.duplicate()
 var next_seed := _particle_seed(effect)
 for schedule in effect.schedules:
  for step in schedule.data.slice(schedule.cursor):
   for action in step.actions:
    if action.class_name == "InvokeMethod":
     if _value(effect, action.params.get("behaviour")) == "AssignActorPortraitToChildren" and _value(effect, action.params.get("methodName")) == "AssignPortraitToAllChildren":
      # The crack mesh plays before the fragments are assigned and revealed.
      # Only currently hidden renderers are eligible for early binding.
      effect.hidden_portrait_root = _target_key(effect, action)
    if action.class_name != "ParticlePlayAction":continue
    var key := _target_key(effect, action)
    var children := bool(_value(effect, action.params.get("m_IncludeChildren"), false))
    for target in (_descendants(key) if children else [key]):
     if playing.has(target) or not effect.state.particles.has(target):continue
     if prepared.has(target):prepared[target].prepare_hero_births(next_seed)
     playing[target] = true
     next_seed += 1
 return effect

func _new_particle(key: String, effect: Dictionary) -> Node3D:
 var pending: Dictionary = effect.get("prepared_scene", {}).get("particles", {})
 if pending.has(key):
  var solver: Node3D = pending[key]
  pending.erase(key)
  return solver
 return super._new_particle(key, effect)

func _action(effect: Dictionary,action: Dictionary,moment: float):
 var params: Dictionary=action.params
 match str(action.class_name):
  "AudioPlaythroughAction","AudioPlayAction","AudioPlayClipAction","AudioStopAction","AudioVolumeFadeAction":
   controller.on_source_audio_action(effect,action,moment)
  "SetProperty":
   var property: Dictionary=params.get("targetProperty",{})
   var target_key: String=str(action.get("reference_keys",{}).get("params.targetProperty.TargetObject.value",""))
   var target: Dictionary=assets.objects.get(target_key,{})
   if target.get("type","")=="ParticleSystem" and property.get("PropertyName","")=="playbackSpeed":
    var key: String=str(target.refs.get(".m_GameObject",""))
    var value: float=float(_value(effect,property.get("FloatParameter",{}),1.0))
    # Unity PS exists before Play. Cache its absolute speed before the lazy
    # compatibility particle wrapper is born in the following source action.
    if effect.has("components"):effect.components.set_particle_speed(key,value,moment)
    effect.events.append({"event":"source_particle_speed","source_key":target_key,"game_object":key,"value":value,"time":moment,"before_player_creation":not effect.particles.has(key)})
   else:super._action(effect,action,moment)
  "SpellInitActorVariables":
   for field in ["m_actorObject","m_rootObject","m_rootObjectMesh"]:
    var node_name: String=str(params.get(field,{}).get("name",""))
    if node_name!="":effect.variables[node_name]="__endgame_hero_body_"+str(effect.context.side)
  "SetVisibilityRecursiveAction":
   var key: String=_target_key(effect,action)
   if key.begins_with("__endgame_hero_body_"):controller.set_hero_body_visible(int(effect.context.side),bool(_value(effect,params.get("visible"),true)),moment)
   else:
    if bool(params.get("resetOnExit",false)):
     var keys: Array=_descendants(key) if bool(params.get("includeChildren",true)) else [key]
     for child_key in keys:
      var renderer: Node3D=effect.state.get("renderers",{}).get(child_key)
      if is_instance_valid(renderer):effect.restores.append({"node":renderer,"property":"visible","value":renderer.visible})
    super._action(effect,action,moment)
  "ActorSetVisibility":controller.set_hero_body_visible(int(effect.context.side),bool(_value(effect,params.get("m_Visible"),true)),moment)
  "InvokeMethod":
   var behaviour: String=str(_value(effect,params.get("behaviour"),""));var method: String=str(_value(effect,params.get("methodName"),""))
   if behaviour=="AssignActorPortraitToChildren" and method=="AssignPortraitToAllChildren":controller.assign_actor_portrait(effect,_target_key(effect,action),moment)
   else:super._action(effect,action,moment)
  "ScaleTime","SetTimeScaleAction":
   var item: Dictionary={"kind":"endgame_time_scale","params":params,"start":moment}
   effect.continuous.append(item);_apply_continuous(effect,item)
  "SendEventBasedOnEntityTagAction","GetPetModelAction","GameObjectIsNull":
   # These source branches must have been resolved explicitly for the current
   # basic heroes/no-pet context by the normalized source schedule.
   effect.events.append({"event":"source_resolved_branch","action":action.class_name,"time":moment})
  _ :super._action(effect,action,moment)

func _apply_continuous(effect: Dictionary,action: Dictionary,particle_sample_follows: bool=false):
 if action.kind=="endgame_time_scale":
  var params: Dictionary=action.params
  controller.set_source_time_scale(effect,float(_value(effect,params.get("timeScale",params.get("m_Scale")),1.0)))
 else:super._apply_continuous(effect,action,particle_sample_follows)

func _target_key(effect: Dictionary,action: Dictionary) -> String:
 var params: Dictionary=action.params
 var target: Dictionary=params.get("gameObject",params.get("m_GameObject",{}))
 var value=_value(effect,target.get("gameObject",{}))
 if value is String:return value
 if action.get("target_object_key")!=null:return str(action.target_object_key)
 return effect.root_key if int(target.get("ownerOption",0))==0 else ""

func _spawn(root_key: String,anchor: Vector2,route_id: String,owner_serial: int) -> Dictionary:
 var effect: Dictionary=super._spawn(root_key,anchor,route_id,owner_serial)
 if not effect.is_empty() and not game.headless:
  # Same reflected source/board basis as damage. Preserve original CullBack
  # front faces by compensating the backend's negative-model front-face flip.
  for materials in effect.state.materials.values():
   for material in materials:game.native_damage._compensate_reflected_culling(material)
 return effect

func _run_schedules(effect: Dictionary):
 for schedule in effect.schedules:
  while int(schedule.cursor)<schedule.data.size():
   var step: Dictionary=schedule.data[int(schedule.cursor)]
   var ideal: float=float(schedule.start)+float(step.at)+float(schedule.get("offset",0.0))
   if float(effect.age)+0.0000001<ideal:break
   if int(schedule.cursor)>0:
    var previous: Dictionary=schedule.data[int(schedule.cursor)-1]
    var has_animate: bool=previous.actions.any(func(a):return str(a.class_name)=="AnimateFloatV2")
    if has_animate and float(step.at)>float(previous.at):
     if not schedule.has("eligible_frame"):
      schedule.eligible_frame=controller.frame_id;break
     if controller.frame_id<=int(schedule.eligible_frame):break
   schedule.erase("eligible_frame")
   var moment: float=maxf(ideal,float(effect.age))
   schedule.offset=float(schedule.get("offset",0.0))+moment-ideal
   _exit_state(effect,moment)
   effect.current_state=step.state_name
   effect.events.append({"event":"state_enter","state":step.state_name,"time":moment,"frame":controller.frame_id})
   if profile_action_times:
    for action in step.actions:
     var started := Time.get_ticks_usec()
     _action(effect, action, moment)
     var cost := Time.get_ticks_usec() - started
     if cost >= 100:
      print("ENDGAME_ACTION ", JSON.stringify({"frame":controller.frame_id,"route":effect.route_id,
       "state":step.state_name,"class":action.class_name,
       "target":action.get("target_object_key",""),"usec":cost}))
   else:
    for action in step.actions:_action(effect,action,moment)
   schedule.cursor+=1
   if str(step.state_name)=="None State" and not effect.get("notified_finished",false):
    effect.notified_finished=true
    controller.on_source_callback(effect,{"event":"OnSpellFinished","source":"entered original None state"},moment)

func _start_event(effect: Dictionary,event: String,start: float):
 var source: Dictionary=routes.get(effect.route_id,{}).get("event_schedules",{}).get(event,{})
 effect.source_event=event;effect.source_event_origin=start;effect.expires=0.0
 if event=="Action":effect.notified_finished=false
 if source.is_empty():return
 var rows: Array=source.get("state_enter_schedule",[]).duplicate(true)
 var offset:=0.0
 if source.has("random_offset"):
  var random: Dictionary=source.random_offset
  offset=visual_rng.randf_range(float(random.min),float(random.max))
  for row in rows:
   if not str(row.state_name) in random.applies_to_states_except:row.at=float(row.at)+offset
 effect.random_offset=offset
 effect.schedules=[{"data":rows,"cursor":0,"start":start,"offset":0.0}]
 _run_schedules(effect)
 # None does not destroy these cached hero spells. Their original ObjectContainer
 # is null; original firework particles keep running until the session is retired.

func _audit(effect: Dictionary) -> Dictionary:
 var audit: Dictionary=super._audit(effect)
 for particle in audit.particles:_surface_particle_unknowns(particle,audit.unsupported)
 return audit

func _surface_particle_unknowns(particle: Dictionary,unknowns: Array):
 for field in particle.get("unsupported",[]):
  var message: String="particle:"+str(particle.get("source_key",""))+":"+str(field)
  if not unknowns.has(message):unknowns.append(message)
 for child in particle.get("subemitter_audits",[]):_surface_particle_unknowns(child,unknowns)
