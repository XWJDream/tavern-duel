extends Node3D
enum NativeNumericMode { DISABLED, DEATH_ONLY, DEATH_AND_COMBAT }
static var native_numeric_mode: NativeNumericMode = NativeNumericMode.DEATH_AND_COMBAT if OS.has_feature("android") else NativeNumericMode.DISABLED
static var profile_setup:=false
static var profile_seek:bool=false
var _worker_profile:Dictionary={}
static var seek_rows:Array=[]
static var seek_source_totals:Dictionary={}
static var death_initial_geometry_defer_enabled:bool=true
static var reuse_death_collision_samples := true
# Armed only inside the exact death effect's synchronous sampling window.
var defer_initial_geometry:bool=false
var _skip_initial_geometry:bool=false
static var setup_rows:Array=[]
## Source ParticleSystem modules, with an explicit Godot compatibility solver.
## Unity's native RNG, integration and billboard rasterization are not recovered.
const Curves = preload("res://scripts/native_summon_curves.gd")
const FIREBALL_BLAST_MARK := "cab-69c88b234dfa427e02d1fcee9337ae34:1308604011999688433"
const STEP := 1.0 / 120.0
const EPSILON := 0.00000001
const SUPPORTED_MODULES := ["InitialModule", "ShapeModule", "EmissionModule", "SizeModule", "ColorModule", "UVModule", "VelocityModule", "ClampVelocityModule", "RotationModule", "RotationBySpeedModule", "ForceModule", "InheritVelocityModule", "CollisionModule", "SubModule"]
const TrailRenderer = preload("res://scripts/firework_trail_renderer.gd")
const FireworkBirthStream = preload("res://scripts/firework_birth_stream.gd")
static var gpu_fireworks := OS.has_feature("android")
var _firework: TrailRenderer
static var retire_trail_history_async := OS.has_feature("android")

# The long victory trails own thousands of plain numerical dictionaries.
# Release our references after the last presentation, on a worker. No live
# solver, material, scene node or rendering resource is sent to this task.
class RetiredTrailHistory extends RefCounted:
	var arrays: Array = []
	var task := -1

	func enqueue() -> void:
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null: tree.process_frame.connect(_start.bind(self),CONNECT_ONE_SHOT)

	func _start(_owner: RefCounted) -> void:
		task = WorkerThreadPool.add_task(_release.bind(self),false,"Release retired particle history")

	func _release(_owner: RefCounted) -> void:
		arrays.clear()
		_join.call_deferred(self)

	func _join(_owner: RefCounted) -> void:
		WorkerThreadPool.wait_for_task_completion(task)

func _retire_trail_history(clearing: bool) -> void:
	if not retire_trail_history_async or source_key not in TrailRenderer.SOURCES: return
	var stream: RefCounted = _firework.stream if _firework != null else null
	if particles.size() < 256 and stream == null: return
	var retired := RetiredTrailHistory.new()
	if particles.size() >= 256:
		# Clear is observable through aliases. Keep the individual records
		# alive while the original Array synchronously becomes empty.
		retired.arrays.append(particles.duplicate() if clearing else particles)
	if stream != null:
		for batch in [stream.current,stream.next]:
			if batch != null and batch.ready: retired.arrays.append(batch.rows)
	if not retired.arrays.is_empty(): retired.enqueue()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and not source_destroyed:
		_retire_trail_history(false)
const CapacityBatch = preload("res://scripts/particle_capacity_batch.gd")
const NativeBillboards = preload("res://scripts/particle_native_billboards.gd")
const BASIC_QUAD_UVS := [
	[Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)],
	[Vector2(1, 0), Vector2(0, 0), Vector2(0, 1), Vector2(1, 1)],
	[Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)],
	[Vector2(1, 1), Vector2(0, 1), Vector2(0, 0), Vector2(1, 0)],
]
var _draw_samplers: Dictionary = {}

static var native_billboards := OS.has_feature("android")
var _native_billboards: NativeBillboards
var _checked_billboards := false
var _native_quads := 0
const BillboardBounds = preload("res://scripts/particle_billboard_size_bound.gd")
const ParallelBillboards = preload("res://scripts/particle_parallel_billboards.gd")
const ColorSampler = preload("res://scripts/particle_color_sampler.gd")
const CurveSampler = preload("res://scripts/particle_size_sampler.gd")
const WorkerKernel = preload("res://scripts/particle_kernel_combat.gd")
const CollisionKernel = preload("res://scripts/particle_kernel_collision.gd")
const ForceKernel = preload("res://scripts/particle_kernel_combat_force.gd")
const SHARED_MESH_PARTICLE_LAYOUT := &"combat_mesh_particle_layout"

class MeshParticleLayout extends RefCounted:
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	var source_colors := PackedColorArray()
	var uniform_color := true
	var source_normals := PackedVector3Array()
	var normal_slots := PackedInt32Array()
	var source_indices := PackedInt32Array()
	var repeated_uvs := PackedVector2Array()
	var repeated_indices := PackedInt32Array()
	var capacity := 0
	var valid := true

	func invalidate() -> void:
		valid = false

	func setup(surfaces: Array) -> void:
		var normal_lookup: Dictionary = {}
		for arrays in surfaces:
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var base := points.size()
			var count := vertices.size()
			points.append_array(vertices)
			var surface_uvs = arrays[Mesh.ARRAY_TEX_UV]
			if surface_uvs != null and surface_uvs.size() == count: uvs.append_array(surface_uvs)
			else: uvs.resize(points.size())
			var colors = arrays[Mesh.ARRAY_COLOR]
			var normals = arrays[Mesh.ARRAY_NORMAL]
			var has_colors: bool = colors != null and colors.size() == count
			var has_normals: bool = normals != null and normals.size() == count
			for i in count:
				var tint: Color = colors[i] if has_colors else Color.WHITE
				if not source_colors.is_empty() and tint != source_colors[0]: uniform_color = false
				source_colors.append(tint)
				var slot := -1
				if has_normals:
					var normal: Vector3 = normals[i]
					slot = normal_lookup.get(normal, -1)
					if slot == -1:
						slot = source_normals.size()
						normal_lookup[normal] = slot
						source_normals.append(normal)
				normal_slots.append(slot)
			var indices = arrays[Mesh.ARRAY_INDEX]
			if indices == null or indices.is_empty():
				for i in count: source_indices.append(base + i)
			else:
				for i in indices: source_indices.append(base + i)

	func append_vertices(frame: Transform3D, tint: Color, vertices: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray) -> void:
		vertices.append_array(frame * points)
		# The cofactor remains defined when the source mesh is collapsed.
		var b := frame.basis
		var normal_basis := b.inverse().transposed() if b.determinant() != 0.0 else Basis(b.y.cross(b.z), b.z.cross(b.x), b.x.cross(b.y))
		var transformed := PackedVector3Array()
		for n in source_normals: transformed.append((normal_basis * n).normalized())
		for slot in normal_slots: normals.append(transformed[slot] if slot >= 0 else Vector3.BACK)
		if uniform_color and not source_colors.is_empty():
			var colors_for_piece := PackedColorArray()
			colors_for_piece.resize(points.size())
			colors_for_piece.fill(tint * source_colors[0])
			colors.append_array(colors_for_piece)
		else:
			for source in source_colors: colors.append(tint * source)

	func reserve_topology(count: int) -> void:
		if count <= capacity: return
		for particle in range(capacity, count):
			repeated_uvs.append_array(uvs)
			var base := particle * points.size()
			for index in source_indices: repeated_indices.append(base + index)
		capacity = count

# Each slice owns the numerical fields of its particles until the main thread
# joins the tasks. All shared arrays keep a fixed size while tasks run.
class ParticleBatch extends RefCounted:
	var particles: Array
	var indices: Array[int]
	var states: Array[Dictionary]
	var time: float

	func integrate_slice(first: int, stride: int, kernel: RefCounted) -> void:
		for slot in range(first, indices.size(), stride):
			var particle: Dictionary = particles[indices[slot]]
			states[slot] = kernel._particle_state(particle, time - float(particle.birth))

	func integrate_billboards(index: int, count: int, kernel: RefCounted, draw: ParallelBillboards, chunk: ParallelBillboards.Chunk, measure: bool) -> void:
		# Contiguous ranges preserve emission order when the main thread joins the arrays.
		var first := floori(float(index * indices.size()) / count)
		var end := floori(float((index + 1) * indices.size()) / count)
		for slot in range(first, end):
			var particle: Dictionary = particles[indices[slot]]
			states[slot] = kernel._particle_state(particle, time - float(particle.birth))
		var started := Time.get_ticks_usec() if measure else 0
		draw.build_chunk(chunk, first, end, particles, indices, states)
		if measure: chunk.geometry_usec = Time.get_ticks_usec() - started

# Lives between the two loops of one effect sample. All jobs must be joined
# before that effect binds its capture textures or advances its scene.
class QueuedSeek extends RefCounted:
	var time: float
	var frame: Transform3D
	var scale: Vector3
	var started: int
	var worker_elapsed: int
	var timings: Dictionary
	# A method Callable does not keep its RefCounted receiver alive.
	var batch: ParticleBatch
	var jobs: Array[int] = []
	var draw: ParallelBillboards
	var chunks: Array[ParallelBillboards.Chunk] = []
	var keep_foreground := false
	var foreground: Callable

class BlastMarkSurface extends RefCounted:
	var previous: Array = []

	# The impact mark is a single stationary quad after its initial expansion.
	# Keep its real vertices and AABB. During the fade only COLOR changes.
	func submit(target: ArrayMesh, arrays: Array) -> void:
		if not previous.is_empty() and target.get_surface_count() == 1 \
				and arrays[Mesh.ARRAY_VERTEX] == previous[Mesh.ARRAY_VERTEX] \
				and arrays[Mesh.ARRAY_NORMAL] == previous[Mesh.ARRAY_NORMAL] \
				and arrays[Mesh.ARRAY_TEX_UV] == previous[Mesh.ARRAY_TEX_UV] \
				and arrays[Mesh.ARRAY_INDEX] == previous[Mesh.ARRAY_INDEX]:
			if arrays[Mesh.ARRAY_COLOR] != previous[Mesh.ARRAY_COLOR]:
				target.surface_update_attribute_region(0, 0, _attributes(arrays[Mesh.ARRAY_COLOR], arrays[Mesh.ARRAY_TEX_UV]))
			previous = arrays
			return
		if target.get_surface_count() > 0: target.clear_surfaces()
		target.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)
		previous = []
		if arrays[Mesh.ARRAY_VERTEX].size() != 4 or arrays[Mesh.ARRAY_COLOR].size() != 4 or arrays[Mesh.ARRAY_TEX_UV].size() != 4: return
		var format := target.surface_get_format(0)
		if (format & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES) == 0 \
				and RenderingServer.mesh_surface_get_format_attribute_stride(format, 4) == 12 \
				and RenderingServer.mesh_surface_get_format_offset(format, 4, Mesh.ARRAY_COLOR) == 0 \
				and RenderingServer.mesh_surface_get_format_offset(format, 4, Mesh.ARRAY_TEX_UV) == 4:
			previous = arrays

	static func _attributes(colors: PackedColorArray, uvs: PackedVector2Array) -> PackedByteArray:
		var bytes := PackedByteArray()
		bytes.resize(48)
		for i in 4:
			var offset := 12 * i
			# Godot stores clamped RGBA8 by truncation and uncompressed UV as two floats.
			for channel in 4:
				bytes[offset + channel] = clampi(int(colors[i][channel] * 255.0), 0, 255)
			bytes.encode_float(offset + 4, uvs[i].x)
			bytes.encode_float(offset + 8, uvs[i].y)
		return bytes

var _candidate_indices: Array[int] = []
var _candidate_source: Array = []
var _candidate_seen: int = 0
var _candidate_time: float = -INF
var _worker_states: Array[Dictionary] = []
var _death_draw_states: Dictionary = {}
var _death_collision_kernel: RefCounted
var _worker_indices: Array[int] = []
var _worker_filtered: bool = false
var _native_numeric_kernel: RefCounted
var _native_numeric_plane_count := -1
var _native_expiry_indices: Array[int] = []
var _native_numeric_samples := 0
var _parallel_surface: Array = []
var _parallel_collision_hits: int = 0
var _parallel_screen_clamps: int = 0
var _billboard_topology: ParallelBillboards.Topology
var raw: Dictionary = {}
# Scoped to one _particle_state call; never reused across source/module changes.
var _constant_zero_linear: bool = false
var _constant_zero_spatial: bool = false
var source_renderer: Dictionary = {}
var particles: Array = []
var mesh := ArrayMesh.new()
var _blast_mark_surface: BlastMarkSurface
var elapsed_seconds := 0.0
var active := false
var emission_playing := true
var runtime_emission_rate := -1.0
var runtime_emission_fraction := 0.0
var source_transform := Transform3D.IDENTITY
var source_key := ""
var capture_camera_right:=Vector3.ZERO
var capture_camera_up:=Vector3.ZERO
var material: Material
var source_node: Node3D
var mesh_instance: MeshInstance3D
var retain_screen_depth_surface := false
var compatibility_basis := Basis.IDENTITY
var rng := RandomNumberGenerator.new()
var unsupported: Array = []
var enabled_modules: Array = []
var period_events: Array = []
var next_cycle := 0
var _constant_rate := 0.0
var _constant_births_per_period := 0
var _constant_birth_index := 1
var pending_events: Array = []
var simulation_time := -EPSILON
var stop_time := INF
var start_delay := 0.0
var duration := 1.0
var last_emitter := Transform3D.IDENTITY
var last_local_scale := Vector3.ONE
var mesh_triangles: Array = []
var mesh_area := 0.0
var shape_mesh_vertices: Array = []
static var mesh_surface_cache_enabled:bool=true
var source_render_mesh: ArrayMesh
var _cached_renderer_mesh:ArrayMesh
var _cached_renderer_surfaces:Array=[]
var _cached_renderer_surfaces_valid:bool=false
var _cached_mesh_particle_layout: MeshParticleLayout
var renderer_mesh_key := ""
var emitted_count := 0
var live_count := 0
var dropped_at_capacity := 0
var shape_mesh_key := ""
var source_destroyed := false
# Same-build Windows globalgamemanagers PhysicsManager path10, MD5 verified.
# Coordinate conjugation remains in _force_acceleration, not in this source value.
var source_gravity := Vector3(0.0, -9.8100004196167, 0.0)
var source_gravity_verified := true
var compatibility_notes: Array = []
var collision_planes: Array = []
var collision_count := 0
var null_collision_planes := 0
var null_subemitters := 0
var emitter_velocity := Vector3.ZERO
var last_wall_seconds := 0.0
var playback_speed := 1.0
var speed_segments: Array = []
var warmup_seconds := 0.0
var subemitter_templates: Array = []
var _event_source: Array
var _event_indices: Array[int] = []
var _event_seen := 0
var _event_time := -INF
var _next_firework_event := -INF
var _firework_events := false
var _firework_capacity := {}
var _firework_event_kernel: RefCounted
var _firework_burst_stream: RefCounted
var _prepared_hero_births: FireworkBirthStream.Batch
var _hero_birth_draw_pending := false
var _finite_hero_tail := false
var _settled_hero_tail := false
var _hero_emission_due := -INF
var subemitter_emitted := 0
var source_scope_root: Node3D
var source_assets
var instance_seed := 0
var subemitter_ancestry: Array = []
var death_rng := RandomNumberGenerator.new()
var death_events := 0
var screen_size_clamped := 0
var _resources_prepared := false
var _emission_period_prepared := false

func setup(spec: Dictionary, assets, parent_root: Node3D, seed_value: int) -> void:
	_setup(spec, assets, parent_root, seed_value, false)

func prepare_resources(spec: Dictionary, assets, parent_root: Node3D) -> void:
	_setup(spec, assets, parent_root, 0, true)

