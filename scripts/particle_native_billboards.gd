extends RefCounted
## Native packing is used when every projected quad fits the authored size
## limits. The caller retains the reference path for clipped or unusual views.
const Topology = preload("res://scripts/particle_parallel_billboards.gd").Topology
const UVTables = preload("res://scripts/particle_uv_sampler.gd")
const Billboards = preload("res://scripts/particle_parallel_billboards.gd")
const Bounds = preload("res://scripts/particle_billboard_size_bound.gd")
var kernel: RefCounted
var unchecked: RefCounted
var draw_data: Dictionary
var draw_renderer: Dictionary
var topology := Topology.new()
var horizontal := false

func setup(raw: Dictionary, renderer: Dictionary) -> bool:
	var mode := int(renderer.get("m_RenderMode", 0))
	if mode not in [0,1,2]: return false
	if raw.CollisionModule.enabled: return false
	if renderer.get("m_MinParticleSize",0.0) != 0 or not ClassDB.class_exists(&"TavernParticleKernel"): return false
	draw_data = raw
	# The native kernel only writes positions and colors. Sample the authored
	# UV animation separately with the same age, particle row and velocity.
	if raw.UVModule.enabled or raw.UVModule.flipU != 0 or raw.UVModule.flipV != 0:
		draw_data = raw.duplicate()
		draw_data.UVModule = raw.UVModule.duplicate()
		draw_data.UVModule.enabled = false
		draw_data.UVModule.flipU = 0.0
		draw_data.UVModule.flipV = 0.0
	draw_renderer = renderer
	kernel = ClassDB.instantiate(&"TavernParticleKernel")
	horizontal = mode == 2
	return kernel.has_method(&"prepare_effect_draw") and kernel.prepare_effect_draw(draw_data, renderer)

func pack(solver, indices: Array[int], states: Array, now: float, frame: Transform3D, motion: Basis, camera: Camera3D) -> Array:
	var active_kernel := kernel
	var custom_axes: bool = not solver.capture_camera_right.is_zero_approx() or not solver.capture_camera_up.is_zero_approx()
	var verify_bounds := custom_axes or camera.projection != Camera3D.PROJECTION_PERSPECTIVE
	if verify_bounds:
		if unchecked == null:
			unchecked = ClassDB.instantiate(&"TavernParticleKernel")
			var no_clamp := draw_renderer.duplicate()
			no_clamp.m_MaxParticleSize = 1e20
			if not unchecked.prepare_effect_draw(draw_data,no_clamp):
				unchecked = null
				return []
		active_kernel = unchecked
	var axes := camera.global_basis.orthonormalized()
	if custom_axes and not horizontal:
		var right: Vector3 = solver.capture_camera_right.normalized() if not solver.capture_camera_right.is_zero_approx() else axes.x
		var up: Vector3 = solver.capture_camera_up.normalized() if not solver.capture_camera_up.is_zero_approx() else axes.y
		if absf(right.dot(up)) > 0.00001: return []
		axes = Basis(right,up,right.cross(up).normalized())
	if horizontal:
		var right: Vector3 = solver.compatibility_basis.x.normalized()
		var up: Vector3 = solver.compatibility_basis.z.normalized()
		axes = Basis(right,up,right.cross(up).normalized())
	var projection := camera.get_camera_projection()
	var data: Array = active_kernel.pack_effect_geometry(solver.particles, indices, states, now, solver.stop_time,
		frame, motion, axes, camera.get_camera_transform(), projection, camera.global_transform,
		camera.get_viewport().get_visible_rect().size, camera.near, maxf(absf(projection.x.x),absf(projection.y.y)))
	var count := indices.size()
	if data.size() != 6 or data[5] != count or data[0].size() != 4*count: return []
	if verify_bounds:
		var bound := Bounds.build(camera,draw_renderer)
		if bound == null: return []
		var vertices: PackedVector3Array = data[0]
		for i in range(0,vertices.size(),4):
			var a := vertices[i]
			var b := vertices[i+1]
			var c := vertices[i+2]
			if not bound.fits((a+c)*0.5,(b-a)*0.5,(b-c)*0.5): return []
	topology.reserve(count)
	var normals := PackedVector3Array()
	normals.resize(count*4)
	normals.fill(axes.z)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data[0]
	arrays[Mesh.ARRAY_COLOR] = data[1]
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = _uvs(solver,indices,states,now)
	arrays[Mesh.ARRAY_INDEX] = topology.indices.slice(0,count*6)
	return arrays

func _uvs(solver, indices: Array[int], states: Array, now: float) -> PackedVector2Array:
	var module: Dictionary = solver.raw.UVModule
	if not module.enabled and module.flipU == 0 and module.flipV == 0:
		return topology.uvs.slice(0,indices.size()*4)
	var rows := Billboards.prepare_atlas_rows(module)
	var tables := UVTables.new()
	var use_tables := rows == null and tables.setup(module)
	var result := PackedVector2Array()
	result.resize(indices.size()*4)
	for i in indices.size():
		var particle: Dictionary = solver.particles[indices[i]]
		var corners: Array
		if rows != null:
			corners = rows.sample(particle)
		else:
			var state: Dictionary = states[i]
			var speed: float = state.get("render_velocity",state.velocity).length()
			var age := now - float(particle.birth)
			corners = tables.sample(particle,age,speed) if use_tables else Billboards.uv_corners(module,particle,age,speed)
		for j in 4: result[4*i+j] = corners[j]
	return result
