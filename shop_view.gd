## 商城列表的**唯一**实现（v1.0）
##
## 主菜单的商城页、以及结算页/选关页弹出的商城浮层，都调这里。
## 为什么抽出来：这两处内容必须完全一致（价格、排序、禁用条件），
## 复制一份的话，改价格或改解锁规则时必然漏掉一边——
## 表现是"主菜单能买、结算页买不了"，而且不会报错。
class_name ShopView
extends RefCounted

## 商城面板底板是 panel_dark.png，实测平均色 (160,110,57) 橙棕。
## 原来的浅蓝白字压上去只有 2.49:1（WCAG AA 要 4.5:1），几乎读不出来。
## 改用深棕系墨色：靠明度分四档保持层级，不换色相，每档都 ≥4.5:1。
const INK_SECTION := Color(0.12, 0.08, 0.04)
const INK_MAIN := Color(0.17, 0.12, 0.07)
const INK_SUB := Color(0.30, 0.20, 0.10)
const INK_HINT := Color(0.40, 0.16, 0.05)


## 顶部那一行状态文字
static func header_text() -> String:
	return "技能点 %d　　香蕉币 %d　　香蕉 %d 根（局内按 Q 吃）　　已解锁 %d 张" % [
		GameState.skill_points, GameState.coins, GameState.bananas, GameState.unlocked_count()
	]


static func _label(text: String, size: int, color: Color = INK_MAIN) -> Label:
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", size)
	lb.add_theme_color_override("font_color", color)
	# 13~15px 小字在任何阴影下都会糊边（黑阴影压暗、浅阴影发灰），
	# 亮底 + 深字本身对比度已够，直接关掉阴影换取锐利边缘。
	lb.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	return lb


static func _section(text: String) -> Label:
	var lb := _label(text, UITheme.FS_BODY, INK_SECTION)
	lb.custom_minimum_size = Vector2(0, 28)
	return lb


## 把整张商店列表填进 rows。
##
## on_unlock(card_id, price) / on_buy(meta_key) 由调用方决定买完之后做什么
## （通常是重填列表 + 刷新顶部文字），这里不碰业务。
static func fill(rows: VBoxContainer, on_unlock: Callable, on_buy: Callable,
		card_limit: int = 8) -> void:
	for c in rows.get_children():
		rows.remove_child(c)
		c.queue_free()

	# ---- 卡牌解锁（技能点）----
	rows.add_child(_section("── 卡牌解锁（技能点，解锁后才会在对局升级里出现）"))

	var locked: Array[Dictionary] = []
	for up in UpgradeDB.UPGRADES:
		var id := String(up["id"])
		if GameState.is_card_unlocked(id):
			continue
		locked.append(up)
	# 便宜的排前面：先让玩家买到"立刻能用的东西"，而不是盯着最贵的一张干攒
	locked.sort_custom(func(a, b) -> bool:
		return UpgradeDB.card_price(String(a["id"])) < UpgradeDB.card_price(String(b["id"])))

	if locked.is_empty():
		rows.add_child(_label("全部卡牌都已解锁。", UITheme.FS_BODY, INK_SUB))
	var shown := 0
	var rest := locked.size()
	for up in locked:
		if card_limit > 0 and shown >= card_limit:
			break
		shown += 1
		rest -= 1
		var id := String(up["id"])
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 12)
		rows.add_child(row)

		var info := _label("%s\n%s" % [UpgradeDB.card_name(id), UpgradeDB.card_desc(id)], UITheme.FS_HINT,
			INK_MAIN)
		info.custom_minimum_size = Vector2(590, 0)
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(info)

		var price := UpgradeDB.card_price(id)
		var btn := Button.new()
		btn.text = "%d 技能点" % price
		btn.custom_minimum_size = Vector2(136, 40)
		btn.disabled = GameState.skill_points < price
		btn.pressed.connect(func() -> void: on_unlock.call(id, price))
		row.add_child(btn)

	if rest > 0:
		rows.add_child(_label("还有 %d 张更贵的卡：买掉上面任意一张，它就会顶上来。" % rest, UITheme.FS_HINT, INK_SUB))

	# ---- 永久强化（香蕉币）----
	# 小标题必须把"清的是余额、不是等级"说全：
	# 单命规则下倒下会清空香蕉币余额，而这两级成长是花钱买来的永久项。
	# 只写"死亡不清"会被读成"香蕉币也不清"，玩家于是攒着不花，
	# 结果一倒下什么都没剩下——这是 v1.0 落地后最容易被误读的一条规则。
	rows.add_child(_section("── 永久强化（花香蕉币买下即永久；倒下时清的是余额，不是已买的等级）"))
	rows.add_child(_label("提示：倒下会清空香蕉币余额，攒着不如现在就换成强化。", UITheme.FS_HINT,
		INK_HINT))
	for d in GameState.META_DEFS:
		var key := String(d["key"])
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 12)
		rows.add_child(row)

		var info := _label("%s  Lv.%d/%d　%s" % [
			String(d["name"]), GameState.meta_level(key), int(d["max"]), String(d["desc"])
		], 14, INK_MAIN)
		info.custom_minimum_size = Vector2(590, 0)
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(info)

		var btn := Button.new()
		var cost := GameState.meta_cost(key)
		if cost < 0:
			btn.text = "已满级"
			btn.disabled = true
		else:
			btn.text = "%d 香蕉币" % cost
			btn.disabled = not GameState.can_buy(key)
		btn.custom_minimum_size = Vector2(136, 40)
		btn.pressed.connect(func() -> void: on_buy.call(key))
		row.add_child(btn)
