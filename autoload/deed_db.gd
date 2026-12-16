## 修行录 · 道行（v0.8，autoload 节点名 DeedDB）
##
## 一局结束时会拿这局的成绩单去比对一张「修行录」，达成即解锁一条道行，
## 并当场发一笔香蕉币。
##
## 为什么需要它（在已经有图鉴、战绩、局外成长之后）：
##   图鉴记的是"见过什么"，战绩记的是"打得多好"，局外成长记的是"攒了多少币"——
##   三者都是**过去时**。玩家回到主菜单时看到的是已经发生的事，
##   没有一个"下一局可以去做什么"的钩子。
##   修行录反过来：它是一张**未来时**的清单，写的是"还没做到的事"。
##   这也顺带解决了 v0.7 留下的那个问题——通灵条件只写在图鉴里，
##   而图鉴要玩家先知道有这件事才会去翻。修行录把这类"够得着的目标"直接摆出来。
##
## 判定口径：
##   全部判定都是**纯函数**（只读 ctx 与 GameState 的只读快照，不写任何状态），
##   这样 content_test 能直接构造一个假的成绩单断言每条分支，
##   不必真的打完一局。写盘只发生在 GameState.unlock_deed()。
##
## ctx（单局成绩单，由 main._finish() 组装）：
##   won:bool            —— 是否通关（轮回劫恒为 false）
##   endless:bool        —— 是否轮回劫
##   level_index:int     —— -1 表示轮回劫
##   wave_reached:int    —— 到达波数（1 起）
##   wave_total:int      —— 本关总波数
##   kills:int           —— 本局击杀
##   level:int           —— 本局结束时等级
##   time:float          —— 本局存活秒数
##   boss_killed:int     —— 本局击杀的精英 / Boss 数
##   owned:Dictionary    —— 本局持有的全部卡（w_* / e_* / p_* → 层数）
##   evolved:Array       —— 本局通灵出的兵器 id
##   carried:bool        —— 本局是不是带着上一关的伤开的（v1.1 挑战）
##   start_hp_pct:float  —— 本局开局血量占最大生命的比例（0–1）
##   trials:Array        —— 本局在轮回劫押过的劫数 id 列表（v1.16，正式关卡恒为空）
##   daily:bool          —— 本局是不是「今日一签」的签局（v1.19）
##   daily_streak:int    —— 截至本局的连续求签天数（含今天；非签局也照传）
##   official_clear:bool —— 本局是否**计入关卡进度**的通关（v1.21）：
##                          正式关卡 + 非轮回劫 + 非签局。缺这个字段的老成绩单
##                          按 won 与两个模式位现推，行为与 v1.20 一致。
extends Node

# ---------------- 分类 ----------------

const CATS: Array[String] = ["journey", "battle", "weapon", "mind", "trial", "endless", "daily"]

const CAT_NAME: Dictionary = {
	"journey": "启程",
	"battle": "战场",
	"weapon": "兵器",
	"mind": "悟道",
	"trial": "挑战",
	"endless": "轮回",
	"daily": "签运",
}

const CAT_COLOR: Dictionary = {
	"journey": Color(0.72, 0.90, 1.00),
	"battle": Color(1.00, 0.62, 0.52),
	"weapon": Color(1.00, 0.80, 0.40),
	"mind": Color(0.78, 0.70, 1.00),
	"trial": Color(1.00, 0.70, 0.88),
	"endless": Color(0.62, 1.00, 0.82),
	"daily": Color(1.00, 0.84, 0.60),
}

const CAT_HINT: Dictionary = {
	"journey": "—— 走完一段路就算数",
	"battle": "—— 打得越狠，记得越清楚",
	"weapon": "—— 兵器练到头，才算认识它",
	"mind": "—— 靠的是选择，不是手速",
	"trial": "—— 一条命能走多远（单命挑战）",
	"endless": "—— 轮回劫里撑住的每一波",
	"daily": "—— 每天摇一次签筒",
}

