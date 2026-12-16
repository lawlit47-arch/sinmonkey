## 选关界面
##
## 玩法改成关卡制之后必须有这一步：两关的难度差了一个量级
## （5 波轻松 vs 20 波要手法），不能让玩家在同一个按钮里盲选。
##
## 解锁规则：前一关通关后才开放下一关（LevelDB.is_unlocked）。
## 未解锁的关卡卡片显示为灰色并禁用，但保留副标题——
## 让玩家看得见"还有这么一关"，形成推进动力。
extends Node2D


func _ready() -> void:
	var ui := CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	_build(ui)


func _build(ui: CanvasLayer) -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.09, 0.070, 0.055, 1.0)   # 暖棕：与木质 UI 同调
	root.add_child(dim)

	# 左上：香蕉币（与主菜单保持同一位置，避免视觉跳变）
	# 技能点也要在这儿显示：它在局内挣、在这里花，是"下一关能变多强"的唯一依据
	# 技能库关停时只显示香蕉币（v1.4）
	var coin_text := ("香蕉币 %d" % GameState.coins) if not GameState.SKILL_LIB_ENABLED \
		else ("香蕉币 %d　　技能点 %d" % [GameState.coins, GameState.skill_points])
	var coin := _mk_label(coin_text, UITheme.FS_NUM)
	coin.set_anchors_preset(Control.PRESET_TOP_LEFT)
	coin.position = Vector2(20, 16)
	coin.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
	root.add_child(coin)

	var back := Button.new()
	back.text = "返回  [Esc]"
	back.custom_minimum_size = Vector2(140, 44)
	back.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	back.position = Vector2(-160, 16)
	back.pressed.connect(_on_back)
	root.add_child(back)

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 20)
	# ⚠️ 铺满全屏的容器默认 MOUSE_FILTER_STOP，会把后面盖住的东西的点击全吞掉。
	# 它是最后加进来的，于是压在「商城」「返回」上面——两个按钮看得见、点不动。
	# 容器只负责排版，一律 IGNORE；它里面的卡片按钮照样能接点击。
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(col)

	var title := _mk_label("选择关卡", UITheme.FS_TITLE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42))
	col.add_child(title)

	# 这一趟的现状（v1.1）：选关页是两关之间唯一的落脚点，
	# 而"这条命还剩多少血、走过第几关"在别处都看不见——
	# 结算页只说这一关，主菜单只说历史最深。
	if GameState.challenge_hp > 0.0 or GameState.challenge_level > 0:
		var walk := _mk_label("这一趟：走到第 %d 关　·　还剩 %d 点气血（不回满）" % [
			maxi(GameState.challenge_level, 1), int(GameState.challenge_hp)
		], 17)
		walk.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		walk.add_theme_color_override("font_color", Color(1.0, 0.78, 0.60))
		col.add_child(walk)

	# 关卡卡片布局：≤3 关时横排（3×360 刚好塞进 1280 宽），
	# 卡片更多时改成 2 列网格 —— 4 张 360 宽的卡片横排是 1518px，
	# 在 1280×720 的视口里会直接把"第四关"挤出屏幕右侧。
	#
	# 卡的高度同样要跟着行数收缩：2 列排 5 张（4 关 + 轮回劫）是 3 行，
	# 3 行 ×208 加上标题与间距会顶穿视口下沿，会被挤压的是最后一行。
	var cards := LevelDB.level_count() + 1  # +1 = 轮回劫
	var grid := GridContainer.new()
	# 5 张卡（4 关 + 轮回劫）时用 2 列 = 3 行，第三行会顶出 720 视口。
	# 3 列 × 360 = 1080，加间距仍能塞进 1280，所以直接排 3 列。
	grid.columns = 3 if cards <= 6 else 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 16)
	# GridContainer 自身不会居中，必须套一层 CenterContainer，
	# 否则 2 列网格会贴着父容器的左边缘
	var center := CenterContainer.new()
	center.add_child(grid)
	col.add_child(center)

	for i in range(LevelDB.level_count()):
		grid.add_child(_mk_card(i, cards))
	grid.add_child(_mk_endless_card(cards))


## 轮回劫卡片：不读 LEVELS，读 LevelDB.level(-1) 的虚拟关卡描述。
## 与正式关卡共用 _mk_card 的样式但不共用逻辑 —— 它没有"共几波"，
## 副标题要给的是历史纪录而不是波数，写在一处会两边都别扭。
func _mk_endless_card(cards: int) -> PanelContainer:
	var d := LevelDB.level(LevelDB.ENDLESS_INDEX)
	var unlocked := LevelDB.is_unlocked(LevelDB.ENDLESS_INDEX)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(360, 240 if cards <= 3 else (208 if cards <= 4 else 176))
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.14, 0.10, 0.18, 0.95) if unlocked else Color(0.08, 0.08, 0.10, 0.85)
	style.set_corner_radius_all(12)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", style)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(v)

	var name_lb := _mk_label(String(d.get("name", "轮回劫")), UITheme.FS_SUB)
	name_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lb.add_theme_color_override("font_color", Color(0.98, 0.82, 1.0) if unlocked else Color(0.5, 0.52, 0.58))
	v.add_child(name_lb)

	var best := GameState.endless_best_wave
	var tag_text: String
	if unlocked:
		tag_text = "[%s]　%s" % [
			String(d.get("tag", "无尽")),
			("最远 %d 波" % best) if best > 0 else "尚无纪录",
		]
	else:
		tag_text = "[%s]　通关第一关后解锁" % String(d.get("tag", "无尽"))
	var tag_lb := _mk_label(tag_text, UITheme.FS_BODY)
	tag_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var tag_col: Color = d.get("tag_color", Color(0.8, 0.8, 0.8))
	tag_lb.add_theme_color_override("font_color", tag_col if unlocked else Color(0.45, 0.47, 0.52))
	v.add_child(tag_lb)

	var sub_lb := _mk_label(String(d.get("sub", "")), UITheme.FS_BODY)
	sub_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lb.custom_minimum_size = Vector2(320, 0)
	sub_lb.add_theme_color_override("font_color", Color(0.80, 0.85, 0.95) if unlocked else Color(0.45, 0.47, 0.52))
	v.add_child(sub_lb)

	v.add_child(_mk_spacer(6))

	var btn := Button.new()
	btn.custom_minimum_size = Vector2(200, 50)
	if unlocked:
		btn.text = "进 入"
		btn.pressed.connect(_on_pick.bind(LevelDB.ENDLESS_INDEX))
	else:
		btn.text = "通关上一关后解锁"
		btn.disabled = true
	v.add_child(btn)
	return panel


