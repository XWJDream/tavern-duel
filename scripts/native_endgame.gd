extends Node
## Source end-game presentation only. Historical rule results and RNG stay owned
## by the existing game. Source Time.timeScale is a local presentation clock.
const BASE="res://assets/original_endgame_v33/"
const CardArt = preload("res://assets/card_art/collection.tres")
var game: Node
var assets
var effects: Node
var audio: Node
var screen: Node
var match_generation:=1
var frame_id:=0
var clock_seconds:=0.0
var scaled_seconds:=0.0
var source_time_scale:=1.0
var saved_time_scale:=1.0
var camera_offset:=Vector2.ZERO
var state: String="idle"
var result: Dictionary={}
var history: Array=[]
var request_count:=0
var activation_count:=0
var source_roots: Array=[]
var source_ready:=false
var hero_body_visible: Array=[true,true]
var hero_details_visible: Array=[true,true]
var finished_heroes: Dictionary={}
var pending_screen:=false
var blockers: Array=[]
var seen_hero_deaths: Dictionary={}
var pending_hero_voice: Dictionary={}
var death_voice_history: Array=[]
const HERO_DEATH_ROUTES := ["endgame_win/root", "endgame_lose/root", "endgame_draw_opponent/root"]
var _hero_preparation_index := 0
var _refill_index := HERO_DEATH_ROUTES.size()
var _refilling := false
var _next_refill_us := 0
var _audio_to_prepare: Array = []
var _portraits_to_prepare: Array[String] = []
var _initial_preparation_pending := false

func setup(owner_game: Node):
 game=owner_game
 if not FileAccess.file_exists(BASE+"manifest.json") or not FileAccess.file_exists("res://references/endgame_v33/runtime_routes.json"):
  blockers.append("Original end-game source manifest/routes unavailable");return
 assets=load("res://scripts/native_endgame_assets.gd").new();assets.setup(game.native_card_renderer)
 var routes: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://references/endgame_v33/runtime_routes.json")).routes
 source_ready=HERO_DEATH_ROUTES.all(func(id):return routes.has(id) and assets.objects.has(str(routes[id].root_key)))
 _initial_preparation_pending = source_ready and not game.headless
 effects=load("res://scripts/native_endgame_effects.gd").new();add_child(effects);effects.setup_endgame(game,assets,self,routes)
 if not game.headless:
  for card_id in ["HERO_07", "HERO_08"]:
   if CardArt.texture(card_id) != null:continue
   var key := _source_portrait_key(card_id)
   if not key.is_empty():
    assets.prefetch_texture(key)
    _portraits_to_prepare.append(key)
 audio=load("res://scripts/native_endgame_audio.gd").new();add_child(audio);audio.setup(game)
 _audio_to_prepare = audio.manifest.get("clips", {}).keys()
 # Screen module is independently restored; the hero sample can run before it.
 if FileAccess.file_exists("res://references/endgame_v33/screen_ready.json") and ResourceLoader.exists("res://scripts/native_endgame_screen.gd"):
  screen=load("res://scripts/native_endgame_screen.gd").new();add_child(screen);screen.setup(game,assets)
  screen.prefetch_textures()
  screen.source_event.connect(_on_screen_source_event);screen.closed.connect(_on_screen_closed)
 else:blockers.append("Original result screen module pending; hero source effects available")

func advance_preparation() -> bool:
 if game.headless or not source_ready:return true
 if not _portraits_to_prepare.is_empty():
  if assets.texture_ready(_portraits_to_prepare.back()):
   assets.load_texture(_portraits_to_prepare.pop_back())
  return false
 if _hero_preparation_index < HERO_DEATH_ROUTES.size():
  if effects.prepare_hero_step(HERO_DEATH_ROUTES[_hero_preparation_index]):
   _hero_preparation_index += 1
  return false
 if not _audio_to_prepare.is_empty():
  audio.prepare_stream(_audio_to_prepare.pop_back())
 _initial_preparation_pending = not (_audio_to_prepare.is_empty() and assets.collect_prefetched_textures())
 return not _initial_preparation_pending