# ---------------- 条目 ----------------
#
# reward 是一次性香蕉币。定档原则：
#   · 顺手就能拿到的（打完一局、升到 20 级）给 15~35，够买第一档局外成长；
#   · 需要一局里主动做选择的（一以贯之、五行俱全）给 90~130；
#   · 需要真的打穿后期内容的（终章、轮回 40 波）给 120~250。
# 全部 44 条合计 3910 币，约等于把五项局外成长各买三级的量——
# 是"多玩就能多拿"的补充，不是让人一口气毕业的捷径。
const DEEDS: Array[Dictionary] = [
	# ---- 启程 ----
	{"id": "d_step_out", "cat": "journey", "name": "下山", "reward": 15,
		"desc": "打完第一局。\n第一步总是最难——你已经走出龙脊村了。"},
	{"id": "d_first_clear", "cat": "journey", "name": "初见天光", "reward": 50,
		"desc": "通关任意一关。\n第一次把一波波的煞物清空，山门外那一线天光就落下来了。"},
	{"id": "d_all_clear", "cat": "journey", "name": "话说完了", "reward": 250,
		"desc": "四关全部通关。\n故事讲到头了。剩下的路，是它没有写出来的那一段。"},
	{"id": "d_lv20", "cat": "journey", "name": "小有道行", "reward": 25,
		"desc": "单局达到 Lv.20。\n双丹开始认得你了。"},
	{"id": "d_lv35", "cat": "journey", "name": "脱胎换骨", "reward": 70,
		"desc": "单局达到 Lv.35。\n这已经不是「练」，是换了一副骨头。"},
	{"id": "d_kill300", "cat": "journey", "name": "一煞当千", "reward": 35,
		"desc": "单局击杀 300。\n手没停过。"},
	{"id": "d_return_path", "cat": "journey", "name": "回头路", "reward": 45,
		"desc": "同一关累计挑战 5 次。\n路还是那条路，走的人不一样了——武志替你记着趟数。"},

	# ---- 战场 ----
	{"id": "d_kill800", "cat": "battle", "name": "尸山血海", "reward": 80,
		"desc": "单局击杀 800。\n打到这个数，你已经不太记得自己为什么开打了。"},
	{"id": "d_boss3", "cat": "battle", "name": "三擒其王", "reward": 40,
		"desc": "单局击杀 3 个精英或 Boss。\n带头的都倒下了，剩下的只是散兵。"},
	{"id": "d_time480", "cat": "battle", "name": "八分钟不倒", "reward": 45,
		"desc": "单局存活 8 分钟。\n不是打赢的，是熬赢的。"},
	{"id": "d_clear_l3", "cat": "battle", "name": "天阙城", "reward": 60,
		"desc": "通关第三关。\n天阙城的风比阴风山脉还冷，你还是上去了。"},
	{"id": "d_clear_l4", "cat": "battle", "name": "黑煞源头", "reward": 120,
		"desc": "通关第四关（终章）。\n黑衣人问你的那句话，你用双丹答了。"},
	{"id": "d_last_breath", "cat": "battle", "name": "功亏一篑", "reward": 60,
		"desc": "在最后一波倒下。\n它已经抬头看你了——就差一下。"},
	{"id": "d_low_level_clear", "cat": "battle", "name": "举重若轻", "reward": 90,
		"desc": "通关任意一关，且结束时等级不超过 Lv.20。\n没靠等级碾压，靠的是走位。"},
	{"id": "d_break_three", "cat": "battle", "name": "破自己", "reward": 80,
		"desc": "一局刷新 3 项以上个人最佳。\n武志上的旧账一次划掉三行——那个从前的你，落在后面了。"},

	# ---- 兵器 ----
	# v1.14 改写：这一条原本是"单局同时持有 5 件兵器"，而 v1.3 的单兵器法则
	# 把武器栏永久锁在 1 件 —— 它成了**永远点不亮的死条目**（同批处理的还有
	# 下面的 d_awaken3 与 d_solo_weapon）。修行录有一条永远达不成，
	# 摸到"全达成"徽章的路就断了，这比少一条内容更糟。
	# 改写后的条件只用单兵器时代仍然成立的事实：一件兵器 + 练到满级 + 通关。
	{"id": "d_five_weapons", "cat": "weapon", "name": "一器通神", "reward": 60,
		"desc": "单局只用本命这一件兵器通关，并且把它练到满级。\n一件兵器被用出了五种章法——那就不叫单调，叫「通」。"},
	{"id": "d_weapon_max", "cat": "weapon", "name": "炉火纯青", "reward": 55,
		"desc": "把任意一件兵器练到满级。\n练到头了，它开始反过来认你。"},
	{"id": "d_set5", "cat": "weapon", "name": "一念通天", "reward": 40,
		"desc": "任意一个标签（套装）叠到 5 层。\n一条道走到黑，走到它给你赏。"},
	{"id": "d_set5x2", "cat": "weapon", "name": "三头六臂", "reward": 90,
		"desc": "两个标签同时叠到 5 层。\n两条道一起走到底——这在正式关里相当奢侈。"},
	{"id": "d_awaken1", "cat": "weapon", "name": "初通灵性", "reward": 70,
		"desc": "第一次让一件兵器通灵。\n兵器练到 Lv.6、又握着它认的那条心得，它就会换个名字。"},
	# v1.14 改写：原条件"单局通灵 3 件"在单兵器法则下不可能（一局只有一件兵器，
	# 通灵也只可能发生一次）。换成同一条叙事线上够得着的终点。
	{"id": "d_awaken3", "cat": "weapon", "name": "通灵问心", "reward": 160,
		"desc": "带着通灵过的兵器通关第四关。\n它换了名字，你也换了一副骨头——黑衣人问的那句话，这样答。"},

	# ---- 悟道 ----
	{"id": "d_all_tags3", "cat": "mind", "name": "五气归元", "reward": 110,
		"desc": "五个标签全部叠到 3 层以上。\n风雷、阴煞、生息、疾影、煞意，一条都没落下——从此没有废卡。"},
	{"id": "d_passive12", "cat": "mind", "name": "学富五车", "reward": 55,
		"desc": "单局持有 12 种以上不同的心得。\n读得多，打得杂。"},
	# v1.14 改写："只持有一件兵器通关"在单兵器法则下等于白送——每局都只持一件，
	# 第一次通关就顺手点亮的条目，等于没有这条内容。
	# 换成真正长线的目标：把不同的兵器一件件带上去。
	# 兵器的多样性从"局内"搬到"局间"，这才是单兵器法则该给的长期驱动。
	{"id": "d_solo_weapon", "cat": "mind", "name": "九般兵器", "reward": 90,
		"desc": "用 3 把不同的兵器各通关一次。\n一把兵器打通是「贯」，三把都打得通，才算「全」。"},
	{"id": "d_meta5", "cat": "mind", "name": "聚煞成荫", "reward": 60,
		"desc": "任意一项局外成长买到 5 级。\n局外成长里，终于有一项养到了底。"},
	{"id": "d_meta_all3", "cat": "mind", "name": "外功初成", "reward": 130,
		"desc": "五项局外成长全部至少 3 级。\n身子骨是攒出来的，不是打出来的。"},
	{"id": "d_codex_enemy", "cat": "mind", "name": "煞物志", "reward": 90,
		"desc": "图鉴录满全部煞物。\n你把它们都记住了，它们也就不再是「未知」。"},
	{"id": "d_clean_record", "cat": "mind", "name": "干净的一趟", "reward": 110,
		"desc": "破了个人最佳，且复盘挑不出毛病。\n又快又稳——不是运气好，是成了。"},

	# ---- 挑战（v1.1）----
	#
	# 单命落地之后才有的一类：它们衡量的不是"这一局打得好不好"，
	# 而是"这条命走了多远"。前三条读的都是**开局时的处境**——
	# 带着多少血上路，是这一趟唯一不会骗人的进度条。
	{"id": "d_trial_hurt", "cat": "trial", "name": "带伤上山", "reward": 90,
		"desc": "带着不足 55% 的血开局，还是把这一关走完了。\n伤没好就上路——它不是负担，是你上一场赢下来的东西。"},
	{"id": "d_trial_l3", "cat": "trial", "name": "三关一口气", "reward": 140,
		"desc": "一条命走到第三关并通关。\n中间没换过人，也没回过龙脊村。"},
	{"id": "d_trial_return", "cat": "trial", "name": "从头再来", "reward": 70,
		"desc": "被清算过一次之后，再次通关任意一关。\n清零不是没收——面具还在，人回来了。"},
	{"id": "d_trial_deep4", "cat": "trial", "name": "走得最深", "reward": 200,
		"desc": "历史最深走到第四关。\n黑源的门开过一次，就够了：你知道它在哪儿。"},

	# ---- 轮回 ----
	{"id": "d_endless_first", "cat": "endless", "name": "入轮回", "reward": 20,
		"desc": "第一次进入轮回劫。\n门里没有尽头，只有一圈一圈。"},
	{"id": "d_endless10", "cat": "endless", "name": "十波", "reward": 45,
		"desc": "轮回劫到达第 10 波。\n两段地域走完了，你还没倒。"},
	{"id": "d_endless20", "cat": "endless", "name": "一轮回", "reward": 100,
		"desc": "轮回劫到达第 20 波。\n四段地域都见过一遍，这才叫转完一圈。"},
	{"id": "d_endless30", "cat": "endless", "name": "三十波", "reward": 150,
		"desc": "轮回劫到达第 30 波。\n第二圈也走了一半。煞物开始重复，你也开始重复。"},
	{"id": "d_endless40", "cat": "endless", "name": "四十波 · 不回头", "reward": 220,
		"desc": "轮回劫到达第 40 波。\n两圈。到这儿已经不是在撑，是在跟它耗。"},

	# ---- 轮回 · 劫数（v1.16）----
	#
	# v1.15 的劫数三择给长局补上了"每一段轮回做一次决策"，
	# 但修行录里没有任何一条与之对应——新系统上线后没拿到它的长期钩子。
	# 这四条把那条线补齐，并且刻意分成两派：
	#   押注派（前三注/七劫/一路赌到底）与克制派（一笔不签）。
	# 长局本来就只有两种活法，修行录应该两种都认——只认冒险，
	# 等于告诉玩家"稳着打不算成绩"。
	#
	# 判定只读 ctx.trials（本局押过的 id 列表）与 TrialDB 的 safe 字段，
	# 不在这里复制一份"哪几条是赌注"的名单：劫数表增删一条，这里不用跟着改。
	{"id": "d_bet_first", "cat": "endless", "name": "押第一注", "reward": 40,
		"desc": "第一次在劫数三择里选中带代价的卡。\n祝福写得比代价大，你还是签了——从这一笔起，长局是自己的账。"},
	{"id": "d_bet_seven", "cat": "endless", "name": "七劫在身", "reward": 140,
		"desc": "单局押满 7 道劫数（约第 35 波）。\n七张契约叠在身上，你已经算不清哪一条是谁的利息。"},
	{"id": "d_bet_all_in", "cat": "endless", "name": "一路赌到底", "reward": 180,
		"desc": "单局押满 5 道劫数，且一次保底都没拿。\n不给自己留退路的人有两种下场：走得很远，或者很快。"},
	{"id": "d_bet_calm", "cat": "endless", "name": "一笔不签", "reward": 90,
		"desc": "单局押满 6 道劫数、全部选保底卡，并撑到第 30 波。\n稳，也是一种打法——只是没人会为它鼓掌。"},

	# ---- 签运（v1.19）----
	# 今日一签上线时修行录里一条对应条目都没有——新系统不该只有入口没有钩子。
	# 三条刻意做成"轻—中—重"：
	#   求过一次（30）→ 签下通关（90）→ 连续三天（120）。
	# 连续那条不是"累计三天"：它要的是**日子挨着**，中间断一天就从头算。
	# 这是唯一一条跟"现实时间"挂钩的道行，也是唯一一条没法一夜刷出来的。
	{"id": "d_sign_first", "cat": "daily", "name": "求得一签", "reward": 30,
		"desc": "第一次摇签筒。\n签上写的未必准，但伸手去摇的那一下，是今天你自己给自己的。"},
	{"id": "d_sign_clear", "cat": "daily", "name": "上上签", "reward": 90,
		"desc": "把今日签所指的那一关打通。\n签只管指路，路还是要自己走完。"},
	{"id": "d_sign_streak", "cat": "daily", "name": "三日不辍", "reward": 120,
		"desc": "连续三天求签（中间断一天就从头算）。\n三天不长，够看清一个人是不是只图新鲜。"},
]


