extends "res://scripts/native_combat_particles.gd"
## Death's SetVisibilityRecursiveAction enables initially disabled renderers,
## including source subemitters. Visibility is a runtime property, not new art.
const DeathDustSource = preload("res://scripts/death_gpu_dust.gd")
const DUST_SYSTEMS := [
 "cab-69c88b234dfa427e02d1fcee9337ae34:7283147473601640249",
 "cab-69c88b234dfa427e02d1fcee9337ae34:7268518858211735353",
 "cab-69c88b234dfa427e02d1fcee9337ae34:6210706160768137017",
 "cab-69c88b234dfa427e02d1fcee9337ae34:-662331077976180935",
]

func _new_subemitter(spec: Dictionary, event_type: int) -> Node3D:
 if event_type == 2 and is_instance_valid(spec.get("gpu_death_dust")) and spec.system.key in DUST_SYSTEMS:
  return DeathDustSource.new()
 return super._new_subemitter(spec, event_type)

func setup(spec: Dictionary,assets,parent_root: Node3D,seed_value: int) -> void:
 var instance: Dictionary=spec.duplicate()
 instance.renderer=spec.renderer.duplicate(true)
 if is_instance_valid(spec.node) and spec.node.has_meta("source_renderer_enabled"):
  instance.renderer.data.m_Enabled=bool(spec.node.get_meta("source_renderer_enabled"))
 super.setup(instance,assets,parent_root,seed_value)

func _uses_standard_sampling() -> bool:
 # This adapter changes setup visibility only. Further subclasses keep the
 # conservative integration path in case they override sampling.
 return get_script().get_base_script()==preload("res://scripts/native_combat_particles.gd")

func _instance_source_data(record: Dictionary, assets) -> Dictionary:
 if _uses_standard_sampling() and assets.has_method("particle_source_data"):
  return assets.particle_source_data(record)
 return super._instance_source_data(record,assets)
