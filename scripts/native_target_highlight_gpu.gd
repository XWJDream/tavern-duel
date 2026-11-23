extends "native_target_highlight.gd"
## GPU draft: source 5 constant raster + 5 postprocess passes, no CPU pixel loop.
## Source projection/depth clipping happen on actual mesh vertices on CPU.
## Canvas GPU triangle raster and RGBA8 red-for-R8 are explicit compatibility.
## Nested viewports encode strict dependency order: deepest source pass first.
const PIPELINE_CAPACITY := 16 # Seven minions and one hero on each side.
const PREPARATION_SHAPE := {"size": Vector2i(8, 8), "base": 1.0, "render_size": 1.0, "clip_size": 1.0}
var gpu_pipelines: Dictionary={}
var _pipelines_by_shape: Dictionary={}
var _idle_pass_stacks: Array[Dictionary]=[]
var gpu_shader_directory: String="res://shaders/"
var gpu_shaders: Dictionary={}
var gpu_serial: int=0
var gpu_frame_pending: bool=false

func setup(game: Node, source_assets, source_base: String = "res://assets/original_targeting_v34/") -> void:
 super.setup(game,source_assets,source_base)
 if not FileAccess.file_exists(gpu_shader_directory+"native_target_highlight_constant.gdshader"):
  gpu_shader_directory=get_script().resource_path.get_base_dir()+"/shaders/"
 for kind in ["constant","multisample","multisample_blend","mask_blend"]:
  gpu_shaders[kind]=load(gpu_shader_directory+"native_target_highlight_"+kind+".gdshader")

func refresh(id) -> bool:
 var e: Dictionary=entries[id]
 return _refresh_mask(id,e,e.mesh.mesh)

func prepare_hero_mask(actor: Dictionary) -> bool:
 var spec: Dictionary = bindings.models.get("hero", {})
 var plane: Node3D = actor.nodes.get(spec.get("plane", {}).get("key"))
 if not is_instance_valid(plane): return false
 var plane_mesh: Mesh = assets.geometry(str(spec.mesh.key))
 if plane_mesh == null: return false
 return _refresh_mask(null,{"actor":actor,"plane":plane,"kind":"hero"},plane_mesh,true)

