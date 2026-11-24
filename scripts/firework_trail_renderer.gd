extends RefCounted
## Fixed geometry for the victory firework trails. Source emitters
## retain all RNG, birth times and trajectories, including event-only births.
const Topology = preload("res://scripts/particle_parallel_billboards.gd").Topology
const Curves = preload("res://scripts/native_summon_curves.gd")
const PREFIX = '#include "res://shaders/firework_trail.gdshaderinc"\nvoid vertex() {\n trail_vertex(VERTEX_ID, UV, VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX, VERTEX, COLOR);'
const SLEEP_MOTES := "cab-69c88b234dfa427e02d1fcee9337ae34:448378055411967612"
const OPENING_MOTES := [
	"cab-69c88b234dfa427e02d1fcee9337ae34:2094579821073039858",
	"cab-69c88b234dfa427e02d1fcee9337ae34:1390340791404696109",
	"cab-69c88b234dfa427e02d1fcee9337ae34:5612575755202167282",
]
const VICTORY_TRAILS := [
	"cab-69c88b234dfa427e02d1fcee9337ae34:3386225755921590020",
	"cab-69c88b234dfa427e02d1fcee9337ae34:2778132981796972292",
	"cab-69c88b234dfa427e02d1fcee9337ae34:1718764883822651140",
]
const SOURCES := VICTORY_TRAILS + [
	"cab-69c88b234dfa427e02d1fcee9337ae34:-1667189069167925708", # Arcane Explosion ring trail
	SLEEP_MOTES,
] + OPENING_MOTES
static var variants := {}
static var geometries := {}
static var warm_draws := {}
var original: Shader
var draw: ShaderMaterial
var image: Image
var texture: ImageTexture
var birth_layers: Array[Image] = []
var layer_texture: Texture2DArray
var atlas_width: int
var atlas_rows: int
var rows_uploaded := 0
var capacity: int
var lifetime: float
var varying_lifetime := false
var known: Array
var seen := 0
var first := 0
var end := 0
var uploaded_end := 0
var last_slice_first := -1
var last_slice_count := -1
var last_time := -INF
var last_frame: Transform3D
var last_motion: Basis
var capacity_history := {}
var stream: RefCounted
var horizontal := false
var accelerated := false
var last_plane: Basis
var last_near := -1.0
var draw_sizes := PackedInt32Array()

