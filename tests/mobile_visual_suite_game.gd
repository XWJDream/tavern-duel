extends "res://tests/windows_renderer_benchmark_game.gd"
var fixed_button_clock:=false
## Deterministic seat/deck through the same production startup entry point.
func start_match(mode: String = "practice", seat: int = -1, match_seed: int = -1):
 if mode == "normal" and match_seed < 0:
  super.start_match(mode, 1, 3001)
 else:
  super.start_match(mode, seat, match_seed)

func _create_opening_presentation()->Node:
 var opening_source:=super._create_opening_presentation()
 opening_source.cosmetic.seed=9419
 return opening_source

func _process(delta):
 if fixed_button_clock and is_instance_valid(native_turn_ui):native_turn_ui._process(1.0/60.0)
 # The production opening owns independent cosmetic RNGs. Seed them before
 # its first advance; seeding only the global/match RNG cannot align particles
 # or highlight phases across renderers. Keep production counts and solvers.
 if flow != null and is_instance_valid(flow.visuals.source_opening):
  var weld:Node=flow.visuals.source_opening.weld
  if is_instance_valid(weld) and not weld.has_meta("visual_test_seeded"):
   weld.rng.seed=9420
   weld.set_meta("visual_test_seeded",true)
 super._process(delta)
