## 平衡性模拟（非游戏入口，仅用于验证）
##
## 运行方式：
##   godot --headless --path <项目> --quit-after 900000 res://balance_sim.tscn
##
## 目的：波次制改版后，两关的难度必须由数据支撑而不是感觉——
##   第一关「容易通关」、第二关「异常艰难但不是不可能」。
## 这里用一个会走位、会捡经验、会闪避、会放解放阴丹的自动 bot 分别打两关，
## 多轮重复后给出通关率与到达波次，让平衡调整有依据而不是靠猜。
##
## 为什么必须多轮：卡池是随机的，单轮之间差异极大（实测同一套数值下
## 累计承伤出现过 129 与 527 两个数量级的差别），只看一轮会把运气当成结论。
##
## 精度说明（重要）：
##   用 Engine.time_scale 加速时，单帧步长会等比变大，高速单位可能"穿过"碰撞体，
##   使 bot 少挨打、结果偏乐观。因此这里同时把物理频率与帧率上限调高
##   （240fps × 120Hz 物理 ÷ 6 倍速 ⇒ 单步 0.025 游戏秒 ≈ 5px 位移），
##   把隧穿误差压到可接受范围。改动平衡数值时请固定同一组加速参数再对比。
extends Node2D

const TIME_SCALE: float = 6.0
const PHYSICS_HZ: int = 120
const MAX_FPS: int = 240
## 单轮游戏内秒数上限。波次制下"通关"由波次决定，这个只是防止卡死的熔断。
const RUN_LENGTH: float = 1200.0
const SAMPLE_EVERY: float = 30.0
## 每关每个"手法档"跑几轮。
## 定成 5 而不是 3 的原因：卡池随机导致单轮结果方差极大，
## 3 轮时同一套数值跑出过 0/3 与 2/3 两种完全相反的结论，
## 那样配平等于在追噪声。5 轮仍不足以做统计推断，但足以区分"20%"与"80%"。
const RUNS_PER_LEVEL: int = 5

## 手法档位。
##
## 只跑 perfect 会得出严重乐观的结论：首轮模拟里 perfect bot 打第二关
## 全程承伤 137、危险血量时间 0.0%（即一次都没掉到 35% 以下），
## 而它会风筝、会闪避、会躲弹、每 0.12 秒重算一次走位——这些都超过普通人类。
## 所以这里再加一档 human：反应更慢、闪避看运气、偶尔漏躲弹幕、升级会选歪。
## 两档的差距本身就是"手法值多少钱"的量化。
const SKILLS: Array[String] = ["perfect", "human"]

## 走位参数（单位：像素）
## 玩家基础移速 205，小怪 66–108，因此玩家永远跑得掉——
## 如果 bot 一味逃跑，敌人根本进不了武器射程，会出现"30 秒 1 杀"的假象。
## 正确策略是"风筝"：把与最近敌人的距离维持在 KITE_DIST 附近，既不脱战也不贴脸。
const KITE_DIST: float = 115.0
const PANIC_DIST: float = 68.0
const ENGAGE_DIST: float = 195.0
const LURE_RADIUS: float = 520.0
const DANGER_HP: float = 0.35
## 敌人进入该距离就闪避
const DASH_TRIGGER_DIST: float = 62.0
## 弹体规避的感知半径
const DODGE_RADIUS: float = 190.0

## ---- 地形感知（v1.12 补）----
##
## ⚠️ 这一段是**修正一个长期失效的测量工具**，不是"让 bot 更聪明"。
##
## v1.0 把竞技场从"无限大"改成**有界多边形**并加了障碍物（玩家 collision_mask
## 带上了 Obstacle.LAYER）。而 bot 的走位从 v0.9.3 起一直只有三项：
## 贴身斥力、风筝、躲弹——它不知道墙在哪、也不知道石头挡路。
## 于是它会把玩家一直往墙里顶：玩家被 clamp 贴在边上不动，武器打不到人、
## 敌人越积越多，最后在第 2–3 波被打死。
##
## 这一点在数据上非常刺眼地暴露出来：
##   同一套数值、同一关（第三关 human）——
##     v0.9.3（无界）：24/24 波通关，30 秒时 Lv.4、21 只敌人、满血
##     v1.11.0（有界）：平均第 3.4 波阵亡，30 秒时 Lv.3、4 只敌人、77% 血
## 也就是说 v1.0 之后 L3/L4 的模拟结果**整段不可信**，而它们恰好是最需要
## 16 轮以上采样才能收敛的两关。补上地形感知之后才能重新配平。
const WALL_KEEP: float = 90.0   ## 离边界多近开始往中心让（约一个身位）
const OBS_KEEP: float = 76.0    ## 障碍物的斥力半径
## "卡住"判定：实际位移不到"意图移速 × 时间"的这个比例，就认为动不了
const STUCK_MOVE_RATIO: float = 0.18
## 侧移脱困持续时长。短了出不来（顶墙时意图方向每帧都在推回去），
## 长了会变成"随机乱走"——0.9 秒大约是一个身位到两个身位。
const UNSTICK_TIME: float = 0.9

var _main: Node2D = null
var _player: Player = null
var _booting: bool = true

# ---- 命令行覆盖项（只服务于配平实验，不传则走上面的默认常量）----
## 全局经验倍率，注入到 player.xp_mult_bonus
var _xp_mult: float = 1.0
## 后段压力。-1 = 不覆盖，各关卡走自己在 LevelDB 里配的 press
## （第二关 1.4 / 第三关 1.6）。旧版默认 0.0 会把第二关的官方配平悄悄改成
## "无加压"，跑出来的通关率跟实际游戏对不上——这是最容易误读数据的坑。
var _press: float = -1.0
## 关卡血量总闸覆盖（LevelDB.hp_scale_override）。-1 = 不覆盖。
## 用途：整关难度只需一个数就能整体升降，配平时不必逐波改 24 行再重跑。
var _hpscale: float = -1.0
## 关卡接触伤害总闸覆盖（LevelDB.dmg_scale_override）。-1 = 不覆盖。
## v0.7 新增：血量类旋钮已经饱和，接触伤害才是真正决定通关率的那一维。
var _dmgscale: float = -1.0
## 关卡密度总闸覆盖（LevelDB.count_scale_override）。-1 = 不覆盖。
## v1.12：单兵器时代的"同时有几只"必须能单独调，血量/伤害都改不了这一维。
var _countscale: float = -1.0
## 开局爬坡总闸覆盖（LevelDB.early_scale_override）。-1 = 不覆盖。
##
## v1.14：16 轮实测证明 L3 的死点全在第 2–6 波（"还没长大就被密度淹死"），
## 而 count_scale 是**均匀**缩放，压早段的同时也把后段一起削了，
## 跑出来的"通关率"没法回答"到底该压哪一段"。这个旋钮只压前 early_until 波。
var _earlyscale: float = -1.0
## 开局爬坡长度覆盖（LevelDB.early_until_override）。0 = 不覆盖。
## 与 --earlyscale 配对使用：一个管"压多低"，一个管"压几波"。
var _earlyuntil: int = 0
## 本命兵器卡权重覆盖（UpgradeDB.solo_weight_override）。0 = 不覆盖。
## v1.14：单兵器法则缺的第二件事——"每次升级落到哪儿"。
var _wbias: float = 0.0
## ---- 配平实验开关（v1.12，只影响模拟，不改游戏默认规则）----
## --freepool：不设 chosen_weapon（卡池全开，等同 v1.3 之前的五兵器口径）。
## 用途：给"方案 A"测出上限——同一 bot、同一关，放开兵器栏能到多少。
var _freepool: bool = false
## --second：本命之外再解锁一把随机副兵器（方案 A 的温和版，实测用）。
## 依赖 UpgradeDB.secondary_weapon 支持，见 upgrade_db.roll_options。
var _second: bool = false
## --wcap=N：兵器等级上限覆盖（方案 B「深练」，实测用）。
##
## 单兵器法则下通关率随"兵器栏开几件"暴涨（1 件 0% / 2 件 13% / 5 件 50%，§8.30.8），
## 而兵器等级上限是另一条独立的成长轴：一件兵器练到 Lv.12/16 等于把同一件放大 1.5–1.8 倍。
## 两者可以叠加，也可以只用后者——后者不碰"锁一把"这条用户明确要求过的规则。
## 0 = 不覆盖（走 UpgradeDB.WEAPON_MAX_LEVEL）。
var _wcap: int = 0
## --picklog（v1.20 诊断开关）：逐次打印选卡明细（模式=启发式/随机、
## 三个候选、最终选中）。用途：查"早死局"的成因——human 档 30% 随机
## 选卡是否就是第三关第 4–5 波双峰的"掷硬币"源头。只加日志，不改逻辑。
var _picklog: bool = false
## 局外成长等级注入（GameState.meta）。-1 = 不注入（裸号）。
##
## 为什么必须有这个开关：第三关要通关第二关才解锁，真实玩家到那里时
## 已经攒了几万香蕉币、局外成长点了一大截。用裸号跑第三关会把难度
## 系统性高估——模拟里 human 只有 8%，而真人手里是"8% 的那号 + 一堆永久加成"。
## 各关配平时应固定一个 meta 档再对比，否则两次跑的数据不可比。
var _meta: int = -1
## 只跑指定关卡（-1 = 全跑）
var _level_filter: int = -1
## 只跑指定手法档（"" = 全跑）
var _skill_filter: String = ""
## 每关每档轮数
var _runs: int = RUNS_PER_LEVEL
## 轮回劫模式：无尽没有"通关率"，唯一的度量是"能撑到第几波"。
var _endless_mode: bool = false
## 无尽局的时长上限要给足：人类档打到第 25 波约需 500–700 模拟秒，
## 沿用正式关卡的 1200 秒虽然能跑完，但会把深水区（30 波以上）整段切掉。
const RUN_LENGTH_ENDLESS: float = 3000.0

