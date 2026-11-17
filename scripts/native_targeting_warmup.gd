extends RefCounted
## Submit the production reticle to both spatial targets behind the loading canvas.

const SETTING := "render_quality/targeting_shader_warmup"
const FxQuality = preload("res://scripts/native_fx_quality.gd")

var wall_usec := 0
var completed_batches := 0
var _game: Node
var _started_usec := 0
var _draw_callback := Callable()
var _finished := false

static func enabled() -> bool:
	if not (OS.has_feature("macos") or OS.has_feature("android")):
		return false
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return false
	var args := OS.get_cmdline_user_args()
	var configured := ProjectSettings.has_setting(SETTING) and bool(ProjectSettings.get_setting_with_override(SETTING))
	return not args.has("--skip-targeting-shader-warmup") and (configured or args.has("--targeting-shader-warmup"))

func advance(game: Node) -> bool:
	if _finished:
		return true
	if _draw_callback.is_valid():
		return false
	if not game.native_initial_loading or not is_instance_valid(game.world_canvas) or game.world_canvas.visible \
			or not is_instance_valid(game.spatial_scene) \
			or not is_instance_valid(game.native_targeting) or not is_instance_valid(game.spatial_scene.camera):
		_finished = true
		return true
	_started_usec = Time.get_ticks_usec()
	if not game.native_targeting.stage_shader_warmup(game.spatial_scene.camera):
		_finished = true
		return true
	_game = game
	if FxQuality.android_reduced() and is_instance_valid(game.native_highlight):
		game.native_highlight.stage_enemy_hero_hover_warmup()
	game.sync_transmission()
	_draw_callback = _on_drawn
	RenderingServer.frame_post_draw.connect(_draw_callback, Object.CONNECT_ONE_SHOT | Object.CONNECT_DEFERRED)
	return false

func cancel() -> void:
	_finished = true
	if _draw_callback.is_valid() and RenderingServer.frame_post_draw.is_connected(_draw_callback):
		RenderingServer.frame_post_draw.disconnect(_draw_callback)
	_draw_callback = Callable()
	_hide_reticle()

func _on_drawn() -> void:
	_draw_callback = Callable()
	if _finished or not is_instance_valid(_game):
		return
	_finished = true
	completed_batches = 1
	wall_usec = Time.get_ticks_usec() - _started_usec
	_game.native_startup_timing.mark("targeting_shader_warmup_drawn", {
		"wall_usec": wall_usec,
		"links": _game.native_targeting.links.size(),
		"color_draw_calls": _game.spatial_view.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		"transmission_draw_calls": _game.transmission_draw_calls(),
	})
	_hide_reticle()

func _hide_reticle() -> void:
	if not is_instance_valid(_game):
		return
	if is_instance_valid(_game.native_targeting):
		_game.native_targeting.hide_shader_warmup()
	if FxQuality.android_reduced() and is_instance_valid(_game.native_highlight):
		_game.native_highlight.hide_enemy_hero_hover_warmup()
	if _game.is_inside_tree():
		_game.sync_transmission()
	_game = null
