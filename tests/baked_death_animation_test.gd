extends SceneTree

const Assets = preload("res://scripts/native_state_assets.gd")
const StatusEffects = preload("res://scripts/native_status_effects.gd")
const DEBRIS = preload("res://resources/animations/minion_debris.res")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var tracks: Dictionary = DEBRIS.get_meta(&"tracks")
	assert(tracks.size() == 4 and DEBRIS.get_meta(&"fps") == 60)
	for track in tracks.values():
		assert(track.variants.size() == 3)
		for clip in track.variants:
			assert(clip.frames.size() == clip.live.size() and clip.live[0] > 0 and clip.live[-1] == 0)
			assert(clip.frames[0].get_surface_count() == 1 and clip.frames[-1] == null)
			assert(clip.dust.size() == clip.live[0])
			for frame in range(1, clip.live.size()):
				assert(clip.live[frame] <= clip.live[frame - 1], "Expired debris reappeared in seed %d at frame %d" % [clip.seed, frame])
			var last := 0.0
			for event in clip.dust:
				assert(event.w >= last and event.w < 1.5)
				last = event.w
	var assets := Assets.new()
	assets.setup(null, "res://assets/original_status_v34/")
	var holder := Node3D.new()
	root.add_child(holder)
	var expected: Dictionary = assets.instantiate(StatusEffects.TAUNT_DEATH_ROOT, holder)
	var actual: Dictionary = assets.instantiate(StatusEffects.TAUNT_DEATH_ROOT, holder)
	var player := AnimationPlayer.new()
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.add_animation_library(&"", StatusEffects.TAUNT_DEATH_LIBRARY)
	actual.root.add_child(player)
	player.play(&"death")
	# Check held endpoints and a dense set of off-grid seeks against the source clip.
	var times := [0.0, 1.6, 0.0]
	for frame in range(91):
		times.append((float(frame) + 0.25) / 60.0)
	for time in times:
		assets.sample_clip(expected, StatusEffects.TAUNT_DEATH_CLIP, time)
		player.seek(time, true, true)
		for path in expected.paths:
			var reference: Node3D = expected.paths[path]
			var baked: Node3D = actual.paths[path]
			assert(reference.position.distance_to(baked.position) < 0.002, "taunt position %s at %s" % [path, time])
			assert(reference.scale.distance_to(baked.scale) < 0.002, "taunt scale %s at %s" % [path, time])
			assert(absf(reference.quaternion.dot(baked.quaternion)) > 0.9999, "taunt rotation %s at %s" % [path, time])
	holder.free()
	print("BAKED_DEATH_ANIMATION_PASS")
	quit()
