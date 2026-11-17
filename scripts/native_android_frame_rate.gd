extends Node
## Request the high-refresh cadence on the actual Android game surface.

signal request_finished(status: StringName)

const REQUEST_HZ := 120.0
const MIN_SUPPORTED_HZ := 119.0
const REQUEST_TIMEOUT_MSEC := 2000
const RETRY_SECONDS := 0.1
const FRAME_RATE_COMPATIBILITY_DEFAULT := 0

var status := &"idle"
var applied: bool:
	get: return status == &"applied"

var _serial := 0
var _deadline_msec := 0
var _surface_class := ""


static func supported() -> bool:
	if not OS.has_feature("android") or RenderingServer.get_current_rendering_method() != "gl_compatibility":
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
		if mode != null and float(mode.getRefreshRate()) >= MIN_SUPPORTED_HZ \
				and int(mode.getPhysicalWidth()) == width and int(mode.getPhysicalHeight()) == height:
			return true
	return false


func _ready() -> void:
	get_window().size_changed.connect(_reapply)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_reapply()


func ensure_requested() -> bool:
	if status == &"idle":
		_begin_attempts()
	return status != &"pending"


func get_audit() -> Dictionary:
	return {
		"requested_hz": REQUEST_HZ,
		"status": str(status),
		"surface_class": _surface_class,
	}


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
	surface.setFrameRate(REQUEST_HZ, FRAME_RATE_COMPATIBILITY_DEFAULT)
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
