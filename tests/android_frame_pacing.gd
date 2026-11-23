extends Node
## Installed only in the dedicated Android measurement build by the host tool.
const DIRECTORY := "/storage/emulated/0/Android/data/org.dot.tavernduel.fpsaudit/files"
var output: FileAccess
var game
var clock

func _ready() -> void:
	game = get_parent()
	if FileAccess.file_exists(DIRECTORY + "/soak.flag"): game.startup_mode = "normal"
	output = FileAccess.open(DIRECTORY + "/performance.txt", FileAccess.WRITE)
	call_deferred("run")

func emit_line(parts: Array) -> void:
	var line := ""
	for part in parts: line += str(part)
	output.store_line(line)
	output.flush()

func run() -> void:
	clock = Engine.get_singleton("JavaClassWrapper").wrap("java.lang.System")
	while game.native_initial_loading: await get_tree().process_frame
	emit_line(["PHONEAUDIT READY"])
	emit_line(["PHONEAUDIT REFRESH ", get_node("/root/AndroidFrameRate").get_audit()])
	if FileAccess.file_exists(DIRECTORY + "/soak.flag"):
		await preload("res://tests/android_match_soak.gd").new().run(game, clock, emit_line)
	else:
		for pass_name in ["first", "repeat"]:
			game.start_match("practice")
			game.flow.test_clock_delta = 0
			game.max_mana = 10
			game.mana = 10
			game.tutorial_hint = false
			await get_tree().create_timer(3.0).timeout
			for stage in ["idle","summon","attack","battlecry"]:
				await measure(pass_name,stage)
			emit_line(["PHONEAUDIT OUTCOME ",pass_name," ",game.health," ",game.allies.size()," ",game.enemies.size()," ",game.busy])
	emit_line(["PHONEAUDIT DONE"])

func measure(pass_name: String, stage: String) -> void:
	var start: int = clock.nanoTime()
	var accepted := true
	var targeted := false
	match stage:
		"summon", "battlecry":
			var key := "CS2_179" if stage=="summon" else "CS2_189"
			var index: int = game.cards.find_custom(func(c): return c.key == key)
			accepted = game.play_card(index,game.source_phone_layout.snapshot.items.friendly_play.center,1)
		"attack":
			var enemy: Dictionary = game.enemies[0]
			accepted = game.attack(game.allies[0],{"type":"unit","unit":enemy,"pos":enemy.pos})
	var seconds := 5.0 if stage=="idle" else (4.0 if stage=="battlecry" else 3.0)
	while clock.nanoTime() - start < seconds*1e9:
		await get_tree().process_frame
		if stage=="battlecry" and accepted and not targeted and not game.pending_battlecry.is_empty():
			game._resolve_target(game.source_phone_layout.snapshot.items.opposing_hero.center)
			targeted = true
	var end: int = clock.nanoTime()
	emit_line(["PHONEAUDIT WINDOW ",JSON.stringify({"phase":pass_name+"."+stage,"start_ns":str(start),"end_ns":str(end),"accepted":accepted,"targeted":targeted})])
