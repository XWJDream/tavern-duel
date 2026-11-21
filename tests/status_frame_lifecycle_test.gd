extends "res://tests/mobile_visual_suite.gd"
## Exercise status attachment and material binding through the live game.
## Run the guarded visual suite with the status case.

const MaterialFrame = preload("res://scripts/native_combat_material_frame.gd")

func run_case(test_case: String) -> bool:
 if test_case != "status":return await super.run_case(test_case)
 var unit: Dictionary = game.enemies[0]
 if not check(game.definitions[unit.key].keyword == "嘲讽", "status fixture needs a taunt owner"):return false
 var subject := "unit:%d" % int(unit.id)
 var frozen_id := subject + ":frozen_minion"
 var sleep_id := subject + ":sleep"
 var taunt_id := subject + ":taunt"
 var status: Node = game.native_status
 var audio: Node = status.audio
 var audio_jobs: Array = audio._plan_loading_streams()
 if not check(not audio_jobs.is_empty(), "status source audio is available"):return false
 for job in audio_jobs:
  if not check(audio.manager._streams.has(audio._stream_key(job.clip,job.loop)), "status audio stream is ready before play"):return false
 unit.frozen = true
 unit.summoning_sick = true
 game.hero_frozen[1] = true
 if not await sample_window(80, [15, 79]):return false
 var ids := [frozen_id, sleep_id, taunt_id, "hero:1:frozen_hero"]
 for identity in ids:
  if not check(status.live.has(identity), "missing status " + identity):return false
 var actor: Node3D = game.spatial_scene.pieces[int(unit.id)].actor.root
 var frozen: Dictionary = status.live[frozen_id].effect
 var sleep: Dictionary = status.live[sleep_id].effect
 var hero: Dictionary = status.live["hero:1:frozen_hero"].effect
 var taunt: Dictionary = status.live[taunt_id].effect
 var frozen_frame: MaterialFrame = frozen.state.get(MaterialFrame.STATE_KEY)
 if not check(frozen_frame != null, "frozen materials must bind before drawing"):return false
 for effect in [frozen, sleep, taunt]:
  if not check(effect.projection.global_transform.is_equal_approx(actor.global_transform), "status uses final actor pose"):return false

 unit.hidden = true
 if not await sample_window(2, []):return false
 for effect in [frozen, sleep, taunt]:
  if not check(not effect.container.visible and effect.source_event == "Birth", "hidden owner keeps its active source state"):return false
 unit.hidden = false
 if not await sample_window(2, []):return false
 for effect in [frozen, sleep, taunt]:
  if not check(effect.container.visible and effect.events.any(func(row):return row.event == "source_show_container_enabled"), "show restores the original status"):return false
 if not check(is_same(frozen.state.get(MaterialFrame.STATE_KEY),frozen_frame), "visibility keeps existing material bindings"):return false

 unit.frozen = false
 unit.summoning_sick = false
 game.hero_frozen[1] = false
 if not await sample_window(24, [10]):return false
 for effect in [frozen, sleep, hero]:
  if not check(effect.source_event == "Death", "thaw and wake play the source exit"):return false
 if not check(frozen.state.get(MaterialFrame.STATE_KEY) != frozen_frame, "thaw rebinds materials for new particles"):return false
 if not await sample_window(162, [161]):return false
 for effect in [frozen, sleep, hero]:
  if not check(effect.get("cached_none", false) and not effect.container.visible, "expired status remains cached while the actor lives"):return false

 unit.frozen = true
 unit.summoning_sick = true
 game.hero_frozen[1] = true
 if not await sample_window(8, [7]):return false
 for effect in [frozen, sleep, hero]:
  if not check(effect.source_event == "Birth" and effect.container.visible, "status reapplication reuses the original source instance"):return false

 game._damage({"type":"unit", "unit":unit, "pos":unit.pos}, int(unit.hp))
 game._clear_dead()
 if not await sample_window(16, []):return false
 if not check(status.live.has(taunt_id), "taunt survives the death lead-in"):return false
 if not await sample_window(24, [8, 22]):return false
 var timing: Dictionary = taunt.get("keyword_death", {})
 if not check(taunt.source_event == "Death" and not timing.is_empty(), "taunt enters its authored death state"):return false
 if not check(is_equal_approx(float(timing.due) - float(timing.body_origin), status.KEYWORD_DEATH_DELAY), "taunt keeps the authored keyword delay"):return false
 if game.sound_enabled:
  var played: bool = taunt.events.any(func(row):return row.event=="source_status_audio" and row.dispatch.source_event=="Death" and row.dispatch.status=="dispatched")
  if not check(played, "prepared taunt sound dispatches at the source exit event"):return false
 if not await sample_window(180, [179]):return false
 return check(not status.instances.has(taunt_id), "released actor retires taunt ownership")
