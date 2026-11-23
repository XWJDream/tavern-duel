extends SceneTree
## Godot --headless --path . --script tools/bake_combat_particle_clips.gd

const CombatAssets = preload("res://scripts/native_combat_assets.gd")
const DeathAssets = preload("res://scripts/native_death_assets.gd")
const StatusAssets = preload("res://scripts/native_state_assets.gd")
const Particle = preload("res://scripts/native_combat_particles.gd")
const DeathParticle = preload("res://scripts/native_death_particles.gd")
const StatusParticle = preload("res://scripts/native_status_particles.gd")
const BoardProjection = preload("res://scripts/source_board_projection.gd")
const REFLECTION := BoardProjection.REFLECTION
const ARCHER := "cab-e988daf8172a43d0c6716d70aa00e51e:"
const ARCHER_SPARKS := ARCHER + "3153830384159502856"
const FPS := 60
const OUTPUT := "res://resources/animations/combat_particle_clips.res"
const HELLFIRE := "cab-8e3755b5c7f289df2f238a71420d2eae:"
const MINION_EFFECTS := "cab-69c88b234dfa427e02d1fcee9337ae34:"

class Track:
	var solver: Node3D
	var source_object: String
	var frames: Array[PackedFloat32Array] = []
	var samples := PackedVector4Array()
	var capacity := 0
	var bounds := AABB()

	func record() -> void:
		var sample := PackedFloat32Array()
		if solver.mesh.get_surface_count() > 0:
			sample = record_quads(solver.mesh.surface_get_arrays(0))
		frames.append(sample)
		capacity = maxi(capacity, sample.size() >> 4)
		samples.append(Vector4(solver.live_count, solver.emitted_count, solver.death_events, solver.subemitter_emitted))

	func record_quads(arrays: Array) -> PackedFloat32Array:
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var mode: int = solver.source_renderer.m_RenderMode
		var velocities := PackedVector3Array()
		if mode == 1:
			assert(solver.source_renderer.m_RotateWithStretchDirection)
			var motion: Basis = solver._motion_basis(solver._emitter_transform(), solver._emitter_scale())
			for particle in solver.particles:
				var age: float = solver.simulation_time - particle.birth
				if age < 0.0 or age >= float(particle.life): continue
				var state: Dictionary = solver._particle_state(particle, age)
				velocities.append(REFLECTION * motion * state.get("render_velocity", state.velocity))
			assert(velocities.size() * 4 == points.size())
		var result := PackedFloat32Array()
		for corner in range(0, points.size(), 4):
			var x := (points[corner + 1] - points[corner]) * 0.5
			var y := (points[corner + 1] - points[corner + 2]) * 0.5
			if x.is_zero_approx() or y.is_zero_approx():
				continue # Invisible carrier or zero-size end of a size curve.
			assert(mode in [0, 1])
			var center := REFLECTION * ((points[corner] + points[corner + 2]) * 0.5)
			var radius := Vector3.ONE * (x.length() + y.length())
			bounds = bounds.merge(AABB(center - radius, radius * 2.0))
			var color := colors[corner]
			var uv := uvs[corner]
			var uv_extent := uvs[corner + 2] - uv
			result.append_array(PackedFloat32Array([center.x, center.y, center.z, y.length()]))
			if mode == 1:
				var velocity := velocities[corner >> 2]
				result.append_array(PackedFloat32Array([velocity.x, velocity.y, velocity.z, x.length()]))
			else:
				result.append_array(PackedFloat32Array([x.x, x.y, y.x, y.y]))
			result.append_array(PackedFloat32Array([color.r, color.g, color.b, color.a, uv.x, uv.y, uv_extent.x, uv_extent.y]))
		return result

	func finish(assets) -> Dictionary:
		var audit: Dictionary = solver.get_audit()
		audit.erase("subemitter_audits")
		var track := {"audit": audit, "samples": samples, "source_object": source_object}
		if capacity == 0: return track
		# Four RGBA texels per quad. Each image row is a complete frame.
		var image := Image.create_empty(capacity * 4, frames.size(), false, Image.FORMAT_RGBAH)
		for frame in frames.size():
			var values := frames[frame]
			for texel in range(values.size() >> 2):
				var offset := texel * 4
				image.set_pixel(texel, frame, Color(values[offset], values[offset + 1], values[offset + 2], values[offset + 3]))
		var renderer: Dictionary = assets.component(source_object, "ParticleSystemRenderer")
		track.merge({
			"image": image, "mesh": make_quads(capacity, bounds), "renderer": renderer,
			"stretched": int(solver.source_renderer.m_RenderMode) == 1,
		})
		return track

	static func make_quads(count: int, aabb: AABB) -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		var vertices := PackedVector3Array()
		var indices := PackedInt32Array()
		var uvs := PackedVector2Array()
		for quad in count:
			var first := vertices.size()
			vertices.append_array([Vector3(-1, 1, 0), Vector3(1, 1, 0), Vector3(1, -1, 0), Vector3(-1, -1, 0)])
			uvs.append_array([Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN])
			indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.custom_aabb = aabb
		return mesh