func _refresh_mask(id,e: Dictionary,plane_mesh: Mesh,prepare := false) -> bool:
 var actor: Dictionary=e.actor
 var root: Node3D=actor.root
 var plane: Node3D=e.plane
 var plane_local: Transform3D=relative_transform(plane,root)
 var surfaces_to_sample: Array=[]
 var signature_parts: Array=[e.kind,plane_mesh.get_instance_id(),plane_local]
 var candidates: Array=[]
 for key in actor.get("renderers",{}):
  if surfaces[e.kind].has(str(key)):
   candidates.append({"key":str(key),"mesh":actor.renderers[key],"routes":surfaces[e.kind]})
 for instance in e.get("attachments",[]):
  for key in instance.get("renderers",{}):
   if not surfaces.get("attached",{}).has(str(key)):continue
   var attachment_candidate: Dictionary={"key":str(key),"mesh":instance.renderers[key],"routes":surfaces.get("attached",{})}
   if instance.has("actor_relative_anchor"):
    attachment_candidate.relative_anchor=instance.actor_relative_anchor
    attachment_candidate.anchor_to_actor=instance.get("actor_relative_transform",Transform3D.IDENTITY)
   candidates.append(attachment_candidate)
 for candidate in candidates:
  var key: String=candidate.key
  var mi=candidate.mesh
  if not mi is MeshInstance3D or mi.mesh==null or not mi.is_visible_in_tree():continue
  var route: Dictionary=candidate.routes.get(key,{})
  if route.is_empty():continue
  var local := Transform3D.IDENTITY
  var sampled_transform := false
  for i in range(mini(mi.mesh.get_surface_count(),route.surfaces.size())):
   if not bool(route.surfaces[i].get("verified",false)):
    _block("Unverified silhouette material "+str(route.surfaces[i]));return false
   if not bool(route.surfaces[i].eligible):continue
   if not sampled_transform:
    local = _surface_relative(candidate,root)
    sampled_transform = true
   surfaces_to_sample.append({"source_key":key,"surface_index":i,"mesh":mi.mesh,"transform":local})
   signature_parts.append([key,i,mi.mesh.get_instance_id(),local])
 # Reading the mesh arrays can synchronize with the render thread. Only
 # read them when the visible silhouette inputs differ from the last mask.
 if signature_parts==e.get("source_shape_inputs",[]):return true
 var source_signature: String=_shape_signature(signature_parts)
 if _pipelines_by_shape.has(source_signature):
  _use_mask(id,e,source_signature,signature_parts,prepare)
  return true
 var selected: Array=[]
 var sampled_parts: Array=signature_parts.slice(0,3)
 for i in surfaces_to_sample.size():
  var surface: Dictionary=surfaces_to_sample[i]
  var retained: Dictionary = surface.mesh.get_meta("highlight_source_geometry", {})
  var retained_indices: Array = retained.get("indices", [])
  var positions: PackedVector3Array
  var indices: PackedInt32Array
  if surface.surface_index < retained_indices.size():
   positions = retained.vertices
   indices = retained_indices[surface.surface_index]
  else:
   var arrays: Array = surface.mesh.surface_get_arrays(surface.surface_index)
   if arrays.is_empty(): continue
   positions = arrays[Mesh.ARRAY_VERTEX]
   indices = arrays[Mesh.ARRAY_INDEX]
  selected.append({"source_key":surface.source_key,"surface_index":surface.surface_index,"vertices":positions,"indices":indices,"transform":surface.transform})
  sampled_parts.append(signature_parts[i+3])
 if selected.is_empty():_block("No visible original Highlight-tag surfaces for "+str(id));return false
 var signature: String=source_signature if selected.size()==surfaces_to_sample.size() else _shape_signature(sampled_parts)
 if _pipelines_by_shape.has(signature):
  _use_mask(id,e,signature,signature_parts,prepare)
  return true
 var model: Dictionary=bindings.models[e.kind]
 var hr: Dictionary={}
 for c in model.components:
  if c.class_name=="HighlightRender":hr=c.data
 var shape: Dictionary=_project_source(selected,plane_local,plane_mesh,float(hr.m_SilouetteRenderSize),float(hr.m_SilouetteClipSize))
 if shape.is_empty():return false
 var pipeline: Dictionary = {} if prepare else gpu_pipelines.get(id,{})
 if not pipeline.is_empty() and pipeline.users==1 and not pipeline.get("prepared",false):
  # An animated shape keeps its render targets. Shared targets are split
  # only when their owners actually need different silhouettes.
  _pipelines_by_shape.erase(pipeline.signature)
 else:
  pipeline=_create_pipeline(id,shape)
  if pipeline.is_empty():return false
  pipeline.users=0
 pipeline.signature=signature
 _pipelines_by_shape[signature]=pipeline
 _update_pipeline(pipeline,shape)
 _use_mask(id,e,signature,signature_parts,prepare)
 return true

func _use_mask(id,e: Dictionary,signature: String,inputs: Array,prepare: bool) -> void:
 if prepare:
  # Keep the clean hero mask when a status attachment needs a different
  # silhouette. A later return to the original shape can share it again.
  _pipelines_by_shape[signature]["prepared"] = true
 else:
  _assign_mask(id,e,signature,inputs)

func _shape_signature(parts: Array) -> String:
 # Preserve exact transforms when deciding whether two actors can share.
 var digest:=HashingContext.new()
 digest.start(HashingContext.HASH_SHA256)
 digest.update(var_to_bytes(parts))
 return digest.finish().hex_encode()

func _assign_mask(id,e: Dictionary,signature: String,inputs: Array) -> void:
 var pipeline: Dictionary=_pipelines_by_shape[signature]
 var current: Dictionary=gpu_pipelines.get(id,{})
 if not is_same(current,pipeline):
  _release_pipeline(id)
  gpu_pipelines[id]=pipeline
  pipeline.users+=1
 e.mask=pipeline.passes[9].viewport.get_texture()
 e.mask_key=signature
 e.source_shape_inputs=inputs
 e.audit=pipeline.source_shape.audit.duplicate()
 e.audit["gpu_passes"]=pipeline.audit
 e.audit["capture_pending"]=pipeline.completed_generation!=pipeline.updates
 if e.material is ShaderMaterial:e.material.set_shader_parameter("_MainTex",e.mask)
 history.append({"event":"gpu_mask_scheduled","id":id,"key":signature,"surface_count":e.audit.contributing_surfaces})

