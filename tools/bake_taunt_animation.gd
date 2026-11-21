extends SceneTree
## Regenerate with Godot --headless --path . --script tools/bake_taunt_animation.gd.

const Curves = preload("res://scripts/native_summon_curves.gd")
const Assets = preload("res://scripts/native_state_assets.gd")
const OUTPUT := "res://resources/animations/taunt_death.res"
const FPS := 480.0

func _initialize() -> void:
	var assets := Assets.new()
	assets.setup(null, "res://assets/original_status_v34/")
	var clip: Dictionary = assets.clips["Take 001"].data
	assert(clip.get("m_FloatCurves", []).is_empty() and clip.get("m_Events", []).is_empty())
	var animation := Animation.new()
	var length := 0.0
	for kind in ["m_PositionCurves", "m_RotationCurves", "m_ScaleCurves"]:
		for source in clip[kind]:
			var keys: Array = source.curve.m_Curve
			var last := float(keys[-1].time)
			length = maxf(length, last)
			var type: Animation.TrackType = {
				"m_PositionCurves": Animation.TYPE_POSITION_3D,
				"m_RotationCurves": Animation.TYPE_ROTATION_3D,
				"m_ScaleCurves": Animation.TYPE_SCALE_3D,
			}[kind]
			var track := animation.add_track(type)
			animation.track_set_path(track, NodePath(source.path))
			for frame in range(ceili(last * FPS) + 1):
				var time := minf(float(frame) / FPS, last)
				match type:
					Animation.TYPE_POSITION_3D:
						animation.position_track_insert_key(track, time, Curves.vector_curve(source.curve, time))
					Animation.TYPE_ROTATION_3D:
						animation.rotation_track_insert_key(track, time, Curves.quaternion_curve(source.curve, time))
					Animation.TYPE_SCALE_3D:
						animation.scale_track_insert_key(track, time, Curves.vector_curve(source.curve, time, Vector3.ONE))
	assert(animation.get_track_count() == 36 and length > 0.0)
	animation.length = length
	animation.step = 1.0 / FPS
	var library := AnimationLibrary.new()
	library.add_animation(&"death", animation)
	var error := ResourceSaver.save(library, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	if error != OK:
		push_error("Could not save taunt animation: %s" % error_string(error))
	else:
		print("Taunt death: %d tracks, %.3f seconds" % [animation.get_track_count(), animation.length])
	quit(error)
