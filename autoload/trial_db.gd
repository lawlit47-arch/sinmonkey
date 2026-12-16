## 轮回劫 · 劫数（v1.15）
##
## 解决的问题：无尽模式原来每 5 波自动发一份「轮回祝福」——纯加成的抽奖。
## 长局里玩家一次决策都不用做，"撑到第几波"只由运气和手法决定；
## 而构筑在二三十波就吃满了上限，之后剩下的只有挨打。
##
## 改法：把那一次抽奖换成**三选一**。每张卡自己写着祝福与代价，
## 玩家选的是"这一局我愿意拿什么去换什么"，于是每一段轮回都是一次下注。
## 三张里保底一张纯祝福（无代价）——意义是"不想赌的人永远有地方站"，
## 也是 headless（平衡模拟）里的自动选择口径，保证配平曲线不被赌博污染。
##
## 数据与规则全在本文件里，且是**纯函数**：
##   运行时状态（已选哪几条）放在 main.gd 的 `trials` 里，
##   敌人侧的聚合系数由 enemy_mods() 乘算给出，玩家侧的加成写进
##   player.trial_* 字段、随 recalc_stats() 一起生效。
##   这样"抽卡"和"结算"都不持有状态，content_test 才能直接断言。
extends Node

## 每条劫数：
##   id      — 存进 main.trials 的键，也是结算文案的索引
##   name    — 卡面标题
##   safe    — true 表示纯祝福（无代价），三选一里保底一张
##   boon    — 祝福文案（卡面上半）
##   cost    — 代价文案（卡面下半）；safe 卡为空串
##   color   — 卡框描边色（靠色相区分"赌"与"稳"）
##   self    — 玩家侧加成，键见 player.trial_* 与 _apply_self()
##   enemy   — 敌人侧加成（乘算叠乘），键 hp / dmg / spd
##
## 数值口径：祝福一侧的绝对值刻意与旧的轮回祝福同量级（生命 35%、伤害 8~30%，
## 冷却 6~16%），代价一侧是"把刚刚拿到的那份成长再押出去"：
## 押得越狠，收益越集中在单一路径上。所有条目都是百分比，没有固定数值——
## 无尽模式撑得越久，玩家的基数越大，固定值会被自动稀释成噪声。
##
## 叠加规则（两边刻意不同）：
##   玩家侧 **加法**——两张"+24% / +5% 最大生命"合起来就是 +29%，
##   与卡面直觉一致，玩家能心算自己叠到了什么；
##   敌人侧 **乘法**——两张"敌人生命 +15%"是 ×1.15 ×1.15 = ×1.32，
##   加法会让后期劫数变多之后失去威胁感（10 条才 +150%，乘算是 ×4）。
const TRIALS: Array[Dictionary] = [
	# ---------------- 纯祝福（保底池） ----------------
	{
		"id": "breath", "name": "歇口气", "safe": true,
		"boon": "回复 35% 生命　·　最大生命 +5%",
		"cost": "",
		"color": Color(0.70, 0.95, 0.80),
		"self": {"heal": 0.35, "hp_pct": 0.05},
		"enemy": {},
	},
	{
		"id": "steady_hand", "name": "稳住手", "safe": true,
		"boon": "冷却 -6%",
		"cost": "",
		"color": Color(0.80, 0.88, 1.00),
		"self": {"haste": 0.06},
		"enemy": {},
	},
	{
		"id": "light_feet", "name": "跑得起来", "safe": true,
		"boon": "移速 +6%",
		"cost": "",
		"color": Color(0.75, 0.95, 1.00),
		"self": {"speed": 0.06},
		"enemy": {},
	},
	{
		"id": "clear_mind", "name": "心不散", "safe": true,
		"boon": "煞意回复 +12%",
		"cost": "",
		"color": Color(1.00, 0.86, 0.60),
		"self": {"will": 0.12},
		"enemy": {},
	},

	# ---------------- 代价换收益（赌注池） ----------------
	{
		"id": "blood_moon", "name": "血月", "safe": false,
		"boon": "伤害 +18%",
		"cost": "敌人生命 +15%",
		"color": Color(0.95, 0.45, 0.45),
		"self": {"damage": 0.18},
		"enemy": {"hp": 0.15},
	},
	{
		"id": "iron_bone", "name": "铁骨", "safe": false,
		"boon": "最大生命 +24%",
		"cost": "伤害 -8%",
		"color": Color(0.85, 0.78, 0.55),
		"self": {"hp_pct": 0.24, "damage": -0.08},
		"enemy": {},
	},
	{
		"id": "gale", "name": "疾风", "safe": false,
		"boon": "移速 +14%",
		"cost": "敌人生命 +12%",
		"color": Color(0.60, 0.90, 0.95),
		"self": {"speed": 0.14},
		"enemy": {"hp": 0.12},
	},
	{
		"id": "greed_wolf", "name": "贪狼", "safe": false,
		"boon": "经验 +35%",
		"cost": "敌人伤害 +10%",
		"color": Color(0.95, 0.80, 0.40),
		"self": {"xp": 0.35},
		"enemy": {"dmg": 0.10},
	},
	{
		"id": "mad_fire", "name": "癫火", "safe": false,
		"boon": "冷却 -16%",
		"cost": "敌人伤害 +12%",
		"color": Color(1.00, 0.60, 0.35),
		"self": {"haste": 0.16},
		"enemy": {"dmg": 0.12},
	},
	{
		"id": "staff_oath", "name": "煞誓", "safe": false,
		"boon": "煞意回复 +34%",
		"cost": "移速 -6%",
		"color": Color(1.00, 0.90, 0.50),
		"self": {"will": 0.34, "speed": -0.06},
		"enemy": {},
	},
	{
		"id": "glass", "name": "琉璃", "safe": false,
		"boon": "伤害 +30%",
		"cost": "最大生命 -15%",
		"color": Color(0.80, 0.70, 1.00),
		"self": {"damage": 0.30, "hp_pct": -0.15},
		"enemy": {},
	},
	{
		"id": "all_in", "name": "孤注", "safe": false,
		"boon": "伤害 +12%　·　经验 +20%",
		"cost": "敌人生命 +20%",
		"color": Color(0.95, 0.55, 0.75),
		"self": {"damage": 0.12, "xp": 0.20},
		"enemy": {"hp": 0.20},
	},
	{
		"id": "sleepless", "name": "不眠", "safe": false,
		"boon": "冷却 -10%　·　煞意回复 +16%",
		"cost": "敌人移速 +10%",
		"color": Color(0.65, 0.75, 1.00),
		"self": {"haste": 0.10, "will": 0.16},
		"enemy": {"spd": 0.10},
	},
	# ---------------- 赌注池 · 第二批（v1.17「赌债」）----------------
	# 四个新赌注各占一个此前空着的生态位：
	#   破戒   — 输出上限的对赌（+40% 伤害是全表最狠的一档，代价也是对等的
	#            "你打它重、它打你也重"，而不是间接的血/速惩罚）；
	#   夺命莲 — 唯一以"救命"为祝福的赌注：50% 回复 + 生命上限，换来的是
	#            之后每一只都更扛打——"先活过眼前，把债记到后面"；
	#   借风   — 移速的最高档（+20%），代价挂到敌方伤害上：走位流的极限形态；
	#   双刃   — 冷却的最高档（-20%），代价是敌人提速：节奏赌，快过它们或被追上。
	# 保底池一行未动：headless 自动口径 auto_pick 按保底池轮转，动它会
	# 悄悄改变轮回劫的配平基线（v1.15 复测的中位 19 波就建立在 4 条保底上）。
	{
		"id": "broke_vow", "name": "破戒", "safe": false,
		"boon": "伤害 +40%",
		"cost": "敌人伤害 +15%",
		"color": Color(0.78, 0.30, 0.32),
		"self": {"damage": 0.40},
		"enemy": {"dmg": 0.15},
	},
	{
		"id": "death_lotus", "name": "夺命莲", "safe": false,
		"boon": "回复 50% 生命　·　最大生命 +8%",
		"cost": "敌人生命 +10%",
		"color": Color(0.93, 0.92, 0.84),
		"self": {"heal": 0.50, "hp_pct": 0.08},
		"enemy": {"hp": 0.10},
	},
	{
		"id": "borrow_wind", "name": "借风", "safe": false,
		"boon": "移速 +20%",
		"cost": "敌人伤害 +8%",
		"color": Color(0.55, 0.82, 0.70),
		"self": {"speed": 0.20},
		"enemy": {"dmg": 0.08},
	},
	{
		"id": "twin_edge", "name": "双刃", "safe": false,
		"boon": "冷却 -20%",
		"cost": "敌人移速 +14%",
		"color": Color(0.58, 0.66, 0.66),
		"self": {"haste": 0.20},
		"enemy": {"spd": 0.14},
	},
]


