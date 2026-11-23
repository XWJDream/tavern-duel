extends SceneTree
## Check off-grid samples, held endpoints and key boundaries in the shipped libraries.
const Source = preload("res://scripts/native_source_manifest.gd")
const Curves = preload("res://scripts/native_summon_curves.gd")
const Tracks = preload("res://scripts/source_animation_tracks.gd")
const LIBRARIES := ["original_combat_v32", "original_status_v34", "original_summon_v31", "original_death_v35", "original_endgame_v33", "original_opening"]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var sampler := Tracks.new()
	var count := 0
	for library in LIBRARIES:
		var manifest := Source.load_manifest("res://assets/%s/manifest.json" % library)
		var clips := 0
		for clip in manifest.objects.values():
			if clip.type != "AnimationClip":
				continue
			clips += 1
			var tracks := sampler.data_for(clip)
			assert(is_same(tracks, sampler.data_for(clip)))
			for group in Tracks.GROUPS:
				for track in tracks[group]:
					var times := PackedFloat64Array([-1.0, 0.016, 0.371, 2.0, 10.0])
					for key in track.curve.m_Curve:
						times.append(float(key.time))
						times.append(float(key.time) - 0.00001)
					for time in times:
						match group:
							"m_FloatCurves":
								assert(is_equal_approx(track.sampler.scalar(time), Curves.scalar_keys(track.curve.m_Curve, time)))
							"m_RotationCurves":
								assert(track.sampler.rotation(time).is_equal_approx(Curves.quaternion_curve(track.curve, time)))
							_:
								assert(track.sampler.vector(time).is_equal_approx(Curves.vector_curve(track.curve, time)))
					count += 1
		assert(clips > 0)
	print("SOURCE_ANIMATION_TRACKS_PASS ", count)
	quit()
