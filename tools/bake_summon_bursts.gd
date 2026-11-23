extends SceneTree
## Capture the simulator's local displacement. At runtime the original emitter
## supplies separate transforms for shape and motion (including world births).
const Solver = preload("res://scripts/native_summon_particles.gd")
const Assets = preload("res://scripts/native_summon_assets.gd")
const Curves = preload("res://scripts/native_summon_curves.gd")
const RATE := 120
const SYSTEMS := [
	"cab-824a57d31e8915d6162164fd62a4305d:3033875876025097234",
	"cab-69c88b234dfa427e02d1fcee9337ae34:6590410617251757833",
	"cab-69c88b234dfa427e02d1fcee9337ae34:-7682783091912139648",
	"cab-69c88b234dfa427e02d1fcee9337ae34:7285241047930358437",
	"cab-69c88b234dfa427e02d1fcee9337ae34:817477473431060233",
	"cab-69c88b234dfa427e02d1fcee9337ae34:-6100719198427807991",
	"cab-69c88b234dfa427e02d1fcee9337ae34:8634348910119305083",
]
func _initialize() -> void:
	call_deferred("bake")

func bake() -> void:
	var assets := Assets.new()
	assets.setup()
	var anchor := Node3D.new()
	root.add_child(anchor)
	var library := {}
	for key in SYSTEMS:
		var system: Dictionary = assets.objects[key]
		var renderer := assets.component(system.refs[".m_GameObject"],"ParticleSystemRenderer")
		var variants := []
		for seed_value in [173,346,519]:
			var solver := Solver.new()
			solver.setup({"system":system,"renderer":renderer,"node":anchor},assets,anchor,seed_value,true)
			var raw := solver.raw
			assert(not raw.looping and raw.EmissionModule.rateOverTime.scalar == 0.0 and raw.EmissionModule.m_Bursts.size() == 1)
			assert(solver.start_delay == 0 and solver.period_events.size() == 1 and solver.period_events[0].at == 0)
			assert(not raw.VelocityModule.enabled or not raw.VelocityModule.inWorldSpace)
			assert(int(solver.source_renderer.m_RenderMode) in [0,1,2])
			var clip := record(solver)
			variants.append(clip)
			solver.free()
		library[key] = variants
		print("Baked ",key," ",variants.size()," variants")
	var resource := Resource.new()
	resource.set_meta("clips",library)
	resource.set_meta("sample_rate",RATE)
	anchor.free()
	quit(ResourceSaver.save(resource,"res://resources/animations/summon_bursts.res",ResourceSaver.FLAG_COMPRESS))

func record(solver) -> Dictionary:
	var lives := PackedFloat64Array()
	var origins := PackedVector3Array()
	for p in solver.particles:
		assert(p.birth == 0.0)
		lives.append(p.life)
		for corner in 4: origins.append(p.shape_point)
	lives.sort()
	var count := lives.size()
	var frames := ceili(lives[-1]*RATE)+1
	var stretched: bool = int(solver.source_renderer.m_RenderMode) == 1
	var stride := 5 if stretched else 4
	var image := Image.create_empty(count*stride,frames,false,Image.FORMAT_RGBAH)
	image.fill(Color(0,0,0,0))
	var atlas = solver._frame_uv_snapshot()
	var size_sampler = solver._frame_size_sampler()
	var color_sampler = solver._frame_color_sampler()
	for frame in frames:
		var age := float(frame)/RATE
		for i in count:
			var p: Dictionary = solver.particles[i]
			if age > p.life + 1.0/RATE: continue
			var t := minf(age,p.life)
			var phase := t/float(p.life)
			var state: Dictionary = solver._particle_state(p,t)
			var pos:Vector3=state.position
			var size:float=p.size
			if size_sampler!=null: size*=size_sampler.sample(phase,p.size_mix)
			elif solver.raw.SizeModule.enabled: size*=Curves.minmax(solver.raw.SizeModule.curve,phase,p.size_mix)
			var color:Color=p.color
			if color_sampler!=null: color*=color_sampler.sample(phase,p.color_mix)
			elif solver.raw.ColorModule.enabled: color*=solver.sample_color(solver.raw.ColorModule.gradient,phase,p.color_mix)
			var uv:Array=atlas.sample(p,t,state.velocity.length()) if atlas!=null else solver._uv_corners(p,t,state.velocity.length())
			var first := i*stride
			image.set_pixel(first,frame,Color(pos.x,pos.y,pos.z,size))
			image.set_pixel(first+1,frame,color)
			image.set_pixel(first+2,frame,Color(uv[0].x,uv[0].y,uv[2].x-uv[0].x,uv[2].y-uv[0].y))
			image.set_pixel(first+3,frame,Color(cos(state.rotation),sin(state.rotation),p.life,0))
			if stretched:
				var v:Vector3=state.velocity
				image.set_pixel(first+4,frame,Color(v.x,v.y,v.z,0))
	var topology := preload("res://scripts/particle_parallel_billboards.gd").Topology.new()
	topology.reserve(count)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=origins
	arrays[Mesh.ARRAY_TEX_UV]=topology.uvs
	arrays[Mesh.ARRAY_INDEX]=topology.indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.custom_aabb=AABB(Vector3.ONE*-128, Vector3.ONE*256)
	return {"mesh":mesh,"image":image,"lifetimes":lives}
