extends SceneTree

const Highlight = preload("res://scripts/native_target_highlight_gpu.gd")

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
	print("TARGET_HIGHLIGHT_LIFETIME_PASS")
	quit()