func prepare_next_match() -> void:
 if game.headless or not source_ready:return
 _refill_index=0
 _refilling=true

func request(snapshot: Dictionary) -> bool:
 request_count+=1
 if state!="idle":
  history.append({"event":"duplicate_terminal_request_ignored","generation":match_generation,"at":clock_seconds});return false
 result=snapshot.duplicate(true);activation_count+=1
 state="waiting_source" if not source_ready else "heroes"
 history.append({"event":"terminal_result_accepted","generation":match_generation,"at":clock_seconds,"outcome":result.outcome,"dead_sides":result.dead_sides.duplicate()})
 if _initial_preparation_pending:
  state="preparing"
 elif source_ready:
  _activate_heroes()
 return true

func _activate_heroes():
 saved_time_scale=source_time_scale
 var hero_ids: Dictionary={0:result.hero_cards[0],1:result.hero_cards[1]}
 audio.begin("endgame:"+str(match_generation),str(result.outcome),result.dead_sides,hero_ids)
 if not pending_hero_voice.is_empty():
  audio.trigger("hero_death",pending_hero_voice)
  history.append({"event":"hero_activation_stage","stage":"selected_character_vo_dispatched","order":history.size(),"side":pending_hero_voice.side,"generation":match_generation,"frame":frame_id,"at":clock_seconds,"timing_scope":"local dispatch call returned; not audible onset or original server packet time"})
  death_voice_history.append({"event":"selected_hero_voice_dispatched","side":pending_hero_voice.side,"card_id":pending_hero_voice.card_id,"gate":"offline terminal presentation handoff after atomic replay","wall_time":clock_seconds})
  pending_hero_voice={}
 # This voice is CardDef.DeathEffect, not the hero body spell's own sound.
 # DeathSpellController dispatches selected character VO before the ZONE
 # handoff; Check_HeroToGraveyard dispatches keyword Death immediately.
 # BlowUpHero's separate PLAYSTATE path also retires keywords before body.
 # Their original packet spacing is unavailable in this atomic local handoff.
 if is_instance_valid(game.native_status):
  for side in result.dead_sides:
   game.native_status.hero_graveyard_handoff(int(side))
   history.append({"event":"hero_activation_stage","stage":"keyword_death_handoff_dispatched","order":history.size(),"side":int(side),"generation":match_generation,"frame":frame_id,"at":clock_seconds,"timing_scope":"local dispatch call returned; not original server packet time"})
 var dispatch: Array=[]
 match str(result.outcome):
  "win":dispatch=[{"side":1,"kind":"win","spell_type":37}]
  "lose":dispatch=[{"side":0,"kind":"lose","spell_type":38}]
  "tie":dispatch=[{"side":1,"kind":"draw_opponent","spell_type":39},{"side":0,"kind":"lose","spell_type":38}]
 for item in dispatch:
  var side: int=item.side;finished_heroes[side]=false
  var route: String="endgame_"+str(item.kind)+"/root"
  var anchor: Vector2=game.PLAYER_HERO if side==0 else game.ENEMY_HERO
  var effect: Dictionary=effects._spawn_route(route,anchor,"Action",match_generation,{"key":item.kind,"side":side,"source":anchor,"target":{"type":"hero","side":side,"pos":anchor}})
  history.append({"event":"hero_activation_stage","stage":"hero_body_dispatched","order":history.size(),"side":side,"generation":match_generation,"frame":frame_id,"at":clock_seconds,"timing_scope":"local dispatch call returned; not original server packet time"})
  source_roots.append({"side":side,"spell_type":item.spell_type,"route":route,"root":effect.get("root_key",""),"serial":effect.get("serial",-1)})