func _release_pipeline(id) -> void:
 if not gpu_pipelines.has(id):return
 var pipeline: Dictionary=gpu_pipelines[id]
 gpu_pipelines.erase(id)
 pipeline.users-=1
 if pipeline.users>0 or pipeline.get("prepared",false):return
 _pipelines_by_shape.erase(pipeline.signature)
 if _idle_pass_stacks.size()>=PIPELINE_CAPACITY:
  pipeline.root.queue_free()
  return
 for pass_entry in pipeline.passes:
  pass_entry.viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
  if pass_entry.drawable is MeshInstance2D:pass_entry.drawable.mesh=null
 _idle_pass_stacks.append({"textures":pipeline.textures,"passes":pipeline.passes,"root":pipeline.root})

func retire_actor(id) -> void:
 if entries.has(id):
  var mesh = entries[id].mesh
  if is_instance_valid(mesh):
   mesh.hide()
   mesh.queue_free()
  entries.erase(id)
 _release_pipeline(id)

func _project_source(selected: Array,plane: Transform3D,plane_mesh: Mesh,render_size: float,clip_size: float) -> Dictionary:
 var bounds: AABB=plane*plane_mesh.get_aabb()
 var w: float=bounds.size.x
 var h: float=maxf(bounds.size.y,bounds.size.z)
 if minf(w,h)<=0.0:_block("Degenerate original highlight plane bounds");return {}
 var size:=Vector2i(256,int(256.0*h/w)) if w>h else Vector2i(int(256.0*w/h),256)
 if size.x<1 or size.y<1:size=Vector2i(256,256)
 var base: float=h*0.5
 var render_scale: float=plane.basis.x.length()
 var camera_basis: Basis=plane.basis.orthonormalized()*Basis.from_euler(Vector3(PI/2.0,PI,0.0))*Basis.from_scale(Vector3(1,1,-1))
 var view: Transform3D=Transform3D(camera_basis,plane.origin).affine_inverse()
 var projected: Array=[]
 for s in selected:
  var pts:=PackedVector3Array()
  for v in s.vertices:pts.append(view*(s.transform*v))
  projected.append({"points":pts,"indices":s.indices})
 return {"view":view,"plane":plane,"size":size,"base":base,"render_scale":render_scale,"render_size":render_size,"clip_size":clip_size,"projected":projected,"audit":{"size":[size.x,size.y],"base_ortho":base,"render_scale":render_scale,"render_size":render_size,"clip_size":clip_size,"source_near":1.0-render_scale,"source_far":1.0+render_scale,"view_matrix":str(view),"contributing_surfaces":selected.size(),"source_surfaces":selected.map(func(surface):return {"source_key":surface.source_key,"surface_index":surface.surface_index}),"passes":10,"storage":"RGBA8 numeric red channel substitutes source R8; no HDR2D, MSAA, mips, sRGB sampling","compatibility":"Actual source triangles; CPU source orthographic projection and signed-Z clipping (GDScript float64 operations narrow into Vector2f positions); GPU canvas raster edge convention and viewport render-target bridge require independent GPU capture"}}

func _f32(value: float) -> float:
 return PackedFloat32Array([value])[0]

