extends SceneTree
const HUDScene = preload("res://scenes/ui/match_hud.tscn")
const State = preload("res://scripts/presentation/match_hud_state.gd")
const SourceBanners = preload("res://scripts/native_phone_name_banner.gd")

func _initialize(): call_deferred("run")

func baseline(label: Label) -> Vector2:
 return label.global_position + Vector2(0, label.get_theme_font(&"font").get_ascent(label.get_theme_font_size(&"font_size")))

func assert_passthrough(node: Node) -> void:
 if node is Control:
  assert(node.mouse_filter == Control.MOUSE_FILTER_IGNORE)
  assert(node.focus_mode == Control.FOCUS_NONE)
 if node is CanvasItem: assert(node.visibility_layer == 2)
 for child in node.get_children(): assert_passthrough(child)

func run():
 # The HUD runs without a match host, rules, or any game singleton.
 var overlay = CanvasLayer.new()
 overlay.layer = 2
 root.add_child(overlay)
 var fixed = Node2D.new()
 fixed.position = Vector2(200, 0)
 overlay.add_child(fixed)
 var hud = HUDScene.instantiate()
 fixed.add_child(hud)
 var view = State.new()
 hud.apply_state(view)
 assert_passthrough(hud)
 var friendly = hud.get_node("DesktopNames/FriendlyName")
 var opponent = hud.get_node("DesktopNames/OpponentName")
 var friendly_text: Label = friendly.get_node("TextBaseline/Text")
 assert(friendly_text.text == "旅店法师")
 assert(friendly.size == Vector2(112, 33))
 assert(baseline(friendly_text).is_equal_approx(Vector2(207, 832)))
 assert(baseline(opponent.get_node("TextBaseline/Text")).is_equal_approx(Vector2(207, 33)))
 assert(friendly_text.get_theme_font(&"font").resource_path.ends_with("BlizzardGlobal__2407746389514081280.ttf"))
 # Reference names retain the wider plate and original English Belwe face.
 view.friendly_name = "HexFrog"
 view.opponent_name = "Gnomepunter"
 view.names_use_serif = true
 view.wide_nameplates = true
 hud.apply_state(view)
 assert(friendly.size.x == 138)
 assert(friendly.get_node("Background").polygon[2] == Vector2(138, 19))
 assert(friendly_text.get_theme_font(&"font").resource_path.ends_with("Belwe-Bold-official-web.ttf"))
 assert(baseline(friendly_text).is_equal_approx(Vector2(207, 832)))
 view.friendly_name = "中文参考名"
 hud.apply_state(view)
 assert(friendly_text.get_theme_font(&"font").resource_path.ends_with("title.ttf"))
 # All text baselines and panels preserve the former logical-canvas geometry.
 view.toast_visible = true
 view.toast_text = "法力不足"
 view.caption_text = "演示步骤"
 view.tooltip_visible = true
 view.tooltip_title = "冰风雪人"
 view.tooltip_lines = PackedStringArray(["4费  4攻 / 5生命", "CS2_182"])
 view.result_visible = true
 view.result_title = "胜利！"
 hud.apply_state(view)
 await process_frame
 var toast: Label = hud.get_node("ToastBaseline/ToastText")
 var caption: Panel = hud.get_node("Caption")
 var tooltip: Panel = hud.get_node("UnitTooltip")
 var rows: VBoxContainer = tooltip.get_node("TooltipRows")
 assert(toast.visible and toast.text == view.toast_text)
 assert(baseline(toast).is_equal_approx(Vector2(200, 289)))
 assert(toast.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER and toast.size.x == 1600)
 assert(caption.get_rect() == Rect2(390, 12, 820, 40))
 assert(baseline(caption.get_node("TextBaseline/CaptionText")).is_equal_approx(Vector2(590, 39)))
 assert(tooltip.get_rect() == Rect2(1100, 650, 300, 90))
 assert(baseline(tooltip.get_node("TitleBaseline/TooltipTitle")).is_equal_approx(Vector2(1316, 678)))
 assert(rows.get_child_count() == 2)
 assert(baseline(rows.get_child(0).get_node("Text")).is_equal_approx(Vector2(1316, 701)))
 assert(baseline(rows.get_child(1).get_node("Text")).is_equal_approx(Vector2(1316, 723)))
 assert(baseline(hud.get_node("ResultFallback/TitleBaseline/ResultTitle")).is_equal_approx(Vector2(200, 440)))
 assert(baseline(hud.get_node("ResultFallback/HintBaseline/Hint")).is_equal_approx(Vector2(200, 490)))
 assert(caption.get_theme_stylebox(&"panel") is StyleBoxFlat)
 assert(caption.get_theme_stylebox(&"panel").corner_radius_top_left == 12)
 assert(tooltip.get_theme_stylebox(&"panel").border_width_left == 2)
 assert(toast.get_theme_constant(&"shadow_offset_y") == 1)
 # Repeated snapshots reuse row nodes; in-place string-array edits update text.
 var first_line_id = rows.get_child(0).get_instance_id()
 hud.apply_state(view)
 assert(rows.get_child(0).get_instance_id() == first_line_id)
 view.tooltip_lines[0] = "新的描述"
 hud.apply_state(view)
 assert(rows.get_child(0).get_node("Text").text == "新的描述")
 assert(rows.get_child(0).get_instance_id() == first_line_id)
 view.tooltip_lines.resize(1)
 hud.apply_state(view)
 assert(rows.get_child_count() == 1 and tooltip.size.y == 67)
 # Phone artwork keeps the former source adapter and cancels the fixed offset.
 view.desktop_names_visible = false
 view.phone_names_visible = true
 view.phone_name_mode = "mulligan"
 view.canvas_size = Vector2(2000, 900)
 view.presentation_offset = Vector2(200, 0)
 hud.apply_state(view)
 var phone = hud.get_node("PhoneNames")
 var expected = SourceBanners.new()
 expected.prepare(view.phone_name_mode, {"friendly":view.friendly_name,"opponent":view.opponent_name}, view.canvas_size, {"friendly":view.friendly_class,"opponent":view.opponent_class})
 assert(phone.renderer.audit == expected.audit)
 assert(phone.visible and not hud.get_node("DesktopNames").visible)
 assert(phone._draw_offset == Vector2(-200, 0))
 view.phone_name_mode = "gameplay"
 hud.apply_state(view)
 assert(phone.renderer.audit.size() == 1 and phone.renderer.audit[0].kind == "gameplay_opponent")
 view.phone_name_mode = ""
 view.toast_visible = false
 view.tooltip_visible = false
 view.caption_text = ""
 view.result_visible = false
 hud.apply_state(view)
 assert(not phone.visible and not toast.visible and not caption.visible and not tooltip.visible)
 assert(not hud.get_node("ResultFallback").visible)
 assert_passthrough(hud)
 await process_frame
 overlay.free()
 print("MATCH_HUD_PASS standalone typed snapshots, authored panels/fonts/baselines, row reuse, mouse passthrough and phone adapter parity")
 quit()
