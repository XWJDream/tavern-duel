extends Node

const MATCH_SCENE := "res://main.tscn"
const Timing = preload("res://scripts/native_startup_timing.gd")

@onready var splash = $StartupSplash

var _timing := Timing.new()


func _ready() -> void:
	set_process(false)
	_timing.configure()
	splash.retry.pressed.connect(_load_match)
	_timing.mark("launch_ready")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		await get_tree().process_frame
		_timing.mark("launch_frame_drawn")
	_load_match()


func _load_match() -> void:
	splash.reset_progress()
	splash.show_stage(splash.Stage.LAUNCH)
	_timing.begin("launch_scene_load")
	if ResourceLoader.load_threaded_request(MATCH_SCENE, "PackedScene") != OK:
		_fail_launch()
		return
	set_process(true)
	if DisplayServer.get_name() != "headless" or not Engine.get_write_movie_path().is_empty():
		SoundManager.start_music(0.6)


func _process(_delta: float) -> void:
	var load_progress: Array = []
	var status := ResourceLoader.load_threaded_get_status(MATCH_SCENE, load_progress)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		if not load_progress.is_empty():
			splash.show_stage(splash.Stage.LAUNCH, roundi(float(load_progress[0]) * 100.0), 100, "读取对局资源")
		return
	set_process(false)
	if status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		_fail_launch()
		return
	var match_scene := ResourceLoader.load_threaded_get(MATCH_SCENE) as PackedScene
	if match_scene == null:
		_fail_launch()
		return
	_timing.end("launch_scene_load")
	_timing.mark("launch_handoff")
	if get_tree().change_scene_to_packed(match_scene) != OK:
		_fail_launch()


func _fail_launch() -> void:
	_timing.mark("launch_failed")
	push_error("Could not load %s" % MATCH_SCENE)
	splash.show_launch_error()
