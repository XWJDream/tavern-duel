extends RefCounted
## Optional, bounded loading-screen preparation. Prepared nodes stay dormant.
static var enabled:bool=true
static var extended:bool=true
static var summon_enabled:bool=true
const Transmission=preload("res://scripts/native_combat_transmission.gd")
const CaptureMaterials=preload("res://scripts/native_combat_capture_materials.gd")
const RenderTexture=preload("res://scripts/native_combat_rendertexture.gd")
const Particles=preload("res://scripts/native_combat_particles.gd")
const BakedParticles=preload("res://scripts/baked_combat_particles.gd")
const ColorDomain=preload("res://scripts/legacy_color_domain.gd")
const History=preload("res://scripts/native_history_renderer.gd")
const SourceProjection=preload("res://scripts/source_board_projection.gd")
const ATTACK_ROOTS=["attack_friendly","attack_opponent","attack_impact_small","attack_impact_medium","attack_impact_large","attack_impact_mega"]
const SPELLS_WITH_CAPTURE=["CS2_024","CS2_026","CS2_029","CS2_061","CS2_062","EX1_308","GAME_005"]
const SPELL_ASSET_ROUTES=["CS2_022/start","EX1_277/missile","EX1_277/impact","CS2_056/impact","CS2_057/impact"]
const SHADOW_IMPACT_MATERIALS={
 "cab-3563ba8b89db13ca6eb196aa111591f1:-2194075555516830427":4, # Rocks
 "cab-3563ba8b89db13ca6eb196aa111591f1:-3764023389316094429":2, # FireImpactRing
}
const SPELL_SCENE_ROUTES=["CS2_062/friendly_area","CS2_062/opponent_area","CS2_032/friendly_area","CS2_032/opponent_area","CS2_056/impact","GAME_005/friendly_area"]
const SPELL_SCENE_COPIES=2
const STATUS_ROUTES=["frozen_minion/root","frozen_hero/root","taunt/root","sleep/root"]
# Source materials that initialized world mirror variants on release, freeze or death.
const AREA_WORLD_MATERIALS=[
 "cab-3563ba8b89db13ca6eb196aa111591f1:-718101994374533822", # Flamestrike render plane
 "cab-3563ba8b89db13ca6eb196aa111591f1:7599574081972655635", # Flamestrike smoke
]
const COMBAT_PARTICLE_TEXTURES=[
 "cab-1c162886f5e4ea6804c80f2e68d53bbb:3312588331240777287", # Shadow Bolt missile trail
 "cab-572cbaceb2612afe464bd92ebbf0736a:7838077546576475677", # Purple impact rocks
]
const FROZEN_WORLD_MATERIAL="cab-3563ba8b89db13ca6eb196aa111591f1:-1462343879918698375"
const DEATH_FRAME_DEBRIS="cab-3563ba8b89db13ca6eb196aa111591f1:7232558909440811483"
const DEATH_WORLD_MATERIALS=[
 DEATH_FRAME_DEBRIS,
 "cab-69c88b234dfa427e02d1fcee9337ae34:-1258035316725772468", # Default particle
]
const DEATH_PORTRAIT_MATERIAL="cab-3563ba8b89db13ca6eb196aa111591f1:6737433705032255151"
const WORLD_MIRROR_SHADERS: Array[String] = [
 "res://shaders/native_combat_urp_simple_lit.gdshader",
 "res://shaders/native_combat_fresnel.gdshader",
 "res://shaders/native_damage_text_outline.gdshader",
 "res://shaders/native_hand_highlight.gdshader",
 "res://shaders/native_target_dynamic_highlight.gdshader",
 "res://shaders/native_summon_dust.gdshader",
]
const OPENING_MIRROR_SHADERS: Array[String] = [
 "res://assets/native_cards/source_title_antialias.gdshader",
 "res://shaders/native_status_unlit_texture.gdshader",
 "res://shaders/native_status_hero_unlit_transparent.gdshader",
 "res://shaders/native_summon_highlight.gdshader",
 "res://shaders/native_summon_hidden_glow.gdshader",
 "res://shaders/native_summon_scroll.gdshader",
 "res://shaders/native_combat_endgame_scrolling_manual.gdshader",
 "res://shaders/native_coin_dissolve.gdshader",
 "res://shaders/native_coin_fresnel.gdshader",
 "res://shaders/native_coin_reflection.gdshader",
]
const FROSTBOLT_SHARD_MESH="cab-66e7137de3b79380e05eb711ae004556:3051026072784107813"
const DEATH_DEBRIS_MESHES=[
 "cab-66e7137de3b79380e05eb711ae004556:1218328019998536096",
 "cab-66e7137de3b79380e05eb711ae004556:4201628369281957894",
 "cab-66e7137de3b79380e05eb711ae004556:8730187816392928795",
 "cab-66e7137de3b79380e05eb711ae004556:-1165814676735467180",
]
const HISTORY_DEPTH_SHADERS=[
 "res://shaders/native_combat_diffuse_color.gdshader",
 "res://shaders/native_history_portrait.gdshader",
]
var _warm_materials:Dictionary={}
var _warming_android:=false
var _warm_preview:Node3D
var _preview_drawn:=false
var done:bool=false
var error:String=""
var warnings:Array=[]
var cursor:int=0
var total:int=0
var prepared_sources:int=0
var prepared_glyphs:int=0
var prepared_transmissions:int=0
var transmission_cpu_usec:int=0
var _extended:bool=false
var _summon_enabled:bool=false
var summon_tasks:int=0
var _transmission:Node
var _radiance:Node
var _damage:Node
var _screen_effects:Node
var prepared_captures:int=0
var prepared_spell_meshes:int=0
var prepared_spell_mesh_layouts:int=0
var prepared_spell_materials:int=0
var prepared_spell_scenes:int=0
var prepared_attack_scenes:int=0
var prepared_summon_meshes:int=0
var prepared_summon_textures:int=0
var prepared_opponent_hand:int=0
var prepared_minion_actors:int=0
var prepared_hand_out:int=0
var prepared_hand_highlight:int=0
var prepared_targeting_steps:int=0
var prepared_world_shaders:int=0
var prepared_screen_depth_shaders:int=0
var prepared_debris_layouts:int=0
var prepared_death_portraits:int=0
var prepared_history_assets:int=0
var prepared_highlight_pipelines:int=0
var prepared_hero_masks:int=0
var prepared_status_meshes:int=0
var prepared_status_textures:int=0
var skipped_captures:Array=[]
var setup_usec:int=0
var item_cpu_usec:int=0
var max_item_usec:int=0
var _started_usec:int=0
var _finished_usec:int=0
var _jobs:Array=[]
var _capture_sources:Dictionary={}
var _capture_factory=CaptureMaterials.new()

