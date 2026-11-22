extends SceneTree
## Real production rendering capture only; this is not a performance benchmark.
## User args: phone|desktop ABSOLUTE_OUTPUT_DIRECTORY [case[,case...]] [WIDTHxHEIGHT]
## Cases also cover opening/mulligan/coin, status/highlight, turn banner and overlaps.
## See ci/mobile-visual-restoration.md for the mandatory guarded launcher.
## Each case resets the practice match, settles 180 fixed 1/60 game frames, then
## invokes production action APIs. Run individual cases to bound cold GPU time.
## The caller must supply the protected embedded display/monitor invocation.
## No renderer is selected here. The command-line or project renderer applies.

const CASES := ["idle", "summon", "attack", "archer", "fireball", "frostbolt", "endgame", "opening", "status", "turn_banner", "overlap", "flamestrike", "arcane_explosion", "hero_power", "corruption", "board_ui", "card_ui", "banner_ui", "button_ui"]
const SETTLE_FRAMES := 180
var game
var view: SubViewport
var phone := false
var output_dir := ""
var failed := false
var report: Dictionary = {}
var current_case := ""
var action_engine_frame := 0
var action_game_time := 0.0
var sampled_frames: Array = []
var sample_offset := 0
var capture_size := Vector2i(1440,810)
var logical_size := Vector2i(1600,900)
var inspected_card := ""
var capture_render_passes := OS.get_environment("TAVERN_VISUAL_CAPTURE_PASSES") == "1"

func _initialize() -> void:
 call_deferred("run")

func check(ok: bool, message: String) -> bool:
 if ok:
  return true
 failed = true
 report.get_or_add("errors", []).append(current_case + ": " + message)
 push_error("VISUAL_SUITE_FAIL " + current_case + ": " + message)
 return false

