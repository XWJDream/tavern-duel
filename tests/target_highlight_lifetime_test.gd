extends SceneTree

const Highlight = preload("res://scripts/native_target_highlight_gpu.gd")
const Assets = preload("res://scripts/native_state_assets.gd")

class MaterialProbe extends "res://scripts/native_target_highlight_gpu.gd":
	var mask: Texture2D

	func refresh(id) -> bool:
		var entry: Dictionary = entries[id]
		entry.mask = mask
		if entry.material is ShaderMaterial:
			entry.material.set_shader_parameter("_MainTex", mask)
		return true

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var renderer := Highlight.new()
	root.add_child(renderer)
	var actor := Node3D.new()
	root.add_child(actor)
	var mesh := MeshInstance3D.new()
	actor.add_child(mesh)
	var pivot := Node3D.new()
	var silhouette := Node3D.new()
	actor.add_child(pivot)
	pivot.add_child(silhouette)
	pivot.transform = Transform3D(Basis(Vector3.UP, 0.4), Vector3.RIGHT)
	silhouette.position = Vector3(0.5, 1.0, 2.0)
	mesh.scale = Vector3(0.75, 1.25, 0.5)
	var expected := pivot.transform * silhouette.transform
	assert(renderer.relative_transform(silhouette, actor) == expected)
	assert(renderer.relative_transform(silhouette, mesh) == mesh.transform.affine_inverse() * expected)
	var stack := Node.new()
	renderer.add_child(stack)
	var pipeline := {"signature": "actor", "users": 1, "textures": [], "passes": [], "root": stack}
	renderer.entries["actor"] = {"mesh": mesh}
	renderer.gpu_pipelines["actor"] = pipeline
	renderer._pipelines_by_shape["actor"] = pipeline

	actor.free()
	renderer.retire_actor("actor")
	renderer.retire_actor("actor")
	assert(renderer.entries.is_empty())
	assert(renderer.gpu_pipelines.is_empty() and renderer._pipelines_by_shape.is_empty())
	assert(renderer._idle_pass_stacks.size() == 1)

	renderer.free()
	_check_material_reuse()
	print("TARGET_HIGHLIGHT_LIFETIME_PASS")
	quit()

func _check_material_reuse() -> void:
	var renderer := MaterialProbe.new()
	root.add_child(renderer)
	var assets := Assets.new()
	assets.setup(null, "res://assets/original_summon_v31/")
	var channels: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/original_targeting_v34/data/mesh_color_channels.json"))
	assets.mesh_color_channels.merge(channels.get("meshes", channels), true)
	renderer.setup(null, assets)
	var actor := Node3D.new()
	root.add_child(actor)
	var plane := Node3D.new()
	actor.add_child(plane)
	var plane_key: String = renderer.bindings.models.minion.plane.key
	var geometry := {"root": actor, "nodes": {plane_key: plane}}
	renderer.mask = PlaceholderTexture2D.new()
	assert(renderer.set_actor_state("unit", geometry, "minion", 6))
	var entry: Dictionary = renderer.entries.unit
	var ready: ShaderMaterial = entry.material
	var ready_color: Color = ready.get_shader_parameter("_Color")
	renderer.hide("unit")
	renderer.advance(0.0, 4.0)
	assert(not entry.mesh.visible)
	assert(renderer.set_actor_state("unit", geometry, "minion", 6))
	assert(entry.material == ready and ready.get_shader_parameter("_ShaderTime") == 4.0)
	assert(renderer.set_actor_state("unit", geometry, "minion", 26))
	var target: ShaderMaterial = entry.material
	assert(target != ready and target.get_shader_parameter("_Seed") == ready.get_shader_parameter("_Seed"))
	var next_mask := PlaceholderTexture2D.new()
	renderer.mask = next_mask
	assert(renderer.set_actor_state("unit", geometry, "minion", 6))
	assert(entry.material == ready and ready.get_shader_parameter("_MainTex") == next_mask)
	assert(ready.get_shader_parameter("_Color") == ready_color)
	assert(renderer.set_actor_state("unit", geometry, "minion", 26) and entry.material == target)
	renderer.retire_actor("unit")
	assert(renderer.entries.is_empty())
	actor.free()
	renderer.free()
