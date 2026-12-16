## 演武录 · 单局战斗统计（v0.9，autoload 节点名 RunStats）
##
## 为什么需要它：
##   结算页此前只能报「活了多久 / 杀了多少 / 几级 / 打到第几波」。这四个数
##   全是**结果**，回答不了玩家真正想问的那句「我到底是哪儿输的」——
##   是输出不够（打不动），还是走位太差（挨太多），还是构筑太散（样样通样样松）。
##   演武录把一局里本来就发生着的量记下来（输出、承伤、命中、暴击、连杀、
##   危险时间、峰值同屏），结算时摊开，并按数据给一句判语。
##
## 设计约束：
##   1. **纯内存、不写盘**。它不进存档，headless（平衡模拟）里照跑不误，
##      因此不会像图鉴那样污染玩家存档——不需要任何 headless 闸门。
##   2. **每局必须 reset**。balance_sim 会在同一进程里连跑几十局，
##      累加起来每局都会"看起来越来越强"。main._ready() 里统一重置。
##   3. **统计不得回头影响战斗**。全部埋点都是单向累加，不参与任何数值计算，
##      所以它对四关配平是零扰动（改动前后基线应完全一致）。
##
## 输出归因（dmg_by_src）是**近似值**：伤害统一走 WeaponManager.deal()，
## 管理器在 tick 每件武器前把来源设成那件武器的 id，而回旋镖/毫毛针/桃炮弹
## 这类**飞行物**是独立节点、在自己的 _process 里命中，那一帧的来源可能
## 已经切到下一件武器。它只用来回答"输出大致集中在哪件兵器上"，
## 不做逐点精确归因——为这个去改八个弹体类的构造不值得。
extends Node

## 危险血量线：低于最大生命的这个比例开始累计「险境时长」
const DANGER_AT: float = 0.35
## 连杀窗口：两次击杀间隔在这个秒内算作同一串连杀
const STREAK_WINDOW: float = 3.0

var time: float = 0.0
var dmg_dealt: float = 0.0
var dmg_by_src: Dictionary = {}
var dmg_taken: float = 0.0
## 「掉了几条命」：每次挨打都折成当时的最大生命的比例再累加。
##
## 为什么必须有它：dmg_taken 的绝对数字跨关卡完全不可比——
## 第一关一局掉 14–94 点血，第四关掉 345–2101 点，差二十倍。
## 拿它设阈值，等于拿第一关的标准去判第四关，必然全判错。
## 折成"相当于掉光了几条命"之后，两关就落在同一个尺度上，
## 而且这个说法玩家一眼就懂（"这一局你掉了 5 条命"）。
var lives_lost: float = 0.0
var hits_taken: int = 0
var healed: float = 0.0
var kills: int = 0
var kills_by_type: Dictionary = {}
var hits: int = 0
var crit_hits: int = 0
var bursts: int = 0
var dashes: int = 0
var distance: float = 0.0
var peak_enemies: int = 0
var danger_time: float = 0.0
var best_streak: int = 0

var _streak: int = 0
var _streak_left: float = 0.0
var _src: String = ""

## 结局（v1.16）：判语必须知道「这一局是怎么结束的」，否则分不清
## 「打赢了没毛病」和「什么都没来得及做就倒了」。
##
## 这条是还 §8.31.4 那笔账：原来 clean 只看「有没有触发别的问题阈值」，
## 而所有阈值都带时间门槛（t≥60/75/90）——于是「活了 140 秒、死在第三波」
## 这种局一个阈值都不满足，被念成「走得干净」。v1.16 复测 L3 九轮里四轮如此，
## L4 也有（19/20 波阵亡同样念 clean）。
##
## ended_progress 是「走到全程的百分之几」，0–1；-1 表示没有总波数
## （轮回劫没有终点，拿不到分母就不该判"半路"）。
var ended_died: bool = false
var ended_progress: float = -1.0


func reset() -> void:
	time = 0.0
	dmg_dealt = 0.0
	dmg_by_src = {}
	dmg_taken = 0.0
	lives_lost = 0.0
	hits_taken = 0
	healed = 0.0
	kills = 0
	kills_by_type = {}
	hits = 0
	crit_hits = 0
	bursts = 0
	dashes = 0
	distance = 0.0
	peak_enemies = 0
	danger_time = 0.0
	best_streak = 0
	_streak = 0
	_streak_left = 0.0
	_src = ""
	ended_died = false
	ended_progress = -1.0


