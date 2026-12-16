## 轮回劫 · 劫数三择面板（v1.15）
##
## 每清完 5 波（= 走完一段地域）弹一次：三张卡，选一张，带到这一局终了。
## 版式沿用 upgrade_screen / weapon_select 的做法：全屏压暗 + 居中一行卡，
## 点卡面即选；额外的 1/2/3 快捷键是因为这个面板会在"手还按着 WASD"的时候弹出来，
## 鼠标要离开走位，键位不用。
##
## 为什么不做成"点确认"：这一层决策只有一次，二段确认只是多一次点击。
## （升级三选一也是当场生效，两处交互保持一致。）
extends CanvasLayer

signal chose(trial_id: String)

const CARD_W := 340
const CARD_H := 316
const GAP := 30
const DIM := Color(0.05, 0.04, 0.03, 0.93)

var _cards: Array[Control] = []
var _ids: Array[String] = []
var _done: bool = false


## choices 来自 TrialDB.roll()；round_no 只用于副标题（第几段轮回结束）。
## history 是本局**已经押过**的劫数 id 列表（v1.16）：长局到第三四次三择时，
## 玩家已经不记得自己叠了什么——"我到底押过几张血月"直接决定这一次该不该再赌。
## 做成一行灰字而不是一整块面板：它只是决策的备忘，不该抢三张卡的视线。
func open_choices(choices: Array, round_no: int = 1, history: Array = []) -> void:
	layer = 62  # 高于剧情字幕（60）：面板开着的时候，旧字幕不该隔着压暗层透出来
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = true

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = DIM
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_theme_constant_override("separation", 12)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var title := _label("轮 回 劫 · 劫 数", UITheme.FS_TITLE, Color(1.0, 0.82, 0.92))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)

	var sub := _label(
		"第 %d 段轮回走完了　·　择一，带到这一局终了" % maxi(round_no, 1),
		UITheme.FS_BODY, Color(0.86, 0.78, 0.72))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(sub)

	var ledger := _history_line(history)
	if ledger != "":
		var lg := _label(ledger, UITheme.FS_HINT, Color(0.68, 0.72, 0.66))
		lg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lg.custom_minimum_size = Vector2(CARD_W * 3 + GAP * 2, 0)
		root.add_child(lg)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", GAP)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(row)

	for i in range(choices.size()):
		var id := String(choices[i])
		var card := _make_card(id, i)
		row.add_child(card)
		_cards.append(card)
		_ids.append(id)

	var hint := _label("点卡面即选定　·　也可按 1 / 2 / 3　·　选定后不可反悔",
		UITheme.FS_HINT, Color(0.68, 0.62, 0.56))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(hint)


func _label(text: String, fs: int, col: Color) -> Label:
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", fs)
	lb.add_theme_color_override("font_color", col)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lb


## 本局已押劫数的一行备忘（v1.16）。空列表返回空串，面板就不画这一行——
## 第一次三择不该看见"已押 0 道"这种废话。
## 名字取不到（表改过名）的 id 直接跳过，不显示成生 id：那只会让人更糊涂。
func _history_line(history: Array) -> String:
	if history.is_empty():
		return ""
	var names := PackedStringArray([])
	var bets := 0
	for id in history:
		var t := TrialDB.get_trial(String(id))
		if t.is_empty():
			continue
		names.append(String(t.get("name", id)))
		if not bool(t.get("safe", false)):
			bets += 1
	if names.is_empty():
		return ""
	return "已押 %d 道：%s　·　其中赌注 %d" % [names.size(), "、".join(names), bets]