func run() -> void:
 if DisplayServer.get_name() != "embedded" or OS.get_environment("GUARD_READY_PATH").is_empty():
  push_error("Use the guarded embedded launcher in ci/mobile-visual-restoration.md")
  quit(2)
  return
 var args := OS.get_cmdline_user_args()
 if args.size() < 2 or args[0] not in ["phone", "desktop"]:
  push_error("Args: phone|desktop ABSOLUTE_OUTPUT_DIRECTORY [idle,summon,attack,archer,fireball,frostbolt,endgame]")
  quit(2)
  return
 phone = args[0] == "phone"
 output_dir = args[1]
 var selected: Array = CASES.filter(func(value): return value != "opening")
 if args.size() >= 3:
  selected = Array(args[2].split(",", false))
 if args.size() >= 4:
  var dimensions := args[3].split("x")
  if not check(dimensions.size()==2,"capture size must be WIDTHxHEIGHT"):
   quit(2)
   return
  capture_size=Vector2i(int(dimensions[0]),int(dimensions[1]))
  if not check(capture_size.x>=800 and capture_size.x<=3840 and capture_size.y>=600 and capture_size.y<=2160,"unsupported capture dimensions"):
   quit(2)
   return
  logical_size=Vector2i(roundi(float(capture_size.x)*900.0/capture_size.y),900)
 if not check(output_dir.is_absolute_path(), "output directory must be absolute"):
  quit(2)
  return
 if "opening" in selected and selected.size() != 1:
  check(false,"opening must run in its own fresh process")
  quit(2)
  return
 for name in selected:
  if not check(str(name) in CASES, "unknown case: " + str(name)):
   quit(2)
   return
 if not check(DirAccess.make_dir_recursive_absolute(output_dir) == OK, "cannot create output directory"):
  quit(2)
  return
 seed(5834)
 preload("res://scripts/source_board_camera_policy.gd").qa_phone_platform = phone
 root.size = Vector2i(1440, 810)
 view = SubViewport.new()
 view.size = capture_size
 view.size_2d_override = logical_size
 view.size_2d_override_stretch = true
 view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
 root.add_child(view)
 game = load("res://tests/mobile_visual_suite_game.gd").new()
 game.startup_mode = "normal" if selected.any(func(value):return value in ["opening","flamestrike","arcane_explosion","corruption"]) else "practice"
 game.scripted_pointer = true
 game.pointer = Vector2(-10000, -10000)
 view.add_child(game)
 game.touch_input_active = phone
 game.input_router.input_enabled = false
 game.screen_pointer = game.board_to_screen(game.pointer)
 report = {
  "display": DisplayServer.get_name(),
  "renderer": RenderingServer.get_current_rendering_method(),
  "gpu": RenderingServer.get_video_adapter_name(),
  "expected_phone": phone,
  "image_size": [capture_size.x, capture_size.y],
  "logical_size": [logical_size.x, logical_size.y],
  "game_visual_dt": 1.0 / 60.0,
  "settle_frames": SETTLE_FRAMES,
  "case_order": selected,
  "scope": "Real GPU render of production game. QA phone layout on host GPU; not Android/iOS hardware or performance evidence.",
  "captures": [], "cases": [], "errors": []
 }
 var deadline: int = Time.get_ticks_msec() + 180000
 while game.native_initial_loading and Time.get_ticks_msec() < deadline:
  await process_frame
 if not check(not game.native_initial_loading and game.native_loading_error.is_empty(), "initial loading incomplete: " + str(game.native_loading_error)):
  await finish()
  return
 if not check(game._phone_hand_enabled() == phone, "layout branch mismatch"):
  await finish()
  return
 game.native_screen_effects.capture_alpha_for_diagnostics = capture_render_passes
 report["actual_phone"] = game._phone_hand_enabled()
 report["board_scene"] = game.original_board_bridge.probe.native_scene.scene_file_path
 for name in selected:
  current_case = str(name)
  if current_case != "opening":await reset_case()
  if current_case != "opening" and not check(game.flow.phase == "playing" and not game.busy, "practice state must accept actions"):
   break
  action_engine_frame = Engine.get_process_frames()
  action_game_time = float(game.elapsed)
  sampled_frames = []
  sample_offset = 0
  if is_instance_valid(game.original_board_bridge.probe):
   var factory=game.original_board_bridge.probe.material_factory
   report["board_light_"+str(name)]=var_to_str(factory.get_source_lighting())
   var sample=game.original_board_bridge.probe.materials.values()[0]
   if sample is ShaderMaterial:
    report["board_uniforms_"+str(name)]={"ambient":var_to_str(sample.get_shader_parameter("_UnitySHW")),"main":var_to_str(sample.get_shader_parameter("_MainLightColor")),"dir":var_to_str(sample.get_shader_parameter("_MainLightPosition"))}
  var before: Dictionary = state()
  var ok: bool = await run_case(current_case)
  var row := {
   "case": current_case,
   "before": before,
   "after": state(),
   "event_trace": normalized_events(),
   "sampled_frames": sampled_frames.duplicate(),
   "ok": ok
  }
  report.cases.append(row)
  save_report()
  print("VISUAL_SUITE_CASE ", JSON.stringify(row))
  if not ok or failed:
   break
 await finish()

func reset_case() -> void:
 if current_case == "opening":
  game.start_match("normal",1,3001)
 else:
  game.start_match("practice")
 game.rng.seed = 8372
 game.flow.test_clock_delta = 0
 game.elapsed = 0.0
 game.indicator_time = 0.0
 game.mana = 10
 game.max_mana = 10
 game.tutorial_hint = false
 game.pointer = Vector2(-10000, -10000)
 game.screen_pointer = game.board_to_screen(game.pointer)
 game.hover_card = -1
 game.hover_unit = -1
 for frame in SETTLE_FRAMES:
  await process_frame

