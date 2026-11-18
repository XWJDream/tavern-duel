extends RefCounted
const State = preload("res://scripts/presentation/targeting_view_state.gd")
## Composition boundary: consumes already resolved aim feedback and visual clocks.
var _state := State.new()

func prepare(game: Node) -> State:
 _state.enabled = not is_instance_valid(game.native_targeting)
 if not _state.enabled: return _state
 _state.elapsed = game.elapsed
 var aim := _state.aim
 aim.arrow_visible = game._is_aiming()
 aim.marker_kind = State.Cue.Marker.NONE
 if aim.arrow_visible:
  var status: String = game.target_feedback.get("status", "")
  aim.origin = game._aim_origin()
  aim.endpoint = game.target_feedback.get("pos", game.pointer) if status == "valid" else game.pointer
  aim.arrow_alpha = 1.0
  aim.invalid = status == "invalid"
  aim.locked = status == "valid"
  aim.marker_position = aim.endpoint if aim.locked else game.pointer
  aim.marker_scale = 1.0
  aim.marker_alpha = 1.0
  if aim.locked:
   aim.marker_kind = State.Cue.Marker.RETICLE
  elif aim.invalid:
   aim.marker_kind = State.Cue.Marker.PROHIBITED
   aim.marker_alpha = 0.85
   aim.marker_scale = 1.0 + sin(game.elapsed * 9) * 0.04
 _state.rejections.resize(game.rejections.size())
 for i in game.rejections.size():
  if _state.rejections[i] == null: _state.rejections[i] = State.Cue.new()
  var cue := _state.rejections[i]
  var rejection: Dictionary = game.rejections[i]
  var age: float = 1.0 - rejection.life / rejection.max
  var alpha: float = 1.0 - age
  cue.arrow_visible = rejection.origin != Vector2.ZERO and age < 0.32
  cue.origin = rejection.origin
  cue.endpoint = rejection.origin.lerp(rejection.p, 1.0 - age / 0.32)
  cue.arrow_alpha = alpha * 0.65
  cue.invalid = true
  cue.locked = false
  cue.marker_kind = State.Cue.Marker.PROHIBITED
  cue.marker_position = rejection.p + Vector2(sin(age * 38) * 7 * (1 - age), 0)
  cue.marker_alpha = alpha
  cue.marker_scale = 1.0 + sin(age * PI) * 0.25
 return _state
