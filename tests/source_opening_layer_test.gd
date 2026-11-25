extends SceneTree
const Solver = preload("res://scripts/native_combat_particles.gd")
const Visuals = preload("res://scripts/classic_flow_visuals.gd")
func _initialize():call_deferred("run")
func run():
 if OS.get_cmdline_user_args().has("--wide"):
  root.size=Vector2i(2400,1080)
  await process_frame
 var policy=load("res://scripts/source_board_camera_policy.gd")
 policy.qa_phone_platform=true
 var check_preview := DisplayServer.get_name()!="headless" and RenderingServer.get_current_rendering_method() in ["mobile","forward_plus"]
 if check_preview:Solver.gpu_fireworks=true
 var game=load("res://scripts/game.gd").new()
 root.add_child(game)
 game.set_process(false);game.set_physics_process(false);game.sound_enabled=false
 game.headless=false
 game._ensure_card_face_textures()
 # The normal asynchronous card loader is presentation-only. Build the four
 # selected source cards explicitly so the test does not depend on GPU timing.
 var seat:int=0 if OS.get_cmdline_user_args().has("--first") else 1
 game.flow.reset();game.flow.begin_normal(seat,3001)
 for key in game.flow.opening_hand:
  if not game.native_card_renderer.cards.has(key):
   var d:Dictionary=game.definitions[key]
   game.native_card_renderer.build_card(key,d,game.raw_portraits[d.get("portrait",0)])
 game.native_initial_loading=false
 game._setup_spatial_presentation()
 game.native_initial_loading=false
 game.spatial_scene.sync_from_game()
 game.spatial_scene.set_process(false)
 var layer=load("res://scripts/native_opening_presentation.gd").new();game.add_child(layer);layer.setup(game)
 game.flow.visuals.source_opening=layer
 var prepared_deal := _check_deal_preparation(layer,check_preview)
 assert(layer.hero_labels.states.size()==2,"Original hero labels failed to attach")
 for state in layer.ui.values():
  for label in state.get("labels",{}).values():
   assert(label.outline_render_priority<label.render_priority,"Separate Godot outline must precede the text face")
 var serial_emitters: Array[Solver]=[]
 for name in ["intro","deal","mulligan"]:
  game.flow.phase=name
  for t in [0.0,.1,.5,1.3,2.4,4.8]:
   game.flow.phase_time=t;layer.advance(.016)
   if name=="deal" and t==0.0:
    assert(layer.particles.size()==prepared_deal.size())
    for row in layer.particles:
     assert(row.node==prepared_deal[row.node.source_key] and row.node.mesh_instance.is_visible_in_tree())
     if not check_preview:
      var spec: Dictionary=layer.ui.banner.particles[row.node.source_node.get_meta("source_key")]
      serial_emitters.append(layer._create_particle(spec,row.node.instance_seed,false))
   if name=="deal" and not serial_emitters.is_empty():
    _check_deal_samples(layer,serial_emitters)
   layer._process(0.0)
  if name=="intro":
   # Let the late camera shake consume its launch draws before dealing.
   game.flow.phase_time=layer.intro_duration()-.016
   layer.advance(.016);layer._process(0.0)
  if name=="deal":
   for emitter in serial_emitters:emitter.free()
   serial_emitters.clear()
 assert(layer.cards.size()==game.flow.first_hand_count)
 for index in range(game.flow.first_hand_count):
  var card:Dictionary=layer.cards[index]
  assert(card.pose.position.is_finite())
  assert(is_instance_valid(card.highlight),"No original 3D highlight for "+str(card.key))
  assert(layer.card_contains(index,layer.project(card.pose.position)),"Source card hit mismatch "+str(index))
 var found=false
 for key in layer.ui.confirm.nodes:
  var collider:Dictionary=layer.assets.component(key,"BoxCollider")
  if collider.is_empty():continue
  var node:Node3D=layer.ui.confirm.nodes[key]
  var center:Vector3=layer.Curves.vec(collider.data.m_Center)
  var world:Vector3=layer.world.global_transform.affine_inverse()*node.global_transform*center
  found=layer.confirm_contains(layer.project(world))
 assert(found,"Original button collider not hittable")
 assert(layer.ui.confirm.root.position.x==layer.anchor("StartingHandZone").x)
 assert(layer.ui.confirm.root.position.y==layer.anchor("Zone_Friendly_Hand").y)
 _check_selection(game,layer)
 var prepared_dismissal := _check_dismissal_preparation(layer)
 var confirmation_pose: Transform3D=prepared_dismissal.source_node.global_transform
 game.flow.selected.assign([0,2]);game.flow.confirm_mulligan()
 for key in game.flow.opening_hand:
  if not game.native_card_renderer.cards.has(key):
   var d:Dictionary=game.definitions[key]
   game.native_card_renderer.build_card(key,d,game.raw_portraits[d.get("portrait",0)])
 for t in [0.0,.25,.5,1.0,1.5,2.0,3.5,4.5]:
  game.flow.phase_time=t;layer.advance(.016);layer._process(0.0)
  if t==0.0:
   assert(layer.particles.size()==1 and layer.particles[0].node==prepared_dismissal)
   assert(not prepared_dismissal.visible and prepared_dismissal.elapsed_seconds==0.0)
   assert(prepared_dismissal.last_emitter==confirmation_pose)
 for index in [0,2]:assert(layer.cards[index].key==game.flow.opening_hand[index])
 var hand_renderer: Node = game.spatial_scene.phone_hand_renderer
 game.flow.phase_time=game.flow.visuals.replace_duration()-1.25
 hand_renderer.sync()
 assert(hand_renderer._opening_pieces.size()==1 and hand_renderer._opening_pieces[0].key==game.flow.opening_hand[0])
 var prepared_hand_root: Node3D = hand_renderer._opening_pieces[0].root
 assert(prepared_hand_root.get_parent()==hand_renderer and not prepared_hand_root.visible)
 _check_hand_travel(game,layer)
 _check_idle_preparation(game,layer)
 print("SOURCE_OPENING_LAYER_PASS seat=",seat," cards=",game.flow.first_hand_count," original_hero_labels=2 source_highlights=true collider_hit=true replacement_ids=authoritative")
 print("SOURCE_OPENING_SHADER_LIMITS ",JSON.stringify(layer.assets.opening_shader_limits))
 game.headless=true;game.queue_free();await process_frame;quit()

