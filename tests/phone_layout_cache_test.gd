extends SceneTree
const Layout=preload("res://scripts/source_phone_board_layout.gd")
func _initialize():call_deferred("run")
func verify(controller,game):
 var options={"aspect":game.presentation_size.x/game.presentation_size.y,"permanent_mana_count":game.max_mana,"temporary_mana_count":int(game.flow.temporary_mana[0]),"end_turn_enabled":game.player_turn,"mana_tray_position":controller.mana_tray.position}
 if game.interaction_state==game.Interaction.PLACEMENT_PREVIEW:options.moused_over_slot=game.preview_index+1
 elif not game.pending_battlecry.is_empty():options.moused_over_slot=int(game.pending_battlecry.insertion)+1
 var expected=Layout.recovered_items(game.allies.size(),game.enemies.size(),options)
 assert(controller.source_items==expected,"Cached source layout must equal fresh rule/layout inputs")
 var fresh=Layout.build(controller.source_items,controller.camera,Vector2(controller.viewport.size),game.presentation_size,game.presentation_offset)
 assert(controller.snapshot.items==fresh.items,"Cached projection must equal fresh projection")
func run():
 preload("res://scripts/source_board_camera_policy.gd").qa_phone_platform=true
 var game=load("res://main.tscn").instantiate();root.add_child(game);await process_frame
 game.set_process(false)
 var c=game.source_phone_layout;c.refresh();game.source_projection=c.context
 verify(c,game)
 var builds=c.layout_builds;var projects=c.projection_builds
 var anchors:Dictionary=c.context.anchors
 for i in 20:c.refresh();c.reproject()
 assert(c.layout_builds==builds and c.projection_builds==projects)
 assert(is_same(c.context.anchors,anchors),"Idle frames retain source anchors")
 game.allies.append(game._new_unit("CS2_189",0,Vector2.ZERO));c.refresh();verify(c,game)
 assert(c.layout_builds==builds+1 and c.snapshot.items.friendly_play.actors.size()==1)
 c.update_units()
 var unit:Dictionary=game.allies[0]
 var first_polygon:PackedVector2Array=unit.source_hit_polygon
 var stationary:Dictionary=c._unit_projections[0][0]
 c.update_units()
 assert(is_same(c._unit_projections[0][0],stationary) and unit.source_hit_polygon==first_polygon)
 unit.animating=true
 unit.source_world_position.x+=0.2
 c.update_units()
 assert(not is_same(c._unit_projections[0][0],stationary) and unit.source_hit_polygon!=first_polygon)
 unit.animating=false
 var board_builds:int=c.layout_builds
 var full_projections:int=c.projection_builds
 var previous:Dictionary=c.snapshot
 var previous_source:Dictionary=c.source_items
 game.max_mana=7;game.flow.temporary_mana[0]=1;c.refresh();verify(c,game)
 assert(c.layout_builds==board_builds and c.projection_builds==full_projections)
 assert(previous.items.friendly_mana.crystals.size()!=8 and c.snapshot.items.friendly_mana.crystals.size()==8)
 assert(previous_source.friendly_mana.crystals.size()!=8 and is_same(previous_source.friendly_play,c.source_items.friendly_play))
 game.pending_battlecry={"insertion":0};c.refresh();verify(c,game)
 game.pending_battlecry.clear();game.player_turn=not game.player_turn;c.refresh();verify(c,game)
 board_builds=c.layout_builds;full_projections=c.projection_builds
 var play_geometry:Dictionary=c.snapshot.items.friendly_play
 game.native_phone_hand.enlarged=true
 for i in 5:
  await process_frame
  game.source_visual_delta=.1;c.refresh();verify(c,game)
 assert(c.layout_builds==board_builds and c.projection_builds==full_projections and is_same(play_geometry,c.snapshot.items.friendly_play))
 # Exercise the real frame order, including concurrent tray motion and shake.
 game.native_phone_hand.enlarged=false
 game.camera_shake.request(Vector3(.15,.10,.05),.12)
 for i in 12:
  await process_frame
  full_projections=c.projection_builds
  game._process(1.0/60.0)
  verify(c,game)
  var base:Transform3D=c.camera.get_meta("source_unshaken_global_transform")
  assert(c.camera.global_position.is_equal_approx(base.origin+Layout.REFLECTION*game.camera_shake.world_offset))
  assert(c.projection_builds-full_projections<=1,"Only the final camera pose should rebuild the board")
  if i==1:assert(game.camera_shake.world_offset!=Vector3.ZERO and c.projection_builds==full_projections+1)
 assert(game.camera_shake.world_offset==Vector3.ZERO)
 game.presentation_size=Vector2(2000,900);game.board_render_target_size=Vector2i(2000,900);game.presentation_offset=Vector2(20,0)
 c.refresh();verify(c,game)
 var center=c.snapshot.items.friendly_hero.center
 c.update_units()
 var before_shake:PackedVector2Array=unit.source_hit_polygon
 c.camera.position.x+=.2;c.reproject();verify(c,game)
 assert(not c.snapshot.items.friendly_hero.center.is_equal_approx(center))
 c.update_units()
 assert(unit.source_hit_polygon!=before_shake,"A camera shift invalidates stationary hit polygons")
 c.refresh();verify(c,game)
 assert(c.snapshot.items.friendly_hero.center.is_equal_approx(center))
 c.camera.h_offset+=.25;c.camera.v_offset-=.1;c.reproject();verify(c,game)
 assert(not c.snapshot.items.friendly_hero.center.is_equal_approx(center))
 print("PHONE_LAYOUT_CACHE_PASS idle reuse, mana-only updates, animated tray and shake, unit/turn/target changes and resize match fresh geometry")
 game.queue_free();quit()
