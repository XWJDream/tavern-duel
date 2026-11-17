extends RefCounted
## Touch a full hand through the normal input handler in the production scene.

const CARD := "CS2_029"
const GESTURE_FRAMES := 40
const PASSES := ["first", "repeat"]

enum Step { SETUP, WAIT_READY, WAIT_EXPANDED, PREVIEW, PICK_UP, AIM, RETURN }

var case_results: Array[Dictionary] = []
var _game: Node
var _step := Step.SETUP
var _frame := 0
var _pass_index := 0
var _press := Vector2.ZERO
var _initial_slot := -1
var _preview_slide_distance := 0.0
var _preview_changed := false
var _aim_valid := false
var _state_before := ""
var _event_offset := 0

func setup(game: Node) -> void:
	_game = game

func advance(benchmark: Node) -> void:
	match _step:
		Step.SETUP:
			benchmark.phase = "hand_fixture_setup"
			if not is_instance_valid(_game.original_board_bridge.probe):
				return
			if not _game._phone_hand_enabled() or not _game.native_phone_hand.mini_hand_play_enabled:
				benchmark.result = "hand_fixture_unavailable"
				return
			_game.flow.finish_opening()
			_game.cards.clear()
			for index in range(10):
				_game._add_card(CARD, false)
			_game.mana = 10
			_game.max_mana = 10
			_state_before = _state_hash()
			_step = Step.WAIT_READY
		Step.WAIT_READY:
			if not _game.player_turn or _game.busy or not _game.flow.accepts_actions() or _game.banner_time > 0.0:
				return
			_press = _visible_card_position()
			if not _press.is_finite():
				benchmark.result = "hand_fixture_no_collapsed_hit"
				return
			benchmark.phase = "hand_expand"
			var now := Time.get_ticks_usec()
			_touch(_press, true)
			_touch(_press, false)
			_game.scripted_pointer = false
			benchmark._mark_action("hand_expand", "", now, false)
			if not _game.native_phone_hand.enlarged:
				benchmark.result = "hand_fixture_expand_rejected"
			_step = Step.WAIT_EXPANDED
		Step.WAIT_EXPANDED:
			if _game.native_phone_hand.enlarging_remaining > 0.0:
				return
			_press = _visible_card_position()
			if not _press.is_finite():
				benchmark.result = "hand_fixture_no_expanded_hit"
				return
			benchmark.phase = "hand_preview"
			var now := Time.get_ticks_usec()
			_touch(_press, true)
			benchmark._mark_action("hand_preview", CARD, now, false)
			_initial_slot = _game.pressed_card
			var direction := 1.0 if _initial_slot < 5 else -1.0
			var stretch_x: float = _game.get_viewport().get_stretch_transform().x.x
			var width: float = _game.native_phone_hand.card_width_window(_game.cards.size()) / stretch_x
			_preview_slide_distance = direction * width * 2.5
			_frame = 0
			_step = Step.PREVIEW
		Step.PREVIEW:
			_drag(_press + Vector2(_preview_slide_distance * sin(PI * _frame / GESTURE_FRAMES), 0.0))
			_preview_changed = _preview_changed or (_game.pressed_card >= 0 and _game.pressed_card != _initial_slot)
			_frame += 1
			if _frame < GESTURE_FRAMES:
				return
			_touch(_press, false)
			if not _preview_changed or _game.drag_index >= 0:
				benchmark.result = "hand_fixture_preview_mismatch"
				return
			_step = Step.PICK_UP
		Step.PICK_UP:
			_begin_aim(benchmark)
		Step.AIM:
			_advance_aim(benchmark)
		Step.RETURN:
			_observe_return(benchmark)

func _visible_card_position() -> Vector2:
	var hand = _game.native_phone_hand
	var visible: Rect2 = _game.get_viewport().get_visible_rect()
	for index in [4, 5, 3, 6, 2, 7, 1, 8, 0, 9]:
		var pose: Dictionary = hand.source_pose(index, _game.cards.size())
		var corners: PackedVector2Array = hand.card_polygon(pose, "spell")
		for height in [0.35, 0.15, 0.55, 0.75]:
			var point := ((corners[0] + corners[1]) * 0.5).lerp((corners[2] + corners[3]) * 0.5, height)
			var screen: Vector2 = _game.board_to_screen(point)
			if visible.has_point(screen) and hand.hit_card(point) >= 0:
				return screen
	return Vector2.INF

func _begin_aim(benchmark: Node) -> void:
	_press = _visible_card_position()
	if not _press.is_finite():
		benchmark.result = "hand_fixture_no_drag_hit"
		return
	benchmark.phase = "hand_aim_" + PASSES[_pass_index]
	_event_offset = _game.event_trace.size()
	var now := Time.get_ticks_usec()
	_touch(_press, true)
	_drag(_game.board_to_screen(_game.source_phone_layout.snapshot.items.friendly_play.center))
	benchmark._mark_action("hand_pick_up", CARD, now, false)
	if _game.drag_index < 0:
		benchmark.result = "hand_fixture_grab_rejected"
		return
	_frame = 0
	_aim_valid = false
	_step = Step.AIM

func _advance_aim(benchmark: Node) -> void:
	var target: Vector2 = _game.source_phone_layout.snapshot.items.opposing_hero.center
	_aim_valid = _aim_valid or (_game.spell_aim_latched and _game.target_feedback.get("status", "") == "valid")
	if _frame < GESTURE_FRAMES:
		_drag(_game.board_to_screen(target + Vector2(sin(TAU * _frame / GESTURE_FRAMES) * 20.0, 0.0)))
		_frame += 1
		return
	if not _aim_valid:
		benchmark.result = "hand_fixture_never_aimed_at_target"
		return
	benchmark.phase = "hand_return_" + PASSES[_pass_index]
	var now := Time.get_ticks_usec()
	_touch(_game.board_to_screen(target), false, true)
	benchmark._mark_action("hand_cancel", CARD, now, false)
	_step = Step.RETURN

func _observe_return(benchmark: Node) -> void:
	if _game.native_phone_hand.enlarging_remaining > 0.0 or _game.cards.any(func(card): return card.get("returning", false)):
		return
	var expected := ["card_pickup", "spell_aim_begin", "card_cancel_return", "interaction_cancel"]
	var events: Array = _game.event_trace.slice(_event_offset).map(func(entry): return entry.event)
	events = events.filter(func(event): return event in expected)
	if events != expected or _game.drag_index >= 0 or _game.active_touch_index >= 0 or _game.spell_aim_latched or not _game.native_phone_hand.enlarged or _state_hash() != _state_before:
		benchmark.result = "hand_fixture_cancel_mismatch"
		return
	case_results.append({
		"case": "hand_gestures_" + PASSES[_pass_index], "card": CARD, "count": _game.cards.size(),
		"preview_changed": _preview_changed, "aim_valid": _aim_valid, "events": events,
		"state_sha256": _state_before,
	})
	if _pass_index == PASSES.size() - 1:
		benchmark.result = "completed"
		return
	_pass_index += 1
	_step = Step.PICK_UP

func _state_hash() -> String:
	return JSON.stringify({
		"hand": _game.cards.map(func(card): return [card.key, card.source_presentation_id]),
		"deck": _game.deck, "health": _game.health, "mana": _game.mana, "turn": _game.turn,
	}).sha256_text()

func _touch(position: Vector2, pressed: bool, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.position = position
	event.pressed = pressed
	event.canceled = canceled
	_game.get_viewport().push_input(event, true)

func _drag(position: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.position = position
	_game.get_viewport().push_input(event, true)
