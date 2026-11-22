extends RefCounted
## Read-only draw inputs shared by the numerical worker slices.
const Curves = preload("res://scripts/native_summon_curves.gd")
const EPSILON := 0.00000001

var time: float
var frame: Transform3D
var motion: Basis
var scale_x: float
var scale_y: float
var right: Vector3
var up: Vector3
var normal: Vector3
var screen_bound: RefCounted
var size_sampler: RefCounted
var color_sampler: RefCounted
var horizontal: bool
var stretched: bool
var rotate_stretched: bool
var length_scale: float
var velocity_scale: float
var world_space: bool
var particle_uvs: bool
var speed_based_uvs: bool
var uv_module: Dictionary
var flip_u: float
var flip_v: float
var atlas_rows: AtlasRows

class AtlasRows extends RefCounted:
	var corners: Array[Array] = []
	var random_row := false
	var fixed_row := 0

	func sample(particle: Dictionary) -> Array:
		var row: int = fixed_row
		if random_row:
			row = clampi(int(particle.row_mix * corners.size()), 0, corners.size() - 1)
		return corners[row]

static func prepare_atlas_rows(module: Dictionary) -> AtlasRows:
	# A single-column, single-row animation always has frameCount == 1.
	# Only the stored row choice affects the tile. Keep the full UV sampler
	# for multi-frame rows, large sheets, or per-particle UV flips.
	if not bool(module.get("enabled", false)) or int(module.get("mode", 0)) != 0 or int(module.get("animationType", 0)) != 1:
		return null
	if maxi(1, int(module.get("tilesX", 1))) != 1 or float(module.get("flipU", 0.0)) != 0.0 or float(module.get("flipV", 0.0)) != 0.0:
		return null
	var rows := maxi(1, int(module.get("tilesY", 1)))
	if rows > 16:
		return null
	var atlas := AtlasRows.new()
	atlas.random_row = int(module.get("rowMode", 0)) == 1
	atlas.fixed_row = clampi(int(module.get("rowIndex", 0)), 0, rows - 1)
	for row in rows:
		atlas.corners.append(_tile_corners(row, Vector2i(1, rows), false, false))
	return atlas

class Chunk extends RefCounted:
	var complete := false
	var geometry_usec := 0
	var collision_hits := 0
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	# The main thread resolves only the quads whose size could not be proven.
	var clamp_slots := PackedInt32Array()
	var clamp_axes := PackedVector3Array()

	func write_quad(slot: int, center: Vector3, x: Vector3, y: Vector3) -> void:
		vertices[slot] = center + (-x + y)
		vertices[slot + 1] = center + (x + y)
		vertices[slot + 2] = center + (x - y)
		vertices[slot + 3] = center + (-x - y)

class Topology extends RefCounted:
	var capacity := 0
	var indices := PackedInt32Array()
	var uvs := PackedVector2Array()

	func reserve(quads: int) -> void:
		if quads <= capacity: return
		indices.resize(quads * 6)
		uvs.resize(quads * 4)
		for i in range(capacity, quads):
			var v: int = i * 4
			var index: int = i * 6
			indices[index] = v
			indices[index + 1] = v + 1
			indices[index + 2] = v + 2
			indices[index + 3] = v
			indices[index + 4] = v + 2
			indices[index + 5] = v + 3
			uvs[v] = Vector2(0, 0)
			uvs[v + 1] = Vector2(1, 0)
			uvs[v + 2] = Vector2(1, 1)
			uvs[v + 3] = Vector2(0, 1)
		capacity = quads