func run_case(name: String) -> bool:
 if name=="button_ui":
  game.native_turn_ui.set_process(false);game.fixed_button_clock=true
  game.native_turn_ui._set_endpoint("yellow")
  game.native_turn_ui.current_request="yellow";game.native_turn_ui.settled_state="yellow"
  game.native_turn_ui.clip_queue.clear();game.native_turn_ui.active_clip.clear()
  for target in ["green","gray","yellow"]:
   game.player_turn=target!="gray";game.ai_timer=100.0
   game.mana=0 if target=="green" else 10;game.power_used=target=="green"
   for ally in game.allies:ally.ready=target!="green"
   if not await sample_window(60,[0,1,7,15,29,59]):return false
   if not check(game.native_turn_ui.current_request==target,"turn-button state mismatch: "+target):return false
  return check(not game.busy,"button preview must not commit an action")
 if name == "board_ui":
  var probe=game.original_board_bridge.probe
  for field in ["arch_interactions","water_interactions"]:
   var controller=probe.get(field)
   controller.rng.seed=7711 if field=="arch_interactions" else 7712
   controller.elapsed=0.0;controller.events.clear()
   for kind in controller.systems:
    controller.systems[kind].gates.clear()
    controller._enter(kind,controller.systems[kind].source.fsm.start_state)
  var gate_opened:=false
  for round_index in 24:
   for pair in [[probe.arch_interactions,"gong"],[probe.water_interactions,"mill_wheel"]]:
    var event:=InputEventMouseButton.new();event.button_index=MOUSE_BUTTON_LEFT;event.pressed=true
    event.position=pair[0].target_screen(pair[1])
    if not check(probe.handle_host_input(event),"board collider press rejected: "+pair[1]):return false
   if not await sample_window(45,[0,15,44]):return false
   gate_opened=probe.arch_interactions.events.any(func(event):return bool(event.get("gate_open",false)))
   if gate_opened:
    if not await sample_window(120,[0,15,30,60,119]):return false
    break
  return check(gate_opened and probe.water_particles.errors.is_empty(),"board random gate must open without particle errors")
 if name == "card_ui":
  for key in ["CS2_029","CS2_179","CS2_189"]:
   inspected_card=key
   game.pointer=game.cards[card_index(key)].pos;game.screen_pointer=game.board_to_screen(game.pointer)
   game._begin_card_drag(card_index(key))
   if not check(game.drag_index==card_index(key),"card pickup rejected: "+key):return false
   game.pointer=play_position();game.screen_pointer=game.board_to_screen(game.pointer)
   if not await sample_window(45,[0,15,44]):return false
   for cost in [0,12,int(game.definitions[key].cost)]:
    game.reference_hand_costs[key]=cost;game._sync_native_card_costs()
    if not await sample_window(18,[0,17]):return false
    if not check(game.native_card_renderer.cards[key].cost==cost,"cost redraw mismatch"):return false
   game._clear_selection()
   game.pointer=Vector2(-10000,-10000);game.screen_pointer=game.board_to_screen(game.pointer)
   if not await sample_window(30,[29]):return false
  return check(not game.busy,"card inspection should not commit a play")
 if name == "banner_ui":
  prepare_banner_clock()
  var original_texture:Texture2D=game.native_turn_banner.get_presentation_texture()
  game.native_turn_banner.show_original();game.native_turn_banner.burst.restart(9471)
  if not await sample_window(100,[0,1,7,15,30,60,89,99]):return false
  game.native_turn_banner.show_original();game.native_turn_banner.burst.restart(9472)
  if not await sample_window(112,[0,1,7,15,30,60,89,104,111]):return false
  if not check(not game.native_turn_banner.display_active and game.native_turn_banner.presentation_targets.merged.size==Vector2i(2,2),"banner must release after fade"):return false
  return check(original_texture==game.native_turn_banner.get_presentation_texture(),"banner restart must reuse output binding")
 if name == "corruption":
  game.definitions["CS2_063"] = preload("res://scripts/classic_flow_cards.gd").additional_definitions()["CS2_063"]
  game._add_card("CS2_063",false)
  var target:Dictionary=game.enemies[0]
  if not check(game.native_card_renderer.cards.has("CS2_063"),"Corruption requires the normal-startup card pool"):return false
  if not check(game.play_card(card_index("CS2_063"),target.pos),"Corruption play rejected"):return false
  if not await sample_window(240,[0,15,30,45,60,90,120,179,239]):return false
  var mode_four_drawn:=false
  for shot in report.captures:
   if shot.case!="corruption":continue
   for audit in shot.get("rendertextures",[]):
    for component in audit.components:
     if component.material_mode==4 and component.source_geometry_count>0 and component.output_texture_bound:mode_four_drawn=true
  return check(not game.busy and target.get("corrupted",false) and target.hp==5 and mode_four_drawn,"Corruption attachment/recovery or mode-4 RTT coverage mismatch")
 if name == "hero_power":
  var hp:int=game.health[1]
  game.targeting_power=true
  game._resolve_target(enemy_hero_position())
  if not check(game.power_used and game.mana==8,"hero power target/spend rejected"):return false
  if not await sample_window(240,[15,30,45,60,90,120,179,239]):return false
  return check(game.health[1]==hp-1 and not game.busy,"hero power damage/recovery mismatch")
 if name == "arcane_explosion":
  game.definitions["CS2_025"] = preload("res://scripts/classic_flow_cards.gd").additional_definitions()["CS2_025"]
  game._add_card("CS2_025",false)
  if not check(game.native_card_renderer.cards.has("CS2_025"),"Arcane Explosion requires the normal-startup card pool"):return false
  if not check(game.play_card(card_index("CS2_025"),play_position()),"Arcane Explosion play rejected"):return false
  if not await sample_window(240,[15,30,45,60,90,120,179,239]):return false
  return check(not game.busy and game.enemies.size()==2 and game.enemies[0].hp==4 and game.enemies[1].hp==2,"Arcane Explosion damage/recovery mismatch")
 if name == "flamestrike":
  game.definitions["CS2_032"] = preload("res://scripts/classic_flow_cards.gd").additional_definitions()["CS2_032"]
  game._add_card("CS2_032",false)
  if not check(game.native_card_renderer.cards.has("CS2_032"),"Flamestrike requires the normal-startup card pool"):return false
  if not check(game.play_card(card_index("CS2_032"),play_position()),"Flamestrike play rejected"):return false
  if not await sample_window(300,[15,30,45,60,90,120,150,210,299]):return false
  return check(not game.busy and game.enemies.size()==1 and game.enemies[0].hp==1,"Flamestrike damage/recovery mismatch")
 if name == "opening":
  game.flow.test_clock_delta = 0
  if not await sample_window(120,[0,30,90]):return false
  for frame in 900:
   await process_frame
   sample_offset += 1
   if game.flow.phase == "mulligan" and game.flow.phase_time > 1.0:
    break
  if not check(game.flow.phase == "mulligan", "opening did not reach mulligan"):
   return false
  if not await sample_window(1,[0]):return false
  game.flow.toggle_mulligan(0)
  if not await sample_window(15,[14]):return false
  game.flow.confirm_mulligan()
  return await sample_window(480,[15,45,90,130,165,210,300,479])
 if name == "status":
  game.enemies[1]["frozen"] = true
  game.hover_unit = 0
  return await sample_window(90,[0,15,45,89])
 if name == "turn_banner":
  # Fix these autonomous source clocks as well as the production game clock.
  game.native_turn_banner.set_process(false)
  if is_instance_valid(game.native_turn_banner.rays):game.native_turn_banner.rays.set_process(false)
  if is_instance_valid(game.native_turn_banner.burst):game.native_turn_banner.burst.set_process(false)
  if is_instance_valid(game.native_turn_banner.rays):game.native_turn_banner.rays.elapsed_seconds=0.0
  game.native_turn_banner.show_original()
  if is_instance_valid(game.native_turn_banner.burst):game.native_turn_banner.burst.restart(9471)
  return await sample_window(180,[0,15,30,45,60,90,120,179])
 if name == "overlap":
  if not check(game.play_card(card_index("CS2_029"), enemy_hero_position()),"overlap spell rejected"):return false
  # Concurrent presentation effects use the production effect entry point;
  # rules/damage remain owned by the single spell action above.
  game.native_damage.record({"type":"unit","unit":game.allies[0]},3,3,0,{"kind":"visual_overlap_probe"})
  return await sample_window(180,[15,30,45,60,90,120,179])
 if name == "idle":
  return await sample_window(1, [0])
 if name == "summon":
  var before: int = game.allies.size()
  if not check(game.play_card(card_index("CS2_179"), play_position(), 1), "Senjin play rejected"):
   return false
  var ok: bool = await sample_window(210, [0, 15, 30, 60, 90, 120, 179, 209])
  return ok and check(game.allies.size() == before + 1 and not game.busy, "Senjin summon did not settle")
 if name == "attack":
  var attacker: Dictionary = game.allies[0]
  var target: Dictionary = game.enemies[0]
  var hp: int = target.hp
  if not check(game.attack(attacker, {"type": "unit", "unit": target, "pos": target.pos}), "taunt attack rejected"):
   return false
  var ok: bool = await sample_window(210, [15, 35, 45, 75, 99, 129, 150, 209])
  return ok and check(target.hp == hp - 2 and not game.busy, "attack damage/recovery mismatch") and check(game.allies.size() == 1, "attacking Crocolisk should die")
 if name == "archer":
  var hp: int = game.health[1]
  var target: Dictionary = game.target_at(enemy_hero_position(), 1)
  if not check(not target.is_empty(), "enemy hero target unavailable"):
   return false
  # Supplying the accepted target uses the same production play/summon/battlecry
  # route, avoiding a phone-only provisional release delay before target input.
  if not check(game.play_card(card_index("CS2_189"), play_position(), 1, target), "Archer play rejected"):
   return false
  var ok: bool = await sample_window(240, [15, 45, 60, 90, 113, 120, 150, 179, 239])
  return ok and check(game.health[1] == hp - 1 and not game.busy, "Archer battlecry did not resolve")
 if name in ["fireball", "frostbolt", "endgame"]:
  var key := "CS2_024" if name == "frostbolt" else "CS2_029"
  var damage := 3 if name == "frostbolt" else 6
  if name == "endgame":
   game.health[1] = 6
  var hp: int = game.health[1]
  if not check(game.play_card(card_index(key), enemy_hero_position()), key + " play rejected"):
   return false
  var frames: int = 721 if name == "endgame" else 240
  var points: Array = [15, 30, 45, 60, 90, 120, 179, 239]
  if name == "endgame":
   points = [15, 45, 90, 120, 180, 300, 480, 720]
  var ok: bool = await sample_window(frames, points)
  if not ok or not check(game.health[1] == hp - damage, "spell damage mismatch"):
   return false
  if name == "endgame":
   return check(game.game_over and game.won, "lethal Fireball must produce a win") and check(game.native_endgame.state == "result", "result screen not reached after 12 simulated seconds")
  return check(not game.busy, "spell recovery incomplete")
 return check(false, "unhandled case")