func _check_hand_travel(game, layer: Node) -> void:
 layer.phase="coin"
 var start: Vector3=layer.row_position(0)
 var count: int=game.flow.first_hand_count+(1 if game.flow.first_side==1 else 0)
 var rest: Dictionary=game.native_phone_hand.source_pose(0,count,false)
 var previous: Vector3=start
 var distance: float=start.distance_to(rest.position)
 for frame in range(1,31):
  var pose: Dictionary=layer._card_pose(0,float(frame)/60.0)
  assert(previous.distance_to(pose.position)<=distance*0.051)
  previous=pose.position
 assert(previous.is_equal_approx(rest.position))
 assert(layer._card_pose(0,0.5).scale.is_equal_approx(rest.scale))

func _check_deal_samples(layer: Node, serial_emitters: Array[Solver]) -> void:
 for i in serial_emitters.size():
  var actual: Solver=layer.particles[i].node
  var serial:=serial_emitters[i]
  serial.seek(actual.elapsed_seconds)
  assert(actual.live_count==serial.live_count and actual.rng.state==serial.rng.state)
  assert(actual.particles==serial.particles)
  assert(actual.mesh.get_surface_count()==serial.mesh.get_surface_count())
  for surface in actual.mesh.get_surface_count():
   assert(actual.mesh.surface_get_arrays(surface)==serial.mesh.surface_get_arrays(surface))

func _check_dismissal_preparation(layer: Node) -> Node3D:
 # Selection audio can advance the cosmetic stream, so wait for a fresh sample.
 layer.cosmetic.randi()
 var rng_state: int=layer.cosmetic.state
 for i in 3:layer.advance(0.0)
 var player: Node3D=layer._prepared_dismissal
 assert(is_instance_valid(player) and player.get_parent()==layer and not player.visible)
 assert(layer.cosmetic.state==rng_state and player.elapsed_seconds==0.0)
 var preview_rng:=RandomNumberGenerator.new()
 preview_rng.state=rng_state
 assert(player.instance_seed==preview_rng.randi())
 var button: Node3D=player.source_node.get_parent()
 # The button can move into its hover pose on the final pointer event.
 button.global_position+=Vector3(0.1,0.0,0.0)
 return player