func _initialize() -> void:
	call_deferred("bake")

func bake() -> void:
	var tracks := {}
	var combat := CombatAssets.new()
	combat.setup()
	record_prefab(tracks, combat, Particle, HELLFIRE + "8336597855351940561", [HELLFIRE + "-5905005998051154479"], 1)
	record_prefab(tracks, combat, Particle, HELLFIRE + "1227651292837926997", [HELLFIRE + "9077948716024092757"], 1)
	# Both spark emitters and their collision plane have fixed relative poses
	# under the impact's BlastRoot. The moving missile keeps its live solver.
	var archer := preload("res://scripts/native_source_manifest.gd").load_manifest("res://assets/original_combat_v32/archer/manifest.json")
	combat.objects = combat.objects.duplicate()
	combat.objects.merge(archer.objects, true)
	combat._prepare_render_order()
	record_prefab(tracks, combat, Particle, ARCHER + "-8397184237054250488", [ARCHER + "6856123130566619656", ARCHER_SPARKS], 3)
	var death := DeathAssets.new()
	death.setup()
	record_prefab(tracks, death, DeathParticle, death.manifest.root_labels.minion_death, [
		MINION_EFFECTS + "-8936001990249990343", # FX_GasRelease1
		MINION_EFFECTS + "5958874754754754361", # FX_RockEmitter
		MINION_EFFECTS + "-3634036659372542151", # Direct play of the rock subemitter
	], 3)
	var status := StatusAssets.new()
	status.setup()
	record_prefab(tracks, status, StatusParticle, MINION_EFFECTS + "4450909134831995449", [MINION_EFFECTS + "9074186161103620665"], 3)
	var resource := Resource.new()
	resource.set_meta(&"fps", FPS)
	resource.set_meta(&"tracks", tracks)
	var error := ResourceSaver.save(resource, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	if error != OK: push_error("Could not save particle clips: " + error_string(error))
	quit(error)

func record_prefab(output: Dictionary, assets, script: GDScript, key: String, emitters: Array, variants: int) -> void:
	var projection := Node3D.new()
	projection.basis = REFLECTION
	root.add_child(projection)
	var state: Dictionary = assets.instantiate(key, projection)
	for index in emitters.size():
		var object_key: String = emitters[index]
		var spec: Dictionary = state.particles[object_key].duplicate()
		spec.source_scope_nodes = state.nodes
		spec.autoplay = true
		var clips := []
		for variant in variants:
			clips.append(record_clip(assets, script, spec, projection, 391 * (variant + 1) + index))
		output[spec.system.key] = {"root": key, "clips": clips}
		print(assets.objects[key].name, "/", assets.objects[object_key].name, " ", clips.size(), " variants")
	projection.free()

func record_clip(assets, script: GDScript, spec: Dictionary, projection: Node3D, seed_value: int) -> Dictionary:
	var solver := script.new() as Node3D
	solver.setup(spec, assets, projection, seed_value)
	var tracks: Array[Track] = [make_track(solver, spec.system.refs[".m_GameObject"])]
	for child in solver.subemitter_templates:
		assert(child.solver.subemitter_templates.is_empty())
		tracks.append(make_track(child.solver, assets.objects[child.source_key].refs[".m_GameObject"]))
	for frame in range(FPS * 4):
		solver.seek(float(frame) / FPS)
		for track in tracks:
			track.record()
		if not solver.active and frame >= ceili(solver.duration * FPS): break
	assert(not solver.active and tracks[0].samples.size() < FPS * 4)
	var layers := []
	for track in tracks:
		layers.append(track.finish(assets))
	assert(layers.any(func(layer): return layer.has("image")))
	var clip := {"layers": layers, "duration": solver.duration, "seed": seed_value}
	solver.free()
	return clip

func make_track(solver: Node3D, source_object: String) -> Track:
	assert(not bool(solver.raw.looping) and int(solver.raw.moveWithTransform) == 0)
	assert(not bool(solver.raw.CollisionModule.enabled) or (source_object == ARCHER_SPARKS and solver.collision_planes.size() == 1))
	assert(float(solver.source_renderer.m_MinParticleSize) == 0.0)
	solver.capture_camera_right = Vector3.RIGHT
	solver.capture_camera_up = Vector3.UP
	var track := Track.new()
	track.solver = solver
	track.source_object = source_object
	return track