# ---- 每轮状态 ----
var _level: int = 0
var _skill: String = "perfect"
var _t: float = 0.0
var _decide_timer: float = 0.0
var _sample_timer: float = 0.0
var _finished: bool = false
var _upgrades_taken: int = 0
var _slams: int = 0
var _dashes: int = 0
var _damage_taken: float = 0.0
var _last_hp: float = 0.0
var _low_hp_time: float = 0.0
var _will_full_time: float = 0.0
var _peak_enemies: int = 0
var _peak_kill_rate: float = 0.0
var _last_kills: int = 0
var _upgrade_stuck: float = 0.0
var _dash_hold: float = 0.0
var _dash_cd: float = 0.0
# ---- 地形感知状态（v1.12）----
## 本局的可走区域。用 group 懒加载：main 是在本脚本之后才把区域节点加进来的，
#  启动时直接取会拿到 null（与 player/敌人那边同一个坑）。
var _arena: ArenaShape = null
## 上一次决策算出的意图方向（供脱困逻辑判断"我在往哪推"）
var _want_dir: Vector2 = Vector2.ZERO
## 上一帧的位置与卡住累计时间
var _last_pos: Vector2 = Vector2.ZERO
var _stuck_time: float = 0.0
## 侧移脱困剩余时间与方向
var _unstick_t: float = 0.0
var _unstick_dir: Vector2 = Vector2.ZERO
## 解锁闸门开关（--gate，v1.1）。
##
## 默认关着，是为了让历史基线可比：v1.0 之前的所有配平数据都是在
## "全卡池"下测的。但真人开局只能抽到 6 张初始卡，两者不是同一个游戏。
## 开着它才能回答"闸门落地之后，四关到底还能不能过"。
var _gate: bool = false
## 本局用技能点解锁了几张卡（闸门开启时才有意义）
var _unlocks: int = 0
## 本局三选一凑不满 3 张的次数：卡池被闸门砍薄的直接证据。
## 计入"不足 3 张"而不是"为 0"——玩家的感觉是"没得选"，不是"卡死"。
var _thin_rolls: int = 0
## 本局一次都没抽到（池空）的次数。这个才是死锁。
var _empty_rolls: int = 0
var _start_hp_pct: float = 1.0
## 开局血量比例（--hp=0.6，v1.1）。
##
## 用来量化"单命"的真实代价：正式关卡的通关率历来是**满血开局**测出来的，
## 而真人进第二关时身上带的是第一关剩下的血。这两者不是同一个游戏。
## 负值表示不覆盖（走 GameState.challenge_hp 的自然继承，模拟里恒为满血）。
var _hp_ratio: float = -1.0

## 单命链模式（--chain，v1.1）。
##
## 普通模式每轮都是独立的一局：满血、满卡池、从第一关开始。
## 而"一条命闯四关"真正的观测量是**一整趟**：第二关开局带的是第一关剩下的血，
## 卡池是本趟一路买出来的，倒了就整趟结束。这些在独立回合里全都被抹掉了。
var _chain: bool = false
## 当前是第几趟（chain 模式）
var _chain_index: int = 0

## 今日一签（--daily=YYYY-MM-DD，v1.19）。
##
## 签局的规则和常规局不同：关卡由签指定、签运会额外施加一到两条劫数、
## 而且**不计通关也不进武志**。这几条都写在 main 里，所以只要在起局前
## 把 GameState 的签状态摆好（daily_day / daily_sign_id / daily_active），
## main._ready() 就会照真人的路径走一遍——模拟测到的是真实签局，不是近似。
##
## 空串 = 常规口径（历史基线那一套，一行未变）。
var _daily: String = ""
## 这一天的签（_ready 里解析一次，_start_run 每轮复用它重设状态）。
var _daily_sign: Dictionary = {}

## 指定本局兵器（--weapon=bow，v1.3）。
##
## 「一轮一把兵器」落地之后，通关率是**兵器的函数**而不是关卡的常数——
## 同一关用棍和用逐日弓完全是两个难度。只测固定一把的话，"human 16%"
## 底下可能藏着某把兵器 0% 的死局。
## 特殊值：
##   "rand" —— 每轮按选兵界面的稀有度权重抽 3 张、再从 3 张里等概率挑 1 张
##             （真人会挑 3 张里最好的，等概率是保守口径）；
##   空串   —— 固定 staff（旧基线口径，保持历史数据可比）。
var _weapon: String = "staff"
## 本轮实际用的兵器（rand 模式每轮重抽，打印在轮首行）
var _run_weapon: String = ""

## 构筑型打法开关（--focus）。
##
## 默认策略拿到 5 件武器之后几乎不再升级武器（见 _choose_upgrade 的 -50），
## 于是武器永远停在 Lv.1–2，任何"把某件练满"的系统都不可能被触发——
## 兵器通灵（v0.7）在默认档下实测就是 4 轮通灵 0 件。
## 这不是配平结论，是打法模型的偏差：真实玩家会集中资源养 1–2 件主力。
##
## 所以这里单独开一个 profile，而不是改默认值——
## 四关的全部历史配平数据都是默认策略跑出来的，改默认行为等于推翻基线。
var _focus_weapons: bool = false
var _samples: Array[Dictionary] = []

# ---- 多轮聚合 ----
## 待跑队列：{level:int, skill:String}
var _queue: Array[Dictionary] = []
var _run_index: int = 0
var _records: Array[Dictionary] = []


