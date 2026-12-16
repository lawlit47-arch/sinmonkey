## 全局游戏状态：香蕉币、局外永久成长、存档读写
##
## 作为 autoload 单例存在（节点名 GameState）。
## 局外成长用 ConfigFile 存在 user://wuwu_save.cfg，
## 保证玩家关掉游戏后进度仍在。
extends Node

const SAVE_PATH := "user://wuwu_save.cfg"

## 实际使用的存档路径。
##
## 为什么要把它做成变量（默认指向 SAVE_PATH）：回归测试需要验证"落盘本身"
## （unlock_codex / record_endless 都会调 save_game），而只要它写的是真实路径，
## 测试数据就会进玩家的存档——且不可还原，因为下次测试会把脏数据当成
## "还原前的状态"再写一遍。实测 [endless] 排行榜被写成 5 条一模一样的
## "16|160.0|106|26"。测试期间只要把这里指到临时文件即可，测完删掉。
var save_path: String = SAVE_PATH
const SECTION_PROGRESS := "progress"
const SECTION_META := "meta"
const SECTION_FLAGS := "flags"
const SECTION_SETTINGS := "settings"
const SECTION_CODEX := "codex"
const SECTION_ENDLESS := "endless"
const SECTION_DEEDS := "deeds"
const SECTION_RECORDS := "records"
const SECTION_CHALLENGE := "challenge"
const SECTION_DAILY := "daily"

## 武志（v0.10）纪录项。
##
## 演武录记的是**单局**成绩，回答"这一局哪儿输的"；武志记的是**跨局**最佳，
## 回答"我比上次打得更好了吗"。后者是长期驱动——没有它，玩家打完一局
## 只知道"这局死了"，不知道自己在进步还是原地踏步。
##
## 六项全部是**同关可比**的量：跨关比 DPS 毫无意义（第一关 43–79、
## 第四关 281–2347），但同一关的两次 DPS 可以直接比。dir=1 越大越好，
## dir=-1 越小越好（挨打与险境）。
const RECORD_METRICS: Array[Dictionary] = [
	{"key": "wave", "name": "最远波数", "dir": 1, "fmt": "int"},
	{"key": "kills", "name": "最多击杀", "dir": 1, "fmt": "int"},
	{"key": "dps", "name": "每秒输出", "dir": 1, "fmt": "int"},
	{"key": "lives", "name": "挨打最轻", "dir": -1, "fmt": "f2"},
	{"key": "danger", "name": "最少险境", "dir": -1, "fmt": "pct"},
	{"key": "streak", "name": "最长连杀", "dir": 1, "fmt": "int"},
]

## 纪录哨兵：dir=-1 的项（挨打/险境）用 -1 表示"尚无纪录"。
## 这两项本身不可能为负，所以 -1 不会出现歧义；
## 不用 INF 是因为 ConfigFile 对 inf 的序列化在版本间不一致。
const NO_RECORD: float = -1.0
## 轮回劫在武志里的 key。不与关卡索引共用命名空间——
## 否则加一关就会把无尽纪录挤到别的槽位上。
const RECORD_ENDLESS_KEY := "endless"

## 局内／界面设置项。每一项都是"玩家能立刻感知"的开关，
## 不做画质分级那种抽象选项——设置页要能在局外一眼看懂。
##   sfx        音效总开关
##   shake      屏幕震动（关掉能显著缓解 3D 眩晕）
##   dmgtext    伤害飘字（关掉画面更干净，但少了打击反馈）
##   joystick   虚拟摇杆（手柄／触屏）
const SETTING_DEFS: Array[Dictionary] = [
	{"key": "sfx", "name": "音效", "desc": "开启全部程序化音效", "default": true},
	{"key": "music", "name": "音乐", "desc": "战斗背景音乐（150BPM 循环）", "default": true},
	{"key": "shake", "name": "屏幕震动", "desc": "受击与爆炸时镜头抖动", "default": true},
	{"key": "dmgtext", "name": "伤害飘字", "desc": "命中时显示伤害数字", "default": true},
	# v1.10 触屏操作。默认开 = 「自动」：桌面端没有触摸事件就永远不出现，
	# 所以这个开关的真实语义是"允许在触屏设备上唤出摇杆"，
	# 键盘玩家即使不改也不会被挡住任何像素。
	{"key": "touchpad", "name": "触屏按键", "desc": "触屏设备上显示摇杆与技能键（键盘玩家不受影响）", "default": true},
]

## 局外成长项定义。cost_step 决定每升一级的涨价幅度。
const META_DEFS: Array[Dictionary] = [
	{
		"key": "hp", "name": "淬体炼骨", "icon": "HP",
		"desc": "初始最大生命 +14（每级）",
		"base_cost": 40, "cost_step": 35, "max": 8,
	},
	{
		"key": "dmg", "name": "力拔山河", "icon": "DMG",
		"desc": "全武器伤害 +6%（每级）",
		"base_cost": 55, "cost_step": 45, "max": 8,
	},
	{
		"key": "speed", "name": "风雷步", "icon": "SPD",
		"desc": "移动速度 +3%（每级）",
		"base_cost": 35, "cost_step": 30, "max": 6,
	},
	{
		"key": "will", "name": "双丹共鸣", "icon": "WILL",
		"desc": "煞意充能 +8%（每级）",
		"base_cost": 60, "cost_step": 50, "max": 6,
	},
	{
		"key": "greed", "name": "聚煞纳源", "icon": "LUCK",
		"desc": "经验拾取 +10%，香蕉币 +15%（每级）",
		"base_cost": 50, "cost_step": 40, "max": 6,
	},
]

