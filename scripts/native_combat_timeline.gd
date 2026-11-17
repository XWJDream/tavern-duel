extends RefCounted
## Action-local deadlines and authoritative callbacks. Visual instances never
## own these callbacks and may be replaced independently of the action clock.

var age := 0.0
var _beats: Array[Dictionary] = []
var _next_time := INF
var _cancelled := false
var _on_cancel: Callable

func on_cancel(callback: Callable) -> void:
	_on_cancel = callback

func add(at: float, callback: Callable) -> void:
	_beats.append({"at": at, "callback": callback})
	_next_time = minf(_next_time, at)

func advance(delta: float) -> void:
	age += delta

func next_deadline() -> float:
	return _next_time

func dispatch_through(through := -1, tolerance := 0.0) -> void:
	if _cancelled or age + tolerance < _next_time:
		return
	var limit := _beats.size() if through < 0 else mini(_beats.size(), through)
	for index in range(limit):
		var beat := _beats[index]
		if beat.is_empty() or age + tolerance < float(beat.at):
			continue
		# Consume before invoking the handler so a reentrant cancellation or
		# advance cannot dispatch an authoritative rule callback twice.
		_beats[index] = {}
		var callback: Callable = beat.callback
		if callback.is_valid():
			callback.call()
		if _cancelled:
			return
	_next_time = INF
	for beat in _beats:
		if not beat.is_empty():
			_next_time = minf(_next_time, float(beat.at))

func cancel(notify: bool) -> void:
	if _cancelled:
		return
	_cancelled = true
	_beats.clear()
	_next_time = INF
	var callback := _on_cancel
	_on_cancel = Callable()
	if notify and callback.is_valid():
		callback.call()
