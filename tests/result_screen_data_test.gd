extends SceneTree

const Assets = preload("res://scripts/native_endgame_assets.gd")
const Screen = preload("res://scripts/native_endgame_screen.gd")
const Endgame = preload("res://scripts/native_endgame.gd")
const BackgroundPasses = preload("res://scripts/native_endgame_background_passes.gd")
const ParticlePlayer = preload("res://scripts/native_combat_particles.gd")

class DeferredEndgame extends Endgame:
	var steps := 0
	var starts := 0

	func advance_preparation() -> bool:
		steps += 1
		_initial_preparation_pending = steps < 2
		return not _initial_preparation_pending

	func _activate_heroes() -> void:
		starts += 1

class CountedAssets extends Assets:
	var built := 0
	var slowest_node := {}
	var slowest_texture := {}
	var slowest_mesh := {}

	func _build_node(key: String, parent: Node3D, path: String, state: Dictionary, allowed: Array, queued_children: Variant=null):
		built += 1
		var started := Time.get_ticks_usec()
		slowest_texture = {}
		slowest_mesh = {}
		super._build_node(key, parent, path, state, allowed, queued_children)
		var usec := Time.get_ticks_usec() - started
		if usec > slowest_node.get("usec", 0):
			slowest_node = {"path":path,"usec":usec,"texture":slowest_texture,"mesh":slowest_mesh}

	func load_texture(key: String) -> Texture2D:
		var started := Time.get_ticks_usec()
		var texture := super.load_texture(key)
		var usec := Time.get_ticks_usec() - started
		if usec > slowest_texture.get("usec", 0):
			slowest_texture = {"name":objects.get(key, {}).get("name", key),"usec":usec}
		return texture

	func geometry(key: String) -> ArrayMesh:
		var started := Time.get_ticks_usec()
		var mesh := super.geometry(key)
		var usec := Time.get_ticks_usec() - started
		if usec > slowest_mesh.get("usec", 0):
			slowest_mesh = {"name":objects.get(key, {}).get("name", key),"usec":usec}
		return mesh

class Board extends Node3D:
	var camera := Camera3D.new()

	func screen_to_world(_point: Vector2, _depth: float) -> Vector3:
		return Vector3.ZERO

class Host extends Node:
	const PLAYER_HERO := Vector2(800, 625)
	const ENEMY_HERO := Vector2(800, 275)
	var headless := false
	var busy := false
	var game_over := false
	var flow := {"phase":"playing", "mode":"practice"}
	var presentation_size := Vector2(320,180)
	var presentation_offset := Vector2.ZERO
	var board_render_target_size := Vector2i(320,180)
	var world_canvas := Node2D.new()
	var spatial_scene := Board.new()
	var native_card_renderer: Node
	var native_status: Node
	var native_transmission: Node
	var native_damage := preload("res://scripts/native_damage_splat.gd").new()
	var camera_shake := preload("res://scripts/native_camera_shake.gd").new()
	var profile_frame_stages := false
	var shake_offset := Vector2.ZERO

	func _ready() -> void:
		add_child(world_canvas)
		add_child(spatial_scene)
		spatial_scene.add_child(spatial_scene.camera)
		add_child(native_damage)

	func _presentation_units() -> Array:
		return []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_check_deferred_terminal_handoff()
	var assets := CountedAssets.new()
	assets.setup()
	var host := Host.new()
	root.add_child(host)
	if "--measure-endgame" in OS.get_cmdline_user_args():
		await _measure_endgame(host)
		await root.get_node("SoundManager").shutdown_audio()
		host.free()
		# Let pending worker completions and deferred trail retirement run.
		for frame in 8:await process_frame
		quit()
		return
	var screen := Screen.new()
	host.add_child(screen)
	screen.setup(host, assets)
	if "--measure-result-frames" in OS.get_cmdline_user_args():
		await _measure_result_frames(host, screen)
		host.free()
		quit()
		return
	var source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(assets.base_path + "data/result_screen_timeline.json"))
	assert(not source.is_empty() and source == screen.source_timeline)
	for victory in [true, false, true]:
		var parent := Node3D.new()
		root.add_child(parent)
		var prepared := screen._instantiate_screen(victory, parent)
		var key := Screen.VICTORY_ROOT if victory else Screen.DEFEAT_ROOT
		assert(prepared.descriptor.refs[".m_GameObject"] == key and prepared.state.source_key == key)
		assert(prepared.descriptor.class_name == ("VictoryScreen" if victory else "DefeatScreen"))
		screen.screen_kind = "victory_screen" if victory else "defeat_screen"
		var rows: Array = source["victory" if victory else "defeat"]
		for row in rows:
			screen.fields[row.field] = true
			screen.initial_poses[row.field] = {"position":Vector3.ZERO, "rotation_degrees":Vector3.ZERO, "scale":Vector3.ONE}
		screen._load_source_timeline()
		for i in rows.size():
			assert(screen.tweens[i].field == rows[i].field and screen.tweens[i].at == rows[i].at)
		assert(rows.size() > 0 and screen.tweens.size() == rows.size() + (7 if victory else 2))
		screen.tweens.clear()
		screen.fields.clear()
		screen.initial_poses.clear()
		parent.free()
	_check_refills(screen, assets)
	_check_show_and_restart(host, screen, assets)
	await _check_hero_births(host, assets)
	host.free()
	print("RESULT_SCREEN_DATA_PASS")
	quit()