func build_chunk(chunk: Chunk, first: int, end: int, particles: Array, indices: Array[int], states: Array[Dictionary]) -> void:
	chunk.vertices.resize((end - first) * 4)
	chunk.colors.resize((end - first) * 4)
	if particle_uvs: chunk.uvs.resize((end - first) * 4)
	for slot in range(first, end):
		var particle: Dictionary = particles[indices[slot]]
		var state: Dictionary = states[slot]
		var age := time - float(particle.birth)
		if age >= float(state.get("kill_age", INF)):
			return
		if not particle_uvs and (float(particle.flip_u) < flip_u or float(particle.flip_v) < flip_v):
			return
		var normalized := age / float(particle.life)
		var size: float = particle.size
		if size_sampler != null: size *= size_sampler.sample(normalized, particle.size_mix)
		var center: Vector3
		var width_scale := scale_x
		var height_scale := scale_y
		var particle_motion := motion
		if world_space:
			particle_motion = particle.motion_basis
			center = particle.start + particle_motion * state.position
			width_scale = particle_motion.x.length()
			height_scale = particle_motion.z.length() if horizontal else particle_motion.y.length()
		else:
			center = frame * particle.shape_point + motion * state.position
		var axis_right := right
		var axis_up := up
		if stretched:
			var velocity: Vector3 = particle_motion * state.get("render_velocity", state.velocity)
			var projected := velocity - normal * velocity.dot(normal)
			if projected.length_squared() > EPSILON:
				axis_up = projected.normalized()
				axis_right = axis_up.cross(normal).normalized()
			height_scale = height_scale * length_scale + velocity.length() * velocity_scale / maxf(absf(size), EPSILON)
		if not stretched or rotate_stretched:
			var axes := Basis(normal, float(state.rotation))
			axis_right = axes * axis_right
			axis_up = axes * axis_up
		var x := axis_right * size * width_scale * 0.5
		var y := axis_up * size * height_scale * 0.5
		var v := (slot - first) * 4
		var within_bound: bool = screen_bound.fits_tilted(center, x, y) if horizontal else screen_bound.fits(center, x, y)
		if within_bound:
			chunk.write_quad(v, center, x, y)
		elif horizontal or stretched:
			chunk.clamp_slots.append(v)
			chunk.clamp_axes.append(center)
			chunk.clamp_axes.append(x)
			chunk.clamp_axes.append(y)
		else:
			return
		var color: Color = particle.color
		if color_sampler != null: color *= color_sampler.sample(normalized, particle.color_mix)
		chunk.colors[v] = color
		chunk.colors[v + 1] = color
		chunk.colors[v + 2] = color
		chunk.colors[v + 3] = color
		if particle_uvs:
			var corners: Array
			if atlas_rows != null:
				corners = atlas_rows.sample(particle)
			else:
				var speed: float = state.get("render_velocity", state.velocity).length() if speed_based_uvs else 0.0
				corners = uv_corners(uv_module, particle, age, speed)
			for corner in range(4):
				chunk.uvs[v + corner] = corners[corner]
		chunk.collision_hits += int(state.get("collision_hits", 0))
	chunk.complete = true


func surface_arrays(chunks: Array[Chunk], topology: Topology, count: int) -> Array:
	for chunk in chunks:
		if not chunk.complete: return []
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	for chunk in chunks:
		vertices.append_array(chunk.vertices)
		colors.append_array(chunk.colors)
		if particle_uvs: uvs.append_array(chunk.uvs)
	var normals := PackedVector3Array()
	normals.resize(count * 4)
	normals.fill(normal)
	topology.reserve(count)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs if particle_uvs else (topology.uvs if topology.capacity == count else topology.uvs.slice(0, count * 4))
	arrays[Mesh.ARRAY_INDEX] = topology.indices if topology.capacity == count else topology.indices.slice(0, count * 6)
	return arrays


static func uv_corners(uv_spec: Dictionary, p: Dictionary, age: float, speed: float) -> Array:
	var cols := 1; var rows := 1; var tile := 0
	if bool(uv_spec.get("enabled", false)) and int(uv_spec.get("mode", 0)) == 0:
		cols = maxi(1, int(uv_spec.get("tilesX", 1))); rows = maxi(1, int(uv_spec.get("tilesY", 1)))
		var normalized := age / float(p.life)
		var phase := normalized
		if int(uv_spec.get("timeMode", 0)) == 1:
			var limits: Dictionary = uv_spec.get("speedRange", {})
			phase = clampf((speed - float(limits.get("x", 0.0))) / maxf(EPSILON, float(limits.get("y", 1.0)) - float(limits.get("x", 0.0))), 0.0, 1.0)
		var frame_count := cols * rows if int(uv_spec.get("animationType", 0)) == 0 else cols
		var frame_progress := Curves.minmax(uv_spec.get("frameOverTime", {}), phase, p.tile_mix) * float(uv_spec.get("cycles", 1.0))
		if int(uv_spec.get("timeMode", 0)) == 2: frame_progress = age * float(uv_spec.get("fps", 30.0)) / frame_count
		# Serialized UVModule values are normalized: the Unity inspector remaps
		# both curves by tilesX*tilesY (or tilesX for SingleRow).
		frame_progress += Curves.minmax(uv_spec.get("startFrame", {}), 0.0, p.tile_start_mix)
		tile = posmod(int(floor(frame_progress * frame_count)), frame_count)
		if int(uv_spec.get("animationType", 0)) == 1:
			var row := int(uv_spec.get("rowIndex", 0))
			if int(uv_spec.get("rowMode", 0)) == 1: row = mini(rows - 1, int(p.row_mix * rows))
			tile += clampi(row, 0, rows - 1) * cols
	return _tile_corners(tile, Vector2i(cols, rows), float(p.flip_u) < float(uv_spec.get("flipU", 0.0)), float(p.flip_v) < float(uv_spec.get("flipV", 0.0)))

static func _tile_corners(tile: int, grid: Vector2i, flip_x: bool, flip_y: bool) -> Array:
	var dimensions := Vector2(grid)
	var origin := Vector2(tile % grid.x, int(tile / float(grid.x))) / dimensions
	var corners: Array = []
	for corner in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
		if flip_x: corner.x = 1.0 - corner.x
		if flip_y: corner.y = 1.0 - corner.y
		corners.append(origin + corner / dimensions)
	return corners
