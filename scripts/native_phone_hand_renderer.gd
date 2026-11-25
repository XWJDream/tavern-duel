extends Node3D
## Source hand geometry/glyph clones in raw Unity coordinates below one Z reflection.
## No face bake, screen flattening, 100px/unit conversion, or extra hand pose.
const Hand=preload("res://scripts/native_phone_hand.gd")
const HighlightShader=preload("res://shaders/native_hand_highlight.gdshader")
const Transmission=preload("res://scripts/native_combat_transmission.gd")
var game
var selector
var pieces:Array[Dictionary]=[]
var blockers:Array[String]=[]
var audit:Dictionary={}
var battlecry_preview:Dictionary={}
var _opening_pieces: Array[Dictionary] = []
var _opening_piece_cursor := 0
var _opening_piece_generation := -1
var _opening_prepare_frame := -1

func setup(host,highlight_selector):
 game=host;selector=highlight_selector
 basis=Basis(Vector3.RIGHT,Vector3.UP,-Vector3.BACK)
func clear():
 _discard_opening_pieces()
 for piece in pieces:
  if piece.has("root"):piece.root.queue_free()
 pieces.clear()
 if not battlecry_preview.is_empty():battlecry_preview.root.queue_free();battlecry_preview={}
func profile_path(profile:Dictionary,id:String)->NodePath:
 var parts:Array[String]=[]
 while id!="":
  var found=false
  for node in profile.nodes:
   if str(node.id)!=id:continue
   if str(node.parentId)!="":parts.push_front(str(node.name))
   id=str(node.parentId);found=true;break
  if not found:return NodePath("__missing_source_node__")
 return NodePath("/".join(parts)) if not parts.is_empty() else NodePath(".")
func make_piece(key:String,kind:String)->Dictionary:
 var piece: Dictionary = {}
 var template := _card_template(key)
 for i in _opening_pieces.size():
  var prepared := _opening_pieces[i]
  if prepared.key == key and prepared.kind == kind and prepared.template == template:
   piece = prepared
   _opening_pieces.remove_at(i)
   break
 if piece.is_empty():
  piece = _build_piece(key, kind, template)
 if not piece.is_empty():
  piece.seed = selector.seed_rng.randf()
  add_child(piece.root)
 return piece

func _build_piece(key:String,kind:String,template:Array)->Dictionary:
 var renderer=game.native_card_renderer
 if template.is_empty():return {}
 var actor:Dictionary=renderer.clone_world_hand(key)
 for mesh in actor.renderers.values():Transmission.register_fixed_shader_inputs(mesh)
 var card_root=Node3D.new();card_root.name="SourceCardContainer";card_root.add_child(actor.root)
 actor.root.transform=Transform3D.IDENTITY
 var root_object=actor.root.get_node_or_null("RootObject")
 if root_object!=null:root_object.transform=Transform3D.IDENTITY
 var piece={"root":card_root,"actor":actor,"key":key,"kind":kind,"highlight":null,"template":template}
 piece.mesh_count = actor.renderers.size()
 piece.vertex_count = 0
 for instance in actor.renderers.values():
  for surface in instance.mesh.get_surface_count():
   piece.vertex_count += instance.mesh.surface_get_array_len(surface)
 var profile:Dictionary=renderer.profiles[kind]
 for spec in profile.renderers:
  if not spec.get("readyHighlight",false):continue
  var parent=actor.root.get_node_or_null(profile_path(profile,str(spec.nodeId)))
  if parent==null:break
  var mesh:ArrayMesh=renderer._geometry(renderer.meshes[spec.meshKey])
  var glow=MeshInstance3D.new();glow.name="SourceStaticSelection";glow.mesh=_selection_mesh(mesh)
  var material=ShaderMaterial.new();material.shader=HighlightShader;glow.material_override=material;parent.add_child(glow)
  piece.highlight=glow;piece.source_plane=spec.nodeId;piece.source_mesh=spec.meshKey;break
 return piece

func _prepare_opening_piece() -> void:
 var frame := Engine.get_process_frames()
 if _opening_prepare_frame == frame:
  return
 _opening_prepare_frame = frame
 var hand: Array = game.flow.opening_hand
 var key: String
 if _opening_piece_cursor < hand.size():
  key = hand[_opening_piece_cursor]
 elif _opening_piece_cursor == hand.size():
  if game.flow.first_side == 1:
   key = "GAME_005"
  elif not game.deck.is_empty():
   key = game.deck.front()
 else:
  return
 _opening_piece_cursor += 1
 if key.is_empty():
  return
 var kind := "minion_in_hand" if game.definitions[key].kind == "minion" else "spell_in_hand"
 var piece := _build_piece(key, kind, _card_template(key))
 if not piece.is_empty():
  _opening_pieces.append(piece)