var coins: int = 0
var best_time: float = 0.0
var best_kills: int = 0
var best_level: int = 1
var total_runs: int = 0
var meta: Dictionary = {}
var flags: Dictionary = {}
var settings: Dictionary = {}

## 图鉴解锁记录。key 形如 "enemy/grunt"、"weapon/w_staff"。
## 只在首次解锁时写盘（见 unlock_codex）——一局里会碰到上千只怪，
## 每次都 save_game() 会把 user:// 的 IO 拖成主线程卡顿。
var codex: Dictionary = {}

## 轮回劫（无尽模式）记录
var endless_runs: int = 0
var endless_best_wave: int = 0
var endless_best_time: float = 0.0
var endless_best_kills: int = 0
## 排行榜：最多 ENDLESS_BOARD_SIZE 条，每条 "wave|time|kills|level|level_name"
## 存成字符串数组而不是 Dictionary 数组——ConfigFile 对复杂嵌套 Variant 的
## 序列化在各版本间不完全一致，扁平字符串最稳。
var endless_board: Array[String] = []
const ENDLESS_BOARD_SIZE: int = 5

## 修行录（DeedDB）已解锁的道行 id 集合。
## 与图鉴同构：只记"已达成"，未达成的条目每次打开修行录时现算，
## 这样新增一条道行不需要迁移旧存档。
var deeds: Dictionary = {}

## 武志（v0.10）：每关一份历史纪录，key 形如 "l0" / "endless"。
## value 是 Dictionary，字段见 RECORD_METRICS 加 runs / clears / best_time。
## 落盘时压成一行 "runs|clears|wave|kills|dps|lives|danger|streak|best_time"
## —— 与轮回劫排行榜同一套做法：ConfigFile 对复杂嵌套 Variant 的
## 序列化在各版本间不完全一致，扁平字符串最稳。
var records: Dictionary = {}

# ---------------- 今日一签（v1.19） ----------------
#
# 与轮回劫同一族，但记的东西完全不同：轮回劫记"这一轮撑到第几波"，
# 今日一签记"今天这一支签求了没有、求成了什么样"。
#
# ⚠️ 这里刻意**只记当天的成绩**：daily_best_wave / daily_cleared 在今天
# 换签的那一刻清零。跨天的累计量（总天数、连续天数、斩签次数）单独存，
# 否则"连续三天求签"这类条目会在换签时被一起清掉。

## 最后一次求签的日期键（"2026-11-25"）。空串 = 从没求过。
## 它同时是"今天求过没有"的判据，也是连续天数的锚点。
var daily_day: String = ""
## 当天最好的波数（0 = 今天还没打过）
var daily_best_wave: int = 0
## 当天是否斩下（通关）
var daily_cleared: bool = false
## 当天已试次数
var daily_tries: int = 0
## 连续求签天数（按日期连续性算，不是按"打开游戏的天数"）
var daily_streak: int = 0
## 累计求签天数
var daily_days: int = 0
## 累计斩签次数（不同日子的通关，同一天重复通关只算一次）
var daily_clears: int = 0

## 运行期状态（**不落盘**）：本局是不是今日签、是哪一支。
## 落盘没意义——它们只在 main.tscn 活着的时候有意义，
## 刷新一下就该回到"今天还没求"。但也正因为不落盘，
## 它们必须在每次开局前被显式设好（见 start_daily / clear_daily）。
var daily_active: bool = false
var daily_sign_id: String = ""

# ---------------- 挑战（v1.0） ----------------
#
# 结构变了：以前每关是独立一局，死了只影响那一关；现在是一整轮"挑战"。
#   · 全局一条命：第一关掉了多少血，第二关开局还是那么多（不回满）
#   · 技能点：对局中升级产出，只能用来在商城解锁卡牌
#   · 香蕉：技能点/香蕉币换来的回血道具，回得少
#   · 中途死亡：技能点、已解锁卡牌、香蕉、香蕉币全部清零
#   · 唯一留下的是「挑战纪录」：最深走到第几关、总击杀
#
# 为什么技能点与解锁要跟着死亡清零：用户要的是"每一轮都得重新构建"的压迫感。
# 如果解锁是永久的，第一次买齐之后每轮开局都一样，这个循环就没了。

## 技能点：升级产出，商城解锁卡牌用
var skill_points: int = 0
## 每升一级产出多少技能点（v1.1）。
##
## 抽出来是为了配平：v1.0 的解锁闸门把卡池砍成"开局 6 张"，
## 产出速度直接决定一局能买几张，是这套循环唯一的油门。
## ⚠️ 改它等于改节奏，必须与 balance_sim 的 `--gate` 结果一起看。
var skill_per_level: int = 1
## 已解锁卡牌 id 集合（死亡清零）
var unlocked_cards: Dictionary = {}
## 香蕉库存（死亡清零）
var bananas: int = 0
## 挑战中携带的血量；<=0 表示这一关从满血开始
var challenge_hp: float = -1.0
## 当前挑战进行到第几关（0 起）
var challenge_level: int = 0
## 本轮挑战锁定的兵器 id（如 "staff"）。空字符串 = 还没选，进关前要弹选卡。
## 一把兵器锁一整轮四关，死亡才清空——这是 v1.3 的核心规则。
var chosen_weapon: String = ""

## 跨关继承的构筑：`owned`（id -> 层数）+ 玩家等级。
## 用户要求："每一关结束后相关的能力不要清除，保留数值给下一关"。
## 存成 "id:层,id:层" 一行，ConfigFile 对嵌套 Variant 的序列化不稳，扁平字符串最保险。
var challenge_owned: Dictionary = {}
var challenge_level_lv: int = 1

## 挑战纪录：走到过的最深关卡数、该轮总击杀（死亡也不清）
var challenge_best_level: int = 0
var challenge_best_kills: int = 0