func _check_deferred_terminal_handoff() -> void:
	var controller := DeferredEndgame.new()
	controller.source_ready = true
	controller._initial_preparation_pending = true
	var snapshot := {"outcome": "win", "dead_sides": [1]}
	assert(controller.request(snapshot))
	assert(controller.state == "preparing" and controller.starts == 0)
	controller.advance(1.0 / 60.0)
	assert(controller.starts == 0 and controller.scaled_seconds == 0.0)
	assert(not controller.request(snapshot))
	controller.advance(1.0 / 60.0)
	assert(controller.state == "heroes" and controller.starts == 1)
	assert(controller.result == snapshot and controller.scaled_seconds == 0.0)
	controller.free()

## Pass -- --measure-endgame to exercise the hero and result pipeline with the headless driver.
## Add --timing-only for frame timings without particle and effect instrumentation.
## Add --direct-board to match the default shared match world.
func _measure_endgame(host: Host) -> void:
	var solver := preload("res://scripts/native_combat_particles.gd")
	solver.gpu_fireworks = true
	var timing_only := "--timing-only" in OS.get_cmdline_user_args()
	solver.profile_seek = not timing_only
	solver.native_numeric_mode = solver.NativeNumericMode.DEATH_AND_COMBAT
	solver.native_billboards = true
	var policy := preload("res://scripts/source_board_camera_policy.gd")
	policy.qa_phone_platform = true
	policy.runtime_layout_verified = true
	host.board_render_target_size = Vector2i(1920, 864)
	host.presentation_size = Vector2(2000, 900)
	var view := SubViewport.new()
	view.size = host.board_render_target_size
	view.own_world_3d = true
	host.add_child(view)
	host.spatial_scene.reparent(view, false)
	var camera_root := Node3D.new()
	host.spatial_scene.add_child(camera_root)
	host.spatial_scene.camera.reparent(camera_root, false)
	policy.apply(host.spatial_scene.camera, camera_root, {}, host.presentation_size, true)
	var layout := preload("res://resources/layout/phone_board_layout.tres")
	var anchors := {}
	var zones := [&"Zone_Friendly_Hero", &"Zone_Opposing_Hero"]
	for side in zones.size():
		var pose: Transform3D = layout.find_zone(zones[side]).pose
		anchors["hero:%d" % side] = {"position": pose.origin, "rotation": pose.basis.get_rotation_quaternion(),
			"scale": pose.basis.get_scale(), "verified": true, "source": "phone_board_layout"}
	var projection = preload("res://scripts/source_board_projection.gd").install(host,
		host.spatial_scene.camera, Vector2(view.size), host.presentation_size, Vector2.ZERO, anchors)
	assert(projection != null)
	var direct_board := "--direct-board" in OS.get_cmdline_user_args()
	if not direct_board:
		host.native_transmission = preload("res://scripts/native_combat_transmission.gd").new()
		host.add_child(host.native_transmission)
		host.native_transmission.setup(view, host.spatial_scene)
	var controller := Endgame.new()
	host.add_child(controller)
	controller.setup(host)
	controller.effects.profile_action_times = "--trace-actions" in OS.get_cmdline_user_args()
	var timed_assets := CountedAssets.new()
	timed_assets.setup()
	controller.screen.assets = timed_assets
	controller.screen.prefetch_textures()
	while not controller.advance_preparation():
		await process_frame
	for victory in [false, true]:
		var peak := 0
		while true:
			await process_frame
			var started := Time.get_ticks_usec()
			var done: bool = controller.screen.prepare_screen_step(victory, 4000, 1)
			peak = maxi(peak, Time.get_ticks_usec() - started)
			if done: break
		print("ENDGAME_PREPARE ", victory, " ", peak, " ", timed_assets.slowest_node)
		timed_assets.slowest_node.clear()
	host.profile_frame_stages = not timing_only
	var starts := {"win":[1], "lose":[0], "tie":[1, 0]}
	var outcomes := ["win", "lose", "tie"]
	if "--win-only" in OS.get_cmdline_user_args(): outcomes = ["win"]
	elif "--tie-only" in OS.get_cmdline_user_args(): outcomes = ["tie"]
	var sample_seconds := 3.2 if "--through-handoff" in OS.get_cmdline_user_args() else 16.0
	for outcome in outcomes:
		controller.request({"outcome":outcome, "dead_sides":starts[outcome], "hero_cards":["HERO_08","HERO_07"]})
		var samples: Array[int] = []
		var advance_samples: Array[int] = []
		var result_sync_samples: Array[int] = []
		var board_sync_samples: Array[int] = []
		var effect_peaks := {}
		var particle_peaks := {}
		var trail_draw_quads := 0
		var trail_capacity_quads := 0
		var trail_upload_bytes := 0
		var trail_full_upload_bytes := 0
		var handoff := 0
		var first_explosion := 0
		var explosion_stages := {}
		var prepared_portraits := {}
		var frame := 0
		var over_budget := 0
		var slowest := {}
		while controller.scaled_seconds < sample_seconds:
			await process_frame
			var handoff_pending := controller.state == "heroes"
			var started := Time.get_ticks_usec()
			host.camera_shake.advance(controller.visual_time_scale() / 60.0)
			host.camera_shake.present_source_camera(projection)
			controller.advance(1.0 / 60.0)
			var advanced := Time.get_ticks_usec()
			controller.sync()
			var synced := Time.get_ticks_usec()
			if not direct_board: host.native_transmission.sync()
			var finished := Time.get_ticks_usec()
			var usec := finished - started
			if usec > 1000000.0 / 60.0:over_budget += 1
			if usec > slowest.get("usec", 0):
				slowest = {"usec":usec, "frame":frame, "scaled_seconds":controller.scaled_seconds,
					"advance_usec":advanced-started, "sync_usec":usec-(advanced-started)}
			samples.append(usec)
			advance_samples.append(advanced - started)
			result_sync_samples.append(synced - advanced)
			board_sync_samples.append(finished - synced)
			if first_explosion == 0 and not controller.hero_body_visible.all(func(visible):return visible):
				first_explosion = usec
				explosion_stages = {"advance_usec":advanced-started,"sync_usec":usec-(advanced-started)}
				if controller.effects.profile_action_times:
					print("ENDGAME_EXPLOSION ", JSON.stringify({"outcome":outcome,"frame":controller.frame_id,
						"effects":controller.effects.profile_rows,"particles":solver.seek_rows}))
				if not direct_board and "--compare-transmission" in OS.get_cmdline_user_args():
					_compare_transmission_cost(host.native_transmission)
			for effect in controller.effects.effects:
				var prepared: int = effect.get("prepared_portrait_shaders", {}).size()
				if prepared > 0: prepared_portraits[effect.context.side] = prepared
			if handoff_pending and controller.state == "result":
				handoff = usec
			for row in controller.effects.profile_rows:
				if row.usec > effect_peaks.get(row.route, {}).get("usec", 0):
					effect_peaks[row.route] = row
			controller.effects.profile_rows.clear()
			for row in solver.seek_rows:
				trail_draw_quads += int(row.get("trail_draw_quads", 0))
				trail_capacity_quads += int(row.get("trail_capacity", 0))
				trail_upload_bytes += int(row.get("trail_upload_bytes", 0))
				trail_full_upload_bytes += int(row.get("trail_full_upload_bytes", 0))
				if row.total_usec > particle_peaks.get(row.source_key, {}).get("total_usec", 0):
					particle_peaks[row.source_key] = row
			solver.seek_rows.clear()
			frame += 1
		assert(controller.state == "result" and handoff > 0 and first_explosion > 0)
		for side in prepared_portraits:
			assert(controller.history.any(func(row):return row.event == "source_assign_portrait" and row.side == side and row.materials >= prepared_portraits[side]))
		var first_frame := samples[0]
		samples.sort()
		print("ENDGAME_SEQUENCE ", JSON.stringify({"outcome":outcome,"frames":frame,"direct_board":direct_board,
			"max_usec":samples[-1],"p99_usec":samples[floori(samples.size()*0.99)],
			"advance_usec":_frame_percentiles(advance_samples),"result_sync_usec":_frame_percentiles(result_sync_samples),
			"board_sync_usec":_frame_percentiles(board_sync_samples),
			"frames_over_budget":over_budget,"slowest_frame":slowest,
			"first_explosion_usec":first_explosion,"explosion_stages":explosion_stages,
			"first_frame_usec":first_frame,"prepared_portraits":prepared_portraits,
			"trail_draw_quads":trail_draw_quads,"trail_capacity_quads":trail_capacity_quads,
			"trail_upload_bytes":trail_upload_bytes,"trail_full_upload_bytes":trail_full_upload_bytes,
			"handoff_usec":handoff,"effect_peaks":effect_peaks}))
		var particles: Array = particle_peaks.values()
		particles.sort_custom(func(a,b): return a.total_usec > b.total_usec)
		print("ENDGAME_PARTICLE_PEAKS ", JSON.stringify(particles.slice(0, 5)))
		if outcome == outcomes.back():
			# Track live playback before clearing the final result's audio nodes.
			root.get_node("SoundManager")._track_tree_playbacks(host)
		controller.clear()
		controller.screen.background_effect.advance(0.6)
		if outcome != outcomes.back():
			controller.effects.prepare_hero_scene(Endgame.HERO_DEATH_ROUTES[0 if outcome == "win" else 1])
			controller.screen.prepare_screen(outcome == "win")
		timed_assets.collect_prefetched_textures()
		await process_frame

