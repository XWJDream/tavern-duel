extends Control
## Fixed match UI. Apply view snapshots after the scene is ready; no game/rules dependency.
const State = preload("res://scripts/presentation/match_hud_state.gd")
const TooltipLine = preload("res://scenes/ui/match_hud_tooltip_line.tscn")
@export var latin_name_font: Font
@export var title_name_font: Font
@export var tooltip_base_height := 44.0
@export var tooltip_height_per_line := 23.0
@onready var _toast: Label = %ToastText
@onready var _caption: Panel = %Caption
@onready var _caption_text: Label = %CaptionText
@onready var _tooltip: Panel = %UnitTooltip
@onready var _tooltip_title: Label = %TooltipTitle
@onready var _tooltip_rows: VBoxContainer = %TooltipRows
@onready var _result: Control = %ResultFallback
@onready var _result_title: Label = %ResultTitle
@onready var _names: Control = %DesktopNames
@onready var _friendly = %FriendlyName
@onready var _opponent = %OpponentName
@onready var phone_names = %PhoneNames
var _lines := PackedStringArray()
var _line_labels: Array[Label] = []

func apply_state(view: State) -> void:
 _toast.visible = view.toast_visible
 _set_text(_toast, view.toast_text)
 _caption.visible = not view.caption_text.is_empty()
 _set_text(_caption_text, view.caption_text)
 _tooltip.visible = view.tooltip_visible
 if view.tooltip_visible:
  _set_text(_tooltip_title, view.tooltip_title)
  if view.tooltip_lines != _lines: _set_tooltip_lines(view.tooltip_lines)
 _result.visible = view.result_visible
 _set_text(_result_title, view.result_title)
 _names.visible = view.desktop_names_visible
 _friendly.apply_name(view.friendly_name, _name_font(view.friendly_name, view.names_use_serif), view.wide_nameplates)
 _opponent.apply_name(view.opponent_name, _name_font(view.opponent_name, view.names_use_serif), view.wide_nameplates)
 phone_names.apply_state(view)

func _set_text(label: Label, value: String) -> void:
 if label.text != value: label.text = value

func _name_font(value: String, serif: bool) -> Font:
 if not serif: return get_theme_default_font()
 var selected := latin_name_font if value.to_utf8_buffer().size() == value.length() else title_name_font
 return selected if selected != null else get_theme_default_font()

func _set_tooltip_lines(lines: PackedStringArray) -> void:
 _lines = lines.duplicate()
 while _line_labels.size() > lines.size():
  var label: Label = _line_labels.pop_back()
  var row: Control = label.get_parent()
  _tooltip_rows.remove_child(row)
  row.queue_free()
 for i in lines.size():
  if i >= _line_labels.size():
   var row: Control = TooltipLine.instantiate()
   _tooltip_rows.add_child(row)
   _line_labels.append(row.get_node("Text"))
  _set_text(_line_labels[i], lines[i])
 _tooltip.size.y = tooltip_base_height + lines.size() * tooltip_height_per_line