# ---------------- 查询 ----------------

func count() -> int:
	return DEEDS.size()


func get_deed(id: String) -> Dictionary:
	for d in DEEDS:
		if String(d["id"]) == id:
			return d
	return {}


func reward_of(id: String) -> int:
	return int(get_deed(id).get("reward", 0))


func cat_name(cat: String) -> String:
	return String(CAT_NAME.get(cat, cat))


func cat_color(cat: String) -> Color:
	return CAT_COLOR.get(cat, Color(0.8, 0.85, 0.95)) as Color


func cat_hint(cat: String) -> String:
	return String(CAT_HINT.get(cat, ""))


## 按分类顺序展开全部条目（主菜单列表用）。
## 顺序与 DEEDS 常量表一致，新增条目只要选好 cat 就会落到正确的分组里。
func entries() -> Array[Dictionary]:
	return DEEDS.duplicate()


## 分类 → 该分类下的条目
func entries_by_cat() -> Dictionary:
	var out: Dictionary = {}
	for c in CATS:
		out[String(c)] = []
	for d in DEEDS:
		var c := String(d["cat"])
		if not out.has(c):
			out[c] = []
		(out[c] as Array).append(d)
	return out


## 给结算页用：还没拿到的道行里挑 n 条最容易的（奖励越低 ≈ 门槛越低）。
##
## 为什么需要在结算页再提一次：修行录是"未来时的清单"，
## 但玩家只看主菜单的话，它跟"这一局"是脱节的。
## 一局结束时如果什么都没拿到，屏幕上就只有"你输了"——
## 补两条够得着的目标，"再来一局"才有具体理由。
func next_suggestions(n: int) -> Array[Dictionary]:
	var todo: Array[Dictionary] = []
	for d in DEEDS:
		if not GameState.has_deed(String(d["id"])):
			todo.append(d)
	todo.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["reward"]) < int(b["reward"]))
	return todo.slice(0, mini(maxi(n, 0), todo.size()))


