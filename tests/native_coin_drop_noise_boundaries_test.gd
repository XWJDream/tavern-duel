extends SceneTree
func _init():call_deferred("run")
func make_player():
	var p=load("res://scripts/native_coin_player.gd").new();root.add_child(p);p.setup();p.audio_enabled=false;p.enable_source_ports(true);p.drop_source.inject_source_seeds([1,2]);return p
func run():
	var player=make_player();player.play_drop(true,false)
	player.advance(6.1)
	var audit=player.drop_source_audit()
	assert(audit.requests.size()==4 and audit.particle_audits.size()==2)
	assert(audit.requests[0].source_time==3.866666555404663 and audit.requests[2].source_time==6.0)
	for item in audit.particle_audits:assert(item.original_count>0 and item.source_destroyed)
	player.finish_coin_object();player.queue_free()
	var second=make_player();second.play_drop(false,false);second.advance(4.0)
	assert(second.drop_source_audit().requests.is_empty(),"Do not invent Drop2 particles for Go2Card")
	second.finish_coin_object();second.queue_free()
	var live=make_player();live.play_drop(true,false);live.advance(4.0)
	assert(live.drop_source.runtime_emitters.size()==2)
	live.finish_coin_object();assert(live.drop_source.runtime_emitters.is_empty())
	for item in live.drop_source.completed_audits:assert(item.source_destroyed)
	live.advance(1.0);assert(live.drop_source.runtime_emitters.is_empty())
	live.queue_free()
	var solver=load("res://scripts/native_coin_drop_particles.gd").new()
	var data=JSON.parse_string(FileAccess.get_file_as_string("res://assets/native_coin/drop_particles.json"))
	var system=data.emitters[0].system.data
	assert(solver._verified_source_configuration(system.NoiseModule,system))
	var unsupported=system.NoiseModule.duplicate(true);unsupported.quality=1
	assert(not solver._verified_source_configuration(unsupported,system))
	var collision_system=system.duplicate(true);collision_system.CollisionModule.enabled=true
	assert(not solver._verified_source_configuration(collision_system.NoiseModule,collision_system))
	var velocity_system=system.duplicate(true);velocity_system.VelocityModule.enabled=true
	assert(not solver._verified_source_configuration(velocity_system.NoiseModule,velocity_system))
	solver.free()
	await check_prepared_burst()
	print("NATIVE_COIN_DROP_BOUNDARIES_PASS one_big_step crosses exactsourcekeys; Go2Card noinventedDrop; liveDestroy noresurrection; unverifiedconfig rejected")
	await process_frame;quit()

func check_prepared_burst() -> void:
	var drop = preload("res://scripts/native_coin_drop_particles.gd")
	var base = preload("res://scripts/native_combat_particles.gd")
	var previous_mode: bool = drop.optimized_drop
	drop.optimized_drop = true
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(0, 0, 20)
	camera.current = true
	var prepared = make_player()
	var reference = make_player()
	var legacy = make_player()
	prepared.place_at_source_bone()
	reference.place_at_source_bone()
	legacy.place_at_source_bone()
	prepared.play_drop(true, false)
	# Start the same clip without a preparation job, then enable the original
	# live emitter before its activation key. Both paths use the same seeds.
	reference.enable_source_ports(false)
	reference.play_drop(true, false)
	reference.enable_source_ports(true)
	drop.optimized_drop = false
	legacy.play_drop(true, false)
	drop.optimized_drop = true
	for delta in [0.1, 0.1, 3.66]:
		prepared.advance(delta)
		reference.advance(delta)
		legacy.advance(delta)
	assert(prepared.drop_source.runtime_emitters.is_empty())
	var jobs: Array = prepared.drop_source._trajectory_jobs.values()
	assert(jobs.size() == 2)
	var deadline := Time.get_ticks_msec() + 15000
	for job in jobs:
		while not job.ready:
			assert(Time.get_ticks_msec() < deadline, "Coin trajectories did not complete")
			await process_frame
	base.seek_rows.clear()
	base.profile_seek = true
	var started := Time.get_ticks_usec()
	prepared.advance(0.011)
	var elapsed := Time.get_ticks_usec() - started
	base.profile_seek = false
	assert(base.seek_rows.size() == 2, "Each visible emitter submits only the final sample of the activation frame")
	for row in base.seek_rows:
		assert(row.worker_stages.jobs > 0)
	reference.advance(0.011)
	drop.optimized_drop = false
	legacy.advance(0.011)
	drop.optimized_drop = true
	for delta in [0.0, 0.019, 0.052]:
		if delta > 0.0:
			prepared.advance(delta)
			reference.advance(delta)
			legacy.advance(delta)
		for key in prepared.drop_source.runtime_emitters:
			var actual = prepared.drop_source.runtime_emitters[key].solver
			var expected = reference.drop_source.runtime_emitters[key].solver
			assert(actual.tracked_count == expected.emitted_count and expected.tracked_count == 0)
			assert(actual.live_count == expected.live_count and actual.rng.state == expected.rng.state)
			var mesh: Array = actual.mesh.surface_get_arrays(0)
			var reference_mesh: Array = expected.mesh.surface_get_arrays(0)
			var old = legacy.drop_source.runtime_emitters[key].solver
			assert(not old.fast_steps and old.live_count == actual.live_count and old.rng.state == actual.rng.state)
			var legacy_mesh: Array = old.mesh.surface_get_arrays(0)
			assert(mesh[Mesh.ARRAY_INDEX] == reference_mesh[Mesh.ARRAY_INDEX])
			assert(mesh[Mesh.ARRAY_COLOR] == reference_mesh[Mesh.ARRAY_COLOR])
			assert(mesh[Mesh.ARRAY_TEX_UV] == reference_mesh[Mesh.ARRAY_TEX_UV])
			var vertices: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
			assert(vertices.size() == actual.live_count * 4)
			for i in vertices.size():
				assert(vertices[i].is_equal_approx(reference_mesh[Mesh.ARRAY_VERTEX][i]))
				assert(vertices[i].is_equal_approx(legacy_mesh[Mesh.ARRAY_VERTEX][i]))
	prepared.finish_coin_object()
	reference.finish_coin_object()
	legacy.finish_coin_object()
	prepared.queue_free()
	reference.queue_free()
	legacy.queue_free()
	camera.queue_free()
	drop.optimized_drop = previous_mode
	print("COIN_BURST_FRAME_PASS two submissions, matching live reference at uneven intervals, activation CPU usec=", elapsed)