## 读取实验参数。
##
## 为什么要用 OS.get_cmdline_user_args() 而不是改常量重编译：
## 一次 XP 扫描要跑好几组倍率，每组 20 轮、每轮 5–6 分钟游戏时间，
## 靠手改常量来回跑既慢又容易忘记改回去。参数化之后同一份代码跑完整个扫描，
## 而且命令行显式写进日志，事后回看能一眼确认这组数据是什么条件跑出来的。
func _parse_args() -> void:
	# 自定义参数必须放在 -- 之后，否则会被 Godot 自己当成引擎参数吃掉
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--xp="):
			_xp_mult = float(a.substr(5))
		elif a.begins_with("--press="):
			_press = float(a.substr(8))
		elif a.begins_with("--hpscale="):
			_hpscale = float(a.substr(10))
		elif a.begins_with("--dmgscale="):
			_dmgscale = float(a.substr(11))
		elif a.begins_with("--countscale="):
			_countscale = float(a.substr(13))
		elif a.begins_with("--earlyscale="):
			_earlyscale = float(a.substr(13))
		elif a.begins_with("--earlyuntil="):
			_earlyuntil = int(a.substr(13))
		elif a.begins_with("--wbias="):
			_wbias = float(a.substr(8))
		elif a.begins_with("--wcap="):
			_wcap = int(a.substr(7))
		elif a.begins_with("--meta="):
			_meta = int(a.substr(7))
		elif a.begins_with("--level="):
			_level_filter = int(a.substr(8))
		elif a.begins_with("--daily="):
			# 今日一签（v1.19）：按某一天的签跑。字符串是日期键，
			# 关卡由签决定（--level= 在这里被忽略），用来验"这一签打不打得动"。
			_daily = a.substr(8)
		elif a.begins_with("--skill="):
			_skill_filter = a.substr(8)
		elif a.begins_with("--runs="):
			_runs = int(a.substr(7))
		elif a == "--endless":
			_endless_mode = true
		elif a == "--freepool":
			_freepool = true
		elif a == "--second":
			_second = true
		elif a == "--focus":
			_focus_weapons = true
		elif a == "--picklog":
			_picklog = true
		elif a == "--gate":
			_gate = true
		elif a == "--chain":
			_chain = true
		elif a.begins_with("--weapon="):
			_weapon = a.substr(9)
			# 拼错的兵器名不会报错，只会让 player 装一把空兵器、数据全废
			if _weapon != "rand" and not UpgradeDB.WEAPONS.has(_weapon):
				print("[BAL] ⚠️ 未知兵器 '%s'，回退 staff" % _weapon)
				_weapon = "staff"
		elif a.begins_with("--hp="):
			_hp_ratio = clampf(float(a.substr(5)), 0.05, 1.0)
		elif a.begins_with("--sp="):
			GameState.skill_per_level = maxi(0, int(a.substr(5)))
		elif a.begins_with("--ehp="):
			LevelDB.endless_hp_exp = float(a.substr(6))
		elif a.begins_with("--edmg="):
			LevelDB.endless_dmg_exp = float(a.substr(7))


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Engine.time_scale = TIME_SCALE
	Engine.physics_ticks_per_second = PHYSICS_HZ
	Engine.max_fps = MAX_FPS
	_parse_args()
	# 今日一签（v1.19）：先定住"哪一天的签"，队列才能按签所指的关卡排。
	# 放在所有队列分支之前——否则普通分支会按 --level 排一串无关的关卡。
	var daily_sign: Dictionary = {}
	if _daily != "":
		daily_sign = DailyDB.sign_of(_daily)
		_daily_sign = daily_sign
		if daily_sign.is_empty():
			print("[BAL] 致命：--daily=%s 读不出签（日期格式应为 YYYY-MM-DD）" % _daily)
			get_tree().quit(1)
			return
		_level_filter = int(daily_sign.get("level", 0))
	if _endless_mode:
		for sk in SKILLS:
			if _skill_filter != "" and String(sk) != _skill_filter:
				continue
			for _i in range(_runs):
				_queue.append({"level": LevelDB.ENDLESS_INDEX, "skill": String(sk)})
	elif _chain:
		# 每趟 = 第一关 → 第二关 → …（倒了就整趟结束，见 _end_run 的跳过逻辑）
		for sk in SKILLS:
			if _skill_filter != "" and String(sk) != _skill_filter:
				continue
			for n in range(_runs):
				for li in range(LevelDB.level_count()):
					_queue.append({"level": li, "skill": String(sk), "chain": n, "first": li == 0})
	else:
		for sk in SKILLS:
			if _skill_filter != "" and String(sk) != _skill_filter:
				continue
			for li in range(LevelDB.level_count()):
				if _level_filter >= 0 and li != _level_filter:
					continue
				for _i in range(_runs):
					_queue.append({"level": li, "skill": String(sk)})
	print("[BAL] ==== 平衡性模拟开始：%d 轮（%.0f 倍速，物理 %dHz）====" % [
		_queue.size(), TIME_SCALE, PHYSICS_HZ
	])
	print("[BAL] ==== 轮回劫曲线：血量 %.3f^波（拐点 %d） ｜ 伤害 %.3f^波（拐点 %d）====" % [
		LevelDB.endless_hp_exp, LevelDB.endless_hp_knee,
		LevelDB.endless_dmg_exp, LevelDB.endless_dmg_knee,
	])
	print("[BAL] ==== 实验条件：XP 倍率 规则×%.2f 额外×%.2f ｜ 后段压力 %s ｜ 血量总闸 %s ｜ 伤害总闸 %s ｜ 密度总闸 %s ｜ 局外成长 %s ｜ 关卡 %s ｜ 手法档 %s ｜ 每档 %d 轮 ====" % [
		Player.SOLO_XP_MULT, _xp_mult, ("关卡自带" if _press < 0.0 else "%.2f" % _press),
		("关卡自带" if _hpscale < 0.0 else "%.2f" % _hpscale),
		("关卡自带" if _dmgscale < 0.0 else "%.2f" % _dmgscale),
		("关卡自带" if _countscale < 0.0 else "%.2f" % _countscale),
		("裸号" if _meta < 0 else "全项 Lv.%d" % _meta),
		("全部" if _level_filter < 0 else LevelDB.level_name(_level_filter)),
		("全部" if _skill_filter == "" else _skill_filter),
		_runs
	])
	if _daily != "":
		# 签局的状态在**每一轮开始前**都重设一次（见 _start_run）：
		# 只要有一轮因为异常路径把 daily_active 清掉，后面的轮次就会
		# 静默退化成"无签的常规局"，而报告里看不出来。
		GameState.daily_day = _daily
		GameState.daily_sign_id = String(daily_sign.get("id", ""))
		GameState.daily_active = true
		print("[BAL] ==== 今日签口径：%s（%s）→ %s ｜ 劫数 %s ====" % [
			DailyDB.title_of(daily_sign, DailyDB.position_of(_daily)),
			String(daily_sign.get("grade", "")),
			LevelDB.level_name(int(daily_sign.get("level", 0))),
			TrialDB.names_of(DailyDB.trial_ids(daily_sign)),
		])
	if _focus_weapons:
		print("[BAL] ==== 选卡策略：构筑型（优先叠主力武器 + 优先拿引子心得 + 通灵必选）====")
	print("[BAL] ==== 开局兵器：%s ====" % _weapon_desc())
	if _freepool:
		print("[BAL] !! 实验口径：兵器卡池全开（freepool，等同 v1.3 之前的五兵器）")
	if _second:
		print("[BAL] !! 实验口径：本命 + 1 把副兵器（%s）" % UpgradeDB.secondary_weapon)
	if _wbias > 0.0:
		UpgradeDB.solo_weight_override = _wbias
		print("[BAL] !! 实验口径：本命兵器卡权重 ×%.2f（规则 %.2f）" % [_wbias, UpgradeDB.SOLO_WEAPON_WEIGHT])
	if _wcap > 0:
		print("[BAL] !! 实验口径：兵器等级上限 %d（默认 %d）" % [_wcap, UpgradeDB.WEAPON_MAX_LEVEL])
		UpgradeDB.weapon_max_override = _wcap
	print("[BAL] ==== 开局血量：%s ====" % ("关卡默认（满血）" if _hp_ratio <= 0.0 else "%.0f%%（带伤）" % (_hp_ratio * 100.0)))
	print("[BAL] ==== 解锁闸门：%s ｜ 每级技能点 %d ====" % [
		"开启（真人卡池：初始 %d 张 + 局内买）" % GameState.STARTER_CARDS.size() if _gate else "关闭（全卡池，历史基线口径）",
		GameState.skill_per_level
	])
	# 只有显式传了参数才覆盖：它们压过关卡自带配置，用于扫描实验
	if _press >= 0.0:
		LevelDB.press_override = _press
	if _hpscale >= 0.0:
		LevelDB.hp_scale_override = _hpscale
	if _dmgscale >= 0.0:
		LevelDB.dmg_scale_override = _dmgscale
	if _countscale >= 0.0:
		LevelDB.count_scale_override = _countscale
	if _earlyscale >= 0.0:
		LevelDB.early_scale_override = _earlyscale
		print("[BAL] !! 实验口径：开局爬坡 ×%.2f（只作用于前几波，线性淡出）" % _earlyscale)
	if _earlyuntil > 0:
		LevelDB.early_until_override = _earlyuntil
		print("[BAL] !! 实验口径：开局爬坡长度 %d 波" % _earlyuntil)
	if _meta >= 0:
		# 直接改字典而不走 buy()：这里不是真实购买，不该产生香蕉币消耗或落盘
		for d in GameState.META_DEFS:
			var k := String(d["key"])
			GameState.meta[k] = mini(_meta, int(d["max"]))
	_start_run()


func _start_run() -> void:
	if _run_index >= _queue.size():
		_report()
		return
	_booting = true
	_finished = false
	var q: Dictionary = _queue[_run_index]
	_level = int(q["level"])
	_skill = String(q["skill"])
	_chain_index = int(q.get("chain", 0))
	_t = 0.0
	_decide_timer = 0.0
	_sample_timer = 0.0
	_upgrades_taken = 0
	_slams = 0
	_dashes = 0
	_damage_taken = 0.0
	_low_hp_time = 0.0
	_will_full_time = 0.0
	_peak_enemies = 0
	_peak_kill_rate = 0.0
	_last_kills = 0
	_upgrade_stuck = 0.0
	_dash_hold = 0.0
	_dash_cd = 0.0
	_unlocks = 0
	_thin_rolls = 0
	_empty_rolls = 0
	_samples.clear()
	# chain 模式只有每趟的第一关才清空"这一趟"的积累；
	# 后续关卡要带着上一关的血、解锁与余点接着打——那才是单命。
	if not _chain or bool(q.get("first", false)):
		_reset_challenge_state()

	get_tree().paused = false
	# 关卡由 LevelDB.selected_level 传给 main.gd，模拟前必须先设好
	LevelDB.selected_level = _level
	# 今日一签（v1.19）：每轮都重设签状态。main._ready() 靠这三个字段
	# 决定要不要施加签运；漏设一次，那一轮就静默变成"无签的常规局"。
	if _daily != "":
		GameState.daily_day = _daily
		GameState.daily_sign_id = String(_daily_sign.get("id", ""))
		GameState.daily_active = true
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	await get_tree().process_frame
	_player = get_tree().get_first_node_in_group("player") as Player
	if _player == null:
		print("[BAL] 致命：找不到 player")
		get_tree().quit(1)
		return
	# 地形引用与初始位置：每轮都是全新实例，不重取会带着上一轮的区域/坐标
	_arena = get_tree().get_first_node_in_group("arena_shape") as ArenaShape
	_last_pos = _player.global_position
	_stuck_time = 0.0
	_unstick_t = 0.0
	_want_dir = Vector2.ZERO
	_player.health_changed.connect(_on_hp_changed)
	if _freepool:
		# 场景已就绪，此时清空只解锁卡池（v1.3 之前的五兵器口径）
		GameState.chosen_weapon = ""
	# 每轮都要重设：每轮都是全新实例化的 player，而 xp_mult_bonus 是实例变量，
	# 不写进 static 正是为了避免上一轮的实验倍率泄漏到后续轮次。
	_player.xp_mult_bonus = _xp_mult
	# 带伤开局（--hp=）：main 已经按 challenge_hp 设过一次血量，
	# 这里在开局后立刻改写，等效于"上一关只给我留下这么多"。
	# 不改 challenge_hp 是因为它会污染下一轮（单命链要单独建模，不是这里）。
	if _hp_ratio > 0.0:
		var mhp := float(_player.stat("max_hp"))
		_player.health = mhp * _hp_ratio
		_player.health_changed.emit(_player.health, mhp)
	# ⚠️ _last_hp 必须在改完血量之后取：它是承伤累计的基准，
	# 取早了会把"开局就少的那部分血"算进总承伤里。
	_last_hp = _player.health
	_start_hp_pct = _player.health / maxf(float(_player.stat("max_hp")), 1.0)
	_booting = false
	if LevelDB.is_endless(_level):
		print("[BAL] ---- 第 %d/%d 轮开始：%s（无终点，手法档 %s，兵器 %s）----" % [
			_run_index + 1, _queue.size(), LevelDB.level_name(_level), _skill, _run_weapon
		])
	else:
		print("[BAL] ---- 第 %d/%d 轮开始：%s（共 %d 波，手法档 %s，兵器 %s）----" % [
			_run_index + 1, _queue.size(), LevelDB.level_name(_level), LevelDB.wave_count(_level), _skill, _run_weapon
		])
	print("[BAL]  时间   波次   等级   血量%   累计击杀   击杀/秒   同屏敌人   武器数   精英")
	if _gate:
		print("[BAL]   起始血量 %.0f%% ｜ 开局已解锁 %d 张 ｜ 技能点 %d"
			% [_start_hp_pct * 100.0, GameState.unlocked_count() + GameState.STARTER_CARDS.size(),
				GameState.skill_points])