func _frame_percentiles(samples: Array[int]) -> Dictionary:
	samples.sort()
	return {"median":samples[samples.size() >> 1],"p99":samples[floori(samples.size() * 0.99)]}

func _compare_transmission_cost(capture: Node) -> void:
	var native: RefCounted = capture._native_bindings
	assert(native != null)
	var paired: Node = capture.radiance_capture
	var paired_native: RefCounted = paired._native_bindings if is_instance_valid(paired) else null
	var samples := {true: [], false: []}
	for i in 41:
		for use_native in ([false, true] if i % 2 == 0 else [true, false]):
			capture._native_bindings = native if use_native else null
			if is_instance_valid(paired):paired._native_bindings = paired_native if use_native else null
			var start := Time.get_ticks_usec()
			capture.sync()
			var usec := Time.get_ticks_usec() - start
			samples[use_native].append(usec)
	capture._native_bindings = native
	if is_instance_valid(paired):paired._native_bindings = paired_native
	for list in samples.values():list.sort()
	print("ENDGAME_TRANSMISSION ", JSON.stringify({"script_usec":samples[false][20], "native_usec":samples[true][20]}))

func _check_hero_births(host: Host, assets: Assets) -> void:
	var routes: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://references/endgame_v33/runtime_routes.json")).routes
	var hero: Dictionary = assets.instantiate(routes["endgame_win/root"].root_key, host.spatial_scene)
	_check_hidden_portrait(host, assets, hero)
	var flare: Dictionary
	for spec in hero.particles.values():
		if spec.system.key.ends_with(":-4262114275987151100"):flare = spec
	assert(not flare.is_empty())
	var direct := ParticlePlayer.new()
	direct.setup(flare, assets, host.spatial_scene, 391)
	for seed in [391, 782]:
		var prepared := ParticlePlayer.new()
		host.spatial_scene.add_child(prepared)
		prepared.prepare_resources(flare, assets, host.spatial_scene)
		prepared.prepare_hero_births(seed)
		var batch := prepared._prepared_hero_births
		assert(batch != null)
		var deadline := Time.get_ticks_msec() + 5000
		while not batch.ready and Time.get_ticks_msec() < deadline:
			await process_frame
		assert(batch.ready and batch.rows.size() == 100)
		var deferred := flare.duplicate()
		deferred.defer_hero_initial_draw = true
		prepared.setup(deferred, assets, host.spatial_scene, 391)
		assert(is_same(prepared.particles[0], batch.rows[0]) == (seed == 391))
		direct.set_playback_speed(0.65, 0.0)
		prepared.set_playback_speed(0.65, 0.0)
		assert(prepared.mesh.get_surface_count() == 0)
		direct.seek(0.0)
		prepared.seek(0.0)
		assert(direct.mesh.surface_get_arrays(0) == prepared.mesh.surface_get_arrays(0))
		direct.seek(1.0 / 60.0)
		prepared.seek(1.0 / 60.0)
		assert(direct.rng.state == prepared.rng.state and direct.particles == prepared.particles)
		assert(direct.mesh.surface_get_arrays(0) == prepared.mesh.surface_get_arrays(0))
		for time in [8.0, 8.1, 1.0 / 60.0]:
			direct.seek(time)
			prepared.seek(time)
			assert(prepared._settled_hero_tail == (time >= 8.0))
			_compare_emitters(direct, prepared)
		direct.free()
		direct = ParticlePlayer.new()
		direct.setup(flare, assets, host.spatial_scene, 391)
		prepared.free()
	direct.free()
	await _check_firework_events(host, assets, hero)
	_check_victory_trail_draw_ranges(host, assets, hero)
	hero.root.free()

