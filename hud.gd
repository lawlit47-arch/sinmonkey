## 战斗 HUD：全部用代码构建，避免手写 .tscn 出错
##
## 信息层级：
##   左上  生命
##   顶部  波次进度（本关还剩几波 —— 波次制下这是玩家最关心的数字）
##         时间 / 等级 / 击杀
##   右上  标签（套装）进度 —— 让玩家看得见构筑
##   底部  煞意槽（核心机制，放在视觉中心）+ 经验条
##   左下  已持有武器与等级
extends CanvasLayer

var player: Player = null
var arena: Node2D = null

var _hp_bar: ProgressBar = null
var _hp_label: Label = null
var _wave_label: Label = null
var _wave_sub: Label = null
var _time_label: Label = null
var _level_label: Label = null
var _kill_label: Label = null
var _xp_bar: ProgressBar = null
var _will_bar: ProgressBar = null
var _will_label: Label = null
var _weapon_box: HBoxContainer = null
var _tag_box: VBoxContainer = null
var _boss_panel: VBoxContainer = null
var _boss_bar: ProgressBar = null
var _boss_name: Label = null
var _weapon_cells: Dictionary = {}
var _tag_labels: Dictionary = {}


func _ready() -> void:
	layer = 10
	_build()
	# 触屏模式（v1.10）：摇杆占左下角，兵器格必须让位到左上，否则两者叠在一起。
	var tp := get_node_or_null("/root/TouchControls")
	if tp != null and tp.has_signal("active_changed"):
		tp.connect("active_changed", _on_touch_mode)
		_on_touch_mode(bool(tp.call("is_active")))


## 触屏模式下兵器格让到左上（生命条下方）。
## ⚠️ 这里必须直接写 offset，不能用 position：_build 阶段父容器还是 0 尺寸，
## `position = (16, -120)` 恰好等于锚点偏移，能落到左下；但**运行中**再调
## set_position，偏移会把"锚点 × 当前父尺寸"一起算进去，
## 写 (16, -120) 实际会落到屏幕上沿之外（坑 #1 的镜像面，GPU 探针抓到的）。
func _on_touch_mode(on: bool) -> void:
	if _weapon_box == null:
		return
	var box := _weapon_box
	if on:
		box.set_anchors_preset(Control.PRESET_TOP_LEFT)
		box.offset_left = 16
		box.offset_top = 92
	else:
		box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		box.offset_left = 16
		box.offset_top = -120


func setup(p: Player, a: Node2D) -> void:
	player = p
	arena = a
	if player == null:
		return
	player.health_changed.connect(_on_health)
	player.xp_changed.connect(_on_xp)
	player.will_changed.connect(_on_will)
	player.kills_changed.connect(_on_kills)
	player.stats_changed.connect(_on_stats)
	_on_health(player.health, player.stat("max_hp"))
	_on_xp(player.xp, player.xp_to_next, player.level)
	_on_will(player.will)
	rebuild_weapons()
	rebuild_tags()


# ================= 构建 =================