func _setup(spec: Dictionary, assets, parent_root: Node3D, seed_value: int, preparing: bool) -> void:
	_death_collision_kernel = null
	_firework_event_kernel = null
	_firework_events = bool(spec.get("firework_events", false))
	_finite_hero_tail = bool(spec.get("defer_hero_initial_draw", false))
	_settled_hero_tail = false
	_hero_emission_due = -INF
	var profile_start:int=Time.get_ticks_usec() if profile_setup else 0
	var stage:int=profile_start
	var stages:Dictionary={}
	emission_playing = bool(spec.get("autoplay", true))
	source_renderer = spec.renderer.get("data", {})
	if not _resources_prepared:
		raw = _instance_source_data(spec.system, assets)
		source_key = spec.system.key
		if source_key == FIREBALL_BLAST_MARK and RenderingServer.get_rendering_device() != null:
			_blast_mark_surface = BlastMarkSurface.new()
		else:
			_blast_mark_surface = null
		source_node = spec.node
		source_scope_root = spec.get("source_scope_root", parent_root)
		source_assets = assets
		subemitter_ancestry = spec.get("subemitter_ancestry", []).duplicate()
		subemitter_ancestry.append(source_key)
		duration = maxf(EPSILON, float(raw.get("lengthInSec", 1.0)))
	if not preparing:
		if get_parent() != parent_root:
			parent_root.add_child(self)
		# The solver is owned by the effect, but samples emitter motion explicitly.
		top_level = true
		global_transform = Transform3D.IDENTITY
		compatibility_basis = spec.get("compatibility_basis", parent_root.global_basis)
		last_emitter = source_node.global_transform
		last_local_scale = source_node.scale
		source_transform = last_emitter
	if profile_setup:stages.before_material=Time.get_ticks_usec()-stage;stage=Time.get_ticks_usec()
	if not _resources_prepared:
		_load_particle_material(spec.renderer, assets)
	if profile_setup:stages.material=Time.get_ticks_usec()-stage;stage=Time.get_ticks_usec()
	if not _resources_prepared:
		_attach_particle_mesh()
		for module in raw:
			if raw[module] is Dictionary and bool(raw[module].get("enabled", false)):
				enabled_modules.append(module)
				if not SUPPORTED_MODULES.has(module): _unsupported(module)
		_load_collision_planes(spec, assets, source_scope_root)
		if profile_setup:stages.collision=Time.get_ticks_usec()-stage;stage=Time.get_ticks_usec()
		_validate_used_fields()
		if profile_setup:stages.validate=Time.get_ticks_usec()-stage;stage=Time.get_ticks_usec()
		_load_shape_mesh(spec, assets)
		if profile_setup:stages.shape=Time.get_ticks_usec()-stage;stage=Time.get_ticks_usec()
		_load_renderer_mesh(spec, assets)
		if profile_setup:stages.renderer=Time.get_ticks_usec()-stage;stage=Time.get_ticks_usec()
	if preparing:
		if source_render_mesh != null: prepare_mesh_particle_layout(source_render_mesh)
		_load_subemitters(spec, true)
		_prepare_firework_renderer()
		if _firework_events and _uses_standard_sampling():
			# Constant rates and authored burst keys never consume the instance RNG.
			var rate: Dictionary = raw.get("EmissionModule", {}).get("rateOverTime", {})
			if int(rate.get("minMaxState", 0)) == 0:
				_build_emission_period()
				_emission_period_prepared = true
			if _firework == null:
				_prepare_hero_draw_resources()
		_resources_prepared = true
		return
	playback_speed = float(raw.get("simulationSpeed", 1.0))
	speed_segments = [{"at": 0.0, "sim": 0.0, "speed": playback_speed}]
	instance_seed = seed_value
	death_rng.seed = seed_value + 15485863
	# Independently seeded at the original play event, after the source pose is known.
	rng.seed = seed_value
	start_delay = maxf(0.0, Curves.minmax(raw.get("startDelay", {}), 0.0, rng.randf()))
	if bool(raw.get("prewarm", false)) and bool(raw.get("looping", false)) and emission_playing:
		warmup_seconds = duration
		speed_segments[0].sim = warmup_seconds
	if not _emission_period_prepared: _build_emission_period()
	if profile_setup:stages.emission=Time.get_ticks_usec()-stage;stage=Time.get_ticks_usec()
	if _resources_prepared:
		for template in subemitter_templates:
			var child_spec: Dictionary = template.prepared_spec
			child_spec.compatibility_basis = compatibility_basis
			if _firework_events and bool(spec.get("defer_hero_initial_draw", false)):
				child_spec.defer_hero_initial_draw = true
			template.solver.setup(child_spec, assets, self, instance_seed + int(template.seed_offset))
			template.erase("prepared_spec")
			template.erase("seed_offset")
		_resources_prepared = false
	else:
		_load_subemitters(spec)
	if profile_setup:stages.subemitters=Time.get_ticks_usec()-stage;stage=Time.get_ticks_usec()
	_skip_initial_geometry=defer_initial_geometry and death_initial_geometry_defer_enabled and get_script().resource_path=="res://scripts/native_death_particles.gd" and subemitter_ancestry.size()==1
	if bool(spec.get("defer_impact_geometry", false)) and _uses_standard_sampling() and subemitter_templates.is_empty():
		_skip_initial_geometry = true
	_prepare_firework_renderer()
	if _firework_events and not emission_playing and _firework == null and int(raw.get("ShapeModule", {}).get("type", -1)) == 0 and _can_stream_firework_births():
		# Event fragments bind the parent position only when the burst fires.
		_firework_burst_stream = FireworkBirthStream.new()
	if not bool(spec.get("defer_hero_initial_draw", false)) or not _begin_hero_particle_frame():
		seek(0.0)
	_prepared_hero_births = null
	_skip_initial_geometry=false
	defer_initial_geometry=false
	if profile_setup:
		stages.initial_seek=Time.get_ticks_usec()-stage
		setup_rows.append({"frame":Engine.get_process_frames(),"source_key":source_key,"depth":subemitter_ancestry.size(),"usec":Time.get_ticks_usec()-profile_start,"stages":stages})

func _can_defer_first_draw() -> bool:
	return _uses_standard_sampling() and warmup_seconds == 0.0 and subemitter_templates.is_empty() \
		and collision_planes.is_empty() and not bool(raw.get("CollisionModule", {}).get("enabled", false))

func _begin_hero_particle_frame() -> bool:
	if not _can_defer_first_draw():
		if not _indexes_firework_capacity() or warmup_seconds != 0.0:return false
		# A subemitter event due at time zero must still see the keyed pose.
		for template in subemitter_templates:
			if int(template.type) == 0 and float(template.rate) > 0.0:
				if float(template.solver.start_delay) + 1.0 / float(template.rate) <= EPSILON:return false
	# Emit at the original play pose. The owner's sample later this frame draws
	# after the clip updates the transform, including any firework descendants.
	_advance_emission(0.0, _emitter_transform(), _emitter_scale())
	if not subemitter_templates.is_empty():
		for particle in particles:
			if float(particle.birth) + float(particle.life) <= EPSILON:return false
	_hero_birth_draw_pending = true
	return true

func _prepare_hero_draw_resources() -> void:
	var size: Dictionary = raw.get("SizeModule", {})
	var color: Dictionary = raw.get("ColorModule", {})
	if bool(size.get("enabled", false)):_draw_sampler(size.curve, CurveSampler)
	if bool(color.get("enabled", false)):_draw_sampler(color.gradient, ColorSampler)
	if native_billboards and native_numeric_mode == NativeNumericMode.DEATH_AND_COMBAT:
		_prepare_native_billboards()
		_prepare_native_numeric(collision_planes.size())

func _can_stream_firework_births() -> bool:
	if not _can_defer_first_draw() and not _indexes_firework_capacity():return false
	if not bool(raw.get("ShapeModule", {}).get("enabled", false)):return false
	if bool(raw.get("VelocityModule", {}).get("enabled", false)) or bool(raw.get("InheritVelocityModule", {}).get("enabled", false)):return false
	var initial: Dictionary = raw.InitialModule
	for field in ["startLifetime", "startSize", "startRotation", "startSpeed"]:
		if int(initial[field].minMaxState) not in [0, 3]:return false
	if float(initial.startLifetime.scalar) <= 0.0 or (int(initial.startLifetime.minMaxState) == 3 and float(initial.startLifetime.minScalar) <= 0.0):return false
	return int(initial.startColor.minMaxState) == 0

func prepare_hero_births(seed_value: int) -> void:
	# The flare emits an immediate cone burst. Only prime the known first
	# emission; the live emitter still consumes the delay/probability/count RNG.
	if not _resources_prepared or not _can_defer_first_draw() or not _can_stream_firework_births():return
	if int(raw.ShapeModule.type) != 4 or bool(raw.get("prewarm", false)):return
	var delay: Dictionary = raw.get("startDelay", {})
	if int(delay.get("minMaxState", 0)) != 0 or float(delay.get("scalar", 0.0)) != 0.0:return
	var emission: Dictionary = raw.get("EmissionModule", {})
	var bursts: Array = emission.get("m_Bursts", [])
	if not bool(emission.get("enabled", false)) or bursts.size() != 1:return
	var burst: Dictionary = bursts[0]
	if float(burst.time) != 0.0:return
	var seeded := RandomNumberGenerator.new()
	seeded.seed = seed_value
	seeded.randf() # The live solver samples startDelay even when it is zero.
	if seeded.randf() > float(burst.get("probability", 1.0)):return
	var count := int(Curves.minmax(burst.countCurve, 0.0, seeded.randf()))
	if count >= 16 and count <= int(raw.InitialModule.maxNumParticles):
		_prepared_hero_births = FireworkBirthStream.queue_batch(self, 0, seeded.state, count)

func _prepare_firework_renderer() -> void:
	if _firework == null and gpu_fireworks and source_key in TrailRenderer.SOURCES and _uses_standard_sampling():
		var trail := TrailRenderer.new()
		if trail.setup(self): _firework = trail

func _load_particle_material(renderer_record: Dictionary, assets) -> void:
	material = assets.material(str(renderer_record.get("refs", {}).get(".m_Materials[0]", "")))

func _attach_particle_mesh() -> void:
	mesh_instance = MeshInstance3D.new()
	mesh_instance.mesh = mesh
	mesh_instance.material_override = material
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh_instance)

func _instance_source_data(record: Dictionary, _assets) -> Dictionary:
	# Particle modules and authored curves are immutable during playback.
	# Keep top-level per-instance overrides isolated from the manifest.
	return record.data.duplicate()

func _uses_standard_sampling() -> bool:
	# Subclasses can hook the integration and draw stages. Only exact adapters
	# that keep these semantics may use the batched sampling paths.
	return get_script().get_base_script() == null

func _can_snapshot_draw() -> bool:
	return _uses_standard_sampling()

func _unsupported(field: String) -> void:
	if not unsupported.has(field): unsupported.append(field)

func _validate_used_fields() -> void:
	if int(raw.get("moveWithTransform", 0)) not in [0, 1]: _unsupported("custom simulation space")
	if bool(raw.get("prewarm", false)) and bool(raw.get("looping", false)): compatibility_notes.append("prewarm advances one original duration through the compatibility solver before time zero")
	var initial: Dictionary = raw.get("InitialModule", {})
	if bool(initial.get("size3D", false)): _unsupported("InitialModule.size3D")
	if bool(initial.get("rotation3D", false)): _unsupported("InitialModule.rotation3D")
	if _curve_nonzero(initial.get("gravityModifier", {})) and not source_gravity_verified: compatibility_notes.append("InitialModule gravity uses explicit unverified scene vector (0,-9.81,0)")
	var shape: Dictionary = raw.get("ShapeModule", {})
	if bool(shape.get("enabled", false)):
		if int(shape.get("type", -1)) not in [0, 1, 2, 3, 4, 5, 6, 10]: _unsupported("ShapeModule.type=" + str(shape.get("type")))
		for field in ["sphericalDirectionAmount", "randomPositionAmount"]:
			if float(shape.get(field, 0.0)) != 0.0: _unsupported("ShapeModule." + field)
		if int(shape.get("type", 0)) == 6 and int(shape.get("placementMode", 0)) not in [0, 2]: _unsupported("ShapeModule mesh placement other than Vertex/Triangle")
		if int(shape.get("type", 0)) == 10 and int(shape.get("arc", {}).get("mode", 0)) != 0: _unsupported("ShapeModule non-random arc mode")
	var emission: Dictionary = raw.get("EmissionModule", {})
	if bool(emission.get("enabled", false)):
		if int(emission.get("rateOverTime", {}).get("minMaxState", 0)) != 0: compatibility_notes.append("curve rateOverTime integrated at 1/120 sec with fractional emission carry")
		if _curve_nonzero(emission.get("rateOverDistance", {})): _unsupported("EmissionModule.rateOverDistance")
	for node_name in ["SizeModule", "RotationModule", "RotationBySpeedModule", "ForceModule", "InheritVelocityModule", "CollisionModule", "SubModule"]:
		var module: Dictionary = raw.get(node_name, {})
		if bool(module.get("enabled", false)) and bool(module.get("separateAxes", false)): _unsupported(node_name + ".separateAxes")
	var velocity: Dictionary = raw.get("VelocityModule", {})
	if bool(velocity.get("enabled", false)):
		for field in ["orbitalX", "orbitalY", "orbitalZ", "orbitalOffsetX", "orbitalOffsetY", "orbitalOffsetZ", "radial"]:
			if _curve_nonzero(velocity.get(field, {})) and not compatibility_notes.has("orbital/radial velocities use local fixed-step omega-cross-radius integration; angular units interpreted as radians/sec"):
				compatibility_notes.append("orbital/radial velocities use local fixed-step omega-cross-radius integration; angular units interpreted as radians/sec")
	var force: Dictionary = raw.get("ForceModule", {})
	if bool(force.get("enabled", false)) and bool(force.get("randomizePerFrame", false)): compatibility_notes.append("ForceModule.randomizePerFrame resamples per particle at fixed 1/120 simulation-second steps using deterministic instance-seeded mixing; original Unity frame cadence and RNG are unavailable")
	var inherit: Dictionary = raw.get("InheritVelocityModule", {})
	if bool(inherit.get("enabled", false)):
		if int(inherit.get("m_Mode", 0)) != 0: _unsupported("InheritVelocityModule.Current")
		compatibility_notes.append("initial inherited velocity derives from sampled source Transform motion, not Unity native velocity cache")
	var collision: Dictionary = raw.get("CollisionModule", {})
	if bool(collision.get("enabled", false)) and int(collision.get("type", 0)) != 0: _unsupported("CollisionModule.World")
	var sub: Dictionary = raw.get("SubModule", {})
	if bool(sub.get("enabled", false)):
		for emitter in sub.get("subEmitters", []):
			if int(emitter.get("emitter", {}).get("m_PathID", 0)) == 0: null_subemitters += 1
			elif int(emitter.get("type", 0)) not in [0, 2]: _unsupported("SubModule emitter type=" + str(emitter.get("type")))
			elif int(emitter.get("properties", 0)) != 0: _unsupported("SubModule inherited properties")
	var uv_module: Dictionary = raw.get("UVModule", {})
	if bool(uv_module.get("enabled", false)) and int(uv_module.get("mode", 0)) != 0: _unsupported("UVModule Sprites mode")
	if int(source_renderer.get("m_RenderMode", 0)) not in [0, 1, 2, 4]: _unsupported("renderer mode=" + str(source_renderer.get("m_RenderMode")))
	if int(source_renderer.get("m_RenderAlignment", 0)) != 0 and not (int(source_renderer.get("m_RenderMode", 0)) == 4 and int(source_renderer.get("m_RenderAlignment", 0)) in [1, 2]): _unsupported("renderer alignment other than View/mesh World/mesh Local")
	if float(source_renderer.get("m_CameraVelocityScale", 0.0)) != 0.0: _unsupported("renderer camera velocity stretch")

static func _curve_nonzero(curve: Dictionary) -> bool:
	return absf(Curves.minmax(curve, 0.0, 0.0)) > EPSILON or absf(Curves.minmax(curve, 0.5, 0.5)) > EPSILON or absf(Curves.minmax(curve, 1.0, 1.0)) > EPSILON

func _load_shape_mesh(spec: Dictionary, assets) -> void:
	if int(raw.get("ShapeModule", {}).get("type", -1)) != 6: return
	shape_mesh_key = str(spec.system.get("refs", {}).get(".ShapeModule.m_Mesh", ""))
	var source_mesh: ArrayMesh = assets.geometry(shape_mesh_key)
	if source_mesh == null:
		_unsupported("missing original shape mesh " + shape_mesh_key)
		return
	var shape: Dictionary = raw.ShapeModule
	var restrict_surface := bool(shape.get("m_UseMeshMaterialIndex", false))
	var surface_index := int(shape.get("m_MeshMaterialIndex", 0))
	var cache_key := Vector2i(int(restrict_surface), surface_index if restrict_surface else 0)
	var cache_shapes := bool(source_mesh.get_meta("immutable_source_mesh", false))
	var shapes: Dictionary = source_mesh.get_meta("particle_emitter_shapes", {})
	if cache_shapes and shapes.has(cache_key):
		var cached: Dictionary = shapes[cache_key]
		shape_mesh_vertices = cached.vertices
		mesh_triangles = cached.triangles
		mesh_area = cached.area
		return
	for surface in range(source_mesh.get_surface_count()):
		if restrict_surface and surface != surface_index: continue
		var arrays: Array = source_mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals = arrays[Mesh.ARRAY_NORMAL]
		var colors = arrays[Mesh.ARRAY_COLOR]
		var indices = arrays[Mesh.ARRAY_INDEX]
		for i in range(points.size()):
			shape_mesh_vertices.append({"point": points[i], "normal": normals[i] if normals != null and normals.size() == points.size() else Vector3.BACK, "color": colors[i] if colors != null and colors.size() == points.size() else Color.WHITE})
		if indices == null or indices.is_empty():
			indices = PackedInt32Array()
			for i in range(points.size()): indices.append(i)
		for i in range(0, indices.size() - 2, 3):
			var ids := Vector3i(indices[i], indices[i + 1], indices[i + 2])
			var a := points[ids.x]; var b := points[ids.y]; var c := points[ids.z]
			var cross := (b - a).cross(c - a)
			var area := cross.length() * 0.5
			if area <= EPSILON: continue
			mesh_area += area
			var ns: Array = [cross.normalized(), cross.normalized(), cross.normalized()]
			var cs: Array = [Color.WHITE, Color.WHITE, Color.WHITE]
			for j in range(3):
				if normals != null and normals.size() == points.size(): ns[j] = normals[ids[j]]
				if colors != null and colors.size() == points.size(): cs[j] = colors[ids[j]]
			mesh_triangles.append({"points": [a, b, c], "normals": ns, "colors": cs, "area_end": mesh_area})
	if cache_shapes:
		shape_mesh_vertices.make_read_only()
		mesh_triangles.make_read_only()
		shapes[cache_key] = {"vertices": shape_mesh_vertices, "triangles": mesh_triangles, "area": mesh_area}
		source_mesh.set_meta("particle_emitter_shapes", shapes)

func _build_emission_period() -> void:
	var emission: Dictionary = raw.get("EmissionModule", {})
	if not bool(emission.get("enabled", false)): return
	# Play(withChildren) does not enable a disabled EmissionModule. In
	# particular the source EdgeLandMotes' serialized bursts stay disabled.
	for burst in emission.get("m_Bursts", []):
		var repeats := int(burst.get("cycleCount", 1))
		var interval := float(burst.get("repeatInterval", 0.0))
		if repeats == 0: repeats = maxi(1, int(ceil(duration / maxf(interval, STEP))))
		for repeat in range(repeats):
			var at := float(burst.get("time", 0.0)) + repeat * interval
			if at > duration + EPSILON: continue
			period_events.append({"at": at, "burst": burst})
	var rate_curve: Dictionary = emission.get("rateOverTime", {})
	if int(rate_curve.get("minMaxState", 0)) == 0:
		var rate := maxf(0.0, Curves.minmax(rate_curve, 0.0))
		if rate > 0.0:
			var count := int(floor(duration * rate + EPSILON))
			if _uses_standard_sampling() and period_events.is_empty():
				# Plain constant rates need only a cursor. Burst plans keep
				# the existing sort, including its order for coincident events.
				_constant_rate = rate
				_constant_births_per_period = count
				return
			for i in range(1, count + 1):
				period_events.append({"at": float(i) / rate, "count": 1})
	else:
		# Integrate actual source Hermite curves, not a hand-set constant rate.
		# This numeric quadrature is an explicit replacement for Unity native emission.
		var accumulator := 0.0
		var threshold := 1.0
		var at := 0.0
		var rate_mix := rng.randf()
		var sampler := CurveSampler.new()
		sampler.setup(rate_curve, Curves)
		var r0 := maxf(0.0, sampler.sample(at / duration, rate_mix))
		while at < duration - EPSILON:
			var end := minf(duration, at + STEP)
			var r1 := maxf(0.0, sampler.sample(end / duration, rate_mix))
			var area := (r0 + r1) * 0.5 * (end - at)
			while threshold <= accumulator + area + EPSILON:
				var weight := clampf((threshold - accumulator) / maxf(EPSILON, area), 0.0, 1.0)
				period_events.append({"at": lerpf(at, end, weight), "count": 1})
				threshold += 1.0
			accumulator += area
			at = end
			r0 = r1
	period_events.sort_custom(func(a, b): return float(a.at) < float(b.at))

