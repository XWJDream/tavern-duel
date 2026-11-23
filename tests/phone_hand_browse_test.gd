extends SceneTree

func _initialize():
	call_deferred("_run")

func _touch(game, point:Vector2, down:bool, canceled:=false):
	var event:=InputEventScreenTouch.new()
	event.position=game.board_to_screen(point)
	event.index=0
	event.pressed=down
	event.canceled=canceled
	game._unhandled_input(event)

func _tap(game, point:Vector2):
	_touch(game,point,true)
	_touch(game,point,false)

func _card_point(game, index:int)->Vector2:
	var hand=game.native_phone_hand
	var pose:Dictionary=hand.source_pose(index,hand.layout_count())
	for x in [0.0,-0.6,0.6,-1.2,1.2]:
		var point:Vector2=hand.project_local(pose,Vector3(x,0,0))
		if hand.hit_card(point)==index:return point
	assert(false,"Expected a visible hit on slot %s" % index)
	return Vector2.ZERO

func _check_covered_battlecry_target(game):
	game.allies.clear()
	game.cards.clear()
	for i in 6: game.allies.append(game._new_unit("CS2_182", 0, Vector2.ZERO))
	game._add_card("CS2_189", false)
	for i in 9: game._add_card("CS2_182", false)
	game.native_phone_hand.set_enlarged(false)
	game.source_phone_layout.refresh()
	game.source_phone_layout.update_units(1.0)
	game._update_hand(1.0)
	var mana_before: int = game.mana
	assert(game.play_card(0, game.source_phone_layout.snapshot.items.friendly_play.center, 3))
	_tap(game, _card_point(game, 6))
	game._update_hand(1.0)
	_touch(game, _card_point(game, 6), true)
	game.native_summon.advance(8.0)
	for frame in 10: game._process(1.0 / 60.0)
	# The bottom edge of this minion overlaps the top of an expanded hand card.
	var covered: Vector2 = game.allies[2].pos + Vector2(33, 94)
	var underneath: Dictionary = game.target_at(covered, 0)
	assert(game.native_phone_hand.enlarged and underneath.get("type") == "unit" and game.native_phone_hand.hit_card(covered) > 0)
	var motion := InputEventScreenDrag.new()
	motion.index = 0
	motion.position = game.board_to_screen(covered)
	game._unhandled_input(motion)
	game._process(1.0 / 60.0)
	assert(game.target_feedback.status == "none" and game.hover_unit == -1)
	assert(not game.native_targeting.active.bullseye)
	assert(game.native_highlight.state_audit["unit:%d" % underneath.unit.id].state == 26)
	_touch(game, covered, false)
	assert(not game.pending_battlecry.is_empty())
	_tap(game, covered)
	assert(game.pending_battlecry.is_empty() and game.cards.size() == 10 and game.mana == mana_before)