func setup(game:Node)->void:
 _warming_android=OS.has_feature("android") and RenderingServer.get_current_rendering_method()=="mobile"
 _started_usec=Time.get_ticks_usec()
 _extended=extended
 _summon_enabled=summon_enabled
 if _extended or _summon_enabled:_transmission=Transmission.new()
 if not is_instance_valid(game.native_combat) or not is_instance_valid(game.native_death):
  _warn("Effect material preparation requires initialized combat/death assets.")
  _finish();return
 var combat=game.native_combat.assets
 var roots:Array=[]
 for label in ATTACK_ROOTS:
  var key:String=str(combat.manifest.get("root_labels",{}).get(label,""))
  if key.is_empty():_warn("Missing attack material preparation root: "+label);continue
  roots.append(key)
 # Only the known supported Archer routes, not every spell in the manifest.
 for route in ["CS2_189/missile","CS2_189/impact"]:
  if game.native_combat.effect_player.routes.has(route):
   roots.append(str(game.native_combat.effect_player.routes[route].root_key))
 _queue_scope(combat,roots,"combat",true)
 var death=game.native_death.assets
 var death_roots:Array=[]
 for label in ["minion_death","minion_death_splat"]:
  var key:String=str(death.manifest.get("root_labels",{}).get(label,""))
  if key.is_empty():_warn("Missing death material preparation root: "+label);continue
  death_roots.append(key)
 _queue_scope(death,death_roots,"death",false)
 var death_effects: Node = game.native_death.get("effects")
 if is_instance_valid(death_effects) and death_effects.gpu_dust_enabled():
  _jobs.append({"kind":"death_gpu_dust", "owner":death_effects})
 if is_instance_valid(death_effects) and death_effects.can_prepare_death_scene():
  for copy in death_effects.PREPARED_MINION_SCENES:
   _jobs.append({"kind":"death_scene","owner":death_effects})
 if BakedParticles.enabled(game):
  _jobs.append({"kind":"baked_particle_clips", "game":game})
 var endgame: Node = game.get("native_endgame")
 if _warming_android:
  # Compile immutable source curves while the loading screen already owns the
  # frame. In particular HeroExplode must be ready before the first result.
  for player in [game.native_combat, game.native_death, game.get("native_summon"), game.get("native_status"), endgame]:
   if not is_instance_valid(player) or player.assets == null:continue
   var clips: Array = player.assets.clips.values()
   for first in range(0, clips.size(), 8):
    _jobs.append({"kind":"animation_tracks", "sampler":player.assets._animation_tracks, "clips":clips.slice(first, first + 8)})
 if is_instance_valid(endgame) and is_instance_valid(endgame.screen) and bool(ProjectSettings.get_setting("render_quality/prepared_endgame_scenes", true)):
  for victory in [true, false]:
   _jobs.append({"kind":"endgame_screen", "owner":endgame.screen, "victory":victory})
 if _extended:
  for texture_key in death.portrait_by_card.values():
   if not death.texture_cache.has(texture_key):
    _jobs.append({"kind":"death_portrait","assets":death,"key":texture_key})
  if is_instance_valid(game.native_damage):
   _damage=game.native_damage
   var damage_roots:Array=[]
   for label in ["minion_damage_splat","hero_damage_splat"]:
    var key:String=str(_damage.assets.manifest.get("root_labels",{}).get(label,""))
    if key.is_empty():_warn("Missing damage preparation root: "+label);continue
    damage_roots.append(key)
   var selected:Dictionary=_collect(_damage.assets,damage_roots)
   _queue_scope(_damage.assets,damage_roots,"damage",false)
   var glyph_keys:Array=[]
   for key in _damage.assets.objects:
    var record:Dictionary=_damage.assets.objects[key]
    if record.get("class_name","")=="UberText" and selected.nodes.has(str(record.get("refs",{}).get(".m_GameObject",""))):glyph_keys.append(key)
   glyph_keys.sort()
   for key in glyph_keys:_jobs.append({"kind":"glyph","key":key,"spec":_damage.assets.objects[key].data})
   if is_instance_valid(game.get("spatial_scene")) and _damage.prepare_splats_enabled:
    for side in 2:
     _jobs.append({"kind":"hero_splat","side":side})
    _jobs.append({"kind":"damage_pipelines"})
  else:_warn("Extended preparation requires initialized damage assets.")
 if _summon_enabled:
  if _warming_android:preload("res://scripts/baked_summon_burst.gd").prepare()
  if is_instance_valid(game.native_summon):
   var summon=game.native_summon.assets
   var summon_roots:Array=[]
   for label in summon.manifest.get("root_labels",{}):
    if str(label).begins_with("hand_out_") or str(label).begins_with("play_in_") or str(label).begins_with("spawn_"):
     summon_roots.append(str(summon.manifest.root_labels[label]))
   var before:int=_jobs.size()
   _queue_scope(summon,summon_roots,"summon",false)
   if _extended and ColorDomain.enabled():
    _queue_summon_assets(game.native_summon,summon_roots)
    _queue_summon_actors(game)
    if game.native_summon.has_method("prepare_opponent_hand"):
     _jobs.append({"kind":"opponent_hand","owner":game.native_summon})
   summon_tasks=_jobs.size()-before
  else:_warn("Summon preparation requires initialized summon assets.")
 if preload("res://scripts/archer_prepared_scene_pool.gd").available() and game.native_combat.effect_player.has_method("get_prepared_pool"):
  for stage in range(4):_jobs.append({"kind":"prepared_scene","owner":game.native_combat.effect_player})
 if _extended and ColorDomain.enabled():
  _radiance=Transmission.new()
  _radiance.radiance_mode=true
  var effect_player: Node=game.native_combat.effect_player
  if effect_player.has_method("prepare_attack_scene"):
   for label in ATTACK_ROOTS:
    var root_key: String=combat.manifest.root_labels.get(label,"")
    if combat.objects.has(root_key):_jobs.append({"kind":"attack_scene","owner":effect_player,"key":root_key})
  _queue_spells(combat,game.native_combat.effect_player.routes)
  if game.native_combat.effect_player.routes.has("CS2_057/impact"):
   for key in SHADOW_IMPACT_MATERIALS:
    if not combat.objects.has(key):continue
    for copy in range(SHADOW_IMPACT_MATERIALS[key]):
     _jobs.append({"kind":"spell_material_instance","assets":combat,"key":key})
  _queue_spell_scenes(game.native_combat.effect_player)
  _queue_status_assets(game.get("native_status"))
  _queue_effect_world_materials(game,combat,death)
  if is_instance_valid(game.get("native_transmission")):
   for path in WORLD_MIRROR_SHADERS:
    _jobs.append({"kind":"world_shader","path":path})
   if game.get("startup_mode") == "normal":
    for path in OPENING_MIRROR_SHADERS:
     _jobs.append({"kind":"world_shader","path":path})
  for texture_key in COMBAT_PARTICLE_TEXTURES:
   if combat.objects.has(texture_key) and not combat.texture_cache.has(texture_key):
    _jobs.append({"kind":"combat_texture","assets":combat,"key":texture_key})
  _screen_effects=game.get("native_screen_effects")
  if is_instance_valid(_screen_effects) and death.objects.has(DEATH_FRAME_DEBRIS):
   _jobs.append({"kind":"screen_depth_shader","assets":death,"key":DEATH_FRAME_DEBRIS})
  if is_instance_valid(_screen_effects):
   for mesh_key in DEATH_DEBRIS_MESHES:
    if death.objects.has(mesh_key):_jobs.append({"kind":"death_mesh_layout","assets":death,"key":mesh_key})
  if SourceProjection.from_game(game)!=null:
   var spatial:Node=game.get("spatial_scene")
   if is_instance_valid(spatial):
    var history:Node=spatial.ensure_phone_history_renderer()
    for task in history.preparation_jobs():
     _jobs.append({"kind":"history_assets","owner":history,"task":task})
   for shader_path in History.SHADER_PATHS.values():
    _jobs.append({"kind":"world_shader","path":shader_path})
    if is_instance_valid(_screen_effects) and shader_path in HISTORY_DEPTH_SHADERS:
     _jobs.append({"kind":"screen_depth_shader","path":shader_path})
  var targeting:Node=game.get("native_targeting")
  if is_instance_valid(targeting):
   for step in range(targeting.preparation_step_count()):
    _jobs.append({"kind":"targeting","owner":targeting})
   _jobs.append({"kind":"targeting_shaders","owner":targeting})
  var highlight:Node=game.get("native_highlight")
  if is_instance_valid(highlight) and is_instance_valid(highlight.renderer):
   for step in highlight.renderer.pipeline_preparation_steps():
    _jobs.append({"kind":"highlight_pipeline","renderer":highlight.renderer})
   for side in [0,1]:
    _jobs.append({"kind":"hero_mask","owner":highlight,"side":side})
 total=_jobs.size();setup_usec=Time.get_ticks_usec()-_started_usec
 if total==0:_finish()

