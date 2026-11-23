extends RefCounted
## The source controller owns emission, visibility and RNG. The shader evaluates
## the supported local billboard systems at display cadence.
const Curves = preload("res://original_board/scripts/source_particle_curves.gd")
const Topology = preload("res://scripts/particle_parallel_billboards.gd").Topology
const PREFIX = '#include "res://original_board/shaders/ambient_births.gdshaderinc"\nvoid vertex() {\n ambient_vertex(VERTEX_ID, UV, VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX, VERTEX, COLOR);'
static var shaders: Dictionary = {}
var draw: ShaderMaterial
var image: Image
var texture: ImageTexture
var ring_size: int
var next := 0
var dirty := true
var next_death := -INF
var last_frame: Transform3D
var last_ambient: Variant

func setup(solver) -> bool:
	var raw: Dictionary = solver.raw
	var mode := int(solver.source_renderer.m_RenderMode)
	var spray: bool = mode == 1 and solver.source_key == "cab-9132baeb567a19ab7fb9aa2f603d1eec:-8983261955169160085"
	if (mode not in [0,2] and not spray) or int(raw.moveWithTransform) != 0 or int(raw.scalingMode) != 2: return false
	for module in solver.enabled_modules:
		if spray and module == "ClampVelocityModule": continue
		if module not in ["InitialModule","ShapeModule","EmissionModule","SizeModule","ColorModule","RotationModule","ForceModule"]: return false
	var size_curve: Dictionary = raw.SizeModule.curve
	var keys: Array = size_curve.maxCurve.m_Curve
	var gradient: Dictionary = raw.ColorModule.gradient.maxGradient
	if keys.size() != 2 or keys[0].time != 0.0 or keys[1].time != 1.0 or keys[0].weightedMode or keys[1].weightedMode: return false
	if not raw.SizeModule.enabled or size_curve.minMaxState != 1 or not raw.ColorModule.enabled: return false
	if raw.EmissionModule.rateOverTime.minMaxState != 0 or (not spray and not raw.EmissionModule.m_Bursts.is_empty()) or int(raw.InitialModule.startLifetime.minMaxState) not in [0,3]: return false
	if int(raw.InitialModule.gravityModifier.minMaxState) != 0: return false
	if raw.RotationModule.enabled and int(raw.RotationModule.curve.minMaxState) not in [0,3]: return false
	for axis in ["x","y","z"]:
		if raw.ForceModule.enabled and int(raw.ForceModule[axis].minMaxState) not in [0,3]: return false
	if gradient.ctime0 != 0 or gradient.ctime1 != 65535 or gradient.atime0 != 0 or gradient.atime2 != 65535: return false
	if raw.ColorModule.gradient.minMaxState != 1 or gradient.m_Mode != 0 or gradient.m_NumColorKeys != 2 or gradient.m_NumAlphaKeys != 3: return false
	if raw.ForceModule.randomizePerFrame or raw.ForceModule.inWorldSpace or (not spray and raw.InitialModule.gravityModifier.scalar != 0.0): return false
	var source: ShaderMaterial = solver.material as ShaderMaterial
	if source == null or not source.shader.code.contains("void vertex() {"): return false
	var capacity := 0
	if spray:
		var clamp_module: Dictionary = raw.ClampVelocityModule
		if not clamp_module.enabled or clamp_module.separateAxis or clamp_module.magnitude.minMaxState != 0 or clamp_module.drag.minMaxState != 0 or clamp_module.drag.scalar != 0: return false
		if not solver.source_renderer.m_RotateWithStretchDirection or solver.source_renderer.m_VelocityScale != 0: return false
		if raw.InitialModule.startLifetime.scalar > 1.5 or raw.InitialModule.startLifetime.minScalar > 1.5 or raw.lengthInSec < 1.5: return false
		if raw.EmissionModule.rateOverTime.scalar != 0: return false
		for burst in raw.EmissionModule.m_Bursts:
			if int(burst.cycleCount) != 1 or int(burst.countCurve.minMaxState) not in [0,3]: return false
			capacity += ceili(maxf(burst.countCurve.scalar,burst.countCurve.minScalar))
		# A tail may overlap the following cycle when authored bursts are late.
		capacity = 2*capacity + 1
	var shader_key := str(source.shader.get_instance_id()) + ("/spray" if spray else "/ambient")
	if not shaders.has(shader_key):
		var variant := Shader.new()
		variant.code = source.shader.code.replace("void vertex() {", ("#define AMBIENT_SPRAY\n" if spray else "") + PREFIX)
		shaders[shader_key] = variant
	draw = source.duplicate()
	draw.shader = shaders[shader_key]
	for uniform in source.shader.get_shader_uniform_list():
		var value = source.get_shader_parameter(uniform.name)
		if value != null: draw.set_shader_parameter(uniform.name, value)
	# These emitters have only continuous emission and a bounded lifetime. Keep
	# at least one spare slot across fractional carry and the prewarm boundary.
	var maximum_life := maxf(raw.InitialModule.startLifetime.scalar, raw.InitialModule.startLifetime.minScalar)
	ring_size = maxi(4, ceili(maximum_life * float(raw.EmissionModule.rateOverTime.scalar)) + 3)
	if spray:
		ring_size = maxi(4,capacity)
		draw.set_shader_parameter(&"ambient_limit", Vector3(raw.ClampVelocityModule.magnitude.scalar,raw.ClampVelocityModule.dampen,solver.source_renderer.m_LengthScale))
	image = Image.create_empty(5, ring_size, false, Image.FORMAT_RGBAF)
	# Image's default alpha is format-dependent. Zero lifetime marks unused slots.
	image.fill(Color(0,0,0,0))
	texture = ImageTexture.create_from_image(image)
	draw.set_shader_parameter(&"ambient_births", texture)
	draw.set_shader_parameter(&"ambient_reverse", solver.source_sort_mode and int(solver.source_renderer.m_SortMode) == 2)
	draw.set_shader_parameter(&"ambient_horizontal", int(solver.source_renderer.m_RenderMode) == 2)
	draw.set_shader_parameter(&"ambient_axes", solver.compatibility_basis)
	draw.set_shader_parameter(&"ambient_max_size", float(solver.source_renderer.m_MaxParticleSize))
	draw.set_shader_parameter(&"ambient_size_curve", float(size_curve.scalar) * Vector4(keys[0].value, keys[0].outSlope, keys[1].value, keys[1].inSlope))
	draw.set_shader_parameter(&"ambient_color_start", _rgba(Curves.color(gradient.key0)))
	draw.set_shader_parameter(&"ambient_color_end", _rgba(Curves.color(gradient.key1)))
	draw.set_shader_parameter(&"ambient_alpha", Vector4(gradient.key0.a, gradient.key1.a, gradient.key2.a, float(gradient.atime1) / 65535.0))
	var topology := Topology.new()
	topology.reserve(ring_size)
	var vertices := PackedVector3Array()
	vertices.resize(ring_size * 4)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = topology.uvs
	arrays[Mesh.ARRAY_INDEX] = topology.indices
	solver.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	solver.mesh.custom_aabb = AABB(Vector3.ONE * -128, Vector3.ONE * 256)
	solver.mesh_instance.material_override = draw
	return true