func prepare_banner_clock():
 game.native_turn_banner.set_process(false)
 if is_instance_valid(game.native_turn_banner.rays):
  game.native_turn_banner.rays.set_process(false);game.native_turn_banner.rays.elapsed_seconds=0.0
 if is_instance_valid(game.native_turn_banner.burst):game.native_turn_banner.burst.set_process(false)

func sample_window(count: int, capture_frames: Array) -> bool:
 for frame in count:
  await process_frame
  if current_case in ["turn_banner","banner_ui"]:
   game.native_turn_banner._process(1.0/60.0)
   if is_instance_valid(game.native_turn_banner.rays):game.native_turn_banner.rays._process(1.0/60.0)
  if frame in capture_frames:
   await RenderingServer.frame_post_draw
   var image: Image = view.get_texture().get_image()
   if not check(image != null and not image.is_empty(), "empty framebuffer"):
    return false
   var captured_frame := sample_offset + frame
   var filename := "%s-frame%03d.png" % [current_case, captured_frame]
   if not check(image.save_png(output_dir.path_join(filename)) == OK, "cannot save " + filename):
    return false
   var shot := {"case": current_case, "action_frame": captured_frame, "file": filename, "state": state(), "event_trace": normalized_events()}
   if current_case in ["board_ui","card_ui","banner_ui","button_ui"]:
    shot["ui_layers"]=capture_ui_layers(captured_frame)
    shot["ui_state"]=ui_state()
   if is_instance_valid(game.native_transmission):
    shot["world_capture"]=game.native_transmission.audit()
    if not check(shot.world_capture.warnings.is_empty(),"world transmission warnings"):return false
    if shot.world_capture.bounded:
     if not check(shot.world_capture.radiance.warnings.is_empty() and game.spatial_view.render_target_update_mode==SubViewport.UPDATE_DISABLED,"bounded world must replace the original color draw without warnings"):return false
   else:
    shot["world_capture"]={"direct":true,"shared_world":game.presentation.shared_world}
   if current_case == "endgame":
    shot["endgame"] = {"state": game.native_endgame.state, "time_scale": game.native_endgame.source_time_scale, "history": game.native_endgame.history.duplicate(true)}
   if current_case == "flamestrike":
    shot["screen_effects"] = game.native_screen_effects.get_audit()
    if frame == 45:
     if not check(shot.screen_effects.enabled and shot.screen_effects.counters.glow_surfaces>0 and shot.screen_effects.warnings.is_empty(),"Flamestrike screen glow graph must draw without warnings"):return false
     var expected_views := 4 if preload("res://scripts/legacy_color_domain.gd").enabled() and not capture_render_passes else 5
     if not check(shot.screen_effects.live_viewports == expected_views, "Unexpected screen glow capture targets"):return false
     if capture_render_passes: shot["render_stages"] = dump_render_stages()
   if (current_case in ["flamestrike","arcane_explosion"] and frame==45) or current_case=="corruption":
    shot["rendertextures"]=[]
    for effect in game.native_combat.effect_player.effects:
     if effect.has("rendertexture"):
      var audit:Dictionary=effect.rendertexture.get_audit()
      if not check(audit.warnings.is_empty() and audit.capture_material_unsupported.is_empty(),"RTT capture must support all live materials without warnings"):return false
      shot.rendertextures.append(audit)
   report.captures.append(shot)
   sampled_frames.append(captured_frame)
 sample_offset += count
 return true