func _collect(assets,roots:Array)->Dictionary:
 var nodes:Dictionary={};var materials:Dictionary={};var pending:Array=roots.duplicate()
 while not pending.is_empty():
  var key:String=str(pending.pop_back())
  if nodes.has(key):continue
  var go:Dictionary=assets.objects.get(key,{})
  if go.is_empty():_warn("Missing effect preparation object: "+key);continue
  nodes[key]=true
  for component_key in go.get("refs",{}).values():
   var component:Dictionary=assets.objects.get(component_key,{})
   for target in component.get("refs",{}).values():
    if assets.objects.get(target,{}).get("type","")=="Material":materials[target]=true
   if component.get("type","")=="Transform":
    for field in component.get("refs",{}):
     if str(field).begins_with(".m_Children["):
      var child:Dictionary=assets.objects.get(component.refs[field],{})
      var child_go:String=str(child.get("refs",{}).get(".m_GameObject",""))
      if not child_go.is_empty():pending.append(child_go)
 return {"nodes":nodes,"materials":materials}

func _queue_scope(assets,roots:Array,scope:String,include_capture:bool)->void:
 var selected:Dictionary=_collect(assets,roots)
 var capture_keys:Dictionary={}
 if include_capture:
  # Match RenderTexture.setup ownership/source selection without instantiating it.
  for record in assets.objects.values():
   var kind:String=str(record.get("class_name",""))
   if kind not in ["RenderToTexture","OffScreenRenderFX"]:continue
   var owner:String=str(record.get("refs",{}).get(".m_GameObject",""))
   if not selected.nodes.has(owner):continue
   var field:String=".ObjectToRender" if kind=="OffScreenRenderFX" else ".m_ObjectToRender"
   var source:String=str(record.refs.get(field,owner))
   if not selected.nodes.has(source):continue
   var captured:Dictionary=_collect(assets,[source])
   capture_keys.merge(captured.materials)
 var keys:Array=selected.materials.keys();keys.sort()
 for key in keys:
  _jobs.append({"assets":assets,"key":key,"identity":scope+":"+str(key),"kind":"source","capture_needed":capture_keys.has(key),"scope":scope})
 var captures:Array=capture_keys.keys();captures.sort()
 for key in captures:
  for kind in ["color","alpha"]:
   _jobs.append({"assets":assets,"key":key,"identity":scope+":"+str(key),"kind":kind,"scope":scope})

