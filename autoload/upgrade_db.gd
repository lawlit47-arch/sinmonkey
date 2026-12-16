## 升级 / 武器 / 标签 数据库（autoload，节点名 UpgradeDB）
##
## 所有局内成长内容都集中在这里，方便配平：
##   UPGRADES   —— 三选一卡池
##   WEAPONS    —— 武器元数据
##   TAGS       —— 标签（套装）定义与阈值效果
## 数值改动只需要动这个文件，不需要碰战斗逻辑。
extends Node

const MAX_WEAPONS := 5

## 兵器等级上限（v1.14「深练」）。
##
## 背景：v1.3 起"一轮只玩一把兵器"，于是通关率退化成了"兵器栏开几件"的函数——
## 一件兵器 = 0%（L2/L3/L4），两件 = 13%，五件 = 50%。详见 DEVELOPMENT_LOG §8.30.8。
## 方案 A（放宽兵器栏）会推翻用户明确要求的"锁一把"；方案 B 保留这条规则，
## 改为把这唯一一把练得更深：单件兵器的成长曲线从 Lv.8 延到 Lv.WEAPON_MAX_LEVEL。
##
## ⚠️ 这是全项目最敏感的配平旋钮之一（另一处是 player._xp_needed）。
## 改动它必须重跑四关 ≥16 轮 human + perfect，并记录逐轮波数。
const WEAPON_MAX_LEVEL := 8

## 单兵器法则下**本命兵器卡**的抽卡权重倍率（v1.14「深练」的第二个旋钮）。
##
## 为什么光有经验补偿不够：经验只决定"升级几次"，兵器的**深度**由它自己吃到几张卡决定。
## 一件兵器全项目最陡的成长曲线就是它自己的等级（回风煞刃 Lv.8 的扫掠数 1→4、
## 单次伤害 ×1.66，合计约 6.6 倍），而三十张卡里只有一两张轮到它——
## 单兵器法则于是同时缺了"升级次数"（已由 SOLO_XP_MULT 补）和"每次升级落到哪儿"。
## 这里补的是后者：既然全场只有它一件兵器，它就该是每一轮的常客。
##
## 数值口径：卡片基础权重 common=100，已持有兵器原本 ×1.35 → 135。
## 再乘 2.0 后约 270，占单轮池子的 12%–15%（池子约 23 张），
## 开局三十次升级里能吃到 6–8 张，才够把一件兵器推到满级。
## ⚠️ 与 SOLO_XP_MULT、WEAPON_MAX_LEVEL 同属敏感旋钮：改它必须重跑四关 ≥16 轮。
const SOLO_WEAPON_WEIGHT := 2.0

## 本命卡权重覆盖（**实验专用**）。0 = 不覆盖，走 SOLO_WEAPON_WEIGHT。
var solo_weight_override: float = 0.0

## 兵器上限覆盖（**实验专用**）。0 = 不覆盖，走 WEAPON_MAX_LEVEL。
##
## 只服务 balance_sim 的 --wcap= 扫描：同一次会话里跑 8/12/16 三档做对照，
## 不必来回改常量重编译。游戏内必须恒为 0。
var weapon_max_override: int = 0


## 某张卡的等级上限。武器卡受 WEAPON_MAX_LEVEL（或实验覆盖）约束，其余走自身 max。
func card_max(up: Dictionary) -> int:
	var m := int(up.get("max", 1))
	if String(up.get("kind", "")) == "weapon":
		var lim := weapon_max_override if weapon_max_override > 0 else WEAPON_MAX_LEVEL
		# max <= 0 的是"无上限"通用卡，武器卡永远不是这一类，但保留防御
		if m > 0:
			return lim
	return m

# ---------------- 标签（套装） ----------------

const TAGS: Dictionary = {
	"jingu": {
		"name": "风雷", "color": Color(1.0, 0.72, 0.20),
		"desc": "增幅攻击与范围",
		"tiers": {
			3: "全武器伤害 +20%",
			5: "暴击伤害 +50%，攻击范围 +15%",
		},
	},
	"vine": {
		"name": "阴煞", "color": Color(0.40, 0.90, 0.45),
		"desc": "持续伤害与控制",
		"tiers": {
			3: "命中附加 5 点/秒 撕裂伤害",
			5: "击杀时爆发阴煞，对周围造成 35 点伤害",
		},
	},
	"peach": {
		"name": "生息", "color": Color(1.0, 0.55, 0.70),
		"desc": "生存、回复与成长",
		"tiers": {
			3: "每秒回复 1.5 点生命",
			5: "最大生命 +60，经验获取 +20%",
		},
	},
	"wind": {
		"name": "疾影", "color": Color(0.45, 0.90, 1.00),
		"desc": "机动、冷却与拾取",
		"tiers": {
			3: "全武器冷却 -15%",
			5: "移动速度 +25，闪避冷却 -30%",
		},
	},
	# 原「共鸣」标签。去掉弟弟之后改名为「煞意」——
	# 凌云体内阴阳双丹，命中时黑煞翻涌，停手时理智回笼。
	"will": {
		"name": "煞意", "color": Color(1.0, 0.90, 0.35),
		"desc": "强化煞意充能与解放阴丹",
		"tiers": {
			3: "煞意充能 +30%",
			5: "解放阴丹伤害 +80%，释放后保留 40% 煞意",
		},
	},
}