func _check_hidden_portrait(host: Host, assets: Assets, hero: Dictionary) -> void:
	var controller := Endgame.new()
	controller.game = host
	controller.assets = assets
	controller.result = {"hero_cards":["HERO_08", "HERO_07"]}
	controller.effects = preload("res://scripts/native_endgame_effects.gd").new()
	controller.add_child(controller.effects)
	controller.effects.assets = assets
	var effect := {"context":{"side":1}, "state":hero}
	var hidden: ShaderMaterial
	var visible: ShaderMaterial
	for key in hero.materials:
		var renderer: MeshInstance3D = hero.renderers[key]
		if not renderer.get_parent().is_visible_in_tree():continue
		for material in hero.materials[key]:
			if not assets.is_portrait_material(material):continue
			if hidden == null:
				hidden = material
				renderer.visible = false
				break
			visible = material
			renderer.visible = true
			break
		if visible != null:break
	assert(hidden != null and visible != null)
	var visible_texture = visible.get_shader_parameter("_MainTex")
	var portrait: Texture2D = preload("res://assets/card_art/collection.tres").texture("HERO_07")
	assert(portrait != null)
	assert(not controller.prepare_hidden_actor_portrait(effect, hero.source_key, 1))
	assert(visible.get_shader_parameter("_MainTex") == visible_texture)
	assert(not effect.prepared_portrait_shaders.is_empty() and effect.has("hidden_portrait_cursor"))
	while not controller.prepare_hidden_actor_portrait(effect, hero.source_key, 4):pass
	assert(not effect.has("hidden_portrait_cursor"))
	assert(hidden.get_shader_parameter("_MainTex") == portrait)
	assert(visible.get_shader_parameter("_MainTex") == visible_texture and controller.history.is_empty())
	controller.assign_actor_portrait(effect, hero.source_key, 0.4)
	assert(visible.get_shader_parameter("_MainTex") == portrait and not effect.has("prepared_portrait_shaders"))
	assert(controller.history.back().event == "source_assign_portrait")
	controller.free()