func _make_card(id: String, index: int) -> Control:
	var t := TrialDB.get_trial(id)
	var col: Color = t.get("color", Color(0.8, 0.8, 0.8))
	var is_safe := bool(t.get("safe", false))

	var card := Control.new()
	card.custom_minimum_size = Vector2(CARD_W, CARD_H)
	card.size = Vector2(CARD_W, CARD_H)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.set_meta("trial_id", id)
	card.set_meta("trial_index", index)

	var panel := Panel.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _card_box(col, false))
	card.add_child(panel)

	# 顶部色带：扫一眼就能认出"这张是赌注还是保底"。纯祝福用青绿，赌注用各自色相。
	var band := ColorRect.new()
	band.color = col
	band.position = Vector2(2, 2)
	band.size = Vector2(CARD_W - 4, 6)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(band)

	var box := VBoxContainer.new()
	box.position = Vector2(22, 20)
	box.size = Vector2(CARD_W - 44, CARD_H - 40)
	box.add_theme_constant_override("separation", 10)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(box)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)

	var name_lb := _label(String(t.get("name", id)), UITheme.FS_SUB, Color(1.0, 0.95, 0.86))
	name_lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_lb)

	var badge := _label("%d" % (index + 1), UITheme.FS_HINT, Color(0.12, 0.09, 0.06))
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var badge_bg := Panel.new()
	badge_bg.custom_minimum_size = Vector2(24, 22)
	badge_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(col.r, col.g, col.b, 0.85)
	bsb.set_corner_radius_all(5)
	badge_bg.add_theme_stylebox_override("panel", bsb)
	badge_bg.add_child(badge)
	badge.set_anchors_preset(Control.PRESET_FULL_RECT)
	head.add_child(badge_bg)

	# 祝福：绿色系，"我拿到什么"
	var boon := _label(String(t.get("boon", "")), UITheme.FS_BODY, Color(0.72, 0.98, 0.76))
	boon.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	boon.custom_minimum_size = Vector2(CARD_W - 44, 66)
	box.add_child(boon)

	# 分隔线
	var sep := ColorRect.new()
	sep.color = Color(1, 1, 1, 0.10)
	sep.custom_minimum_size = Vector2(CARD_W - 44, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(sep)

	# 代价：红系，"我要付什么"；纯祝福卡换成一行灰字"不必付账"，
	# 而不是留白——留白会被读成"漏写了代价"
	var cost_text := String(t.get("cost", ""))
	var cost_col := Color(1.0, 0.62, 0.55)
	if cost_text == "":
		cost_text = "不必付账"
		cost_col = Color(0.62, 0.72, 0.66)
	var cost := _label(
		("代价 · " + cost_text) if String(t.get("cost", "")) != "" else cost_text,
		UITheme.FS_BODY, cost_col)
	cost.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cost.custom_minimum_size = Vector2(CARD_W - 44, 56)
	box.add_child(cost)

	var foot := _label("保底 · 不赌也行" if is_safe else "赌一张",
		UITheme.FS_HINT, Color(0.66, 0.62, 0.56))
	box.add_child(foot)

	card.gui_input.connect(_on_card_input.bind(id))
	card.mouse_entered.connect(_on_hover.bind(card, panel, col, true))
	card.mouse_exited.connect(_on_hover.bind(card, panel, col, false))
	return card


func _card_box(col: Color, hovered: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.082, 0.070, 0.97) if not hovered else Color(0.15, 0.12, 0.10, 0.98)
	sb.border_color = Color(col.r, col.g, col.b, 0.95 if hovered else 0.55)
	sb.set_border_width_all(3 if hovered else 2)
	sb.set_corner_radius_all(10)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 10
	return sb


func _on_hover(_card: Control, panel: Panel, col: Color, on: bool) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	panel.add_theme_stylebox_override("panel", _card_box(col, on))


func _on_card_input(event: InputEvent, id: String) -> void:
	if _done:
		return
	# GDScript 没有流式类型收窄：必须显式先转再读 .pressed，
	# 直接在 InputEvent 基类上取 pressed 会是解析期错误。
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		_commit(id)


func _input(event: InputEvent) -> void:
	# 面板是暂停态（process_mode = ALWAYS），所以键盘要自己收。
	# 只认数字键，不吃 Esc —— 这一层没有"取消"，按 Esc 什么也不该发生。
	if _done or not visible:
		return
	var ev := event as InputEventKey
	if ev == null or not ev.pressed or ev.echo:
		return
	var idx := -1
	match ev.keycode:
		KEY_1, KEY_KP_1:
			idx = 0
		KEY_2, KEY_KP_2:
			idx = 1
		KEY_3, KEY_KP_3:
			idx = 2
	if idx < 0 or idx >= _ids.size():
		return
	get_viewport().set_input_as_handled()
	_commit(_ids[idx])


func _commit(id: String) -> void:
	if _done:
		return
	_done = true
	chose.emit(id)