static func _rgba(c: Color) -> Vector4:
	return Vector4(c.r,c.g,c.b,c.a)

func birth(solver, p: Dictionary) -> void:
	var acceleration: Vector3 = solver._acceleration(p, 0.0)
	var rotation: Dictionary = solver.raw.RotationModule
	var angular_speed := Curves.minmax(rotation.curve, 0.0, p.rotation_mix) if rotation.enabled else 0.0
	var v: Vector3 = p.velocity
	var point: Vector3 = p.shape_point
	image.set_pixel(0,next,Color(point.x,point.y,point.z,p.birth))
	image.set_pixel(1,next,Color(v.x,v.y,v.z,p.life))
	image.set_pixel(2,next,Color(acceleration.x,acceleration.y,acceleration.z,0))
	image.set_pixel(3,next,Color(p.rotation,angular_speed,p.size,0))
	image.set_pixel(4,next,p.color)
	next = (next+1)%ring_size
	dirty = true

func present(solver, now: float, frame: Transform3D, scale_value: Vector3) -> void:
	if dirty or now >= next_death:
		solver.live_count = 0
		next_death = INF
		for p in solver.particles:
			if now - float(p.birth) < float(p.life) and now >= float(p.birth):
				solver.live_count += 1
				next_death = minf(next_death,float(p.birth)+float(p.life))
	if dirty:
		texture.update(image)
		draw.set_shader_parameter(&"ambient_next", next)
	if dirty or frame != last_frame:
		draw.set_shader_parameter(&"ambient_frame", frame)
		draw.set_shader_parameter(&"ambient_motion", solver._motion_basis(frame,scale_value))
		last_frame = frame
	dirty = false
	var lighting: Variant = solver.material.get_shader_parameter(&"_UnitySHW")
	if lighting != last_ambient:
		draw.set_shader_parameter(&"_UnitySHW", lighting)
		last_ambient = lighting
	draw.set_shader_parameter(&"ambient_time", now)
	solver._update_draw_state(now)
