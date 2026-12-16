## 开局选兵器（v1.3）
##
## 规则：一整轮挑战只能玩一把兵器，锁到死。进第一关前弹三张卡，
## 选一张就定下这一轮的流派——参照"云顶之弈选海克斯"的做法：
## 三选一、不能反悔、重开才会重新抽。
##
## 为什么放在开局而不是局内升级：局内升级给的是"这把兵器怎么变强"，
## 开局这一下才是"我这轮玩什么"。两者混在一起，玩家会一直在换兵器，
## 构筑永远长不出来。
extends CanvasLayer

signal chose(weapon_id: String)

const CARD_SCENE := "res://ui/weapon_card.gd"
const CARD_W := 300
const CARD_H := 542
const GAP := 26

var _cards: Array[WeaponCard] = []
var _done: bool = false


func open_choose(choices: Array[String]) -> void:
	layer = 45
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = true

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.055, 0.042, 0.032, 0.94)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_theme_constant_override("separation", 10)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var title := _label("择 一 兵 器", UITheme.FS_TITLE, Color(1.0, 0.90, 0.52))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)

	var sub := _label("一整轮只此一件 · 阵亡后重新选择", UITheme.FS_BODY, Color(0.82, 0.76, 0.64))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(sub)

	# 规则的可读性（v1.14）：单兵器法则底下有一条**看不见的补偿**——
	# 锁定本命后经验收入 ×SOLO_XP_MULT（见 player.gd 顶部推导）。
	# 不写出来的后果是玩家只感受到"我只有一根棍子"，感受不到"我长得比别人快"，
	# 于是第一反应是这规则在坑他。数值直接读常量，改倍率时文案自动跟上。
	var rule := _label(
		"单兵器法则：本命兵器经验 ×%.2f　·　练得更深，长得更快" % Player.SOLO_XP_MULT,
		UITheme.FS_HINT, Color(1.0, 0.86, 0.52))
	rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(rule)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", GAP)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(row)

	for wid in choices:
		var card := WeaponCard.new()
		card.setup(wid)
		card.picked.connect(_on_pick)
		row.add_child(card)
		_cards.append(card)

	var hint := _label("点卡面即选定　·　选定后本轮不可更换", UITheme.FS_HINT, Color(0.66, 0.61, 0.52))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(hint)


func _label(text: String, fs: int, col: Color) -> Label:
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", fs)
	lb.add_theme_color_override("font_color", col)
	lb.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	lb.add_theme_constant_override("shadow_offset_y", 2)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lb


func _on_pick(wid: String) -> void:
	# 防连点：第一下就定死，后面的点击一律忽略
	if _done:
		return
	_done = true
	for c in _cards:
		if c.weapon_id != wid:
			c.modulate = Color(0.45, 0.45, 0.45, 0.5)
	Sfx.play_evolve()
	chose.emit(wid)
