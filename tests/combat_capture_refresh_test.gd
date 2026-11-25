extends SceneTree

const CombatAssets = preload("res://scripts/native_combat_assets.gd")
const RenderTexture = preload("res://scripts/native_combat_rendertexture.gd")
const CombatParticles = preload("res://scripts/native_combat_particles.gd")

class CountedCapture extends RenderTexture:
	var pass_updates := 0

	func _update_pass_parameters(entry: Dictionary) -> void:
		pass_updates += 1
		super._update_pass_parameters(entry)

class ParticleBranch extends Node3D:
	var source_node: Node3D
	var capture_camera_right := Vector3.ZERO
	var capture_camera_up := Vector3.ZERO
	var elapsed_seconds := 0.0
	var seeks := 0

	func seek(_seconds: float) -> void:
		seeks += 1

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var projection := Node3D.new()
	root.add_child(projection)
	var owner := Node3D.new()
	var source := Node3D.new()
	projection.add_child(owner)
	projection.add_child(source)
	var mesh := MeshInstance3D.new()
	mesh.mesh = QuadMesh.new()
	mesh.layers = 4
	source.add_child(mesh)

	# Fireball uses mode 5: distinct main and bloom captures with color/alpha mirrors.
	var assets := CombatAssets.new()
	assets.rendertexture_records.append({
		"key":"test:1", "class_name":"RenderToTexture",
		"refs":{".m_GameObject":"owner", ".m_ObjectToRender":"source"},
		"data":{"m_Width":2.0, "m_Height":2.0, "m_Resolution":16, "m_RenderMaterial":5,
			"m_RealtimeRender":true, "m_HideRenderObject":true, "m_BloomThreshold":0.25,
			"m_BloomIntensity":1.0, "m_BlurAmount":0.0}
	})
	var capture := CountedCapture.new()
	root.add_child(capture)
	capture.setup({"nodes":{"owner":owner, "source":source}, "renderers":{}, "materials":{}}, assets, projection, 1)
	var entry: Dictionary = capture.entries[0]
	var initial_meshes: Array = entry.geometry.meshes
	assert(entry.captures.size() == 2 and entry.bloom_steps.size() == 3)
	entry.plane.material_override.set_shader_parameter("_Cutoff", 7.0)
	capture.sync(0.1)
	assert(is_same(initial_meshes, entry.geometry.meshes))
	assert(entry.updates == 2 and capture.pass_updates == 1 and mesh.layers == 0)
	assert(is_equal_approx(entry.plane.material_override.get_shader_parameter("_Cutoff"), 1.0))
	_check_mode(entry, SubViewport.UPDATE_ALWAYS)

	owner.hide()
	owner.scale = Vector3.ONE * 2.0
	mesh.position = Vector3.RIGHT
	var late_mesh := MeshInstance3D.new()
	late_mesh.mesh = mesh.mesh
	late_mesh.layers = 8
	source.add_child(late_mesh)
	capture.sync(0.2)
	assert(not is_same(initial_meshes, entry.geometry.meshes))
	_check_mode(entry, SubViewport.UPDATE_DISABLED)
	assert(late_mesh.layers == 0 and not entry.plane.visible)
	for pair in entry.captures:
		assert(not pair.mirrors.has(late_mesh.get_instance_id()))
		assert(pair.mirrors[mesh.get_instance_id()].color.position == Vector3.ZERO)
		assert(is_equal_approx(pair.color.camera.size, 2.0))

	# A one-shot capture must retain changes made while its owner is hidden.
	assert(capture.set_source_property("1", "m_RealtimeRender", false))
	assert(capture.set_source_property("1", "m_BlurAmount", 0.5))
	assert(capture.set_source_property("1", "m_BloomThreshold", 0.5))
	capture.sync(0.3)
	assert(capture.pass_updates == 1 and entry.updates == 2)
	_check_mode(entry, SubViewport.UPDATE_DISABLED)
	owner.show()
	capture.sync(0.4)
	assert(capture.pass_updates == 2 and entry.updates == 3 and entry.plane.visible)
	_check_mode(entry, SubViewport.UPDATE_ALWAYS)
	for pair in entry.captures:
		assert(pair.mirrors.has(late_mesh.get_instance_id()))
		for kind in ["color", "alpha"]:
			assert(pair.mirrors[mesh.get_instance_id()][kind].position == Vector3.RIGHT)
			assert(is_equal_approx(pair[kind].camera.size, 4.0))
	for step in entry.bloom_steps:
		assert(is_equal_approx(step.material.get_shader_parameter("_Intensity"), 2.0))
	assert(entry.blur.material.get_shader_parameter("_BlurOffsets") == Vector4.ONE * 0.5)
	capture.sync(0.5)
	assert(entry.updates == 3 and capture.pass_updates == 2)
	_check_mode(entry, SubViewport.UPDATE_DISABLED)
	assert(capture.set_source_property("1", "m_BloomThreshold", 0.5))
	capture.sync(0.55)
	assert(entry.updates == 4 and capture.pass_updates == 2)
	assert(capture.set_source_property("1", "m_RealtimeRender", true))
	capture.sync(0.6)
	var branch := ParticleBranch.new()
	projection.add_child(branch)
	branch.source_node = source
	late_mesh.reparent(branch)
	capture.state.particle_players = {"external":{"node":branch}}
	capture.sync(0.7)
	assert(branch.seeks == 1 and late_mesh.layers == 0 and entry.geometry.meshes.count(late_mesh) == 1)
	var external_meshes: Array = entry.geometry.meshes
	branch.position = Vector3.UP
	capture.sync(0.8)
	assert(is_same(external_meshes, entry.geometry.meshes) and branch.seeks == 1)
	# Registry changes can happen without a source-tree signal.
	capture.state.particle_players.clear()
	capture.sync(0.9)
	assert(late_mesh.layers == 8 and not entry.geometry.meshes.has(late_mesh))
	late_mesh.reparent(source)
	capture.sync(1.0)
	assert(late_mesh.layers == 0 and entry.geometry.meshes.has(late_mesh))
	var transient := MeshInstance3D.new()
	late_mesh.add_child(transient)
	capture.sync(1.1)
	assert(entry.geometry.meshes.has(transient))
	transient.free()
	capture.sync(1.2)
	assert(entry.geometry.meshes.size() == 2)
	capture.dispose()
	_check_mode(entry, SubViewport.UPDATE_DISABLED)
	assert(mesh.layers == 4 and late_mesh.layers == 8)
	assert(entry.geometry.watched.is_empty() and entry.geometry.meshes.is_empty())
	capture.free()
	projection.free()
	_check_glow_input()
	_check_blast_mark()
	_check_authored_impact_mark()
	print("COMBAT_CAPTURE_REFRESH_PASS")
	quit()

