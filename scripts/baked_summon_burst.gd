extends RefCounted
const SOURCE := "res://resources/animations/summon_bursts.res"
const VERTEX := '#include "res://shaders/summon_burst.gdshaderinc"\nvoid vertex() {\n summon_vertex(VERTEX_ID, INV_VIEW_MATRIX, VERTEX, UV, COLOR);'
static var clips: Dictionary
static var shaders: Dictionary
static var sample_rate: float
var clip:Dictionary
var material:ShaderMaterial
var birth_frame:Transform3D
var birth_scale:Vector3
var world_space:bool
var frames:int
var lives:PackedFloat64Array

static func prepare() -> void:
	if not clips.is_empty():return
	var data:Resource=load(SOURCE)
	if data==null:return
	sample_rate=data.get_meta("sample_rate")
	clips=data.get_meta("clips")
	for variants in clips.values():
		for item in variants:
			item.texture=ImageTexture.create_from_image(item.image)
			item.frames=item.image.get_height()
			item.erase("image")

static func shader_for(source:Shader)->Shader:
	if not shaders.has(source):
		if not source.code.contains("void vertex() {"):return null
		var shader:=Shader.new()
		shader.code=source.code.replace("void vertex() {",VERTEX)
		shaders[source]=shader
	return shaders[source]

func setup(solver,seed_value:int)->bool:
	if not clips.has(solver.source_key):return false
	if solver.material is ShaderMaterial:
		material=solver.material
		var shader:=shader_for(material.shader)
		if shader==null:return false
		material.shader=shader
	elif solver.source_key=="cab-69c88b234dfa427e02d1fcee9337ae34:817477473431060233" and solver.material is StandardMaterial3D:
		var source:StandardMaterial3D=solver.material
		material=ShaderMaterial.new()
		material.shader=preload("res://shaders/summon_burst_unshaded.gdshader")
		material.set_shader_parameter("albedo_map",source.albedo_texture)
		material.set_shader_parameter("albedo_tint",source.albedo_color)
		for key in source.get_meta_list():material.set_meta(key,source.get_meta(key))
		solver.material=material
		solver.mesh_instance.material_override=material
	else:return false
	var variants:Array=clips[solver.source_key]
	clip=variants[posmod(seed_value,variants.size())]
	material.set_shader_parameter("burst_data",clip.texture)
	material.set_shader_parameter("burst_axes",solver.compatibility_basis.orthonormalized())
	material.set_shader_parameter("burst_horizontal",int(solver.source_renderer.m_RenderMode)==2)
	material.set_shader_parameter("burst_stretched",int(solver.source_renderer.m_RenderMode)==1)
	material.set_shader_parameter("burst_velocity_rotation",bool(solver.source_renderer.get("m_RotateWithStretchDirection",true)))
	material.set_shader_parameter("burst_stretch_scale",Vector2(solver.source_renderer.get("m_LengthScale",1.0),solver.source_renderer.get("m_VelocityScale",0.0)))
	birth_frame=solver.source_node.global_transform
	birth_scale=solver.source_node.scale
	world_space=int(solver.raw.moveWithTransform)==1
	lives=clip.lifetimes
	frames=clip.frames
	solver.mesh=clip.mesh
	solver.mesh_instance.mesh=solver.mesh
	solver.emitted_count=lives.size()
	return true

func seek(solver,seconds:float,submit:bool)->void:
	solver.elapsed_seconds=maxf(seconds,0.0)
	solver.simulation_time=solver.elapsed_seconds*float(solver.raw.simulationSpeed)
	if not is_instance_valid(solver.source_node) or solver.source_node.is_queued_for_deletion():
		solver.source_destroyed=true;solver.active=false;solver.live_count=0;solver.mesh_instance.hide()
		return
	var now:float=solver.simulation_time
	solver.live_count=lives.size()-lives.bsearch(now,false)
	solver.active=solver.live_count>0 or (now<solver.stop_time and now<=solver.duration)
	solver.mesh_instance.visible=submit and solver.live_count>0 and solver.source_renderer.m_Enabled and solver.source_node.is_visible_in_tree()
	if not solver.mesh_instance.visible:return
	var frame:Transform3D=birth_frame if world_space else solver.source_node.global_transform
	var scale_value:Vector3=birth_scale if world_space else solver.source_node.scale
	material.set_shader_parameter("burst_emitter",frame)
	material.set_shader_parameter("burst_motion",solver._motion_basis(frame,scale_value))
	material.set_shader_parameter("burst_age",now)
	material.set_shader_parameter("burst_sample",clampf(now*sample_rate,0,frames-1))
