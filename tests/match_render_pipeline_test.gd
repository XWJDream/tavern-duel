extends SceneTree
const WorldRenderer = preload("res://scripts/presentation/world_renderer.gd")
const PostRenderer = preload("res://scripts/presentation/post_spatial_renderer.gd")

class RecordingWorld extends WorldRenderer:
	var draws := 0
	func draw_world(target: CanvasItem, view: State, primitives: Primitives, hooks: Hooks) -> void:
		draws += 1
		super.draw_world(target, view, primitives, hooks)

class RecordingPost extends PostRenderer:
	var targets: Array[CanvasItem] = []
	func draw_post_spatial(target: CanvasItem, view: State, primitives: Primitives, resources: Resources, hooks: Hooks, effects: Effects) -> void:
		targets.append(target)
		super.draw_post_spatial(target, view, primitives, resources, hooks, effects)

func _initialize(): call_deferred("run")

func run():
	var game = load("res://main.tscn").instantiate()
	game.startup_mode = "practice"
	root.add_child(game)
	game.set_process(false)
	var presentation = game.presentation
	var world = presentation.world
	var post = presentation.post_spatial
	assert(world.get_script().resource_path == "res://scripts/presentation/world_canvas.gd")
	assert(post.get_script().resource_path == "res://scripts/presentation/post_spatial_canvas.gd")
	assert(world.get_signal_connection_list("draw").is_empty() and post.get_signal_connection_list("draw").is_empty(), "Scene scripts own drawing without game draw-signal connections")
	var world_renderer := RecordingWorld.new()
	var post_renderer := RecordingPost.new()
	world.renderer = world_renderer
	post.renderer = post_renderer
	presentation.update_frame(game)
	# Change a final fact after scheduling, as a Tween can do after _process.
	game.shake_offset = Vector2(3, -2)
	await process_frame
	await process_frame
	assert(world.view.shake_offset == game.shake_offset and post.view.shake_offset == game.shake_offset, "Views sample at the draw boundary")
	assert(world.view.resources == game.draw_resources and post.resources == game.draw_resources)
	assert(world.primitives == game.draw_primitives and post.primitives == game.draw_primitives)
	assert(post.effects == game.transient_effects)
	assert(world.view.settled_units.size() + world.view.animating_units.size() == game._presentation_units().size())
	assert(world_renderer.draws > 0 and post_renderer.targets.has(world), "Authored world _draw executes the fallback post pass")
	# Exercise the composite canvas using a headless viewport; no desktop window.
	var viewport := SubViewport.new()
	viewport.size = Vector2i(8, 8)
	root.add_child(viewport)
	game.spatial_view = viewport
	game.spatial_post = post
	post.visible = true
	post_renderer.targets.clear()
	presentation.update_frame(game)
	await process_frame
	await process_frame
	assert(world.view.has_spatial_layer and post.view.has_spatial_layer)
	assert(post_renderer.targets.has(post) and not post_renderer.targets.has(world), "Spatial mode draws the authored composite canvas exactly once per draw")
	post_renderer.targets.clear()
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var texture := ImageTexture.create_from_image(image)
	game._on_card_texture_ready(game.cards[0].key, texture, game.native_card_renderer)
	await process_frame
	await process_frame
	assert(post_renderer.targets.has(post), "Async card completion invalidates the composite while the game is paused")
	post_renderer.targets.clear()
	game.spatial_view = null
	post.visible = false
	viewport.queue_free()
	await root.get_node("SoundManager").shutdown_audio()
	game.queue_free()
	await process_frame
	print("MATCH_RENDER_PIPELINE_PASS scene-owned drawing, shared resources, fallback and spatial composition")
	quit()
