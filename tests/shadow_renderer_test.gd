extends SceneTree
const Geometry = preload("res://scripts/presentation/card_geometry.gd")
const Renderer = preload("res://scripts/presentation/shadow_renderer.gd")
const Primitives = preload("res://scripts/presentation/draw_primitives.gd")
const SHADOW_HASH = "53d9b880cc40e2dbdcee456bd3288365385775d505c51356a354fff5efd4c35d"
const SHADOW_HASH_LINUX_X86_64 = "23c94cf0b071766824be101bd8c09cfbed653137817c075461d153b06c575c63"

class CountingGeometry extends Geometry:
	var pose_samples := 0
	func card_shadow_pose(card: Dictionary) -> Dictionary:
		pose_samples += 1
		return super.card_shadow_pose(card)

class Surface extends Node2D:
	var geometry := CountingGeometry.new()
	var renderer := Renderer.new()
	var primitives := Primitives.new()
	var done := false
	func _draw():
		if done: return
		var card := {"pos": Vector2(80, 90), "angle": 0.17, "scale": 0.8, "lift": 50.0, "spring": Vector2(2, -4)}
		var unit := {"pos": Vector2(100, 200), "lift": 0.0, "scale": 1.0}
		var before := var_to_bytes([card, unit])
		renderer.draw_card(self, card, geometry, Vector2(3, -2))
		assert(geometry.pose_samples == 1, "One projected shadow samples its pose once for twelve layers")
		renderer.draw_unit(self, unit, geometry, primitives, Vector2(3, -2))
		assert(geometry.unit_shadow_meshes.size() == 12)
		assert(var_to_bytes([card, unit]) == before)
		unit.lift = 13.0
		renderer.draw_unit(self, unit, geometry, primitives, Vector2.ZERO)
		unit.native_summon_hidden = true
		renderer.draw_unit(self, unit, geometry, primitives, Vector2.ZERO)
		var cards := [card.duplicate(), card.duplicate(), card.duplicate()]
		cards[0].lift = 0.0
		cards[1].returning = true
		before = var_to_bytes(cards)
		renderer.draw_hand(self, cards, 2, -1, geometry, Vector2.ZERO)
		assert(geometry.pose_samples == 2 and geometry.hand_shadow_meshes.size() == 5)
		assert(var_to_bytes(cards) == before, "Rendering keeps visual records unchanged")
		done = true

func _initialize(): call_deferred("run")

func run():
	var geometry := Geometry.new()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for i in 80:
		var card := {"pos": Vector2(123+i*12.3, 490+i*5.7), "angle": float(i-40)*0.017, "scale": 0.47+i*0.013, "lift": float(i-5)*0.97, "spring": Vector2(i*1.7, (i-35)*1.9)}
		if i % 3 == 0: card.phase = "card"
		var pose := geometry.card_shadow_pose(card)
		for layer in range(12, 0, -1):
			var spread: float = pose.softness*(2.0*float(layer-1)/11.0-1.0)
			var outline := geometry.projected_card_outline(pose, spread)
			assert(outline == geometry.card_shadow_outline(card, spread), "Existing callers share exactly the projected geometry")
			ctx.update(outline.to_byte_array())
	# Captured from the original game.gd implementation at 82f7561, before this
	# renderer and shared-pose optimization: 960 complete float32 silhouettes.
	var shadow_hash := SHADOW_HASH_LINUX_X86_64 if OS.has_feature("linux") and OS.has_feature("x86_64") else SHADOW_HASH
	assert(ctx.finish().hex_encode() == shadow_hash)
	var surface := Surface.new()
	root.add_child(surface)
	await process_frame
	await process_frame
	assert(surface.done)
	surface.queue_free()
	await process_frame
	print("SHADOW_RENDERER_PASS exact silhouettes, one pose per shadow, retained meshes and unchanged records")
	quit()