## A clip crosses a stop key and will draw its final pose later in this update.
## Births due at the key must see the keyed transform before emission closes.
func emit_through_and_stop(seconds: float) -> void:
	if _uses_standard_sampling() and subemitter_templates.is_empty() and collision_planes.is_empty() and _firework == null:
		if not source_destroyed and is_instance_valid(source_node) and not source_node.is_queued_for_deletion():
			elapsed_seconds = maxf(seconds, 0.0)
			_advance_emission(_to_sim_time(elapsed_seconds), _emitter_transform(), _emitter_scale())
			stop_emitting(seconds, true)
			return
	seek(seconds)
	stop_emitting(seconds)

func stop_emitting(seconds: float = -1.0, particle_sample_follows: bool = false) -> void:
	# Unity Stop(bool) forwards StopEmitting (1), not StopEmittingAndClear.
	var requested := elapsed_seconds if seconds < 0.0 else maxf(seconds, 0.0)
	stop_time = minf(stop_time, _to_sim_time(requested))
	# Also handle a caller delivering a source stop event after a coarse seek.
	particles = particles.filter(func(p): return bool(p.get("manual_emit", false)) or float(p.birth) <= stop_time)
	pending_events = pending_events.filter(func(event): return float(event.at) < stop_time)
	var can_defer := particle_sample_follows and _uses_standard_sampling() and subemitter_templates.is_empty()
	if can_defer and collision_planes.is_empty() and not source_destroyed and is_instance_valid(source_node) and not source_node.is_queued_for_deletion():
		# Preserve the emission boundary and emitter pose. The caller samples
		# the final age before drawing, so collisionless particles need one solve.
		_advance_emission(_to_sim_time(elapsed_seconds), _emitter_transform(), _emitter_scale())
		return
	var was_skipping_geometry := _skip_initial_geometry
	if can_defer:
		_skip_initial_geometry = true
	seek(elapsed_seconds)
	_skip_initial_geometry = was_skipping_geometry

func stop(seconds: float = -1.0) -> void:
	stop_emitting(seconds)

func source_destroy() -> void:
	if not source_destroyed: _retire_trail_history(true)
	source_destroyed = true
	if _firework != null and is_instance_valid(mesh_instance):
		mesh_instance.mesh = mesh
	_firework = null
	active = false
	live_count = 0
	stop_time = 0.0
	particles.clear()
	pending_events.clear()
	mesh.clear_surfaces()
	for template in subemitter_templates:
		if is_instance_valid(template.solver): template.solver.source_destroy()
	if is_instance_valid(mesh_instance): mesh_instance.visible = false

func _to_sim_time(seconds: float) -> float:
	for index in range(speed_segments.size() - 1, -1, -1):
		var segment: Dictionary = speed_segments[index]
		if seconds >= float(segment.at): return float(segment.sim) + (seconds - float(segment.at)) * float(segment.speed)
	return 0.0

func set_playback_speed(value: float, at_seconds: float = -1.0) -> void:
	var at := elapsed_seconds if at_seconds < 0.0 else maxf(0.0, at_seconds)
	# The deferred setup already advanced emission at exactly zero. Drawing it
	# here would publish an intermediate pose before the owner's clip sample.
	if not (_hero_birth_draw_pending and at == 0.0 and subemitter_templates.is_empty()):
		seek(at)
	var sim := _to_sim_time(at)
	playback_speed = maxf(0.0, value)
	speed_segments.append({"at": at, "sim": sim, "speed": playback_speed})
	for template in subemitter_templates: template.solver.set_playback_speed(value, at)

func set_emission_rate(value: float, at_seconds: float = -1.0, particle_sample_follows: bool = false) -> void:
	var at := elapsed_seconds if at_seconds < 0.0 else maxf(0.0,at_seconds)
	# Births through this time still use the previous rate. When the owning
	# effect samples this same time later in the frame, that sample can do the
	# numerical integration and geometry once. Collisions, subemitters and
	# rewinds retain the complete synchronous seek.
	var can_defer := particle_sample_follows and _uses_standard_sampling() and subemitter_templates.is_empty() and collision_planes.is_empty()
	if can_defer and at>=elapsed_seconds and not source_destroyed and is_instance_valid(source_node) and not source_node.is_queued_for_deletion():
		elapsed_seconds=at
		_advance_emission(_to_sim_time(at),_emitter_transform(),_emitter_scale())
	else:
		seek(at)
	runtime_emission_rate=maxf(0.0,value)

func _runtime_rate_events(now: float) -> void:
	if runtime_emission_rate<0.0 or not emission_playing or not bool(raw.get("EmissionModule",{}).get("enabled",false)):return
	var begin:=maxf(simulation_time,start_delay)
	var end:=minf(now,stop_time)
	if not bool(raw.get("looping",false)):end=minf(end,start_delay+duration)
	if end<=begin or runtime_emission_rate<=0.0:return
	var amount: float=runtime_emission_fraction+(end-begin)*runtime_emission_rate
	var count:=int(floor(amount+EPSILON))
	for index in range(count):
		var at:=begin+(float(index+1)-runtime_emission_fraction)/runtime_emission_rate
		pending_events.append({"at":at,"count":1,"runtime_rate":true})
	runtime_emission_fraction=maxf(0.0,amount-float(count))

func bind_scene_gravity(value: Vector3, verified: bool = false) -> void:
	source_gravity = value
	source_gravity_verified = verified

func _emitter_transform() -> Transform3D:
	return source_node.global_transform if is_instance_valid(source_node) else last_emitter

func _emitter_scale() -> Vector3:
	return source_node.scale if is_instance_valid(source_node) else last_local_scale

func _rotation_decomposable(basis_local: Basis) -> bool:
	# Test normalized orthogonality, not absolute determinant: tiny but valid
	# uniformly scaled transforms must retain the normal rotation interpolation.
	if basis_local.x.length_squared()==0.0 or basis_local.y.length_squared()==0.0 or basis_local.z.length_squared()==0.0:return false
	var x:=basis_local.x.normalized();var y:=basis_local.y.normalized();var z:=basis_local.z.normalized()
	return absf(x.dot(y))<0.00001 and absf(x.dot(z))<0.00001 and absf(y.dot(z))<0.00001

func _birth_frame(at: float, now: float, current: Transform3D) -> Transform3D:
	if now <= simulation_time + EPSILON: return current
	var weight := clampf((at - simulation_time) / (now - simulation_time), 0.0, 1.0)
	# The caller supplies sampled source animation. Interpolation of its birth
	# transforms is a compatibility boundary, not recovered native scheduling.
	if not _rotation_decomposable(last_emitter.basis) or not _rotation_decomposable(current.basis):
		# A source scale axis can be exactly zero during Birth, or a hierarchy
		# of nonuniform scales and rotations can produce shear. Such a matrix has
		# no unique quaternion decomposition. Preserve its exact affine endpoints
		# and interpolate columns only for this non-decomposable interval; never invent
		# a nonzero scale or feed a singular basis to Godot's quaternion cast.
		# This bounded affine interpolation is an explicit native-solver
		# compatibility choice, not a recovered Unity decomposition algorithm.
		return Transform3D(Basis(last_emitter.basis.x.lerp(current.basis.x,weight),last_emitter.basis.y.lerp(current.basis.y,weight),last_emitter.basis.z.lerp(current.basis.z,weight)),last_emitter.origin.lerp(current.origin,weight))
	return last_emitter.interpolate_with(current, weight)

func _emit_until(now: float, current: Transform3D, local_scale: Vector3) -> void:
	if not emission_playing: return
	if _constant_births_per_period > 0 and runtime_emission_rate < 0.0:
		_emit_constant_rate(now, current, local_scale)
		return
	if period_events.is_empty() and pending_events.is_empty(): return
	var track_due := _finite_hero_tail and runtime_emission_rate < 0.0
	if track_due and now + EPSILON < _hero_emission_due:return
	var end := minf(now, stop_time)
	while not period_events.is_empty() and start_delay + next_cycle * duration <= end + EPSILON:
		if next_cycle > 0 and not bool(raw.get("looping", false)): break
		var base := start_delay + next_cycle * duration
		for event in period_events:
			var item: Dictionary = event.duplicate()
			item.at = base + float(event.at)
			if float(item.at) < stop_time: pending_events.append(item)
		next_cycle += 1
	var remaining: Array = []
	var maximum := int(raw.get("InitialModule", {}).get("maxNumParticles", 1000))
	var use_capacity_bound := _uses_standard_sampling()
	var next_pending := INF
	for event in pending_events:
		var at: float = event.at
		if at > now + EPSILON:
			remaining.append(event)
			if track_due:next_pending = minf(next_pending, at)
			continue
		if at >= stop_time: continue
		if runtime_emission_rate>=0.0 and not event.has("burst") and not bool(event.get("runtime_rate",false)):continue
		var count: int = event.get("count", 0)
		if event.has("burst"):
			if rng.randf() > float(event.burst.get("probability", 1.0)): continue
			count = maxi(0, int(Curves.minmax(event.burst.countCurve, fposmod(at - start_delay, duration) / duration, rng.randf())))
		_emit_births(count, at, now, current, local_scale, maximum, use_capacity_bound)
	pending_events = remaining
	if track_due:
		_hero_emission_due = next_pending
		var next_start := start_delay + next_cycle * duration
		if not period_events.is_empty() and (next_cycle == 0 or bool(raw.get("looping", false))) and next_start <= stop_time + EPSILON:
			_hero_emission_due = minf(_hero_emission_due, next_start)

func _emit_constant_rate(now: float, current: Transform3D, local_scale: Vector3) -> void:
	var end := minf(now, stop_time)
	var maximum := int(raw.get("InitialModule", {}).get("maxNumParticles", 1000))
	var looping := bool(raw.get("looping", false))
	while looping or next_cycle == 0:
		var base := start_delay + next_cycle * duration
		if base > end + EPSILON:
			return
		var at := base + float(_constant_birth_index) / _constant_rate
		if at > now + EPSILON or at >= stop_time:
			return
		_emit_births(1, at, now, current, local_scale, maximum, true)
		_constant_birth_index += 1
		if _constant_birth_index > _constant_births_per_period:
			_constant_birth_index = 1
			next_cycle += 1

func _emit_births(count: int, at: float, now: float, current: Transform3D, local_scale: Vector3, maximum: int, use_capacity_bound: bool) -> void:
	var frame := _birth_frame(at, now, current)
	var weight := 1.0 if now <= simulation_time + EPSILON else clampf((at - simulation_time) / (now - simulation_time), 0.0, 1.0)
	var birth_scale := last_local_scale.lerp(local_scale, weight)
	var births := count
	# The stored count is an upper bound on live particles, including after a rewind.
	if not use_capacity_bound or count > maximum - particles.size():
		var living_at_birth := 0
		for candidate_index in _particle_candidates(at):
			var p: Dictionary = particles[candidate_index]
			if float(p.birth) <= at and float(p.birth) + minf(float(p.life), float(p.get("kill_age", INF))) > at: living_at_birth += 1
		var available := maxi(0, maximum - living_at_birth)
		dropped_at_capacity += maxi(0, count - available)
		births = mini(count, available)
	var birth_batch: Dictionary = {}
	if births > 1 and use_capacity_bound:
		birth_batch.motion = _motion_basis(frame, birth_scale)
		if at == 0.0 and _prepared_hero_births != null:
			if _prepared_hero_births.take_initial_burst(self, births, frame, birth_scale, birth_batch.motion):return
		birth_batch.phase = fposmod(maxf(0.0, at - start_delay), duration) / duration
		birth_batch.initial = raw.get("InitialModule", {})
		_snapshot_birth_shape(birth_batch)
	for _index in range(births): _spawn_particle(at, frame, birth_scale, birth_batch)

func _snapshot_birth_shape(birth_batch: Dictionary) -> void:
	var shape: Dictionary = raw.get("ShapeModule", {})
	if bool(shape.get("enabled", false)):
		# Keep the source's multiply/rotate/translate order for each point.
		birth_batch.shape_basis = Basis.from_euler(Curves.vec(shape.get("m_Rotation", {})) * PI / 180.0, EULER_ORDER_YXZ)
		birth_batch.shape_scale = Curves.vec(shape.get("m_Scale", {"x": 1, "y": 1, "z": 1}))
		birth_batch.shape_position = Curves.vec(shape.get("m_Position", {}))

func _sample_shape() -> Dictionary:
	return _sample_shape_with_pose({})

func _sample_shape_with_pose(birth_batch: Dictionary) -> Dictionary:
	var shape: Dictionary = raw.get("ShapeModule", {})
	var point := Vector3.ZERO
	var direction := Vector3.BACK # Unity shape's +Z emission direction.
	var shape_color := Color.WHITE
	if bool(shape.get("enabled", false)):
		match int(shape.get("type", -1)):
			0, 1, 2, 3:
				# Source sphere/hemisphere volume geometry; PCG distribution is not Unity RNG.
				var shape_type := int(shape.get("type", 0))
				var z := rng.randf() if shape_type in [2, 3] else rng.randf_range(-1.0, 1.0)
				var azimuth := rng.randf() * TAU
				var radial := sqrt(maxf(0.0, 1.0 - z * z))
				direction = Vector3(radial * cos(azimuth), radial * sin(azimuth), z)
				var radius := float(shape.get("radius", {}).get("value", 1.0))
				var thickness := clampf(float(shape.get("radiusThickness", 1.0)), 0.0, 1.0)
				if shape_type in [1, 3]: thickness = 0.0
				point = direction * radius * pow(lerpf(pow(1.0 - thickness, 3.0), 1.0, rng.randf()), 1.0 / 3.0)
			4:
				# Source Cone emits from the base disk (+Z), not a sphere or invented plume.
				# Direction interpolation inside its aperture is a documented compatibility solver.
				var azimuth := rng.randf() * deg_to_rad(float(shape.get("arc", {}).get("value", 360.0)))
				var thickness := clampf(float(shape.get("radiusThickness", 1.0)), 0.0, 1.0)
				var radial := sqrt(lerpf(pow(1.0 - thickness, 2.0), 1.0, rng.randf()))
				var radius := float(shape.get("radius", {}).get("value", 1.0))
				point = Vector3(cos(azimuth), sin(azimuth), 0.0) * radial * radius
				var aperture := deg_to_rad(clampf(float(shape.get("angle", 25.0)), 0.0, 90.0))
				direction = Vector3(cos(azimuth) * radial * sin(aperture), sin(azimuth) * radial * sin(aperture), cos(aperture)).normalized()
			5:
				point = Vector3(rng.randf() - 0.5, rng.randf() - 0.5, rng.randf() - 0.5)
			6:
				if int(shape.get("placementMode", 0)) == 0:
					if shape_mesh_vertices.is_empty(): return {}
					var vertex: Dictionary = shape_mesh_vertices[rng.randi_range(0, shape_mesh_vertices.size() - 1)]
					point = vertex.point; direction = vertex.normal.normalized(); shape_color = vertex.color
				elif int(shape.get("placementMode", 0)) == 2:
					if mesh_triangles.is_empty(): return {}
					var area_choice := rng.randf() * mesh_area
					var lower := 0
					var upper := mesh_triangles.size() - 1
					while lower < upper:
						var middle := floori((lower + upper) * 0.5)
						if area_choice <= float(mesh_triangles[middle].area_end):
							upper = middle
						else:
							lower = middle + 1
					var triangle: Dictionary = mesh_triangles[lower]
					var root_u := sqrt(rng.randf())
					var weights := Vector3(1.0 - root_u, root_u * (1.0 - rng.randf()), 0.0)
					weights.z = 1.0 - weights.x - weights.y
					direction = Vector3.ZERO
					shape_color = Color(0, 0, 0, 0)
					for j in range(3):
						point += triangle.points[j] * weights[j]
						direction += triangle.normals[j] * weights[j]
						shape_color += triangle.colors[j] * weights[j]
					direction = direction.normalized()
				else: return {}
				point += direction * float(shape.get("m_MeshNormalOffset", 0.0))
				if not bool(shape.get("m_UseMeshColors", true)): shape_color = Color.WHITE
			10:
				var angle := rng.randf() * deg_to_rad(float(shape.get("arc", {}).get("value", 360.0)))
				direction = Vector3(cos(angle), sin(angle), 0)
				var radius := float(shape.get("radius", {}).get("value", 1.0))
				var thickness := clampf(float(shape.get("radiusThickness", 1.0)), 0.0, 1.0)
				if thickness > 0.0: radius *= sqrt(lerpf(pow(1.0 - thickness, 2), 1.0, rng.randf()))
				point = direction * radius
			_:
				return {} # Do not invent a shape for unsupported source modules.
		var shape_basis: Basis
		if birth_batch.has("shape_basis"):
			shape_basis = birth_batch.shape_basis
			point = shape_basis * (point * birth_batch.shape_scale) + birth_batch.shape_position
		else:
			shape_basis = Basis.from_euler(Curves.vec(shape.get("m_Rotation", {})) * PI / 180.0, EULER_ORDER_YXZ)
			point = shape_basis * (point * Curves.vec(shape.get("m_Scale", {"x": 1, "y": 1, "z": 1}))) + Curves.vec(shape.get("m_Position", {}))
		var random_direction := clampf(float(shape.get("randomDirectionAmount", 0.0)), 0.0, 1.0)
		if random_direction > 0.0:
			var z := rng.randf_range(-1.0, 1.0)
			var azimuth := rng.randf() * TAU
			var radial := sqrt(maxf(0.0, 1.0 - z * z))
			direction = direction.lerp(Vector3(radial * cos(azimuth), radial * sin(azimuth), z), random_direction).normalized()
		direction = shape_basis * direction
	return {"point": point, "direction": direction, "color": shape_color}

func _motion_basis(frame: Transform3D, local_scale: Vector3) -> Basis:
	var source_basis := compatibility_basis.inverse() * frame.basis
	match int(raw.get("scalingMode", 0)):
		0: return frame.basis
		1: return compatibility_basis * source_basis.orthonormalized().scaled_local(local_scale)
		2: return compatibility_basis * source_basis.orthonormalized()
	return frame.basis

