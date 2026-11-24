extends RefCounted
## Original activation adapter and gated, numerically verified Noise source port.
## Legacy missing bindings stay inert. Native scheduling/raster parity not claimed.
const PATH="res://assets/native_coin/drop_source_policy.json"
const EMITTERS_PATH = "res://assets/native_coin/drop_particles.json"
var source:Dictionary={}
var state:Dictionary={}
var _source_nodes:Dictionary={}
var _activation_initialized:=false
var effective:Dictionary={}
var requests:Array=[]
var rejected_bindings:Dictionary={}
var finished=false
var runtime_owner:Node3D
var runtime_enabled=false
var runtime_emitters:Dictionary={}
var completed_audits:Array=[]
var injected_seeds:Array=[]
var injected_seed_index=0
var _trajectory_jobs := {}
var _render_queue: Array = []
var _prepared_renderers := {}
func attach_runtime(owner:Node3D) -> void:runtime_owner=owner
func set_source_ports_enabled(enabled:bool) -> void:runtime_enabled=enabled
func inject_source_seeds(seeds:Array) -> void:
	assert(runtime_emitters.is_empty())
	injected_seeds=seeds.duplicate();injected_seed_index=0
func _runtime_spec(original: Dictionary) -> Dictionary:
	var spec=original.duplicate()
	spec.node=runtime_owner.nodes[original.node_id]
	spec.autoplay=true
	return spec

func prepare_next_renderer() -> void:
	if _render_queue.is_empty():return
	var original: Dictionary=_render_queue.pop_front()
	if not _trajectory_jobs.has(original.system.key):return
	var solver=preload("res://scripts/native_coin_drop_particles.gd").new()
	solver.prepare_resources(_runtime_spec(original),runtime_owner.source_materials,runtime_owner)
	runtime_owner.add_child(solver)
	_prepared_renderers[original.system.key]=solver
	_trajectory_jobs[original.system.key].start(original)

func _start_runtime(emitter:Dictionary,clip_name:String,time:float,sample_follows:bool) -> bool:
	if not runtime_enabled or runtime_owner==null:return false
	var manifest := preload("res://scripts/native_source_manifest.gd").load_source_dictionary(EMITTERS_PATH)
	for original in manifest.emitters:
		if original.system.key!=emitter.id:continue
		var spec=_runtime_spec(original)
		var seed_value:int
		if injected_seed_index<injected_seeds.size():
			seed_value=int(injected_seeds[injected_seed_index]);injected_seed_index+=1
			spec.source_seed_provenance="explicit injected source seed for regression"
		else:
			seed_value=preload("res://scripts/native_coin_source_random.gd").next_auto_seed()
			spec.source_seed_provenance="original auto-seed xorshift; Godot Crypto initial entropy, not Unity same-session seed"
		var solver=_prepared_renderers.get(emitter.id)
		if solver==null:solver=preload("res://scripts/native_coin_drop_particles.gd").new()
		_prepared_renderers.erase(emitter.id)
		var job = _trajectory_jobs.get(emitter.id)
		if job!=null and job.task>=0 and job.system_seed==seed_value:solver.birth_job=job
		_trajectory_jobs.erase(emitter.id)
		solver.sample_follows_setup=sample_follows
		solver.setup(spec,runtime_owner.source_materials,runtime_owner,seed_value)
		runtime_emitters[emitter.id]={"solver":solver,"clip":clip_name,"start":time}
		return true
	return false
func sample_time(clip_name:String,time:float) -> void:
	if finished or runtime_emitters.is_empty():return
	var queued: Array=[]
	for item in runtime_emitters.values():
		if item.clip!=clip_name:continue
		var solver=item.solver
		solver.bind_ready_tracks()
		var age:=maxf(0.0,time-float(item.start))
		var pending=solver.queue_leaf_seek(age) if runtime_emitters.size()>1 else null
		if pending == null:
			solver.seek(age)
		else:
			queued.append({"solver": solver, "sample": pending})
	for entry in queued:
		entry.solver.finish_leaf_seek(entry.sample)

func _stop_runtime(id:String) -> void:
	if not runtime_emitters.has(id):return
	var solver=runtime_emitters[id].solver
	solver.source_destroy();completed_audits.append(solver.get_audit());solver.queue_free();runtime_emitters.erase(id)
func runtime_audits() -> Array:
	var result=completed_audits.duplicate(true)
	for item in runtime_emitters.values():result.append(item.solver.get_audit())
	return result

func setup() -> void:
	source=JSON.parse_string(FileAccess.get_file_as_string(PATH))
	for node in source.nodes:
		state[node.id]=node.active
		_source_nodes[node.id]=node
	# Initial activation is applied by the actual DoAnim call, not loading data.
	for emitter in source.emitters:effective[emitter.node_id]=false