func setup(solver) -> bool:
	var raw: Dictionary = solver.raw
	var renderer: Dictionary = solver.source_renderer
	draw = solver.material as ShaderMaterial
	if draw == null or draw.next_pass != null or draw.shader == null or not draw.shader.code.contains("void vertex() {"): return false
	accelerated = solver.source_key in OPENING_MOTES
	horizontal = solver.source_key == SLEEP_MOTES or accelerated
	if (solver.emission_playing and not horizontal) or not solver.subemitter_templates.is_empty() or solver.mesh_instance == null: return false
	if int(renderer.m_RenderMode) != (2 if horizontal else 0) or renderer.m_MinParticleSize != 0 or raw.moveWithTransform != 0 or raw.scalingMode != 2: return false
	for module in solver.enabled_modules:
		if solver.source_key == SLEEP_MOTES and module == "VelocityModule": continue
		if accelerated and module == "ForceModule": continue
		if accelerated and module == "ClampVelocityModule" and _speed_limit_is_unreachable(raw): continue
		if module not in ["InitialModule","ShapeModule","EmissionModule","SizeModule","ColorModule","RotationModule","InheritVelocityModule"]: return false
	if solver.source_key == SLEEP_MOTES:
		var velocity: Dictionary = raw.VelocityModule
		if not velocity.enabled or velocity.inWorldSpace or not solver._can_constant_step(): return false
		if velocity.speedModifier.minMaxState != 0 or velocity.speedModifier.scalar != 1.0: return false
	if accelerated:
		var force: Dictionary = raw.ForceModule
		if not force.enabled or force.inWorldSpace or force.randomizePerFrame or raw.InheritVelocityModule.enabled: return false
		for axis in ["x","y","z"]:
			if int(force[axis].minMaxState) not in [0,3]: return false
	if raw.RotationModule.enabled and raw.RotationModule.curve.minMaxState != 0:
		if not accelerated or raw.RotationModule.curve.minMaxState != 3: return false
	if int(raw.InitialModule.startLifetime.minMaxState) not in [0,3] or raw.InitialModule.gravityModifier.minMaxState != 0 or raw.InitialModule.gravityModifier.scalar != 0: return false
	if raw.UVModule.flipU != 0 or raw.UVModule.flipV != 0: return false
	var curve: Dictionary = raw.SizeModule.curve
	var keys: Array = curve.maxCurve.m_Curve
	var grad: Dictionary = raw.ColorModule.gradient.maxGradient
	if curve.minMaxState != 1 or keys.size() < 2 or keys.size() > 8 or grad.m_Mode != 0 or int(raw.ColorModule.gradient.minMaxState) not in [1,3]: return false
	if grad.m_NumColorKeys < 1 or grad.m_NumColorKeys > 8 or grad.m_NumAlphaKeys < 1 or grad.m_NumAlphaKeys > 8: return false
	var sizes := PackedVector4Array()
	var colors := PackedVector4Array()
	var alphas := PackedVector2Array()
	sizes.resize(8)
	colors.resize(8)
	alphas.resize(8)
	for i in keys.size():
		var key: Dictionary = keys[i]
		if key.weightedMode != 0 or not is_finite(key.outSlope) or not is_finite(key.inSlope): return false
		sizes[i] = Vector4(key.time, key.value*curve.scalar, key.inSlope*curve.scalar, key.outSlope*curve.scalar)
	for i in int(grad.m_NumColorKeys):
		var rgb := Curves.color(grad["key"+str(i)])
		colors[i] = Vector4(rgb.r,rgb.g,rgb.b,float(grad["ctime"+str(i)])/65535.0)
	for i in int(grad.m_NumAlphaKeys):
		alphas[i] = Vector2(float(grad["atime"+str(i)])/65535.0,grad["key"+str(i)].a)
	capacity = int(raw.InitialModule.maxNumParticles)
	lifetime = float(raw.InitialModule.startLifetime.scalar)
	varying_lifetime = raw.InitialModule.startLifetime.minMaxState == 3
	if varying_lifetime:
		lifetime=maxf(lifetime,float(raw.InitialModule.startLifetime.minScalar))
		# Expired and living particles can be interleaved in draw order.
		# Extra slots retain that order; larger-than-expected windows fall back.
		capacity *= 3
	if capacity <= 0 or lifetime <= 0: return false
	# The sleeping minion normally has four live motes. A larger manual burst
	# returns to the original mesh path before drawing, preserving its full count.
	if horizontal: capacity = mini(capacity,256 if accelerated else 16)
	var initial: Dictionary = raw.InitialModule
	# Only these constant/between-two-constant birth parameters are independent
	# of emission phase. Poses and emitter velocity are bound at the real event.
	if not varying_lifetime and raw.ShapeModule.type == 0 and initial.startSize.minMaxState == 0 and initial.startColor.minMaxState == 0 and initial.startSpeed.minMaxState == 0 and int(initial.startRotation.minMaxState) in [0,3]:
		stream = preload("res://scripts/firework_birth_stream.gd").new()
	var paired: bool = raw.ColorModule.gradient.minMaxState == 3
	var low_colors := PackedVector4Array()
	var low_alphas := PackedVector2Array()
	var low: Dictionary = raw.ColorModule.gradient.minGradient
	if paired:
		if low.m_Mode != 0 or low.m_NumColorKeys < 1 or low.m_NumColorKeys > 8 or low.m_NumAlphaKeys < 1 or low.m_NumAlphaKeys > 8: return false
		low_colors.resize(8)
		low_alphas.resize(8)
		for i in int(low.m_NumColorKeys):
			var rgb := Curves.color(low["key"+str(i)])
			low_colors[i] = Vector4(rgb.r,rgb.g,rgb.b,float(low["ctime"+str(i)])/65535.0)
		for i in int(low.m_NumAlphaKeys):
			low_alphas[i] = Vector2(float(low["atime"+str(i)])/65535.0,low["key"+str(i)].a)
	var victory_trail: bool = solver.source_key in VICTORY_TRAILS
	_prepare_birth_texture(victory_trail)
	original = draw.shader
	var shader_key := [original,horizontal,accelerated,layer_texture != null]
	if not variants.has(shader_key):
		var variant := Shader.new()
		var defines := "#define TRAIL_HORIZONTAL\n" if horizontal else ""
		if accelerated: defines += "#define TRAIL_FORCE\n"
		if layer_texture != null: defines += "#define TRAIL_LAYERED\n"
		variant.code = original.code.replace("void vertex() {",defines+PREFIX)
		variants[shader_key] = variant
	_replace_shader(variants[shader_key])
	var birth_texture: Texture = layer_texture if layer_texture != null else texture
	for pair in [[&"trail_births",birth_texture],[&"trail_spin",raw.RotationModule.curve.scalar if raw.RotationModule.enabled else 0.0],[&"trail_capacity",capacity],[&"trail_size_keys",sizes],[&"trail_rgb_keys",colors],[&"trail_alpha_keys",alphas],[&"trail_sizes",keys.size()],[&"trail_colors",int(grad.m_NumColorKeys)],[&"trail_alphas",int(grad.m_NumAlphaKeys)],[&"trail_max_size",renderer.m_MaxParticleSize]]:
		draw.set_shader_parameter(pair[0],pair[1])
	draw.set_shader_parameter(&"trail_paired",paired)
	if paired:
		draw.set_shader_parameter(&"trail_low_rgb",low_colors)
		draw.set_shader_parameter(&"trail_low_alpha",low_alphas)
		draw.set_shader_parameter(&"trail_low_colors",int(low.m_NumColorKeys))
		draw.set_shader_parameter(&"trail_low_alphas",int(low.m_NumAlphaKeys))
	if victory_trail:
		for size in [32, 128, 512, 2048]:
			if size < capacity:
				draw_sizes.append(size)
				_geometry_for(size)
	draw_sizes.append(capacity)
	solver.mesh_instance.mesh = _geometry_for(draw_sizes[0])
	known = solver.particles
	warm_draws[draw.shader] = [weakref(draw), _geometry_for(capacity)]
	return true