func _spawn_particle(at: float, frame: Transform3D, local_scale: Vector3, birth_batch: Dictionary = {}) -> void:
	_settled_hero_tail = false
	if _prepared_hero_births != null and at == 0.0 and birth_batch.has("motion"):
		if _prepared_hero_births.take(self, at, frame, local_scale, birth_batch.motion):return
	var stream: RefCounted = _firework.stream if _firework != null else _firework_burst_stream
	if stream != null:
		var motion: Basis = birth_batch.motion if birth_batch.has("motion") else _motion_basis(frame,local_scale)
		if stream.take(self,at,frame,local_scale,motion): return
	var sample := _sample_shape_with_pose(birth_batch) if birth_batch.has("shape_basis") else _sample_shape()
	if sample.is_empty(): return
	var initial: Dictionary = birth_batch.initial if birth_batch.has("initial") else raw.get("InitialModule", {})
	var phase: float = birth_batch.phase if birth_batch.has("phase") else fposmod(maxf(0.0, at - start_delay), duration) / duration
	var life := maxf(0.0, Curves.minmax(initial.get("startLifetime", {}), phase, rng.randf()))
	if life <= 0.0: return
	var rot := Curves.minmax(initial.get("startRotation", {}), phase, rng.randf())
	if rng.randf() < float(initial.get("randomizeRotationDirection", 0.0)): rot *= -1.0
	var speed := Curves.minmax(initial.get("startSpeed", {}), phase, rng.randf())
	var p: Dictionary = {"birth": at, "life": life, "size": Curves.minmax(initial.get("startSize", {}), phase, rng.randf()), "shape_point": sample.point, "start": frame * sample.point, "birth_frame": frame, "birth_scale": local_scale, "motion_basis": _motion_basis(frame, local_scale) if birth_batch.is_empty() else birth_batch.motion, "velocity": sample.direction * speed, "color": sample.color * sample_color(initial.get("startColor", {}), phase, rng.randf()), "rotation": rot, "size_mix": rng.randf(), "color_mix": rng.randf(), "limit_mix": rng.randf(), "tile_mix": rng.randf(), "tile_start_mix": rng.randf(), "rotation_mix": rng.randf(), "velocity_mix": Vector3(rng.randf(), rng.randf(), rng.randf()), "row_mix": rng.randf(), "flip_u": rng.randf(), "flip_v": rng.randf(), "sim_age": 0.0, "displacement": Vector3.ZERO, "sim_rotation": rot}
	p.force_mix = Vector3(rng.randf(), rng.randf(), rng.randf())
	p.gravity_mix = rng.randf()
	p.inherit_mix = rng.randf()
	p.inherited_velocity = emitter_velocity
	p.kill_age = INF
	p.collision_loss = 0.0
	p.collision_hits = 0
	p.sim_velocity = p.velocity + _velocity_over_life(p, 0.0) + _inherit_velocity(p, 0.0)
	p.sim_render_velocity = p.sim_velocity + _spatial_velocity(p, Vector3.ZERO, 0.0)
	p.sub_cursors = []
	p.sub_probabilities = []
	for template in subemitter_templates:
		p.sub_cursors.append(1)
		p.sub_probabilities.append(rng.randf() <= float(template.probability) if int(template.type) == 0 else true)
	particles.append(p)
	emitted_count += 1

static func gradient(d: Dictionary, t: float) -> Color:
	var result := Color.WHITE
	for part in ["color", "alpha"]:
		var count := int(d.get("m_NumColorKeys" if part == "color" else "m_NumAlphaKeys", 0))
		if count == 0: continue
		var times: Array = []
		for i in range(count): times.append(float(d.get(("ctime" if part == "color" else "atime") + str(i), 0)) / 65535.0)
		var index := 0
		while index < count - 1 and t >= float(times[index + 1]): index += 1
		var a := Curves.color(d.get("key" + str(index), {}))
		var b := Curves.color(d.get("key" + str(mini(index + 1, count - 1)), {}))
		var u := 0.0
		if index < count - 1 and float(times[index + 1]) > float(times[index]): u = clampf((t - float(times[index])) / (float(times[index + 1]) - float(times[index])), 0.0, 1.0)
		if int(d.get("m_Mode", 0)) == 1: u = 0.0
		var c := a.lerp(b, u)
		if part == "color": result.r = c.r; result.g = c.g; result.b = c.b
		else: result.a = c.a
	return result

static func sample_color(d: Dictionary, t: float, mix_value: float) -> Color:
	match int(d.get("minMaxState", 0)):
		0: return Curves.color(d.get("maxColor", {}))
		1: return gradient(d.get("maxGradient", {}), t)
		2: return Curves.color(d.get("minColor", {})).lerp(Curves.color(d.get("maxColor", {})), mix_value)
		3: return gradient(d.get("minGradient", {}), t).lerp(gradient(d.get("maxGradient", {}), t), mix_value)
		4: return gradient(d.get("maxGradient", {}), mix_value)
	return Color.WHITE

func _velocity_over_life(p: Dictionary, normalized: float) -> Vector3:
	var module: Dictionary = raw.get("VelocityModule", {})
	if not bool(module.get("enabled", false)): return Vector3.ZERO
	if _constant_zero_linear: return Vector3.ZERO
	var velocity := Vector3(Curves.minmax(module.get("x", {}), normalized, p.velocity_mix.x), Curves.minmax(module.get("y", {}), normalized, p.velocity_mix.y), Curves.minmax(module.get("z", {}), normalized, p.velocity_mix.z))
	if bool(module.get("inWorldSpace", false)): velocity = p.motion_basis.inverse() * (compatibility_basis * velocity)
	return velocity

func _integrate(p: Dictionary, state: Dictionary, dt: float) -> Dictionary:
	return _integrate_step(p, state, dt, false)

func _integrate_step(p: Dictionary, state: Dictionary, dt: float, reuse_state: bool) -> Dictionary:
	var normalized := clampf((float(state.age) + dt) / float(p.life), 0.0, 1.0)
	var velocity: Vector3 = state.velocity
	# Velocity-over-life is an additive velocity, not an acceleration added
	# every step. Apply the difference from its preceding sample.
	velocity += _velocity_over_life(p, normalized) - _velocity_over_life(p, float(state.age) / float(p.life))
	velocity += _inherit_velocity(p, normalized) - _inherit_velocity(p, float(state.age) / float(p.life))
	velocity += _acceleration(p, normalized, int(floor((float(state.age) + EPSILON) / STEP))) * dt
	var limit: Dictionary = raw.get("ClampVelocityModule", {})
	if bool(limit.get("enabled", false)):
		var amount := 1.0 - pow(1.0 - clampf(float(limit.get("dampen", 0.0)), 0.0, 1.0), dt / STEP)
		if bool(limit.get("separateAxis", false)):
			for axis in range(3):
				var cap := maxf(0.0, Curves.minmax(limit.get(["x", "y", "z"][axis], {}), normalized, p.limit_mix))
				velocity[axis] = lerpf(velocity[axis], clampf(velocity[axis], -cap, cap), amount)
		else:
			var cap := maxf(0.0, Curves.minmax(limit.get("magnitude", {}), normalized, p.limit_mix))
			var speed := velocity.length()
			if speed > cap: velocity *= lerpf(speed, cap, amount) / speed
		var drag := maxf(0.0, Curves.minmax(limit.get("drag", {}), normalized, p.limit_mix))
		if drag > 0.0:
			if bool(limit.get("multiplyDragByParticleSize", false)): drag *= float(p.size)
			if bool(limit.get("multiplyDragByParticleVelocity", false)): drag *= velocity.length()
			velocity *= maxf(0.0, 1.0 - drag * dt)
	var rot: float = state.rotation
	var rotation_module: Dictionary = raw.get("RotationModule", {})
	if bool(rotation_module.get("enabled", false)): rot += Curves.minmax(rotation_module.get("curve", {}), normalized, p.rotation_mix) * dt
	var by_speed: Dictionary = raw.get("RotationBySpeedModule", {})
	if bool(by_speed.get("enabled", false)):
		var speed_range: Dictionary = by_speed.get("range", {})
		var span := float(speed_range.get("y", 1.0)) - float(speed_range.get("x", 0.0))
		var speed_t := clampf((velocity.length() - float(speed_range.get("x", 0.0))) / maxf(span, EPSILON), 0.0, 1.0)
		rot += Curves.minmax(by_speed.get("curve", {}), speed_t, p.rotation_mix) * dt
	var multiplier := 1.0
	if bool(raw.get("VelocityModule", {}).get("enabled", false)): multiplier = Curves.minmax(raw.VelocityModule.get("speedModifier", {"scalar": 1.0}), normalized, p.velocity_mix.x)
	var render_velocity := (velocity + _spatial_velocity(p, state.position, normalized)) * multiplier
	# Only the base solver's private full-step loop opts in. Collision handling
	# and overridden _integrate methods retain a distinct previous/next state.
	if reuse_state and collision_planes.is_empty():
		var next_position: Vector3 = state.position + render_velocity * dt
		state.age = float(state.age) + dt
		state.position = next_position; state.velocity = velocity
		state.render_velocity = render_velocity; state.rotation = rot
		return state
	var next: Dictionary = {"age": float(state.age) + dt, "position": state.position + render_velocity * dt, "velocity": velocity, "render_velocity": render_velocity, "rotation": rot, "kill_age": state.get("kill_age", INF), "collision_loss": state.get("collision_loss", 0.0), "collision_hits": state.get("collision_hits", 0)}
	return _resolve_collisions(p, state, next, normalized)

func _can_constant_step() -> bool:
	return _can_sample_hoist(false)

func _can_random_force_step() -> bool:
	var force: Dictionary = raw.get("ForceModule", {})
	return bool(force.get("enabled", false)) and bool(force.get("randomizePerFrame", false)) and _can_sample_hoist(true)

func _can_sample_hoist(allow_random_force: bool, allow_curve_limit_and_birth_velocity: bool = false) -> bool:
	# Script subclasses may add integration behavior (for example Coin Noise).
	if not _uses_standard_sampling(): return false
	if not collision_planes.is_empty(): return false
	var velocity_module: Dictionary = raw.get("VelocityModule", {})
	if bool(velocity_module.get("enabled", false)):
		for field in ["x", "y", "z", "speedModifier"]:
			if int(velocity_module.get(field, {}).get("minMaxState", 0)) not in [0, 3]: return false
		if not _zero_constant_components(velocity_module, ["orbitalX", "orbitalY", "orbitalZ", "radial"]): return false
	var limit: Dictionary = raw.get("ClampVelocityModule", {})
	if bool(limit.get("enabled", false)):
		# Both paths require a scalar speed cap and exactly zero drag.
		if bool(limit.get("separateAxis", false)): return false
		var limit_mode := int(limit.get("magnitude", {}).get("minMaxState", 0))
		if limit_mode not in [0, 3] and (not allow_curve_limit_and_birth_velocity or limit_mode not in [1, 2]): return false
		if not _zero_constant_components(limit, ["drag"]): return false
	# In birth mode the extended worker path can hoist a time-independent sample.
	var inherit:Dictionary=raw.get("InheritVelocityModule",{})
	if bool(inherit.get("enabled", false)) and int(raw.get("moveWithTransform", 0)) == 1 and int(inherit.get("m_Mode", 0)) == 0:
		if not allow_curve_limit_and_birth_velocity or int(inherit.get("m_Curve", {}).get("minMaxState", 0)) not in [0, 3]: return false
	if bool(raw.get("RotationBySpeedModule",{}).get("enabled",false)):return false
	var force: Dictionary = raw.get("ForceModule", {})
	if bool(force.get("enabled", false)):
		if bool(force.get("randomizePerFrame", false)) and not allow_random_force: return false
		for axis in ["x", "y", "z"]:
			if int(force.get(axis, {}).get("minMaxState", 0)) not in [0, 3]: return false
	if int(raw.get("InitialModule", {}).get("gravityModifier", {}).get("minMaxState", 0)) not in [0, 3]: return false
	var rotation_module: Dictionary = raw.get("RotationModule", {})
	return not bool(rotation_module.get("enabled", false)) or int(rotation_module.get("curve", {}).get("minMaxState", 0)) in [0, 3]

func _constant_step_state(p: Dictionary, state: Dictionary, until: float) -> Dictionary:
	# Keep every original 1/120-second Euler step and arithmetic order. Only
	# constant module sampling and per-step Dictionary allocation are hoisted.
	# Nonrandomized mode 0/3 modules depend only on birth-time mixes.
	# Per-step randomized force retains the original sampler and step index.
	var age: float = state.age
	if age + STEP > until + EPSILON: return state
	var velocity: Vector3 = state.velocity
	var pos: Vector3 = state.position
	var rot: float = state.rotation
	var force: Dictionary = raw.get("ForceModule", {})
	var random_force: bool = bool(force.get("enabled", false)) and bool(force.get("randomizePerFrame", false))
	var acceleration_step: Vector3 = Vector3.ZERO if random_force else _acceleration(p, 0.0, 0) * STEP
	var velocity_module: Dictionary = raw.get("VelocityModule", {})
	var velocity_enabled: bool = bool(velocity_module.get("enabled", false))
	var additive_delta: Vector3 = Vector3.ZERO
	var multiplier: float = 1.0
	if velocity_enabled:
		var additive: Vector3 = _velocity_over_life(p, 0.0)
		additive_delta = additive - additive
		multiplier = Curves.minmax(velocity_module.get("speedModifier", {"scalar": 1.0}), 0.0, p.velocity_mix.x)
	var render_velocity: Vector3 = state.render_velocity
	var limit: Dictionary = raw.get("ClampVelocityModule", {})
	var limited: bool = bool(limit.get("enabled", false))
	var limit_amount: float = 1.0 - pow(1.0 - clampf(float(limit.get("dampen", 0.0)), 0.0, 1.0), STEP / STEP) if limited else 0.0
	var limit_cap: float = maxf(0.0, Curves.minmax(limit.get("magnitude", {}), 0.0, p.limit_mix)) if limited else 0.0
	var rotation_module: Dictionary = raw.get("RotationModule", {})
	var rotates: bool = bool(rotation_module.get("enabled", false))
	var rotation_step: float = Curves.minmax(rotation_module.get("curve", {}), 0.0, p.rotation_mix) * STEP if rotates else 0.0
	while age + STEP <= until + EPSILON:
		if velocity_enabled:
			velocity += additive_delta
			velocity += Vector3.ZERO - Vector3.ZERO
		if random_force:
			var normalized: float = clampf((age + STEP) / float(p.life), 0.0, 1.0)
			velocity += _acceleration(p, normalized, int(floor((age + EPSILON) / STEP))) * STEP
		else:
			velocity += acceleration_step
		if limited:
			var speed: float = velocity.length()
			if speed > limit_cap: velocity *= lerpf(speed, limit_cap, limit_amount) / speed
		if rotates: rot += rotation_step
		render_velocity = (velocity + Vector3.ZERO) * multiplier if velocity_enabled else velocity
		pos += render_velocity * STEP
		age += STEP
	state.age = age; state.position = pos; state.velocity = velocity
	state.render_velocity = render_velocity; state.rotation = rot
	return state

func _zero_constant_components(module: Dictionary, fields: Array) -> bool:
	for field in fields:
		var curve: Dictionary = module.get(field, {})
		if int(curve.get("minMaxState", 0)) != 0 or Curves.number(curve.get("scalar", 0.0)) != 0.0: return false
	return true

func _particle_state(p: Dictionary, age: float) -> Dictionary:
	var previous_linear: bool = _constant_zero_linear
	var previous_spatial: bool = _constant_zero_spatial
	_constant_zero_linear = false; _constant_zero_spatial = false
	# No subclass callback can change a module during this base-only evaluation.
	if _uses_standard_sampling():
		var velocity_module: Dictionary = raw.get("VelocityModule", {})
		if bool(velocity_module.get("enabled", false)):
			_constant_zero_linear = _zero_constant_components(velocity_module, ["x", "y", "z"])
			if bool(velocity_module.get("inWorldSpace", false)) and (not is_finite(p.motion_basis.determinant()) or absf(p.motion_basis.determinant()) <= EPSILON): _constant_zero_linear = false
			_constant_zero_spatial = _zero_constant_components(velocity_module, ["orbitalX", "orbitalY", "orbitalZ", "radial"])
	if age + EPSILON < float(p.sim_age):
		p.sim_age = 0.0; p.displacement = Vector3.ZERO; p.sim_velocity = p.velocity + _velocity_over_life(p, 0.0) + _inherit_velocity(p, 0.0); p.sim_rotation = p.rotation; p.sim_render_velocity = p.sim_velocity + _spatial_velocity(p, Vector3.ZERO, 0.0); p.kill_age = INF; p.collision_loss = 0.0; p.collision_hits = 0
	var state: Dictionary = {"age": p.sim_age, "position": p.displacement, "velocity": p.sim_velocity, "rotation": p.sim_rotation, "render_velocity": p.sim_render_velocity, "kill_age": p.kill_age, "collision_loss": p.collision_loss, "collision_hits": p.collision_hits}
	if _can_constant_step() or _can_random_force_step():
		state = _constant_step_state(p, state, age)
	else:
		var reuse_state: bool = _uses_standard_sampling() and collision_planes.is_empty()
		while float(state.age) + STEP <= age + EPSILON:
			state = _integrate_step(p, state, STEP, true) if reuse_state else _integrate(p, state, STEP)
	p.sim_age = state.age; p.displacement = state.position; p.sim_velocity = state.velocity; p.sim_rotation = state.rotation; p.sim_render_velocity = state.get("render_velocity", state.velocity); p.kill_age = state.kill_age; p.collision_loss = state.collision_loss; p.collision_hits = state.collision_hits
	if age > float(state.age) + EPSILON: state = _integrate(p, state, age - float(state.age))
	_constant_zero_linear = previous_linear; _constant_zero_spatial = previous_spatial
	return state

func _position(p: Dictionary, time: float) -> Vector3:
	var state := _particle_state(p, time)
	if int(raw.get("moveWithTransform", 0)) == 1: return p.start + p.motion_basis * state.position
	var frame := _emitter_transform()
	return frame * p.shape_point + _motion_basis(frame, _emitter_scale()) * state.position

func _uv_corners(p: Dictionary, age: float, speed: float) -> Array:
	return ParallelBillboards.uv_corners(raw.get("UVModule", {}), p, age, speed)

func _advance_emission(now: float, frame: Transform3D, local_scale: Vector3) -> void:
	if elapsed_seconds > last_wall_seconds + EPSILON:
		emitter_velocity = (frame.origin - last_emitter.origin) / (elapsed_seconds - last_wall_seconds)
	# Rewinding resamples existing particles; it must not restart an emitter.
	if now + EPSILON >= simulation_time:
		_runtime_rate_events(now)
		_emit_until(now, frame, local_scale)
		simulation_time = now; last_emitter = frame; last_local_scale = local_scale; last_wall_seconds = elapsed_seconds

func seek(seconds: float) -> void:
	_sample_seek(seconds, null)

func queue_leaf_seek(seconds: float) -> QueuedSeek:
	return _queue_leaf_seek(seconds, false)

func queue_leaf_seek_with_foreground(seconds: float) -> QueuedSeek:
	return _queue_leaf_seek(seconds, true)