# ---------------- 判定 ----------------

## 单条判定。纯函数：只读 ctx 与 GameState，不做任何写入。
func evaluate(id: String, ctx: Dictionary) -> bool:
	var won := bool(ctx.get("won", false))
	var endless := bool(ctx.get("endless", false))
	var kills := int(ctx.get("kills", 0))
	var lv := int(ctx.get("level", 1))
	var wave := int(ctx.get("wave_reached", 0))
	var total := int(ctx.get("wave_total", 0))
	var time := float(ctx.get("time", 0.0))
	var owned: Dictionary = ctx.get("owned", {})
	var tags := _tags(ctx)
	var evolved := _evolved(ctx)
	# v1.21：「本局是一次计入关卡进度的通关」——正式关卡、非轮回劫、非签局。
	#
	# 以前这几条直接读 won，签局（带着当天的运气）通关也能点亮
	# 「一器通神」「通灵问心」「举重若轻」「九般兵器」这类长线条目。
	# 判据统一交给 main 算好传进来（ctx.official_clear），
	# 缺字段的老成绩单按 won 与两个模式位现推，行为与 v1.20 一致。
	var official := bool(ctx.get("official_clear",
		won and not endless and not bool(ctx.get("daily", false))))

	match id:
		# ---- 启程 ----
		"d_step_out":
			return true  # 只要走到结算就一定打完了一局
		"d_first_clear":
			return _any_cleared()
		"d_all_clear":
			return _all_cleared()
		"d_lv20":
			return lv >= 20
		"d_lv35":
			return lv >= 35
		"d_kill300":
			return kills >= 300

		# ---- 战场 ----
		"d_kill800":
			return kills >= 800
		"d_boss3":
			return int(ctx.get("boss_killed", 0)) >= 3
		"d_time480":
			return time >= 480.0
		"d_clear_l3":
			return GameState.get_flag("cleared_l3")
		"d_clear_l4":
			return GameState.get_flag("cleared_l4")
		"d_last_breath":
			# 轮回劫没有"最后一波"，这条只在正式关卡里成立
			return (not won) and (not endless) and total > 0 and wave >= total
		"d_low_level_clear":
			# v1.21：签局不算——签运能把等级压得更低还能过，那是运气不是走位。
			return official and lv <= 20

		# ---- 兵器 ----
		# v1.14：这三条都是"单兵器法则"改写过的，条件只依赖单件兵器成立的事实。
		"d_five_weapons":
			return official and _weapon_count(owned) == 1 \
				and _max_weapon_level(owned) >= UpgradeDB.WEAPON_MAX_LEVEL
		"d_weapon_max":
			return _max_weapon_level(owned) >= UpgradeDB.WEAPON_MAX_LEVEL
		"d_set5":
			for t in tags:
				if int(tags[t]) >= 5:
					return true
			return false
		"d_set5x2":
			var n := 0
			for t in tags:
				if int(tags[t]) >= 5:
					n += 1
			return n >= 2
		"d_awaken1":
			return evolved.size() >= 1
		"d_awaken3":
			# v1.14：单兵器法则下一局最多通灵一次，"单局三件"不可能——
			# 改成"带着通灵之器通关终章"。
			return official and int(ctx.get("level_index", -1)) >= 3 \
				and evolved.size() >= 1

		# ---- 悟道 ----
		"d_all_tags3":
			for t in UpgradeDB.TAGS:
				if int(tags.get(t, 0)) < 3:
					return false
			return true
		"d_passive12":
			var n := 0
			for key in owned:
				var k := String(key)
				if not k.begins_with("w_") and not k.begins_with("e_"):
					if int(owned[key]) > 0:
						n += 1
			return n >= 12
		"d_solo_weapon":
			# v1.14：改成跨局累计的兵器多样性（见条目处的注释）。
			return _weapon_clears() >= 3
		"d_meta5":
			for d in GameState.META_DEFS:
				if GameState.meta_level(String(d["key"])) >= 5:
					return true
			return false
		"d_meta_all3":
			for d in GameState.META_DEFS:
				if GameState.meta_level(String(d["key"])) < 3:
					return false
			return GameState.META_DEFS.size() > 0
		"d_codex_enemy":
			var ids: Array = []
			for eid in LoreDB.enemy_info():
				ids.append(String(eid))
			return ids.size() > 0 and GameState.codex_count("enemy", ids) >= ids.size()

		# ---- 武志（v0.10）----
		# 这三条读的是**跨局**数据，由 main._finish() 把武志结果塞进 ctx。
		# headless 下 record_run 返回空字典，三个字段都是默认值，
		# 于是它们永远不会在模拟里被点亮——与修行录整体的 headless 闸门一致。
		# 用 ctx.get(..., 默认值) 取值，缺字段时安全退化，不会抛错。
		"d_return_path":
			return int(ctx.get("runs", 0)) >= 5
		"d_break_three":
			return int(ctx.get("broken", 0)) >= 3
		"d_clean_record":
			# 既要破纪录、又要复盘里一句毛病都挑不出来——两个条件来自两套系统
			# （武志与演武录），这正是"武志"存在的意义：把两者叠起来看进步。
			return int(ctx.get("broken", 0)) >= 1 and bool(ctx.get("clean", false))

		# ---- 挑战（v1.1）----
		# carried / start_hp_pct 由 main._finish() 在**开局那一刻**采下来传进来：
		# _settle_challenge 会在结算时改写 challenge_hp，
		# 结算后再读它拿到的就是"下一关的血"，不是"这一关开局的血"。
		"d_trial_hurt":
			return official and bool(ctx.get("carried", false)) \
				and float(ctx.get("start_hp_pct", 1.0)) <= 0.55
		"d_trial_l3":
			return official and int(ctx.get("level_index", -1)) >= 2 \
				and bool(ctx.get("carried", false))
		"d_trial_return":
			return official and GameState.get_flag("wiped_once")
		"d_trial_deep4":
			return GameState.challenge_best_level >= 4

		# ---- 轮回 ----
		"d_endless_first":
			return endless
		"d_endless10":
			return endless and wave >= 10
		"d_endless20":
			return endless and wave >= 20
		"d_endless30":
			return endless and wave >= 30
		"d_endless40":
			return endless and wave >= 40

		# ---- 轮回 · 劫数（v1.16）----
		# 赌注/保底的界线由 TrialDB 的 safe 字段决定（_bet_count / _calm_count）。
		# 三条赌注条目都额外要求 endless：正式关卡里 trials 恒为空，
		# 不加这道门也只是白读一遍空数组，但写出来才能防"以后有人给正式关也塞劫数"。
		"d_bet_first":
			return endless and _bet_count(ctx) >= 1
		"d_bet_seven":
			return endless and _trials(ctx).size() >= 7
		"d_bet_all_in":
			# "一次保底都没拿" = 押过的全是赌注卡。size() 已经在 _bet_count
			# 里算过一遍，这里读同一个数组，不重复遍历。
			return endless and _trials(ctx).size() >= 5 and _bet_count(ctx) == _trials(ctx).size()
		"d_bet_calm":
			# 反过来：一张赌注都没碰，还要走到 30 波。
			# 这条刻意为"稳着打"的人留门——只认冒险的清单是不完整的。
			return endless and _trials(ctx).size() >= 6 and _bet_count(ctx) == 0 and wave >= 30

		# ---- 签运（v1.19）----
		# 三条都要求 ctx.daily：不是签局就一定不该点亮，
		# 否则"用普通局刷『求得一签』"这种事会在上线第一天发生。
		# 连续天数读 ctx.daily_streak（由 main 从 GameState 取，含今天）——
		# 不在判定里读 GameState，是为了让 content_test 能构造任意天数。
		"d_sign_first":
			return bool(ctx.get("daily", false))
		"d_sign_clear":
			return bool(ctx.get("daily", false)) and won
		"d_sign_streak":
			return bool(ctx.get("daily", false)) and int(ctx.get("daily_streak", 0)) >= 3
	return false


