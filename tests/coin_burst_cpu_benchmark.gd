extends SceneTree
## Run with --headless --audio-driver Dummy --rendering-method mobile --script tests/coin_burst_cpu_benchmark.gd.
const Coin = preload("res://scripts/native_coin_presentation.gd")
const Drop = preload("res://scripts/native_coin_drop_particles.gd")
const CoinNoise = preload("res://scripts/native_coin_noise_kernel.gd")
const CameraPolicy = preload("res://scripts/source_board_camera_policy.gd")
const FRAME_SECONDS := 1.0 / 60.0

class Host extends Node:
	var board_render_target_size := Vector2i(1920, 864)
	var presentation_size := Vector2(2000, 900)
	var presentation_offset := Vector2(200, 0)
	var world_canvas := Node2D.new()
	var flow = null

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	Engine.max_fps = 60
	CameraPolicy.qa_phone_platform = true
	CameraPolicy.runtime_layout_verified = true
	Drop.optimized_drop = true
	CoinNoise.native_curl_enabled = true
	var host := Host.new()
	root.add_child(host)
	host.add_child(host.world_canvas)
	for run_id in 2:
		var coin := Coin.new()
		host.add_child(coin)
		coin.setup(host)
		coin.set_process(false)
		coin.player.drop_source.inject_source_seeds([1, 2])
		var burst_frame := -1
		var burst_usec := 0
		var worst_usec := 0
		var burst_particles := 0
		for frame in 445:
			await process_frame
			var started := Time.get_ticks_usec()
			if frame == 0: coin.begin_source_drop(true)
			coin.advance_source(FRAME_SECONDS, frame * FRAME_SECONDS)
			coin.sync_composite()
			var elapsed := Time.get_ticks_usec() - started
			worst_usec = maxi(worst_usec, elapsed)
			var emitters: Dictionary = coin.player.drop_source.runtime_emitters
			if burst_frame == -1 and not emitters.is_empty():
				burst_frame = frame
				burst_usec = elapsed
				for entry in emitters.values(): burst_particles += entry.solver.live_count
		if burst_frame != 231 or burst_particles != 287:
			push_error("Expected the seeded first-player burst on frame 232")
			quit(1)
			return
		print("COIN_BURST_CPU ", JSON.stringify({"run": run_id+1, "frame": burst_frame+1,
			"particles": burst_particles, "native_noise": CoinNoise._native_curl != null,
			"burst_ms": burst_usec/1000.0, "sequence_peak_ms": worst_usec/1000.0}))
		coin.player.finish_coin_object()
		coin.set_active(false)
		coin.queue_free()
		await process_frame
		await process_frame
	host.queue_free()
	await process_frame
	quit()
