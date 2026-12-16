## 今日一签（v1.19，autoload 节点名 DailyDB）
##
## 解决的问题：
##   四关打完、修行录也摸到边之后，玩家回到主菜单就只剩"再打一遍"——
##   同样的关卡、同样的签运，连抽卡序列都在脑内可预测。局外没有任何
##   "今天和昨天不一样"的东西，也就没有"今天再来看一眼"的理由。
##
## 改法：把局外的一天变成**一支签**。每天一支，签上写着三件事：
##   1. 签诗（四句，纯文本，师父口吻的谜面）；
##   2. 今日该走哪一关（签文定路，玩家不能挑）；
##   3. 今日的运（一到两张劫数：一张保佑、一两张代价）。
## 同一支签对所有人（同一台机器同一天）都一样，过了午夜自动换签。
##
## 为什么签运直接复用劫数（TrialDB）而不另开一张数值表：
##   · 劫数表已经是**冷却/伤害/生命/移速/经验**这几个维度的完整刻度，
##     再写一张"今日加成表"必然与之重复，日后两边会慢慢调歪；
##   · 复用同一套 `apply_to_player()` / `enemy_mods()` 管线，意味着
##     玩家侧加法、敌人侧乘算的口径与轮回劫完全一致，玩家不用学新规则；
##   · 也意味着本轮**没有引入任何新数值**——四关配平的基线一行未动。
##
## 本文件是纯函数：
##   `sign_of(day_key)` 只读表，不持有状态；运行期状态（今天求过没有、
##   最好成绩）在 GameState 的 daily_* 字段里。这样 content_test 能给
##   任意日期直接断言，不必依赖真实系统时间。
extends Node

## 签的等级：只影响颜色与"这一签有多难"的提示，不影响判定。
const GRADES: Array[String] = ["上上", "上吉", "中平", "下下"]

const GRADE_COLOR: Dictionary = {
	"上上": Color(1.00, 0.86, 0.46),
	"上吉": Color(0.72, 0.94, 0.74),
	"中平": Color(0.76, 0.84, 0.98),
	"下下": Color(0.96, 0.62, 0.58),
}

## 等级 → 一句人话（签面上紧跟签号那一行）。
const GRADE_HINT: Dictionary = {
	"上上": "无代价，白得一样好处",
	"上吉": "一份好处，一样小亏",
	"中平": "好处与亏空一样重",
	"下下": "没有好处，只有代价——撑过去就是本事",
}

