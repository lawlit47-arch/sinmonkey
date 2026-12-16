## 剧情字幕：战斗中淡入淡出的一段叙事文本
##
## 设计约束：
##   1. 绝不暂停游戏 —— 幸存者类玩法里，剧情一停手就等于送人头。
##      所以这里只做"飘在画面上的字"，不抢输入、不抢焦点。
##   2. 全程 mouse_filter = IGNORE，避免挡住玩家的鼠标点击（升级界面）。
##   3. 播完自动 queue_free，不留节点；同一时刻只保留一条字幕，
##      新章节来了就直接覆盖旧内容并重置计时（Boss 章节优先于时间章节）。
extends CanvasLayer

const FADE_IN: float = 0.42
const FADE_OUT: float = 0.85
const HOLD_PER_LINE: float = 1.5
const MIN_HOLD: float = 2.6

var _panel: PanelContainer = null
var _title: Label = null
var _body: Label = null
var _age: float = 0.0
var _hold: float = 0.0
var _total: float = 0.0
var _closing: bool = false


func _ready() -> void:
	layer = 60
	_build()
	# 开场先透明，由 _process 统一推淡入，避免第一帧闪一下满亮度
	_panel.modulate.a = 0.0


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_panel = PanelContainer.new()
	# 竖直方向放在偏上 38% 处：既不在正中央挡住角色，
	# 也避开底部羁绊槽与左下武器栏这两块高频注视区。
	_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_panel.position = Vector2(-430, 150)
	_panel.custom_minimum_size = Vector2(860, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.05, 0.09, 0.72)
	style.set_corner_radius_all(10)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 14
	style.content_margin_bottom = 16
	_panel.add_theme_stylebox_override("panel", style)
	root.add_child(_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(col)

	_title = _mk_label("", UITheme.FS_SUB)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_title)

	_body = _mk_label("", UITheme.FS_BODY)
	_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size = Vector2(800, 0)
	col.add_child(_body)


func _mk_label(text: String, size: int) -> Label:
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", size)
	lb.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	lb.add_theme_constant_override("shadow_offset_y", 2)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lb


## 播放一段章节。data 至少要有 title / lines 两个键。
func play(data: Dictionary) -> void:
	if data.is_empty():
		return
	var lines: Array = data.get("lines", [])
	if lines.size() == 0:
		return
	_title.text = String(data.get("title", ""))
	var col: Color = data.get("color", Color(1.0, 0.9, 0.6))
	_title.add_theme_color_override("font_color", col)
	_body.text = "\n".join(PackedStringArray(lines))
	_body.add_theme_color_override("font_color", Color(0.92, 0.94, 0.98))
	_age = 0.0
	_closing = false
	# 读得快的人给 1.5 秒/行，长文本自动延长停留时间
	_hold = maxf(MIN_HOLD, float(lines.size()) * HOLD_PER_LINE)
	_total = FADE_IN + _hold + FADE_OUT


func _process(delta: float) -> void:
	if _total <= 0.0:
		return
	_age += delta
	var a := 1.0
	if _age < FADE_IN:
		a = _age / FADE_IN
	elif _age < FADE_IN + _hold:
		a = 1.0
	elif _age < _total:
		a = 1.0 - (_age - FADE_IN - _hold) / FADE_OUT
	else:
		queue_free()
		return
	_panel.modulate.a = clampf(a, 0.0, 1.0)
