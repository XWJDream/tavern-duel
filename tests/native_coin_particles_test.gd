extends SceneTree
func _init():call_deferred("run")
func run():
	var player=load("res://scripts/native_coin_player.gd").new();root.add_child(player);player.setup();player.place_at_source_bone();player.enable_source_ports(true)
	player.send_birth(false);player.advance(0.2)
	assert(player.birth_emitters.size()==2)
	var counts=[]
	for emitter in player.birth_emitters:
		var audit:Dictionary=emitter.get_audit();print(JSON.stringify(audit))
		assert(audit.unsupported.is_empty());assert(is_equal_approx(audit.stop_seconds,0.1))
		assert(audit.original_count>0);assert(audit.live_count>0)
		counts.append(audit.original_count)
	player.advance(0.2)
	for i in range(2):assert(player.birth_emitters[i].emitted_count==counts[i])
	player.advance(2.0)
	for emitter in player.birth_emitters:assert(emitter.live_count==0)
	check_stop_frame(0.1)
	check_stop_frame(0.137)
	print("NATIVE_COIN_PARTICLES_PASS source Cone/Force/rates/curves/materials; StopEmitting .1 preserves particles then expires; no new emissions; Godot compatibility solver not Unity engine")
	player.queue_free();quit()

func check_stop_frame(final_age: float) -> void:
	var base = preload("res://scripts/native_combat_particles.gd")
	var actual = load("res://scripts/native_coin_player.gd").new()
	var reference = load("res://scripts/native_coin_player.gd").new()
	for coin in [actual, reference]:
		root.add_child(coin)
		coin.setup()
		coin.place_at_source_bone()
		coin.enable_source_ports(true)
		if coin == actual:
			assert(not coin.prepare_birth_step())
			assert(coin.prepare_birth_step())
			var prepared: Array = coin.prepared_birth_emitters.duplicate()
			for emitter in prepared:
				assert(not emitter.visible and emitter.particles.is_empty())
			coin.send_birth(false)
			assert(coin.prepared_birth_emitters.is_empty() and coin.birth_emitters == prepared)
		else:
			coin.send_birth(false)
		coin.advance(0.08)
	reference.sample_clip("Coin2Card", 0.1)
	for emitter in reference.birth_emitters:
		emitter.seek(0.1)
		emitter.stop_emitting(0.1)
	reference.sample_clip("Coin2Card", final_age)
	for emitter in reference.birth_emitters: emitter.seek(final_age)
	base.seek_rows.clear()
	base.profile_seek = true
	actual.advance(final_age - 0.08)
	base.profile_seek = false
	assert(base.seek_rows.size() == 2, "Only the final pose of each coin emitter should draw")
	for i in actual.birth_emitters.size():
		var a = actual.birth_emitters[i]
		var b = reference.birth_emitters[i]
		assert(a.emitted_count > 0 and a.emitted_count == b.emitted_count)
		assert(a.rng.state == b.rng.state and a.stop_time == b.stop_time)
		assert(a.live_count == b.live_count and a.mesh.get_surface_count() == 1)
		assert(a.mesh.surface_get_arrays(0) == b.mesh.surface_get_arrays(0))
	actual.free()
	reference.free()