# ---------------- 埋点 ----------------

## 武器管理器在 tick 某件武器前调用，把随后的伤害归到它名下
func set_source(id: String) -> void:
	_src = id


## 记下这一局怎么结束的（v1.16）。由 main._finish() 与 balance_sim._end_run()
## 在 snapshot() **之前**调用——判语读的是快照，顺序反了快照里就没有结局。
##
## wave_total ≤ 0 时把 progress 置 -1（轮回劫没有终点）：拿不到分母就不判
## "半路折了"，否则每一局无尽都会以 0% 进度被念一遍。
## 除零也在这里挡掉——模拟里 wave_total 在无尽模式下确实是 0。
func set_outcome(died: bool, wave_reached: int, wave_total: int) -> void:
	ended_died = died
	if wave_total > 0:
		ended_progress = clampf(float(wave_reached) / float(wave_total), 0.0, 1.0)
	else:
		ended_progress = -1.0


func tick(delta: float, hp_ratio: float, enemy_count: int) -> void:
	time += delta
	if hp_ratio > 0.0 and hp_ratio < DANGER_AT:
		danger_time += delta
	if enemy_count > peak_enemies:
		peak_enemies = enemy_count
	if _streak_left > 0.0:
		_streak_left -= delta
		if _streak_left <= 0.0:
			_streak = 0


func add_damage(amount: float, is_crit: bool) -> void:
	if amount <= 0.0:
		return
	dmg_dealt += amount
	hits += 1
	if is_crit:
		crit_hits += 1
	_add_src(_src if _src != "" else "other", amount)


## 持续伤害（撕裂 / 决断）单独归一类：它不看来源，
## 而且它是"你不出手也在打"的那部分输出，单独列出来才看得出撕裂流有没有成型。
func add_dot(amount: float) -> void:
	if amount <= 0.0:
		return
	dmg_dealt += amount
	_add_src("dot", amount)


## max_hp 传 0（取不到时）就只记绝对量，不影响其它统计。
func add_taken(amount: float, max_hp: float = 0.0) -> void:
	if amount <= 0.0:
		return
	dmg_taken += amount
	hits_taken += 1
	if max_hp > 0.0:
		lives_lost += amount / max_hp


func add_heal(amount: float) -> void:
	if amount > 0.0:
		healed += amount


func add_kill(type_id: String) -> void:
	kills += 1
	var key := type_id if type_id != "" else "?"
	kills_by_type[key] = int(kills_by_type.get(key, 0)) + 1
	_streak += 1
	_streak_left = STREAK_WINDOW
	if _streak > best_streak:
		best_streak = _streak


func add_burst() -> void:
	bursts += 1


func add_dash() -> void:
	dashes += 1


func add_move(amount: float) -> void:
	if amount > 0.0:
		distance += amount


func _add_src(key: String, amount: float) -> void:
	dmg_by_src[key] = float(dmg_by_src.get(key, 0.0)) + amount


# ---------------- 派生 ----------------