# ---------------- 武器 ----------------

## 武器元数据。base_* 为 1 级数值，成长写在各武器类内部。
const WEAPONS: Dictionary = {
	"staff": {
		"name": "回风煞刃", "tag": "jingu", "rarity": "common",
		"desc": "围绕凌云旋转的煞刃，持续切割近身敌人",
		"owner": "player",
	},
	"boomerang": {
		"name": "寒星梭", "tag": "jingu", "rarity": "common",
		"desc": "抛出后飞回，穿透路径上的敌人",
		"owner": "player",
	},
	"aura": {
		"name": "玄阴气环", "tag": "peach", "rarity": "common",
		"desc": "在凌云脚下生成气环，灼烧范围内敌人",
		"owner": "player",
	},
	"needle": {
		"name": "追魂刺", "tag": "wind", "rarity": "rare",
		"desc": "自动锁定最近的敌人射出追踪刺",
		"owner": "player",
	},
	# 原为「弟的武器」。玩法改单人之后改为凌云自己甩出去的横扫冲击。
	"cannon": {
		"name": "风雷轰", "tag": "will", "rarity": "rare",
		"desc": "向最近的敌人甩出一道冲击，落点小范围爆炸",
		"owner": "player",
	},
	"thunder": {
		"name": "九霄雷云", "tag": "vine", "rarity": "epic",
		"desc": "随机在敌人头顶降下落雷，造成范围伤害",
		"owner": "player",
	},
	"lotus": {
		"name": "太极莲台", "tag": "will", "rarity": "rare",
		"desc": "绕自身旋转的莲台，伤害随当前煞意提升（最高 1.9 倍）",
		"owner": "player",
	},
	"cloud": {
		"name": "风雷步痕", "tag": "wind", "rarity": "rare",
		"desc": "移动时留下风痕，踩到的敌人持续受伤并减速",
		"owner": "player",
	},
	# v0.9.2：九件兵器里唯一的"直线贯穿"。刻意用 rare 而不是 common，
	# 让它在卡池里的出现频率低一点 —— 池子从 8 件扩到 9 件会稀释所有旧兵器的
	# 升级概率，而第四关的通关率正贴着目标下限，稀释的代价必须压到最小。
	"bow": {
		"name": "裂空弓", "tag": "wind", "rarity": "rare",
		"desc": "拉弓射出一支直线贯穿箭，穿透路径上的敌人",
		"owner": "player",
	},
}

# ---------------- 兵器通灵（v0.7） ----------------
#
# 一件兵器练到一定等级、又恰好握着对应的「引子」心得时，可以继续往上走一阶：
# 通灵形态不是第九件新武器（不占武器栏），而是把这把兵器换成另一套数值与外观。
#
# 设计意图：后期第 30 次升级如果只是"+12% 伤害"，玩家是感觉不到的。
# 通灵给长线构筑一个明确的里程碑——"我把回风煞刃练成了定海神针"，
# 这件事本身有画面、有名字、有台词，而不是一个数字。
#
# req       —— 兵器等级门槛。定 6 而不是满级 8：正式关（通关约 Lv.30）够得着，
#              轮回劫（中位 Lv.41）里则相当常见，两个模式都能玩到。
# catalyst  —— 引子心得卡 id，持有 1 层即可，不需要堆满。
const EVOLUTIONS: Dictionary = {
	"staff": {
		"name": "风雷双煞", "req": 6, "catalyst": "p_area",
		"desc": "多出一道反向相追的煞刃，刃身更长，扫掠更密",
	},
	"boomerang": {
		"name": "三星寒梭", "req": 6, "catalyst": "p_cd",
		"desc": "一次甩出三枚寒梭，来回穿透次数大增",
	},
	"aura": {
		"name": "吞天阴环", "req": 6, "catalyst": "p_regen",
		"desc": "气环扩大三成并内外双叠，灼烧频率明显加快",
	},
	"needle": {
		"name": "万刺归源", "req": 6, "catalyst": "p_critdmg",
		"desc": "追魂刺分化成三重刺雨，穿透目标更多且在敌群里来回穿刺",
	},
	"cannon": {
		"name": "破界风雷", "req": 6, "catalyst": "p_damage",
		"desc": "双发轰击不同目标，落点炸开的冲击覆盖半屏",
	},
	"thunder": {
		"name": "风雷万钧", "req": 6, "catalyst": "p_dot",
		"desc": "多劈两道天雷，雷印更快落下并烧出持续伤口",
	},
	"lotus": {
		"name": "太极心印", "req": 6, "catalyst": "p_willrate",
		"desc": "莲台扩大并逆旋，煞意对伤害的加成上限大幅提升",
	},
	"cloud": {
		"name": "风痕无涯", "req": 6, "catalyst": "p_speed",
		"desc": "风痕数量翻倍、停留更久，减速更深",
	},
	"bow": {
		"name": "贯日神弓", "req": 6, "catalyst": "p_crit",
		"desc": "一次三箭扇形齐发，箭身更粗更远，贯穿目标更多",
	},
}