## 签表。字段：
##   id     — 稳定键（不进存档，但测试与日志要用；改名等于换签）
##   name   — 签名（两到三字，签筒上刻的那种）
##   grade  — GRADES 里的一个
##   poem   — 四句签诗，用 \n 分行（签面上逐行居中）
##   note   — 解签（师父的一句话，说人话版）
##   level  — 今日走哪一关（LevelDB.LEVELS 的下标，0 起）
##   boons  — 白给的好处（TrialDB 保底池 id，可空）
##   costs  — 今日的代价（TrialDB 赌注池 id，可空）
##
## 配比原则：
##   第一关给"上上/上吉"——它是教学关，签不该在那里刁难人；
##   第二、三关混上吉与中平，第二关留一支下下（它是全游戏的死亡率主战场，
##   一支薄签正好当"今天别来了"的提示）；
##   第四关三支全是硬签（上吉/中平/下下），终章不该有白送的日子。
##   下下签只有三支，且都放在"玩家已经赢过一次"的关卡上。
##
## ⚠️ 下下签的硬规则（是实测出来的，不是想当然）：
##   **绝不叠两条"敌方侧"代价**。敌人侧的 hp / dmg / spd 是乘算的，
##   两条同时压上去就是 ×1.15 ×1.14 ≈ ×1.31，而第四关的伤害本来就贴着玩家的
##   承受上限——第一版「无相」写的是「破戒 + 双刃」（敌人伤害 +15%、移速 +14%），
##   八轮模拟里 7 轮死在第二到第六波（0/7 通关，基线是 50%），整支签等于关闭了这一天。
##   现在的形状是「一支敌方代价 + 一支自身代价」：玩家手里拿到刀
##   （伤害 / 冷却 / 煞意），代价压在血或移速上——薄，但不是死。
const SIGNS: Array[Dictionary] = [
	{
		"id": "q_coal", "name": "石中火", "grade": "上上", "level": 0,
		"poem": "石中藏火不用催，\n一星落地便成堆。\n今日莫嫌炉火小，\n护住心口这口气。",
		"note": "老头说：「先活着，火自己会旺。」",
		"boons": ["breath"], "costs": [],
	},
	{
		"id": "q_snow", "name": "雪霁", "grade": "上吉", "level": 0,
		"poem": "雪停山静日初长，\n云破天开一线光。\n脚下轻快好赶路，\n只是雪里的东西更硬。",
		"note": "老头说：「走得快是好事，别撞上去。」",
		"boons": ["light_feet"], "costs": ["gale"],
	},
	{
		"id": "q_woodman", "name": "樵夫引", "grade": "上吉", "level": 0,
		"poem": "樵夫遥指前山坳，\n柴多米少路又窄。\n手快才过得这道，\n慢人一步就要挨。",
		"note": "老头说：「砍柴的都知道，快半拍就够了。」",
		"boons": ["steady_hand"], "costs": ["mad_fire"],
	},
	{
		"id": "q_bridge", "name": "独木桥", "grade": "上吉", "level": 1,
		"poem": "一木横涧不敢停，\n水声如雷脚下听。\n呼吸要匀心要稳，\n过了桥那头，个个都硬。",
		"note": "老头说：「桥不会塌，塌的是你我的心。」",
		"boons": ["breath"], "costs": ["iron_bone"],
	},
	{
		"id": "q_corridor", "name": "回廊", "grade": "中平", "level": 1,
		"poem": "长廊百转不见头，\n灯在尽头忽明灭。\n心若不散步步稳，\n只是后头的东西不肯等。",
		"note": "老头说：「它们比你急，你就赢了。」",
		"boons": ["clear_mind"], "costs": ["sleepless"],
	},
	{
		"id": "q_bell", "name": "夜半钟", "grade": "下下", "level": 1,
		"poem": "夜半钟声敲三下，\n一下一声不留人。\n莫问此签何太薄，\n薄签也渡有心人。",
		"note": "老头说：「今天没有便宜占。想走，就凭本事走。」",
		"boons": [], "costs": ["glass", "borrow_wind"],
	},
	{
		"id": "q_climb", "name": "踏山", "grade": "上吉", "level": 1,
		"poem": "踏雪上山莫回头，\n回头只见脚印深。\n脚步轻的人先到，\n山上那窝狼也饿得凶。",
		"note": "老头说：「狼饿，你也饿。看谁先咬到。」",
		"boons": ["light_feet"], "costs": ["greed_wolf"],
	},
	{
		"id": "q_gate", "name": "天门开", "grade": "上吉", "level": 2,
		"poem": "天门一线开在顶，\n阶前白骨无人扫。\n心头不散手便稳，\n只是血色今朝格外浓。",
		"note": "老头说：「上头那位，今天心情不好。」",
		"boons": ["clear_mind"], "costs": ["blood_moon"],
	},
	{
		"id": "q_cloud", "name": "锁云", "grade": "中平", "level": 2,
		"poem": "云锁重楼不见天，\n一层压着一层黑。\n喘得过这口气去，\n换来的是满山铁甲。",
		"note": "老头说：「你活着，它们就变厚。公平得很。」",
		"boons": ["breath"], "costs": ["all_in"],
	},
	{
		"id": "q_sword", "name": "剑气", "grade": "上吉", "level": 2,
		"poem": "剑气横空不用磨，\n一出鞘便要见红。\n手稳心狠方使得，\n只是它也咬你一口。",
		"note": "老头说：「越利的刀，越会反着咬人。」",
		"boons": ["steady_hand"], "costs": ["broke_vow"],
	},
	{
		"id": "q_broken", "name": "断桥", "grade": "下下", "level": 2,
		"poem": "桥断在对岸三丈，\n底下黑水没个底。\n今日脚上要生根，\n一步踏空便是归。",
		"note": "老头说：「今天腿要沉，别想着跑。」",
		"boons": [], "costs": ["twin_edge", "glass"],
	},
	{
		"id": "q_lamp", "name": "引魂灯", "grade": "上吉", "level": 3,
		"poem": "幽明一盏照黄泉，\n灯下人影子最长。\n心里不散眼就明，\n只是这一路，都在赌。",
		"note": "老头说：「灯照得到路，照不到人心。」",
		"boons": ["clear_mind"], "costs": ["death_lotus"],
	},
	{
		"id": "q_ghostgate", "name": "鬼门", "grade": "中平", "level": 3,
		"poem": "鬼门关前风打转，\n过关的人不带伤。\n一口真气撑到底，\n只是这火，烧得比昨儿旺。",
		"note": "老头说：「往前走，别回头看那扇门。」",
		"boons": ["breath"], "costs": ["mad_fire"],
	},
	{
		"id": "q_formless", "name": "无相", "grade": "下下", "level": 3,
		"poem": "无面无相亦无名，\n它看你时你不知。\n今日签上什么都没写，\n这一趟，全凭你自己。",
		"note": "老头说：「签是空的。空签最难求。」",
		"boons": [], "costs": ["broke_vow", "staff_oath"],
	},
]


