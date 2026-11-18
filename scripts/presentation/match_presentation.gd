extends Node
const HudState = preload("res://scripts/presentation/match_hud_state.gd")
const MatchHud = preload("res://scripts/presentation/match_hud.gd")
const WorldCanvas = preload("res://scripts/presentation/world_canvas.gd")
const PostSpatialCanvas = preload("res://scripts/presentation/post_spatial_canvas.gd")
const WorldAdapter = preload("res://scripts/presentation/world_state_adapter.gd")
const PostAdapter = preload("res://scripts/presentation/post_spatial_state_adapter.gd")
const CardAdapter = preload("res://scripts/presentation/card_view_adapter.gd")
const CardRenderer = preload("res://scripts/presentation/card_renderer.gd")
const UnitAdapter = preload("res://scripts/presentation/unit_view_adapter.gd")
const UnitRenderer = preload("res://scripts/presentation/unit_renderer.gd")
const TargetAdapter = preload("res://scripts/presentation/targeting_view_adapter.gd")
const TargetRenderer = preload("res://scripts/presentation/targeting_renderer.gd")
var _hud_state := HudState.new()
var _world_adapter := WorldAdapter.new()
var _post_adapter := PostAdapter.new()
var _card_adapter := CardAdapter.new()
var _card_renderer := CardRenderer.new()
var _unit_adapter := UnitAdapter.new()
var _unit_renderer := UnitRenderer.new()
var _target_adapter := TargetAdapter.new()
var _target_renderer := TargetRenderer.new()
var _tooltip_key: Array = []
## The match's authored scene composition. Game rules never create this hierarchy.
## Bind only after the scene has entered the tree; GPU services start on demand.

@export_group("Presentation")
@export var world: WorldCanvas
@export var board: Sprite2D
@export var background_copy: BackBufferCopy
@export var post_spatial: PostSpatialCanvas
@export var overlay: CanvasLayer
@export var hints: Node2D
@export var hud: MatchHud
@export var cursor: Sprite2D
@export var loading_error: CanvasLayer
@export var error_text: Label
@export_group("Layout")
@export var player_hero: Marker2D
@export var enemy_hero: Marker2D
@export var hero_power: Marker2D
@export var friendly_row: Marker2D
@export var enemy_row: Marker2D
@export var play_area := Rect2(300, 420, 1000, 200)
@export_group("Fonts")
@export var body_font: Font
@export var title_font: Font
@export var stat_font: Font
@export_group("Controllers")
@export var layout: Node
@export var board_bridge: Node
@export var flow_audio: Node
@export var actors_view: SubViewport
@export var actors: Node3D
@export var transmission: Node
@export var turn_banner: Node
@export var turn_ui: Node
@export var summon: Node
@export var combat: Node
@export var damage: Node
@export var death: Node
@export var endgame: Node
@export var targeting: Node
@export var status: Node
@export var highlight: Node
@export var screen_effects: Node
@export var rope: Node

func bind(game: Node) -> void:
	game.world_canvas = world
	game.fixed_layer = overlay
	game.fixed_canvas = hints
	game.board_sprite = board
	game.original_board_bridge = board_bridge
	game.source_phone_layout = layout
	game.font = body_font
	game.title_font = title_font
	game.stat_font = stat_font
	game.PLAYER_HERO = player_hero.position
	game.ENEMY_HERO = enemy_hero.position
	game.POWER_POS = hero_power.position
	game.FRIEND_Y = friendly_row.position.y
	game.ENEMY_Y = enemy_row.position.y
	game.PLAY_RECT = play_area