func _queue_leaf_seek(seconds: float, keep_foreground: bool) -> QueuedSeek:
	# Child events may sample or alter other emitters. Only independent base
	# solvers with an existing workload can enter the same-frame queue.
	if _settled_hero_tail or _firework != null or particles.size() < 16 or not subemitter_templates.is_empty():
		return null
	if not _uses_standard_sampling() or source_destroyed or not is_instance_valid(source_node) or source_node.is_queued_for_deletion():
		return null
	if _skip_initial_geometry:
		return null
	var pending := QueuedSeek.new()
	pending.keep_foreground = keep_foreground
	_sample_seek(seconds, pending)
	return pending

func run_queued_foreground(pending: QueuedSeek) -> void:
	if not pending.foreground.is_valid():return
	var started := Time.get_ticks_usec() if profile_seek else 0
	pending.foreground.call()
	pending.foreground = Callable()
	if profile_seek:
		_worker_profile.foreground_usec = Time.get_ticks_usec() - started
		pending.worker_elapsed += _worker_profile.foreground_usec

func finish_leaf_seek(pending: QueuedSeek) -> void:
	run_queued_foreground(pending)
	var stage := Time.get_ticks_usec() if profile_seek else 0
	_collect_worker_states(pending.jobs, pending.draw, pending.chunks, stage)
	if profile_seek:
		pending.timings.worker_usec = pending.worker_elapsed + Time.get_ticks_usec() - stage
		stage = Time.get_ticks_usec()
	_draw_seek(pending.time, pending.frame, pending.scale, pending.started, stage, pending.timings)

func _sample_seek(seconds: float, pending: QueuedSeek) -> void:
	var seek_started:int=Time.get_ticks_usec() if profile_seek else 0
	if profile_seek: _native_numeric_samples = 0
	var seek_stage:int=seek_started
	var seek_times:Dictionary={}
	elapsed_seconds = maxf(seconds, 0.0)
	# The wrapper is not the original emitter GO. Destroying that GO must also
	# destroy its particles, unlike an explicit StopEmitting action.
	if source_destroyed or not is_instance_valid(source_node) or source_node.is_queued_for_deletion():
		source_destroy()
		return
	var now := _to_sim_time(elapsed_seconds)
	var forward := now >= simulation_time
	_death_draw_states.clear()
	var frame := _emitter_transform()
	var local_scale := _emitter_scale()
	_advance_emission(now,frame,local_scale)
	if _settled_hero_tail:
		if forward:return
		_settled_hero_tail = false
	if profile_seek:
		seek_times.emission_usec=Time.get_ticks_usec()-seek_stage
		seek_stage=Time.get_ticks_usec()
	if defer_initial_geometry and _skip_initial_geometry and now == 0.0 and _finish_undrawn_mesh_birth():
		if profile_seek:
			seek_times.undrawn_birth_usec = Time.get_ticks_usec() - seek_stage
			_record_seek_profile(seek_started, seek_times, 0)
		return
	_update_subemitters(now)
	if _firework_burst_stream != null:_firework_burst_stream.poll(self)
	if profile_seek:
		seek_times.subemitters_usec=Time.get_ticks_usec()-seek_stage
		seek_stage=Time.get_ticks_usec()
	if _firework != null:
		if _firework.present(self, now, frame, local_scale):
			_finish_seek(now)
			if profile_seek: _record_seek_profile(seek_started, seek_times, Time.get_ticks_usec()-seek_stage)
			return
		_firework.restore(self)
		_firework = null
	_prepare_worker_states(now, frame, local_scale, pending)
	if pending != null:
		pending.time = now
		pending.frame = frame
		pending.scale = local_scale
		pending.started = seek_started
		pending.timings = seek_times
		if profile_seek: pending.worker_elapsed = Time.get_ticks_usec() - seek_stage
		return
	if profile_seek:
		seek_times.worker_usec=Time.get_ticks_usec()-seek_stage
		seek_stage=Time.get_ticks_usec()
	_draw_seek(now, frame, local_scale, seek_started, seek_stage, seek_times)

func _submit_particle_surface(arrays: Array) -> void:
	if _blast_mark_surface != null:
		_blast_mark_surface.submit(mesh, arrays)
	else:
		if mesh.get_surface_count() > 0: mesh.clear_surfaces()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

func _draw_seek(now: float, frame: Transform3D, local_scale: Vector3, seek_started: int, seek_stage: int, seek_times: Dictionary) -> void:
	var state_usec:int=0
	live_count = 0
	screen_size_clamped = 0
	collision_count = 0
	if not _parallel_surface.is_empty():
		live_count = _worker_indices.size()
		collision_count = _parallel_collision_hits
		screen_size_clamped = _parallel_screen_clamps
		_finish_seek(now)
		if profile_seek:
			seek_times.loop_usec = Time.get_ticks_usec() - seek_stage
			seek_times.state_usec = 0
			seek_stage = Time.get_ticks_usec()
		_submit_particle_surface(_parallel_surface)
		_parallel_surface = []
		if profile_seek: _record_seek_profile(seek_started, seek_times, Time.get_ticks_usec() - seek_stage)
		return
	if particles.is_empty() or (_worker_filtered and _worker_indices.is_empty()):
		if mesh.get_surface_count() > 0: mesh.clear_surfaces()
		_finish_seek(now)
		if profile_seek:
			seek_times.loop_usec=Time.get_ticks_usec()-seek_stage
			seek_times.state_usec=state_usec
			_record_seek_profile(seek_started,seek_times,0)
		return
	var vertices := PackedVector3Array(); var uvs := PackedVector2Array(); var colors := PackedColorArray(); var indices := PackedInt32Array(); var normals := PackedVector3Array()
	# Exact live count is known for eligible collisionless billboard solvers.
	var indexed_quads: bool = _worker_filtered and int(source_renderer.get("m_RenderMode", 0)) in [0, 1, 2]
	var quad_cursor: int = 0
	if indexed_quads:
		var count: int = _worker_indices.size()
		vertices.resize(count * 4); uvs.resize(count * 4); colors.resize(count * 4)
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var view_right := camera.global_basis.x.normalized() if camera != null else compatibility_basis.x.normalized()
	var view_up := camera.global_basis.y.normalized() if camera != null else compatibility_basis.y.normalized()
	if capture_camera_right.length_squared()>0.0:view_right=capture_camera_right.normalized()
	if capture_camera_up.length_squared()>0.0:view_up=capture_camera_up.normalized()
	var view_normal := view_right.cross(view_up).normalized()
	var mode := int(source_renderer.get("m_RenderMode", 0))
	var screen_bound := BillboardBounds.build(camera,source_renderer) if mode!=4 and _worker_filtered else null
	var world_space := int(raw.get("moveWithTransform", 0)) == 1
	var rotate_billboard := mode != 1 or not bool(source_renderer.get("m_RotateWithStretchDirection", true))
	var horizontal_right := compatibility_basis.x.normalized() if mode == 2 else Vector3.ZERO
	var horizontal_up := compatibility_basis.z.normalized() if mode == 2 else Vector3.ZERO
	var horizontal_normal := horizontal_right.cross(horizontal_up).normalized() if mode == 2 else Vector3.ZERO
	if indexed_quads:
		normals.resize(vertices.size())
		normals.fill(horizontal_normal if mode == 2 else view_normal)
	# No subclass callback can mutate these module/renderer snapshots mid-seek.
	var frame_modules: bool = _can_snapshot_draw()
	var size_module: Dictionary = raw.get("SizeModule", {})
	var color_module: Dictionary = raw.get("ColorModule", {})
	var size_enabled: bool = bool(size_module.get("enabled", false))
	var size_sampler: RefCounted = _draw_sampler(size_module.curve, CurveSampler) if frame_modules and size_enabled else null
	var color_enabled: bool = bool(color_module.get("enabled", false))
	var color_sampler: RefCounted = _draw_sampler(color_module.gradient, ColorSampler) if frame_modules and color_enabled else null
	var uv_module: Dictionary = raw.get("UVModule", {})
	var atlas_rows := ParallelBillboards.prepare_atlas_rows(uv_module) if frame_modules and mode != 4 else null
	var basic_uvs: bool = frame_modules and (not bool(uv_module.get("enabled", false)) or int(uv_module.get("mode", 0)) != 0)
	var flip_u: float = float(uv_module.get("flipU", 0.0))
	var flip_v: float = float(uv_module.get("flipV", 0.0))
	# Base-only local motion is a pure function of these frame snapshots.
	# Degenerate/nonfinite transforms and every subclass retain the old path.
	var frame_det:float=frame.basis.determinant()
	var compatibility_det:float=compatibility_basis.determinant()
	var shared_local_motion:bool=frame_modules and int(raw.get("moveWithTransform",0))!=1 and is_finite(frame_det) and absf(frame_det)>EPSILON and is_finite(compatibility_det) and absf(compatibility_det)>EPSILON and is_finite(local_scale.x) and is_finite(local_scale.y) and is_finite(local_scale.z)
	var local_motion:=Basis.IDENTITY
	var local_scale_x:float=0.0;var local_scale_y:float=0.0;var local_scale_z:float=0.0
	if shared_local_motion:
		local_motion=_motion_basis(frame,local_scale)
		local_scale_x=local_motion.x.length();local_scale_y=local_motion.y.length();local_scale_z=local_motion.z.length()
	var particle_count := _worker_indices.size() if _worker_filtered else particles.size()
	var layout_started := Time.get_ticks_usec() if profile_seek and mode == 4 else 0
	var mesh_layout := _renderer_mesh_particle_layout() if mode == 4 and particle_count > 0 and not _skip_initial_geometry else null
	if profile_seek and mesh_layout != null:
		seek_times.mesh_layout_usec = Time.get_ticks_usec() - layout_started
		seek_times.mesh_vertices_usec = 0
	var has_death_draw_states := not _death_draw_states.is_empty()
	for slot in range(particle_count):
		var particle_index := _worker_indices[slot] if _worker_filtered else slot
		var p: Dictionary = particles[particle_index]
		var age := now - float(p.birth)
		if age < 0.0 or age >= minf(float(p.life), float(p.get("kill_age", INF))) or (float(p.birth) > stop_time and not bool(p.get("manual_emit", false))): continue
		live_count += 1
		var normalized := age / float(p.life)
		var size: float = p.size
		if frame_modules:
			if size_enabled: size *= size_sampler.sample(normalized,p.size_mix)
		elif bool(raw.get("SizeModule", {}).get("enabled", false)): size *= Curves.minmax(raw.SizeModule.curve, normalized, p.size_mix)
		var color: Color = p.color
		if frame_modules:
			if color_enabled: color *= color_sampler.sample(normalized, p.color_mix)
		elif bool(raw.get("ColorModule", {}).get("enabled", false)): color *= sample_color(raw.ColorModule.gradient, normalized, p.color_mix)
		var state: Dictionary
		if not _worker_states.is_empty():
			state = _worker_states[slot]
		elif has_death_draw_states and _death_draw_states.has(particle_index):
			state = _death_draw_states[particle_index]
		else:
			var state_started:int=Time.get_ticks_usec() if profile_seek else 0
			state = _particle_state(p, age)
			if profile_seek:state_usec+=Time.get_ticks_usec()-state_started
		collision_count += int(state.get("collision_hits", 0))
		if age >= float(state.get("kill_age", INF)): live_count -= 1; continue
		var motion: Basis = local_motion if shared_local_motion else p.motion_basis if world_space else _motion_basis(frame, local_scale)
		var center: Vector3 = p.start + motion * state.position if world_space else frame * p.shape_point + motion * state.position
		var scale_x:float=local_scale_x if shared_local_motion else motion.x.length(); var scale_y:float=local_scale_y if shared_local_motion else motion.y.length()
		var right := view_right; var up := view_up; var normal := view_normal
		if mode == 4:
			if _skip_initial_geometry:continue
			var alignment := int(source_renderer.get("m_RenderAlignment", 0))
			var local_basis: Basis = motion.orthonormalized() if alignment == 2 else compatibility_basis.orthonormalized()
			local_basis = (local_basis * Basis(Vector3.BACK, float(state.rotation))).scaled_local(Vector3(motion.x.length(), motion.y.length(), motion.z.length()) * size)
			var vertices_started := Time.get_ticks_usec() if profile_seek else 0
			mesh_layout.append_vertices(Transform3D(local_basis, center), color, vertices, normals, colors)
			if profile_seek: seek_times.mesh_vertices_usec += Time.get_ticks_usec() - vertices_started
			continue
		if mode == 2:
			right = horizontal_right; up = horizontal_up
			normal = horizontal_normal; scale_y = local_scale_z if shared_local_motion else motion.z.length()
		elif mode == 1:
			var velocity: Vector3 = motion * state.get("render_velocity", state.velocity)
			var projected := velocity - view_normal * velocity.dot(view_normal)
			if projected.length_squared() > EPSILON: up = projected.normalized(); right = up.cross(view_normal).normalized()
			scale_y = scale_y * float(source_renderer.get("m_LengthScale", 1.0)) + velocity.length() * float(source_renderer.get("m_VelocityScale", 0.0)) / maxf(absf(size), EPSILON)
		var rot: float = state.rotation
		# Stretched particles follow velocity when the source renderer requests it.
		if rotate_billboard:
			var axes := Basis(normal, rot)
			right = axes * right; up = axes * up
		var x := right * size * scale_x * 0.5
		var y := up * size * scale_y * 0.5
		var screen_scale := 1.0 if screen_bound!=null and screen_bound.fits(center,x,y) else _screen_size_scale(center,x,y,camera)
		if not is_equal_approx(screen_scale, 1.0): screen_size_clamped += 1
		if _skip_initial_geometry:continue
		x *= screen_scale; y *= screen_scale
		var start: int = quad_cursor * 4 if indexed_quads else vertices.size()
		if indexed_quads:
			vertices[start] = center + (-x + y)
			vertices[start + 1] = center + (x + y)
			vertices[start + 2] = center + (x - y)
			vertices[start + 3] = center + (-x - y)
			for corner in range(4): colors[start + corner] = color
		else:
			for offset in [-x + y, x + y, x - y, -x - y]: vertices.append(center + offset); colors.append(color); normals.append(normal)
		var particle_uvs: Array
		if basic_uvs:
			var variant: int = (1 if float(p.flip_u) < flip_u else 0) + (2 if float(p.flip_v) < flip_v else 0)
			particle_uvs = BASIC_QUAD_UVS[variant]
		elif atlas_rows != null: particle_uvs = atlas_rows.sample(p)
		else: particle_uvs = _uv_corners(p, age, state.get("render_velocity", state.velocity).length())
		if indexed_quads:
			for corner in range(4): uvs[start + corner] = particle_uvs[corner]
		else:
			for uv in particle_uvs: uvs.append(uv)
		if indexed_quads:
			quad_cursor += 1
		else:
			indices.append_array(PackedInt32Array([start, start + 1, start + 2, start, start + 2, start + 3]))
	if indexed_quads and quad_cursor * 4 != vertices.size():
		vertices.resize(quad_cursor * 4); uvs.resize(quad_cursor * 4); colors.resize(quad_cursor * 4); normals.resize(quad_cursor * 4)
	if indexed_quads and quad_cursor > 0:
		if _billboard_topology == null: _billboard_topology = ParallelBillboards.Topology.new()
		_billboard_topology.reserve(quad_cursor)
		indices = _billboard_topology.indices if _billboard_topology.capacity == quad_cursor else _billboard_topology.indices.slice(0, quad_cursor * 6)
	if mesh_layout != null and not vertices.is_empty():
		mesh_layout.reserve_topology(live_count)
		uvs = mesh_layout.repeated_uvs if live_count == mesh_layout.capacity else mesh_layout.repeated_uvs.slice(0, vertices.size())
		indices = mesh_layout.repeated_indices if live_count == mesh_layout.capacity else mesh_layout.repeated_indices.slice(0, live_count * mesh_layout.source_indices.size())
	_finish_seek(now)
	if profile_seek:
		# loop includes allocation/module setup/geometry and its nested state work.
		seek_times.loop_usec=Time.get_ticks_usec()-seek_stage
		seek_times.state_usec=state_usec
		seek_stage=Time.get_ticks_usec()
	if vertices.is_empty():
		if mesh.get_surface_count() > 0: mesh.clear_surfaces()
		if profile_seek:_record_seek_profile(seek_started,seek_times,0)
		return
	var arrays: Array = []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices; arrays[Mesh.ARRAY_TEX_UV] = uvs; arrays[Mesh.ARRAY_COLOR] = colors; arrays[Mesh.ARRAY_INDEX] = indices; arrays[Mesh.ARRAY_NORMAL] = normals
	_submit_particle_surface(arrays)
	if retain_screen_depth_surface:
		# The screen mask copies this surface once when its mirror sees the mesh.
		# Publish the latest submitted arrays to avoid a synchronous readback.
		mesh.set_meta(&"screen_mask_source_arrays", {0: arrays})
	if profile_seek:_record_seek_profile(seek_started,seek_times,Time.get_ticks_usec()-seek_stage)

func _finish_undrawn_mesh_birth() -> bool:
	# Setup has already emitted the original burst. A fresh mesh particle at
	# time zero has no integration or screen-clamp work before its visible seek.
	if int(source_renderer.get("m_RenderMode", 0)) != 4 or stop_time < 0.0 or not _uses_standard_sampling():
		return false
	for particle in particles:
		if float(particle.birth) != 0.0 or float(particle.sim_age) != 0.0 or not float(particle.life) > EPSILON or float(particle.kill_age) != INF:
			return false
	for template in subemitter_templates:
		var rate: float = template.rate
		if int(template.type) == 0 and rate > 0.0 and float(template.solver.start_delay) + 1.0 / rate <= EPSILON:
			return false
	# Each child still receives its original time-zero sample. No parent
	# event is due at zero for this burst, including within the source epsilon.
	for template in subemitter_templates:
		template.solver.seek(elapsed_seconds)
	live_count = particles.size()
	screen_size_clamped = 0
	collision_count = 0
	_finish_seek(0.0)
	return true