func _check_victory_trail_draw_ranges(host: Host, assets: Assets, hero: Dictionary) -> void:
	var trail_renderer := preload("res://scripts/firework_trail_renderer.gd")
	var was_enabled := ParticlePlayer.gpu_fireworks
	ParticlePlayer.gpu_fireworks = true
	for source in hero.particles.values():
		if source.system.key != trail_renderer.VICTORY_TRAILS[0]:continue
		var spec: Dictionary = source.duplicate()
		spec.autoplay = false
		var solver := ParticlePlayer.new()
		solver.setup(spec, assets, host.spatial_scene, 391)
		var trail := solver._firework
		assert(trail != null and trail.layer_texture != null)
		var start := 0
		for count in [1, 33, 129, 513]:
			assert(solver.emit_from_parent(Vector3.ZERO, 0.0, count - start) == count - start)
			solver.seek(0.0)
			var drawn: ArrayMesh = solver.mesh_instance.mesh
			var expected := trail_renderer._geometry_for(trail.capacity)
			var vertices := drawn.surface_get_array_len(0)
			assert(vertices == 4 * trail._draw_size(count) and vertices < 4 * trail.capacity)
			assert(solver.live_count == count and trail.end - trail.first == count)
			assert(trail.rows_uploaded == ((count - 1) >> 7) - (start >> 7) + 1)
			var last: Dictionary = solver.particles[count - 1]
			var texel := trail.birth_layers[(count - 1) >> 7].get_pixel(((count - 1) % 128) * 4, 0)
			assert(texel.is_equal_approx(Color(last.shape_point.x, last.shape_point.y, last.shape_point.z, last.birth)))
			assert(drawn.surface_get_arrays(0)[Mesh.ARRAY_INDEX] == expected.surface_get_arrays(0)[Mesh.ARRAY_INDEX].slice(0, vertices * 3 / 2))
			start = count
		solver.seek(trail.lifetime)
		assert(solver.live_count == 0 and solver.mesh_instance.mesh.surface_get_array_len(0) == 128)
		solver.free()
		break
	ParticlePlayer.gpu_fireworks = was_enabled

