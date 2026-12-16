## 升级三选一界面（代码构建 UI）
##
## 卡片信息刻意做到"一眼能读出构筑价值"：
##   稀有度边框 + 标签（套装）色 + 当前等级→下一级
## 支持键盘 1/2/3 快选，以及每局有限次数的重抽。
extends CanvasLayer

signal option_picked

var player_ref: Player = null
var arena_ref: Node2D = null
var rerolls_left: int = 2

var _options: Array[Dictionary] = []
var _cards: Array[Panel] = []
var _card_refs: Array[Dictionary] = []
var _reroll_btn: Button = null
var _title: Label = null


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_roll()


# ================= 构建 =================

func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.070, 0.052, 0.040, 0.84)  # 暖棕：与木质 UI 同调
	root.add_child(dim)

	var column := VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 26)
	root.add_child(column)

	_title = Label.new()
	_title.text = "选择一项强化"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", UITheme.FS_TITLE)
	_title.add_theme_color_override("font_color", Color(1.0, 0.92, 0.5))
	column.add_child(_title)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	column.add_child(row)

	for i in range(3):
		var card := _mk_card(i)
		row.add_child(card)
		_cards.append(card)

	_reroll_btn = Button.new()
	_reroll_btn.text = "重抽（剩余 2）  [R]"
	_reroll_btn.custom_minimum_size = Vector2(200, 40)
	_reroll_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_reroll_btn.pressed.connect(_on_reroll)
	column.add_child(_reroll_btn)


func _mk_card(index: int) -> Panel:
	var card := Panel.new()
	card.custom_minimum_size = Vector2(330, 380)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.gui_input.connect(_on_card_input.bind(index))
	card.mouse_entered.connect(_on_card_hover.bind(index, true))
	card.mouse_exited.connect(_on_card_hover.bind(index, false))

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	var rarity := Label.new()
	rarity.name = "Rarity"
	rarity.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rarity.add_theme_font_size_override("font_size", UITheme.FS_HINT)
	vbox.add_child(rarity)

	# 图标位（v1.9）：色块兜底 + 图标贴图双层。兵器/被动/通灵卡都能从
	# assets/codex/ 拿到现成图标；通用强化（g_*）没有素材，继续显示套装色块。
	var icon_slot := Control.new()
	icon_slot.name = "Icon"
	icon_slot.custom_minimum_size = Vector2(70, 70)
	icon_slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var icon := ColorRect.new()
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_slot.add_child(icon)
	var icon_tex := TextureRect.new()
	icon_tex.name = "IconTex"
	icon_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_slot.add_child(icon_tex)
	vbox.add_child(icon_slot)

	var name_lb := Label.new()
	name_lb.name = "Name"
	name_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lb.add_theme_font_size_override("font_size", UITheme.FS_SUB)
	name_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(name_lb)

	var tag_lb := Label.new()
	tag_lb.name = "Tag"
	tag_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag_lb.add_theme_font_size_override("font_size", UITheme.FS_HINT)
	vbox.add_child(tag_lb)

	var desc := Label.new()
	desc.name = "Desc"
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.add_theme_font_size_override("font_size", UITheme.FS_BODY)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(300, 0)
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(desc)

	# 通灵引子提示（v0.8）：这张心得正是某件"练够了只差一步"的兵器要的那张。
	# 由 UpgradeDB.pending_catalysts() 算出，平时隐藏。
	var awake := Label.new()
	awake.name = "Awaken"
	awake.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	awake.add_theme_font_size_override("font_size", UITheme.FS_HINT)
	awake.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	awake.custom_minimum_size = Vector2(300, 0)
	awake.visible = false
	vbox.add_child(awake)

	var lv := Label.new()
	lv.name = "Level"
	lv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lv.add_theme_font_size_override("font_size", UITheme.FS_HINT)
	lv.add_theme_color_override("font_color", Color(0.75, 0.78, 0.85))
	vbox.add_child(lv)

	var hint := Label.new()
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.text = "按 %d 选择" % (index + 1)
	hint.add_theme_font_size_override("font_size", UITheme.FS_HINT)
	hint.add_theme_color_override("font_color", Color(0.6, 0.64, 0.72))
	vbox.add_child(hint)
	# 直接持有引用：运行时创建的节点不依赖名字查找，更稳也更快
	_card_refs.append({
		"rarity": rarity, "icon": icon, "icon_tex": icon_tex, "name": name_lb,
		"tag": tag_lb, "desc": desc, "level": lv, "awaken": awake,
	})
	return card


## opt -> 图标文件名。兵器卡/通灵卡带 "weapon" 键，被动卡 id 形如 "p_damage"。
func _icon_path_for(opt: Dictionary) -> String:
	match String(opt.get("kind", "")):
		"weapon":
			return "res://assets/codex/weapon_%s.png" % String(opt["weapon"])
		"evolve":
			return "res://assets/codex/awaken_%s.png" % String(opt["weapon"])
		"passive":
			return "res://assets/codex/passive_%s.png" % String(opt["id"])
		_:
			return ""


func icon_tex_rect(refs: Dictionary) -> TextureRect:
	return refs.get("icon_tex") as TextureRect


# ================= 数据 =================