# ---------------- 卡池 ----------------

## kind: weapon（武器升级/解锁） | passive（被动） | evolve（通灵，由 EVOLUTIONS 派生）
const UPGRADES: Array[Dictionary] = [
	# ---- 武器 ----
	{"id": "w_staff", "kind": "weapon", "weapon": "staff", "max": 8, "rarity": "common"},
	{"id": "w_boomerang", "kind": "weapon", "weapon": "boomerang", "max": 8, "rarity": "common"},
	{"id": "w_aura", "kind": "weapon", "weapon": "aura", "max": 8, "rarity": "common"},
	{"id": "w_needle", "kind": "weapon", "weapon": "needle", "max": 8, "rarity": "rare"},
	{"id": "w_cannon", "kind": "weapon", "weapon": "cannon", "max": 8, "rarity": "rare"},
	{"id": "w_thunder", "kind": "weapon", "weapon": "thunder", "max": 8, "rarity": "epic"},
	{"id": "w_lotus", "kind": "weapon", "weapon": "lotus", "max": 8, "rarity": "rare"},
	{"id": "w_cloud", "kind": "weapon", "weapon": "cloud", "max": 8, "rarity": "rare"},
	{"id": "w_bow", "kind": "weapon", "weapon": "bow", "max": 8, "rarity": "rare"},

	# ---- 通用（v1.4）：max = 0 表示**無上限** ----
	#
	# 存在的理由：以前每张卡都有上限，等级一高（Lv.25+）全部点满，
	# roll_options 返回空数组 → 三选一没有牌可发 → 界面卡死（截图里就是这个）。
	# 这八张是"保底永远有牌"，每级收益刻意压低，避免变成无脑堆单一属性。
	{"id": "g_damage", "kind": "generic", "tag": "", "rarity": "common", "max": 0,
		"name": "淬体", "desc": "全武器伤害 +7%"},
	{"id": "g_hp", "kind": "generic", "tag": "", "rarity": "common", "max": 0,
		"name": "养气", "desc": "最大生命 +18，并立即回复等量生命"},
	{"id": "g_speed", "kind": "generic", "tag": "", "rarity": "common", "max": 0,
		"name": "轻身", "desc": "移动速度 +4%"},
	{"id": "g_crit", "kind": "generic", "tag": "", "rarity": "common", "max": 0,
		"name": "凝神", "desc": "暴击率 +3%"},
	{"id": "g_area", "kind": "generic", "tag": "", "rarity": "common", "max": 0,
		"name": "拓界", "desc": "攻击范围 +6%"},
	{"id": "g_cd", "kind": "generic", "tag": "", "rarity": "common", "max": 0,
		"name": "疾息", "desc": "技能冷却 -3%"},
	{"id": "g_pickup", "kind": "generic", "tag": "", "rarity": "common", "max": 0,
		"name": "广纳", "desc": "拾取范围 +20"},
	{"id": "g_will", "kind": "generic", "tag": "", "rarity": "common", "max": 0,
		"name": "蓄煞", "desc": "煞意充能 +10%"},

	# ---- 风雷 ----
	{"id": "p_damage", "kind": "passive", "tag": "jingu", "rarity": "common", "max": 8,
		"name": "风雷淬体", "desc": "全武器伤害 +12%"},
	{"id": "p_area", "kind": "passive", "tag": "jingu", "rarity": "common", "max": 6,
		"name": "雷域扩张", "desc": "攻击范围 +10%"},
	{"id": "p_crit", "kind": "passive", "tag": "jingu", "rarity": "rare", "max": 6,
		"name": "破煞明瞳", "desc": "暴击率 +6%"},
	{"id": "p_critdmg", "kind": "passive", "tag": "jingu", "rarity": "rare", "max": 5,
		"name": "贯日一击", "desc": "暴击伤害 +30%"},

	# ---- 阴煞 ----
	{"id": "p_dot", "kind": "passive", "tag": "vine", "rarity": "rare", "max": 5,
		"name": "阴煞蚀骨", "desc": "命中附加 3 点/秒 持续伤害（3秒）"},
	{"id": "p_knock", "kind": "passive", "tag": "vine", "rarity": "common", "max": 4,
		"name": "荡煞横扫", "desc": "击退力度 +60%"},
	{"id": "p_thorns", "kind": "passive", "tag": "vine", "rarity": "common", "max": 6,
		"name": "魔纹反噬", "desc": "受到接触伤害时反弹 8 点伤害"},
	{"id": "p_slow", "kind": "passive", "tag": "vine", "rarity": "rare", "max": 4,
		"name": "阴煞缠身", "desc": "被你命中的敌人减速 15%"},

	# ---- 生息 ----
	{"id": "p_hp", "kind": "passive", "tag": "peach", "rarity": "common", "max": 8,
		"name": "源体锻体", "desc": "最大生命 +25 并立即回复等量生命"},
	{"id": "p_regen", "kind": "passive", "tag": "peach", "rarity": "common", "max": 5,
		"name": "生息续命", "desc": "每秒回复 0.8 点生命"},
	{"id": "p_armor", "kind": "passive", "tag": "peach", "rarity": "rare", "max": 5,
		"name": "玄冰护体", "desc": "受到伤害减免 5%"},
	{"id": "p_xp", "kind": "passive", "tag": "peach", "rarity": "common", "max": 6,
		"name": "源体通灵", "desc": "经验获取 +15%"},
	{"id": "p_lifesteal", "kind": "passive", "tag": "peach", "rarity": "rare", "max": 4,
		"name": "吞煞回血", "desc": "每次击杀回复 1.5 点生命"},

	# ---- 疾影 ----
	{"id": "p_cd", "kind": "passive", "tag": "wind", "rarity": "common", "max": 6,
		"name": "风雷疾息", "desc": "全武器冷却 -8%"},
	{"id": "p_speed", "kind": "passive", "tag": "wind", "rarity": "common", "max": 6,
		"name": "风雷步", "desc": "移动速度 +14"},
	{"id": "p_pickup", "kind": "passive", "tag": "wind", "rarity": "common", "max": 5,
		"name": "纳源", "desc": "经验拾取范围 +30%"},
	{"id": "p_dashcd", "kind": "passive", "tag": "wind", "rarity": "rare", "max": 4,
		"name": "风雷遁", "desc": "闪避冷却 -18%"},

	# ---- 煞意（特色，原「共鸣」） ----
	{"id": "p_willrate", "kind": "passive", "tag": "will", "rarity": "common", "max": 6,
		"name": "双丹共鸣", "desc": "煞意充能速率 +22%"},
	{"id": "p_slamdmg", "kind": "passive", "tag": "will", "rarity": "rare", "max": 6,
		"name": "阴丹解放", "desc": "解放阴丹伤害 +40%"},
	{"id": "p_slamkeep", "kind": "passive", "tag": "will", "rarity": "epic", "max": 3,
		"name": "余煞未散", "desc": "释放阴丹后保留 35% 煞意"},
	{"id": "p_willdmg", "kind": "passive", "tag": "will", "rarity": "rare", "max": 5,
		"name": "阴阳相济", "desc": "全武器伤害随煞意提升，满煞意时 +50%（每层 +10%）"},
	{"id": "p_willheal", "kind": "passive", "tag": "will", "rarity": "rare", "max": 5,
		"name": "太极回春", "desc": "煞意充满后每秒回复 2.2 点生命（每层 +2.2）"},
]