func _finish_seek(now: float) -> void:
	var can_emit := emission_playing and bool(raw.get("EmissionModule", {}).get("enabled", false)) and (not period_events.is_empty() or _constant_births_per_period > 0 or runtime_emission_rate>0.0) and now < stop_time and (bool(raw.get("looping", false)) or now <= start_delay + duration)
	active = live_count > 0 or can_emit
	for template in subemitter_templates: active = active or template.solver.active
	if _finite_hero_tail and not active and _firework == null and subemitter_ancestry.size() == 1 and _uses_standard_sampling() \
			and subemitter_templates.is_empty() and int(raw.get("looping", 0)) == 0 \
			and now > start_delay + duration and not bool(raw.get("CollisionModule", {}).get("enabled", false)):
		# These one-shot emitters have no new births after their authored
		# period. Preserve their history for rewinds without rebuilding the
		# empty render surface on every frame of the result screen.
		_settled_hero_tail = true
		for particle in particles:
			if float(particle.birth) + float(particle.life) > now:
				_settled_hero_tail = false
				break
	if is_instance_valid(mesh_instance):
		mesh_instance.visible = bool(source_renderer.get("m_Enabled", true)) and (not is_instance_valid(source_node) or source_node.is_visible_in_tree())

func _record_seek_profile(started:int,times:Dictionary,upload_usec:int)->void:
	var row:Dictionary=times.duplicate()
	if _firework != null and source_key in TrailRenderer.VICTORY_TRAILS:
		row.trail_draw_quads = _firework._draw_size(_firework.end - _firework.first)
		row.trail_capacity = _firework.capacity
		row.trail_upload_bytes = _firework.rows_uploaded * _firework.atlas_width * 16
		row.trail_full_upload_bytes = _firework.atlas_rows * _firework.atlas_width * 16 if _firework.rows_uploaded > 0 else 0
	if _native_numeric_samples > 0: row.native_numeric_samples = _native_numeric_samples
	if _native_quads > 0: row.native_billboard_quads = _native_quads
	row.source_key=source_key;row.script=get_script().resource_path
	row.frame=Engine.get_process_frames();row.instance=get_instance_id()
	row.total_usec=Time.get_ticks_usec()-started;row.upload_usec=upload_usec
	row.worker_stages=_worker_profile.duplicate()
	row.particlecount=live_count;row.stored_particles=particles.size()
	row.clamp_count=screen_size_clamped;row.visible=is_instance_valid(mesh_instance) and mesh_instance.is_visible_in_tree()
	# Bounded chronological rows plus per-source aggregate and peak frame.
	if seek_rows.size()>=2000:seek_rows.pop_front()
	seek_rows.append(row)
	var key:String=str(row.script)+"|"+source_key
	if not seek_source_totals.has(key):
		if seek_source_totals.size()>=256:return
		seek_source_totals[key]={"calls":0,"total_usec":0,"max_usec":0,"peak":{}}
	var aggregate:Dictionary=seek_source_totals[key]
	aggregate.calls+=1;aggregate.total_usec+=int(row.total_usec)
	if int(row.total_usec)>int(aggregate.max_usec):
		aggregate.max_usec=row.total_usec;aggregate.peak=row.duplicate()

func _projected_particle_fraction(center: Vector3, x: Vector3, y: Vector3, camera: Camera3D) -> float:
	var viewport_size := camera.get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0: return 0.0
	var low := Vector2(INF, INF); var high := Vector2(-INF, -INF)
	for offset in [-x + y, x + y, x - y, -x - y]:
		var point := camera.unproject_position(center + offset)
		low = low.min(point); high = high.max(point)
	var extent := (high - low) / viewport_size
	return maxf(extent.x, extent.y)

func _screen_size_scale(center: Vector3, x: Vector3, y: Vector3, camera: Camera3D) -> float:
	# Unity Renderer module: min/max size are fractions of viewport size,
	# billboard modes only. Use actual projected quad bounds and viewport,
	# never alter the serialized size curves or simulation particle values.
	# The viewport-axis maximum is an explicit compatibility convention;
	# Unity's native size metric/rasterization has not been recovered.
	if camera == null or (not source_renderer.has("m_MinParticleSize") and not source_renderer.has("m_MaxParticleSize")): return 1.0
	if camera.is_position_behind(center): return 1.0
	var fraction := _projected_particle_fraction(center, x, y, camera)
	if fraction <= EPSILON: return 1.0
	var minimum := maxf(0.0, float(source_renderer.get("m_MinParticleSize", 0.0)))
	var maximum := maxf(minimum, float(source_renderer.get("m_MaxParticleSize", INF)))
	var target := clampf(fraction, minimum, maximum)
	if is_equal_approx(target, fraction): return 1.0
	var scl := target / fraction
	# Camera-facing quads have constant depth and are exactly linear. For
	# tilted billboards refine the same bound using the camera projection.
	if absf(camera.global_basis.z.dot(x)) + absf(camera.global_basis.z.dot(y)) > EPSILON:
		var low := 0.0; var high := maxf(1.0, scl * 2.0)
		for iteration in range(18):
			var middle := (low + high) * 0.5
			if _projected_particle_fraction(center, x * middle, y * middle, camera) > target: high = middle
			else: low = middle
		scl = (low + high) * 0.5
	return scl

func get_audit() -> Dictionary:
	return {"source_key": source_key, "original_count": emitted_count, "live_count": live_count, "elapsed": elapsed_seconds, "active": active, "runtime_emission_rate":runtime_emission_rate,"emission_enabled": raw.get("EmissionModule", {}).get("enabled", false), "stop_seconds": _from_sim_time(stop_time) if is_finite(stop_time) else -1.0, "start_delay": start_delay, "simulation_space": raw.get("moveWithTransform", 0), "scaling_mode": raw.get("scalingMode", 0), "shape_type": raw.get("ShapeModule", {}).get("type"), "shape_mesh_key": shape_mesh_key, "source_mesh_triangles": mesh_triangles.size(), "source_mesh_vertices": shape_mesh_vertices.size(), "renderer_mesh_key": renderer_mesh_key, "renderer_mesh_surfaces": source_render_mesh.get_surface_count() if source_render_mesh != null else 0, "render_mode": source_renderer.get("m_RenderMode"), "enabled_modules": enabled_modules.duplicate(), "source_fields_supported": unsupported.is_empty(), "original_modules": false, "compatibility_notes": compatibility_notes.duplicate(), "collision_planes": collision_planes.size(), "collision_count": collision_count, "null_collision_planes": null_collision_planes, "null_subemitters": null_subemitters, "playback_speed": playback_speed, "warmup_seconds": warmup_seconds, "subemitter_templates": subemitter_templates.size(), "subemitter_emitted": subemitter_emitted, "death_events": death_events, "screen_size_clamped": screen_size_clamped, "screen_size_metric": "max(projected quad width / viewport width, projected quad height / viewport height); Godot compatibility, not recovered Unity raster metric", "subemitter_audits": _subemitter_audits(), "scene_gravity_verified": source_gravity_verified, "unsupported": unsupported.duplicate(), "dropped_at_capacity": dropped_at_capacity, "source_destroyed": source_destroyed, "solver": "Godot compatibility: fixed 1/120 force/gravity/velocity/limit/rotation/plane-collision integration; source curves and module enable flags", "birth_transform_sampling": "source emitter transforms interpolated between seek calls; not native Unity frame scheduling", "renderer_compatibility": "source billboard/horizontal/stretch modes; Godot camera, triangle rasterization, and screen-size clamp are not Unity-native", "rng": "instance-local Godot PCG; not Unity RNG; never game.rng", "native_pixel_equivalence": false}


func _inherit_velocity(p: Dictionary, normalized: float) -> Vector3:
	var inherit: Dictionary = raw.get("InheritVelocityModule", {})
	if not bool(inherit.get("enabled", false)) or int(raw.get("moveWithTransform", 0)) != 1: return Vector3.ZERO
	if int(inherit.get("m_Mode", 0)) != 0: return Vector3.ZERO
	var amount := Curves.minmax(inherit.get("m_Curve", {}), normalized, p.inherit_mix)
	return p.motion_basis.inverse() * p.inherited_velocity * amount

static func _force_step_mix(seed_mix: Vector3, step_index: int) -> Vector3:
	# A stateless per-particle/per-step compatibility sampler. Never consume
	# emission RNG or global/game RNG, so seek granularity and rewind cannot
	# change future births or the reconstructed fixed-step force history.
	var result := Vector3.ZERO
	for axis in range(3):
		var value := (int(seed_mix[axis] * 2147483647.0) + maxi(0, step_index) * 104729 + (axis + 1) * 15485863) & 0x7fffffff
		value = ((value ^ (value >> 16)) * 1103515245 + 12345) & 0x7fffffff
		value = ((value ^ (value >> 13)) * 1103515245 + 12345) & 0x7fffffff
		result[axis] = float(value) / 2147483648.0
	return result

func _acceleration(p: Dictionary, normalized: float, step_index: int = 0) -> Vector3:
	var result := Vector3.ZERO
	var force: Dictionary = raw.get("ForceModule", {})
	if bool(force.get("enabled", false)):
		var mix: Vector3 = _force_step_mix(p.force_mix, step_index) if bool(force.get("randomizePerFrame", false)) else p.force_mix
		result = Vector3(Curves.minmax(force.get("x", {}), normalized, mix.x), Curves.minmax(force.get("y", {}), normalized, mix.y), Curves.minmax(force.get("z", {}), normalized, mix.z))
		if bool(force.get("inWorldSpace", false)): result = p.motion_basis.inverse() * (compatibility_basis * result)
	var gravity := Curves.minmax(raw.get("InitialModule", {}).get("gravityModifier", {}), normalized, p.gravity_mix)
	if absf(gravity) > EPSILON: result += p.motion_basis.inverse() * (compatibility_basis * source_gravity * gravity)
	return result

func _source_node_by_key(parent: Node, key: String) -> Node3D:
	if parent is Node3D and str(parent.get_meta("source_key", "")) == key: return parent
	for child in parent.get_children():
		var found := _source_node_by_key(child, key)
		if found != null: return found
	return null

func _source_node_for_setup(spec: Dictionary, parent: Node3D, key: String) -> Node3D:
	var indexed: Node3D = spec.get("source_scope_nodes", {}).get(key)
	if is_instance_valid(indexed) and (indexed == parent or parent.is_ancestor_of(indexed)):
		return indexed
	return _source_node_by_key(parent, key)

func _load_collision_planes(spec: Dictionary, assets, parent_root: Node3D) -> void:
	var collision: Dictionary = raw.get("CollisionModule", {})
	if not bool(collision.get("enabled", false)) or int(collision.get("type", 0)) != 0: return
	for index in range(collision.get("m_Planes", []).size()):
		var ref: Dictionary = collision.m_Planes[index]
		if int(ref.get("m_PathID", 0)) == 0:
			null_collision_planes += 1
			continue
		var key: String = spec.system.get("refs", {}).get(".CollisionModule.m_Planes[%d]" % index, "")
		var xform: Dictionary = assets.objects.get(key, {})
		var go: String = xform.get("refs", {}).get(".m_GameObject", "")
		var plane_node := _source_node_for_setup(spec, parent_root, go)
		if plane_node == null: _unsupported("missing collision plane transform " + key)
		else: collision_planes.append(plane_node)
	if not collision_planes.is_empty(): compatibility_notes.append("source plane transforms and collision curves; native contact/radius solver replaced by deterministic sphere-plane projection")

func _resolve_collisions(p: Dictionary, previous: Dictionary, next: Dictionary, normalized: float) -> Dictionary:
	if collision_planes.is_empty(): return next
	var collision: Dictionary = raw.get("CollisionModule", {})
	var world_space := int(raw.get("moveWithTransform", 0)) == 1
	var frame := _emitter_transform()
	var motion: Basis = p.motion_basis if world_space else _motion_basis(frame, _emitter_scale())
	var origin: Vector3 = p.start if world_space else frame * p.shape_point
	var old_center: Vector3 = origin + motion * previous.position
	var center: Vector3 = origin + motion * next.position
	var velocity: Vector3 = motion * next.velocity
	var size: float = p.size
	if bool(raw.get("SizeModule", {}).get("enabled", false)): size *= Curves.minmax(raw.SizeModule.curve, normalized, p.size_mix)
	var radius := absf(size) * 0.5 * maxf(motion.x.length(), maxf(motion.y.length(), motion.z.length())) * float(collision.get("radiusScale", 1.0))
	for plane_node in collision_planes:
		if not is_instance_valid(plane_node): continue
		var normal: Vector3 = plane_node.global_basis.y.normalized()
		var signed_distance: float = normal.dot(center - plane_node.global_position)
		if signed_distance >= radius or normal.dot(velocity) >= 0.0: continue
		var old_distance: float = normal.dot(old_center - plane_node.global_position)
		if old_distance < -radius and not bool(collision.get("interiorCollisions", true)): continue
		center += normal * (radius - signed_distance)
		var dampen := clampf(Curves.minmax(collision.get("m_Dampen", {}), normalized, p.limit_mix), 0.0, 1.0)
		var bounce := Curves.minmax(collision.get("m_Bounce", {}), normalized, p.limit_mix)
		var normal_velocity := normal * velocity.dot(normal)
		velocity = (velocity - normal_velocity) * (1.0 - dampen) - normal_velocity * bounce
		var loss := clampf(Curves.minmax(collision.get("m_EnergyLossOnCollision", {}), normalized, p.limit_mix), 0.0, 1.0)
		next.collision_loss += loss
		next.kill_age = minf(next.kill_age, float(p.life) * maxf(0.0, 1.0 - float(next.collision_loss)))
		var speed := velocity.length()
		if speed < float(collision.get("minKillSpeed", 0.0)) or speed > float(collision.get("maxKillSpeed", INF)): next.kill_age = float(next.age)
		next.collision_hits += 1
	next.position = motion.inverse() * (center - origin)
	var velocity_delta: Vector3 = motion.inverse() * velocity - next.velocity
	next.velocity += velocity_delta
	next.render_velocity = next.get("render_velocity", next.velocity) + velocity_delta
	return next


func emit_count(count: int, at_seconds: float = -1.0) -> int:
	if source_destroyed or not is_instance_valid(source_node): return 0
	var at := elapsed_seconds if at_seconds < 0.0 else maxf(0.0, at_seconds)
	seek(at)
	var birth := _to_sim_time(at)
	var living := 0
	for candidate_index in _particle_candidates(birth):
		var p: Dictionary = particles[candidate_index]
		if float(p.birth) <= birth and float(p.birth) + minf(float(p.life), float(p.get("kill_age", INF))) > birth: living += 1
	var available := maxi(0, int(raw.get("InitialModule", {}).get("maxNumParticles", 1000)) - living)
	var requested := maxi(0, count)
	dropped_at_capacity += maxi(0, requested - available)
	var before := emitted_count
	for i in range(mini(requested, available)):
		var prior := particles.size()
		_spawn_particle(birth, _emitter_transform(), _emitter_scale())
		if particles.size() > prior: particles[-1].manual_emit = true
	seek(at)
	return emitted_count - before


func _load_renderer_mesh(spec: Dictionary, assets) -> void:
	if int(source_renderer.get("m_RenderMode", 0)) != 4: return
	renderer_mesh_key = str(spec.renderer.get("refs", {}).get(".m_Mesh", ""))
	source_render_mesh = assets.geometry(renderer_mesh_key)
	if source_render_mesh == null: _unsupported("missing original renderer mesh " + renderer_mesh_key)
	if bool(raw.get("UVModule", {}).get("enabled", false)): _unsupported("mesh renderer with UV animation")

func _invalidate_renderer_surface_cache()->void:
	_cached_renderer_surfaces.clear()
	_cached_renderer_surfaces_valid=false
	_cached_mesh_particle_layout = null

func _release_renderer_surface_cache()->void:
	if _cached_renderer_mesh!=null and _cached_renderer_mesh.changed.is_connected(_invalidate_renderer_surface_cache):
		_cached_renderer_mesh.changed.disconnect(_invalidate_renderer_surface_cache)
	_cached_renderer_mesh=null
	_invalidate_renderer_surface_cache()

func _prepare_renderer_surface_cache()->void:
	if _cached_renderer_mesh!=source_render_mesh:
		_release_renderer_surface_cache()
		_cached_renderer_mesh=source_render_mesh
		if _cached_renderer_mesh!=null:
			_cached_renderer_mesh.changed.connect(_invalidate_renderer_surface_cache)
	if _cached_renderer_mesh==null:return
	if _cached_renderer_surfaces_valid and _cached_renderer_surfaces.size()==source_render_mesh.get_surface_count():return
	_invalidate_renderer_surface_cache()
	for surface in range(source_render_mesh.get_surface_count()):
		_cached_renderer_surfaces.append(source_render_mesh.surface_get_arrays(surface))
	_cached_renderer_surfaces_valid=true

func _mesh_particle_geometry(frame: Transform3D, particle_color: Color, first_vertex: int) -> Dictionary:
	var layout := _renderer_mesh_particle_layout()
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	layout.append_vertices(frame, particle_color, vertices, normals, colors)
	for index in layout.source_indices: indices.append(first_vertex + index)
	return {"vertices":vertices,"normals":normals,"uvs":layout.uvs,"colors":colors,"indices":indices}

func _renderer_mesh_particle_layout() -> MeshParticleLayout:
	if mesh_surface_cache_enabled and source_render_mesh != null and source_render_mesh.get_meta(&"immutable_source_mesh", false):
		if _cached_renderer_mesh != null: _release_renderer_surface_cache()
		return prepare_mesh_particle_layout(source_render_mesh)
	var surfaces := _renderer_source_surfaces()
	if mesh_surface_cache_enabled and _cached_mesh_particle_layout != null: return _cached_mesh_particle_layout
	var layout := MeshParticleLayout.new()
	layout.setup(surfaces)
	if mesh_surface_cache_enabled: _cached_mesh_particle_layout = layout
	return layout

static func prepare_mesh_particle_layout(source: ArrayMesh) -> MeshParticleLayout:
	if source == null: return null
	var shared := bool(source.get_meta(&"immutable_source_mesh", false))
	var layout: MeshParticleLayout = source.get_meta(SHARED_MESH_PARTICLE_LAYOUT, null) if source.has_meta(SHARED_MESH_PARTICLE_LAYOUT) and shared else null
	if layout != null and layout.valid: return layout
	var surfaces: Array = []
	for i in source.get_surface_count(): surfaces.append(source.surface_get_arrays(i))
	layout = MeshParticleLayout.new()
	layout.setup(surfaces)
	if shared:
		source.set_meta(SHARED_MESH_PARTICLE_LAYOUT, layout)
		source.changed.connect(layout.invalidate, CONNECT_ONE_SHOT)
	return layout

func _renderer_source_surfaces() -> Array:
	# Geometry edits must emit Resource.changed, as normal ArrayMesh rebuilds do.
	if mesh_surface_cache_enabled:
		_prepare_renderer_surface_cache()
		return _cached_renderer_surfaces
	if _cached_renderer_mesh!=null:_release_renderer_surface_cache()
	var surfaces: Array = []
	if source_render_mesh!=null:
		for surface in source_render_mesh.get_surface_count():
			surfaces.append(source_render_mesh.surface_get_arrays(surface))
	return surfaces