func _build() -> void:
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	# ---- 左上：生命 ----
	var hp_panel := VBoxContainer.new()
	hp_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	hp_panel.position = Vector2(16, 14)
	hp_panel.add_theme_constant_override("separation", 3)
	root.add_child(hp_panel)
	_hp_label = _mk_label("生命 110 / 110", UITheme.FS_HINT)
	hp_panel.add_child(_hp_label)
	_hp_bar = _mk_bar(Vector2(280, 18), "ProgressBar")
	hp_panel.add_child(_hp_bar)

	# ---- 顶部中央：波次（主）+ 时间 / 等级 / 击杀 ----
	# 波次制下"还剩几波"是玩家最关心的数字，所以给它最大的字号并放在最前。
	var wave_row := HBoxContainer.new()
	wave_row.set_anchors_preset(Control.PRESET_CENTER_TOP)
	wave_row.position = Vector2(-150, 10)
	wave_row.add_theme_constant_override("separation", 10)
	wave_row.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(wave_row)
	_wave_label = _mk_label("第 1 / 5 波", UITheme.FS_TITLE)
	wave_row.add_child(_wave_label)
	_wave_sub = _mk_label("准备", UITheme.FS_BODY)
	_wave_sub.add_theme_color_override("font_color", Color(0.75, 0.82, 0.95))
	wave_row.add_child(_wave_sub)

	var top := HBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top.position = Vector2(-200, 52)
	top.add_theme_constant_override("separation", 22)
	root.add_child(top)
	_time_label = _mk_label("00:00", UITheme.FS_NUM)
	top.add_child(_time_label)
	_level_label = _mk_label("Lv.1", UITheme.FS_NUM)
	top.add_child(_level_label)
	_kill_label = _mk_label("击杀 0", UITheme.FS_BODY)
	top.add_child(_kill_label)

	# ---- 右上：标签套装 ----
	_tag_box = VBoxContainer.new()
	_tag_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_tag_box.position = Vector2(-190, 14)
	_tag_box.alignment = BoxContainer.ALIGNMENT_END
	_tag_box.add_theme_constant_override("separation", 2)
	root.add_child(_tag_box)

	# ---- 左下：武器 ----
	_weapon_box = HBoxContainer.new()
	_weapon_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_weapon_box.position = Vector2(16, -120)
	_weapon_box.add_theme_constant_override("separation", 10)
	root.add_child(_weapon_box)

	# ---- 底部：煞意槽 + 经验条 ----
	var will_panel := VBoxContainer.new()
	will_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	will_panel.position = Vector2(-230, -70)
	will_panel.add_theme_constant_override("separation", 4)
	root.add_child(will_panel)
	_will_label = _mk_label("煞意", UITheme.FS_BODY)
	will_panel.add_child(_will_label)
	_will_bar = _mk_bar(Vector2(460, 22), "WillBar")
	will_panel.add_child(_will_bar)

	_xp_bar = _mk_bar(Vector2(0, 0), "XpBar")
	# 必须用 BOTTOM_WIDE：anchor_top 为 1.0 时 offset_top=-26 才是「距底部 26px」。
	# 若用 FULL_RECT（anchor_top=0.0），offset_top=-26 会被算到屏幕顶部之上，
	# 导致经验条高度膨胀到 740，几乎铺满屏幕并遮住整个画面。
	_xp_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_xp_bar.offset_left = 16
	_xp_bar.offset_right = -16
	_xp_bar.offset_top = -26
	_xp_bar.offset_bottom = -6
	root.add_child(_xp_bar)

	# ---- Boss 血条（顶部中央偏下） ----
	_boss_panel = VBoxContainer.new()
	_boss_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_panel.position = Vector2(-180, 62)
	_boss_panel.add_theme_constant_override("separation", 3)
	_boss_panel.visible = false
	root.add_child(_boss_panel)
	_boss_name = _mk_label("精英", UITheme.FS_BODY)
	_boss_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_panel.add_child(_boss_name)
	_boss_bar = _mk_bar(Vector2(360, 16), "ProgressBar")
	_boss_panel.add_child(_boss_bar)


func _mk_label(text: String, size: int) -> Label:
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", size)
	lb.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	lb.add_theme_constant_override("shadow_offset_x", 2)
	lb.add_theme_constant_override("shadow_offset_y", 2)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lb


## 血条/经验条/煞意条。
##
## v1.2：改成走主题的九宫格贴图（木框 + 圆头填充），不再用 fill_color 纯色矩形——
## 纯色矩形在满屏像素素材里显得像没做完的调试条。
## 颜色靠 theme_type_variation 区分：ProgressBar=红（生命）、XpBar=蓝、WillBar=金。
## ⚠️ 不再 add_theme_color_override：颜色覆盖会压掉主题的贴图样式，等于白换。
func _mk_bar(size: Vector2, variation: String) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 0.0
	bar.show_percentage = false
	bar.custom_minimum_size = size
	bar.size = size
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.theme_type_variation = variation
	return bar


# ================= 刷新 =================

func _process(_delta: float) -> void:
	if arena != null:
		_time_label.text = GameState.format_time(float(arena.get("elapsed_time")))
		_update_wave()
	_update_boss()