## 技能库（卡牌解锁）总开关。
##
## v1.4：**暂时关停**。原因：解锁闸门把卡池压到只剩 6 张初始卡，
## 高等级（Lv.25+）时所有卡都点到上限，三选一发不出牌，界面直接卡死。
## 关掉以后卡池回到"全部 31 张"，这才是升级系统原本的形状。
## 技能点 / 商城 / 解锁数据一律保留，将来重新打开只需要把这里改回 true。
const SKILL_LIB_ENABLED := false

## 解锁闸门。headless（平衡模拟 / 回归测试）里必须关掉：
## 默认只解锁少数几张卡，会直接改变升级池构成，
## 那等于用"另一种规则"去跑历史基线，结果不可比。
var unlock_gate: bool = true

## 开局自带、不需要买的卡。太少会开局无解（连武器都抽不到），
## 太多又失去"攒点解锁"的意义——三把常见兵器 + 三条万金油心得。
const STARTER_CARDS: Array[String] = [
	"w_staff", "w_boomerang", "w_aura",
	"p_damage", "p_hp", "p_cd",
]
## 一根香蕉回多少比例的最大生命。刻意压低：血是要靠"少挨打"保住的，
## 靠香蕉回满等于变相取消单命压力。
const BANANA_HEAL_PCT: float = 0.18
## 一根香蕉的香蕉币价格
const BANANA_COST: int = 30
## 吃香蕉的冷却（秒）——只挡"连点十下"这种操作，不做资源外的额外限制
const BANANA_CD: float = 1.0


## headless 进程（内容回归、平衡模拟、CI）不写图鉴也不写轮回纪录。
##
## 为什么需要这道闸：那些进程会在几分钟内"见到"全游戏的所有敌人、
## 也会一次性跑完几十局无尽的模拟。若照常录入，玩家下次打开游戏
## 会看到 100% 完成的图鉴和一堆不属于自己的排行——
## 这是典型的"静默污染"，既不报错也不可逆（除非手动删 user:// 存档）。
var codex_writable: bool = true


func _ready() -> void:
	_reset_meta()
	_reset_settings()
	codex_writable = DisplayServer.get_name() != "headless"
	# 解锁闸门：技能库关停期间永远是 false（=所有卡都可用）；
	# 重新启用时再看是否 headless——headless 跑的是完整卡池的基线，不能受闸门影响。
	unlock_gate = codex_writable and SKILL_LIB_ENABLED
	load_save()


func _reset_settings() -> void:
	settings.clear()
	for d in SETTING_DEFS:
		settings[String(d["key"])] = bool(d["default"])


func _reset_meta() -> void:
	meta.clear()
	for d in META_DEFS:
		meta[String(d["key"])] = 0


# ---------------- 挑战（v1.0）· 接口 ----------------

## 这张卡现在能不能出现在升级池里。
##
## 已经持有层数的卡永远算解锁——否则"买了卡→局内拿了一层→死亡清零"这条路上，
## 会出现"我手里明明有这件兵器，下一关却再也升不了它"的错乱。
func is_card_unlocked(card_id: String) -> bool:
	# 技能库关停期间：所有卡一律可用（见 SKILL_LIB_ENABLED 的说明）
	if not SKILL_LIB_ENABLED:
		return true
	# 通用强化（g_）是"卡池永不枯竭"的保底，任何情况下都不该被锁
	if card_id.begins_with("g_"):
		return true
	if not unlock_gate:
		return true
	if STARTER_CARDS.has(card_id):
		return true
	return bool(unlocked_cards.get(card_id, false))


## 花技能点解锁一张卡。点数不够 / 已解锁返回 false。
func unlock_card(card_id: String, cost: int) -> bool:
	if not unlock_gate:
		return false
	if card_id == "" or is_card_unlocked(card_id):
		return false
	var c := maxi(0, cost)
	if skill_points < c:
		return false
	skill_points -= c
	unlocked_cards[card_id] = true
	save_game()
	return true


func add_skill_points(n: int) -> void:
	if n <= 0:
		return
	skill_points += n


## 用香蕉币买一根香蕉。返回是否成功。
func buy_banana() -> bool:
	if coins < BANANA_COST:
		return false
	coins -= BANANA_COST
	bananas += 1
	save_game()
	return true


## 吃一根香蕉：按最大生命的固定比例回复。返回实际回复量（0 = 没吃到）。
## 满血时不允许吃——不然玩家会把香蕉浪费在满血状态，然后怪游戏没提示。
func eat_banana(max_hp: float, cur_hp: float) -> float:
	if bananas <= 0 or max_hp <= 0.0:
		return 0.0
	if cur_hp >= max_hp - 0.01:
		return 0.0
	bananas -= 1
	save_game()
	return minf(max_hp * BANANA_HEAL_PCT, max_hp - cur_hp)


## 定下本轮兵器。锁到死——中途不能换，这是设计而不是限制。
func set_chosen_weapon(id: String) -> void:
	if id == "":
		return
	if chosen_weapon == id:
		return
	chosen_weapon = id
	save_game()


## 记住这一关结束时的血量，下一关接着用（单命的核心）。
##
## 必须落盘：只在内存里存的话，"关掉网页再进来"就等于回满血，
## 单命规则被刷新一下绕过——这是规则级漏洞，不是手感问题。
func carry_hp(hp: float) -> void:
	var v := maxf(0.0, hp)
	if absf(v - challenge_hp) < 0.001:
		return
	challenge_hp = v
	save_game()