func _node(id:String) -> Dictionary:
	return _source_nodes.get(id,{})

func _active_in_hierarchy(id:String) -> bool:
	var visited={}
	while id!="0":
		if visited.has(id):return false
		visited[id]=true
		if not bool(state.get(id,false)):return false
		var record=_node(id)
		if record.is_empty():return false
		id=record.parent
	return true

func set_source_active(id:String,active:bool,clip_name:String,time:float,sample_follows:bool=false) -> void:
	if finished:return
	if _activation_initialized and state.get(id)==active:return
	state[id]=active
	_resolve_activation(clip_name,time,sample_follows)

func prepare_trajectories() -> void:
	if finished or runtime_owner==null or not runtime_enabled or not preload("res://scripts/native_coin_drop_particles.gd").optimized_drop: return
	var manifest := preload("res://scripts/native_source_manifest.gd").load_source_dictionary(EMITTERS_PATH)
	var emitters: Array=manifest.emitters
	var injected_count := mini(emitters.size(),maxi(0,injected_seeds.size()-injected_seed_index))
	var seeds: Array = injected_seeds.slice(injected_seed_index,injected_seed_index+injected_count)
	if seeds.size()<emitters.size():
		seeds.append_array(preload("res://scripts/native_coin_source_random.gd").peek_auto_seeds(emitters.size()-seeds.size()))
	for i in emitters.size():
		var spec: Dictionary=emitters[i]
		if _trajectory_jobs.has(spec.system.key):continue
		var seed_value: int=seeds[i]
		var job=preload("res://scripts/native_coin_drop_trajectory.gd").new(seed_value)
		_trajectory_jobs[spec.system.key]=job
		_render_queue.append(spec)

func begin_drop() -> void:
	if finished:return
	_resolve_activation("CoinEffect.DoAnim",0.0)

func _resolve_activation(clip_name:String,time:float,sample_follows:bool=false) -> void:
	_activation_initialized=true
	for emitter in source.emitters:
		var now=_active_in_hierarchy(emitter.node_id)
		var before:bool=effective[emitter.node_id]
		if now==before:continue
		effective[emitter.node_id]=now
		if now and emitter.play_on_awake:
			# The .0 -> 1.0 source active track at3.866666555 starts both parent
			# and active child systems, using the verified source Noise math.
			var started=_start_runtime(emitter,clip_name,time,sample_follows)
			requests.append({"emitter":emitter.name,"source_key":emitter.id,"event":"play_on_awake","clip":clip_name,"source_time":time,"rendered":started,"status":"verified_noise_source_port" if started else "blocked_source_ports_disabled","reason":"source math and lifecycle inside explicit Godot solver bridge" if started else "source ports have not been enabled"})
		elif not now and before:
			var item=runtime_emitters.get(emitter.id)
			if item!=null and item.clip==clip_name:
				item.solver.bind_ready_tracks()
				item.solver.seek(maxf(0.0,time-float(item.start)))
			_stop_runtime(emitter.id)
			requests.append({"emitter":emitter.name,"source_key":emitter.id,"event":"deactivate","clip":clip_name,"source_time":time,"rendered":false})

func record_unbound_track(clip_name:String,path:String,attribute:String,class_id:int) -> void:
	if attribute!="m_Emit":return
	var key=clip_name+":"+path+":"+attribute
	rejected_bindings[key]={"clip":clip_name,"path":path,"attribute":attribute,"class_id":class_id,"action":"ignored_missing_original_target","remapped_to_new":false}

func finish() -> void:
	if finished:return
	finished=true
	_render_queue.clear()
	_trajectory_jobs.clear()
	for solver in _prepared_renderers.values():solver.queue_free()
	_prepared_renderers.clear()
	for id in runtime_emitters.keys():_stop_runtime(id)
	for id in effective:effective[id]=false

func get_audit() -> Dictionary:
	return {"source_build":source.source_build,"noise_algorithm_recovered":true,"noise_math_numeric_verified":true,"rendered_drop_emitters":runtime_emitters.size(),"runtime_source_ports_enabled":runtime_enabled,"particle_audits":runtime_audits(),"requests":requests.duplicate(true),"legacy_bindings":source.legacy_bindings.duplicate(true),"rejected_bindings":rejected_bindings.values().duplicate(true),"finished":finished,"claim":"Original Noise mathematics, settings and lifecycle port; Godot initial entropy/shape RNG/fixed-step/rasterization bridges, no Unity pixel or same-session seed equivalence claim."}