## 按 id 取条目；找不到返回空字典（调用方一律先判空）。
func get_trial(id: String) -> Dictionary:
	for t in TRIALS:
		if String(t.get("id", "")) == id:
			return t
	return {}


func exists(id: String) -> bool:
	return not get_trial(id).is_empty()


func count() -> int:
	return TRIALS.size()


## 取某一池的 id 表。**不要**在这里返回 const 里的字典本身——
## 数组是引用语义，调用方 shuffle 一下就改了全局数据。
func ids_in(safe: bool) -> Array[String]:
	var out: Array[String] = []
	for t in TRIALS:
		if bool(t.get("safe", false)) == safe:
			out.append(String(t.get("id", "")))
	return out


func safe_ids() -> Array[String]:
	return ids_in(true)


func trade_ids() -> Array[String]:
	return ids_in(false)


## 抽三张：**一张保底纯祝福 + 两张赌注**，最后整体洗牌打乱位置。
##
## rng 由调用方传入而不是用全局随机数：balance_sim 要能在同一颗种子下复现
## 一整局，"这次抽到什么"必须是可复现的输入，不能是隐式副作用。
func roll(rng: RandomNumberGenerator, n: int = 3) -> Array[String]:
	var out: Array[String] = []
	var safe := safe_ids()
	var trade := trade_ids()
	if n <= 0:
		return out
	if not safe.is_empty():
		out.append(safe[rng.randi_range(0, safe.size() - 1)])
	# 赌注池洗牌（Fisher-Yates，手写是因为 Array.shuffle() 走全局随机数）
	var bag: Array = trade.duplicate()
	for i in range(bag.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: String = String(bag[i])
		bag[i] = String(bag[j])
		bag[j] = tmp
	for i in range(bag.size()):
		if out.size() >= n:
			break
		out.append(String(bag[i]))
	# 位置洗牌：否则"纯祝福永远在第一张"，玩家五波之后就不会再看另外两张了
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: String = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out


## headless 口径：不弹面板，按固定的"纯祝福"轮转自动选。
##
## 必须是**确定性**的：平衡模拟要把"改动前后同一条曲线"比出来，
## 自动选择一旦随机，测到的差异就分不清是改动还是抽卡运气。
func auto_pick(already: int) -> String:
	var safe := safe_ids()
	if safe.is_empty():
		return ""
	return safe[already % safe.size()]


## 敌人侧聚合系数。**乘算叠乘**：三条"敌人生命 +15%"就是 ×1.52。
## 相加会让后期劫数变多之后失去威胁感（10 条 ×0.15 只有 +150%，
## 而乘算在同样条目下会把血量抬到 ×4）。
func enemy_mods(owned: Array) -> Dictionary:
	var hp := 1.0
	var dmg := 1.0
	var spd := 1.0
	for id in owned:
		var t := get_trial(String(id))
		if t.is_empty():
			continue
		var e: Dictionary = t.get("enemy", {})
		hp *= 1.0 + float(e.get("hp", 0.0))
		dmg *= 1.0 + float(e.get("dmg", 0.0))
		spd *= 1.0 + float(e.get("spd", 0.0))
	return {"hp": hp, "dmg": dmg, "spd": spd}


## 玩家侧生效：把 self 里的百分比写进 player.trial_*，然后重算属性。
##
## ⚠️ 必须先 recalc_stats() 再回血：recalc 里会把 max_hp 变化的那部分
## 补进 health（见 player.recalc_stats 的 old_max 逻辑），顺序反了会
## "先按旧上限回血、再抬上限"，玩家实际拿到的回复量少一截。
## 返回实际回复量（给字幕用；0 表示这张卡没带回血）。
func apply_to_player(p: Player, id: String) -> float:
	var t := get_trial(id)
	if t.is_empty() or p == null or not is_instance_valid(p):
		return 0.0
	var s: Dictionary = t.get("self", {})
	p.trial_hp_pct += float(s.get("hp_pct", 0.0))
	p.trial_damage += float(s.get("damage", 0.0))
	p.trial_speed += float(s.get("speed", 0.0))
	p.trial_haste += float(s.get("haste", 0.0))
	p.trial_will += float(s.get("will", 0.0))
	p.trial_xp += float(s.get("xp", 0.0))
	p.recalc_stats()
	var healed := 0.0
	var frac := float(s.get("heal", 0.0))
	if frac > 0.0:
		var mx := float(p.stat("max_hp"))
		var before := p.health
		p.heal(mx * frac)
		healed = p.health - before
	return healed


## HUD / 结算用的一句话摘要，例如「血月 · 贪狼 · 歇口气」。
func names_of(owned: Array) -> String:
	var parts: Array[String] = []
	for id in owned:
		var t := get_trial(String(id))
		if t.is_empty():
			continue
		parts.append(String(t.get("name", id)))
	return " · ".join(parts)


# ---------------- 数值卡（v1.16）----------------
#
# 图鉴详情页要把一条劫数的数值摊开：卡面写的是"伤害 +18%"，可玩家真正要算的是
# "叠到第五张之后敌人是什么样"。格式化放在这里（数据层）而不是 start_screen，
# 是为了让 content_test 能直接断言"表里每个键都有中文标签"——
# 否则新加一个键（比如以后给劫数加"击退抗性"）会静默地不出现在图鉴里。
const SELF_LABEL: Dictionary = {
	"heal": "立即回复",
	"hp_pct": "最大生命",
	"damage": "伤害",
	"speed": "移速",
	"haste": "冷却缩减",
	"will": "煞意回复",
	"xp": "经验获取",
}

const ENEMY_LABEL: Dictionary = {
	"hp": "敌人生命",
	"dmg": "敌人伤害",
	"spd": "敌人移速",
}


## 把一条劫数的数值摊成两行文本（纯函数）。
## 负值照常显示（"伤害 -8%"）；敌人侧是乘算系数（+0.15 → ×1.15），
## 与 enemy_mods() 的口径一致——两处口径必须一样，否则图鉴会教错算法。
func effect_lines(t: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var selfd: Dictionary = t.get("self", {})
	var parts := PackedStringArray([])
	for k in SELF_LABEL:
		if not selfd.has(k):
			continue
		var v := float(selfd[k]) * 100.0
		if String(k) == "heal":
			parts.append("立即回复 %.0f%% 生命" % v)
		else:
			parts.append("%s %s%.0f%%" % [String(SELF_LABEL[k]), "+" if v >= 0.0 else "", v])
	if parts.size() > 0:
		out.append("自身　" + "　".join(parts))
	var en: Dictionary = t.get("enemy", {})
	var eparts := PackedStringArray([])
	for k in ENEMY_LABEL:
		if not en.has(k):
			continue
		eparts.append("%s ×%.2f" % [String(ENEMY_LABEL[k]), 1.0 + float(en[k])])
	if eparts.size() > 0:
		out.append("对敌　" + "　".join(eparts))
	if out.is_empty():
		out.append("（这一条没有数值加成）")
	return out


## 表里出现、但标签表里没有的数值键。content_test 用它堵"新键静默丢失"。
func unlabeled_keys() -> Array[String]:
	var missing: Array[String] = []
	for t in TRIALS:
		for k in (t.get("self", {}) as Dictionary):
			if not SELF_LABEL.has(String(k)):
				missing.append("%s.self.%s" % [String(t.get("id", "?")), String(k)])
		for k in (t.get("enemy", {}) as Dictionary):
			if not ENEMY_LABEL.has(String(k)):
				missing.append("%s.enemy.%s" % [String(t.get("id", "?")), String(k)])
	return missing


## 自检：表结构的硬约束。给 content_test 直接调用，
## 也让"以后加一条忘了写某字段"在这里就炸，而不是在卡面上开天窗。
func validate() -> Array[String]:
	var errs: Array[String] = []
	var seen := {}
	var safe_n := 0
	var trade_n := 0
	for t in TRIALS:
		var id := String(t.get("id", ""))
		if id == "":
			errs.append("存在没有 id 的条目")
			continue
		if seen.has(id):
			errs.append("id 重复：%s" % id)
		seen[id] = true
		if String(t.get("name", "")) == "":
			errs.append("%s 缺 name" % id)
		if String(t.get("boon", "")) == "":
			errs.append("%s 缺 boon 文案" % id)
		if not (t.get("color") is Color):
			errs.append("%s 缺 color（卡框会退成黑色）" % id)
		if not (t.get("self") is Dictionary):
			errs.append("%s 缺 self 字典" % id)
		if not (t.get("enemy") is Dictionary):
			errs.append("%s 缺 enemy 字典" % id)
		var is_safe := bool(t.get("safe", false))
		if is_safe:
			safe_n += 1
			if String(t.get("cost", "")) != "":
				errs.append("%s 是纯祝福却写了代价文案" % id)
		else:
			trade_n += 1
			if String(t.get("cost", "")) == "":
				errs.append("%s 是赌注卡却没写代价文案" % id)
	# 三选一的结构依赖两个池都非空：没有纯祝福就没人保底，
	# 没有赌注卡就退化成"每 5 波白送一份"，两种都不该悄悄发生。
	if safe_n == 0:
		errs.append("纯祝福池为空")
	if trade_n == 0:
		errs.append("赌注池为空")
	return errs