func _check_firework_events(host: Host, assets: Assets, hero: Dictionary) -> void:
	var spec: Dictionary
	for source in hero.particles.values():
		if source.system.key.ends_with(":-8297543175199840508"):spec = source.duplicate()
	assert(not spec.is_empty())
	spec.source_scope_nodes = hero.nodes
	var original := ParticlePlayer.new()
	original.setup(spec, assets, host.spatial_scene, 391)
	var optimized := ParticlePlayer.new()
	spec.firework_events = true
	host.spatial_scene.add_child(optimized)
	optimized.prepare_resources(spec, assets, host.spatial_scene)
	spec.defer_hero_initial_draw = true
	optimized.setup(spec, assets, host.spatial_scene, 391)
	original.seek(0.0)
	optimized.seek(0.0)
	_compare_emitters(original, optimized)
	for frame in range(1, 121):
		if frame % 12 == 0:await process_frame
		var time := frame / 60.0
		original.seek(time)
		optimized.seek(time)
		if frame % 30 == 0:_compare_emitters(original, optimized)
	# A rewind invalidates the deadline. Resume through another burst after a
	# source transform change, with the same parent/child RNG and live meshes.
	for time in [1.25, 1.251, 1.75, 2.1, 2.4]:
		spec.node.position.x += 0.025
		original.seek(time)
		optimized.seek(time)
		_compare_emitters(original, optimized)
	assert(optimized.death_events > 0 and optimized.subemitter_emitted > 0)
	original.free()
	optimized.free()

func _compare_emitters(original: ParticlePlayer, optimized: ParticlePlayer) -> void:
	assert(original.particles.size() == optimized.particles.size() and original.rng.state == optimized.rng.state)
	for index in original.particles.size():
		var expected: Dictionary = original.particles[index]
		var actual: Dictionary = optimized.particles[index]
		var expired := original.simulation_time >= float(expected.birth) + float(expected.life)
		for key in expected:
			# Retired particles retain their last integration state. Only the
			# indexed path stops revisiting them after the last lifetime event.
			if expired and key in ["sim_age", "displacement", "sim_rotation", "sim_velocity", "sim_render_velocity"]:continue
			assert(expected[key] == actual[key])
	assert(original.death_rng.state == optimized.death_rng.state and original.live_count == optimized.live_count)
	assert(original.dropped_at_capacity == optimized.dropped_at_capacity and original.death_events == optimized.death_events)
	assert(original.mesh.get_surface_count() == optimized.mesh.get_surface_count())
	if original.mesh.get_surface_count() > 0:
		assert(original.mesh.surface_get_arrays(0) == optimized.mesh.surface_get_arrays(0))
	for index in original.subemitter_templates.size():
		_compare_emitters(original.subemitter_templates[index].solver, optimized.subemitter_templates[index].solver)

func _check_refills(screen: Screen, assets: CountedAssets) -> void:
	var visible_parent := Node3D.new()
	root.add_child(visible_parent)
	var direct := screen._instantiate_screen(true, visible_parent)
	var direct_actor := assets.instantiate(str(screen.binding.actor_root), visible_parent)
	var total: int = direct.state.nodes.size() + direct_actor.nodes.size()
	assert(screen.prepare_screen(true) and screen.prepare_screen(false))
	assert(not screen.prepare_screen(true))
	var before := assets.built
	var first := screen._take_screen(true, visible_parent)
	assert(assets.built == before and first.state.root.get_parent() == visible_parent)
	var old_root: Node3D = first.state.root
	var steps := 0
	while true:
		before = assets.built
		var previous: Dictionary = screen._prepared_screens.get(true, {})
		var remaining: int = previous.materials.size() + previous.portraits.size() if not previous.is_empty() else 0
		var prepared_particles: int = previous.get("particles", {}).size()
		var done := screen.refill_screen_step()
		var current: Dictionary = screen._prepared_screens[true]
		assert(assets.built - before <= Screen.REFILL_NODES_PER_STEP)
		assert(assets.built > before or current.particles.size() > prepared_particles
			or current.materials.size() + current.portraits.size() < remaining)
		assert(not current.state.root.is_visible_in_tree())
		steps += 1
		if done: break
	before = assets.built
	var second := screen._take_screen(true, visible_parent)
	assert(assets.built == before and second.state.root != old_root)
	_compare_prefabs(direct.state, second.state)
	_compare_prefabs(direct_actor, second.actor)

	# A result can arrive before any preparation slice, or with a partially built tree.
	var fallback := screen._take_screen(true, visible_parent)
	assert(fallback.state.nodes.size() == direct.state.nodes.size())
	assert(not screen.refill_screen_step())
	var partial_root: Node3D = screen._prepared_screens[true].state.root
	var partial_count: int = screen._prepared_screens[true].state.nodes.size()
	before = assets.built
	var early := screen._take_screen(true, visible_parent)
	assert(early.state.root == partial_root and assets.built - before == total - partial_count)
	_compare_prefabs(direct.state, early.state)
	_compare_prefabs(direct_actor, early.actor)
	var defeat := screen._take_screen(false, visible_parent)
	var direct_defeat := screen._instantiate_screen(false, visible_parent)
	_compare_prefabs(direct_defeat.state, defeat.state)
	while not screen.refill_screen_step(): pass
	before = assets.built
	var next_defeat := screen._take_screen(false, visible_parent)
	assert(assets.built == before)
	_compare_prefabs(direct_defeat.state, next_defeat.state)
	print("Result prefab refill: ", total, " source nodes in ", steps, " idle slices; 0 nodes built at prepared victory handoff")
	visible_parent.free()

