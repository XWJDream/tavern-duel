extends RefCounted
## Prepare bursts off the scene tree. Seeds are consumed by
## the live solver only for accepted births, including when capacity is reached.
# Each active leaf keeps one block ahead. A victory screen typically uses
# several hundred births per leaf before the next match starts.
const BLOCK := 256

class Batch extends RefCounted:
	var generator_script: GDScript
	var raw: Dictionary
	var start_index: int
	var seed_state: int
	var count: int
	var rows: Array
	var subemitters: Array
	var states := PackedInt64Array()
	var task := -1
	var ready := false

	func generate(_owner: RefCounted) -> void:
		# This solver is private to the worker. Only the numerical birth method
		# runs here. No nodes, meshes or materials from the match are accessed.
		var generator = generator_script.new()
		generator.raw = raw
		generator.rng.state = seed_state
		generator.subemitter_templates = subemitters
		var birth_inputs := {"initial":raw.InitialModule,"motion":Basis.IDENTITY,"phase":0.0}
		generator._snapshot_birth_shape(birth_inputs)
		states.resize(count+1)
		states[0] = seed_state
		for i in count:
			generator._spawn_particle(0.0,Transform3D.IDENTITY,Vector3.ONE,birth_inputs)
			states[i+1] = generator.rng.state
		rows = generator.particles
		generator.free()
		# The deferred callback keeps this batch alive and releases its task
		# handle even if the owning match is restarted before the next seek.
		_publish.call_deferred(self)

	func _publish(_owner: RefCounted) -> void:
		WorkerThreadPool.wait_for_task_completion(task)
		ready = true

	func take(solver, at: float, frame: Transform3D, local_scale: Vector3, motion: Basis) -> bool:
		if not ready: return false
		var i: int = solver.emitted_count - start_index
		if i < 0 or i >= rows.size() or states[i] != solver.rng.state: return false
		var particle: Dictionary = rows[i]
		particle.birth = at
		particle.birth_frame = frame
		particle.birth_scale = local_scale
		particle.motion_basis = motion
		particle.start = frame * particle.shape_point
		particle.inherited_velocity = solver.emitter_velocity
		solver.rng.state = states[i+1]
		solver.particles.append(particle)
		solver.emitted_count += 1
		return true

	func take_initial_burst(solver, count_requested: int, frame: Transform3D, local_scale: Vector3, motion: Basis) -> bool:
		# This path consumes the complete speculative batch in source order.
		# Any mismatch leaves the normal birth loop to consume the live RNG.
		if not ready or count_requested != count or rows.size() != count or solver.emitted_count != start_index or solver.rng.state != seed_state:
			return false
		var inherited: Vector3 = solver.emitter_velocity
		for particle in rows:
			particle.birth_frame = frame
			particle.birth_scale = local_scale
			particle.motion_basis = motion
			particle.start = frame * particle.shape_point
			particle.inherited_velocity = inherited
		solver.particles.append_array(rows)
		solver.rng.state = states[count]
		solver.emitted_count += count
		return true

static func queue_batch(solver, first: int, state: int, count: int) -> Batch:
	var batch := Batch.new()
	batch.generator_script = solver.get_script()
	batch.raw = solver.raw
	batch.subemitters = []
	for template in solver.subemitter_templates:
		batch.subemitters.append({"type": template.type, "probability": template.probability})
	batch.start_index = first
	batch.seed_state = state
	batch.count = count
	batch.task = WorkerThreadPool.add_task(batch.generate.bind(batch),false,"Prepare firework births")
	return batch

var current: Batch
var next: Batch

func poll(solver) -> void:
	if current == null or solver.emitted_count >= current.start_index+BLOCK:
		if next != null and next.ready:
			current = next
			next = null
	if next != null: return
	var first: int = solver.emitted_count
	var state: int = solver.rng.state
	if current != null and current.start_index+BLOCK > first:
		first = current.start_index+BLOCK
		state = current.states[BLOCK]
	next = queue_batch(solver, first, state, BLOCK)

func take(solver, at: float, frame: Transform3D, local_scale: Vector3, motion: Basis) -> bool:
	if current == null or solver.emitted_count >= current.start_index+BLOCK: poll(solver)
	return current != null and current.take(solver, at, frame, local_scale, motion)