const RARITY_COLOR: Dictionary = {
	"common": Color(0.82, 0.86, 0.94),
	"rare": Color(0.36, 0.66, 1.0),
	"epic": Color(0.78, 0.42, 1.0),
}

const RARITY_NAME: Dictionary = {
	"common": "普通", "rare": "稀有", "epic": "史诗",
}

# ---------------- 通灵 ----------------

static func evolve_id(wid: String) -> String:
	return "e_" + wid


func evolve_name(wid: String) -> String:
	if EVOLUTIONS.has(wid):
		return String(EVOLUTIONS[wid]["name"])
	return ""


func evolve_catalyst(wid: String) -> String:
	if EVOLUTIONS.has(wid):
		return String(EVOLUTIONS[wid]["catalyst"])
	return ""


## 通灵所需的兵器等级门槛
func evolve_req(wid: String) -> int:
	if EVOLUTIONS.has(wid):
		return int(EVOLUTIONS[wid]["req"])
	return 0


## 引子心得的显示名（图鉴 / HUD / 升级卡共用，避免三处各查一次表）
func evolve_catalyst_name(wid: String) -> String:
	var cid := evolve_catalyst(wid)
	if cid == "":
		return ""
	var up := get_upgrade(cid)
	if up.is_empty():
		return cid
	return String(up.get("name", cid))