## Pass -- --measure-result-frames to time the actual show, advance and composite calls together.
func _measure_result_frames(host: Host, screen: Screen) -> void:
	var policy = preload("res://scripts/source_board_camera_policy.gd")
	policy.qa_phone_platform = true
	policy.runtime_layout_verified = true
	host.board_render_target_size = Vector2i(1920, 864)
	host.presentation_size = Vector2(2000, 900)
	var controller := Endgame.new()
	host.add_child(controller)
	controller.game = host
	controller.screen = screen
	for outcome in ["win", "lose", "tie", "win"]:
		var peak_prepare := 0
		while true:
			await process_frame
			var started := Time.get_ticks_usec()
			var ready := screen.prepare_screen_step(outcome == "win")
			peak_prepare = maxi(peak_prepare, Time.get_ticks_usec() - started)
			if ready:break
		for i in 8:await process_frame
		controller.result = {"outcome":outcome, "hero_cards":["HERO_08", "HERO_07"]}
		controller.pending_screen = true
		var first := Time.get_ticks_usec()
		controller.advance(1.0 / 60.0)
		controller.sync()
		var first_usec := Time.get_ticks_usec() - first
		assert(controller.state == "result" and not screen.particles.is_empty())
		print("RESULT_FIRST_FRAME ", JSON.stringify({"outcome":outcome, "first_frame_ms":first_usec/1000.0,
			"peak_prepare_step_ms":peak_prepare/1000.0}))
		screen.clear()
		screen.background_effect.advance(0.6)
		await process_frame

func _compare_prefabs(expected: Dictionary, actual: Dictionary) -> void:
	assert(expected.source_key == actual.source_key and expected.source_rotations == actual.source_rotations)
	for group in ["nodes","paths","renderers","materials","particles"]:
		assert(expected[group].keys() == actual[group].keys())
	for path in expected.paths:
		var a: Node3D = expected.paths[path]
		var b: Node3D = actual.paths[path]
		assert(a != b and a.transform.is_equal_approx(b.transform) and a.visible == b.visible)
		if path != "":
			assert(expected.root.get_path_to(a) == actual.root.get_path_to(b))
	for key in expected.renderers:
		assert(expected.renderers[key].mesh == actual.renderers[key].mesh)
		for i in expected.materials[key].size():
			assert(expected.materials[key][i].get_meta("source_key") == actual.materials[key][i].get_meta("source_key"))

