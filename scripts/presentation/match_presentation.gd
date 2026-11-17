extends Node
## The match's authored scene composition. Game rules never create this hierarchy.
## Bind only after the scene has entered the tree; GPU services start on demand.

@export_group("Presentation")
@export var world: Node2D
@export var board: Sprite2D
@export var background_copy: BackBufferCopy
@export var post_spatial: Node2D
@export var overlay: CanvasLayer
@export var hints: Node2D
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
	world.draw.connect(game._draw_world)
	hints.draw.connect(game._draw_fixed_overlay)
	world.position = game.presentation_offset
	hints.position = game.presentation_offset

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
	world.material = world.material.duplicate()
	background_copy.visible = true
	post_spatial.visible = true
	post_spatial.material = transmission.make_composite_material()
	game.spatial_post = post_spatial
	post_spatial.draw.connect(game._draw_post_spatial)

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