## 死亡 / 清空存档：技能点、解锁、香蕉全部抹掉，只留挑战纪录。
## 构筑打包成一行："w_staff:5,p_damage:3"
func pack_owned(d: Dictionary) -> String:
	var parts: Array[String] = []
	for k in d:
		var n := int(d[k])
		if n > 0:
			parts.append("%s:%d" % [String(k), n])
	parts.sort()
	return ",".join(parts)


func unpack_owned(text: String) -> Dictionary:
	var out: Dictionary = {}
	if text == "":
		return out
	for seg in text.split(",", false):
		var kv := seg.split(":", false)
		if kv.size() != 2:
			continue
		out[String(kv[0])] = int(kv[1])
	return out


## 关卡结算时把构筑存下来，下一关接着用。
func carry_build(owned: Dictionary, player_level: int) -> void:
	challenge_owned = owned.duplicate()
	challenge_level_lv = maxi(1, player_level)
	save_game()


func wipe_challenge() -> void:
	chosen_weapon = ""
	challenge_owned.clear()
	challenge_level_lv = 1
	skill_points = 0
	unlocked_cards.clear()
	bananas = 0
	challenge_hp = -1.0
	challenge_level = 0


## 记一笔挑战纪录（死亡也保留）。level_reached 用"第几关"（1 起）。
func record_challenge(level_reached: int, kills: int) -> void:
	var lv := maxi(1, level_reached)
	var changed := lv > challenge_best_level or kills > challenge_best_kills
	challenge_best_level = maxi(challenge_best_level, lv)
	challenge_best_kills = maxi(challenge_best_kills, maxi(0, kills))
	if changed:
		save_game()


## 已解锁卡牌数量（UI 显示用；不含开局自带）
func unlocked_count() -> int:
	var n := 0
	for k in unlocked_cards:
		if bool(unlocked_cards[k]):
			n += 1
	return n


# ---------------- 今日一签（v1.19）· 接口 ----------------

## 今天求过签没有（只比日期）。首屏签面用它决定显示"求签"还是"再求一次"。
func daily_started_today() -> bool:
	return daily_day != "" and daily_day == DailyDB.today_key()


## 今天是否已经斩下（通关过）。同一天重复通关不再累加 daily_clears。
func daily_cleared_today() -> bool:
	return daily_started_today() and daily_cleared


## 求签：把"今天"钉进存档并进入运行期状态。返回今天的签（空字典 = 日期算不出来）。
##
## 三件事在这里一次做完：
##   1. 换天就把**当天成绩**清零（best_wave / cleared / tries）；
##   2. 连续天数按"上一次求签是不是昨天"接算——只打开游戏不算求签，
##      否则"连续三天求签"会退化成"开过游戏就送"；
##   3. 运行期标记 daily_active / daily_sign_id 设好，main._ready() 靠它
##      决定要不要施加签运。
func start_daily() -> Dictionary:
	var today := DailyDB.today_key()
	var sign := DailyDB.sign_of(today)
	if sign.is_empty():
		return {}
	if daily_day != today:
		daily_streak = DailyDB.next_streak(daily_day, today, daily_streak)
		daily_day = today
		daily_best_wave = 0
		daily_cleared = false
		daily_tries = 0
		daily_days += 1
		daily_active = true
		daily_sign_id = String(sign.get("id", ""))
		save_game()
		return sign
	daily_active = true
	daily_sign_id = String(sign.get("id", ""))
	return sign


## 本局结束记账，返回给结算页用的一行摘要。
##
## `counted=false` 表示**这局不计入**：典型情形是 23:59 开局、00:01 结束——
## 那时候 daily_day 已经是昨天，成绩既不该盖掉今天，也不该清掉昨天。
## 宁可少记一天，也不要把玩家"跨午夜打的一局"错算成今天。
func record_daily(won: bool, wave: int) -> Dictionary:
	var today := DailyDB.today_key()
	if daily_day != today:
		return {"counted": false, "best": 0, "cleared": false, "improved": false}
	var first := daily_tries == 0
	var w := maxi(0, wave)
	var improved := w > daily_best_wave
	if improved:
		daily_best_wave = w
	var first_clear := won and not daily_cleared
	if won:
		daily_cleared = true
	daily_tries += 1
	if first_clear:
		daily_clears += 1
	save_game()
	return {
		"counted": true,
		"first": first,
		"best": daily_best_wave,
		"cleared": daily_cleared,
		"improved": improved,
		"wave": w,
		"streak": daily_streak,
	}


## 退出签局（回主菜单 / 进别的模式时调）。不清当天成绩——
## 清了就等于"打一半刷新一下能重来"，那是漏洞。
func clear_daily_run() -> void:
	daily_active = false
	daily_sign_id = ""


# ---------------- 存档 ----------------