func _source_passes(shape: Dictionary) -> Array:
 var full: Vector2i=shape.size
 var s30:=Vector2i(maxi(1,int(full.x*0.30000001192092896)),maxi(1,int(full.y*0.30000001192092896)))
 var s50:=Vector2i(maxi(1,int(full.x*0.5)),maxi(1,int(full.y*0.5)))
 var s92:=Vector2i(maxi(1,int(full.x*0.9200000166893005)),maxi(1,int(full.y*0.9200000166893005)))
 var b: float=shape.base
 var r: float=shape.render_size
 return [
  {"label":"01_dark","type":"constant","size":s30,"ortho":_f32(b-_f32(0.20000000298023224*r)),"value":0.25},
  {"label":"02_grey","type":"constant","size":s30,"ortho":_f32(b-_f32(0.25*r)),"value":0.5},
  {"label":"03_blend1","type":"multisample_blend","size":s30,"main":0,"blend":1,"blur":-1.25},
  {"label":"04_light1","type":"constant","size":s50,"ortho":_f32(b-_f32(0.009999999776482582*r)),"value":0.75},
  {"label":"05_blend2","type":"multisample_blend","size":s50,"main":2,"blend":3,"blur":-1.25},
  {"label":"06_light2","type":"constant","size":full,"ortho":_f32(b+_f32(0.05000000074505806*r)),"value":0.75},
  {"label":"07_blend3","type":"multisample_blend","size":full,"main":4,"blend":5,"blur":-1.0},
  {"label":"08_blur","type":"multisample","size":full,"main":6,"blur":-1.5},
  {"label":"09_clip","type":"constant","size":s92,"ortho":_f32(b+_f32(0.10000000149011612*float(shape.clip_size))),"value":1.0},
  {"label":"10_silhouette","type":"mask_blend","size":full,"main":7,"blend":8,"blur":-0.8}]

func pipeline_preparation_steps() -> int:
 return maxi(0,PIPELINE_CAPACITY-_idle_pass_stacks.size()-_pipelines_by_shape.size())

func prepare_pipeline() -> bool:
 if pipeline_preparation_steps()==0:return false
 var stack:=_assemble_pass_stack(_source_passes(PREPARATION_SHAPE))
 if stack.is_empty():return false
 _idle_pass_stacks.append(stack)
 return true

func _create_pipeline(id,shape: Dictionary) -> Dictionary:
 var specs:=_source_passes(shape)
 var pipeline:Dictionary=_idle_pass_stacks.pop_back() if not _idle_pass_stacks.is_empty() else _assemble_pass_stack(specs)
 if pipeline.is_empty():return pipeline
 gpu_serial+=1
 pipeline.merge({"id":id,"serial":gpu_serial,"audit":_pass_audit(specs,shape),"updates":0,"completed_generation":0,"completed_frame":-1})
 return pipeline

func _assemble_pass_stack(specs: Array) -> Dictionary:
 for kind in gpu_shaders:
  if gpu_shaders[kind]==null:_block("Missing source GPU pass shader "+str(kind));return {}
 var pass_nodes: Array=[]
 for spec in specs:
  var vp:=SubViewport.new();vp.name=spec.label;vp.size=spec.size
  vp.disable_3d=true;vp.transparent_bg=true;vp.use_hdr_2d=false
  vp.snap_2d_transforms_to_pixel=false;vp.snap_2d_vertices_to_pixel=false
  vp.msaa_2d=Viewport.MSAA_DISABLED;vp.render_target_clear_mode=SubViewport.CLEAR_MODE_ALWAYS
  vp.render_target_update_mode=SubViewport.UPDATE_DISABLED
  vp.canvas_item_default_texture_filter=Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
  vp.canvas_item_default_texture_repeat=Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_REPEAT_DISABLED
  vp.world_2d=World2D.new()
  var mat:=ShaderMaterial.new();mat.shader=gpu_shaders[spec.type]
  var drawable: CanvasItem
  if spec.type=="constant":
   var mi:=MeshInstance2D.new();mi.material=mat;drawable=mi
  else:
   var rect:=ColorRect.new();rect.position=Vector2.ZERO;rect.size=Vector2(spec.size);rect.color=Color.WHITE;rect.material=mat;rect.mouse_filter=Control.MOUSE_FILTER_IGNORE;drawable=rect
  vp.add_child(drawable)
  pass_nodes.append({"viewport":vp,"drawable":drawable,"material":mat,"spec":spec})
 # Child-before-parent render order. The deepest viewport is pass1, the
 # outermost pass10. Child SubViewports do not draw into their parent's canvas.
 var parent_node: Node=self
 for i in range(9,-1,-1):
  parent_node.add_child(pass_nodes[i].viewport);parent_node=pass_nodes[i].viewport
 for i in range(pass_nodes.size()):
  var p: Dictionary=pass_nodes[i];var spec: Dictionary=p.spec
  if spec.type!="constant":
   p.material.set_shader_parameter("main_mask",pass_nodes[spec.main].viewport.get_texture())
   if spec.has("blend"):p.material.set_shader_parameter("blend_mask",pass_nodes[spec.blend].viewport.get_texture())
 var textures: Dictionary={}
 for p in pass_nodes:textures[str(p.spec.label).substr(3)]=p.viewport.get_texture()
 return {"textures":textures,"passes":pass_nodes,"root":pass_nodes[9].viewport}