func _check_idle_preparation(game, layer: Node) -> void:
 var visuals = game.flow.visuals
 visuals._clear_source_opening()
 assert(not layer.sprite.visible)
 game.flow.phase="playing"
 game.banner_time=0.0
 game.player_turn=true
 var spatial: Node=game.spatial_scene
 var key: String="CS2_120"
 var unit: Dictionary=game._new_unit(key,0,Vector2(800,540))
 game.allies.append(unit)
 spatial.sync_from_game()
 var live: Node3D=spatial.pieces[unit.id].actor.root
 game.mouse_down=true
 visuals.prepare_idle_step()
 assert(spatial._minion_refills.has(key) and not spatial._prepared_minion_actors.has(key))
 game.mouse_down=false
 visuals.prepare_idle_step()
 var spare: Node3D=spatial._prepared_minion_actors[key].actor.root
 assert(spare!=live and not spare.is_inside_tree() and not spatial._minion_refills.has(key))
 var second: Dictionary=game._new_unit(key,0,Vector2(880,540))
 game.allies.append(second)
 spatial.sync_from_game()
 assert(spatial.pieces[second.id].actor.root==spare and spatial._minion_refills.has(key))
 var staging:=Node3D.new()
 staging.hide()
 spatial.add_child(staging)
 var summon: Node=game.native_summon
 var opponent: Dictionary=summon._take_opponent_hand(staging)
 var previous_setting: bool=Visuals.prepare_standby_opening
 Visuals.prepare_standby_opening=true
 for i in 24:
  visuals._next_prepare_us=0
  visuals.prepare_idle_step()
 Visuals.prepare_standby_opening=previous_setting
 var opponent_spare: Node3D=summon._prepared_opponent_hand.root
 assert(opponent_spare!=opponent.root and not opponent_spare.is_inside_tree())
 assert(summon._take_opponent_hand(staging).root==opponent_spare)
 staging.queue_free()
 var standby: Node=visuals._next_opening
 assert(visuals._standby_ready and standby._deal_banner_prepared and standby.cards.is_empty())
 assert(not standby.sprite.visible and not standby.is_processing())
 assert(standby.viewport.render_target_update_mode==SubViewport.UPDATE_DISABLED)
 visuals.source_opening=visuals._acquire_opening()
 assert(visuals.source_opening==standby and not standby.standby)

func _tap_opening_card(game, layer, slot: int) -> void:
 var point: Vector2 = game.board_to_screen(layer.project(layer.cards[slot].pose.position))
 for down in [true, false]:
  var event := InputEventScreenTouch.new()
  event.position = point
  event.pressed = down
  game._unhandled_input(event)
 layer.advance(0.0)
 layer._process(0.0)