func capture_ui_layers(frame:int) -> Dictionary:
 var textures:Dictionary={}
 if current_case=="board_ui":textures["board"]=game.original_board_bridge.get_texture()
 if current_case=="card_ui" and not inspected_card.is_empty():
  var card:Dictionary=game.native_card_renderer.cards[inspected_card]
  textures["card_"+inspected_card]=card.get("cached_output",card.output_viewport.get_texture())
 if current_case=="banner_ui" and game.native_turn_banner.display_active:
  textures["banner"]=game.native_turn_banner.get_presentation_texture()
  if frame in [15,115]:
   for label in game.native_turn_banner.layer_targets:
    textures["glyph_"+label]=game.native_turn_banner.layer_targets[label].merged.get_texture()
 if current_case=="button_ui" and not phone:textures["button"]=game.native_turn_ui.dynamic_instance.viewport.get_texture()
 var result:Dictionary={}
 for label in textures:
  var pixels:Image=textures[label].get_image()
  var filename:="%s-frame%03d-layer-%s.png"%[current_case,frame,label]
  if check(pixels!=null and not pixels.is_empty(),"empty UI layer "+label):
   pixels.convert(Image.FORMAT_RGBA8)
   if check(pixels.save_png(output_dir.path_join(filename))==OK,"save UI layer "+label):result[label]=filename
 return result