func _process(delta: float) -> void:
	if _booting or _player == null or _finished:
		return
	if not is_instance_valid(_player):
		return
	_t += delta

	# 死亡检查必须放在暂停处理之前：阵亡会弹出结算界面并暂停整棵树，
	# 若先走升级分支，会被误判成"卡住的升级界面"，白白等 5 秒才收尾。
	if _player.is_dead:
		_end_run(false)
		return

	# 通关同样会弹结算界面：不在这里收尾的话，会卡在暂停分支里空等 5 秒。
	if _main.get_node_or_null("ResultScreen") != null:
		_end_run(true)
		return

	# 升级界面：按启发式挑一张
	if get_tree().paused:
		_upgrade_stuck += delta
		var screen := _main.get_node_or_null("UpgradeScreen")
		if screen != null and screen.has_method("_pick"):
			_shop_tick()
			var n_opts: int = (screen.get("_options") as Array).size() if screen.get("_options") != null else 0
			if n_opts <= 0:
				_empty_rolls += 1
			elif n_opts < 3:
				_thin_rolls += 1
			screen._pick(_choose_upgrade(screen))
			_upgrades_taken += 1
			# 兜底：选项池为空时 _pick 会直接 return，界面永不关闭 → 整局卡死
			if _upgrade_stuck > 3.0:
				print("[BAL] ! 升级界面卡住 3 秒，强制关闭（选项池可能为空）")
				screen.queue_free()
		elif _upgrade_stuck > 5.0:
			print("[BAL] ! 暂停状态卡住 5 秒，强制恢复")
			get_tree().paused = false
		return
	_upgrade_stuck = 0.0

	_think(delta)
	_tick_move(delta)
	_try_dash(delta)
	_try_slam()

	var n := Enemy.get_active().size()
	if n > _peak_enemies:
		_peak_enemies = n
	if _player.will >= _player.WILL_MAX - 0.5:
		_will_full_time += delta
	if _player.health <= _player.stat("max_hp") * DANGER_HP:
		_low_hp_time += delta

	_sample_timer += delta
	if _sample_timer >= SAMPLE_EVERY:
		_take_sample(_sample_timer)
		_sample_timer = 0.0

	var limit := RUN_LENGTH_ENDLESS if LevelDB.is_endless(_level) else RUN_LENGTH
	if _t >= limit:
		_end_run(false)


# ================= bot 决策 =================

func _think(delta: float) -> void:
	_decide_timer -= delta
	if _decide_timer > 0.0:
		return
	# 手法档的第一处差异：重算走位的频率。
	# perfect 每 0.12 秒重算一次（约等于人类极限），human 每 0.30 秒——
	# 慢半拍意味着贴脸斥力和风筝判断都会滞后，更容易被包住。
	_decide_timer = 0.12 if _skill == "perfect" else 0.30

	var p := _player.global_position
	var want := Vector2.ZERO

	# 1) 贴脸斥力：只有进入危险距离才强力拉开，避免被围住
	var nearest: Enemy = null
	var nd := 1e9
	var panic := Vector2.ZERO
	for e in Enemy.get_active():
		var d := p.distance_to(e.global_position)
		if d < nd:
			nd = d
			nearest = e
		if d < PANIC_DIST and d > 0.01:
			var w := (PANIC_DIST - d) / PANIC_DIST
			panic += (p - e.global_position).normalized() * w
	want += panic * 2.4

	# 2) 风筝：近了推开、远了靠近，维持武器有效射程
	if nearest != null and nd > 0.01:
		var dir := (nearest.global_position - p).normalized()
		if nd < KITE_DIST * 0.85:
			want -= dir * 1.15
		elif nd > ENGAGE_DIST:
			want += dir * 0.85

	# 3) 躲弹：对朝自己飞来的弹体做侧向规避。
	#    不模拟这一点的话，远程敌人（spitter）会被测成"无解墙"，
	#    因为 bot 只会躲 68px 内的贴身单位，对 240px 外的弹幕毫无反应。
	# human 档有 35% 的概率直接跳过本帧的弹幕扫描：模拟"没看见那发弹"
	var dodge_w: float = 0.9 if _skill == "perfect" else 0.45
	if _skill == "human" and randf() < 0.35:
		dodge_w = 0.0
	for s in get_tree().get_nodes_in_group("enemy_projectile"):
		# 必须显式转成 Node2D：分组返回的是 Node 数组，直接取 .global_position
		# 会得到 Variant，GDScript 无法为其推断类型（本项目把该警告当错误）。
		var sp := s as Node2D
		if sp == null:
			continue
		var d := p.distance_to(sp.global_position)
		if d > DODGE_RADIUS or d < 0.01:
			continue
		var sdir := Vector2.from_angle(sp.rotation)
		var to_me := (p - sp.global_position).normalized()
		# 只躲"确实朝自己飞来"的弹：阈值放宽到 0.6，否则会被擦身而过的弹体牵着走。
		# 权重刻意压到 0.9（低于贴身斥力 2.4、风筝 1.15 之下）：
		# 权重给到 2.2 时实测 bot 会陷入"只躲不打"，击杀率掉到 0.2/秒、
		# 敌人堆满上限、等级 200 秒不涨——那是 bot 退化，不是游戏平衡。
		if dodge_w > 0.0 and to_me.dot(sdir) < 0.6:
			continue
		var side := Vector2(-sdir.y, sdir.x)
		if side.dot(to_me) < 0.0:
			side = -side
		want += side * (1.0 - d / DODGE_RADIUS) * dodge_w

	# 4) 拾取：吸引到最近的经验球（血少时不贪）
	var best_gem: Node2D = null
	var best_d := LURE_RADIUS
	for g in get_tree().get_nodes_in_group("xp_gem"):
		var g2 := g as Node2D
		if g2 == null:
			continue
		var d := p.distance_to(g2.global_position)
		if d < best_d:
			best_d = d
			best_gem = g2
	if best_gem != null and _player.health > _player.stat("max_hp") * DANGER_HP:
		want += (best_gem.global_position - p).normalized() * 0.55

	# 5) 没有明确意图时保持移动，避免站着挨打
	if want.length_squared() < 0.01:
		want = Vector2.RIGHT.rotated(randf() * TAU)

	# 6) 地形：贴墙与绕障（v1.12）。必须放在归一化之前——
	#    它是"叠加到意图上的修正量"，归一化之后再加就把修正量的权重吃掉了。
	want += _terrain_force(p, want)

	_want_dir = want.normalized()


## 贴墙 / 绕障的修正向量。
##
## 分工刻意简单：**斥力负责"尽量不去贴"，侧移（_tick_move）负责"贴上了还能出来"**。
## 不做寻路——bot 需要的不是最优路径，而是"别顶着墙原地不动"。
## 真正的卡死几乎都发生在两面墙的夹角上，斥力在那里互相抵消，
## 所以必须有侧移兜底，光有斥力是不够的。
func _terrain_force(p: Vector2, want: Vector2) -> Vector2:
	var f := Vector2.ZERO
	# 边界：越靠边，往中心拉得越狠
	if _arena == null or not _arena.is_valid():
		_arena = get_tree().get_first_node_in_group("arena_shape") as ArenaShape
	if _arena != null and _arena.is_valid():
		var edge := _arena.distance_to_edge(p)
		if edge < WALL_KEEP:
			var w := (WALL_KEEP - edge) / WALL_KEEP
			f += (_arena.bounds_center() - p).normalized() * w * 1.8
	# 障碍物：先推离，再补一份切向绕行（正对着石头时纯斥力会变成"顶着不动"）
	for o in get_tree().get_nodes_in_group("obstacle"):
		var op := o as Node2D
		if op == null:
			continue
		var d := p.distance_to(op.global_position)
		if d > OBS_KEEP or d < 0.01:
			continue
		var away := (p - op.global_position).normalized()
		var w2 := (OBS_KEEP - d) / OBS_KEEP
		f += away * w2 * 2.0
		if want.length_squared() > 0.01 and away.dot(want.normalized()) < -0.4:
			var t := Vector2(-away.y, away.x)
			if t.dot(want) < 0.0:
				t = -t
			f += t * w2 * 1.6
	return f