func _queue_spells(assets,routes:Dictionary)->void:
 var roots:Array=[]
 for route in routes:
  if str(route).get_slice("/",0) in SPELLS_WITH_CAPTURE or route in SPELL_ASSET_ROUTES:
   var root_key:String=str(routes[route].root_key)
   if not roots.has(root_key):roots.append(root_key)
 if roots.is_empty():return
 var selected:=_collect(assets,roots)
 for key in _mesh_references(assets,selected.nodes,["MeshFilter","ParticleSystemRenderer"]):
  _jobs.append({"assets":assets,"key":key,"kind":"spell_mesh"})
  if key==FROSTBOLT_SHARD_MESH:_jobs.append({"assets":assets,"key":key,"kind":"spell_mesh_layout"})
 _queue_scope(assets,roots,"spell",true)
 for shader in RenderTexture.PASS_SHADERS:
  _jobs.append({"kind":"rendertexture_pass", "shader":shader})
 for shader in RenderTexture.PLANE_SHADERS.values():
  for reflected in [false,true]:
   _jobs.append({"kind":"rendertexture_plane","shader":shader,"assets":assets,"reflected":reflected})

func _queue_spell_scenes(owner:Node)->void:
 if not owner.has_method("prepare_spell_scene"):return
 for route in SPELL_SCENE_ROUTES:
  if not owner.routes.has(route):continue
  for copy in range(SPELL_SCENE_COPIES):
   _jobs.append({"kind":"spell_scene","owner":owner,"key":owner.routes[route].root_key})