func _pass_audit(specs: Array,shape: Dictionary) -> Array:
 var audit: Array=[]
 for i in specs.size():
  var spec: Dictionary=specs[i]
  var record := {"label":spec.label,"type":spec.type,"size":[spec.size.x,spec.size.y],"parent_pass":i+2 if i<9 else 0,"snap_2d_transforms_to_pixel":false,"snap_2d_vertices_to_pixel":false,"hdr_2d":false,"transparent_bg":true,"msaa_2d":0,"mips":false,"source_near":1.0-float(shape.render_scale),"source_far":1.0+float(shape.render_scale),"ortho":spec.get("ortho"),"constant":spec.get("value"),"blur_offset":spec.get("blur"),"sampler":"bilinear clamp; U/V measured with near-version Unity6000.3.10f1 Metal constructor probe, exact source client environment unverified; W unused in 2D","storage":"GL_RGBA8 with transparent_bg=true and noHDR; red numeric UNorm8 mirrors sourceR8; alpha0clear/1draw is not sourceR8 implicit alpha1 and is never consumed"}
  record["main_texel_size"] = null
  record["source_main_size"] = null
  record["source_blend_size"] = null
  if spec.has("main"):
   record["main_texel_size"] = [1.0/specs[spec.main].size.x,1.0/specs[spec.main].size.y]
   record["source_main_size"] = [specs[spec.main].size.x,specs[spec.main].size.y]
  if spec.has("blend"):
   record["source_blend_size"] = [specs[spec.blend].size.x,specs[spec.blend].size.y]
  audit.append(record)
 return audit

func _update_pipeline(pipeline: Dictionary,shape: Dictionary) -> void:
 pipeline["source_shape"]=shape
 var specs: Array=_source_passes(shape)
 var triangles := _clip_triangles(shape.projected,float(shape.render_scale))
 for i in range(10):
  var p: Dictionary=pipeline.passes[i];var spec: Dictionary=specs[i]
  p.viewport.size=spec.size;p.spec=spec
  if spec.type=="constant":
   p.material.set_shader_parameter("constant_value",float(spec.value))
   p.drawable.mesh=_canvas_mesh(triangles,spec.size,float(spec.ortho))
  else:
   p.drawable.size=Vector2(spec.size)
   var main_size: Vector2i=specs[spec.main].size
   p.material.set_shader_parameter("main_texel_size",Vector2(1.0/main_size.x,1.0/main_size.y))
   p.material.set_shader_parameter("blur_offset",float(spec.blur))
  p.viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
 pipeline.updates+=1
 if not gpu_frame_pending:
  gpu_frame_pending=true
  RenderingServer.frame_post_draw.connect(_on_gpu_frame_completed,CONNECT_ONE_SHOT)

func _on_gpu_frame_completed() -> void:
 gpu_frame_pending=false
 for p in _pipelines_by_shape.values():
  if int(p.completed_generation)==int(p.updates):continue
  p.completed_generation=p.updates
  p.completed_frame=Engine.get_frames_drawn()
 for id in gpu_pipelines:
  if entries.has(id):entries[id].audit["capture_pending"]=false

func _clip_depth(polygon: Array,bound: float,keep_greater: bool) -> Array:
 var out: Array=[]
 if polygon.is_empty():return out
 var previous: Vector3=polygon[-1]
 var previous_inside: bool=previous.z>=bound if keep_greater else previous.z<=bound
 for vertex in polygon:
  var current: Vector3=vertex
  var inside: bool=current.z>=bound if keep_greater else current.z<=bound
  if inside!=previous_inside:
   var fraction: float=(bound-previous.z)/(current.z-previous.z)
   out.append(previous.lerp(current,fraction))
  if inside:out.append(current)
  previous=current;previous_inside=inside
 return out

