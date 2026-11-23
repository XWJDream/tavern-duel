extends Node
## Match the Android game surface's requested cadence to the game's frame cap.

signal request_finished(status: StringName)

const TARGET_HZ := 60.0
const SLOW_FRAME_USEC := 1_200_000.0 / TARGET_HZ
const REQUEST_TIMEOUT_MSEC := 2000
const RETRY_SECONDS := 0.1
const FRAME_RATE_COMPATIBILITY_DEFAULT := 0

var status := &"idle"
var applied: bool:
	get: return status == &"applied"

var _serial := 0
var _deadline_msec := 0
var _surface_class := ""
var _match_view: SubViewport
var _power_manager: Object
var _thermal_status := 0
var _level := 0
var _last_frame_us := 0
var _window_start_us := 0
var _frames := 0
var _slow := 0
var _recovery_windows := 0
const MATCH_SCALES := [1.0, 0.88, 0.77]


static func supported() -> bool:
	if not OS.has_feature("android"):
		return false
	if not Engine.has_singleton("AndroidRuntime") or not Engine.has_singleton("JavaClassWrapper"):
		return false
	var java := Engine.get_singleton("JavaClassWrapper")
	var version = java.wrap("android.os.Build$VERSION")
	if version == null or int(version.SDK_INT) < 30:
		return false
	var runtime := Engine.get_singleton("AndroidRuntime")
	var activity = runtime.getActivity()
	var manager = activity.getWindowManager() if activity != null else null
	var display = manager.getDefaultDisplay() if manager != null else null
	if display == null:
		return false
	var active_mode = display.getMode()
	var modes = display.getSupportedModes()
	if active_mode == null or not modes is Array:
		return false
	var width: int = active_mode.getPhysicalWidth()
	var height: int = active_mode.getPhysicalHeight()
	for mode in modes:
		if mode != null and float(mode.getRefreshRate()) >= TARGET_HZ - 1.0 \
				and int(mode.getPhysicalWidth()) == width and int(mode.getPhysicalHeight()) == height:
			return true
	return false


func _ready() -> void:
	set_process(false)
	get_window().size_changed.connect(_reapply)
	if supported():
		ensure_requested()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_reapply()


func ensure_requested() -> bool:
	if status == &"idle":
		_begin_attempts()
	return status != &"pending"


func get_audit() -> Dictionary:
	return {
		"effects_profile": "full",
		"target_fps": TARGET_HZ,
		"requested_hz": TARGET_HZ,
		"engine_cap": Engine.max_fps,
		"status": str(status),
		"surface_class": _surface_class,
		"match_3d_scale": _match_view.scaling_3d_scale if is_instance_valid(_match_view) else 1.0,
		"thermal_status": _thermal_status,
	}

func bind_match_view(view: SubViewport) -> void:
	if not supported() or not is_instance_valid(view): return
	_match_view = view
	var activity = Engine.get_singleton("AndroidRuntime").getActivity()
	_power_manager = activity.getSystemService("power") if activity != null else null
	_last_frame_us = 0
	_window_start_us = 0
	_frames = 0
	_slow = 0
	_level = 0
	_recovery_windows = 0
	set_process(true)