func load_save() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(save_path) != OK:
		return
	coins = int(cfg.get_value(SECTION_PROGRESS, "coins", 0))
	best_time = float(cfg.get_value(SECTION_PROGRESS, "best_time", 0.0))
	best_kills = int(cfg.get_value(SECTION_PROGRESS, "best_kills", 0))
	best_level = int(cfg.get_value(SECTION_PROGRESS, "best_level", 1))
	total_runs = int(cfg.get_value(SECTION_PROGRESS, "total_runs", 0))
	for d in META_DEFS:
		var k := String(d["key"])
		meta[k] = int(cfg.get_value(SECTION_META, k, 0))
	for d in SETTING_DEFS:
		var sk := String(d["key"])
		settings[sk] = bool(cfg.get_value(SECTION_SETTINGS, sk, d["default"]))
	# 关卡解锁标记（cleared_l1 / cleared_l2 …）
	# 必须先用 has_section 判断：首次运行时存档里没有这一节，
	# 直接 get_section_keys 会打 "Cannot get keys from nonexistent section" 并中断读取。
	if cfg.has_section(SECTION_FLAGS):
		for k in cfg.get_section_keys(SECTION_FLAGS):
			flags[String(k)] = bool(cfg.get_value(SECTION_FLAGS, k, false))
	if cfg.has_section(SECTION_CODEX):
		for k in cfg.get_section_keys(SECTION_CODEX):
			codex[String(k)] = true
	if cfg.has_section(SECTION_ENDLESS):
		endless_runs = int(cfg.get_value(SECTION_ENDLESS, "runs", 0))
		endless_best_wave = int(cfg.get_value(SECTION_ENDLESS, "best_wave", 0))
		endless_best_time = float(cfg.get_value(SECTION_ENDLESS, "best_time", 0.0))
		endless_best_kills = int(cfg.get_value(SECTION_ENDLESS, "best_kills", 0))
		endless_board.clear()
		for s in (cfg.get_value(SECTION_ENDLESS, "board", []) as Array):
			endless_board.append(String(s))
	if cfg.has_section(SECTION_DEEDS):
		for k in cfg.get_section_keys(SECTION_DEEDS):
			deeds[String(k)] = true
	if cfg.has_section(SECTION_RECORDS):
		for k in cfg.get_section_keys(SECTION_RECORDS):
			records[String(k)] = _decode_record(String(cfg.get_value(SECTION_RECORDS, k, "")))
	if cfg.has_section(SECTION_CHALLENGE):
		skill_points = int(cfg.get_value(SECTION_CHALLENGE, "points", 0))
		bananas = int(cfg.get_value(SECTION_CHALLENGE, "bananas", 0))
		unlocked_cards.clear()
		for s in (cfg.get_value(SECTION_CHALLENGE, "unlocked", []) as Array):
			unlocked_cards[String(s)] = true
		challenge_best_level = int(cfg.get_value(SECTION_CHALLENGE, "best_level", 0))
		challenge_best_kills = int(cfg.get_value(SECTION_CHALLENGE, "best_kills", 0))
		chosen_weapon = String(cfg.get_value(SECTION_CHALLENGE, "weapon", ""))
		challenge_owned = unpack_owned(String(cfg.get_value(SECTION_CHALLENGE, "owned", "")))
		challenge_level_lv = int(cfg.get_value(SECTION_CHALLENGE, "lv", 1))
		challenge_hp = float(cfg.get_value(SECTION_CHALLENGE, "hp", -1.0))
		challenge_level = int(cfg.get_value(SECTION_CHALLENGE, "level", 0))
	if cfg.has_section(SECTION_DAILY):
		daily_day = String(cfg.get_value(SECTION_DAILY, "day", ""))
		daily_best_wave = int(cfg.get_value(SECTION_DAILY, "best_wave", 0))
		daily_cleared = bool(cfg.get_value(SECTION_DAILY, "cleared", false))
		daily_tries = int(cfg.get_value(SECTION_DAILY, "tries", 0))
		daily_streak = int(cfg.get_value(SECTION_DAILY, "streak", 0))
		daily_days = int(cfg.get_value(SECTION_DAILY, "days", 0))
		daily_clears = int(cfg.get_value(SECTION_DAILY, "clears", 0))


## 全量重写存档。
##
## ⚠️ headless 下直接返回（2026-10-24 补上的总闸）：
## 「全量重写」意味着任何一次调用都会把内存里的全部进度带进真实存档，
## 而 finish_run → add_coins → save_game() 这条链在 balance_sim 里每局都会走一遍。
## 结果是：跑一次 20 轮的平衡模拟，玩家的香蕉币 / 最佳记录 / 图鉴全被模拟数据覆盖。
## 之前只挡了图鉴的入口，挡不住这条——所以真正的闸门必须设在"写"这一层。
##
## 需要验证落盘本身时（content_test._test_codex），先把 codex_writable 置 true。
func save_game() -> void:
	if not codex_writable:
		return
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION_PROGRESS, "coins", coins)
	cfg.set_value(SECTION_PROGRESS, "best_time", best_time)
	cfg.set_value(SECTION_PROGRESS, "best_kills", best_kills)
	cfg.set_value(SECTION_PROGRESS, "best_level", best_level)
	cfg.set_value(SECTION_PROGRESS, "total_runs", total_runs)
	for d in META_DEFS:
		var k := String(d["key"])
		cfg.set_value(SECTION_META, k, int(meta.get(k, 0)))
	for d in SETTING_DEFS:
		var sk := String(d["key"])
		cfg.set_value(SECTION_SETTINGS, sk, bool(settings.get(sk, d["default"])))
	for k in flags:
		cfg.set_value(SECTION_FLAGS, String(k), bool(flags[k]))