func _run():
	root.size=Vector2i(1600,900)
	await process_frame
	preload("res://scripts/source_board_camera_policy.gd").qa_phone_platform=true
	var game=load("res://scripts/game.gd").new()
	root.add_child(game)
	game.set_process(false)
	game.cards.clear()
	game.allies.clear()
	game.enemies.clear()
	game.flow.phase="playing"
	game.flow.timeout_pending=false
	game.player_turn=true
	game.busy=false
	game.game_over=false
	game.mana=6
	for key in ["CS2_182","CS2_189","GAME_005","CS2_182"]:game._add_card(key,false)
	game.source_phone_layout.refresh()
	game._update_hand(1.0)
	var hand=game.native_phone_hand
	var drop:Vector2=game.source_phone_layout.snapshot.items.friendly_play.center
	assert(game.play_card(0,drop,0) and game.busy and game.mana==2)
	_tap(game,_card_point(game,1))
	assert(hand.enlarged and game.busy)
	game._update_hand(0.06)
	var before:Vector3=game.cards[1].source_world_position
	_tap(game,Vector2(-1000,-1000))
	assert(not hand.enlarged and game.busy)
	game._update_hand(0.0)
	assert(game.cards[1].source_world_position.is_equal_approx(before))
	_tap(game,_card_point(game,1))
	game._update_hand(0.3)
	assert(hand.enlarged and game.busy)
	var point:=_card_point(game,1)
	_touch(game,point,true)
	assert(hand.browse_only)
	game.native_summon.advance(8.0)
	assert(not game.busy)
	var motion:=InputEventScreenDrag.new()
	motion.index=0
	motion.position=game.get_viewport().get_stretch_transform().affine_inverse()*(game.touch_press_window_pos+Vector2(0,-120))
	game._unhandled_input(motion)
	assert(game._touch_card_grab_allowed(motion.position) and game.drag_index==-1)
	_touch(game,game.screen_to_board(motion.position),false)
	assert(game.mana==2 and game.cards.size()==3 and game.allies.size()==1)
	_touch(game,point,true)
	game._unhandled_input(motion)
	assert(game.drag_index==1)
	_touch(game,game.screen_to_board(motion.position),false,true)
	game._update_hand(0.6)
	assert(game.drag_index==-1 and game.mana==2)

	_tap(game,Vector2(-1000,-1000))
	assert(not hand.enlarged and game.play_card(0,drop,1))
	assert(game.pending_battlecry.releasing)
	_tap(game,_card_point(game,1))
	assert(hand.enlarged and game.pending_battlecry.releasing)
	_touch(game,_card_point(game,1),true)
	game.native_summon.advance(8.0)
	_touch(game,drop,false,true)
	assert(not game.pending_battlecry.is_empty() and not game.pending_battlecry.releasing and game.mana==2)
	_tap(game,Vector2(-1000,-1000))
	assert(game.toast=="请选择战吼目标，或点手牌取消" and not game.pending_battlecry.is_empty())
	_tap(game,_card_point(game,1))
	assert(game.pending_battlecry.is_empty() and game.mana==2 and game.allies.size()==1)
	game._update_hand(0.6)
	assert(game.play_card(0,drop,1) and game.pending_battlecry.releasing)
	# A cancelled board touch also belongs to the entrance animation.
	_touch(game,Vector2(-100,-100),true)
	_touch(game,drop,false,true)
	assert(game.pending_battlecry.releasing and game.mana==2)
	var enemy_hero:Vector2=game.source_phone_layout.snapshot.items.opposing_hero.center
	var hp:int=game.health[1]
	_touch(game,Vector2(-100,-100),true)
	game.native_summon.advance(8.0)
	_touch(game,enemy_hero,false)
	assert(not game.pending_battlecry.is_empty() and not game.pending_battlecry.releasing and game.mana==2)
	assert(game.health[1]==hp and game.allies.size()==1)
	_tap(game,enemy_hero)
	assert(game.pending_battlecry.is_empty() and game.mana==1 and game.allies.size()==2)
	game.native_combat.advance(8.0)
	assert(not game.busy and game.health[1]==hp-1)

	assert(game.play_card(0,drop) and game.busy)
	_tap(game,Vector2(-1000,-1000))
	_tap(game,_card_point(game,0))
	assert(hand.enlarged and game.busy and game.cards.size()==1)
	game.native_combat.advance(8.0)
	assert(not game.busy and game.mana==2)
	_check_covered_battlecry_target(game)
	game.health[1]=0
	game._check_victory()
	assert(game.game_over)
	game.restart_match()
	assert(not game.game_over and not hand.enlarged and hand.enlarging_remaining==0.0)
	assert(hand.touched_slot==-1 and hand.focus==-1 and not hand.restore_enlarged_after_target)
	await root.get_node("SoundManager").shutdown_audio()
	game.queue_free()
	await process_frame
	await process_frame
	print("PHONE_HAND_BROWSE_PASS")
	quit()