## 该兵器是否已具备通灵条件（等级达标 + 引子心得已持有 + 尚未通灵）
func evolve_ready(owned: Dictionary, wid: String) -> bool:
	if not EVOLUTIONS.has(wid):
		return false
	if int(owned.get(evolve_id(wid), 0)) > 0:
		return false
	var ev: Dictionary = EVOLUTIONS[wid]
	if int(owned.get("w_" + wid, 0)) < int(ev["req"]):
		return false
	return int(owned.get(String(ev["catalyst"]), 0)) >= 1


## 「临门一脚」清单：兵器等级已经达标、却还差那条引子心得的兵器。
##
## 返回 {引子心得 id → 兵器 id}。
##
## 为什么需要它：v0.7 里通灵条件只写在图鉴中，局内完全看不见。
## 于是最常见的一局是"回风煞刃练到 Lv.7、死活等不到硕大无朋"——
## 玩家根本不知道自己离通灵只差一张卡，也不知道该等哪一张。
## 这里把它算出来，交给 HUD（显示还差什么）与抽卡池（给这张心得加权）。
func pending_catalysts(owned: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for wid in EVOLUTIONS:
		var key := String(wid)
		if int(owned.get(evolve_id(key), 0)) > 0:
			continue  # 已通灵
		if int(owned.get("w_" + key, 0)) < evolve_req(key):
			continue  # 等级还不够，先别催玩家
		var ev: Dictionary = EVOLUTIONS[key]
		if int(owned.get(String(ev["catalyst"]), 0)) >= 1:
			continue  # 已经握着引子，只等升级界面刷出通灵卡
		out[String(ev["catalyst"])] = key
	return out


## 把通灵条件拼成一条伪卡，塞进抽取池。
func _evolve_upgrade(wid: String) -> Dictionary:
	return {
		"id": evolve_id(wid), "kind": "evolve", "weapon": wid,
		"rarity": "epic", "max": 1,
	}


# ---------------- 抽取 ----------------

func get_upgrade(id: String) -> Dictionary:
	for u in UPGRADES:
		if String(u["id"]) == id:
			return u
	return {}


func weapon_name(wid: String) -> String:
	if WEAPONS.has(wid):
		return String(WEAPONS[wid]["name"])
	return wid


func weapon_tag(wid: String) -> String:
	if WEAPONS.has(wid):
		return String(WEAPONS[wid]["tag"])
	return "jingu"


## 生成一条卡片的显示信息（标题 / 描述 / 稀有度 / 标签 / 等级）
func make_card(up: Dictionary, owned: Dictionary) -> Dictionary:
	var id := String(up["id"])
	var cur := int(owned.get(id, 0))
	var card := {
		"id": id,
		"kind": String(up["kind"]),
		"rarity": String(up.get("rarity", "common")),
		"level": cur,
		"next_level": cur + 1,
		"max_level": card_max(up),
	}
	if up["kind"] == "weapon":
		var wid := String(up["weapon"])
		card["title"] = weapon_name(wid)
		card["tag"] = weapon_tag(wid)
		card["weapon"] = wid
		if cur == 0:
			card["desc"] = "【新武器】" + String(WEAPONS[wid]["desc"])
		else:
			card["desc"] = "%s 强化至 Lv.%d" % [weapon_name(wid), cur + 1]
	elif up["kind"] == "evolve":
		var ewid := String(up["weapon"])
		card["title"] = evolve_name(ewid)
		card["tag"] = weapon_tag(ewid)
		card["weapon"] = ewid
		card["evolve"] = true
		card["level"] = int(owned.get("w_" + ewid, 0))
		card["next_level"] = 0
		card["max_level"] = 1
		card["desc"] = "【通灵】%s 化作 %s：%s" % [
			weapon_name(ewid), evolve_name(ewid), String(EVOLUTIONS[ewid]["desc"])
		]
	else:
		card["title"] = String(up["name"])
		card["desc"] = String(up["desc"])
		card["tag"] = String(up.get("tag", "jingu"))
		# 这条心得正是某件"练够了却还差一步"的兵器的引子 → 标出来，
		# 让升级界面直接告诉玩家"拿它就能通灵"，
		# 而不是让玩家自己在图鉴里翻。
		var pend := pending_catalysts(owned)
		if pend.has(id):
			card["awaken_for"] = weapon_name(String(pend[id]))
	return card


## 抽取 count 张互不相同的升级卡。
func roll_options(owned: Dictionary, player_level: int, weapon_count: int, count: int) -> Array[Dictionary]:
	var pool: Array[Dictionary] = []
	# 通灵卡不进 UPGRADES 常量表，而是在满足条件时动态进池——
	# 这样同一件兵器不会出现"还没拿到也能抽到"的幽灵选项。
	for wid in WEAPONS:
		if evolve_ready(owned, String(wid)):
			pool.append(_evolve_upgrade(String(wid)))
	for up in UPGRADES:
		var id := String(up["id"])
		var cur := int(owned.get(id, 0))
		var cap := card_max(up)
		# max <= 0 = 无上限（通用强化）。这条判断是"卡池永不枯竭"的唯一保证，
		# 漏掉它的表现就是高等级时三选一发不出牌、界面卡住。
		if cap > 0 and cur >= cap:
			continue
		# 未解锁的卡不进池（v1.0）。已经拿过层数的卡永远可升级——
		# 否则"这关拿了、死亡清零"会让手里明明有的东西下一关突然升不了。
		if cur == 0 and not GameState.is_card_unlocked(id):
			continue
		# 本轮只玩一把兵器（v1.3）：别的兵器卡一律不进池。
		# 已持有的例外——防止"上一轮拿过、这一轮锁了另一把"时手里有东西升不了。
		# secondary_weapon（v1.12 实验字段）是唯一的其他例外：本命 + 1 把副兵器。
		var locked := chosen_weapon()
		if locked != "" and String(up["kind"]) == "weapon" and cur == 0 \
				and id != "w_" + locked and id != "w_" + secondary_weapon:
			continue
		if String(up["kind"]) == "weapon" and cur == 0 and weapon_count >= MAX_WEAPONS:
			continue
		pool.append(up)
	if pool.is_empty():
		return []

	# 新武器权重提升：场上武器越少越容易抽到，避免开局卡死
	var epic_bonus := clampf(float(player_level) * 0.06, 0.0, 0.6)
	var result: Array[Dictionary] = []
	var remaining := pool.duplicate()
	while result.size() < count and not remaining.is_empty():
		var total := 0.0
		var weights: Array[float] = []
		for up in remaining:
			var w := _weight_of(up, owned, weapon_count, epic_bonus)
			weights.append(w)
			total += w
		if total <= 0.0:
			break
		var roll := randf() * total
		var acc := 0.0
		var picked := -1
		for i in range(remaining.size()):
			acc += weights[i]
			if roll <= acc:
				picked = i
				break
		if picked < 0:
			picked = remaining.size() - 1
		result.append(make_card(remaining[picked], owned))
		remaining.remove_at(picked)
	_ensure_early_weapon(result, owned, weapon_count)
	return result


## 保底：武器少于 2 件时，强制三选一里出现一张「新武器」，
## 避免开局连续抽到被动导致完全没有输出手段。
func _ensure_early_weapon(result: Array[Dictionary], owned: Dictionary, weapon_count: int) -> void:
	# v1.3：本轮锁了一把兵器，就不该再"保底推一把新兵器"——
	# 那等于绕过玩家自己的选择，硬塞一把他没选的兵器。
	if chosen_weapon() != "":
		return
	if weapon_count >= 2 or result.is_empty():
		return
	for c in result:
		if String(c["kind"]) == "weapon":
			return
	var candidates: Array[Dictionary] = []
	for up in UPGRADES:
		if String(up["kind"]) != "weapon":
			continue
		var uid := String(up["id"])
		if int(owned.get(uid, 0)) != 0:
			continue
		# 未解锁的武器不能靠保底塞进来（v1.0）
		if not GameState.is_card_unlocked(uid):
			continue
		candidates.append(up)
	if candidates.is_empty():
		return
	result[0] = make_card(candidates[randi() % candidates.size()], owned)


## 商城列表用的名字/说明。武器卡在表里只登记 weapon id，
## 名字与描述在 WEAPONS 里——这里做一层归一，UI 不用自己判断。
func card_name(card_id: String) -> String:
	var up := get_upgrade(card_id)
	if up.is_empty():
		return card_id
	if up.has("name"):
		return String(up["name"])
	var wid := String(up.get("weapon", ""))
	if wid != "":
		return weapon_name(wid)
	return card_id


func card_desc(card_id: String) -> String:
	var up := get_upgrade(card_id)
	if up.is_empty():
		return ""
	var kind := String(up.get("kind", ""))
	var wid := String(up.get("weapon", ""))
	if kind == "weapon" and WEAPONS.has(wid):
		return "【新兵器】" + String(WEAPONS[wid]["desc"])
	if up.has("desc"):
		return String(up["desc"])
	return ""


## 本轮锁定的兵器 id；""=没锁（测试/模拟里走完整卡池）。
func chosen_weapon() -> String:
	return GameState.chosen_weapon if GameState != null else ""


## 副兵器（v1.12，**实验字段**）：本命之外额外允许进池的一把兵器 id。
##
## ⚠️ 默认恒为 ""，游戏规则仍是"锁一把"——这个字段只服务于配平实验：
## balance_sim 的 --second 会随机给一把，用来实测"方案 A（本命+副兵器）"
## 到底能把通关率拉回多少，给设计决策供数。没有实验在跑时它必须是空串。
var secondary_weapon: String = ""


## 选兵器界面：从全部兵器里随机抽 n 把（不重复）。
## 稀有度给权重，但不是纯随机——史诗偶尔才出现一次，抽到才有惊喜。
func random_weapon_choices(n: int, rng: RandomNumberGenerator = null) -> Array[String]:
	var r := rng
	if r == null:
		r = RandomNumberGenerator.new()
		r.randomize()
	var pool: Array[String] = []
	for wid in WEAPONS.keys():
		pool.append(String(wid))
	var out: Array[String] = []
	while out.size() < n and not pool.is_empty():
		var total := 0.0
		var weights: Array[float] = []
		for wid in pool:
			var w := 1.0
			match String(WEAPONS[wid].get("rarity", "common")):
				"common": w = 1.0
				"rare": w = 0.65
				"epic": w = 0.3
			weights.append(w)
			total += w
		var roll := r.randf() * total
		var acc := 0.0
		var pick := pool.size() - 1
		for i in range(pool.size()):
			acc += weights[i]
			if roll <= acc:
				pick = i
				break
		out.append(pool[pick])
		pool.remove_at(pick)
	return out


## 稀有度星级（卡面上的五颗星）
func rarity_stars(wid: String) -> int:
	var up: Dictionary = WEAPONS.get(wid, {})
	match String(up.get("rarity", "common")):
		"common": return 3
		"rare": return 4
		"epic": return 5
	return 3


## 商城价格（技能点）。按稀有度分档——越稀有越贵，
## 让"攒点买史诗"和"先买一堆便宜货"成为两种不同打法。
func card_price(card_id: String) -> int:
	var up := get_upgrade(card_id)
	if up.is_empty():
		return 0
	if String(up.get("kind", "passive")) == "weapon":
		match String(up.get("rarity", "common")):
			"common": return 6
			"rare": return 10
			"epic": return 16
		return 6
	match String(up.get("rarity", "common")):
		"common": return 4
		"rare": return 7
		"epic": return 11
	return 4


func _weight_of(up: Dictionary, owned: Dictionary, weapon_count: int, epic_bonus: float) -> float:
	# 通灵是构筑里程碑，一旦出现就该大概率被看到；
	# 但仍保留被其它史诗挤掉的可能，不至于每次必中。
	if String(up["kind"]) == "evolve":
		return 320.0
	var rarity := String(up.get("rarity", "common"))
	var w := 0.0
	match rarity:
		"common": w = 100.0
		"rare": w = 38.0
		"epic": w = 9.0
		_: w = 50.0
	if rarity == "epic":
		w *= 1.0 + epic_bonus
	# 临门一脚：这件兵器等的就是这张心得，给它三倍权重。
	# 不直接塞进卡池（那就等于保底必出，通灵就不再是个事件），
	# 只是让它从"三十张里碰运气"变成"很容易碰上"。
	if String(up["kind"]) == "passive" and pending_catalysts(owned).has(String(up["id"])):
		w *= 3.0
	# 未满级的武器优先给一点权重，保证构筑成型
	if String(up["kind"]) == "weapon":
		var cur := int(owned.get(String(up["id"]), 0))
		if cur == 0:
			w *= 2.2 if weapon_count < 3 else 1.2
		else:
			w *= 1.35
			# 单兵器法则（v1.14）：本命兵器是整局唯一的成长轴，它该是常客。
			# 只对"已持有"生效——新兵器卡在锁定时根本进不了池，两段不会叠加。
			var lock := chosen_weapon()
			if lock != "" and String(up["id"]) == "w_" + lock:
				w *= solo_weight_override if solo_weight_override > 0.0 else SOLO_WEAPON_WEIGHT
	return w


# ---------------- 数值结算 ----------------

## 基础属性模板
static func base_stats() -> Dictionary:
	return {
		"max_hp": 110.0,
		"move_speed": 205.0,
		"damage_mult": 1.0,
		"cd_mult": 1.0,
		"area_mult": 1.0,
		"crit": 0.05,
		"crit_mult": 1.8,
		"armor": 0.0,
		"regen": 0.0,
		"lifesteal_on_kill": 0.0,
		"pickup_radius": 90.0,
		"dash_cd_mult": 1.0,
		"knockback_mult": 1.0,
		"dot_damage": 0.0,
		"thorns": 0.0,
		"slow_on_hit": 0.0,
		"chain_explode": 0.0,
		"xp_mult": 1.0,
		"coin_mult": 1.0,
		"will_rate": 1.0,
		"will_damage": 1.0,
		"will_heal": 0.0,
		"burst_damage_mult": 1.0,
		"burst_keep": 0.0,
	}


## 把已拥有的被动效果累加到 stats 上。
func apply_passives(stats: Dictionary, owned: Dictionary) -> void:
	for id in owned:
		var count := int(owned[id])
		if count <= 0:
			continue
		match String(id):
			"p_damage": stats["damage_mult"] += 0.12 * count
			"p_area": stats["area_mult"] += 0.10 * count
			"p_crit": stats["crit"] += 0.06 * count
			"p_critdmg": stats["crit_mult"] += 0.30 * count
			"p_dot": stats["dot_damage"] += 3.0 * count
			"p_knock": stats["knockback_mult"] += 0.60 * count
			"p_thorns": stats["thorns"] += 8.0 * count
			"p_slow": stats["slow_on_hit"] += 0.15 * count
			"p_hp": stats["max_hp"] += 25.0 * count
			"p_regen": stats["regen"] += 0.8 * count
			"p_armor": stats["armor"] += 0.05 * count
			"p_xp": stats["xp_mult"] += 0.15 * count
			"p_lifesteal": stats["lifesteal_on_kill"] += 1.5 * count
			"p_cd": stats["cd_mult"] *= pow(0.92, count)
			"p_speed": stats["move_speed"] += 14.0 * count
			"p_pickup": stats["pickup_radius"] += 30.0 * count
			"p_dashcd": stats["dash_cd_mult"] *= pow(0.82, count)
			"p_willrate": stats["will_rate"] += 0.22 * count
			"p_slamdmg": stats["burst_damage_mult"] += 0.40 * count
			"p_slamkeep": stats["burst_keep"] += 0.35 * count
			"p_willdmg": stats["will_damage"] += 0.10 * count
			# 通用无限强化（v1.4）
			"g_damage": stats["damage_mult"] += 0.07 * count
			"g_hp": stats["max_hp"] += 18.0 * count
			"g_speed": stats["move_speed"] *= pow(1.04, count)
			"g_crit": stats["crit"] += 0.03 * count
			"g_area": stats["area_mult"] += 0.06 * count
			"g_cd": stats["cd_mult"] *= pow(0.97, count)
			"g_pickup": stats["pickup_radius"] += 20.0 * count
			"g_will": stats["will_rate"] += 0.10 * count
			"p_willheal": stats["will_heal"] += 2.2 * count


## 统计每个标签的持有层数
func count_tags(owned: Dictionary) -> Dictionary:
	var counts := {}
	for key in TAGS:
		counts[key] = 0
	for id in owned:
		var up := get_upgrade(String(id))
		if up.is_empty():
			continue
		var tag := ""
		if String(up["kind"]) == "weapon":
			tag = weapon_tag(String(up["weapon"]))
		else:
			tag = String(up.get("tag", ""))
		if tag != "" and counts.has(tag):
			counts[tag] = int(counts[tag]) + int(owned[id])
	return counts


## 应用套装效果
func apply_set_bonuses(stats: Dictionary, tag_counts: Dictionary) -> void:
	for tag in tag_counts:
		var n := int(tag_counts[tag])
		if n >= 3:
			match String(tag):
				"jingu": stats["damage_mult"] += 0.20
				"vine": stats["dot_damage"] += 5.0
				"peach": stats["regen"] += 1.5
				"wind": stats["cd_mult"] *= 0.85
				"will": stats["will_rate"] += 0.30
		if n >= 5:
			match String(tag):
				"jingu":
					stats["crit_mult"] += 0.50
					stats["area_mult"] += 0.15
				"vine": stats["chain_explode"] += 35.0
				"peach":
					stats["max_hp"] += 60.0
					stats["xp_mult"] += 0.20
				"wind":
					stats["move_speed"] += 25.0
					stats["dash_cd_mult"] *= 0.70
				"will":
					stats["burst_damage_mult"] += 0.80
					stats["burst_keep"] += 0.40


func tag_color(tag: String) -> Color:
	if TAGS.has(tag):
		return TAGS[tag]["color"] as Color
	return Color(0.7, 0.7, 0.7)


func tag_name(tag: String) -> String:
	if TAGS.has(tag):
		return String(TAGS[tag]["name"])
	return tag