func _spatial_velocity(p: Dictionary, displacement: Vector3, normalized: float) -> Vector3:
	var module: Dictionary = raw.get("VelocityModule", {})
	if not bool(module.get("enabled", false)): return Vector3.ZERO
	if _constant_zero_spatial: return Vector3.ZERO
	var omega := Vector3(Curves.minmax(module.get("orbitalX", {}), normalized, p.velocity_mix.x), Curves.minmax(module.get("orbitalY", {}), normalized, p.velocity_mix.y), Curves.minmax(module.get("orbitalZ", {}), normalized, p.velocity_mix.z))
	var offset := Vector3(Curves.minmax(module.get("orbitalOffsetX", {}), normalized, p.velocity_mix.x), Curves.minmax(module.get("orbitalOffsetY", {}), normalized, p.velocity_mix.y), Curves.minmax(module.get("orbitalOffsetZ", {}), normalized, p.velocity_mix.z))
	var radial := Curves.minmax(module.get("radial", {}), normalized, p.velocity_mix.x)
	if omega.is_zero_approx() and absf(radial) < EPSILON: return Vector3.ZERO
	var relative: Vector3 = p.shape_point + displacement - offset
	if bool(module.get("inWorldSpace", false)):
		var to_source: Basis = compatibility_basis.inverse() * p.motion_basis
		var source_relative: Vector3 = to_source * (p.shape_point + displacement) - offset
		return to_source.inverse() * (omega.cross(source_relative) + source_relative.normalized() * radial)
	return omega.cross(relative) + relative.normalized() * radial

func _from_sim_time(seconds: float) -> float:
	for index in range(speed_segments.size() - 1, -1, -1):
		var segment: Dictionary = speed_segments[index]
		if seconds >= float(segment.sim) and float(segment.speed) > 0.0: return float(segment.at) + (seconds - float(segment.sim)) / float(segment.speed)
	return 0.0

func _new_subemitter(_spec: Dictionary, _event_type: int) -> Node3D:
	return get_script().new()

func _load_subemitters(spec: Dictionary, preparing := false) -> void:
	var module: Dictionary = raw.get("SubModule", {})
	if not bool(module.get("enabled", false)): return
	for index in range(module.get("subEmitters", []).size()):
		var item: Dictionary = module.subEmitters[index]
		if int(item.get("emitter", {}).get("m_PathID", 0)) == 0: continue
		if int(item.get("type", 0)) not in [0, 2] or int(item.get("properties", 0)) != 0: continue
		var event_type := int(item.get("type", 0))
		var key: String = spec.system.get("refs", {}).get(".SubModule.subEmitters[%d].emitter" % index, "")
		if subemitter_ancestry.has(key): _unsupported("cyclic SubModule reference " + key); continue
		var system: Dictionary = source_assets.objects.get(key, {})
		if system.get("type", "") != "ParticleSystem": _unsupported("missing SubModule ParticleSystem " + key); continue
		var go: String = system.get("refs", {}).get(".m_GameObject", "")
		var node := _source_node_for_setup(spec, source_scope_root, go)
		if node == null: _unsupported("missing SubModule source node " + go); continue
		var emission: Dictionary = system.data.get("EmissionModule", {})
		if event_type == 0 and (int(emission.get("rateOverTime", {}).get("minMaxState", 0)) != 0 or not emission.get("m_Bursts", []).is_empty()):
			_unsupported("SubModule Birth nonconstant rate or burst " + key); continue
		if event_type == 2:
			# Source A/B/C (including B's second Death stage) have exactly one
			# immediate burst. Do not pretend delayed/repeating bursts are solved.
			var bursts: Array = emission.get("m_Bursts", [])
			if bursts.size() > 1 or (not bursts.is_empty() and (float(bursts[0].get("time", 0.0)) != 0.0 or int(bursts[0].get("cycleCount", 1)) != 1)) or _curve_nonzero(system.data.get("startDelay", {})):
				_unsupported("SubModule Death non-immediate/single burst " + key); continue
		var sub_spec: Dictionary = {"system": system, "renderer": source_assets.component(go, "ParticleSystemRenderer"), "node": node, "autoplay": false, "compatibility_basis": compatibility_basis, "source_scope_root": source_scope_root, "subemitter_ancestry": subemitter_ancestry}
		if spec.has("source_scope_nodes"):
			sub_spec.source_scope_nodes = spec.source_scope_nodes
		if spec.has("gpu_death_dust"):
			sub_spec.gpu_death_dust = spec.gpu_death_dust
		if _firework_events:
			sub_spec.firework_events = true
		var solver = _new_subemitter(sub_spec, event_type)
		var seed_offset := 104729 * (index + 1)
		if preparing:
			add_child(solver)
			solver.prepare_resources(sub_spec, source_assets, self)
		else:
			solver.setup(sub_spec, source_assets, self, instance_seed + seed_offset)
		var rate := maxf(0.0, Curves.minmax(emission.get("rateOverTime", {}), 0.0)) if bool(emission.get("enabled", false)) else 0.0
		var template := {"solver": solver, "source_key": key, "rate": rate, "probability": float(item.get("emitProbability", 1.0)), "type": event_type}
		if preparing:
			template.prepared_spec = sub_spec
			template.seed_offset = seed_offset
		subemitter_templates.append(template)
		if event_type == 0:
			compatibility_notes.append("Birth subemitter " + key + " follows parent particle lifetime at original constant rate; exact native frame/RNG schedule is not recovered")
		else:
			compatibility_notes.append("Death subemitter " + key + " triggers its source immediate burst once at parent expiry; properties=None; original loop flag does not autonomously replay event bursts; native frame/RNG schedule is not recovered")

func _update_subemitters(now: float) -> void:
	if subemitter_templates.is_empty(): return
	var events: Array = []
	var collision_enabled := bool(raw.get("CollisionModule", {}).get("enabled", false))
	var base_events: bool = _uses_standard_sampling()
	var can_reuse_expiry := base_events and not collision_enabled and collision_planes.is_empty()
	var track_firework_deadline := _firework_events and can_reuse_expiry
	if track_firework_deadline and is_same(_event_source, particles) and particles.size() == _event_seen \
			and now >= _event_time and now + 2.0 * EPSILON < _next_firework_event:
		# No birth, expiry or callback can change this parent's event cursors.
		# Children still sample their existing particles at the current pose.
		_event_time = now
		for template in subemitter_templates:template.solver.seek(elapsed_seconds)
		return
	if track_firework_deadline:_next_firework_event = INF
	var use_collision_snapshot := base_events and collision_enabled and not collision_planes.is_empty() and not particles.is_empty()
	var reuse_collision: bool = reuse_death_collision_samples and use_collision_snapshot and native_numeric_mode == NativeNumericMode.DISABLED \
		and get_script().resource_path == "res://scripts/native_death_particles.gd" \
		and int(source_renderer.get("m_RenderMode", 0)) == 4 and particles.size() < 16 \
		and subemitter_templates.size() == 1 and int(subemitter_templates[0].type) == 2
	var kernel: RefCounted = null
	var kernel_checked := use_collision_snapshot
	var world_space := int(raw.get("moveWithTransform", 0)) == 1
	var frame := Transform3D.IDENTITY
	var motion := Basis.IDENTITY
	var planes: Array = []
	var native_expiry: Array = []
	var native_cursor := 0
	if use_collision_snapshot:
		# Animated planes and emitter transforms can change between samples.
		# A single sample uses the same inputs for expiry and event positions.
		frame = _emitter_transform()
		motion = _motion_basis(frame, _emitter_scale())
		planes = _collision_plane_samples()
		if native_numeric_mode != NativeNumericMode.DISABLED and get_script().resource_path == "res://scripts/native_death_particles.gd" and now >= STEP:
			_native_expiry_indices.clear()
			for index in particles.size():
				var particle: Dictionary = particles[index]
				var age := now - float(particle.birth)
				if age >= 0.0 and age <= float(particle.life):
					_native_expiry_indices.append(index)
			native_expiry = _advance_native_numeric(_native_expiry_indices, now, frame, motion, planes, false)
	# Collisionless parents cannot acquire new events after their lifetime.
	# Keep expired records for diagnostics and rewinds without revisiting
	# all earlier fireworks on every frame of a long result screen.
	var indexed := can_reuse_expiry and (gpu_fireworks or _firework_events)
	var next_indices: Array[int] = []
	if indexed:
		if not is_same(_event_source,particles) or particles.size() < _event_seen or now < _event_time:
			_event_indices = []
			_event_seen = 0
			_event_source = particles
		for i in range(_event_seen,particles.size()): _event_indices.append(i)
		_event_seen = particles.size()
		_event_time = now
	for slot in (_event_indices.size() if indexed else particles.size()):
		var particle_index := _event_indices[slot] if indexed else slot
		var parent: Dictionary = particles[particle_index]
		var birth: float = parent.birth
		var until := minf(now - birth, float(parent.life))
		if indexed and until < float(parent.life): next_indices.append(particle_index)
		if track_firework_deadline and until < float(parent.life):
			_next_firework_event = minf(_next_firework_event, birth if until < 0.0 else birth + float(parent.life))
		if until < 0.0: continue
		# Resolve parent collisions before deciding which lifetime events exist.
		# A live collisionless parent cannot expire early. Do not integrate it
		# to the frame end before its Birth events: that forces _position() to
		# rewind and replay its entire history for an earlier event. Rendering
		# below advances it to now once after the ordered event positions.
		var kill_age: float = parent.get("kill_age", INF)
		var final_state: Variant
		# With no collisions, a fractional expiry sample cannot alter the saved
		# full-step state or the lifetime. Evaluate it only for an actual event.
		var expiry_needs_steps := until >= float(parent.life) and (not can_reuse_expiry or float(parent.sim_age) + STEP <= until + EPSILON or until + EPSILON < float(parent.sim_age))
		if native_cursor < native_expiry.size() and _native_expiry_indices[native_cursor] == particle_index:
			kill_age = native_expiry[native_cursor].get("kill_age", INF)
			native_cursor += 1
		elif collision_enabled or expiry_needs_steps:
			if use_collision_snapshot and kernel == null:
				if reuse_collision and raw.is_read_only():
					if _death_collision_kernel == null:
						_death_collision_kernel = _new_worker_kernel(CollisionKernel, false)
					kernel = _death_collision_kernel
				else:
					kernel = _new_worker_kernel(CollisionKernel, false)
				kernel.snapshot_collision_frame(frame, motion, planes)
			if can_reuse_expiry and not kernel_checked:
				kernel_checked = true
				if _can_sample_hoist(true, true):
					kernel = _new_worker_kernel(CollisionKernel, true)
			final_state = _particle_state(parent, until) if kernel == null else kernel._particle_state(parent, until)
			kill_age = final_state.get("kill_age", INF)
			# A live fragment with no pending birth event can draw the same
			# time sample used to resolve collisions and expiration.
			if reuse_collision and until == now - float(parent.birth) and until < minf(float(parent.life), kill_age):
				_death_draw_states[particle_index] = final_state
		until = minf(until, kill_age)
		for index in range(subemitter_templates.size()):
			var template: Dictionary = subemitter_templates[index]
			if int(template.type) == 2:
				var death_age := minf(float(parent.life), kill_age)
				if int(parent.sub_cursors[index]) == 1 and now + EPSILON >= float(parent.birth) + death_age:
					parent.sub_cursors[index] = 0 # Consume once, including probability rejection.
					var probability := clampf(float(template.probability), 0.0, 1.0)
					if probability > 0.0 and death_rng.randf() < probability:
						var event := {"at": float(parent.birth) + death_age, "age": death_age, "parent": parent, "template": template}
						if reuse_collision and final_state != null and death_age == minf(now - float(parent.birth), float(parent.life)):
							event["sample"] = final_state
						events.append(event)
				continue
			if not bool(parent.sub_probabilities[index]) or float(template.rate) <= 0.0: continue
			var delay: float = template.solver.start_delay
			var rate: float = template.rate
			var age := delay + float(parent.sub_cursors[index]) / rate
			while age <= until + EPSILON:
				events.append({"at": birth + age, "age": age, "parent": parent, "template": template})
				parent.sub_cursors[index] += 1
				age = delay + float(parent.sub_cursors[index]) / rate
			if track_firework_deadline and age <= float(parent.life) + EPSILON:
				_next_firework_event = minf(_next_firework_event, birth + age)
	if indexed: _event_indices = next_indices
	events.sort_custom(func(a, b): return float(a.at) < float(b.at))
	if use_collision_snapshot and kernel == null and not events.is_empty():
		kernel = _new_worker_kernel(CollisionKernel, false)
		kernel.snapshot_collision_frame(frame, motion, planes)
	if can_reuse_expiry and not events.is_empty():
		if not kernel_checked and _can_sample_hoist(true, true):
			if _firework_events:
				if _firework_event_kernel == null:
					_firework_event_kernel = _new_worker_kernel(CollisionKernel, true)
				kernel = _firework_event_kernel
			else:
				kernel = _new_worker_kernel(CollisionKernel, true)
		if not world_space:
			frame = _emitter_transform()
			motion = _motion_basis(frame, _emitter_scale())
	# Scoped to this synchronous event loop. Child seek/state updates happen only afterwards.
	var birth_batches := {}
	for event in events:
		var parent: Dictionary = event.parent
		var age: float = event.age
		var pos: Vector3
		if can_reuse_expiry or use_collision_snapshot:
			var state: Dictionary
			if event.has("sample"):
				state = event.sample
			else:
				state = _particle_state(parent, age) if kernel == null else kernel._particle_state(parent, age)
			if world_space:
				pos = parent.start + parent.motion_basis * state.position
			else:
				pos = frame * parent.shape_point + motion * state.position
		else:
			pos = _position(parent, age)
		var wall := _from_sim_time(float(event.at))
		if int(event.template.type) == 2:
			death_events += 1
			subemitter_emitted += int(event.template.solver.emit_death_from_parent(pos, wall))
		else:
			var child = event.template.solver
			if base_events and child._uses_standard_sampling():
				var child_id: int = child.get_instance_id()
				if not birth_batches.has(child_id):
					birth_batches[child_id] = {}
				subemitter_emitted += int(child._emit_from_parent_batch(pos, wall, birth_batches[child_id]))
			else:
				subemitter_emitted += int(child.emit_from_parent(pos, wall))
	for template in subemitter_templates: template.solver.seek(elapsed_seconds)

func emit_death_from_parent(pos: Vector3, wall_seconds: float) -> int:
	# Event-only subemitters never Play(): the serialized loop flag must not
	# create autonomous bursts. Child curves, shape, capacity and recursively
	# configured subemitters still run in their own solver/source scope.
	if source_destroyed or not is_instance_valid(source_node): return 0
	var emission: Dictionary = raw.get("EmissionModule", {})
	if not bool(emission.get("enabled", false)): return 0
	var count := 0
	for burst in emission.get("m_Bursts", []):
		var probability := clampf(float(burst.get("probability", 1.0)), 0.0, 1.0)
		if probability <= 0.0 or death_rng.randf() >= probability: continue
		var requested := maxi(0, int(Curves.minmax(burst.get("countCurve", {}), 0.0, death_rng.randf())))
		count += emit_from_parent(pos, wall_seconds, requested)
	return count

func emit_from_parent(pos: Vector3, wall_seconds: float, count: int = 1) -> int:
	if source_destroyed or not is_instance_valid(source_node): return 0
	var at := _to_sim_time(wall_seconds)
	if (_firework != null or _indexes_firework_capacity()) and count > 0 and is_finite(at):
		var batch := {}
		var emitted := 0
		for index in count:
			var before := dropped_at_capacity
			emitted += _emit_from_parent_batch(pos,wall_seconds,batch)
			if dropped_at_capacity > before:
				dropped_at_capacity += count-index-1
				break
		return emitted
	var living := 0
	for p in particles:
		if float(p.birth) <= at and float(p.birth) + minf(float(p.life), float(p.get("kill_age", INF))) > at: living += 1
	var maximum := int(raw.get("InitialModule", {}).get("maxNumParticles", 1000))
	var source_frame := _emitter_transform()
	var emission_frame := source_frame
	emission_frame.origin = pos
	var emitted := 0
	# A burst is synchronous: count existing live particles once, then update
	# the count only after successful spawns. This retains capacity, zero-life
	# attempts and every RNG draw in the original per-particle order.
	for index in range(maxi(0, count)):
		if living >= maximum:
			dropped_at_capacity += count - index
			break
		var before := particles.size()
		_spawn_particle(at, emission_frame, _emitter_scale())
		if particles.size() == before: continue
		var p: Dictionary = particles[-1]
		p.manual_emit = true
		if int(raw.get("moveWithTransform", 0)) != 1: p.shape_point = source_frame.affine_inverse() * p.start
		living += 1
		emitted += 1
	return emitted

func _indexes_firework_capacity() -> bool:
	return _firework_events and _uses_standard_sampling() and collision_planes.is_empty() and not bool(raw.get("CollisionModule", {}).get("enabled", false))

# The parent processes a single serialized Birth event per call. The base
# solvers capture the child pose and capacity only within this event loop.
func _emit_from_parent_batch(pos: Vector3, wall_seconds: float, batch: Dictionary) -> int:
	if source_destroyed or not is_instance_valid(source_node):
		return 0
	var at := _to_sim_time(wall_seconds)
	if not is_finite(at):
		return emit_from_parent(pos, wall_seconds)
	if not batch.has("maximum"):
		batch.maximum = int(raw.get("InitialModule", {}).get("maxNumParticles", 1000))
	var maximum: int = batch.maximum
	# Stored particles bound the live count regardless of seek order. Trace
	# lifetime intervals only after the emitter could have reached capacity.
	var check_capacity := particles.size() >= maximum
	# These collisionless leaves retain immutable lifetimes across parent frames.
	var capacity_state := batch
	if _firework != null:
		capacity_state = _firework.capacity_history
	elif _indexes_firework_capacity():
		capacity_state = _firework_capacity
	var living := 0
	if check_capacity:
		living = CapacityBatch.count(capacity_state, particles, at)
		capacity_state.at = at
		capacity_state.source = particles
		capacity_state.seen = particles.size()
		if living >= maximum:
			dropped_at_capacity += 1
			return 0
	if not batch.has("frame"):
		var source_frame := _emitter_transform()
		var source_scale := _emitter_scale()
		batch.frame = source_frame
		batch.scale = source_scale
		batch.motion = _motion_basis(source_frame, source_scale)
		batch.initial = raw.InitialModule
		_snapshot_birth_shape(batch)
		batch.local_space = int(raw.get("moveWithTransform", 0)) != 1
	var emission_frame: Transform3D = batch.frame
	emission_frame.origin = pos
	var before := particles.size()
	_spawn_particle(at, emission_frame, batch.scale, batch)
	if particles.size() == before:
		return 0
	var particle: Dictionary = particles[-1]
	particle.manual_emit = true
	if batch.local_space:
		if not batch.has("inverse"):
			var source_frame: Transform3D = batch.frame
			batch.inverse = source_frame.affine_inverse()
		particle.shape_point = batch.inverse * particle.start
	if check_capacity:
		var expiry := float(particle.birth) + minf(float(particle.life), float(particle.get("kill_age", INF)))
		if float(particle.birth) <= at and expiry > at:
			capacity_state.living = living + 1
			CapacityBatch.add_expiry(capacity_state, expiry)
		capacity_state.seen = particles.size()
	return 1