func _discard_opening_pieces() -> void:
 for piece in _opening_pieces:
  piece.root.free()
 _opening_pieces.clear()
 _opening_piece_cursor = 0

func _exit_tree() -> void:
 _discard_opening_pieces()

func _selection_mesh(source: ArrayMesh) -> ArrayMesh:
 # The geometry is shared. Each card still owns its glow material and seed.
 if source.has_meta(&"phone_hand_selection_mesh"):
  return source.get_meta(&"phone_hand_selection_mesh")
 var arrays := source.surface_get_arrays(0)
 var colors := PackedColorArray()
 for i in arrays[Mesh.ARRAY_VERTEX].size():
  var red: float = arrays[Mesh.ARRAY_COLOR][i].r if arrays[Mesh.ARRAY_COLOR] != null else 1.0
  var uvx: float = arrays[Mesh.ARRAY_TEX_UV2][i].x if arrays[Mesh.ARRAY_TEX_UV2] != null else arrays[Mesh.ARRAY_TEX_UV][i].x
  colors.append(Color(red, uvx, 0, 1))
 arrays[Mesh.ARRAY_COLOR] = colors
 var mesh := ArrayMesh.new()
 mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
 source.set_meta(&"phone_hand_selection_mesh", mesh)
 return mesh

func _card_template(key: String) -> Array:
 var source: Dictionary = game.native_card_renderer.cards.get(key, {})
 if source.is_empty():return []
 return [source.viewport.get_instance_id(), source.cost]

func _remap_slots() -> void:
 var count: int = game.cards.size()
 var changed := pieces.size() != count
 if not changed:
  for i in count:
   var card: Dictionary = game.cards[i]
   if pieces[i].get("identity", -1) != card.get("source_presentation_id", -1) or pieces[i].get("key", "") != card.key:
    changed = true
    break
 if not changed:return

 var by_identity := {}
 for piece in pieces:
  var identity: int = piece.get("identity", -1)
  if identity >= 0:by_identity[identity] = piece
 if by_identity.is_empty():return

 var next_slots: Array[Dictionary] = []
 var claimed := {}
 for i in count:
  var card: Dictionary = game.cards[i]
  var previous: Dictionary = pieces[i] if i < pieces.size() else {}
  var keeps_slot: bool = previous.get("key", "") == card.key
  var identity: int = card.get("source_presentation_id", -1)
  var piece: Dictionary = by_identity.get(identity, {})
  var template: Array = previous.template if keeps_slot else _card_template(card.key)
  if piece.get("key", "") != card.key or piece.get("template", []) != template:
   # A new copy must not claim an identified card that is moving to another slot.
   piece = previous if keeps_slot and (identity < 0 or previous.get("identity",-1) < 0) else {}
  if not piece.is_empty():
   var node_id: int = piece.root.get_instance_id()
   # Conflicting or incomplete identities use the existing slot rebuild path.
   if claimed.has(node_id):return
   claimed[node_id] = true
  next_slots.append(piece)

 for piece in pieces:
  if not piece.is_empty() and not claimed.has(piece.root.get_instance_id()):piece.root.queue_free()
 pieces = next_slots