func _check_glow_input() -> void:
	var projection := Node3D.new()
	root.add_child(projection)
	var plane := MeshInstance3D.new()
	plane.mesh = QuadMesh.new()
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/native_combat_area_render.gdshader")
	plane.material_override = material
	projection.add_child(plane)
	var source := MeshInstance3D.new()
	source.mesh = ArrayMesh.new()
	projection.add_child(source)
	var assets := CombatAssets.new()
	assets.rendertexture_records.append({
		"key":"glow:1", "class_name":"OffScreenRenderFX",
		"refs":{".m_GameObject":"plane", ".ObjectToRender":"source"},
		"data":{"RenderResolutionX":16, "RenderResolutionY":16}
	})
	var capture := RenderTexture.new()
	projection.add_child(capture)
	capture.setup({"nodes":{"plane":plane, "source":source}, "renderers":{"plane":plane}}, assets, projection, 1)
	assert(not capture.can_skip_glow(plane))
	source.mesh = QuadMesh.new()
	capture.sync(0.1)
	assert(not capture.can_skip_glow(plane))
	source.hide()
	capture.sync(0.2)
	assert(capture.can_skip_glow(plane))
	source.show()
	capture.sync(0.3)
	assert(not capture.can_skip_glow(plane))
	source.mesh = ArrayMesh.new()
	capture.sync(0.4)
	assert(capture.can_skip_glow(plane))
	material.set_shader_parameter("_MainTex", null)
	assert(not capture.can_skip_glow(plane))
	capture.dispose()
	projection.free()