func connect_canvases(game: Node) -> void:
	# The composition boundary resolves match facts into synchronous view data.
	# Actor painters receive an explicit target and never mutate game.draw_target.
	world.primitives = game.draw_primitives
	post_spatial.primitives = game.draw_primitives
	post_spatial.effects = game.transient_effects
	world.view_requested.connect(_update_world_view.bind(game))
	post_spatial.view_requested.connect(_update_post_view.bind(game))
	world.hooks.turn_ui = func(target: CanvasItem):
		game.draw_target = target
		game.flow.visuals.draw_button()
		game.flow.draw_rope()
	world.hooks.staged_ground_shadows = _draw_staged_shadows.bind(game)
	world.hooks.unit = _draw_unit.bind(game)
	world.hooks.hand_underlay = _draw_hand_shadows.bind(game)
	world.hooks.post_spatial = post_spatial.draw_to
	post_spatial.hooks.unit_status = _draw_unit_status.bind(game)
	post_spatial.hooks.staged_cards = _draw_staged_cards.bind(game)
	post_spatial.hooks.card = _draw_card.bind(game)
	post_spatial.hooks.hover_type_label = _draw_hover_label.bind(game)
	post_spatial.hooks.targeting = _draw_targeting.bind(game)
	post_spatial.hooks.flow_ui = func(target: CanvasItem):
		game.draw_target = target
		game.flow.draw_ui()
	world.position = game.presentation_offset
	hints.position = game.presentation_offset

func _draw_card(target: CanvasItem, card: Dictionary, index: int, game: Node) -> void:
	_card_renderer.draw_card(target, _card_adapter.prepare(game, card, index), game.draw_primitives, game.get_draw_resources())

func _draw_hover_label(target: CanvasItem, game: Node) -> void:
	_card_renderer.draw_hover_label(target, _card_adapter.prepare_hover(game), game.draw_primitives, game.get_draw_resources())

func _draw_staged_cards(target: CanvasItem, game: Node) -> void:
	for card in game.staged_cards:
		_card_renderer.draw_staged(target, _card_adapter.prepare_staged(game, card), game.draw_primitives, game.get_draw_resources())

func _draw_staged_shadows(target: CanvasItem, game: Node) -> void:
	if game.source_projection != null: return
	for card in game.staged_cards:
		if card.phase in ["card", "outline"]:
			game.shadow_renderer.draw_card(target, card, game.card_geometry, game.shake_offset)

func _draw_hand_shadows(target: CanvasItem, game: Node) -> void:
	if game.source_projection != null: return
	game.shadow_renderer.draw_hand(target, game.cards, game.pending_battlecry.get("index", -1), game.drag_index, game.card_geometry, game.shake_offset)

func _draw_unit(target: CanvasItem, unit: Dictionary, game: Node) -> void:
	var view = _unit_adapter.prepare(game, unit)
	if view.body_visible:
		game.shadow_renderer.draw_unit(target, unit, game.card_geometry, game.draw_primitives, game.shake_offset, game.unit_shadow_mesh_enabled)
	_unit_renderer.render_unit(target, view, game.draw_primitives, game.get_draw_resources())

func _draw_unit_status(target: CanvasItem, unit: Dictionary, game: Node) -> void:
	_unit_renderer.render_status(target, _unit_adapter.prepare(game, unit), game.draw_primitives, game.get_draw_resources())

func _draw_targeting(target: CanvasItem, game: Node) -> void:
	_target_renderer.draw(target, _target_adapter.prepare(game))

func setup_turn_ui(game: Node) -> void:
	game.native_turn_banner = turn_banner
	game.native_turn_ui = turn_ui
	turn_banner.process_mode = Node.PROCESS_MODE_INHERIT
	turn_ui.process_mode = Node.PROCESS_MODE_INHERIT
	turn_banner.setup(game)
	turn_ui.setup(game)

func setup_spatial(game: Node) -> void:
	game.spatial_view = actors_view
	game.spatial_scene = actors
	actors_view.size = game.board_render_target_size if game.source_projection != null else game.render_target_size
	actors_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	actors.setup(game, Vector2i(int(game.W), int(game.H)))
	game.native_transmission = transmission
	transmission.setup(actors_view, actors)
	background_copy.visible = true
	post_spatial.visible = true
	post_spatial.material = transmission.make_composite_material()
	game.spatial_post = post_spatial

func setup_effects(game: Node) -> void:
	game.native_summon = summon
	game.native_combat = combat
	game.native_damage = damage
	game.native_death = death
	game.native_endgame = endgame
	game.native_targeting = targeting
	game.native_status = status
	game.native_highlight = highlight
	for effect in [summon, combat, damage, death, endgame, targeting, status, highlight]:
		effect.setup(game)
	game.combat_replay.setup(game)
	if not game.headless:
		game.native_screen_effects = screen_effects
		screen_effects.setup(game, combat.assets)
	if bool(ProjectSettings.get_setting("native_rope/enabled", false)):
		game.native_rope_host = rope
		rope.setup(game)