func choose_death_voice(wave: Array,combat_pair: Array) -> int:
 # This is an audio-only copy of the local simultaneous death wave. The original
 # server PowerHistory task ordering is unavailable; no rule list is modified.
 var candidates: Array=wave.duplicate()
 var new_heroes: Array=[]
 for side in range(2):
  if game.health[side]>0 or seen_hero_deaths.has(side):continue
  seen_hero_deaths[side]=true;new_heroes.append(side)
  candidates.append({"unit":{"id":-1000-side,"key":"HERO_07" if game.hero_classes[side]=="WARLOCK" else "HERO_08","side":side},"hero":true})
 var selected: int=get_node("/root/SoundManager").original_audio.choose_death_index(candidates,combat_pair)
 var selected_id: int=-1
 if selected>=0:
  var chosen: Dictionary=candidates[selected];selected_id=int(chosen.unit.id)
  if chosen.get("hero",false):pending_hero_voice={"side":chosen.unit.side,"card_id":chosen.unit.key}
 if not new_heroes.is_empty():
  death_voice_history.append({"event":"death_wave_selection","hero_sides":new_heroes,"candidate_ids":candidates.map(func(c):return c.unit.id),"selected_id":selected_id,"selected_hero":selected>=0 and candidates[selected].get("hero",false),"source":"Shared original DeathSpellController selector; local audio-only wave adapter"})
 return selected_id

func observe_unprocessed_hero_death():
 for side in range(2):
  if game.health[side]<=0 and not seen_hero_deaths.has(side):
   choose_death_voice([],[]);return

func visual_time_scale() -> float:return source_time_scale

func advance(delta: float):
 frame_id+=1
 if state=="preparing":
  if advance_preparation():
   state="heroes"
   _activate_heroes()
  return
 # On rematch the first draw starts on the same frame the opening hand seats.
 # Wait for the first turn entrance before preparing.
 if (_initial_preparation_pending or _refilling) and state=="idle" and not game.busy \
   and not game.game_over and game.flow.phase=="playing" \
   and not (game.flow.mode=="normal" and game.turn==1 and game.banner_time>0.0):
  var now:=Time.get_ticks_usec()
  if now>=_next_refill_us:
   _next_refill_us=now+125000
   if _initial_preparation_pending:
    if game.drag_index<0 and not game.mouse_down:
     advance_preparation()
   elif _refill_index<HERO_DEATH_ROUTES.size():
    if effects.prepare_hero_step(HERO_DEATH_ROUTES[_refill_index]):_refill_index+=1
   else:
    _refilling=is_instance_valid(screen) and not screen.refill_screen_step()
 var wall: float=maxf(delta,0.0);clock_seconds+=wall
 var scaled: float=wall*source_time_scale;scaled_seconds+=scaled
 if is_instance_valid(effects):
  effects.advance(scaled);camera_offset=effects.camera_offset
  # GameEntity.HideOtherElements starts after ActivateSpellForDestroyedHero,
  # and waits .5 scaled seconds. It hides details, never the portrait root.
  for effect in effects.effects:
   var side: int=int(effect.context.side)
   if hero_details_visible[side] and float(effect.age)>=.5:
    hero_details_visible[side]=false
    history.append({"event":"hero_details_hidden","side":side,"source_scaled_age":effect.age,"wall_time":clock_seconds,"source":"GameEntity.HideOtherElements06005568 WaitForSeconds(.5)"})
 if pending_screen:
  pending_screen=false;_show_result()
 if is_instance_valid(screen):screen.advance(scaled)

func sync():
 if is_instance_valid(effects):effects.sync_projection()
 if is_instance_valid(screen):screen.sync()

func set_source_time_scale(effect: Dictionary,value: float):
 source_time_scale=value
 effect.last_time_scale=value

func set_hero_body_visible(side: int,visible: bool,moment: float):
 hero_body_visible[side]=visible
 history.append({"event":"hero_root_visibility","side":side,"visible":visible,"source_scaled_age":moment,"wall_time":clock_seconds})