## 移动执行 + 卡死兜底（v1.12）。
##
## 判定"卡住"用的是**实际位移 vs 意图移速**，而不是"位置没变"：
## 被墙 clamp 时玩家坐标确实在变（沿墙滑动），但那不是玩家想去的地方，
## 所以要看"走了多远"而不是"有没有动"。
func _tick_move(delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var p := _player.global_position
	var moved := p.distance_to(_last_pos)
	_last_pos = p
	var speed := maxf(float(_player.stat("speed")), 1.0)
	var intend := _want_dir.length()
	if intend > 0.5 and moved < speed * delta * STUCK_MOVE_RATIO:
		_stuck_time += delta
	else:
		_stuck_time = maxf(0.0, _stuck_time - delta * 2.0)
	# 0.35 秒还没走出去就侧移：短于这个值，正常的转向/起步会被误判成卡住
	if _stuck_time > 0.35 and _unstick_t <= 0.0:
		_stuck_time = 0.0
		_unstick_t = UNSTICK_TIME
		var perp := Vector2(-_want_dir.y, _want_dir.x)
		if perp.length_squared() < 0.01:
			perp = Vector2.RIGHT.rotated(randf() * TAU)
		perp = perp.normalized()
		# 往"更靠区域中心"的那一侧绕：在墙角上这比随机一侧的成功率高得多
		if _arena != null and _arena.is_valid():
			if perp.dot(_arena.bounds_center() - p) < 0.0:
				perp = -perp
		elif randf() < 0.5:
			perp = -perp
		_unstick_dir = perp
	if _unstick_t > 0.0:
		_unstick_t -= delta
		_apply_input(_unstick_dir)
	else:
		_apply_input(_want_dir)


func _apply_input(dir: Vector2) -> void:
	_release_move()
	if dir.x > 0.3:
		Input.action_press("move_right")
	elif dir.x < -0.3:
		Input.action_press("move_left")
	if dir.y > 0.3:
		Input.action_press("move_down")
	elif dir.y < -0.3:
		Input.action_press("move_up")


func _release_move() -> void:
	Input.action_release("move_left")
	Input.action_release("move_right")
	Input.action_release("move_up")
	Input.action_release("move_down")


## 煞意满了就放解放阴丹。与旧合击不同，煞意只靠命中累积，
## 所以这里是"打得多 → 放得多"的正循环，也是第二关唯一的翻盘手段之一。
func _try_slam() -> void:
	if _player.will >= _player.WILL_MAX - 0.1:
		if _player.release_slam():
			_slams += 1


## 危险时闪避。闪避是无敌帧的唯一稳定来源，不模拟它会严重低估 survivability。
func _try_dash(delta: float) -> void:
	_dash_cd -= delta
	if _dash_hold > 0.0:
		_dash_hold -= delta
		if _dash_hold <= 0.0:
			Input.action_release("player_dash")
		return
	if _dash_cd > 0.0 or _player.is_dashing:
		return
	# human 档：闪避要"想起来才按"，且触发距离更近（反应慢），
	# 35% 的概率整帧放弃闪避。无敌帧是生存的核心资源，砍它最能拉开两档差距。
	var trigger: float = DASH_TRIGGER_DIST
	if _skill == "human":
		if randf() < 0.35:
			return
		trigger = DASH_TRIGGER_DIST * 0.75
	var p := _player.global_position
	for e in Enemy.get_active():
		if p.distance_to(e.global_position) < trigger:
			Input.action_press("player_dash")
			_dash_hold = 0.1
			_dash_cd = 1.4
			_dashes += 1
			return


## 升级选择启发式：先铺满武器，之后按 回风煞刃 > 煞意 > 桃园 > 藤蔓 > 风 的优先级
func _choose_upgrade(screen: Node) -> int:
	var opts = screen.get("_options")
	if opts == null or opts.size() == 0:
		return 0
	# human 档有 30% 概率随便选一张，模拟"没看清就点了"
	if _skill == "human" and randf() < 0.30:
		var rand_i: int = randi() % opts.size()
		if _picklog:
			_log_pick("随机", opts, rand_i)
		return rand_i
	var prio := {"jingu": 5.0, "will": 4.0, "peach": 3.0, "vine": 2.0, "wind": 1.0}
	var best_i := 0
	var best_score := -1e9
	for i in range(opts.size()):
		var o: Dictionary = opts[i]
		var score := 0.0
		var kind := String(o.get("kind", ""))
		if kind == "evolve":
			# 通灵是构筑里程碑，任何一个懂行的玩家都会立刻点它
			score += 400.0
		elif kind == "weapon":
			if _focus_weapons:
				var wc := _player.weapon_count()
				var owned_lv := int(_player.owned.get(String(o.get("id", "")), 0))
				if owned_lv > 0:
					score += 150.0          # 主力往死里叠
				elif wc < 4:
					score += 100.0          # 先铺够 4 件
				else:
					score += 10.0
			else:
				score += 100.0 if _player.weapon_count() < 5 else -50.0
		elif _focus_weapons:
			# 已凑到门槛的兵器的引子心得：学到了这套系统的人会专门去拿
			if _is_wanted_catalyst(String(o.get("id", ""))):
				score += 200.0
		score += float(prio.get(String(o.get("tag", "")), 0.5))
		score += randf() * 0.4
		if score > best_score:
			best_score = score
			best_i = i
	if _picklog:
		_log_pick("启发", opts, best_i)
	return best_i


## 选卡明细日志（--picklog）：一行一次选卡，带轮号/时间/等级/候选/选中，
## 便于与"阵亡第 N 波"逐行对照，定位早死局的第一块多米诺骨牌。
func _log_pick(mode: String, opts: Array, idx: int) -> void:
	var names: Array[String] = []
	for o in opts:
		var o_d: Dictionary = o
		var nm := String(o_d.get("id", "?"))
		if String(o_d.get("kind", "")) == "weapon":
			nm += "(兵)"
		names.append(nm)
	print("[PICK] R%d t=%.0fs Lv%d %s 候选[%s] -> %s" % [
		_run_index + 1, _t, int(_player.level), mode, " | ".join(names), names[idx]
	])


## 每轮开始前把「挑战」状态清干净（v1.1）。
##
## v1.0 引入单命之后，main.gd 会在通关时把剩余血量写进 GameState.challenge_hp，
## 下一局开局就继承它。对真人这条是对的；对模拟器是灾难——
## 同一关连跑 16 轮时，第 2 轮会以第 1 轮剩下的血量开局，
## "16 轮通关率"测的就不再是这一关的难度，而是一条越来越虚的血线。
##
## ⚠️ 死亡会自动 wipe（_settle_challenge），所以通关率越高的关污染越彻底，
## 恰好是第一关这种"必须 100%"的关最脏。
func _reset_challenge_state() -> void:
	# v1.3 开局会弹「选兵器」三选一，没选过 main.gd 就不启动波次；
	# 模拟里没有玩家点卡，会永远卡在第 1 波、0 敌人（日志里"暂停状态卡住"
	# 就是这么来的）。与 smoke_test.gd 口径一致。
	# v1.3 配平起兵器成了难度变量：默认仍固定 staff（旧基线可比），
	# --weapon= 换成指定兵器或 rand（三选一模拟）。
	_run_weapon = _resolve_weapon()
	# 实验口径 --freepool：chosen_weapon 仍然要先设好——
	# main._ready 里"没选过兵器就弹卡、不启动波次"的闸门在等它，
	# 留空串会让整局卡在第 1 波、0 敌人 0 击杀（第一版就这么挂了 900 秒）。
	# 等场景跑起来之后再清空：闸门只看 _ready 那一刻，清空只影响卡池。
	GameState.chosen_weapon = _run_weapon
	if _second:
		# 温和版方案 A：本命之外再给一把副兵器（随机，非本命、非重复）
		var others: Array[String] = []
		for wid in UpgradeDB.WEAPONS.keys():
			if String(wid) != _run_weapon:
				others.append(String(wid))
		UpgradeDB.secondary_weapon = others[randi() % others.size()] if not others.is_empty() else ""
	else:
		UpgradeDB.secondary_weapon = ""
	GameState.challenge_hp = -1.0
	# v1.3/v1.4 跨关构筑继承是单命链的另一半：通关 carry_build 会把
	# 本关拿到的构筑与等级带进"下一关"。独立回合口径下必须一并清空，
	# 否则重演 v1.1 的跨轮污染——只是方向相反：通关率越高的兵器，
	# 后面的轮继承构筑越肥，会把"简单"系统性报得更简单。
	GameState.challenge_owned.clear()
	GameState.challenge_level_lv = 1
	GameState.unlock_gate = _gate
	if _gate:
		# 每轮都从"初始 6 张 + 0 点"起步：这是保守口径
		# （真人打完第一关会有点数余额带进第二关），
		# 保守口径下还能过，说明数值没有卡在资源上。
		GameState.unlocked_cards.clear()
		GameState.skill_points = 0


## 解析 --weapon=：空串/staff 等具体兵器名直接用；
## "rand" 按选兵界面的稀有度权重抽 3 张、再等概率挑 1 张（保守口径，
## 真人还会挑 3 张里最好的）。抽不出 3 张时兜底 staff。
func _resolve_weapon() -> String:
	if _weapon != "rand":
		return "staff" if _weapon == "" else _weapon
	var choices := UpgradeDB.random_weapon_choices(3)
	if choices.is_empty():
		return "staff"
	return choices[randi() % choices.size()]


## 实验条件行里的兵器描述
func _weapon_desc() -> String:
	if _weapon == "rand":
		return "rand（每轮三选一，稀有度加权）"
	return "固定 %s（%s）" % [_weapon, UpgradeDB.weapon_name(_weapon)]


## 闸门开启时的「买卡」行为（v1.1）。
##
## 真人会在两关之间逛商城，但技能点是局内挣的，所以局内也在心里盘算
## "这一张现在买不买"。这里模拟一个贪心玩家：
##   1. 武器没铺够时先买最便宜的**未解锁武器**
##   2. 买不起那件武器（或武器已够）就退而买最便宜的未解锁被动
##   3. 买得起立刻买（不"攒点买史诗"——那是另一种打法，留作对照）
##
## 第 2 条是刻意加的：只盯着武器的话，第一关攒的 7~8 点永远差一口气的 10 点，
## 一整关下来一张卡都买不到（实测 16 轮全部"解锁 0 张"）。
## 真人不会这么攒——买不起大的就先买小的，手里有东西才有得玩。
##
## 不模拟"留着点数买香蕉"：香蕉要用香蕉币买，两条货币不互通。
func _shop_tick() -> void:
	if not _gate or _player == null:
		return
	# 一次升级最多连买几张：点数攒多了确实会一次买两张，但不可能无限买。
	for _i in range(8):
		var target := ""
		var best_price := 1 << 30
		if _player.weapon_count() < 5 and _unlocked_weapon_count() < 5:
			for up in UpgradeDB.UPGRADES:
				var id := String(up["id"])
				if GameState.is_card_unlocked(id):
					continue
				if String(up.get("kind", "passive")) != "weapon":
					continue
				var price := UpgradeDB.card_price(id)
				if price < best_price:
					best_price = price
					target = id
		if target == "" or GameState.skill_points < best_price:
			target = ""
			best_price = 1 << 30
			for up in UpgradeDB.UPGRADES:
				var id := String(up["id"])
				if GameState.is_card_unlocked(id):
					continue
				if String(up.get("kind", "passive")) == "weapon":
					continue
				var price := UpgradeDB.card_price(id)
				if price < best_price:
					best_price = price
					target = id
		if target == "" or GameState.skill_points < best_price:
			return
		if not GameState.unlock_card(target, best_price):
			return
		_unlocks += 1


## 当前已解锁（含开局自带）的武器数量。
func _unlocked_weapon_count() -> int:
	var n := 0
	for up in UpgradeDB.UPGRADES:
		if String(up.get("kind", "passive")) != "weapon":
			continue
		if GameState.is_card_unlocked(String(up["id"])):
			n += 1
	return n


## 这条被动是不是"某件已够等级的兵器正缺的引子"。
## 只在构筑型打法下用于加分，不影响默认策略。
func _is_wanted_catalyst(passive_id: String) -> bool:
	if passive_id == "":
		return false
	for wid in UpgradeDB.EVOLUTIONS:
		var ev: Dictionary = UpgradeDB.EVOLUTIONS[wid]
		if String(ev["catalyst"]) != passive_id:
			continue
		if int(_player.owned.get(String(passive_id), 0)) > 0:
			continue
		if int(_player.owned.get("w_" + String(wid), 0)) + 1 >= int(ev["req"]):
			return true
	return false


# ================= 采样与报告 =================

## 只在掉血时累计，回复不抵扣——这样"总承伤"能反映真实压力
func _on_hp_changed(cur: float, _max: float) -> void:
	if _last_hp > 0.0 and cur < _last_hp:
		_damage_taken += _last_hp - cur
	_last_hp = cur


func _take_sample(window: float) -> void:
	var kills := _player.kill_count
	var kps := float(kills - _last_kills) / maxf(window, 0.001)
	_last_kills = kills
	if kps > _peak_kill_rate:
		_peak_kill_rate = kps
	var hp_pct := _player.health / maxf(_player.stat("max_hp"), 1.0)
	var elites := _elite_count()
	_samples.append({
		"t": float(_main.get("elapsed_time")),
		"wave": int(_main.get("wave_index")) + 1,
		"lv": _player.level,
		"hp": hp_pct,
		"kills": kills,
		"kps": kps,
		"enemies": Enemy.get_active().size(),
		"weapons": _player.weapon_count(),
		"elites": elites,
	})
	# 实时打印：便于观察进度，进程被 kill 时也能保留已跑完的数据
	print("[BAL]  %5.0fs  %2d/%-2d  Lv.%-3d  %5.1f%%  %8d  %8.2f  %8d  %6d  %s" % [
		float(_main.get("elapsed_time")), int(_main.get("wave_index")) + 1,
		int(_main.get("wave_total")),
		_player.level, hp_pct * 100.0,
		kills, kps, Enemy.get_active().size(), _player.weapon_count(),
		("精英×%d" % elites) if elites > 0 else "-"
	])


## 按 type_id 精确统计精英。
## 不能用血量阈值：后期难度系数会把 golem（基础 460）放大到 2600+，
## 用 800 当阈值会把坦克也数成精英，出现"精英×5"这种假数据。
func _elite_count() -> int:
	var n := 0
	for e in Enemy.get_active():
		if e.type_id in ["yeti", "golem", "warden"]:
			n += 1
	return n


## 把结局写进 RunStats 再取快照（v1.16）。
## 单独成函数是因为它有一个**顺序**要求：判语读快照里的 died / progress，
## set_outcome 必须在 snapshot 之前。写成一行链式调用容易被人调换顺序。
func _snapshot_with_outcome(won: bool, reached: int, total: int) -> Dictionary:
	RunStats.set_outcome(not won, reached, total)
	return RunStats.snapshot()


func _end_run(won: bool) -> void:
	if _finished:
		return
	_finished = true
	_release_move()
	Input.action_release("player_dash")

	var t := float(_main.get("elapsed_time"))
	var wave_reached := int(_main.get("wave_index")) + 1
	var wave_total := int(_main.get("wave_total"))
	if not won:
		# 阵亡时 wave_index 指向当前未清完的那一波，人类视角是"打到第 N 波"
		wave_reached = int(_main.get("wave_index"))
	var will_ratio := (_will_full_time / _t * 100.0) if _t > 0.0 else 0.0
	var low_ratio := (_low_hp_time / _t * 100.0) if _t > 0.0 else 0.0

	_records.append({
		"level": _level,
		"skill": _skill,
		"won": won,
		"time": t,
		"wave": wave_reached,
		"wave_total": wave_total,
		"level_lv": _player.level,
		"kills": _player.kill_count,
		"dmg": _damage_taken,
		"peak": _peak_enemies,
		"upgrades": _upgrades_taken,
		"slams": _slams,
		"dashes": _dashes,
		"will": will_ratio,
		"low": low_ratio,
		"weapons": _player.weapon_count(),
		"evolved": _player.evolved_weapons().size(),
		# 闸门相关（v1.1）：本局解锁几张卡、三选一被砍薄几次、有没有抽空过
		"unlocks": _unlocks,
		"thin": _thin_rolls,
		"empty": _empty_rolls,
		"start_hp": _start_hp_pct,
		"sp": GameState.skill_points,
		"chain": _chain_index,
		# 演武录（v0.9）：把本局的战斗统计一并存档，聚合时用来校准判语阈值。
		# 结局（v1.16）必须在 snapshot() 之前写：判语用 died/progress 判
		# 「半路折了 / 就差一步」，不写的话模拟里这两条永远不出现。
		"rev": _snapshot_with_outcome(won, wave_reached, wave_total),
	})

	# 演武录：顺带交叉校验——这里的 _damage_taken 是 balance_sim 自己量的，
	# RunStats 是游戏内埋点量的，两者不一致就说明某一边的埋点漏了。
	var rev0: Dictionary = _records[_records.size() - 1].get("rev", {})
	print("[BAL]       演武录：击杀 %.0f/分 · 承伤 %.0f（自检 %.0f）· 掉命 %.2f（每分钟 %.2f）· 暴击 %.0f%% · 最长连杀 %d · 险境 %.0f%%"
		% [float(rev0.get("kills_per_min", 0.0)), float(rev0.get("taken", 0.0)), _damage_taken,
			float(rev0.get("lives", 0.0)), float(rev0.get("lives_per_min", 0.0)),
			float(rev0.get("crit_rate", 0.0)),
			int(rev0.get("best_streak", 0)), float(rev0.get("danger_ratio", 0.0)) * 100.0])

	# 逐轮判语（v0.10）：聚合看得出"哪条命中多"，看不出"是不是同一批局总被念同一句"。
	# 两条一起印，才能分辨"普遍问题"和"少数局的极端情况"。
	var vnames: Array[String] = []
	for f in RunStats.verdicts(rev0):
		vnames.append(String((LoreDB.review_text(String(f)) as Dictionary).get("title", String(f))))
	print("[BAL]       判语：%s" % "、".join(vnames))

	print("[BAL] 第 %d 轮结束：%s［%s］%s 第 %d/%d 波 · %.0fs · Lv.%d · 击杀 %d · 承伤 %.0f · 峰值敌人 %d"
		% [_run_index + 1, LevelDB.level_name(_level), _skill,
			"通关" if won else "阵亡", wave_reached, wave_total,
			t, _player.level, _player.kill_count, _damage_taken, _peak_enemies])
	# 通灵（v0.7）：把本局通灵出的形态打印出来。
	# 不打印的话，"通灵在真实模拟里到底出没出现"永远只能靠猜——
	# 一旦某件兵器的条件写错，四轮全 0 也会被当成运气。
	if _player.evolved_weapons().is_empty():
		print("[BAL]       本局通灵：无")
	else:
		var names: Array[String] = []
		for wid in _player.evolved_weapons():
			names.append(UpgradeDB.evolve_name(wid))
		print("[BAL]       本局通灵：%s" % "、".join(names))

	if _gate:
		print("[BAL]       闸门：本局解锁 %d 张（余 %d 点）· 三选一不足 3 张 %d 次 · 抽空 %d 次 · 起始血量 %.0f%%"
			% [_unlocks, GameState.skill_points, _thin_rolls, _empty_rolls, _start_hp_pct * 100.0])

	# 释放整棵战斗树（含可能存在的结算界面），为下一轮腾出干净环境
	_player = null
	_main.queue_free()
	_main = null
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().paused = false

	if _chain and not won:
		# 倒了这一趟就结束：本趟剩下的关卡不再打。
		# 不做跳过的话，"一条命走多远"会被后面那些满血重开的关卡冲淡，
		# 测出来的还是"每关独立通关率"，而不是这趟的结局。
		_run_index = _next_chain_start(_run_index)
	else:
		_run_index += 1
	_start_run()


## chain 模式：从 i 之后找下一趟的起点（队列里 "first" 的那一项）。
## 找不到就返回队列长度，让 _start_run 走正常的收尾（出报告）。
func _next_chain_start(i: int) -> int:
	for j in range(i + 1, _queue.size()):
		if bool((_queue[j] as Dictionary).get("first", false)):
			return j
	return _queue.size()


## 单命链（--chain）的聚合：一条命能走多远。
##
## 口径与逐关通关率**完全不同**，所以单独一张表：
## 逐关问的是"这一关难不难"，这里问的是"这一趟通常在第几关断"。
## 后者才是"单命"这条规则真正的观测量——
## 平均最深 1.2 关说明规则太狠（玩家几乎看不到第二关），
## 平均 3.5 关说明它几乎没有存在感。
func _report_chain() -> void:
	if not _chain:
		return
	var by: Dictionary = {}
	for r in _records:
		var ci := int(r.get("chain", 0))
		if not by.has(ci):
			by[ci] = {"deepest": 0, "kills": 0, "time": 0.0, "clears": 0, "skill": String(r["skill"])}
		var d: Dictionary = by[ci]
		d["deepest"] = maxi(int(d["deepest"]), int(r["level"]) + 1)
		d["kills"] = int(d["kills"]) + int(r["kills"])
		d["time"] = float(d["time"]) + float(r["time"])
		if bool(r["won"]):
			d["clears"] = int(d["clears"]) + 1
	print("")
	print("[BAL] ================== 单命链（一条命走多远） ==================")
	var keys: Array = by.keys()
	keys.sort()
	var sum_deep := 0.0
	var dist := {}
	var full := 0
	for k in keys:
		var d: Dictionary = by[k]
		var deep := int(d["deepest"])
		dist[deep] = int(dist.get(deep, 0)) + 1
		sum_deep += float(deep)
		if deep >= LevelDB.level_count():
			full += 1
		print("[BAL]  第 %d 趟［%s］：走到第 %d 关　通关 %d 关　总击杀 %d　总时长 %.0fs"
			% [int(k) + 1, String(d["skill"]), deep, int(d["clears"]),
				int(d["kills"]), float(d["time"])])
	var n := maxf(float(keys.size()), 1.0)
	print("[BAL] ---- 共 %d 趟 ----" % keys.size())
	print("[BAL]   平均最深      : %.2f 关" % (sum_deep / n))
	var parts: Array[String] = []
	for i in range(1, LevelDB.level_count() + 1):
		parts.append("第 %d 关 %d 趟" % [i, int(dist.get(i, 0))])
	print("[BAL]   断在哪一关    : %s" % "，".join(parts))
	print("[BAL]   全通（四关）  : %d / %d 趟" % [full, keys.size()])


func _report() -> void:
	Engine.time_scale = 1.0
	print("")
	print("[BAL] ================== 聚合结果 ==================")
	print("[BAL]  轮次   关卡              手法      结果    到达波次   耗时     等级   击杀   承伤   峰值敌人  升级  棍法  闪避  棍意满")
	for i in range(_records.size()):
		var r: Dictionary = _records[i]
		print("[BAL]   %d   %-16s  %-8s  %s   %2d/%-2d   %5.0fs  Lv.%-3d  %5d  %6.0f  %8d  %4d  %4d  %4d  %5.1f%%" % [
			i + 1,
			LevelDB.level_name(int(r["level"])),
			String(r["skill"]),
			"通关" if bool(r["won"]) else "阵亡",
			int(r["wave"]), int(r["wave_total"]),
			float(r["time"]), int(r["level_lv"]), int(r["kills"]), float(r["dmg"]),
			int(r["peak"]), int(r["upgrades"]), int(r["slams"]), int(r["dashes"]),
			float(r["will"])
		])

	print("")
	_report_endless()
	_report_chain()
	for li in range(LevelDB.level_count()):
		for sk in SKILLS:
			var rows: Array[Dictionary] = []
			for r in _records:
				if int(r["level"]) == li and String(r["skill"]) == String(sk):
					rows.append(r)
			if rows.is_empty():
				continue
			var wins := 0
			var sum_wave := 0.0
			var sum_time := 0.0
			var sum_lv := 0.0
			var sum_dmg := 0.0
			var sum_peak := 0.0
			var sum_low := 0.0
			var sum_will := 0.0
			var sum_evo := 0.0
			var sum_dps := 0.0
			var sum_tpm := 0.0
			var sum_lives := 0.0
			var sum_lpm := 0.0
			var sum_crit := 0.0
			var sum_streak := 0.0
			var sum_top := 0.0
			var sum_unlocks := 0.0
			var sum_thin := 0.0
			var sum_empty := 0.0
			var sum_shp := 0.0
			var sum_sp := 0.0
			# 到达波次的**分布**（v1.14）。单兵器时代的成绩是双峰的：
			# 一群死于开局密度、一群滚起来打到末波，平均值会把两群糊成一个
			# 中间数——看着"还行"，其实一条连续通关的都没有。
			# 分布本身才能回答"有没有断崖"：好几局停在同一个波次 = 那道墙的具体位置。
			var wave_list: Array[int] = []
			# 判语命中分布（v0.10）：判语阈值此前只在第一关与第四关校过，
			# 中间两关是不是每局都被念同一句，全靠这里跑出来才知道。
			# 一条判语在 16 轮里命中 14 次以上 = 它已经变成背景噪音，阈值该调了。
			var vsum: Dictionary = {}
			for r in rows:
				if bool(r["won"]):
					wins += 1
				var rv: Dictionary = r.get("rev", {})
				for f in RunStats.verdicts(rv):
					var fk := String(f)
					vsum[fk] = int(vsum.get(fk, 0)) + 1
				sum_dps += float(rv.get("dps", 0.0))
				sum_tpm += float(rv.get("taken_per_min", 0.0))
				sum_lives += float(rv.get("lives", 0.0))
				sum_lpm += float(rv.get("lives_per_min", 0.0))
				sum_crit += float(rv.get("crit_rate", 0.0))
				sum_streak += float(rv.get("best_streak", 0))
				var srcs: Array = rv.get("srcs", [])
				if not srcs.is_empty():
					sum_top += float((srcs[0] as Array)[1])
				sum_wave += float(r["wave"])
				wave_list.append(int(r["wave"]))
				sum_time += float(r["time"])
				sum_lv += float(r["level_lv"])
				sum_dmg += float(r["dmg"])
				sum_peak += float(r["peak"])
				sum_low += float(r["low"])
				sum_will += float(r["will"])
				sum_evo += float(r.get("evolved", 0))
				sum_unlocks += float(r.get("unlocks", 0))
				sum_thin += float(r.get("thin", 0))
				sum_empty += float(r.get("empty", 0))
				sum_shp += float(r.get("start_hp", 1.0))
				sum_sp += float(r.get("sp", 0))
			var n := maxf(float(rows.size()), 1.0)
			print("[BAL] ---- %s［%s 档］（%d 轮）----" % [LevelDB.level_name(li), String(sk), rows.size()])
			print("[BAL]   通关率        : %d/%d（%.0f%%）" % [wins, rows.size(), float(wins) / n * 100.0])
			print("[BAL]   平均到达波次  : %.1f / %d ｜ 分布 %s" % [
				sum_wave / n, LevelDB.wave_count(li), _wave_spread(wave_list)])
			var early_die := 0
			var wc: int = LevelDB.wave_count(li)
			for w in wave_list:
				if float(w) <= float(wc) * 0.35:
					early_die += 1
			print("[BAL]   早折比例      : %d/%d（死在 35%% 波次以内；高 = 开局密度压不住）" % [
				early_die, wave_list.size()])
			print("[BAL]   平均耗时      : %.0f 秒" % (sum_time / n))
			print("[BAL]   平均等级      : Lv.%.1f" % (sum_lv / n))
			print("[BAL]   平均承伤      : %.0f" % (sum_dmg / n))
			print("[BAL]   平均敌人峰值  : %.0f" % (sum_peak / n))
			print("[BAL]   平均危险血量  : %.1f%%" % (sum_low / n))
			print("[BAL]   平均棍意满时间: %.1f%%" % (sum_will / n))
			print("[BAL]   平均通灵件数  : %.1f 件" % (sum_evo / n))
			print("[BAL]   平均 DPS      : %.0f（仅参考，判语不用它——跨关差 20 倍）" % (sum_dps / n))
			print("[BAL]   平均掉命      : %.2f 条（每分钟 %.2f，判语阈值 0.95）"
				% [sum_lives / n, sum_lpm / n])
			print("[BAL]   平均暴击率    : %.1f%%" % (sum_crit / n))
			print("[BAL]   最长连杀      : %.1f" % (sum_streak / n))
			print("[BAL]   输出集中度    : %.0f%%（独撑 70 / 太散 34）" % (sum_top / n * 100.0))
			var vparts: Array[String] = []
			for f in LoreDB.review_flags():
				var c := int(vsum.get(String(f), 0))
				vparts.append("%s %d/%d" % [String((LoreDB.review_text(String(f)) as Dictionary).get("title", f)), c, rows.size()])
			print("[BAL]   判语命中      : %s" % "，".join(vparts))
			if _gate:
				print("[BAL]   平均解锁卡数  : %.1f 张（局末余 %.1f 点）" % [sum_unlocks / n, sum_sp / n])
				print("[BAL]   起始血量      : %.0f%%（应恒为 100%%，否则是跨轮污染）" % (sum_shp / n * 100.0))
				print("[BAL]   三选一不足    : %.1f 次/局 ｜ 抽空 %.1f 次/局（抽空 >0 = 死锁风险）"
					% [sum_thin / n, sum_empty / n])
			_verdict(li, String(sk), float(wins) / n, sum_peak / n, sum_low / n)
			print("")

	print("[BAL] ==== 平衡性模拟结束 ====")
	get_tree().quit(0)


## 各关 human 档的目标通关率区间。
##
## 各关的定位是刻意分开的，配平时以 human 档为准（perfect 的规避能力超过人类，
## 只看它必然得出偏乐观的结论）：
##   第一关 教学 —— 几乎必过，通关率低于 75% 就是劝退
##   第二关 艰难 —— 10%–70%，要反复试但每次都"差一点"
##   第三关 极难 —— 20%–50%，更低变劝退墙，更高则失去"极难"
##   第四关 终章 —— 15%–55%，全篇最窄：至此玩家已经有完整的局外成长，
##              "打不过"更多来自手法而不是数值，所以下限比第三关更低一点
## 表比代码短，是为了新增关卡时只加一行，而不是再改一遍 if/elif 链。
const TARGET_CLEAR: Array[Dictionary] = [
	{"label": "第一关", "min": 0.75, "max": 1.01, "desc": "容易通关"},
	{"label": "第二关", "min": 0.10, "max": 0.70, "desc": "艰难但可通关"},
	{"label": "第三关", "min": 0.20, "max": 0.50, "desc": "极难：要构筑也要手法"},
	{"label": "第四关", "min": 0.15, "max": 0.55, "desc": "终章：最难，但每一波都有解法"},
]

## 超出表范围时退回第二关的区间：宁可给个保守区间，也不要静默跳过判定。
## 轮回劫的聚合口径与正式关卡完全不同：
##   没有通关率（永远不会有 won=true），取而代之的是到达波次的**分布**。
##   中位数比均值更值得看——均值会被"某一局运气好冲到很高"拉偏，
##   而这里想回答的问题是"一个普通玩家通常死在哪一波"。
func _report_endless() -> void:
	var rows: Array[Dictionary] = []
	for r in _records:
		if int(r["level"]) == LevelDB.ENDLESS_INDEX:
			rows.append(r)
	if rows.is_empty():
		return
	for sk in SKILLS:
		var sub: Array[Dictionary] = []
		for r in rows:
			if String(r["skill"]) == String(sk):
				sub.append(r)
		if sub.is_empty():
			continue
		var waves: Array = []
		var times: Array = []
		var lv_sum := 0.0
		var kill_sum := 0.0
		var evo_sum := 0.0
		for r in sub:
			waves.append(int(r["wave"]))
			times.append(float(r["time"]))
			lv_sum += float(r["level_lv"])
			kill_sum += float(r["kills"])
			evo_sum += float(r.get("evolved", 0))
		waves.sort()
		times.sort()
		var n := maxf(float(sub.size()), 1.0)
		print("[BAL] ---- %s［%s 档］（%d 轮）----" % [LevelDB.level_name(LevelDB.ENDLESS_INDEX), String(sk), sub.size()])
		print("[BAL]   到达波次      : 最低 %d ／ 中位 %d ／ 最高 %d（平均 %.1f）" % [
			int(waves[0]), int(waves[waves.size() / 2]), int(waves[waves.size() - 1]),
			_sum(waves) / n
		])
		print("[BAL]   存活时长      : 中位 %.0f 秒 ／ 平均 %.0f 秒" % [
			float(times[times.size() / 2]), _sum(times) / n
		])
		print("[BAL]   平均等级      : Lv.%.1f　　平均击杀：%.0f" % [lv_sum / n, kill_sum / n])
		print("[BAL]   平均通灵件数  : %.1f 件" % (evo_sum / n))
		# 目标区间：mean-run 落在 12–28 波之间。
		#   < 12 波 —— 比第四关还短，玩家会觉得"无尽模式是个惩罚"；
		#   > 28 波 —— 单局超过 10 分钟且后期只是看着数字涨，容易腻。
		var median := int(waves[waves.size() / 2])
		if sk == "human":
			if median < 12:
				print("[BAL]   ！中位数 %d 波偏低：无尽局比第四关还短，压力曲线起步过陡" % median)
			elif median > 28:
				print("[BAL]   ！中位数 %d 波偏高：单局过长，后期大概率是站着看数字涨" % median)
			else:
				print("[BAL]   ✓ 中位数 %d 波落在目标区间 12–28" % median)
		print("")


func _sum(arr: Array) -> float:
	var s := 0.0
	for v in arr:
		s += float(v)
	return s


func _target(li: int) -> Dictionary:
	if li >= 0 and li < TARGET_CLEAR.size():
		return TARGET_CLEAR[li]
	return TARGET_CLEAR[mini(1, TARGET_CLEAR.size() - 1)]


func _verdict(li: int, sk: String, clear_rate: float, avg_peak: float, avg_low: float) -> void:
	var notes: Array[String] = []
	# 三关的目标通关率是刻意分开的：第一关要让人一次过，二三关要让人反复试。
	# 判定以 human 档为准——perfect 档的规避能力超过人类，只看它会得出偏乐观的结论。
	if sk != "human":
		# perfect 档不是"不用看"：它代表"这套数值在技术上有没有解"。
		# 连它都打不过，说明存在死锁或不可解的构筑组合，必须立刻回看数值。
		if clear_rate < 0.50:
			notes.append("［%s 档］通关率仅 %.0f%%：连满手法 bot 都过不去，"
				% [sk, clear_rate * 100.0]
				+ "疑似存在不可解组合或经济死锁，优先查 XP 曲线与后段加压")
		else:
			notes.append("［%s 档］通关率 %.0f%%（该档为技术上限参照，不作为配平依据）" % [sk, clear_rate * 100.0])
	else:
		var tg := _target(li)
		if clear_rate > float(tg["max"]):
			notes.append("%s human 档通关率 %.0f%%：高于目标上限 %.0f%%，达不到「%s」，"
				% [String(tg["label"]), clear_rate * 100.0, float(tg["max"]) * 100.0, String(tg["desc"])]
				+ "建议上调后段伤害/移速或调低 hp_scale")
		elif clear_rate < float(tg["min"]):
			notes.append("%s human 档通关率 %.0f%%：低于目标下限 %.0f%%，接近不可能，"
				% [String(tg["label"]), clear_rate * 100.0, float(tg["min"]) * 100.0]
				+ "建议下调末波伤害或提高掉落")
		else:
			notes.append("%s human 档通关率 %.0f%%：落在目标区间（%.0f%%–%.0f%%，「%s」）"
				% [String(tg["label"]), clear_rate * 100.0,
					float(tg["min"]) * 100.0, float(tg["max"]) * 100.0, String(tg["desc"])])

	if avg_peak >= 100.0:
		notes.append("平均敌人峰值 %.0f 偏高，实机帧率风险大" % avg_peak)
	elif avg_peak <= 15.0:
		notes.append("平均敌人峰值仅 %.0f，压迫感不足" % avg_peak)

	# 第一关的定位就是"轻松通关"，压力低是设计目标而不是缺陷，
	# 因此这条提示只对非教学关生效——否则每次跑完都会给出一条不该采纳的建议。
	if avg_low < 3.0 and clear_rate >= 0.6 and li > 0:
		notes.append("危险血量时间仅 %.1f%%，压力偏低，建议上调接触伤害倍率" % avg_low)

	print("[BAL]   · 结论：")
	for n2 in notes:
		print("[BAL]     - %s" % n2)


## 到达波次的紧凑分布串：排好序的逐轮波次 + 中位数。
##
## 为什么不用"平均"就够：单兵器时代的样本是双峰的（一群死在开局、一群滚到末波），
## 平均值落在两者之间，读起来像"中等难度"，而实际上没有一局是"中等"的。
## 中位数比平均值更能说明"典型玩家会走到哪儿"。
func _wave_spread(waves: Array[int]) -> String:
	if waves.is_empty():
		return "-"
	var ws := waves.duplicate()
	ws.sort()
	var parts: Array[String] = []
	for w in ws:
		parts.append(str(w))
	var mid := float(ws[ws.size() / 2])
	if ws.size() % 2 == 0 and ws.size() >= 2:
		mid = (float(ws[ws.size() / 2 - 1]) + float(ws[ws.size() / 2])) * 0.5
	return "%s ｜ 中位 %.1f" % [",".join(parts), mid]