func _roll() -> void:
	if player_ref == null:
		return
	_options = UpgradeDB.roll_options(player_ref.owned, player_ref.level, player_ref.weapon_count(), 3)
	_refresh()


func _refresh() -> void:
	_title.text = "Lv.%d —— 选择一项强化" % player_ref.level if player_ref != null else "选择一项强化"
	for i in range(3):
		var card := _cards[i]
		if i >= _options.size():
			card.visible = false
			continue
		card.visible = true
		var opt := _options[i]
		var refs: Dictionary = _card_refs[i]
		var rarity := refs["rarity"] as Label
		var icon := refs["icon"] as ColorRect
		var name_lb := refs["name"] as Label
		var tag_lb := refs["tag"] as Label
		var desc := refs["desc"] as Label
		var lv := refs["level"] as Label
		var awake := refs["awaken"] as Label
		if rarity == null:
			continue
		if awake != null:
			var for_w := String(opt.get("awaken_for", ""))
			awake.visible = (for_w != "")
			if for_w != "":
				awake.text = "— 通灵引子 · 拿它能唤醒【%s】—" % for_w
				awake.add_theme_color_override("font_color", Color(1.0, 0.84, 0.40))

		var is_evo := bool(opt.get("evolve", false))
		var rname := String(opt["rarity"])
		if is_evo:
			# 通灵不是"史诗"，是另一类奖励：单独给一个金色标签
			rarity.text = "— 兵 器 通 灵 —"
			rarity.add_theme_color_override("font_color", Color(1.0, 0.86, 0.42))
		else:
			rarity.text = "— %s —" % UpgradeDB.RARITY_NAME.get(rname, "普通")
			rarity.add_theme_color_override("font_color", UpgradeDB.RARITY_COLOR.get(rname, Color.WHITE))

		var tag := String(opt["tag"])
		var tag_col := UpgradeDB.tag_color(tag)
		icon.color = tag_col
		# 图标映射（v1.9）：weapon_* / passive_p_* / awaken_* 三族都在 assets/codex/。
		# 找不到贴图时保持色块兜底，两条路径都不会开天窗。
		var tex_path := _icon_path_for(opt)
		var tex := icon_tex_rect(refs)
		if tex != null:
			if tex_path != "" and ResourceLoader.exists(tex_path):
				tex.texture = load(tex_path) as Texture2D
				icon.visible = false
			else:
				tex.texture = null
				icon.visible = true
		name_lb.text = String(opt["title"])
		name_lb.add_theme_color_override("font_color", tag_col)
		var n := int(player_ref.tag_counts.get(tag, 0))
		var tier_hint := ""
		if n < 3:
			tier_hint = "（%d/3 触发套装）" % n
		elif n < 5:
			tier_hint = "（%d/5 触发强化套装）" % n
		else:
			tier_hint = "（套装已满级）"
		tag_lb.text = "%s %s" % [UpgradeDB.tag_name(tag), tier_hint]
		tag_lb.add_theme_color_override("font_color", tag_col)
		desc.text = String(opt["desc"])

		var cur := int(opt["level"])
		if is_evo:
			lv.text = "当前 Lv.%d —— 可通灵" % cur
		elif cur == 0:
			lv.text = "未持有"
		elif int(opt["max_level"]) <= 0:
			# 无限叠加的通用强化（v1.4）：不显示"上限"，否则会写成"上限 0"很怪
			lv.text = "Lv.%d → Lv.%d（可无限叠加）" % [cur, cur + 1]
		else:
			lv.text = "Lv.%d → Lv.%d（上限 %d）" % [cur, cur + 1, int(opt["max_level"])]

		# v1.2：底板从冷蓝黑改成深木色，和全局皮肤的木质按钮/面板同调。
		# 稀有度仍然靠描边颜色区分（白=普通 / 蓝=稀有 / 紫=史诗 / 金=通灵），
		# 这里刻意**不用**主题的木纹底板：卡片要留出位置给稀有度描边，
		# 而贴图样式盒加不了可变色的描边。
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.17, 0.13, 0.09, 0.97)
		sb.border_color = UpgradeDB.RARITY_COLOR.get(rname, Color.WHITE)
		sb.set_border_width_all(3)
		sb.set_corner_radius_all(10)
		card.add_theme_stylebox_override("panel", sb)

	var left := 0
	if player_ref != null:
		left = player_ref.rerolls_left
	_reroll_btn.text = "重抽（剩余 %d）  [R]" % left
	_reroll_btn.disabled = left <= 0


# ================= 交互 =================

func _on_card_hover(_index: int, entered: bool) -> void:
	for c in _cards:
		c.scale = Vector2(1.0, 1.0)
	if entered:
		pass


func _on_card_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_pick(index)


func _on_reroll() -> void:
	if player_ref == null or player_ref.rerolls_left <= 0:
		return
	player_ref.rerolls_left -= 1
	Sfx.play_ui()
	_roll()


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		match k.keycode:
			KEY_1: _pick(0)
			KEY_2: _pick(1)
			KEY_3: _pick(2)
			KEY_R: _on_reroll()


func _pick(index: int) -> void:
	if index < 0 or index >= _options.size():
		return
	var opt := _options[index]
	if player_ref != null:
		player_ref.apply_upgrade(String(opt["id"]))
	Sfx.play_ui()
	option_picked.emit()
	queue_free()