func _source_portrait_key(card_id: String) -> String:
 var label := "guldan_portrait" if card_id == "HERO_07" else "jaina_portrait"
 return assets.manifest.root_labels.get(label, "")

func actor_portrait_texture(card_id: String) -> Texture2D:
 var selected: Texture2D = CardArt.texture(card_id)
 return selected if selected != null else assets.load_texture(_source_portrait_key(card_id))

func prepare_hidden_actor_portrait(effect: Dictionary, root_key: String, renderers_per_step: int) -> bool:
 var texture := actor_portrait_texture(str(result.hero_cards[effect.context.side]))
 var prepared: Dictionary = effect.get("prepared_portrait_shaders", {})
 var keys: Array = effects._descendants(root_key)
 var cursor: int = effect.get("hidden_portrait_cursor", 0)
 var bound := 0
 var shader_changed := false
 while cursor < keys.size() and bound < renderers_per_step:
  var key: String = keys[cursor]
  cursor += 1
  var renderer: MeshInstance3D = effect.state.renderers.get(key)
  var node: Node3D = effect.state.nodes.get(key)
  if not is_instance_valid(renderer) or renderer.visible or not is_instance_valid(node) or not node.is_visible_in_tree():continue
  var has_portrait := false
  for material in effect.state.materials.get(key, []):
   if not assets.is_portrait_material(material):continue
   var previous_shader: Shader = material.shader
   _bind_actor_portrait(material, texture)
   shader_changed = shader_changed or material.shader != previous_shader
   prepared[material.get_instance_id()] = material.shader
   has_portrait = true
   if is_instance_valid(game.native_transmission):
    game.native_transmission.prepare_surface_material(material, true)
  if has_portrait:bound += 1
 if shader_changed:
  preload("res://scripts/native_combat_material_frame.gd").invalidate(effect.state)
 effect.prepared_portrait_shaders = prepared
 if cursor == keys.size():
  effect.erase("hidden_portrait_cursor")
  return true
 effect.hidden_portrait_cursor = cursor
 return false

func _bind_actor_portrait(material: ShaderMaterial, texture: Texture2D) -> void:
 material.set_shader_parameter("_MainTex", texture)
 assets.endgame_textures.bind_source_sampler(material, "_MainTex", texture, assets)

func assign_actor_portrait(effect: Dictionary,root_key: String,moment: float):
 var side: int=effect.context.side
 var card_id: String = str(result.hero_cards[side])
 var texture := actor_portrait_texture(card_id)
 var count:=0
 var prepared: Dictionary = effect.get("prepared_portrait_shaders", {})
 if not game.headless:
  for key in effects._descendants(root_key):
   var node: Node3D=effect.state.nodes.get(key)
   if not is_instance_valid(node) or not node.is_visible_in_tree():continue
   for material in effect.state.materials.get(key,[]):
    if assets.is_portrait_material(material):
     if prepared.get(material.get_instance_id()) != material.shader or material.get_shader_parameter("_MainTex") != texture:
      var previous_shader: Shader = material.shader
      _bind_actor_portrait(material, texture)
      if material.shader != previous_shader:
       preload("res://scripts/native_combat_material_frame.gd").invalidate(effect.state)
     count+=1
 effect.erase("prepared_portrait_shaders")
 effect.erase("hidden_portrait_root")
 effect.erase("hidden_portrait_cursor")
 history.append({"event":"source_assign_portrait","side":side,"texture":card_id,"materials":count,"source_scaled_age":moment})

func on_source_audio_action(effect: Dictionary,action: Dictionary,_moment: float):
 if str(action.class_name)!="AudioPlaythroughAction":return
 var kind: String=str(effect.context.key)
 if kind=="draw_opponent":kind="draw"
 var phase: String=str(effect.get("current_state","")).replace("State ","state")
 audio.trigger(kind+"_"+phase,{"side":effect.context.side})