## 只在可写时落盘。这一条是**第二道闸**：
## save_game() 是全量重写，任何一次调用（连 Godot_TEST 的 finish_run 也会触发）
## 都会把内存里的 codex 带进真实存档，所以单靠 unlock_codex 的入口判断不够。
	if codex_writable:
		for k in codex:
			cfg.set_value(SECTION_CODEX, String(k), true)
	cfg.set_value(SECTION_ENDLESS, "runs", endless_runs)
	cfg.set_value(SECTION_ENDLESS, "best_wave", endless_best_wave)
	cfg.set_value(SECTION_ENDLESS, "best_time", endless_best_time)
	cfg.set_value(SECTION_ENDLESS, "best_kills", endless_best_kills)
	cfg.set_value(SECTION_ENDLESS, "board", endless_board)
	for k in deeds:
		cfg.set_value(SECTION_DEEDS, String(k), true)
	for k in records:
		cfg.set_value(SECTION_RECORDS, String(k), _encode_record(records[k] as Dictionary))
	var unlocked: Array = []
	for k in unlocked_cards:
		if bool(unlocked_cards[k]):
			unlocked.append(String(k))
	unlocked.sort()
	cfg.set_value(SECTION_CHALLENGE, "points", skill_points)
	cfg.set_value(SECTION_CHALLENGE, "bananas", bananas)
	cfg.set_value(SECTION_CHALLENGE, "unlocked", unlocked)
	cfg.set_value(SECTION_CHALLENGE, "best_level", challenge_best_level)
	cfg.set_value(SECTION_CHALLENGE, "best_kills", challenge_best_kills)
	# 跨关血量必须落盘：不存的话"关掉网页再进来"就等于回满血，
	# 单命规则会被"刷新一下"直接绕过去。
	cfg.set_value(SECTION_CHALLENGE, "weapon", chosen_weapon)
	cfg.set_value(SECTION_CHALLENGE, "owned", pack_owned(challenge_owned))
	cfg.set_value(SECTION_CHALLENGE, "lv", challenge_level_lv)
	cfg.set_value(SECTION_CHALLENGE, "hp", challenge_hp)
	cfg.set_value(SECTION_CHALLENGE, "level", challenge_level)
	# 今日一签（v1.19）：只存"哪一天、当天成绩、累计与连续"。
	# 运行期的 daily_active / daily_sign_id 是**故意不存**的——
	# 详见字段声明处的说明。
	cfg.set_value(SECTION_DAILY, "day", daily_day)
	cfg.set_value(SECTION_DAILY, "best_wave", daily_best_wave)
	cfg.set_value(SECTION_DAILY, "cleared", daily_cleared)
	cfg.set_value(SECTION_DAILY, "tries", daily_tries)
	cfg.set_value(SECTION_DAILY, "streak", daily_streak)
	cfg.set_value(SECTION_DAILY, "days", daily_days)
	cfg.set_value(SECTION_DAILY, "clears", daily_clears)
	var err := cfg.save(save_path)
	if err != OK:
		push_warning("存档写入失败，错误码 %d" % err)


## 「清空全部存档」。
## flags（关卡解锁）也必须一起清：按钮写的是"清空全部"，而解锁标记存在
## 另一节里，漏掉它会出现"币归零、第三关却还开着"的自相矛盾状态。
## settings 不清——那是偏好设置（音效/震动），不是存档进度。
func reset_all() -> void:
	coins = 0
	best_time = 0.0
	best_kills = 0
	best_level = 1
	total_runs = 0
	flags.clear()
	# 图鉴与轮回记录同样是"存档进度"，必须一起清：
	# 按钮写的是"清空全部"，只清币不清图鉴会出现"币归零、图鉴还满"的自相矛盾状态。
	codex.clear()
	endless_runs = 0
	endless_best_wave = 0
	endless_best_time = 0.0
	endless_best_kills = 0
	endless_board.clear()
	deeds.clear()
	wipe_challenge()
	records.clear()
	_reset_daily()
	_reset_meta()
	save_game()


## 清空今日一签的全部记录（清空存档用）。
## 运行期字段一起清：留着 daily_active=true 会让"清空存档之后下一局"
## 仍然带着旧签的劫数进入关卡。
func _reset_daily() -> void:
	daily_day = ""
	daily_best_wave = 0
	daily_cleared = false
	daily_tries = 0
	daily_streak = 0
	daily_days = 0
	daily_clears = 0
	daily_active = false
	daily_sign_id = ""


# ---------------- 局外成长 ----------------

func meta_level(key: String) -> int:
	return int(meta.get(key, 0))


func meta_max(key: String) -> int:
	for d in META_DEFS:
		if String(d["key"]) == key:
			return int(d["max"])
	return 0


func meta_cost(key: String) -> int:
	var lv := meta_level(key)
	for d in META_DEFS:
		if String(d["key"]) == key:
			if lv >= int(d["max"]):
				return -1
			return int(d["base_cost"]) + int(d["cost_step"]) * lv
	return -1


func can_buy(key: String) -> bool:
	var c := meta_cost(key)
	return c >= 0 and coins >= c


func buy(key: String) -> bool:
	if not can_buy(key):
		return false
	coins -= meta_cost(key)
	meta[key] = meta_level(key) + 1
	save_game()
	return true


func add_coins(amount: int) -> void:
	coins += amount
	save_game()


# ---------------- 单局结算 ----------------

## 记录一局结果，返回本局获得的香蕉币。
##
## coin_mult 由调用方（main.gd）从玩家属性里取出来传进来：
## 玄阴气环缘的"香蕉币 +15%"是局外成长买来的，但 GameState 拿不到正在销毁的
## player 实例，只能由战斗场景在结算那一刻把倍率递过来。
## ⚠️ 这里曾经漏掉 coin_mult —— stats 里算得清清楚楚，结算时却没用上，
## 于是花币买的"香蕉币加成"实际收益为 0，属于典型的静默失效。
func finish_run(survive_time: float, kills: int, level: int, won: bool, coin_mult: float = 1.0) -> int:
	total_runs += 1
	if survive_time > best_time:
		best_time = survive_time
	if kills > best_kills:
		best_kills = kills
	if level > best_level:
		best_level = level
	var base := float(kills) * 0.6 + survive_time * 0.35 + float(level) * 3.0
	if won:
		base += 150.0
	var reward := int(base * maxf(coin_mult, 0.0))
	add_coins(reward)
	return reward


# ---------------- 标记与设置 ----------------

func get_flag(key: String) -> bool:
	return bool(flags.get(key, false))


func set_flag(key: String, value: bool) -> void:
	flags[key] = value
	save_game()