func _queue_summon_actors(game:Node)->void:
 var owner:Node=game.native_summon
 if owner.has_method("prepare_hand_out"):
  for label in ["hand_out_small","hand_out_medium","hand_out_large"]:
   _jobs.append({"kind":"friendly_hand_out","owner":owner,"key":label})
  _jobs.append({"kind":"friendly_hand_highlight","owner":owner})
 var spatial:Node=game.get("spatial_scene")
 if not is_instance_valid(spatial) or not spatial.has_method("prepare_minion_actor"):return
 # Prepare one private actor per minion in the starting decks or hands.
 var keys:Dictionary={}
 for key in game.deck+game.enemy_deck+game.enemy_hand+game.flow.opening_hand:
  if game.definitions.get(key,{}).get("kind")=="minion":keys[key]=true
 for card in game.cards:
  if game.definitions.get(card.key,{}).get("kind")=="minion":keys[card.key]=true
 for key in keys:
  _jobs.append({"kind":"minion_actor","owner":spatial,"key":key})
  if _warming_android:_jobs.append({"kind":"played_hand","owner":owner,"key":key})

func _queue_summon_assets(owner:Node,roots:Array)->void:
 var bindings=owner.get("hand_bindings")
 if not bindings is Dictionary:return
 var assets=owner.assets
 var nodes:Dictionary=_collect(assets,roots).nodes
 var meshes:=_mesh_references(assets,nodes,["MeshFilter","ParticleSystem"])
 var textures:Dictionary={}
 for binding in bindings.values():
  var key:String=binding.get("texture_key","")
  if assets.objects.has(key):textures[key]=true
 var highlight:Dictionary=bindings.get("hand_highlight",{})
 var mask:String=highlight.get("ordinary_static_mask_candidate",{}).get("texture_key","")
 if assets.objects.has(mask):textures[mask]=true
 var highlight_mesh:String=highlight.get("mesh_key","")
 if assets.objects.has(highlight_mesh) and not meshes.has(highlight_mesh):meshes.append(highlight_mesh)
 for key in meshes:
  if not assets.mesh_cache.has(key):_jobs.append({"kind":"summon_mesh","assets":assets,"key":key})
 if _warming_android:
  for key in nodes:
   var system:Dictionary=assets.component(key,"ParticleSystem")
   var shape:Dictionary=system.get("data",{}).get("ShapeModule",{})
   var mesh_key:String=system.get("refs",{}).get(".ShapeModule.m_Mesh","")
   if int(shape.get("type",-1))==6 and not mesh_key.is_empty():
    var index:int=int(shape.m_MeshMaterialIndex) if shape.get("m_UseMeshMaterialIndex",false) else -1
    _jobs.append({"kind":"summon_shape","assets":assets,"key":mesh_key,"index":index})
 for key in textures:
  if not assets.texture_cache.has(key):_jobs.append({"kind":"summon_texture","assets":assets,"key":key})

func _mesh_references(assets,nodes:Dictionary,components:Array)->Array:
 var meshes:Dictionary={}
 for key in nodes:
  for component in components:
   var record:Dictionary=assets.component(key,component)
   for key_ref in record.get("refs",{}).values():
    if assets.objects.get(key_ref,{}).get("files",{}).has("mesh"):meshes[key_ref]=true
 var keys:=meshes.keys()
 keys.sort()
 return keys

func _queue_status_assets(status:Node)->void:
 if not is_instance_valid(status):return
 var assets=status.assets
 var roots:Array=[]
 for route in STATUS_ROUTES:
  if status.routes.has(route):roots.append(status.routes[route].root_key)
 var selected:=_collect(assets,roots)
 # Queue the assets shared by later status actors. The effects still create
 # their own nodes and animated materials when the source FSM starts.
 for key in _mesh_references(assets,selected.nodes,["MeshFilter","ParticleSystemRenderer","ParticleSystem"]):
  if not assets.mesh_cache.has(key):_jobs.append({"kind":"status_mesh","assets":assets,"key":key})
 var textures:Dictionary={}
 for material in selected.materials:
  var record:Dictionary=assets.objects[material]
  for key in record.get("refs",{}).values():
   if assets.objects.get(key,{}).get("files",{}).has("png") and not assets.texture_cache.has(key):textures[key]=true
 var keys:=textures.keys()
 keys.sort()
 for key in keys:_jobs.append({"kind":"status_texture","assets":assets,"key":key})