func _mk_card(index: int, count: int = 3) -> PanelContainer:
	var d := LevelDB.level(index)
	var unlocked := LevelDB.is_unlocked(index)
	var waves := LevelDB.wave_count(index)

	var panel := PanelContainer.new()
	# 4 关时把卡片压矮一点：2 行 × 240 = 496，加上标题与间距会顶到视口下沿
	panel.custom_minimum_size = Vector2(360, 240 if count <= 3 else 208)
	# v1.2：冷蓝黑 -> 暖木色，与全局皮肤同调。
	# 锁定态靠"更暗 + 无描边"区分，不用换色相——暖色系里再换色相会显得脏。
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.20, 0.15, 0.11, 0.96) if unlocked else Color(0.10, 0.09, 0.08, 0.92)
	style.set_corner_radius_all(12)
	if unlocked:
		style.border_color = Color(0.62, 0.48, 0.26, 0.95)
		style.set_border_width_all(2)
	else:
		style.border_color = Color(0.28, 0.24, 0.20, 0.85)
		style.set_border_width_all(1)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", style)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(v)

	var name_lb := _mk_label(String(d.get("name", "未知道路")), UITheme.FS_SUB)
	name_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lb.add_theme_color_override("font_color", Color(1.0, 0.92, 0.72) if unlocked else Color(0.5, 0.52, 0.58))
	v.add_child(name_lb)

	# 武志（v0.10）：把该关的历史纪录并进 tag 这一行。
	# 不能新增一行——4 关时卡片是 2 列 3 行、总高已经顶到 716/720，
	# 再加一行就会把按钮挤出卡片下沿。所以纪录只能挤进已有的行，
	# 并且要把文本控制在 320px（卡片可用宽）以内，否则一换行又回到同一个问题。
	# 有通关纪录时优先报通关次数：它比"最远第几波"更有分量，
	# 而且通关过的话最远波数必然是满波，说了等于没说。
	var rec_text := ""
	var rec := GameState.get_record(index)
	if not rec.is_empty():
		var cl := int(rec.get("clears", 0))
		rec_text = (" · 通关%d次" % cl) if cl > 0 else (" · 最远%d波" % int(rec.get("wave", 0)))
	var tag_lb := _mk_label("[%s]　共%d波%s" % [String(d.get("tag", "")), waves, rec_text], UITheme.FS_BODY)
	tag_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tag_lb.custom_minimum_size = Vector2(320, 0)
	var tag_col: Color = d.get("tag_color", Color(0.8, 0.8, 0.8))
	tag_lb.add_theme_color_override("font_color", tag_col if unlocked else Color(0.45, 0.47, 0.52))
	v.add_child(tag_lb)

	var sub_lb := _mk_label(String(d.get("sub", "")), UITheme.FS_BODY)
	sub_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lb.custom_minimum_size = Vector2(320, 0)
	sub_lb.add_theme_color_override("font_color", Color(0.80, 0.85, 0.95) if unlocked else Color(0.45, 0.47, 0.52))
	v.add_child(sub_lb)

	v.add_child(_mk_spacer(6))

	var btn := Button.new()
	btn.custom_minimum_size = Vector2(200, 50)
	if unlocked:
		btn.text = "进 入"
		btn.pressed.connect(_on_pick.bind(index))
	else:
		btn.text = "通关上一关后解锁"
		btn.disabled = true
	v.add_child(btn)

	return panel


func _mk_label(text: String, size: int) -> Label:
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", size)
	lb.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	lb.add_theme_constant_override("shadow_offset_y", 2)
	return lb


func _mk_spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func _on_pick(index: int) -> void:
	LevelDB.selected_level = index
	# 从关卡选择进来的一定是常规局：把"本局是签局"的标记摘掉（v1.19）。
	# 不摘的话，玩家求完签没打、退回关卡选择挑一关，会莫名其妙带上签运。
	GameState.clear_daily_run()
	Sfx.play_ui()
	get_tree().change_scene_to_file("res://main.tscn")


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
			_on_back()


func _on_back() -> void:
	Sfx.play_ui()
	get_tree().change_scene_to_file("res://start_screen.tscn")
