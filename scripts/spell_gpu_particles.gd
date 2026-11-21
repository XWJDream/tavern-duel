extends RefCounted

const Sparks = preload("res://scenes/presentation/spell_sparks.tscn")
const FIREBALL_SPARKS := "cab-69c88b234dfa427e02d1fcee9337ae34:-787299030449181072"

static func create_emitter(game: Node, effect: Dictionary, key: String, spec: Dictionary, assets, emitter_seed: int) -> GPUParticles3D:
	if effect.route_id != "CS2_029/missile" or spec.system.key != FIREBALL_SPARKS:
		return null
	if not bool(ProjectSettings.get_setting("render_quality/native_spell_particles", false)):
		return null
	if not is_instance_valid(game.presentation) or not game.presentation.shared_world:
		return null
	if RenderingServer.get_current_rendering_method() not in ["mobile", "forward_plus"]:
		return null
	var anchor: Node3D = spec.node
	if effect.has("components"):
		for record in effect.components.records:
			if record.class_name in ["ParticlePlaybackSpeed", "SetRenderQue"] and effect.components._inside(key, record.key):
				return null
	if _captured_by_effect(anchor, effect.state.nodes, assets.rendertexture_records):
		return null
	var material_key := str(spec.renderer.refs.get(".m_Materials[0]", ""))
	var material: Material = assets.material(material_key)
	if material == null:
		return null
	var emitter := Sparks.instantiate() as GPUParticles3D
	emitter.material_override = material
	emitter.seed = emitter_seed
	emitter.visible = bool(spec.renderer.data.get("m_Enabled", true))
	anchor.add_child(emitter)
	emitter.emitting = true
	return emitter

static func _captured_by_effect(anchor: Node3D, nodes: Dictionary, captures: Array) -> bool:
	for record in captures:
		var owner_key := str(record.refs.get(".m_GameObject", ""))
		if not nodes.has(owner_key):
			continue
		var field := ".ObjectToRender" if record.class_name == "OffScreenRenderFX" else ".m_ObjectToRender"
		var source: Node3D = nodes.get(str(record.refs.get(field, owner_key)))
		if is_instance_valid(source) and (source == anchor or source.is_ancestor_of(anchor)):
			return true
	return false
