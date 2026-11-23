extends SceneTree

const Assets = preload("res://scripts/native_endgame_assets.gd")
const Screen = preload("res://scripts/native_endgame_screen.gd")
const Endgame = preload("res://scripts/native_endgame.gd")
const BackgroundPasses = preload("res://scripts/native_endgame_background_passes.gd")

class CountedAssets extends Assets:
	var built := 0

	func _build_node(key: String, parent: Node3D, path: String, state: Dictionary, allowed: Array, queued_children: Variant=null):
		built += 1
		super._build_node(key, parent, path, state, allowed, queued_children)

class Board extends Node3D:
	var camera := Camera3D.new()

	func screen_to_world(_point: Vector2, _depth: float) -> Vector3:
		return Vector3.ZERO

class Host extends Node:
	var headless := false
	var busy := false
	var game_over := false
	var flow := {"phase":"playing"}
	var presentation_size := Vector2(320,180)
	var presentation_offset := Vector2.ZERO
	var board_render_target_size := Vector2i(320,180)
	var world_canvas := Node2D.new()
	var spatial_scene := Board.new()

	func _ready() -> void:
		add_child(world_canvas)
		add_child(spatial_scene)
		spatial_scene.add_child(spatial_scene.camera)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var assets := CountedAssets.new()
	assets.setup()
	var host := Host.new()
	root.add_child(host)
	var screen := Screen.new()
	host.add_child(screen)
	screen.setup(host, assets)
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
	host.free()
	print("RESULT_SCREEN_DATA_PASS")
	quit()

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
		var done := screen.refill_screen_step()
		assert(assets.built > before and assets.built - before <= Screen.REFILL_NODES_PER_STEP)
		assert(not screen._prepared_screens[true].state.root.is_visible_in_tree())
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
	assert(screen.show({"outcome":"win", "hero_cards":["HERO_08","HERO_07"]}))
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
	while controller._refilling:
		before = assets.built
		controller._next_refill_us = 0
		controller.advance(0.0)
		assert(assets.built - before <= Screen.REFILL_NODES_PER_STEP)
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