func _clip_triangles(sources: Array,render_scale: float) -> PackedVector3Array:
 # Every constant pass uses the same signed-Z bounds and triangle order.
 var triangles:=PackedVector3Array()
 var near_depth:=-(1.0-render_scale)
 var far_depth:=-(1.0+render_scale)
 for source in sources:
  var pts: PackedVector3Array=source.points
  var indices: PackedInt32Array=source.indices
  var indexed := not indices.is_empty()
  var count: int=indices.size() if indexed else pts.size()
  for n in range(0,count-2,3):
   var a := pts[indices[n] if indexed else n]
   var b := pts[indices[n+1] if indexed else n+1]
   var c := pts[indices[n+2] if indexed else n+2]
   if (a.z < far_depth and b.z < far_depth and c.z < far_depth) or (a.z > near_depth and b.z > near_depth and c.z > near_depth):
    continue
   if a.z >= far_depth and a.z <= near_depth and b.z >= far_depth and b.z <= near_depth and c.z >= far_depth and c.z <= near_depth:
    triangles.append(a)
    triangles.append(b)
    triangles.append(c)
    continue
   var polygon: Array = [a, b, c]
   polygon=_clip_depth(polygon,far_depth,true)
   polygon=_clip_depth(polygon,near_depth,false)
   for k in range(1,polygon.size()-1):
    triangles.append(polygon[0])
    triangles.append(polygon[k])
    triangles.append(polygon[k+1])
 return triangles

func _canvas_mesh(triangles: PackedVector3Array,size: Vector2i,ortho: float) -> ArrayMesh:
 var vertices:=PackedVector2Array()
 vertices.resize(triangles.size())
 for i in range(triangles.size()):
  var point := triangles[i]
  vertices[i] = Vector2((point.x/ortho+1.0)*0.5*size.x,(1.0-point.y/ortho)*0.5*size.y)
 var mesh:=ArrayMesh.new()
 if vertices.is_empty():return mesh
 var arrays: Array=[];arrays.resize(Mesh.ARRAY_MAX);arrays[Mesh.ARRAY_VERTEX]=vertices
 mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},Mesh.ARRAY_FLAG_USE_2D_VERTICES)
 return mesh

func advance(delta: float, shared_shader_time: float = -1.0) -> void:
 super.advance(delta,shared_shader_time)
 for id in entries.keys():
  if not is_instance_valid(entries[id].actor.get("root")):retire_actor(id)

func capture_gpu_passes(directory: String) -> Dictionary:
 # Invoke from a real rendered QA run. No GPU is started by source worker.
 await RenderingServer.frame_post_draw
 DirAccess.make_dir_recursive_absolute(directory)
 var captures: Dictionary={}
 for id in gpu_pipelines:
  var pipeline: Dictionary=gpu_pipelines[id];var paths: Array=[]
  for p in pipeline.passes:
   var img: Image=p.viewport.get_texture().get_image()
   if img==null or img.is_empty():continue
   var path: String=directory+"/"+str(id)+"_"+str(p.spec.label)+".png"
   img.save_png(path);paths.append(path)
  captures[str(id)]={"paths":paths,"updates":pipeline.updates,"completed_generation":pipeline.completed_generation,"completed_frame":pipeline.completed_frame,"audit":pipeline.audit}
 return captures

func snapshot() -> Dictionary:
 var out: Dictionary=super.snapshot();var states: Dictionary={}
 for id in gpu_pipelines:
  var p: Dictionary=gpu_pipelines[id]
  states[str(id)]={"updates":p.updates,"completed_generation":p.completed_generation,"completed_frame":p.completed_frame,"serial":p.serial,"passes":p.audit}
 out["gpu_pipelines"]=states;out["validation"]="Source GPU draft. CPU equations/projection independently verified; actual GPU targets/order/raster/quantization require QA capture."
 return out