func _process(_dt: float) -> void:
	if not is_instance_valid(_match_view):
		set_process(false)
		return
	var now := Time.get_ticks_usec()
	var elapsed := now - _last_frame_us
	_last_frame_us = now
	if _window_start_us == 0 or elapsed > 500000:
		_window_start_us = now
		_frames = 0
		_slow = 0
		return
	_frames += 1
	if elapsed > SLOW_FRAME_USEC: _slow += 1
	if now - _window_start_us < 3000000: return
	if _power_manager != null: _thermal_status = _power_manager.getCurrentThermalStatus()
	var miss_ratio := float(_slow) / _frames
	var thermal_level := 2 if _thermal_status >= 2 else (1 if _thermal_status == 1 else 0)
	# Isolated effect stalls should not resize render buffers. Recover slowly
	# so a short quiet phase between plays doesn't undo the preceding adjustment.
	if _level < thermal_level or miss_ratio > 0.08:
		_level = mini(_level + 1, MATCH_SCALES.size() - 1)
		_recovery_windows = 0
	elif miss_ratio < 0.015 and _level > thermal_level:
		_recovery_windows += 1
		if _recovery_windows >= 4:
			_level -= 1
			_recovery_windows = 0
	else:
		_recovery_windows = 0
	# Preserve readable world-space hand and mana text on small displays. The
	# board's output texture, root canvas, picking and card bake targets stay full size.
	var floor_scale := minf(1.0, 900.0 / maxi(1, _match_view.size.y))
	var next_scale := maxf(MATCH_SCALES[_level], floor_scale)
	if not is_equal_approx(_match_view.scaling_3d_scale, next_scale):
		_match_view.scaling_3d_scale = next_scale
	_window_start_us = now
	_frames = 0
	_slow = 0


func _reapply() -> void:
	if status != &"idle" and status != &"pending" and status != &"unsupported":
		_begin_attempts.call_deferred()


func _begin_attempts() -> void:
	if status == &"pending" or not is_inside_tree():
		return
	_serial += 1
	_deadline_msec = Time.get_ticks_msec() + REQUEST_TIMEOUT_MSEC
	_surface_class = ""
	status = &"pending"
	get_tree().create_timer(REQUEST_TIMEOUT_MSEC / 1000.0, true, false, true).timeout.connect(
		_finish.bind(_serial, &"timeout"))
	_post_attempt(_serial)


func _post_attempt(serial: int) -> void:
	if serial != _serial or status != &"pending" or not is_inside_tree():
		return
	if Time.get_ticks_msec() >= _deadline_msec:
		_finish(serial, &"timeout")
		return
	if not OS.has_feature("android") or not Engine.has_singleton("AndroidRuntime") \
			or not Engine.has_singleton("JavaClassWrapper"):
		_finish(serial, &"unsupported")
		return
	var runtime := Engine.get_singleton("AndroidRuntime")
	var activity = runtime.getActivity()
	if activity == null:
		_retry(serial)
		return
	var callback := _set_rate_on_ui_thread.bind(activity, serial, _deadline_msec)
	var runnable = runtime.createRunnableFromGodotCallable(callback)
	if runnable == null:
		_finish(serial, &"no_runtime")
		return
	activity.runOnUiThread(runnable)


func _set_rate_on_ui_thread(activity: Object, serial: int, deadline_msec: int) -> void:
	if Time.get_ticks_msec() >= deadline_msec:
		return
	var godot = activity.getGodot()
	var render_view = godot.getRenderView() if godot != null else null
	var view = render_view.getView() if render_view != null else null
	var holder = view.getHolder() if view != null else null
	var surface = holder.getSurface() if holder != null else null
	if surface == null or not surface.isValid():
		_retry.call_deferred(serial)
		return
	var surface_class: String = view.get_java_class().get_java_class_name()
	if Time.get_ticks_msec() >= deadline_msec:
		return
	surface.setFrameRate(TARGET_HZ, FRAME_RATE_COMPATIBILITY_DEFAULT)
	var java := Engine.get_singleton("JavaClassWrapper")
	var result := &"applied" if java.get_exception() == null else &"java_exception"
	_finish.call_deferred(serial, result, surface_class)


func _retry(serial: int) -> void:
	if serial == _serial and status == &"pending" and is_inside_tree():
		get_tree().create_timer(RETRY_SECONDS, true, false, true).timeout.connect(_post_attempt.bind(serial))


func _finish(serial: int, result: StringName, surface_class := "") -> void:
	if serial != _serial or status != &"pending":
		return
	status = result
	_surface_class = surface_class
	request_finished.emit(status)