func _check_selection(game, layer) -> void:
 # The fixture jumps between phase samples. Let the real camera shake settle
 # before measuring captures for a stationary camera.
 var settle := maxf(0.0, layer.intro_duration() + layer.Shake.DURATION + 0.1 - layer.match_time)
 game.flow.phase_time += settle
 layer.advance(settle)
 layer._process(0.0)
 if game.flow.first_hand_count == 3:
  var settled_time: float = game.flow.phase_time
  game.flow.phase_time = 0.0
  layer.advance(0.0)
  _tap_opening_card(game, layer, 0)
  var moving_mark: Node3D = layer.ui["selection:0"].x.root
  var start_position := moving_mark.position
  var moving_sync: int = layer.tooltip_transmission.frame_number
  game.flow.phase_time += 0.1
  layer.advance(0.0)
  layer._process(0.0)
  assert(moving_mark.position != start_position and moving_mark.position == layer.cards[0].pose.position)
  assert(layer.tooltip_transmission.frame_number == moving_sync + 1)
  _tap_opening_card(game, layer, 0)
  game.flow.phase_time = settled_time
  layer.advance(0.0)
 var slot: int = 0 if game.flow.first_hand_count == 3 else 3
 var row: Dictionary = layer.ui["selection:" + str(slot)]
 var shown_at: Array[Vector3] = []
 row.x.root.visibility_changed.connect(func():
  if row.x.root.visible: shown_at.append(row.x.root.position))
 var capture: Node = layer.tooltip_transmission
 var initial: int = capture.frame_number
 _tap_opening_card(game, layer, slot)
 assert(game.flow.selected == [slot])
 assert(shown_at == [layer.cards[slot].pose.position])
 assert(capture.frame_number == initial + 1 and not layer.tooltip_sprite.visible)
 assert(capture.transmission_view.render_target_update_mode == SubViewport.UPDATE_ONCE)
 assert(not layer.tooltip_sprite.material.shader.code.contains("hint_screen_texture"))
 var crop: Rect2 = layer.tooltip_sprite.region_rect
 var camera: Camera3D = layer.tooltip_camera
 assert(crop.has_point(camera.unproject_position(row.x.root.global_position)))
 assert(not crop.has_point(camera.unproject_position(layer.ui.banner.root.global_position)))
 assert(layer.tooltip_sprite.offset == crop.get_center()-Vector2(layer.tooltip_viewport.size)*0.5)
 RenderingServer.force_draw(false)
 assert(layer.tooltip_sprite.visible)

 # A steady selection reuses its capture while the banner continues animating.
 var particle = layer.particles[0].node
 var time_before: float = particle.elapsed_seconds
 for i in 8:
  game.flow.phase_time += 1.0/60
  layer.advance(1.0/60)
  layer._process(0.0)
 assert(particle == layer.particles[0].node and particle.elapsed_seconds > time_before)
 assert(capture.frame_number == initial + 1)
 var old_size: Vector2i = layer.viewport.size
 layer.viewport.size = old_size + Vector2i(16,0)
 layer._process(0.0)
 assert(capture.frame_number == initial + 2 and layer.tooltip_viewport.size == layer.viewport.size)
 layer.viewport.size = old_size

 # Multiselect preserves the first mark. Deselecting all cancels pending work.
 _tap_opening_card(game, layer, 1)
 assert(game.flow.selected == [slot,1] and row.x.root.visible)
 _tap_opening_card(game, layer, slot)
 assert(game.flow.selected == [1] and not row.x.root.visible)
 _tap_opening_card(game, layer, 1)
 assert(game.flow.selected.is_empty() and not layer.tooltip_sprite.visible)
 _tap_opening_card(game, layer, 2)
 assert(not layer.tooltip_sprite.visible)
 _tap_opening_card(game, layer, 2)
 RenderingServer.force_draw(false)
 assert(not layer.tooltip_sprite.visible)
 _tap_opening_card(game, layer, 1)
 RenderingServer.force_draw(false)
 assert(layer.tooltip_sprite.visible)
 for i in game.flow.first_hand_count:
  var marker: Dictionary = layer.ui["selection:" + str(i)]
  assert(marker.x.root.visible == (i == 1) and marker.text.root.visible == (i == 1))
 _tap_opening_card(game, layer, 1)

func _check_deal_preparation(layer: Node, draw_preview: bool) -> Dictionary:
 while not layer.prepare_card_step():pass
 while not layer.prepare_deal_particle_step():pass
 var seed_state: int = layer.cosmetic.state
 var prepared: Dictionary = layer._prepared_deal_particles.duplicate()
 var particles := []
 assert(prepared.size()==3,"Expected all three deal emitters")
 for player in prepared.values():
  assert(is_instance_valid(player.mesh_instance) and player.material!=null)
  particles.append([player,player.mesh_instance.visible,player.rng.state,player.simulation_time])
 layer.set_startup_preview(true)
 for row in particles:
  var player: Node3D = row[0]
  var mesh: MeshInstance3D = player.mesh_instance
  assert(mesh.is_visible_in_tree(),"Deal renderer must be visible in the startup preview")
  assert(layer.transmission.mirrors[mesh.get_instance_id()].is_visible_in_tree())
  var radiance: Node = layer.transmission.radiance_capture
  if is_instance_valid(radiance):assert(radiance.mirrors[mesh.get_instance_id()].is_visible_in_tree())
 if draw_preview:RenderingServer.force_draw(false)
 layer.set_startup_preview(false)
 for row in particles:
  var player: Node3D = row[0]
  assert(player.get_parent()==layer and not player.visible and player.mesh_instance.visible==row[1])
  assert(player.rng.state==row[2] and player.simulation_time==row[3])
 assert(layer.cosmetic.state==seed_state)
 return prepared
