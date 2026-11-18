extends SceneTree
const Adapter = preload("res://scripts/presentation/unit_view_adapter.gd")

class Spatial extends Node3D:
	var pieces := {}

class Facts extends Node:
	var source_projection: RefCounted
	var native_highlight: Node
	var native_status: Node
	var spatial_scene: Node3D
	var shake_offset := Vector2(3, -2)
	var selected_unit := 7
	var hover_unit := 7
	var attack_ready := true
	var aiming := true
	var legal := true
	var sleep := true
	var blocked_points: Array[Vector2] = []
	var definitions := {"UNIT": {"keyword": "嘲讽", "art": 0, "color": Color.GREEN, "deathrattle": "token"}}
	var sculpted_glows: Array[Texture2D] = []
	var sculpted_shield: Texture2D
	var sculpted_frame: Texture2D
	func has_attack_ready_glow(_unit): return attack_ready
	func _is_aiming(): return aiming
	func _target_is_legal(_target): return legal
	func _unit_label_is_visible(point: Vector2): return not blocked_points.has(point)
	func has_summoning_sleep(_unit): return sleep
	func sleep_z_samples(_unit):
		return [{"pos": Vector2(40, -44), "scale": 0.62, "alpha": 0.5, "tilt": -0.11}, {"pos": Vector2.ZERO, "scale": 1.0, "alpha": 0.004, "tilt": 0.0}]

func _initialize():
	var facts := Facts.new()
	var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var texture := ImageTexture.create_from_image(image)
	facts.sculpted_glows.assign([texture, texture])
	facts.sculpted_shield = texture
	facts.sculpted_frame = texture
	var unit := {"id": 7, "key": "UNIT", "pos": Vector2(800, 496), "rotation": 0.2, "scale": 1.2, "lift": 10.0, "atk": 3, "hp": 2, "max_hp": 5, "flash": 0.4, "frozen": true}
	var before := var_to_bytes(unit)
	var adapter := Adapter.new()
	var view = adapter.prepare(facts, unit)
	assert(view.body_visible and view.status_visible and not view.has_spatial_body)
	assert(view.origin == Vector2(803, 484) and view.reset_offset == facts.shake_offset)
	assert(is_equal_approx(view.angle, 0.2) and is_equal_approx(view.scale_factor, 1.08))
	assert(view.ready_glow_visible and view.selected_outline_visible and view.target_outline_visible and view.target_hovered)
	assert(view.target_radii == Vector2(80, 103) and view.taunt_visible)
	assert(view.ready_glow_texture == texture and view.ready_glow_rect.is_equal_approx(Rect2(Vector2(-100, -108) * 0.90, Vector2(200, 224) * 0.90)))
	assert(view.portrait_index == 0 and view.portrait_fallback == Color.GREEN)
	assert(view.frozen_visible and view.deathrattle_visible and view.flash == unit.flash)
	assert(view.attack_label_visible and view.health_label_visible and view.status_labels_visible)
	assert(view.attack_text == "3" and view.health_text == "2" and view.health_color == Color("ffb5a0"))
	assert(view.sleep_glyphs.size() == 1)
	var glyph = view.sleep_glyphs[0]
	assert(glyph.origin.is_equal_approx(view.origin + Vector2(40, -44).rotated(0.2) * 1.08))
	assert(is_equal_approx(glyph.angle, 0.09) and is_equal_approx(glyph.scale_factor, 1.08 * 0.62) and glyph.alpha == 0.5)
	facts.blocked_points = [unit.pos + Vector2(-36, 40)]
	assert(adapter.prepare(facts, unit) == view, "A synchronous consumer reuses the adapter scratch resource")
	assert(not view.attack_label_visible and view.health_label_visible)
	facts.native_highlight = Node.new()
	facts.native_status = Node.new()
	adapter.prepare(facts, unit)
	assert(not view.ready_glow_visible and not view.selected_outline_visible and not view.target_outline_visible)
	assert(not view.frozen_visible and not view.deathrattle_visible and view.sleep_glyphs.is_empty())
	facts.spatial_scene = Spatial.new()
	adapter.prepare(facts, unit)
	assert(view.has_spatial_body and view.status_labels_visible)
	facts.spatial_scene.pieces[7] = {"native_actor": true}
	adapter.prepare(facts, unit)
	assert(not view.status_labels_visible and not view.attack_label_visible and not view.health_label_visible)
	unit.native_summon_hidden = true
	adapter.prepare(facts, unit)
	assert(view.body_visible and not view.status_visible, "The summon-hidden flag gates the status pass only")
	unit.erase("native_summon_hidden")
	unit.hidden = true
	adapter.prepare(facts, unit)
	assert(not view.body_visible and not view.status_visible)
	unit.erase("hidden")
	facts.source_projection = RefCounted.new()
	adapter.prepare(facts, unit)
	assert(not view.body_visible and not view.status_visible, "Source projection owns both visual passes")
	assert(var_to_bytes(unit) == before, "Preparing view facts does not mutate the source entity")
	facts.source_projection = null
	facts.native_highlight.free()
	facts.native_highlight = null
	facts.native_status.free()
	facts.native_status = null
	facts.spatial_scene.free()
	facts.spatial_scene = null
	facts.definitions.UNIT.keyword = ""
	unit.hp = -1
	unit.max_hp = -1
	adapter.prepare(facts, unit)
	assert(view.target_radii == Vector2(68, 85) and not view.taunt_visible)
	assert(view.health_text == "0" and view.health_color == Color.WHITE)
	facts.free()
	print("UNIT_VIEW_ADAPTER_PASS source/hidden/spatial gates, final overlays/assets, independent labels, damage, sleep poses and immutable entities")
	quit()