## 结算页与判语都只读这一份字典，避免各处各自算一遍除法。
## 所有比率都做了除零保护：headless 快进时可能一帧都没跑完就结算。
func snapshot() -> Dictionary:
	var t := maxf(time, 0.001)
	var total := maxf(dmg_dealt, 0.001)
	var srcs: Array[Array] = []
	for k in dmg_by_src:
		srcs.append([String(k), float(dmg_by_src[k]) / total])
	srcs.sort_custom(func(a: Array, b: Array) -> bool: return float(a[1]) > float(b[1]))
	var kt: Array[Array] = []
	for k in kills_by_type:
		kt.append([String(k), float(kills_by_type[k])])
	kt.sort_custom(func(a: Array, b: Array) -> bool: return float(a[1]) > float(b[1]))
	return {
		"time": time,
		"dmg": dmg_dealt,
		"dps": dmg_dealt / t,
		"taken": dmg_taken,
		"taken_per_min": dmg_taken / t * 60.0,
		"lives": lives_lost,
		"lives_per_min": lives_lost / t * 60.0,
		"hits_taken": hits_taken,
		"healed": healed,
		"kills": kills,
		"kills_per_min": float(kills) / t * 60.0,
		"hits": hits,
		"crit_rate": (float(crit_hits) / float(maxi(hits, 1))) * 100.0,
		"bursts": bursts,
		"dashes": dashes,
		"distance": distance,
		"peak_enemies": peak_enemies,
		"danger_ratio": danger_time / t,
		"best_streak": best_streak,
		"srcs": srcs,
		"top_kills": kt,
		# 结局（v1.16）：判语用它区分「打赢了」与「半路倒了」。
		# 放进快照而不是让调用方另传一份，是因为 balance_sim 会把快照存进
		# _records，聚合时再拿它重算判语——结局留在快照外的话，
		# 聚合出来的命中和逐轮打印的口径会对不上。
		"died": ended_died,
		"progress": ended_progress,
	}


# ---------------- 判语 ----------------