func _update_wave() -> void:
	var idx := int(arena.get("wave_index"))
	var total := int(arena.get("wave_total"))
	var state := String(arena.get("wave_state"))
	var no_total := LevelDB.is_endless(int(arena.get("level_index")))
	if no_total:
		# 轮回劫：显示当前所在的那一段地域，让"又转回来了"这件事看得见
		_wave_label.text = "第 %d 波 · %s" % [idx + 1, LevelDB.endless_realm_name(idx)]
		# 劫数（v1.15）：已经押上的条数要常驻可见——它是"这一局为什么变难"的
		# 直接解释。只报数量不报名字：名字在字幕里说过一次，反复念会刷屏。
		var tr: Array = arena.get("trials") if arena.get("trials") != null else []
		if tr.size() > 0:
			_wave_label.text += " · 劫 %d" % tr.size()
	else:
		_wave_label.text = "第 %d / %d 波" % [idx + 1, maxi(total, 1)]
	match state:
		"spawning":
			_wave_sub.text = "敌人涌入中"
			_wave_sub.add_theme_color_override("font_color", Color(1.0, 0.72, 0.55))
		"clearing":
			_wave_sub.text = "剩余 %d" % int(arena.call("remaining_this_wave"))
			_wave_sub.add_theme_color_override("font_color", Color(0.9, 0.92, 1.0))
		"intermission":
			_wave_sub.text = "下一波准备中"
			_wave_sub.add_theme_color_override("font_color", Color(0.6, 0.95, 0.7))
		_:
			_wave_sub.text = ""


func _on_health(cur: float, maximum: float) -> void:
	_hp_label.text = "生命 %d / %d" % [int(round(cur)), int(round(maximum))]
	_hp_bar.max_value = maxf(1.0, maximum)
	_hp_bar.value = cur


func _on_xp(cur: int, to_next: int, lv: int) -> void:
	_xp_bar.max_value = maxf(1.0, float(to_next))
	_xp_bar.value = float(cur)
	_level_label.text = "Lv.%d" % lv


func _on_will(value: float) -> void:
	_will_bar.value = value
	if value >= 100.0:
		_will_label.text = "煞意已满 —— 按 E 解放阴丹"
		_will_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.45))
	elif value > 0.0:
		_will_label.text = "煞意 %d%%（停手会衰减，打中人才涨）" % int(value)
		_will_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.40))
	else:
		_will_label.text = "煞意 0% —— 打中敌人才能唤醒它"
		_will_label.add_theme_color_override("font_color", Color(0.65, 0.72, 0.85))


func _on_kills(count: int) -> void:
	_kill_label.text = "击杀 %d" % count


func _on_stats() -> void:
	rebuild_tags()
	rebuild_weapons()
	if player != null:
		_on_health(player.health, player.stat("max_hp"))


func rebuild_weapons() -> void:
	if _weapon_box == null or player == null:
		return
	for c in _weapon_box.get_children():
		_weapon_box.remove_child(c)
		c.queue_free()
	_weapon_cells.clear()
	for key in player.owned:
		var id := String(key)
		if not id.begins_with("w_"):
			continue
		var wid := id.substr(2)
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 2)
		# 图标位（v1.9）：真正用上 assets/codex/ 的兵器图标（64×64 统一底板），
		# 8.25 起素材就躺在盘上，界面里一直只显示套装色块。
		# 图标缺失时退回色块——同一套代码不挑素材。
		var slot := Control.new()
		slot.custom_minimum_size = Vector2(46, 46)
		slot.size = Vector2(46, 46)
		var icon := ColorRect.new()
		icon.set_anchors_preset(Control.PRESET_FULL_RECT)
		icon.color = UpgradeDB.tag_color(UpgradeDB.weapon_tag(wid))
		slot.add_child(icon)
		var icon_tex := "res://assets/codex/weapon_%s.png" % wid
		if ResourceLoader.exists(icon_tex):
			var tex := TextureRect.new()
			tex.texture = load(icon_tex) as Texture2D
			tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tex.set_anchors_preset(Control.PRESET_FULL_RECT)
			tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slot.add_child(tex)
			icon.visible = false  # 有图标就不用色块兜底
		cell.add_child(slot)
		# 通灵（v0.7）：格子名字后面挂一个「通」，不必另外占一格
		var wname := UpgradeDB.weapon_name(wid)
		if int(player.owned.get("e_" + wid, 0)) > 0:
			wname += "·通"
		# ⚠️ 微字 10px 是文档化例外（见 ui_theme.gd）：46px 格内 13px 会串行
		var name_lb := _mk_label(wname, 10)
		name_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(name_lb)
		var lv_lb := _mk_label("Lv.%d" % int(player.owned[key]), 12)
		lv_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(lv_lb)
		# 通灵进度角标（v0.8「明路」）：兵器格直接写出"离通灵还差什么"。
		# v0.7 里这个条件只存在于图鉴，玩家在局中看不到，
		# 于是最常见的挫败是"练到 Lv.7 却永远等不到那张心得"——
		# 他甚至不知道自己只差一张卡。等级不到 3 级时不显示，避免开局就一堆字。
		var hint := _evolve_hint(wid, int(player.owned[key]))
		if hint != "":
			var evo_lb := _mk_label(hint, 9)
			evo_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			evo_lb.add_theme_color_override("font_color", _evolve_hint_color(wid, int(player.owned[key])))
			cell.add_child(evo_lb)
		_weapon_box.add_child(cell)