func _prepare_birth_texture(victory_trail: bool) -> void:
	atlas_width = 128 * (5 if accelerated else 4)
	atlas_rows = ceili(capacity / 128.0)
	if victory_trail:
		# Keep the original ring coordinates. Each atlas row becomes a layer
		# so updating a short burst only transfers the rows it wrote.
		for row in atlas_rows:
			birth_layers.append(Image.create_empty(atlas_width, 1, false, Image.FORMAT_RGBAF))
		var layered := Texture2DArray.new()
		if layered.create_from_images(birth_layers) == OK:
			layer_texture = layered
			return
		birth_layers.clear()
	image = Image.create_empty(atlas_width, atlas_rows, false, Image.FORMAT_RGBAF)
	texture = ImageTexture.create_from_image(image)

static func _geometry_for(quads: int) -> ArrayMesh:
	if not geometries.has(quads):
		var topology := Topology.new()
		topology.reserve(quads)
		var vertices := PackedVector3Array()
		vertices.resize(4*quads)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_INDEX] = topology.indices
		arrays[Mesh.ARRAY_TEX_UV] = topology.uvs
		var geometry := ArrayMesh.new()
		geometry.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		geometry.custom_aabb = AABB(Vector3.ONE * -256, Vector3.ONE * 512)
		geometries[quads] = geometry
	return geometries[quads]

func _draw_size(count: int) -> int:
	for size in draw_sizes:
		if count <= size:return size
	return capacity

# The first opening cloud starts at rest and accelerates for at most four
# seconds. Its speed stays below the source limiter throughout its lifetime.
func _speed_limit_is_unreachable(raw: Dictionary) -> bool:
	var limit: Dictionary = raw.ClampVelocityModule
	var initial: Dictionary = raw.InitialModule
	if limit.separateAxis or limit.magnitude.minMaxState != 0 or limit.drag.minMaxState != 0 or limit.drag.scalar != 0.0: return false
	if initial.startSpeed.minMaxState != 0 or initial.startSpeed.scalar != 0.0: return false
	if int(initial.startLifetime.minMaxState) not in [0,3]: return false
	var max_life := maxf(initial.startLifetime.scalar,initial.startLifetime.minScalar)
	var max_force := Vector3.ZERO
	for axis in ["x","y","z"]:
		var curve: Dictionary = raw.ForceModule[axis]
		if int(curve.minMaxState) not in [0,3]: return false
		max_force[axis] = maxf(absf(curve.scalar),absf(curve.minScalar))
	return max_force.length()*max_life < float(limit.magnitude.scalar)*0.999

func _replace_shader(shader: Shader) -> void:
	var parameters := {}
	for uniform in original.get_shader_uniform_list():
		var val = draw.get_shader_parameter(uniform.name)
		if val != null: parameters[uniform.name] = val
	draw.shader = shader
	for key in parameters: draw.set_shader_parameter(key,parameters[key])