## 按成绩单挑出这张局"最该被指出的一两件事"，返回 flag id 列表。
##
## 判语只给**两条**：三条以上就变成说明书，玩家在结算页不会读。
##
## ⚠️ 阈值只能用**尺度无关**的量。这是踩过一次才明白的：
## 第一版拿"每秒输出 < 50"当判据，而实测第四关 DPS 是 281–2347、
## 第一关只有 43–79——差二十倍，等于所有第四关的局都算"打得极好"、
## 所有第一关的局都算"打得太少"。伤害数值随波次与等级指数膨胀，
## 任何绝对阈值都会跨关失效。现在只用这几类量：
##   · 占比（险境时间占比、输出集中度）——天然 0–1；
##   · 「掉了几条命」（承伤 ÷ 当时最大生命）——把伤害规模归一化掉；
##   · 计数是否为零（棍法有没有放、冲刺有没有用）——与数值无关。
##
## 实测基线（2026-10-29，见 DEVELOPMENT_LOG §8.19）：
##   第一关 human 6 轮：击杀 31–43/分、掉命 0.04–0.16 条/分、险境 0%、集中度 62%；
##   第四关 human 8 轮：击杀 43–95/分、掉命 0.52–1.00 条/分、险境 0–58%、集中度 85%；
##   第四关 perfect 5 轮：击杀 77–112/分、险境 0–4%、集中度 95%。
## 阈值压在"明显差于这一档"的位置——被提醒应该是真的有点问题，
## 而不是每局都被念一遍。改阈值请重跑 balance_sim 看聚合行，别凭感觉调。
##
## 全部达标时返回 ["clean"]：一句肯定比一堆建议更能让人再来一局。
func verdicts(snap: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var t := maxf(float(snap.get("time", 0.0)), 0.001)
	var kpm := float(snap.get("kills_per_min", 0.0))
	var lives_pm := float(snap.get("lives_per_min", 0.0))
	var danger := float(snap.get("danger_ratio", 0.0))
	var srcs: Array = snap.get("srcs", [])
	var top_share := 0.0
	if not srcs.is_empty():
		top_share = float((srcs[0] as Array)[1])

	# 清得太慢：每分钟杀不到 20 只。到这里说明基本没在打，或者一直被人群赶着跑。
	# v1.14 重校（本命经验 ×3 落地后）：L1 健康局降到 22–40/分（中位 27）——
	# 旧阈值 25 横在分布正中间，31% 的教学关健康局被误念"出手太斯文"。
	# 20 以下 L1 一局都不再误报（最低 22），而真·挂机局（<15/分）照样触发；
	# L2–L4 的 22–24 低值全部来自早死短局（死于堆积而非不打），不念更合理。
	if t >= 90.0 and kpm < 20.0:
		out.append("low_output")
	# 挨打太多：折合每分钟掉掉 0.95 条命以上。
	# 阈值卡在第四关 human 档的实测中位略上方（8 轮 0.52–1.00，均 0.83）：
	# 取 0.80 会让六成的终章局都被念同一句，取 1.05 则一次都不出现——
	# 0.95 大约命中三分之一，正好是"有问题才提醒"的频率。
	if t >= 60.0 and lives_pm > 0.95:
		out.append("tanky")
	# 险境太久：整局有四分之一以上的时间血量在 35% 以下。
	# 与 tanky 高度相关，所以阈值取更宽松的 0.28——
	# 两条一起出现时判语只留前两条，别让它挤掉别的诊断。
	if danger > 0.28:
		out.append("danger")
	# 一手独撑：九成以上输出来自同一件兵器。
	# 阈值定得高是因为默认构筑本来就会长歪——实测第四关 human 集中度均值 85%、
	# perfect 95%，70% 那个阈值会让几乎每一局都被念一遍。
	# v1.13 补一条结构性门槛：**至少真有两件兵器**（srcs 里除 dot/other 之外的
	# 独立来源 ≥2）才判。v1.13 体检实测 L3 human 16 轮命中 9/16——
	# 一件兵器 + 持续伤害（dot 单独计一类来源）就能凑满"两个来源"，
	# 而单兵器法则下 96% 的输出集中度是法则本身，不是玩家偏科，念了就是噪音。
	var weapon_srcs := 0
	for s in srcs:
		var sk := String((s as Array)[0])
		if sk != "dot" and sk != "other":
			weapon_srcs += 1
	if t >= 90.0 and weapon_srcs >= 2 and top_share > 0.92:
		out.append("one_trick")
	# 输出太散：三件以上兵器、最高的那件还不到四成
	if t >= 90.0 and srcs.size() >= 3 and top_share < 0.34:
		out.append("scatter")
	# 煞意满了不放：整局没按过 E
	#
	# 门槛 120 秒是 v0.9 定的，v0.10 就发现它让这条判语**在第一关永不生效**
	# （第一关平均 102 秒就打完了）——而"整局没按过 E"恰恰是新手最该被提醒的事，
	# 教学关反而是它最该出现的地方。v1.1 降到 75 秒：
	# 第一关后半段就能触发，后面几关（300 秒级）的判定不受影响。
	if t >= 75.0 and int(snap.get("bursts", 0)) == 0:
		out.append("no_burst")
	# 不会冲刺：一分钟以上一次都没冲过
	if t >= 60.0 and int(snap.get("dashes", 0)) == 0:
		out.append("no_dash")

	# 结局（v1.16）：上面这些阈值全都是"比率 + 时间门槛"，天生覆盖不到
	# "什么都没来得及做就倒了"的局——那是 §8.31.4 记了三个版本的问题。
	# 这里补两条只看**结局**的判语，与数值规模无关：
	#   · 半路折了：阵亡且没走到全程 40%。这是"开局被密度压死"的典型；
	#   · 就差一步：阵亡但走过了 40%，且没有别的问题可挑。
	#     原来这种局会落到 clean（"该躲的躲了"）——对一局输掉的仗说"干净"
	#     读起来像讽刺，玩家会以为系统没看懂。
	#
	# v1.18 把线从 0.35 收到 0.40：L2（20 波）实测有局死在第 7 波——恰在 35%
	# 线上，被念成"就差一步"，可 20 波里倒在第 7 波离"差一步"差得远。
	# 0.40 让"半路折了"覆盖到第五波之后（20 波口径的第八波），
	# 修后 L2 十六轮"就差一步" 8/16 → 5/16，剩下的全部倒在 14–19 波，语义成立。
	# 注意：balance_sim 聚合的"早折比例"仍用 0.35——那条线在量"开局密度"，
	# 历史基线都按 0.35 记，两处口径不同是**有意的**，别"顺手对齐"。
	var died := bool(snap.get("died", false))
	var progress := float(snap.get("progress", -1.0))
	if died and progress >= 0.0 and progress < 0.40:
		# 插到最前面：它比任何"打法问题"都更该被先说
		out.insert(0, "early_fold")

	if out.size() > 2:
		out = [out[0], out[1]]
	if out.is_empty():
		# 输了但一路没毛病：这里的肯定要换成"差一口气"，
		# 而不是把 clean（「这一趟打得干净……下一条路自己挑」）发给一具尸体。
		out.append("close" if died and progress >= 0.0 else "clean")
	return out