## 兵器格下方的通灵提示文案。已通灵 / 等级达标 / 还差等级 三态。
func _evolve_hint(wid: String, lv: int) -> String:
	var req := UpgradeDB.evolve_req(wid)
	if req <= 0:
		return ""
	if int(player.owned.get(UpgradeDB.evolve_id(wid), 0)) > 0:
		return "已通灵"
	if lv >= req:
		if int(player.owned.get(UpgradeDB.evolve_catalyst(wid), 0)) >= 1:
			return "可通灵"
		return "缺 " + UpgradeDB.evolve_catalyst_name(wid)
	if lv >= 3:
		return "通 %d/%d" % [lv, req]
	return ""


func _evolve_hint_color(wid: String, lv: int) -> Color:
	if int(player.owned.get(UpgradeDB.evolve_id(wid), 0)) > 0:
		return Color(1.0, 0.86, 0.42)
	if lv >= UpgradeDB.evolve_req(wid):
		return Color(1.0, 0.86, 0.42)
	return Color(0.74, 0.78, 0.88)


func rebuild_tags() -> void:
	if _tag_box == null or player == null:
		return
	for c in _tag_box.get_children():
		_tag_box.remove_child(c)
		c.queue_free()
	_tag_labels.clear()
	for tag in UpgradeDB.TAGS:
		var n := int(player.tag_counts.get(tag, 0))
		if n <= 0:
			continue
		var lb := _mk_label("%s %d" % [UpgradeDB.tag_name(String(tag)), n], UITheme.FS_HINT)
		lb.add_theme_color_override("font_color", UpgradeDB.tag_color(String(tag)))
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_tag_box.add_child(lb)
		_tag_labels[tag] = lb


## 精英与 Boss 都走这块血条。名字按 type_id 查表，不再写死具体敌人名。
func _update_boss() -> void:
	var boss: Enemy = null
	for e in Enemy.get_active():
		if (e.is_boss or e.is_elite) and not e.is_dead:
			boss = e
			break
	if boss == null:
		_boss_panel.visible = false
		return
	_boss_panel.visible = true
	_boss_bar.value = clampf(boss.health / boss.max_health, 0.0, 1.0) * 100.0
	# 二阶段把形态名挂在血条上（v1.12）：玩家不需要记"它变了"，
	# 但需要知道"现在这一套是新的"——否则会以为是自己的输出掉下去了。
	# 用 has_method 而不是直接调：动态方法名拼错不报编译错（坑 #4）。
	var nm := _enemy_display_name(boss.type_id)
	if boss.phase >= 2 and boss.has_method("phase2_name"):
		nm = "%s · %s" % [nm, String(boss.phase2_name())]
	_boss_name.text = nm


## 名字按 LoreDB 查表，不再写死几个 id ——
## 第四关新增的三个精英／Boss 曾经全部掉到"精英"这个兜底名字上，
## 玩家打了半天不知道打的是什么。
func _enemy_display_name(type_id: String) -> String:
	var info: Dictionary = LoreDB.enemy_info().get(type_id, {})
	if not info.is_empty():
		return String(info.get("name", type_id))
	match type_id:
		"golem": return "煞傀"
		"warden": return "搜捕队长"
		"yeti": return "黑风煞主"
		_: return "精英"