func show_loading_error(message: String, font: Font) -> void:
	loading_error.visible = true
	error_text.text = "加载未完成\n\n" + message + "\n\n对局尚未开始。按 Esc 退出。"
	if font != null:
		error_text.add_theme_font_override("font", font)

func update_cursor(game: Node) -> void:
	cursor.visible = not game.headless and not game.touch_input_active and not game._is_aiming()
	if not cursor.visible:
		return
	var key := "hearthstone-grab" if game.drag_index >= 0 else ("hearthstone-click" if game.mouse_down else "hearthstone-cursor")
	cursor.texture = game.classic_ui[key]
	cursor.scale = Vector2(32, 32) / cursor.texture.get_size()
	# Sprite offset is in texture pixels; keep the authored logical hotspot.
	cursor.offset = Vector2(-10, -2) / cursor.scale
	cursor.position = (game.board_to_screen(game.pointer) if game.scripted_pointer or game.demo_mode else game.screen_pointer) - game.presentation_offset

func update_frame(game: Node) -> void:
	world.queue_redraw()
	post_spatial.queue_redraw()
	update_hud(game)

func _update_world_view(game: Node) -> void:
	# Tween/async work may run after _process; sample at the original draw boundary.
	world.view = _world_adapter.update(game, game.get_draw_resources())

func _update_post_view(game: Node) -> void:
	post_spatial.resources = game.get_draw_resources()
	post_spatial.view = _post_adapter.update(game)

func update_hud(game: Node) -> void:
	# This adapter translates match facts into presentation-only data. The HUD
	# never receives a game, rule object, card instance or gameplay callback.
	_hud_state.canvas_size = game.presentation_size
	_hud_state.presentation_offset = game.presentation_offset
	_hud_state.toast_visible = game.toast_time > 0.0
	_hud_state.toast_text = game.toast
	_hud_state.caption_text = game.demo_caption
	_hud_state.result_visible = game.game_over and not game.combat_replay.playing and not is_instance_valid(game.native_endgame)
	_hud_state.result_title = "平局" if game.game_tied else ("胜利！" if game.won else "对局结束")
	_hud_state.phone_names_visible = game.source_projection != null
	_hud_state.desktop_names_visible = not _hud_state.phone_names_visible
	_hud_state.friendly_name = "HexFrog" if game.reference_fixture else "旅店法师"
	_hud_state.opponent_name = "Gnomepunter" if game.reference_fixture else "酒馆老友"
	_hud_state.names_use_serif = game.reference_fixture
	_hud_state.wide_nameplates = game.reference_fixture
	_hud_state.phone_name_mode = ""
	if game.flow != null:
		if game.flow.phase in ["intro", "deal", "mulligan", "replace"] and not game.game_over:
			_hud_state.phone_name_mode = "mulligan"
		elif game.flow.phase in ["coin", "gather", "playing"]:
			_hud_state.phone_name_mode = "gameplay"
	_hud_state.tooltip_visible = false
	if game.hover_unit >= 0 and not game._is_aiming() and game.drag_index < 0:
		var unit: Dictionary = game.unit_by_id(game.hover_unit)
		if not unit.is_empty():
			var definition: Dictionary = game.definitions[unit.key]
			var key: Array = [definition.name, definition.cost, definition.atk, definition.hp, definition.desc, definition.card_id]
			if key != _tooltip_key:
				_tooltip_key = key.duplicate(true)
				_hud_state.tooltip_title = definition.name
				_hud_state.tooltip_lines = PackedStringArray(["%d费  %d攻 / %d生命" % [definition.cost, definition.atk, definition.hp]])
				for line in definition.desc: _hud_state.tooltip_lines.append(line)
				_hud_state.tooltip_lines.append(definition.card_id)
			_hud_state.tooltip_visible = true
	hud.apply_state(_hud_state)
	update_cursor(game)