## 返回本局**全部满足**的条目 id（按 DEEDS 顺序）。
## 是否已经解锁由调用方（GameState.unlock_deed）过滤——
## 这样 evaluate 保持纯函数，测试里能直接断言"这条成不成立"。
func satisfied(ctx: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for d in DEEDS:
		if evaluate(String(d["id"]), ctx):
			out.append(String(d["id"]))
	return out


# ---------------- 内部 ----------------

## 标签层数。按需要时才算一次并写回 ctx ——
## 五条判定都要读它，重复调 count_tags 是白花钱。
func _tags(ctx: Dictionary) -> Dictionary:
	if not ctx.has("tag_counts"):
		ctx["tag_counts"] = UpgradeDB.count_tags(ctx.get("owned", {}))
	return ctx.get("tag_counts", {}) as Dictionary


func _evolved(ctx: Dictionary) -> Array:
	var e = ctx.get("evolved", [])
	if e is Array:
		return e as Array
	return []


## 本局押过的劫数 id 列表（v1.16）。
##
## ctx 由 main._evaluate_deeds() 组装、由 content_test 直接构造，
## 两边都可能漏写这一项（比如只测正式关卡的旧用例），所以这里显式判 Array，
## 拿不到就返回空数组——四条形如"押了 N 道"的条目自然判 false，
## 不会因为缺字段把老用例带崩。
## 注意不要用 `:=` 接 ctx.get()：跨脚本字典取值没有静态类型，推断会失败。
func _trials(ctx: Dictionary) -> Array:
	var t = ctx.get("trials", [])
	if t is Array:
		return t as Array
	return []


## 押过的劫数里有几道是**赌注**（无代价的保底卡不算）。
##
## 只问 TrialDB.exists() 拿不到的 id（表被改名后的旧存档）也算一道赌注：
## 那种情况下玩家确实押过东西，宁可算数也不要把成就判掉。
func _bet_count(ctx: Dictionary) -> int:
	var n := 0
	for id in _trials(ctx):
		var t := TrialDB.get_trial(String(id))
		if t.is_empty():
			n += 1
			continue
		if not bool(t.get("safe", false)):
			n += 1
	return n


func _weapon_count(owned: Dictionary) -> int:
	var n := 0
	for key in owned:
		if String(key).begins_with("w_") and int(owned[key]) > 0:
			n += 1
	return n


## 本局兵器里的最高等级。单兵器法则下它就是"本命练到几级"。
## 上限读 UpgradeDB.WEAPON_MAX_LEVEL 而不是写死 8：抬高上限时条目自动跟上，
## 不会出现"上限改到 12 了，门派条目还停在 8 就发币"这种静默错位。
func _max_weapon_level(owned: Dictionary) -> int:
	var best := 0
	for key in owned:
		if String(key).begins_with("w_"):
			best = maxi(best, int(owned[key]))
	return best


## 已经用几把**不同**的兵器通过关。
##
## 数据来源是 GameState.flags 里的 weapon_clear_<id>，由 main._evaluate_deeds()
## 在通关那一刻写入（轮回劫不算——它不是"通关一关"）。
## 单兵器法则把"兵器多样性"从局内挤到了局间，这条是那个位移的落点。
func _weapon_clears() -> int:
	var n := 0
	for wid in UpgradeDB.WEAPONS:
		if GameState.get_flag("weapon_clear_" + String(wid)):
			n += 1
	return n


func _any_cleared() -> bool:
	for i in range(LevelDB.level_count()):
		var lvd := LevelDB.level(i)
		if GameState.get_flag("cleared_" + String(lvd.get("id", ""))):
			return true
	return false


func _all_cleared() -> bool:
	if LevelDB.level_count() <= 0:
		return false
	for i in range(LevelDB.level_count()):
		var lvd := LevelDB.level(i)
		if not GameState.get_flag("cleared_" + String(lvd.get("id", ""))):
			return false
	return true
