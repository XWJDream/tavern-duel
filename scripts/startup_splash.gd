extends CanvasLayer

enum Stage { LAUNCH, CARDS, BOARD, EFFECTS, OPENING, REVEAL }

const TIP_DELAY := 3.0
const TIP_PERIOD := 4.5
const TIP_FADE := 0.35
const TIPS := [
	"换牌时，可以先看看手里的低费牌。",
	"酒馆规矩：先亮牌，再吹牛。",
	"拖出一张牌，看看棋盘上可以把它放在哪里。",
	"炉火还旺，下一位对手已经就座。",
]

@onready var status: Label = %Status
@onready var progress: ProgressBar = %Progress
@onready var retry: Button = %Retry
@onready var tip: Label = %Tip
@onready var hearth: ColorRect = %Hearth
@onready var backdrop: TextureRect = $Backdrop

var _started_ms := 0
var _start_draw := 0


func _ready() -> void:
	backdrop.resized.connect(_align_hearth)
	visibility_changed.connect(_reset_motion)
	_align_hearth()
	_reset_motion()


func _reset_motion() -> void:
	_started_ms = Time.get_ticks_msec()
	_start_draw = Engine.get_frames_drawn()
	hearth.hide()
	tip.hide()
	set_process(visible and DisplayServer.get_name() != "headless")

func reset_progress() -> void:
	progress.value = 0.0


func _align_hearth() -> void:
	var art_size := backdrop.texture.get_size()
	var cover := maxf(backdrop.size.x / art_size.x, backdrop.size.y / art_size.y)
	var drawn_size := art_size * cover
	var art_origin := (backdrop.size - drawn_size) * 0.5
	# UV bounds surrounding the hearth at the right edge of the illustration.
	hearth.position = art_origin + drawn_size * Vector2(0.79, 0.32)
	hearth.size = drawn_size * Vector2(0.24, 0.42)


func _process(_delta: float) -> void:
	if Engine.get_frames_drawn() > _start_draw:
		hearth.show()
	var age := (Time.get_ticks_msec() - _started_ms) / 1000.0 - TIP_DELAY
	if age < 0.0:
		return
	var next_tip: String = TIPS[int(age / TIP_PERIOD) % TIPS.size()]
	if tip.text != next_tip:
		tip.text = next_tip
	var in_period := fposmod(age, TIP_PERIOD)
	tip.self_modulate.a = minf(smoothstep(0.0, TIP_FADE, in_period), smoothstep(0.0, TIP_FADE, TIP_PERIOD - in_period))
	tip.show()


func show_stage(stage: Stage, completed: int = 0, total: int = 0, detail: String = "") -> void:
	var caption := detail
	if caption.is_empty():
		match stage:
			Stage.LAUNCH: caption = "正在打开酒馆"
			Stage.CARDS: caption = "准备卡牌"
			Stage.BOARD: caption = "布置棋盘"
			Stage.EFFECTS: caption = "准备特效"
			Stage.OPENING: caption = "准备开局"
			Stage.REVEAL: caption = "进入对局"
	if total > 0:
		caption += "  ·  %d / %d" % [clampi(completed, 0, total), total]
	else:
		caption += "…"
	if status.text != caption:
		status.text = caption
	var stage_progress := float(stage) + (clampf(float(completed) / total, 0.0, 1.0) if total > 0 else 0.0)
	progress.value = maxf(progress.value, stage_progress)
	progress.show()
	if retry.visible:
		retry.hide()
		_reset_motion()


func show_launch_error() -> void:
	status.text = "无法加载对局，请重试。"
	progress.hide()
	tip.hide()
	set_process(false)
	retry.show()
