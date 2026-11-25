extends SceneTree
const Solver = preload("res://scripts/native_combat_particles.gd")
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
 for name in ["intro","deal","mulligan"]:
  game.flow.phase=name
  for t in [0.0,.1,.5,1.3,2.4,4.8]:
   game.flow.phase_time=t;layer.advance(.016);layer._process(0.0)
   if name=="deal" and t==0.0:
    assert(layer.particles.size()==prepared_deal.size())
    for row in layer.particles:
     assert(row.node==prepared_deal[row.node.source_key] and row.node.mesh_instance.is_visible_in_tree())
  if name=="intro":
   # Let the late camera shake consume its launch draws before dealing.
   game.flow.phase_time=layer.intro_duration()-.016
   layer.advance(.016);layer._process(0.0)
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
 game.flow.selected.assign([0,2]);game.flow.confirm_mulligan()
 for key in game.flow.opening_hand:
  if not game.native_card_renderer.cards.has(key):
   var d:Dictionary=game.definitions[key]
   game.native_card_renderer.build_card(key,d,game.raw_portraits[d.get("portrait",0)])
 for t in [0.0,.25,.5,1.0,1.5,2.0,3.5,4.5]:
  game.flow.phase_time=t;layer.advance(.016);layer._process(0.0)
 for index in [0,2]:assert(layer.cards[index].key==game.flow.opening_hand[index])
 var hand_renderer: Node = game.spatial_scene.phone_hand_renderer
 game.flow.phase_time=game.flow.visuals.replace_duration()-.25
 hand_renderer.sync()
 assert(hand_renderer._opening_pieces.size()==1 and hand_renderer._opening_pieces[0].key==game.flow.opening_hand[0])
 assert(not hand_renderer._opening_pieces[0].root.is_inside_tree())
 print("SOURCE_OPENING_LAYER_PASS seat=",seat," cards=",game.flow.first_hand_count," original_hero_labels=2 source_highlights=true collider_hit=true replacement_ids=authoritative")
 print("SOURCE_OPENING_SHADER_LIMITS ",JSON.stringify(layer.assets.opening_shader_limits))
 game.flow.visuals.source_opening=null
 game.headless=true;game.queue_free();await process_frame;quit()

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