func sync():
 var phase: Variant = game.flow.get("phase")
 var preparing: bool = game.cards.is_empty() and (phase in ["coin", "gather"]
  or (phase == "replace" and game.flow.phase_time >= game.flow.visuals.replace_duration() - 0.35))
 if (preparing or _opening_piece_cursor != 0) and _opening_piece_generation != game.flow.burn_generation:
  _discard_opening_pieces()
  _opening_piece_generation = game.flow.burn_generation
 if preparing:
  # Build one detached actor per frame from the final hand while the ending
  # mulligan effects play, before the opening actors fly into the hand.
  _prepare_opening_piece()
 # One reflection snapshot per synchronous hand update; never retained across frames.
 var highlight_uniforms:Dictionary={}
 var target_options:Dictionary={}
 blockers.clear();audit={"cards":0,"meshes":0,"vertices":0,"backend":"source geometry and glyphs; Godot material translations"}
 _sync_battlecry_preview()
 _remap_slots()
 while pieces.size()>game.cards.size():
  var removed=pieces.pop_back()
  if removed.has("root"):removed.root.queue_free()
 for i in game.cards.size():
  var card:Dictionary=game.cards[i]
  var kind="minion_in_hand" if game.definitions[card.key].kind=="minion" else "spell_in_hand"
  while pieces.size()<=i:pieces.append({})
  if not pieces[i].is_empty() and pieces[i].key!=card.key:
   pieces[i].root.queue_free();pieces[i]={}
  var piece:Dictionary=pieces[i] if i<pieces.size() else {}
  if piece.is_empty():
   piece=make_piece(card.key,kind)
   if piece.is_empty():blockers.append("Source hand clone unavailable: "+str(card.key));continue
   if i<pieces.size():pieces[i]=piece
   else:pieces.append(piece)
  elif piece.get("identity",-1)!=card.get("source_presentation_id",-1):
   piece.seed=selector.seed_rng.randf()
  piece.identity=card.get("source_presentation_id",-1)
  var pose:Dictionary=card.get("source_phone_pose",{})
  if not pose.has("position") or not pose.has("rotation") or not pose.has("scale"):
   piece.root.visible=false
   blockers.append("Source pose missing for hand slot %d"%i);continue
  var b=Hand.source_basis(pose.rotation)
  var transform_3d := Transform3D(Basis(b.x*pose.scale.x,b.y*pose.scale.y,b.z*pose.scale.z),pose.position)
  if piece.root.transform != transform_3d:piece.root.transform=transform_3d
  var pending=not game.pending_battlecry.is_empty() and int(game.pending_battlecry.index)==i
  piece.root.visible=not card.get("source_phone_hidden",false) and not pending
  sync_highlight(piece,selector.state_for(card,i,target_options),highlight_uniforms)
  audit.cards+=1
  audit.meshes+=piece.mesh_count
  audit.vertices+=piece.vertex_count
 if not preparing and _opening_piece_cursor != 0:
  _discard_opening_pieces()
func _sync_battlecry_preview():
 var pending:Dictionary=game.pending_battlecry
 if pending.is_empty() or pending.has("unit"):
  if not battlecry_preview.is_empty():battlecry_preview.root.visible=false
  return
 var key:String=game.cards[int(pending.index)].key
 if not battlecry_preview.is_empty() and battlecry_preview.key!=key:
  battlecry_preview.root.queue_free();battlecry_preview={}
 if battlecry_preview.is_empty():
  var definition:Dictionary=game.definitions[key]
  var actor:Dictionary=game.native_card_renderer.build_world_minion(key,definition,game.raw_portraits[int(definition.art)])
  var container=Node3D.new();container.name="PendingBattlecryMinion";add_child(container);container.add_child(actor.root)
  actor.root.transform=Transform3D.IDENTITY
  var root_object=actor.root.get_node_or_null("RootObject")
  if root_object!=null:root_object.transform=Transform3D.IDENTITY
  battlecry_preview={"root":container,"actor":actor,"key":key}
 battlecry_preview.root.position=pending.source_world_position
 battlecry_preview.root.scale=pending.source_world_scale
 battlecry_preview.root.visible=true
func sync_highlight(piece:Dictionary,state:int,shared_uniforms:Variant=null):
 if not is_instance_valid(piece.highlight):return
 var glow:MeshInstance3D=piece.highlight
 if state==1:
  glow.visible=false
  return
 var material:ShaderMaterial=glow.material_override
 if piece.get("highlight_state",-1)==state and piece.get("highlight_seed",-1.0)==piece.seed:
  material.set_shader_parameter("_ShaderTime",fmod(float(game.elapsed)/20.0,65535.0))
  glow.visible=true
  return
 var renderer=game.native_card_renderer
 var record=selector.evidence[piece.kind].highlight_state_component
 var key=""
 for i in record.data.m_HighlightStates.size():
  if int(record.data.m_HighlightStates[i].m_StateType)==state:key=record.refs.get("/m_HighlightStates/%d/m_Material"%i,"");break
 var mask=record.refs.get("/m_StaticSilouetteTexture","")
 if not selector.source_materials.has(key) or not renderer.textures.has(mask):
  glow.visible=false
  return
 piece.highlight_state=state
 piece.highlight_seed=piece.seed
 var uniforms:Dictionary={} if shared_uniforms==null else shared_uniforms
 if uniforms.is_empty():
  for uniform in HighlightShader.get_shader_uniform_list():uniforms[uniform.name]=true
 var source=selector.source_materials[key]
 for f in source.floats:
  if uniforms.has(f.name):material.set_shader_parameter(f.name,float(f.value))
 for c in source.colors:
  if uniforms.has(c.name):material.set_shader_parameter(c.name,renderer.col(c.value))
 for t in source.textures:
  if uniforms.has(t.name) and renderer.textures.has(t.key):material.set_shader_parameter(t.name,renderer.textures[t.key])
 material.set_shader_parameter("_MainTex",renderer.textures[mask]);material.set_shader_parameter("_Seed",piece.seed)
 material.set_shader_parameter("_ShaderTime",fmod(float(game.elapsed)/20.0,65535.0));glow.visible=true