func _queue_effect_world_materials(game:Node, combat, death)->void:
 for key in AREA_WORLD_MATERIALS:
  if combat.objects.has(key):_jobs.append({"kind":"world_material","assets":combat,"key":key})
 var status: Node=game.get("native_status")
 if is_instance_valid(status) and status.assets.objects.has(FROZEN_WORLD_MATERIAL):
  _jobs.append({"kind":"world_material","assets":status.assets,"key":FROZEN_WORLD_MATERIAL})
 for key in DEATH_WORLD_MATERIALS:
  if death.objects.has(key):_jobs.append({"kind":"world_material","assets":death,"key":key})
 if death.objects.has(DEATH_PORTRAIT_MATERIAL):
  _jobs.append({"kind":"world_material","assets":death,"key":DEATH_PORTRAIT_MATERIAL,"portrait":true})

func _prepare_world_shader(shader: Shader)->void:
 if shader==null:return
 _transmission.prepare_shader_variant(shader)
 _radiance.prepare_shader_variant(shader)
 prepared_world_shaders+=1

func advance()->bool:
 if done:return true
 var started:int=Time.get_ticks_usec()
 var job:Dictionary=_jobs[cursor]
 var job_finished := true
 if job.kind=="prepared_scene":
  job.owner.get_prepared_pool().prepare_step()
 elif job.kind=="animation_tracks":
  for clip in job.clips:job.sampler.data_for(clip)
 elif job.kind=="spell_scene":
  if job.owner.prepare_spell_scene(job.key):prepared_spell_scenes+=1
 elif job.kind=="attack_scene":
  if job.owner.prepare_attack_scene(job.key):prepared_attack_scenes+=1
 elif job.kind=="targeting":
  if job.owner.prepare_visual_step():prepared_targeting_steps+=1
 elif job.kind=="targeting_shaders":
  for shader in job.owner.prepared_shaders():
   _jobs.append({"kind":"world_shader","shader":shader})
  total=_jobs.size()
 elif job.kind=="world_shader":
  var shader: Shader=job.get("shader")
  if shader==null:shader=load(job.path)
  _prepare_world_shader(shader)
 elif job.kind=="screen_depth_shader":
  var shader: Shader
  if job.has("path"):
   shader=load(job.path)
  else:
   var source: ShaderMaterial=job.assets.material(job.key) as ShaderMaterial
   if source!=null:shader=source.shader
  if is_instance_valid(_screen_effects) and _screen_effects.prepare_depth_shader(shader):
   prepared_screen_depth_shaders+=1
 elif job.kind=="world_material":
  var material: Material=job.assets.material(job.key)
  if material is ShaderMaterial and material.shader!=null:
   _prepare_world_shader(material.shader)
   if job.get("portrait",false):
    for shader in job.assets.portrait_sampler_shaders(material):
     _jobs.append({"kind":"world_shader","shader":shader})
    total=_jobs.size()
 elif job.kind=="spell_mesh":
  if job.assets.geometry(job.key)!=null:prepared_spell_meshes+=1
  else:_warn("Spell mesh preparation returned null: "+str(job.key))
 elif job.kind=="spell_mesh_layout":
  if Particles.prepare_mesh_particle_layout(job.assets.geometry(job.key))!=null:prepared_spell_mesh_layouts+=1
 elif job.kind=="spell_material_instance":
  if job.assets.prepare_material_instance(job.key):prepared_spell_materials+=1
  else:_warn("Spell material preparation returned null: "+str(job.key))
 elif job.kind=="summon_shape":
  var mesh:ArrayMesh=job.assets.geometry(job.key)
  if mesh!=null:preload("res://scripts/native_summon_particles.gd").prepare_shape_surface(mesh,job.index)
 elif job.kind=="summon_mesh":
  if job.assets.geometry(job.key)!=null:prepared_summon_meshes+=1
 elif job.kind=="summon_texture":
  if job.assets.load_texture(job.key)!=null:prepared_summon_textures+=1
 elif job.kind=="opponent_hand":
  if job.owner.prepare_opponent_hand():prepared_opponent_hand+=1
 elif job.kind=="friendly_hand_out":
  if job.owner.prepare_hand_out(job.key):prepared_hand_out+=1
 elif job.kind=="friendly_hand_highlight":
  if job.owner.prepare_hand_highlight():prepared_hand_highlight+=1
 elif job.kind=="played_hand":
  job.owner.prepare_played_hand(job.key)
 elif job.kind=="minion_actor":
  if job.owner.prepare_minion_actor(job.key):prepared_minion_actors+=1
 elif job.kind=="status_mesh":
  if job.assets.geometry(job.key)!=null:prepared_status_meshes+=1
 elif job.kind=="status_texture":
  if job.assets.load_texture(job.key)!=null:prepared_status_textures+=1
 elif job.kind=="death_mesh_layout":
  if Particles.prepare_mesh_particle_layout(job.assets.geometry(job.key))!=null:prepared_debris_layouts+=1
 elif job.kind=="death_portrait":
  if job.assets.load_texture(job.key)!=null:prepared_death_portraits+=1
 elif job.kind=="death_gpu_dust":
  job.owner.prepare_gpu_dust()
 elif job.kind=="death_scene":
  job.owner.prepare_death_scene()
 elif job.kind=="hero_splat":
  _damage.prepare_hero_splat(job.side)
 elif job.kind=="damage_pipelines":
  _damage.prepare_splat_pipelines()
 elif job.kind=="baked_particle_clips":
  BakedParticles.prepare(job.game)
 elif job.kind=="endgame_screen":
  job_finished = job.owner.prepare_screen_step(job.victory)
 elif job.kind=="combat_texture":
  job.assets.load_texture(job.key)
 elif job.kind=="history_assets":
  if job.owner.prepare_job(job.task):prepared_history_assets+=1
 elif job.kind=="highlight_pipeline":
  if job.renderer.prepare_pipeline():prepared_highlight_pipelines+=1
 elif job.kind=="hero_mask":
  if job.owner.prepare_hero_mask(job.side):prepared_hero_masks+=1
 elif job.kind=="rendertexture_pass":
  job.shader.get_rid()
 elif job.kind=="rendertexture_plane":
  var plane:=RenderTexture.prepare_plane_shader(job.shader,job.assets.prepared_capture_shaders,job.reflected)
  _transmission.prepare_shader_variant(plane)
  _radiance.prepare_shader_variant(plane)
 elif job.kind=="glyph":
  if _damage.glyph_bundle.is_empty():_warn("Missing damage glyph bundle: "+str(job.key))
  else:
   var material:Material=_damage._make_text_material(job.spec)
   if material==null:_warn("Damage glyph material returned null: "+str(job.key))
   else:
    prepared_glyphs+=1
    _prepare_transmission(material)
    _damage.prepare_text_meshes(job.spec)
 elif job.kind=="source":
  var material:Material=job.assets.material(job.key)
  if material==null:_warn("Effect material preparation returned null: "+str(job.key))
  else:
   prepared_sources+=1
   if _warming_android and material is ShaderMaterial:
    _warm_materials[material.shader]=material
    if job.scope=="summon" and material.shader.resource_path.get_file() in ["native_summon_scroll.gdshader","native_summon_dust.gdshader"]:
     var bursts=preload("res://scripts/baked_summon_burst.gd")
     var shader=bursts.shader_for(material.shader)
     if shader!=null and not bursts.clips.is_empty() and not _warm_materials.has(shader):
      var warm=material.duplicate();warm.shader=shader
      # The warmup triangle samples particle zero, including its four trajectory texels.
      warm.set_shader_parameter("burst_data",bursts.clips.values()[0][0].texture)
      _warm_materials[shader]=warm
   if _extended or (_summon_enabled and job.get("scope","")=="summon"):
    if job.get("scope","")=="damage":_damage._compensate_reflected_culling(material)
    _prepare_transmission(material)
   if job.scope=="spell":_radiance.transmission_material(material)
   if job.capture_needed:_capture_sources[job.identity]=material
 else:
  var source:Material=_capture_sources.get(job.identity)
  var capture:Material=null
  if source is ShaderMaterial:
   capture=_capture_factory.color_material(source) if job.kind=="color" else _capture_factory.alpha_material(source)
  if capture==null:
   # A missing optional translated capture formula is a bounded skip, not a hang.
   skipped_captures.append({"key":job.key,"kind":job.kind,"reason":"No compatible capture formula/pass"})
  else:
   prepared_captures+=1
   if _warming_android and capture is ShaderMaterial:_warm_materials[capture.shader]=capture
   if job.scope=="spell" and capture is ShaderMaterial:
    RenderTexture.prepare_capture_shaders(capture.shader, job.assets.prepared_capture_shaders)
 if job_finished:cursor+=1
 var elapsed:int=Time.get_ticks_usec()-started
 item_cpu_usec+=elapsed;max_item_usec=maxi(max_item_usec,elapsed)
 if cursor>=total:_finish()
 return done