func ui_state() -> Dictionary:
 if current_case=="button_ui":
  var button=game.native_turn_ui
  return {"request":button.current_request,"settled":button.settled_state,"clip":button.active_clip.get("name",""),"time":snappedf(button.clip_elapsed,.000001)}
 if current_case=="card_ui":
  var card:Dictionary=game.native_card_renderer.cards[inspected_card]
  return {"card":inspected_card,"cost":card.cost,"drag_index":game.drag_index,"cache_baked":card.get("rt_cache_baked",false),"cache_dirty":card.get("rt_cache_dirty",true)}
 if current_case=="banner_ui":
  var banner=game.native_turn_banner
  return {"phase":banner.timeline.get_audit().phase,"alpha":snappedf(banner.timeline.get_audit().alpha,.000001),"serial":banner.timeline.serial,"active":banner.display_active}
 var probe=game.original_board_bridge.probe
 var result:Dictionary={}
 for field in ["arch_interactions","water_interactions"]:
  var controller=probe.get(field);var systems:Dictionary={}
  for kind in controller.systems:
   var system:Dictionary=controller.systems[kind]
   systems[kind]={"state":system.state,"time":snappedf(system.time,.000001),"gates":system.gates.duplicate(true)}
  result[field]=systems
 return result

func dump_stage(label: String, texture: Texture2D, stages: Array, encoded: bool = false):
 if texture == null:return
 var pixels: Image = texture.get_image()
 if pixels == null or pixels.is_empty():return
 pixels.convert(Image.FORMAT_RGBAF)
 var filename := "stage-"+label
 var file := FileAccess.open(output_dir.path_join(filename+".rgba32f"),FileAccess.WRITE)
 file.store_buffer(pixels.get_data())
 file.close()
 stages.append({"label":label,"file":filename+".rgba32f","size":[pixels.get_width(),pixels.get_height()],"format":"RGBA float32 little endian","encoding":"srgb_transport" if encoded else "legacy_numeric"})
 pixels.convert(Image.FORMAT_RGBA8)
 pixels.save_png(output_dir.path_join(filename+".png"))

