extends SceneTree
## Regenerate with Godot --headless --path . --script tools/bake_minion_debris.gd.

const Assets = preload("res://scripts/native_death_assets.gd")
const Particle = preload("res://scripts/native_death_particles.gd")
const BoardProjection = preload("res://scripts/source_board_projection.gd")
const OUTPUT := "res://resources/animations/minion_debris.res"
const FPS := 60
const VARIANTS := 3
const HORIZON := 1.5 # The collision plane only starts moving after this age.

class DustRecorder extends Node3D:
	var active := false
	var events: Array[Vector4] = []
	var count := 0

	func setup(spec: Dictionary, _assets, parent: Node3D, _seed: int) -> void:
		count = Particle.DeathDustSource.burst_size(spec)
		parent.add_child(self)

	func emit_death_from_parent(pos: Vector3, age: float) -> int:
		events.append(Vector4(pos.x, pos.y, pos.z, age))
		return count

	func seek(_age: float) -> void:
		pass

class DebrisRecorder extends Particle:
	func _resolve_collisions(particle: Dictionary, previous: Dictionary, next: Dictionary, normalized: float) -> Dictionary:
		var earliest_kill_age: float = next.kill_age
		var resolved := super._resolve_collisions(particle, previous, next, normalized)
		# Later collision samples cannot make a one-shot fragment visible again.
		resolved.kill_age = minf(earliest_kill_age, float(resolved.kill_age))
		return resolved

	func _new_subemitter(spec: Dictionary, event_type: int) -> Node3D:
		assert(event_type == 2 and spec.system.key in Particle.DUST_SYSTEMS)
		return DustRecorder.new()

func _initialize() -> void:
	call_deferred("bake")

func bake() -> void:
	var assets := Assets.new()
	assets.setup()
	var projection := Node3D.new()
	projection.basis = BoardProjection.REFLECTION
	root.add_child(projection)
	var state: Dictionary = assets.instantiate(assets.manifest.root_labels.minion_death, projection)
	var tracks := {}
	for spec in state.particles.values():
		if int(spec.renderer.data.m_RenderMode) != 4:
			continue
		var variants: Array = []
		for variant in VARIANTS:
			var recorder := DebrisRecorder.new()
			var source: Node3D = spec.node
			source.set_meta("source_renderer_enabled", true)
			var seed_value := 391 * (variant + 1) + tracks.size()
			var input: Dictionary = spec.duplicate()
			input.source_scope_nodes = state.nodes
			recorder.setup(input, assets, projection, seed_value)
			assert(recorder.collision_planes.size() == 1 and recorder.subemitter_templates.size() == 1)
			var frames: Array[ArrayMesh] = []
			var live := PackedInt32Array()
			for frame in range(roundi(HORIZON * FPS) + 1):
				recorder.seek(float(frame) / FPS)
				assert(live.is_empty() or recorder.live_count <= live[-1], "Expired debris reappeared in seed %d at frame %d" % [seed_value, frame])
				var mesh: ArrayMesh
				if recorder.mesh.get_surface_count() > 0:
					mesh = recorder.mesh.duplicate()
					mesh.set_meta(&"immutable_source_mesh", true)
				frames.append(mesh)
				live.append(recorder.live_count)
			var child: Dictionary = recorder.subemitter_templates[0]
			var dust: DustRecorder = child.solver
			assert(live[0] > 0 and live[-1] == 0 and dust.events.size() == recorder.emitted_count)
			while frames.size() > 1 and frames[-2] == null:
				frames.pop_back()
				live.resize(frames.size())
			variants.append({"frames": frames, "live": live, "dust": PackedVector4Array(dust.events), "seed": seed_value})
			tracks[spec.system.key] = {"variants": variants, "dust_source": assets.objects[child.source_key].refs[".m_GameObject"]}
			recorder.free()
		print(assets.objects[spec.system.refs[".m_GameObject"]].name, " ", variants.map(func(v): return v.frames.size()))
	assert(tracks.size() == 4)
	var resource := Resource.new()
	resource.set_meta(&"fps", FPS)
	resource.set_meta(&"tracks", tracks)
	var error := ResourceSaver.save(resource, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	if error != OK:
		push_error("Could not save minion debris: %s" % error_string(error))
	projection.free()
	quit(error)