func _check_blast_mark() -> void:
	var source := RenderTexture.plane_mesh(2.0, 2.0)
	var arrays := source.surface_get_arrays(0)
	var surface := CombatParticles.BlastMarkSurface.new()
	var target := ArrayMesh.new()
	surface.submit(target, arrays)
	var bounds := target.get_aabb()
	target.surface_set_name(0, "original quad")
	var faded := arrays.duplicate()
	faded[Mesh.ARRAY_COLOR] = PackedColorArray([Color(0.5, 0.3, 0.75, 0.2), Color.WHITE, Color.TRANSPARENT, Color(-0.1, 1.2, 0.6, 0.5)])
	var reference := ArrayMesh.new()
	reference.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, faded, [], {}, Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)
	var expected: PackedByteArray = RenderingServer.mesh_get_surface(reference.get_rid(), 0).attribute_data
	assert(surface._attributes(faded[Mesh.ARRAY_COLOR], faded[Mesh.ARRAY_TEX_UV]) == expected)
	surface.submit(target, faded)
	assert(target.get_surface_count() == 1 and target.surface_get_name(0) == "original quad" and target.get_aabb() == bounds)
	if RenderingServer.get_rendering_device() != null:
		assert(RenderingServer.mesh_get_surface(target.get_rid(), 0).attribute_data == expected)
	var expanded := faded.duplicate()
	var vertices: PackedVector3Array = faded[Mesh.ARRAY_VERTEX].duplicate()
	vertices[0] -= Vector3.RIGHT
	expanded[Mesh.ARRAY_VERTEX] = vertices
	surface.submit(target, expanded)
	assert(target.surface_get_name(0) != "original quad" and target.get_aabb() != bounds)
	target.clear_surfaces()
	surface.submit(target, expanded)
	assert(target.get_surface_count() == 1 and target.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] == vertices)

func _check_authored_impact_mark() -> void:
	var source_assets := CombatAssets.new()
	source_assets.setup()
	var system: Dictionary = source_assets.objects[CombatParticles.FIREBALL_BLAST_MARK]
	var renderer := source_assets.component(system.refs[".m_GameObject"], "ParticleSystemRenderer")
	var anchor := Node3D.new()
	root.add_child(anchor)
	var solver := CombatParticles.new()
	var reference := CombatParticles.new()
	var spec := {"system":system, "renderer":renderer, "node":anchor}
	for player in [solver, reference]:
		player.retain_screen_depth_surface = true
		player.setup(spec, source_assets, anchor, 1047)
	# Select the mobile submission path explicitly on the headless dummy renderer.
	solver._blast_mark_surface = CombatParticles.BlastMarkSurface.new()
	reference._blast_mark_surface = null
	solver.seek(0.05)
	reference.seek(0.05)
	assert(solver.live_count == 1)
	var initial_extent := solver.mesh.get_aabb().size
	solver.seek(0.2)
	reference.seek(0.2)
	var full_bounds := solver.mesh.get_aabb()
	assert(initial_extent.length_squared() < full_bounds.size.length_squared())
	solver.mesh.surface_set_name(0, "expanded mark")
	var initial_color: PackedColorArray = solver.mesh.get_meta(&"screen_mask_source_arrays")[0][Mesh.ARRAY_COLOR]
	for frame in range(1, 121):
		var seconds := 0.2 + frame / 60.0
		reference.mesh.surface_set_name(0, "previous surface")
		reference.seek(seconds)
		solver.seek(seconds)
		assert(reference.mesh.surface_get_name(0) != "previous surface")
		assert(solver.mesh.surface_get_name(0) == "expanded mark")
		var sampled: Array = solver.mesh.get_meta(&"screen_mask_source_arrays")[0]
		assert(sampled == reference.mesh.get_meta(&"screen_mask_source_arrays")[0])
		var attribute_bytes: PackedByteArray = RenderingServer.mesh_get_surface(reference.mesh.get_rid(), 0).attribute_data
		assert(solver._blast_mark_surface._attributes(sampled[Mesh.ARRAY_COLOR], sampled[Mesh.ARRAY_TEX_UV]) == attribute_bytes)
	var fade_color: PackedColorArray = solver.mesh.get_meta(&"screen_mask_source_arrays")[0][Mesh.ARRAY_COLOR]
	assert(solver.mesh.surface_get_name(0) == "expanded mark" and solver.mesh.get_aabb() == full_bounds)
	assert(initial_color != fade_color)
	solver.seek(3.1)
	assert(solver.live_count == 0 and solver.mesh.get_surface_count() == 0)
	anchor.free()

func _check_mode(entry: Dictionary, mode: SubViewport.UpdateMode) -> void:
	for pair in entry.captures:
		for kind in ["color", "alpha"]:
			assert(pair[kind].view.render_target_update_mode == mode)
	for pass_state in entry.passes:
		assert(pass_state.view.render_target_update_mode == mode)