## 连续求签天数的新值（纯函数，v1.19）。
##
## 三条规则：
##   · 今天已经求过 → 不变（同一天再怎么点也不加）；
##   · 上一次求签是**昨天** → +1；
##   · 其余情况（断过、从没求过、日期算不出来）→ 1。
##
## 抽成纯函数是因为它唯一没法在测试里"等一天"的逻辑：
## 真跑的话要等三个自然日，跑不了；写成纯函数就能把
## "昨天 / 前天 / 断档 / 首次"四种情形在 content_test 里一次断言完。
func next_streak(last_day: String, today: String, streak: int) -> int:
	if last_day == today:
		return maxi(streak, 1)
	if last_day != "" and last_day == prev_day(today):
		return maxi(streak, 0) + 1
	return 1


## 某一天是不是"今天"。抽出来是为了让 start_daily / record_daily
## 都用同一个判据——两处各写一遍 Time.get_date_string_from_system()，
## 就有可能在午夜那千分之一秒里判出两个不同的"今天"。
func is_today(day_key: String) -> bool:
	return day_key != "" and day_key == today_key()


func count() -> int:
	return SIGNS.size()


## 今天的日期键（本地时区，"2026-11-25"）。
##
## 用本地日期而不是 UTC：玩家的"今天"是他墙上的日历，
## 用 UTC 会让东八区的玩家在早上八点换签——那不是"每天一支"。
func today_key() -> String:
	return Time.get_date_string_from_system()


## 日期键 → 自 1970-01-01 起的天数（UTC 口径，只用于取模与"昨天"）。
## 非法输入返回 -1，调用方一律先用 sign_of() 的返回是否为空判错。
func day_index(day_key: String) -> int:
	var parts := day_key.split("-")
	if parts.size() != 3:
		return -1
	var y := int(parts[0])
	var m := int(parts[1])
	var d := int(parts[2])
	if y < 1970 or m < 1 or m > 12 or d < 1 or d > 31:
		return -1
	# 用引擎自己的换算，不手写闰年表：Time 是唯一权威，
	# 而且它同时解决"月份天数"与"跨年"两件事。
	var unix := Time.get_unix_time_from_datetime_dict({
		"year": y, "month": m, "day": d,
		"hour": 12, "minute": 0, "second": 0,
	})
	# 取 12:00 而不是 00:00：Time 的换算按 UTC，用正午算天数
	# 可以避免"某些时区/夏令时把 00:00 算到前一天"这类边界误差。
	return int(floor(unix / 86400.0))


## 前一天的日期键。算不出来返回空串（调用方当"断了记录"处理）。
func prev_day(day_key: String) -> String:
	var idx := day_index(day_key)
	if idx < 0:
		return ""
	var unix := float(idx - 1) * 86400.0 + 43200.0
	var dt := Time.get_datetime_dict_from_unix_time(int(unix))
	return "%04d-%02d-%02d" % [int(dt["year"]), int(dt["month"]), int(dt["day"])]


## 某一天的签。**取模而不是随机**：同一天永远同一支，
## 换签只发生在午夜；也不用 RNG，于是"今天是什么签"在测试里可复现。
func sign_of(day_key: String) -> Dictionary:
	var idx := day_index(day_key)
	if idx < 0 or SIGNS.is_empty():
		return {}
	return SIGNS[idx % SIGNS.size()]


## 签在签筒里的位置（0 起）；-1 表示这天没有签。
## 签号"第 N 签"由它 +1 得到，不写死在表里——重排签表时签号自动跟着走。
func position_of(day_key: String) -> int:
	var idx := day_index(day_key)
	if idx < 0 or SIGNS.is_empty():
		return -1
	return idx % SIGNS.size()


func sign_by_id(id: String) -> Dictionary:
	for s in SIGNS:
		if String(s.get("id", "")) == id:
			return s
	return {}