func prepare_match_pipelines(game:Node)->bool:
 if not _warming_android or _warm_materials.is_empty():return true
 if is_instance_valid(_warm_preview):
  if not _preview_drawn:return false
  _warm_preview.queue_free();_warm_preview=null;_warm_materials.clear()
  return true
 var camera:Camera3D=game.spatial_view.get_camera_3d()
 if camera==null:return false
 # Exercise the actual transparent particle vertex format and match framebuffer.
 # A shader RID alone does not compile a Vulkan draw pipeline.
 var arrays:Array=[];arrays.resize(Mesh.ARRAY_MAX)
 arrays[Mesh.ARRAY_VERTEX]=PackedVector3Array([Vector3(-.01,-.01,0),Vector3(.01,-.01,0),Vector3(0,.01,0)])
 arrays[Mesh.ARRAY_NORMAL]=PackedVector3Array([Vector3.BACK,Vector3.BACK,Vector3.BACK])
 arrays[Mesh.ARRAY_COLOR]=PackedColorArray([Color.WHITE,Color.WHITE,Color.WHITE])
 arrays[Mesh.ARRAY_TEX_UV]=PackedVector2Array([Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN])
 arrays[Mesh.ARRAY_INDEX]=PackedInt32Array([0,1,2])
 var mesh:=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
 _warm_preview=Node3D.new()
 game.spatial_scene.add_child(_warm_preview)
 _warm_preview.global_transform=camera.global_transform.translated_local(Vector3(0,0,-camera.near-1))
 for material in _warm_materials.values():
  var instance:=MeshInstance3D.new();instance.mesh=mesh;instance.material_override=material
  instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
  _warm_preview.add_child(instance)
 for pair in preload("res://scripts/firework_trail_renderer.gd").warm_draws.values():
  var material: ShaderMaterial = pair[0].get_ref()
  if material == null:continue
  var instance := MeshInstance3D.new()
  instance.mesh = pair[1]
  instance.material_override = material
  instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
  _warm_preview.add_child(instance)
 RenderingServer.frame_post_draw.connect(func():_preview_drawn=true,CONNECT_ONE_SHOT)
 return false