func _subemitter_audits() -> Array:
	var result: Array = []
	for template in subemitter_templates: result.append(template.solver.get_audit())
	return result

func _prepare_parallel_billboards(now: float, frame: Transform3D, local_scale: Vector3, queued: bool, minimum_count: int = 0) -> ParallelBillboards:
	var mode := int(source_renderer.get("m_RenderMode", 0))
	if _skip_initial_geometry or mode not in [0, 1, 2]:
		return null
	var horizontal := mode == 2
	var stretched := mode == 1
	var world_space := int(raw.get("moveWithTransform", 0)) == 1
	var minimum := 256
	if horizontal:
		minimum = 65 if world_space else 128
	elif stretched:
		minimum = 65
	elif world_space:
		return null
	if _worker_indices.size() < (minimum_count if minimum_count>0 else minimum):
		return null
	if bool(raw.get("CollisionModule", {}).get("enabled", false)) or not collision_planes.is_empty():
		# Queued stretched emitters already integrate against captured planes.
		# A chunk containing a particle killed by collision stays incomplete,
		# so the entire surface falls back to the regular ordered draw.
		if not queued or not stretched:
			return null
	var uv_module: Dictionary = raw.get("UVModule", {})
	var flip_u: float = float(uv_module.get("flipU", 0.0))
	var flip_v: float = float(uv_module.get("flipV", 0.0))
	var animated_uv := bool(uv_module.get("enabled", false)) and int(uv_module.get("mode", 0)) == 0
	var particle_uvs := animated_uv or flip_u > 0.0 or flip_v > 0.0
	if not horizontal and particle_uvs:
		return null
	var frame_det := frame.basis.determinant()
	var compatibility_det := compatibility_basis.determinant()
	if not (is_finite(frame_det) and absf(frame_det) > EPSILON and is_finite(compatibility_det) and absf(compatibility_det) > EPSILON and local_scale.is_finite()):
		return null
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var bound := BillboardBounds.build(camera, source_renderer)
	if bound == null: return null
	var draw := ParallelBillboards.new()
	draw.time = now
	draw.frame = frame
	draw.world_space = world_space
	if not world_space: draw.motion = _motion_basis(frame, local_scale)
	draw.scale_x = draw.motion.x.length()
	draw.horizontal = horizontal
	draw.stretched = stretched
	if stretched:
		draw.rotate_stretched = not bool(source_renderer.get("m_RotateWithStretchDirection", true))
		draw.length_scale = float(source_renderer.get("m_LengthScale", 1.0))
		draw.velocity_scale = float(source_renderer.get("m_VelocityScale", 0.0))
	if horizontal:
		draw.scale_y = draw.motion.z.length()
		draw.right = compatibility_basis.x.normalized()
		draw.up = compatibility_basis.z.normalized()
	else:
		draw.scale_y = draw.motion.y.length()
		draw.right = capture_camera_right.normalized() if capture_camera_right.length_squared() > 0.0 else camera.global_basis.x.normalized()
		draw.up = capture_camera_up.normalized() if capture_camera_up.length_squared() > 0.0 else camera.global_basis.y.normalized()
	draw.normal = draw.right.cross(draw.up).normalized()
	draw.screen_bound = bound
	draw.particle_uvs = particle_uvs
	draw.speed_based_uvs = animated_uv and int(uv_module.get("timeMode", 0)) == 1
	draw.uv_module = uv_module
	if particle_uvs: draw.atlas_rows = ParallelBillboards.prepare_atlas_rows(uv_module)
	draw.flip_u = flip_u
	draw.flip_v = flip_v
	var size_module: Dictionary = raw.get("SizeModule", {})
	if bool(size_module.get("enabled", false)):
		draw.size_sampler = _draw_sampler(size_module.curve, CurveSampler)
	var color_module: Dictionary = raw.get("ColorModule", {})
	if bool(color_module.get("enabled", false)):
		draw.color_sampler = _draw_sampler(color_module.gradient, ColorSampler)
	return draw


# Manifest curves are recursively frozen. Mutable inputs can change between
# seeks and must be sampled again, including nested keys of read-only owners.
func _draw_sampler(data: Dictionary, sampler_script: GDScript) -> RefCounted:
	var cached: Dictionary = _draw_samplers.get(sampler_script, {})
	if not cached.is_empty() and is_same(cached.source, data):
		return cached.sampler
	var sampler: RefCounted = sampler_script.new()
	sampler.setup(data, Curves)
	if _is_frozen_curve(data):
		_draw_samplers[sampler_script] = {"source": data, "sampler": sampler}
	return sampler

static func _is_frozen_curve(value: Variant) -> bool:
	if value is Array:
		if not value.is_read_only(): return false
		for child in value:
			if not _is_frozen_curve(child): return false
	elif value is Dictionary:
		if not value.is_read_only(): return false
		for child in value.values():
			if not _is_frozen_curve(child): return false
	return true

func _new_worker_kernel(kernel_script: GDScript, allow_curve_limit_and_birth_velocity: bool) -> RefCounted:
	var kernel: RefCounted = kernel_script.new()
	kernel.raw = raw
	kernel.compatibility_basis = compatibility_basis
	kernel.source_gravity = source_gravity
	kernel.allow_curve_limit_and_birth_velocity = allow_curve_limit_and_birth_velocity
	kernel.prepare()
	return kernel

func _collision_plane_samples() -> Array:
	var planes: Array = []
	for plane in collision_planes:
		if is_instance_valid(plane):
			planes.append({"normal": plane.global_basis.y.normalized(), "position": plane.global_position})
	return planes

func _prepare_native_numeric(plane_count: int) -> void:
	if _native_numeric_plane_count != plane_count:
		_native_numeric_plane_count = plane_count
		_native_numeric_kernel = null
		if ClassDB.class_exists(&"TavernParticleKernel"):
			var kernel: RefCounted = ClassDB.instantiate(&"TavernParticleKernel")
			if kernel != null and kernel.has_method(&"advance_effect_states") and kernel.has_method(&"prepare_effect_simulation") and kernel.prepare_effect_simulation(raw, plane_count):
				_native_numeric_kernel = kernel

func _advance_native_numeric(indices: Array[int], now: float, frame: Transform3D, motion: Basis, planes: Array, constant_steps: bool) -> Array:
	if indices.is_empty() or not is_finite(now) or planes.size() != collision_planes.size():
		return []
	_prepare_native_numeric(planes.size())
	if _native_numeric_kernel == null:
		return []
	var states: Array = _native_numeric_kernel.advance_effect_states(particles, indices, now, compatibility_basis,
		source_gravity, frame, motion, planes, constant_steps)
	if states.size() != indices.size():
		return []
	if profile_seek:
		_native_numeric_samples += states.size()
	return states

func _try_native_draw_states(now: float, frame: Transform3D, local_scale: Vector3) -> bool:
	if now < STEP or _worker_indices.is_empty():
		return false
	var collision_mesh: bool = not collision_planes.is_empty() and get_script().resource_path == "res://scripts/native_death_particles.gd"
	var combat: bool = native_numeric_mode == NativeNumericMode.DEATH_AND_COMBAT and _uses_standard_sampling()
	if not collision_mesh and not combat:
		return false
	var constant_steps := collision_planes.is_empty() and _can_constant_step()
	var motion := Basis.IDENTITY if collision_planes.is_empty() else _motion_basis(frame, local_scale)
	var states := _advance_native_numeric(_worker_indices, now, frame, motion, _collision_plane_samples(), constant_steps)
	if states.is_empty():
		return false
	_worker_states.assign(states)
	return true

func _prepare_native_billboards() -> void:
	if not _checked_billboards:
		_checked_billboards = true
		var packer := NativeBillboards.new()
		if packer.setup(raw,source_renderer): _native_billboards = packer

func _try_native_billboards(now: float, frame: Transform3D, local_scale: Vector3) -> bool:
	if not native_billboards or _worker_indices.is_empty() or _skip_initial_geometry or retain_screen_depth_surface: return false
	_prepare_native_billboards()
	if _native_billboards == null: return false
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null: return false
	if _worker_states.is_empty() and not _try_native_draw_states(now,frame,local_scale): return false
	_parallel_surface = _native_billboards.pack(self,_worker_indices,_worker_states,now,frame,_motion_basis(frame,local_scale),camera)
	if not _parallel_surface.is_empty(): _native_quads = _worker_indices.size()
	# A near-plane or screen-size fallback still uses the exact computed states.
	return true

func _prepare_worker_states(now: float, frame: Transform3D, local_scale: Vector3, pending: QueuedSeek = null) -> void:
	_native_quads = 0
	var worker_started := Time.get_ticks_usec() if profile_seek else 0
	if profile_seek:
		_worker_profile = {"prepare_usec":0, "build_usec":0, "enqueue_usec":0, "wait_usec":0, "collect_usec":0, "jobs":0}
	_worker_states.clear()
	_worker_indices.clear()
	_parallel_surface = []
	_parallel_collision_hits = 0
	_parallel_screen_clamps = 0
	_worker_filtered = _can_snapshot_draw()
	if not _worker_filtered: return

	_particle_candidates(now, true)
	# Coin Noise supplies its own motion states, but its live billboards can
	# share the indexed buffers and conservative screen-size test.
	if not _uses_standard_sampling(): return
	if _hero_birth_draw_pending:
		_hero_birth_draw_pending = false
		if now == 0.0 and not _worker_indices.is_empty():
			# At the play key all live particles are newborns. Birth already
			# initialized their numerical state and no integration is due.
			for index in _worker_indices:
				var p: Dictionary = particles[index]
				_worker_states.append({"age":p.sim_age, "position":p.displacement, "rotation":p.sim_rotation,
					"velocity":p.sim_velocity, "render_velocity":p.sim_render_velocity,
					"kill_age":p.kill_age, "collision_hits":p.collision_hits, "collision_loss":p.collision_loss})
			if native_numeric_mode == NativeNumericMode.DEATH_AND_COMBAT:
				_try_native_billboards(now, frame, local_scale)
			if profile_seek: _worker_profile.prepare_usec = Time.get_ticks_usec() - worker_started
			return
	if native_numeric_mode == NativeNumericMode.DEATH_AND_COMBAT and _try_native_billboards(now,frame,local_scale):
		return
	var draw: ParallelBillboards
	if _worker_indices.size() >= 16:
		draw = _prepare_parallel_billboards(now, frame, local_scale, pending != null)
	if native_numeric_mode != NativeNumericMode.DISABLED and draw == null and _try_native_draw_states(now, frame, local_scale):
		if profile_seek: _worker_profile.prepare_usec = Time.get_ticks_usec() - worker_started
		return
	# Medium emitters can reuse one prepared solver on the calling thread.
	# Collision meshes often reach this range with substantial per-step work.
	if _worker_indices.size() < 16:
		if profile_seek: _worker_profile.prepare_usec = Time.get_ticks_usec() - worker_started
		return

	var use_collision_kernel := not (_can_constant_step() or _can_random_force_step())
	var allow_curve_limit_and_birth_velocity := use_collision_kernel and _can_sample_hoist(true, true)
	var force: Dictionary = raw.get("ForceModule", {})
	var kernel_script := WorkerKernel
	if use_collision_kernel:
		kernel_script = CollisionKernel
	elif bool(force.get("enabled", false)) and bool(force.get("randomizePerFrame", false)):
		kernel_script = ForceKernel

	# Read scene transforms on the main thread, before submitting any tasks.
	var emitter_frame := Transform3D.IDENTITY
	var emitter_motion := Basis.IDENTITY
	var plane_samples: Array = []
	var has_collision_planes := use_collision_kernel and not collision_planes.is_empty()
	if has_collision_planes:
		emitter_frame = _emitter_transform()
		emitter_motion = _motion_basis(emitter_frame, _emitter_scale())
		plane_samples = _collision_plane_samples()

	_worker_states.resize(_worker_indices.size())
	var batch := ParticleBatch.new()
	batch.particles = particles
	batch.indices = _worker_indices
	batch.states = _worker_states
	batch.time = now
	if pending != null:
		pending.batch = batch
	var task_count := mini(4, ceili(_worker_indices.size() / 64.0))
	# Even a small set of colliding mesh particles runs several simulation steps.
	if has_collision_planes and _worker_indices.size() >= 24:
		task_count = maxi(2, task_count)
	var tasks: Array[int] = []
	var foreground_kernel: RefCounted
	var chunks: Array[ParallelBillboards.Chunk] = []
	if draw != null:
		for i in range(task_count): chunks.append(ParallelBillboards.Chunk.new())
	if profile_seek: _worker_profile.prepare_usec = Time.get_ticks_usec() - worker_started
	for chunk in range(task_count):
		var build_started := Time.get_ticks_usec() if profile_seek else 0
		var kernel := _new_worker_kernel(kernel_script, allow_curve_limit_and_birth_velocity)
		if has_collision_planes:
			# Keep collision arithmetic when every serialized plane is invalid.
			kernel.snapshot_collision_frame(emitter_frame, emitter_motion, plane_samples)
		var enqueue_started := Time.get_ticks_usec() if profile_seek else 0
		if (pending == null or pending.keep_foreground) and chunk == task_count - 1:
			foreground_kernel = kernel
		elif draw != null:
			tasks.append(WorkerThreadPool.add_task(batch.integrate_billboards.bind(chunk, task_count, kernel, draw, chunks[chunk], profile_seek), true, "Particle state and billboards"))
		else:
			tasks.append(WorkerThreadPool.add_task(batch.integrate_slice.bind(chunk, task_count, kernel), true, "Particle numerical state"))
		if profile_seek:
			_worker_profile.build_usec += enqueue_started - build_started
			_worker_profile.enqueue_usec += Time.get_ticks_usec() - enqueue_started
	if pending != null:
		pending.jobs = tasks
		pending.draw = draw
		pending.chunks = chunks
		if foreground_kernel != null:
			if draw != null:
				pending.foreground = batch.integrate_billboards.bind(task_count - 1, task_count, foreground_kernel, draw, chunks[-1], profile_seek)
			else:
				pending.foreground = batch.integrate_slice.bind(task_count - 1, task_count, foreground_kernel)
		return
	var foreground_started := Time.get_ticks_usec() if profile_seek else 0
	if draw != null:
		batch.integrate_billboards(task_count - 1, task_count, foreground_kernel, draw, chunks[-1], profile_seek)
	else:
		batch.integrate_slice(task_count - 1, task_count, foreground_kernel)
	var wait_started := Time.get_ticks_usec() if profile_seek else 0
	if profile_seek:
		_worker_profile.foreground_usec = wait_started - foreground_started
	_collect_worker_states(tasks, draw, chunks, wait_started)

func _collect_worker_states(tasks: Array[int], draw: ParallelBillboards, chunks: Array[ParallelBillboards.Chunk], wait_started: int) -> void:
	for task in tasks:
		WorkerThreadPool.wait_for_task_completion(task)
	if profile_seek:
		_worker_profile.wait_usec = Time.get_ticks_usec() - wait_started
		_worker_profile.jobs = tasks.size()
	if draw != null:
		var collect_started := Time.get_ticks_usec() if profile_seek else 0
		if draw.horizontal or draw.stretched:
			_resolve_parallel_screen_clamps(chunks, get_viewport().get_camera_3d())
		if _billboard_topology == null: _billboard_topology = ParallelBillboards.Topology.new()
		_parallel_surface = draw.surface_arrays(chunks, _billboard_topology, _worker_indices.size())
		for chunk in chunks:
			_parallel_collision_hits += chunk.collision_hits
			if profile_seek:
				_worker_profile.geometry_cpu_usec = int(_worker_profile.get("geometry_cpu_usec", 0)) + chunk.geometry_usec
		if profile_seek:
			_worker_profile.geometry_completed = not _parallel_surface.is_empty()
			_worker_profile.collect_usec = Time.get_ticks_usec() - collect_started

func _resolve_parallel_screen_clamps(chunks: Array[ParallelBillboards.Chunk], camera: Camera3D) -> void:
	var candidates := 0
	for chunk in chunks:
		for i in range(chunk.clamp_slots.size()):
			var center := chunk.clamp_axes[i * 3]
			var x := chunk.clamp_axes[i * 3 + 1]
			var y := chunk.clamp_axes[i * 3 + 2]
			var scale_factor := _screen_size_scale(center, x, y, camera)
			if not is_equal_approx(scale_factor, 1.0): _parallel_screen_clamps += 1
			chunk.write_quad(chunk.clamp_slots[i], center, x * scale_factor, y * scale_factor)
		candidates += chunk.clamp_slots.size()
	if profile_seek:
		_worker_profile.geometry_clamp_candidates = candidates

func _particle_candidates(now: float, collect_live := false) -> Array[int]:
	var cache_candidates := _uses_standard_sampling()
	if cache_candidates and (not is_same(_candidate_source, particles) or now < _candidate_time or particles.size() < _candidate_seen):
		_candidate_indices = []
		_candidate_seen = 0
		_candidate_source = particles
	var candidates: Array[int] = []
	if cache_candidates:
		candidates = _candidate_indices
	for index in range(_candidate_seen if cache_candidates else 0, particles.size()):
		candidates.append(index)
	if not cache_candidates and not collect_live:
		return candidates
	var next: Array[int] = []
	for index in candidates:
		var p: Dictionary = particles[index]
		var birth := float(p.birth)
		var life := float(p.life)
		var age := now - birth
		if cache_candidates:
			# Keep both expressions since draw age and capacity use different
			# arithmetic at the lifetime boundary.
			if not (age < life or birth + life > now):continue
			next.append(index)
		if collect_live and not (age < 0.0 or age >= minf(life, float(p.get("kill_age", INF)))):
			if not (birth > stop_time and not bool(p.get("manual_emit", false))):_worker_indices.append(index)
	if not cache_candidates:
		return candidates
	_candidate_indices = next
	_candidate_seen = particles.size()
	_candidate_time = now
	return next