## 一签要施加的劫数 id，顺序 = 先祝福后代价（字幕按这个顺序念）。
func trial_ids(sign: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for id in (sign.get("boons", []) as Array):
		out.append(String(id))
	for id in (sign.get("costs", []) as Array):
		out.append(String(id))
	return out


func poem_lines(sign: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for line in String(sign.get("poem", "")).split("\n"):
		if String(line).strip_edges() != "":
			out.append(String(line))
	return out


func grade_color(sign: Dictionary) -> Color:
	return GRADE_COLOR.get(String(sign.get("grade", "")), Color(0.85, 0.85, 0.85))


## 签面标题：「第三签 · 樵夫引」
func title_of(sign: Dictionary, pos: int) -> String:
	return "第%s签 · %s" % [_cn_number(pos + 1), String(sign.get("name", "无名"))]


## 1–99 的中文数字。签号最多用到十几，不做更大范围是为了不引一堆分支——
## 真超了就退回阿拉伯数字，宁可难看也不要算错。
const _CN_DIGITS: Array[String] = ["零", "一", "二", "三", "四", "五", "六", "七", "八", "九"]


func _cn_number(n: int) -> String:
	if n <= 0 or n >= 100:
		return str(n)
	if n < 10:
		return _CN_DIGITS[n]
	var tens := n / 10
	var ones := n % 10
	var head := "十" if tens == 1 else _CN_DIGITS[tens] + "十"
	return head if ones == 0 else head + _CN_DIGITS[ones]


## 自检：表结构的硬约束。给 content_test 直接调用。
##
## 这里最要紧的两条是：
##   · boons 里的 id 必须真的是**保底池**的、costs 里的必须是**赌注池**的——
##     写反了不会报错，只会让"下下签白送好处"这种荒谬情形静默发生；
##   · 每支签至少要有一条劫数。全靠"什么也没有"的签等于没有签。
func validate() -> Array[String]:
	var errs: Array[String] = []
	var seen := {}
	var used: Dictionary = {}
	for i in range(SIGNS.size()):
		var s: Dictionary = SIGNS[i]
		var id := String(s.get("id", ""))
		if id == "":
			errs.append("第 %d 支签没有 id" % (i + 1))
			continue
		if seen.has(id):
			errs.append("签 id 重复：%s" % id)
		seen[id] = true
		if String(s.get("name", "")) == "":
			errs.append("%s 缺 name" % id)
		if not GRADES.has(String(s.get("grade", ""))):
			errs.append("%s 的等级「%s」不在 GRADES 里" % [id, String(s.get("grade", ""))])
		if poem_lines(s).size() != 4:
			errs.append("%s 的签诗必须是四句（实际 %d 句）" % [id, poem_lines(s).size()])
		if String(s.get("note", "")) == "":
			errs.append("%s 缺解签（note）" % id)
		var lv := int(s.get("level", -1))
		if lv < 0 or lv >= LevelDB.level_count():
			errs.append("%s 的关卡下标 %d 越界（共 %d 关）" % [id, lv, LevelDB.level_count()])
		var boons: Array = s.get("boons", [])
		var costs: Array = s.get("costs", [])
		if boons.is_empty() and costs.is_empty():
			errs.append("%s 一条劫数都没有（空签等于没签）" % id)
		for bid in boons:
			var t := TrialDB.get_trial(String(bid))
			if t.is_empty():
				errs.append("%s 的祝福 id「%s」不在劫数表里" % [id, String(bid)])
			elif not bool(t.get("safe", false)):
				errs.append("%s 把赌注卡「%s」写成了祝福（祝福只能取保底池）" % [id, String(bid)])
		for cid in costs:
			var t2 := TrialDB.get_trial(String(cid))
			if t2.is_empty():
				errs.append("%s 的代价 id「%s」不在劫数表里" % [id, String(cid)])
			elif bool(t2.get("safe", false)):
				errs.append("%s 把保底卡「%s」写成了代价（代价只能取赌注池）" % [id, String(cid)])
		# 同一签里不许重复施加同一条劫数：玩家侧是加法，重复会让数值翻倍而不报错
		var bag: Array = trial_ids(s)
		var dedup := {}
		for tid in bag:
			if dedup.has(String(tid)):
				errs.append("%s 重复施加了「%s」" % [id, String(tid)])
			dedup[String(tid)] = true
		used["%d|%s|%s" % [lv, "、".join(boons), "、".join(costs)]] = true
	# 十四支签全部撞在同一个组合上就没有"每天不一样"可言了（不致命，但值得记一笔）
	if SIGNS.size() > 1 and used.size() < SIGNS.size():
		errs.append("有签的劫数组合完全重复（%d 支签只有 %d 种组合）"
			% [SIGNS.size(), used.size()])
	return errs