func dump_render_stages() -> Array:
 # Read-only, optional diagnostic. No passes are hidden or changed.
 var stages: Array = []
 if is_instance_valid(game.native_transmission):
  dump_stage("spatial_C",game.native_transmission.get_color_texture(),stages,preload("res://scripts/legacy_color_domain.gd").enabled())
  dump_stage("spatial_T",game.native_transmission.get_texture(),stages,preload("res://scripts/legacy_color_domain.gd").enabled())
 else:
  dump_stage("spatial",game.spatial_view.get_texture(),stages)
 dump_stage("board",game.original_board_bridge.get_texture(),stages)
 var screen = game.native_screen_effects
 if screen.enabled:
  for kind in ["color","alpha"]:
   dump_stage("screen_"+kind,screen.masks[kind].view.get_texture(),stages,preload("res://scripts/legacy_color_domain.gd").enabled())
  for index in screen.passes.size():
   dump_stage("screen_pass_"+str(index),screen.passes[index].view.get_texture(),stages)
 var effects: Array = game.native_combat.effect_player.effects
 for effect_index in effects.size():
  var effect: Dictionary = effects[effect_index]
  if not effect.has("rendertexture"):continue
  for entry_index in effect.rendertexture.entries.size():
   var entry: Dictionary = effect.rendertexture.entries[entry_index]
   var prefix := "effect_%d_rt_%d" % [effect_index,entry_index]
   dump_stage(prefix+"_output",entry.output,stages)
   for capture_index in entry.captures.size():
    var capture: Dictionary = entry.captures[capture_index]
    for kind in ["color","alpha"]:
     dump_stage(prefix+"_capture_%d_"%capture_index+kind,capture[kind].view.get_texture(),stages,preload("res://scripts/legacy_color_domain.gd").enabled())
 return stages

func card_index(key: String) -> int:
 for index in game.cards.size():
  if game.cards[index].key == key:
   return index
 return -1

func play_position() -> Vector2:
 if phone:
  return game.source_phone_layout.snapshot.items.friendly_play.center
 return Vector2(800, 500)

func enemy_hero_position() -> Vector2:
 if phone:
  return game.source_phone_layout.snapshot.items.opposing_hero.center
 return game.ENEMY_HERO

func unit_state(unit: Dictionary) -> Dictionary:
 return {"key": unit.key, "id": unit.id, "side": unit.side, "atk": unit.atk, "hp": unit.hp, "dead": unit.dead, "ready": unit.ready, "pos": [unit.pos.x, unit.pos.y]}

func state() -> Dictionary:
 var friendly: Array = []
 var opposing: Array = []
 var hand: Array = []
 for unit in game.allies:
  friendly.append(unit_state(unit))
 for unit in game.enemies:
  opposing.append(unit_state(unit))
 for card in game.cards:
  hand.append(card.key)
 return {"phase": game.flow.phase, "opening_hand":game.flow.opening_hand.duplicate(),"selected":game.flow.selected.duplicate(),"first_side":game.flow.first_side, "busy": game.busy, "health": game.health.duplicate(), "mana": game.mana, "hand": hand, "allies": friendly, "enemies": opposing, "game_over": game.game_over, "won": game.won, "simulation_seconds_from_action": snappedf(float(game.elapsed) - action_game_time, 0.000001)}

func normalized_events() -> Array:
 var events: Array = []
 for entry in game.event_trace:
  var row: Dictionary = entry.duplicate(true)
  if row.has("frame"):
   row.frame = int(row.frame) - action_engine_frame
  if row.has("time"):
   row.time = snappedf(float(row.time) - action_game_time, 0.000001)
  events.append(row)
 return events

func save_report() -> void:
 report["passed"] = not failed
 var file := FileAccess.open(output_dir.path_join("manifest.json"), FileAccess.WRITE)
 if file == null:
  failed = true
  push_error("VISUAL_SUITE_FAIL cannot save manifest")
  return
 file.store_string(JSON.stringify(report, "  "))
 file.close()

func finish() -> void:
 if not report.is_empty():
  save_report()
 print("VISUAL_SUITE_", "FAIL" if failed else "PASS", " renderer=", RenderingServer.get_current_rendering_method(), " phone=", phone, " output=", output_dir)
 var sound = root.get_node_or_null("SoundManager")
 if is_instance_valid(sound):
  await sound.shutdown_audio()
 if is_instance_valid(view):
  view.queue_free()
 await process_frame
 quit(1 if failed else 0)
