extends SceneTree

const SpatialScene = preload("res://scenes/presentation/spatial_actors.tscn")
const SpatialScript = preload("res://scripts/classic_spatial.gd")

class Host extends Node:
	var native_initial_loading = true
	var source_projection = null

func _initialize():
	call_deferred("run")

func run():
	var host := Host.new()
	root.add_child(host)
	for use_scene in [true, false]:
		var view := SubViewport.new()
		view.size = Vector2i(1600, 900)
		host.add_child(view)
		var spatial = SpatialScene.instantiate() if use_scene else SpatialScript.new()
		view.add_child(spatial)
		var authored_rig = spatial.get_node_or_null("WorldRig")
		if use_scene:
			authored_rig.get_node("SoftWarmBoardLight").light_energy = 0.71
			authored_rig.get_node("RegisteredTopDownCamera").position.x = 0.25
		spatial.setup(host)
		spatial.setup(host)
		assert(spatial.get_node("WorldRig").get_child_count() == 4)
		assert(spatial.camera == spatial.get_node("WorldRig/RegisteredTopDownCamera"))
		assert(is_equal_approx(spatial.camera.size, 9.0))
		assert(view.own_world_3d and view.transparent_bg)
		var environment: Environment = spatial.get_node("WorldRig/WorldEnvironment").environment
		assert(environment.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR)
		assert(is_equal_approx(environment.ambient_light_energy, 0.33))
		if use_scene:
			assert(spatial.get_node("WorldRig") == authored_rig)
			spatial._sync_projection_camera()
			assert(is_equal_approx(spatial.camera.position.x, 0.25))
			assert(is_equal_approx(authored_rig.get_node("SoftWarmBoardLight").light_energy, 0.71))
		var actor: Node3D = spatial.minion_scene.instantiate()
		var projection: Node3D = actor.get_node("Projection")
		var expected: Basis = spatial._drag_source_basis() * 0.78
		assert(projection.basis.is_equal_approx(expected))
		var builds := [0]
		var make_mesh := func():
			builds[0] += 1
			return ArrayMesh.new()
		var first: MeshInstance3D = spatial._add_cached(spatial, "fixture", make_mesh, null)
		var second: MeshInstance3D = spatial._add_cached(spatial, "fixture", make_mesh, null)
		assert(first.mesh == second.mesh and builds[0] == 1)
		actor.free()
		view.queue_free()
	await process_frame
	host.queue_free()
	print("SPATIAL_SCENE_COMPOSITION_PASS authored rig reuse, Inspector values, script compatibility, minion scene basis")
	quit()