func on_source_callback(effect: Dictionary,callback: Dictionary,moment: float):
 if str(callback.event)!="OnSpellFinished" or str(effect.source_event)!="Action":return
 finished_heroes[int(effect.context.side)]=true
 history.append({"event":"hero_spell_finished","side":effect.context.side,"route":effect.route_id,"source_scaled_age":moment,"wall_time":clock_seconds})
 pending_screen=not finished_heroes.is_empty() and finished_heroes.values().all(func(done):return done)

func _show_result():
 # GameEntity.ShowEndGameScreenAfterEffects restores the saved Mgr scale before
 # EndGameScreen.Show. It does not destroy the hero spell or its particle tails.
 source_time_scale=saved_time_scale
 if is_instance_valid(screen):
  # Game._process syncs after both the screen animation and the board camera advance.
  state="result";screen.show(result, false)
 else:state="waiting_screen"
 history.append({"event":"all_hero_spells_finished","wall_time":clock_seconds,"scaled_time":scaled_seconds,"restored_scale":source_time_scale})

func _on_screen_source_event(event: String):
 if not is_instance_valid(audio):return
 if event=="Action":audio.screen_show()
 elif event=="Death":audio.screen_close()

func request_continue() -> bool:
 if state!="result" or not is_instance_valid(screen) or not screen.can_close():return false
 if not screen.close():return false
 state="closing"
 history.append({"event":"source_screen_close_requested","wall_time":clock_seconds})
 return true

func _on_screen_closed():
 if state=="closing":call_deferred("_restart_after_close",match_generation)

func _restart_after_close(generation: int):
 if generation==match_generation and state=="closing":game.restart_match()

func clear(restore_bgm: bool=true):
 if is_instance_valid(effects):effects.cancel_all()
 if is_instance_valid(screen):screen.clear()
 if is_instance_valid(audio):audio.clear(restore_bgm)
 match_generation+=1;frame_id=0;clock_seconds=0.0;scaled_seconds=0.0
 state="idle";result.clear();request_count=0;activation_count=0;source_roots.clear();history.clear()
 source_time_scale=1.0;saved_time_scale=1.0;camera_offset=Vector2.ZERO
 hero_body_visible=[true,true];hero_details_visible=[true,true];finished_heroes.clear();pending_screen=false
 seen_hero_deaths.clear();pending_hero_voice={};death_voice_history.clear()

func get_audit() -> Dictionary:
 return {"match_generation":match_generation,"state":state,"outcome":result.get("outcome",""),"winner_side":result.get("winner_side",-1),"dead_sides":result.get("dead_sides",[]).duplicate(),"result":result.duplicate(true),"requests":request_count,"activations":activation_count,"source_ready":source_ready,"source_roots":source_roots.duplicate(true),"history":history.duplicate(true),"death_voice_history":death_voice_history.duplicate(true),"blockers":blockers.duplicate(),"wall_time":clock_seconds,"scaled_time":scaled_seconds,"time_scale":source_time_scale,"hero_body_visible":hero_body_visible.duplicate(),"hero_details_visible":hero_details_visible.duplicate(),"effects":effects.get_audit() if is_instance_valid(effects) else {},"audio":audio.get_audit() if is_instance_valid(audio) else {},"screen":screen.get_audit() if is_instance_valid(screen) else {},"compatibility":["Original local geometry under existing fixed board/camera registration","TimeScale is applied to migrated presentation, never to historical rule resolution","Simultaneous tie scripts use deterministic enemy-before-friendly order; native Unity same-priority Update order is not recoverable from CIL","No account XP, rewards, pets, or premium hero overrides are invented","Hero VO uses one shared local death-wave selection then the terminal presentation handoff; original server task ordering and its timing relative to PLAYSTATE are not available"]}