func _check_show_and_restart(host: Host, screen: Screen, assets: CountedAssets) -> void:
	assert(ResourceLoader.has_cached(BackgroundPasses.MASK_PATH))
	var mask := load(BackgroundPasses.MASK_PATH) as Texture2D
	assert(mask != null and mask.get_size() == Vector2(128,128))
	var controller := Endgame.new()
	host.add_child(controller)
	controller.game = host
	controller.screen = screen
	controller.source_ready = true
	var before := assets.built
	var prepared_capture: Node = screen._prepared_screens[true].capture
	var warmed_particles: Dictionary = screen._prepared_screens[true].particles.duplicate()
	var warmed_portrait: Material = screen._prepared_screens[true].actor.portrait_materials["HERO_08"]
	var warmed: Dictionary = prepared_capture.material_cache.duplicate()
	assert(not warmed.is_empty() and prepared_capture.transmission_view == null)
	if is_instance_valid(prepared_capture.radiance_capture):
		assert(prepared_capture.radiance_capture.transmission_view == null)
	controller.result = {"outcome":"win", "hero_cards":["HERO_08","HERO_07"]}
	controller.pending_screen = true
	controller.advance(1.0 / 60.0)
	assert(controller.state == "result" and prepared_capture.mirrors.is_empty())
	controller.sync()
	assert(not prepared_capture.mirrors.is_empty() and prepared_capture.frame_number == 1)
	assert(screen.background_effect.transmission == prepared_capture)
	assert(not warmed_particles.is_empty())
	for key in screen.particles:assert(screen.particles[key] == warmed_particles[key])
	assert(screen.actor.materials[screen.binding.portrait_game_object.key][1] == warmed_portrait)
	var reused := 0
	for id in warmed:
		if prepared_capture.material_cache.has(id):
			assert(prepared_capture.material_cache[id] == warmed[id])
			reused += 1
	assert(reused > 0)
	_check_result_environment(screen.background_effect)
	var first_graph: RefCounted = screen.background_effect.passes
	assert(first_graph.stages.vignette.material.get_shader_parameter("_MaskTex") == mask)
	host.board_render_target_size = Vector2i(256,144)
	screen.background_effect.refresh_layout()
	assert(screen.background_effect.passes != first_graph and first_graph.views.is_empty())
	assert(screen.background_effect.passes.stages.vignette.material.get_shader_parameter("_MaskTex") == mask)
	assert(assets.built == before and screen.actor.root.get_parent() != screen._preparation_parent)
	assert(screen.fields.has("self") and not screen.particles.is_empty() and not screen.tweens.is_empty())
	screen.advance(0.6)
	assert(screen.can_close() and screen.close())
	screen.advance(0.26)
	assert(screen.phase == "closed")
	screen.clear()
	screen.background_effect.advance(0.6)
	assert(screen.background_effect.passes == null)
	controller.state = "idle"
	controller.prepare_next_match()
	# The hero-death refills precede the result-screen slot in the same scheduler.
	controller._refill_index = Endgame.HERO_DEATH_ROUTES.size()
	host.busy = true
	controller.advance(0.0)
	host.busy = false
	host.game_over = true
	controller.advance(0.0)
	host.game_over = false
	host.flow.phase = "intro"
	controller.advance(0.0)
	assert(assets.built == before)
	host.flow.phase = "playing"
	for step in 600:
		if not controller._refilling:
			break
		before = assets.built
		controller._next_refill_us = 0
		controller.advance(0.0)
		assert(assets.built - before <= Screen.REFILL_NODES_PER_STEP)
	assert(not controller._refilling)
	before = assets.built
	assert(screen.show({"outcome":"tie", "hero_cards":["HERO_07","HERO_08"]}))
	assert(screen.background_effect.passes.stages.vignette.material.get_shader_parameter("_MaskTex") == mask)
	assert(screen.screen_kind == "defeat_screen" and assets.built == before)
	screen.clear()
	assert(screen.show({"outcome":"win", "hero_cards":["HERO_07","HERO_08"]}))
	assert(assets.built == before and screen.result.hero_cards[0] == "HERO_07")
	screen.clear()
	screen.background_effect.dispose()
func _check_result_environment(background: Node) -> void:
	var view: SubViewport = background.result_view
	var source: Environment = view.find_world_3d().environment
	assert(source != null and background.transmission._fixed_environment == source)
	# Exercise the mobile color capture's synchronization even with the dummy driver.
	var capture := preload("res://scripts/native_combat_transmission.gd").new()
	capture.radiance_mode = true
	background.add_child(capture)
	capture.setup(view, background.result_scene, source)
	var exposure: float = capture._environment.tonemap_exposure
	assert(is_equal_approx(exposure, source.tonemap_exposure * 0.5))
	# An idle capture must leave the property snapshot alone.
	assert(capture._environment_values.erase(&"tonemap_exposure"))
	for frame in 4: capture.sync()
	assert(not capture._environment_values.has(&"tonemap_exposure"))
	var camera: Camera3D = background.result_camera
	camera.environment = Environment.new()
	camera.environment.tonemap_exposure = 3
	capture.sync()
	assert(is_equal_approx(capture._environment.tonemap_exposure, 1.5))
	camera.environment.tonemap_exposure = 4
	capture.sync()
	assert(is_equal_approx(capture._environment.tonemap_exposure, 2))
	camera.environment = null
	capture.sync()
	assert(is_equal_approx(capture._environment.tonemap_exposure, exposure))
	capture.free()