# ---------------- 图鉴（Codex） ----------------
#
# 玩家在局里"见过 / 用过的东西"自动记在这里，主菜单的图鉴页读它显示完成度。
# kind 四类：enemy（含精英与 Boss）、weapon、passive、realm（轮回劫的四段地域）。

func _codex_key(kind: String, id: String) -> String:
	return "%s/%s" % [kind, id]


## 解锁一条。返回 true 表示这是首次解锁。
##
## ⚠️ 不可写（headless）时**连内存都不记**，直接返回 false。
## 第一版只在"落盘那一步"设闸、内存照记，结果被 `save_game()` 绕过：
## balance_sim 每局结束都会走 finish_run → add_coins → save_game()，
## 而 save_game() 是全量重写，会把内存里已经攒满的图鉴一并写进真实存档。
## 跑完三次无尽模拟后，玩家的存档直接变成 51/51 全解锁。
## 从入口处就掐断。
func unlock_codex(kind: String, id: String) -> bool:
	if not codex_writable:
		return false
	var k := _codex_key(kind, id)
	if codex.has(k):
		return false
	codex[k] = true
	save_game()
	return true


func has_codex(kind: String, id: String) -> bool:
	return codex.has(_codex_key(kind, id))


## 图鉴页用：给定候选 id 列表，返回其中已解锁的数量。
## total 由调用方提供（武器来自 UpgradeDB.WEAPONS，敌人来自 LoreDB.enemy_info()）。
func codex_count(kind: String, ids: Array) -> int:
	var n := 0
	for id in ids:
		if codex.has(_codex_key(kind, String(id))):
			n += 1
	return n


# ---------------- 修行录（DeedDB） ----------------
#
# 与图鉴共用同一道 headless 闸门：修行录同样属于"玩家自己的进度"，
# 平衡模拟里每局都会走到结算，照常解锁的话会一次性把 30 条全点亮。

## 解锁一条道行，并当场发放香蕉币奖励。
## 返回 true 表示这是首次解锁（调用方据此决定要不要在结算页展示）。
func unlock_deed(id: String) -> bool:
	if not codex_writable:
		return false
	if deeds.has(id):
		return false
	deeds[id] = true
	var rw := DeedDB.reward_of(id)
	if rw > 0:
		coins += rw
	save_game()
	return true


func has_deed(id: String) -> bool:
	return deeds.has(id)


func deed_count() -> int:
	return deeds.size()


# ---------------- 轮回劫（无尽）记录 ----------------

## 结算一局无尽：更新最佳纪录与排行榜。
## 排序规则：先比波数，波数相同比存活时间——两者都是"撑得越久越好"的直接度量。
## 返回摘要给结算界面，避免界面端再算一遍（两处口径不一致是老问题）。
func record_endless(wave: int, survive: float, kills: int, level: int) -> Dictionary:
	if not codex_writable:
		return {
			"wave": wave, "best_wave": wave, "best_time": survive,
			"best_kills": kills, "new_best": true, "runs": 1,
		}
	endless_runs += 1
	var new_best_wave := wave > endless_best_wave
	if new_best_wave:
		endless_best_wave = wave
	if survive > endless_best_time:
		endless_best_time = survive
	if kills > endless_best_kills:
		endless_best_kills = kills

	endless_board.append("%d|%.1f|%d|%d" % [wave, survive, kills, level])
	endless_board.sort_custom(func(a: String, b: String) -> bool:
		var pa := a.split("|")
		var pb := b.split("|")
		var wa := int(pa[0]) if pa.size() > 0 else 0
		var wb := int(pb[0]) if pb.size() > 0 else 0
		if wa != wb:
			return wa > wb
		var ta := float(pa[1]) if pa.size() > 1 else 0.0
		var tb := float(pb[1]) if pb.size() > 1 else 0.0
		return ta > tb
	)
	if endless_board.size() > ENDLESS_BOARD_SIZE:
		endless_board = (endless_board.slice(0, ENDLESS_BOARD_SIZE) as Array[String])
	save_game()
	return {
		"wave": wave,
		"best_wave": endless_best_wave,
		"best_time": endless_best_time,
		"best_kills": endless_best_kills,
		"new_best": new_best_wave,
		"runs": endless_runs,
	}


## 排行榜条目解析：字符串 → {wave, time, kills, level}
func endless_board_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in endless_board:
		var p := s.split("|")
		if p.size() < 4:
			continue
		out.append({
			"wave": int(p[0]),
			"time": float(p[1]),
			"kills": int(p[2]),
			"level": int(p[3]),
		})
	return out


# ---------------- 武志（跨局纪录） ----------------
#
# 演武录是**单局**快照，武志是**跨局**最佳。两者分工不同：
# 演武录回答"这局哪儿输的"，武志回答"我比上次更好了吗"。
# 存档结构与轮回劫排行榜同一套（一行字符串），理由见 records 的注释。

## 关卡索引 → 存档 key
func record_key(level_index: int) -> String:
	if LevelDB.is_endless(level_index):
		return RECORD_ENDLESS_KEY
	return "l%d" % level_index


## 字典 → 存档字符串。字段顺序固定，见 records 的注释。
func _encode_record(r: Dictionary) -> String:
	if r.is_empty():
		return ""
	return "%d|%d|%d|%d|%.2f|%.4f|%.4f|%d|%.1f" % [
		int(r.get("runs", 0)),
		int(r.get("clears", 0)),
		int(r.get("wave", 0)),
		int(r.get("kills", 0)),
		float(r.get("dps", 0.0)),
		float(r.get("lives", NO_RECORD)),
		float(r.get("danger", NO_RECORD)),
		int(r.get("streak", 0)),
		float(r.get("best_time", 0.0)),
	]