func restore(solver) -> void:
	_replace_shader(original)
	solver.mesh_instance.mesh = solver.mesh

func clear_births() -> void:
	first = 0
	end = 0
	seen = 0
	uploaded_end = 0
	draw.set_shader_parameter(&"trail_count",0)
	last_slice_count = 0

func present(solver, now: float, frame: Transform3D, local_scale: Vector3) -> bool:
	rows_uploaded = 0
	if stream != null: stream.poll(solver)
	var particles: Array = solver.particles
	if not solver.capture_camera_right.is_zero_approx() or not solver.capture_camera_up.is_zero_approx(): return false
	if horizontal:
		var camera: Camera3D = solver.get_viewport().get_camera_3d() if solver.is_inside_tree() else null
		if camera == null: return false
		if last_time == -INF or solver.compatibility_basis != last_plane:
			last_plane = solver.compatibility_basis
			draw.set_shader_parameter(&"trail_plane_right",last_plane.x.normalized())
			draw.set_shader_parameter(&"trail_plane_up",last_plane.z.normalized())
		if last_near != camera.near:
			last_near = camera.near
			draw.set_shader_parameter(&"trail_near",last_near)
	if not is_same(particles,known) or particles.size() < seen or now < last_time:
		first = 0
		end = 0
		seen = 0
		uploaded_end = 0
		known = particles
	for i in range(maxi(1,seen),particles.size()):
		if particles[i].birth < particles[i-1].birth: return false
	seen = particles.size()
	while end < seen and particles[end].birth <= now: end += 1
	while first < end and now - float(particles[first].birth) >= lifetime: first += 1
	var count := end-first
	if count > capacity: return false
	# Draw a prefix with the same vertex IDs. The birth ring still uses the
	# full capacity and the shader still handles holes from expired particles.
	var geometry := _geometry_for(_draw_size(count))
	if solver.mesh_instance.mesh != geometry:solver.mesh_instance.mesh = geometry
	if end != uploaded_end:
		var dirty_layers := PackedInt32Array()
		var last_layer := -1
		for i in range(maxi(first,uploaded_end),end):
			var p: Dictionary = particles[i]
			var slot := i % capacity
			var x := (slot % 128)*(5 if accelerated else 4)
			var y := floori(slot/128.0)
			var destination := image
			if layer_texture != null:
				destination = birth_layers[y]
				if y != last_layer:
					if not dirty_layers.has(y):dirty_layers.append(y)
					last_layer = y
				y = 0
			var pos: Vector3 = p.shape_point
			var velocity: Vector3 = p.velocity
			if horizontal and not accelerated: velocity += solver._velocity_over_life(p,0.0)
			destination.set_pixel(x,y,Color(pos.x,pos.y,pos.z,p.birth))
			destination.set_pixel(x+1,y,Color(velocity.x,velocity.y,velocity.z,p.life))
			destination.set_pixel(x+2,y,Color(p.rotation,p.size,p.color_mix,0))
			destination.set_pixel(x+3,y,p.color)
			if accelerated:
				var force: Vector3 = solver._acceleration(p,0.0,0)
				var spin := Curves.minmax(solver.raw.RotationModule.curve,0.0,p.rotation_mix) if solver.raw.RotationModule.enabled else 0.0
				destination.set_pixel(x+4,y,Color(force.x,force.y,force.z,spin))
		if layer_texture != null:
			for layer in dirty_layers:layer_texture.update_layer(birth_layers[layer], layer)
			rows_uploaded = dirty_layers.size()
		else:
			texture.update(image)
			rows_uploaded = atlas_rows
		uploaded_end = end
	var motion: Basis = solver._motion_basis(frame,local_scale)
	if last_time == -INF or frame != last_frame:
		draw.set_shader_parameter(&"trail_frame",frame)
		last_frame = frame
	if last_time == -INF or motion != last_motion:
		draw.set_shader_parameter(&"trail_motion",motion)
		last_motion = motion
	var slice_first := first % capacity
	if slice_first != last_slice_first:
		draw.set_shader_parameter(&"trail_first", slice_first)
		last_slice_first = slice_first
	if count != last_slice_count:
		draw.set_shader_parameter(&"trail_count", count)
		last_slice_count = count
	if count > 0:draw.set_shader_parameter(&"trail_time", now)
	solver.live_count = count
	if varying_lifetime:
		for i in range(first,end):
			if now-float(particles[i].birth) >= float(particles[i].life): solver.live_count -= 1
	last_time = now
	return true