func _prepare_transmission(material:Material)->void:
 # Every source has its final shader before its single transmission call.
 var started:int=Time.get_ticks_usec()
 var variant:Material=_transmission.transmission_material(material)
 if variant==null:_warn("Transmission preparation returned null.")
 else:prepared_transmissions+=1
 transmission_cpu_usec+=Time.get_ticks_usec()-started

func _warn(message:String)->void:
 error=message
 if not warnings.has(message):
  warnings.append(message)
  push_warning(message)

func dispose()->void:
 if is_instance_valid(_warm_preview):_warm_preview.queue_free()
 _warm_materials.clear()
 # May be called on loading failure or scene exit before the queue completes.
 if done:return
 _finish()

func _finish()->void:
 done=true;_finished_usec=Time.get_ticks_usec()
 _capture_factory.clear();_capture_sources.clear();_jobs.clear()
 if is_instance_valid(_transmission):
  # This node never entered the tree: explicitly disconnect its observers.
  _transmission._exit_tree()
  _transmission.free()
 if is_instance_valid(_radiance):
  _radiance._exit_tree()
  _radiance.free()
 _transmission=null;_radiance=null;_damage=null;_screen_effects=null

func progress()->int:
 return cursor

func audit()->Dictionary:
 return {"enabled":enabled,"extended":_extended,"summon_enabled":_summon_enabled,"summon_tasks":summon_tasks,"prepared_glyphs":prepared_glyphs,"prepared_transmissions":prepared_transmissions,"prepared_spell_meshes":prepared_spell_meshes,"prepared_spell_mesh_layouts":prepared_spell_mesh_layouts,"prepared_spell_materials":prepared_spell_materials,"prepared_spell_scenes":prepared_spell_scenes,"prepared_attack_scenes":prepared_attack_scenes,"prepared_summon_meshes":prepared_summon_meshes,"prepared_summon_textures":prepared_summon_textures,"prepared_opponent_hand":prepared_opponent_hand,"prepared_minion_actors":prepared_minion_actors,"prepared_hand_out":prepared_hand_out,"prepared_hand_highlight":prepared_hand_highlight,"prepared_targeting_steps":prepared_targeting_steps,"prepared_world_shaders":prepared_world_shaders,"prepared_screen_depth_shaders":prepared_screen_depth_shaders,"prepared_debris_layouts":prepared_debris_layouts,"prepared_death_portraits":prepared_death_portraits,"prepared_history_assets":prepared_history_assets,"prepared_highlight_pipelines":prepared_highlight_pipelines,"prepared_hero_masks":prepared_hero_masks,"prepared_status_meshes":prepared_status_meshes,"prepared_status_textures":prepared_status_textures,"transmission_cpu_usec":transmission_cpu_usec,"done":done,"error":error,"warnings":warnings.duplicate(),"completed":cursor,"total":total,"prepared_sources":prepared_sources,"prepared_captures":prepared_captures,"skipped_captures":skipped_captures.duplicate(true),"setup_usec":setup_usec,"item_cpu_usec":item_cpu_usec,"max_item_usec":max_item_usec,"wall_usec":(_finished_usec if done else Time.get_ticks_usec())-_started_usec}