## 存档字符串 → 字典。字段不足（旧存档或被手改过）时返回空字典，
## 让调用方当作"尚无纪录"处理，而不是读出一堆 0 去跟本局比。
func _decode_record(s: String) -> Dictionary:
	var p := s.split("|")
	if p.size() < 9:
		return {}
	return {
		"runs": int(p[0]),
		"clears": int(p[1]),
		"wave": int(p[2]),
		"kills": int(p[3]),
		"dps": float(p[4]),
		"lives": float(p[5]),
		"danger": float(p[6]),
		"streak": int(p[7]),
		"best_time": float(p[8]),
	}


## 取某关的纪录。没有就返回空字典——调用方判空即可，不必先问有没有。
func get_record(level_index: int) -> Dictionary:
	return (records.get(record_key(level_index), {}) as Dictionary).duplicate()


## 本局成绩里那六项纪录指标的值，从演武录成绩单里抽出来。
##
## ⚠️ 挨打用的是 **lives_per_min（条/分）** 而不是总掉命数：
## 同一关里活 300 秒的局自然比活 90 秒的局挨得多，拿总量当纪录项
## 等于在奖励"早点死"。折算成每分钟之后不同长度的局才可比。
func _record_values(snap: Dictionary, wave: int) -> Dictionary:
	return {
		"wave": wave,
		"kills": int(snap.get("kills", 0)),
		"dps": float(snap.get("dps", 0.0)),
		"lives": float(snap.get("lives_per_min", 0.0)),
		"danger": float(snap.get("danger_ratio", 0.0)),
		"streak": int(snap.get("best_streak", 0)),
	}


## 结算一局：更新该关纪录，返回结算页要显示的一切。
##
## 返回字段：
##   cur      本局六项值
##   best     更新后的历史最佳
##   broken   本局刷新的项（key 数组）— 只在**已有旧纪录**时才算，
##            否则第一局会六项全破、★ 满屏，反而失去意义
##   first    是否该关第一次打（prev 为空）
##   first_clear / runs / clears / best_time / new_best_time
##
## ⚠️ 不可写（headless）时**连内存都不记**，直接返回空字典。
## 与 unlock_codex 同一个教训：只挡"落盘那一步"挡不住 save_game()
## 的全量重写，balance_sim 每局都会走结算，几十轮下来纪录全变成模拟数据。
func record_run(level_index: int, snap: Dictionary, won: bool, wave: int, survive: float) -> Dictionary:
	if not codex_writable:
		return {}
	var key := record_key(level_index)
	var old := (records.get(key, {}) as Dictionary).duplicate()
	var first := old.is_empty()
	var cur := _record_values(snap, wave)
	var best := {}
	var broken: Array[String] = []
	for m in RECORD_METRICS:
		var mk := String(m["key"])
		var dir := int(m["dir"])
		var v := float(cur.get(mk, 0.0))
		var ov := float(old.get(mk, NO_RECORD))
		if ov < 0.0:
			# 尚无纪录：直接落，但不算"破纪录"
			best[mk] = v
			continue
		var is_new := v > ov if dir > 0 else v < ov
		if is_new:
			best[mk] = v
			broken.append(mk)
		else:
			best[mk] = ov
	var runs := int(old.get("runs", 0)) + 1
	var clears := int(old.get("clears", 0)) + (1 if won else 0)
	# 最快通关只在通关局里比：失败局的"存活时间"越久越惨，
	# 拿它去刷新最快纪录会让纪录变成一个负数激励。
	var bt := float(old.get("best_time", 0.0))
	var new_bt := false
	if won and (bt <= 0.0 or survive < bt):
		bt = survive
		new_bt = true
	var rec := {
		"runs": runs,
		"clears": clears,
		"wave": int(best.get("wave", 0)),
		"kills": int(best.get("kills", 0)),
		"dps": float(best.get("dps", 0.0)),
		"lives": float(best.get("lives", NO_RECORD)),
		"danger": float(best.get("danger", NO_RECORD)),
		"streak": int(best.get("streak", 0)),
		"best_time": bt,
	}
	records[key] = rec
	save_game()
	return {
		"cur": cur,
		"best": best,
		"broken": broken,
		"first": first,
		"first_clear": won and clears == 1,
		"runs": runs,
		"clears": clears,
		"best_time": bt,
		"new_best_time": new_bt,
	}


## 纪录值 → 显示文本。挨打与险境尚无纪录时给 "—"，
## 免得把哨兵 -1 直接印到界面上（"挨打最轻 -1.00 条/分"）。
func format_record(key: String, value: float) -> String:
	var fmt := "int"
	for m in RECORD_METRICS:
		if String(m["key"]) == key:
			fmt = String(m["fmt"])
			break
	if value < 0.0:
		return "—"
	match fmt:
		"int":
			return "%d" % int(round(value))
		"f2":
			return "%.2f 条/分" % value
		"pct":
			return "%.0f%%" % (value * 100.0)
	return "%.0f" % value


func get_setting(key: String) -> bool:
	for d in SETTING_DEFS:
		if String(d["key"]) == key:
			return bool(settings.get(key, d["default"]))
	return false


func set_setting(key: String, value: bool) -> void:
	settings[key] = value
	save_game()
	_apply_setting(key)


## 设置要立刻生效，不能等下次启动。
## 音效开关直接改 Sfx 内部的 _enabled，避免每个播放点都去查 GameState。
func _apply_setting(key: String) -> void:
	match key:
		"sfx":
			Sfx.set_enabled(get_setting("sfx"))
		_:
			pass


static func format_time(seconds: float) -> String:
	var s := int(maxf(0.0, seconds))
	var m := s / 60
	var r := s % 60
	return "%02d:%02d" % [m, r]
