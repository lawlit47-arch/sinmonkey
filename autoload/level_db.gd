## 关卡与波次配置（autoload，节点名 LevelDB）
##
## 玩法从「坚持 6 分钟」改成「清波次」之后，所有关卡内容都集中在这里：
##   LEVELS —— 关卡列表，每关一串波次
##   wave 结构：
##     spawn  字典，敌人类型 → 数量（普通波）
##     elite  字符串或数组，本波的精英／Boss（会额外获得 elite_hp 倍率）
##     hp     本波血量倍率（叠在关卡基础倍率之上）
##     dmg    本波接触伤害倍率
##
## 设计依据（用户要求）：
##   第一关：容易通关，全小兵，Boss 只是一只精英怪 → 5 波
##   第二关：非常难、要手法，但不是不可能 → 20 波
## 波次制相比计时的好处：压力是"成批来、清完喘一口"的节奏，
## 玩家能明确看到「还剩几波」，也便于逐波精确配平血量。
extends Node

## 波次之间的休整时间：给玩家喘息、捡经验、看升级。
## 第二关刻意比第一关短（见下方 LEVELS 的 inter 字段）——
## 第一关是教学关，休整长一点不影响；第二关的休整时间是玩家唯一的回血窗口，
## 缩短它会显著抬高整体压力，比单纯堆血更有效地制造"艰难"。
const INTERMISSION: float = 4.0
## 每批最多同时放出的敌人数。一次全放会瞬间糊屏，分批进场才有节奏感。
## 第二关用更大的批次、更短的间隔（见 LEVELS 的 batch / gap 覆盖），
## 让"涌入"这件事本身成为压力来源，而不只是靠血量堆时长。
const BATCH_SIZE: int = 7
const BATCH_GAP: float = 1.1

## 后段线性加压：第 late_from 波起，对该波的 hp / dmg 线性叠加一层压力。
##
## 为什么需要它：经验经济修复之后（见 player.gd 的 _xp_needed 注释），
## 20 波变成 95–100% 通关、危险血量时间 0.7% —— 「难」被稀释掉了。
## 直接手改 20 行波次数值既难收敛又不可逆，所以收敛成单点旋钮，
## 一个参数就能整体扫描（balance_sim 用 `--press=` 覆盖它）。
##
## 定值依据（第二关 human 档，各 20 轮）：
##   0.0 → 95% ｜ 0.8 → 95% ｜ **1.4 → 70%** ｜ 2.0 → 70%（已饱和）
## ⚠️ 1.4 以上**不再降低通关率**，只是把 315 秒拖成更长的时间。
##    想再变难不要调这个值——它已经到顶了，应该换杠杆（移速 spd、休整 inter）。
var late_pressure: float = 1.4

## 关卡可用 "press" 覆盖上面这个全局值（第三关就自带更陡的压力）。
## 而 balance_sim 的 --press= 走这个 override，优先级最高——
## 否则带 press 的关卡永远扫不动，配平实验就没法做了。
var press_override: float = -1.0
## 同理，关卡的 "hp_scale" 也能被 balance_sim 的 --hpscale= 覆盖。
## 两个都是 -1 表示"不覆盖"，走关卡自己的配置。
var hp_scale_override: float = -1.0
## 接触伤害总闸 override（v0.7 新增）。-1 表示不覆盖。
##
## 为什么需要第三个总闸：hp_scale 抬血量、press 抬后段斜率，
## 两者在同一个血量维度上叠加，而 §8.3 已经验证过——
## **血量加到一定程度就饱和**，真正决定通关率的是接触伤害。
## 之前没有这个旋钮，想抬高"碰一下有多疼"只能逐波手改 20 行 "dmg"。
var dmg_scale_override: float = -1.0

## 密度总闸（v1.12 新增）：整关**每波数量**的统一缩放。1.0 = 按表里写的来。
##
## 为什么还要第四个旋钮：v1.3 把"一局只能带一把兵器"定成规则之后，
## 玩家的清场能力掉到原来的 1/4 左右（五件兵器 → 一件），
## 而血量/伤害两个闸都**只能改变"每只怪多难打"，改不了"同时有几只"**。
## 实测：第三关 human 档把血量压到 25%（等效 0.4 倍）仍然只到第 10 波——
## 说明卡住的不是"打不死"，而是"根本打不完"：30 只同屏时一件兵器覆盖不过来，
## 玩家被围住、承伤 400+、死在密度峰上。
## 密度必须单独有一个旋钮，否则只能逐关手改 24 行 spawn 表（改完还不可逆）。
var count_scale_override: float = -1.0

## 开局爬坡总闸（v1.14 新增）：**只压前几波**的每波数量，线性淡出到 1.0。
##
## 为什么在密度总闸之外还要这一个：
## v1.13 的 16 轮实测显示第三关 16 局**全部死在第 2–6 波**（平均 2.9/24，等级 Lv.8），
## 没有一局越过第 10 波——问题不在后段，而在"一件兵器还没长大就被密度淹死"：
##   · bot 清场速度 28–36 击杀/分
##   · 第三关第 2 波就是 24 只、第 3 波 26 只，等效涌入 ≈ 55–60 只/分
## 缺口是结构性的（约 1.8 倍），而且**越死越补不上**——等级上不去，清场更慢。
## 而兵器本身的成长是够的（回风煞刃 Lv.8 的扫掠数 1→4、单次伤害 ×1.66，合计 ≈ 6.6 倍）。
## 所以这里压的不是"整关难度"，而是**前段爬坡**：让玩家有机会长到 Lv.6+，
## 之后再让后段压力照常接管。整关难度总闸（count_scale）仍然保留给均匀缩放用。
##
## 语义：第 i 波的数量倍率 = lerp(early_scale, 1.0, i / early_until)。
##   early_until 默认 6（开场六波）。**刻意不挂 late_from**——
##   v1.14 首版曾让它取 late_from（第三关 = 14），结果 0/16 平均等级 8.3→7.1：
##   把 14 波全压掉等于饿死经验引擎，方向反了。真正的教训：
##   · 压多 = 少经验 = 长不大 → 等于没改；
##   · 压少（三波）= 总击杀只少 30/650，经验几乎无损，而开局不再被围死。
##
## 但 3 波会造出一个**断崖**：第三关 16 轮里连续四局都死在"第 4 波"、击杀数
## 一模一样都是 67 —— 那是 ramp 一取回 1.0，第 4 波立刻从 0.87 跳到 30 只的结果。
## 所以改成 6 波：倍率 0.60→0.93 平滑爬完，第 4 波只有 24 只。
var early_scale_override: float = -1.0

## 开局爬坡的**长度**覆盖（v1.14 实验专用，0 = 不覆盖走关卡自带的 early_until）。
##
## 与 early_scale 分开是因为两者回答不同的问题：
##   early_scale 问"前几波压到多低"，
##   early_until 问"压到第几波为止"。
## v1.14 首版把 early_until 误设成 late_from（第三关 14 波）→ 经验引擎被饿死。
## 这两个数必须能分别扫，否则"压早段"和"压太长"两种错会因为同一组结果无法区分。
var early_until_override: int = 0


const LEVELS: Array[Dictionary] = [
	# ================= 第一关 =================
	{
		"id": "l1",
		"name": "第一关 · 龙脊村",
		"sub": "煞卒成群，尽头是一头煞兽",
		"tag": "易",
		"win_head": "通关！",
		"tag_color": Color(0.45, 0.90, 0.55),
		"bg_tint": Color(0.70, 0.80, 0.74),
		"waves": [
			{"spawn": {"grunt": 6, "frog": 2}, "hp": 1.00, "dmg": 1.00},
			{"spawn": {"grunt": 10, "frog": 3}, "hp": 1.00, "dmg": 1.00},
			{"spawn": {"grunt": 10, "brute": 4}, "hp": 1.05, "dmg": 1.00},
			{"spawn": {"grunt": 12, "brute": 6, "bone": 3}, "hp": 1.10, "dmg": 1.08},
			# 收尾精英：煞傀本关只出现这一只，血量压到 0.68 倍——
			# 它的定位是"比小兵硬一点、需要专门处理的目标"，不是真正的 Boss 战。
			# 首轮模拟里 0.5 倍被 bot 秒掉（全程承伤 0），太没存在感，故上调。
			{"spawn": {"grunt": 10}, "elite": "golem", "elite_hp": 0.68, "hp": 1.10, "dmg": 1.12},
		],
	},
	# ================= 第二关 =================
	{
		"id": "l2",
		"name": "第二关 · 阴风山脉",
		"sub": "二十波围杀，终点是黑风煞主",
		"tag": "难",
		"win_head": "通关！这一棍，替他打完了",
		"tag_color": Color(1.0, 0.42, 0.42),
		"bg_tint": Color(0.62, 0.70, 0.86),
		# 第二关的三项节奏参数全部收紧：休整更短、每批更多、间隔更短。
		# 首轮模拟（2026-10-17）显示旧参数下 bot 2/2 通关、全程承伤仅 111、
		# 危险血量时间 0.0% —— 完全达不到"异常艰难"。血量是其次，
		# 真正缺的是"同一时刻要处理多少东西"，所以这里优先动密度。
		"inter": 2.5,
		"batch": 11,
		"gap": 0.70,
		# 从第 11 波（索引 10）起接受 late_pressure 旋钮的线性加压。
		# 前半段（1–10 波）刻意不加：前 10 波的作用是让玩家把构筑铺起来，
		# 在这里加压会重新制造"等级追不上"的死锁——那正是本次要修掉的问题。
		"late_from": 10,
		# 开局爬坡（v1.14）。原因见文件顶部 early_scale_override 的推导：
		# v1.3 锁成一把兵器之后，第二~四关的**开场六波**密度仍是五兵器时代的口径，
		# 一件 Lv.1 的兵器对 18–24 只怪，实测有 1/4 的局在第二波就被围死。
		# 只压开场六波（early_until 默认 6），总击杀约少 90/650，由经验补偿兜回来。
		"early_scale": 0.60,
		# spd 是本轮新加的移速倍率。加它的理由来自首轮模拟的一个反直觉发现：
		# 单纯加敌人数量反而让 bot 通关更快（381s vs 579s）——敌人越多经验越多，
		# 等级涨得比难度快。玩家基础移速 205、小怪 82，只要还能无代价地风筝，
		# 数量与血量就都只是"迟早清完"。抬高移速才能真正压缩走位空间。
		"waves": [
			{"spawn": {"grunt": 8, "frog": 3}, "hp": 1.00, "dmg": 1.00, "spd": 1.00},
			{"spawn": {"grunt": 16}, "hp": 1.06, "dmg": 1.08, "spd": 1.02},
			{"spawn": {"grunt": 14, "brute": 5}, "hp": 1.13, "dmg": 1.16, "spd": 1.05},
			{"spawn": {"grunt": 16, "brute": 8}, "hp": 1.22, "dmg": 1.25, "spd": 1.08},
			{"spawn": {"grunt": 14, "brute": 8, "bone": 4}, "hp": 1.33, "dmg": 1.35, "spd": 1.11},
			{"spawn": {"grunt": 14}, "elite": "golem", "elite_hp": 0.95, "hp": 1.40, "dmg": 1.28, "spd": 1.14},
			{"spawn": {"grunt": 18, "brute": 10, "spitter": 4}, "hp": 1.52, "dmg": 1.36, "spd": 1.17},
			{"spawn": {"brute": 8, "bone": 11}, "hp": 1.66, "dmg": 1.45, "spd": 1.20},
			{"spawn": {"grunt": 20, "robot": 7}, "hp": 1.82, "dmg": 1.50, "spd": 1.23},
			# 第 10 波是「双煞傀」——中段最硬的一道墙。
			# 20 轮模拟里 human 档 4 次阵亡有 2 次卡在这里（另两次在第 14、17 波），
			# 说明它是"尖峰"而不是"曲线"：两只 35% 减伤、抗击退 0.75 的精英同时进场，
			# 玩家既推不开也绕不过。保留双精英这个设计，但把单只血量从 1.15 压到 0.95。
			{"spawn": {"grunt": 14}, "elite": ["golem", "golem"], "elite_hp": 0.95, "hp": 2.00, "dmg": 1.58, "spd": 1.26},
			{"spawn": {"grunt": 20, "brute": 11, "spitter": 5}, "hp": 2.20, "dmg": 1.74, "spd": 1.29},
			{"spawn": {"robot": 11, "bone": 11}, "hp": 2.42, "dmg": 1.95, "spd": 1.32},
			{"spawn": {"grunt": 24, "brute": 13}, "hp": 2.66, "dmg": 2.20, "spd": 1.34},
			# 第 14 波引入搜捕队长：会冲锋、残血会召唤，是第二关中段的"手法检查点"
			{"spawn": {"grunt": 18}, "elite": "warden", "elite_hp": 1.30, "hp": 2.92, "dmg": 2.55, "spd": 1.36},
			{"spawn": {"brute": 16, "robot": 11, "spitter": 6}, "hp": 3.34, "dmg": 2.90, "spd": 1.38},
			{"spawn": {"grunt": 26, "bone": 13}, "hp": 3.63, "dmg": 3.08, "spd": 1.40},
			{"spawn": {"grunt": 20}, "elite": ["golem", "warden"], "elite_hp": 1.45, "hp": 3.94, "dmg": 3.26, "spd": 1.41},
			{"spawn": {"robot": 13, "brute": 16, "spitter": 7}, "hp": 4.27, "dmg": 3.44, "spd": 1.43},
			{"spawn": {"grunt": 28, "bone": 15, "brute": 16}, "hp": 4.62, "dmg": 3.62, "spd": 1.44},
			# 最终波：黑风煞主 + 持续补充的小兵。Boss 血量倍率单独给，
			# 不跟着波次的 5.00 一起翻，否则会硬到没有解法。
			{"spawn": {"grunt": 14, "robot": 8}, "elite": "yeti", "elite_hp": 1.55, "hp": 5.00, "dmg": 3.80, "spd": 1.45},
		],
	},
	# ================= 第三关 =================
	#
	# 定位：不是"第二关加长版"，而是换一种压力。
	#   第二关 = 推不动的墙（高护甲 + 抗击退 + 血量），玩家学的是"处理硬目标"；
	#   第三关 = 甩不掉的群（血煞 138 速）+ 必须单独处理的冲锋（执法卫 22% 减伤）。
	# 新单位只有三个，但全部是新行为组合，不是为了凑数而加的换皮怪。
	#
	# 为什么是 24 波而不是再拉到 30：L2 的 20 波已经跑出 315 秒，
	# 经验经济在 25 波以上基本饱和（Lv.35 之后升级带来的增幅小于一波的压力增幅），
	# 再加波数只会让"最后一波"变成纯体力活。24 波是"还能靠构筑解决"的上限。
	{
		"id": "l3",
		"name": "第三关 · 天阙城",
		"sub": "二十四波执法卫，终点是大长老",
		"tag": "极难",
		"win_head": "通关！名字要回来了",
		"tag_color": Color(1.0, 0.55, 0.30),
		"bg_tint": Color(0.72, 0.68, 0.86),
		# 节奏比第二关更紧：休整 2.2s、每批 12 只、间隔 0.62s。
		# 这一关的回血窗口几乎为零，玩家必须靠走位而不是靠喘息活下来。
		"inter": 2.2,
		"batch": 12,
		"gap": 0.62,
		# 后段加压从第 15 波起（比第二关晚 4 波）：
		# 前 14 波要容纳三个新单位的登场与玩家的构筑成型，压早了会重现 XP 死锁。
		#
		# press 三次调整的最终值 1.0（1.6 → 1.2 → 1.0）：
		#   1.6：perfect 1/16、human 0/16，死亡集中在 16–23 波，"极难"顶成"不可能"；
		#   1.2：perfect 6/12、human 1/12，仍低于 20% 的目标下限；
		#   1.0：配合血煞降速与血量总闸 0.90，末波生效倍率 10.62——
		#        **低于**第二关的 12.00。第三关的"更难"来自新兵种与 24 波的时长，
		#        而不是靠后段加压堆数字，这是三次扫描得出的结论。
		"late_from": 14,
		"press": 1.0,
		# 血量总闸：整关配平只动这个数。0.90 由模拟收敛得出（见 balance_sim 记录）。
		"hp_scale": 0.90,
		# 接触伤害总闸（v1.20）：1.05 是"L3 漂移处置"的定稿值。
		# 2026-11-26 夜间档实证：L3 human 通关率漂到 63/63/69%（三批 16 轮，池 65%，
		# 超出 20–50% 上限）；血量杠杆已饱和——hp_scale 0.95 反而跑出 75%
		# （过了开局检查点的局，+5% 血挡不住，死亡集中在中后段）；
		# dmg_scale 1.05 → 44%，落回区间。死亡分布（中后段贴身围杀）与杠杆指向一致。
		"dmg_scale": 1.05,
		# 开局爬坡（v1.14）：压开场六波。第三关第 2 波就是 24 只，
		# 一件 Lv.1 兵器清不过来 —— 16 轮里有 8 轮死在第 2–5 波。
		"early_scale": 0.60,
		"waves": [
			{"spawn": {"ember": 10}, "hp": 1.00, "dmg": 1.00, "spd": 1.00},
			{"spawn": {"ember": 12, "grunt": 12}, "hp": 1.06, "dmg": 1.06, "spd": 1.02},
			{"spawn": {"halberd": 4, "ember": 12}, "hp": 1.13, "dmg": 1.12, "spd": 1.05},
			{"spawn": {"grunt": 18, "ember": 12}, "hp": 1.22, "dmg": 1.18, "spd": 1.08},
			{"spawn": {"halberd": 6, "brute": 8}, "hp": 1.32, "dmg": 1.25, "spd": 1.11},
			# 第 6 波：执法校尉首次登场。只放一只、血量不打折（1.00），
			# 作用是"教学"——让玩家在第一波压力还轻的时候认识它的召唤机制。
			{"spawn": {"grunt": 16}, "elite": "captain", "elite_hp": 1.00, "hp": 1.50, "dmg": 1.32, "spd": 1.14},
			{"spawn": {"ember": 20, "spitter": 5}, "hp": 1.62, "dmg": 1.40, "spd": 1.17},
			{"spawn": {"halberd": 10, "bone": 12}, "hp": 1.75, "dmg": 1.48, "spd": 1.20},
			{"spawn": {"robot": 12, "ember": 18}, "hp": 1.89, "dmg": 1.56, "spd": 1.23},
			# 第 10 波：校尉 + 煞傀。跨关组合——旧的硬墙配新的召唤，
			# 玩家必须决定先拆哪个（先杀校尉会断援军，但墙会一直推进）。
			{"spawn": {"grunt": 18}, "elite": ["captain", "golem"], "elite_hp": 1.05, "hp": 2.04, "dmg": 1.65, "spd": 1.26},
			{"spawn": {"halberd": 12, "brute": 14}, "hp": 2.20, "dmg": 1.76, "spd": 1.28},
			{"spawn": {"ember": 22, "spitter": 6}, "hp": 2.38, "dmg": 1.88, "spd": 1.30},
			{"spawn": {"bone": 16, "robot": 14}, "hp": 2.57, "dmg": 2.02, "spd": 1.32},
			{"spawn": {"halberd": 10}, "elite": "warden", "elite_hp": 1.35, "hp": 2.78, "dmg": 2.18, "spd": 1.34},
			{"spawn": {"halberd": 14, "ember": 22}, "hp": 3.00, "dmg": 2.36, "spd": 1.36},
			{"spawn": {"spitter": 9, "brute": 18}, "hp": 3.24, "dmg": 2.56, "spd": 1.38},
			# 第 17 波：双校尉。两只都会召唤执法卫，场上最多同时存在 12 只援军，
			# 是这一关"资源分配"的峰值——不清援军会被淹，只清援军本体永远不死。
			{"spawn": {"grunt": 24}, "elite": ["captain", "captain"], "elite_hp": 1.15, "hp": 3.50, "dmg": 2.78, "spd": 1.39},
			{"spawn": {"robot": 18, "bone": 18}, "hp": 3.78, "dmg": 3.02, "spd": 1.40},
			{"spawn": {"halberd": 18, "ember": 24}, "hp": 4.08, "dmg": 3.28, "spd": 1.42},
			{"spawn": {"grunt": 22}, "elite": ["captain", "warden"], "elite_hp": 1.45, "hp": 4.40, "dmg": 3.56, "spd": 1.44},
			{"spawn": {"spitter": 10, "halberd": 20}, "hp": 4.74, "dmg": 3.85, "spd": 1.46},
			{"spawn": {"brute": 24, "robot": 20}, "hp": 5.10, "dmg": 4.15, "spd": 1.47},
			{"spawn": {"ember": 24}, "elite": ["golem", "warden"], "elite_hp": 1.55, "hp": 5.48, "dmg": 4.45, "spd": 1.48},
			# 终波：天道盟大长老。Boss 血量倍率 1.60（黑风煞主是 1.55），略高一点点——
			# 它更硬（50% 减伤）、弹幕更快（金色 205 vs 雪球 165），但冲锋距离相同，
			# 所以总体只比黑风煞主高一档，把"更难的那一档"留给数值模拟去确认。
			{"spawn": {"grunt": 16, "robot": 10}, "elite": "tianjiang", "elite_hp": 1.60, "hp": 5.90, "dmg": 4.80, "spd": 1.50},
		],
	},
	# ================= 第四关 =================
	#
	# 定位：前三关的压力分别是「厚度」（L1）、「墙」（L2）、「群 + 冲锋」（L3）。
	#   第四关换的是**节奏**：地底怨煞速度 132、血量只有 52，它咬不死人，
	#   但它永远出现在你正要去的方向上；黑袍祭司在中距离持续给压力。
	#   这一关考的不是"能不能处理硬目标"，而是"一边换位一边还在输出"。
	#
	# 为什么只有 20 波（少于第三关的 24）：
	#   黑衣人的弹幕是**直线**而不是旋转，玩家在它面前的输出窗口比在天道盟大长老面前更短，
	#   每多一波都在拉长"高专注度"的持续时间。20 波是"还能靠构筑解决"的上限。
	{
		"id": "l4",
		"name": "第四关 · 黑煞源头",
		"sub": "二十波怨煞，直面黑衣人与那位大人",
		"tag": "终章",
		"win_head": "通关！那句话，说出口了",
		"tag_color": Color(0.72, 0.62, 1.0),
		"bg_tint": Color(0.52, 0.46, 0.72),
		# 节奏：休整 2.0s（比第三关的 2.2 更短）、每批 13 只、间隔 0.58s。
		#
		# ⚠️ 首轮配置是 2.4 / 11 / 0.66（"略松于第三关"），模拟结果是
		#    human 2/2、perfect 2/2 全通关，承伤仅 661–885——比第三关还轻松。
		#    原因不是血量，而是密度：地底怨煞 52 血，任何一件武器都能顺手扫掉，
		#    "永远贴在你退路上"这句话只有在**同时来得多**的时候才成立。
		#    所以这一关的杠杆是密度三件套（inter / batch / gap），不是血量。
		# 密度三件套（v0.7 复核时上调）：13 / 0.58 → 15 / 0.50。
		# 为什么再往上：v0.6 之后同样的参数在模拟里打出了 88% 通关率（终章目标 15–55%），
		# 而 88% 这一版的失败几乎全部来自"某一瞬间被围死"，不是持续压力——
		# 与本关原始设计意图（永远贴在你退路上）一致的解法是加密度而不是加血量。
		"inter": 2.0,
		"batch": 15,
		"gap": 0.50,
		# 后段加压从第 13 波（索引 12）起，press 1.35。
		#
		# 为什么是 1.35（1.1 → 1.2 → 1.35）：
		#   1.1 时 human 全通关；1.2 时 human 60%，但"危险血量时间"只有 2.6%——
		#   也就是说这关不是靠持续施压把人磨死的，而是少数几个瞬间直接打死。
		#   模拟给出的建议是"上调接触伤害倍率"，因此同时把地底怨煞 6→8、
		#   黑袍祭司 13→16（这两个是本关自己的兵种），再把 press 抬到 1.35 补后段斜率。
		"late_from": 12,
		# press 1.35 → 1.6（v0.7 复核）。血量这一维已经饱和，
		# 但 press 同时抬血量**与接触伤害**，后者才是有效项。
		"press": 1.6,
		# 血量总闸 1.10：整关配平只动这一个数（第三关是 0.90）。
		# 这是终章，且只有 20 波——玩家的等级峰值比第三关低 2–3 级，
		# 同样的血量倍率对玩家来说更硬，所以这里反而要往上给。
		"hp_scale": 1.10,
		# 接触伤害总闸（v0.7 新增旋钮）：整关"碰一下有多疼"只动这一个数。
		# 1.30 的依据：不加这一项时 human 88% 全过；只加密度与 press 仍偏高，
		# 而接触伤害是唯一还没饱和的一维（§8.3 的老结论，这次重新验证了一遍）。
		"dmg_scale": 1.30,
		# 开局爬坡（v1.14）：终章的损伤倍率是 1.30，开场六波不压的话
		# 12 只地底怨煞贴上来就能把 Lv.1 打死（16 轮里 2 轮死在第 1 波、4 轮死在第 2 波）。
		"early_scale": 0.60,
		"waves": [
			{"spawn": {"wraith": 12}, "hp": 1.00, "dmg": 1.00, "spd": 1.00},
			{"spawn": {"wraith": 16, "judge": 2}, "hp": 1.08, "dmg": 1.05, "spd": 1.02},
			{"spawn": {"wraith": 18, "bone": 6}, "hp": 1.17, "dmg": 1.10, "spd": 1.04},
			{"spawn": {"judge": 6, "wraith": 16}, "hp": 1.27, "dmg": 1.16, "spd": 1.06},
			# 第 5 波：深渊魔卫首次登场。只放一只、血量不打折，作用与第三关的
			# 执法校尉相同——在压力还轻的时候让玩家认识它的召唤机制。
			{"spawn": {"wraith": 12}, "elite": "yecha", "elite_hp": 1.00, "hp": 1.38, "dmg": 1.22, "spd": 1.08},
			{"spawn": {"ember": 18, "wraith": 12}, "hp": 1.50, "dmg": 1.28, "spd": 1.10},
			{"spawn": {"halberd": 10, "judge": 5}, "hp": 1.63, "dmg": 1.34, "spd": 1.12},
			{"spawn": {"wraith": 24, "bone": 10}, "hp": 1.77, "dmg": 1.40, "spd": 1.14},
			{"spawn": {"robot": 12, "judge": 6}, "hp": 1.92, "dmg": 1.46, "spd": 1.16},
			# 第 10 波：深渊魔卫 + 煞傀。中段最硬的一道墙——
			# 一个召援军（噪音）一个推不动（硬目标），玩家必须决定先拆哪个。
			{"spawn": {"wraith": 16}, "elite": ["yecha", "golem"], "elite_hp": 1.05, "hp": 2.09, "dmg": 1.52, "spd": 1.18},
			{"spawn": {"halberd": 14, "ember": 20}, "hp": 2.27, "dmg": 1.60, "spd": 1.20},
			{"spawn": {"wraith": 26, "judge": 8}, "hp": 2.47, "dmg": 1.68, "spd": 1.22},
			{"spawn": {"judge": 6}, "elite": "captain", "elite_hp": 1.20, "hp": 2.68, "dmg": 1.76, "spd": 1.24},
			{"spawn": {"bone": 18, "robot": 16}, "hp": 2.91, "dmg": 1.84, "spd": 1.26},
			{"spawn": {"wraith": 8}, "elite": ["yecha", "warden"], "elite_hp": 1.40, "hp": 3.16, "dmg": 1.92, "spd": 1.28},
			{"spawn": {"wraith": 30, "halberd": 14}, "hp": 3.43, "dmg": 2.00, "spd": 1.30},
			{"spawn": {"judge": 10, "spitter": 8}, "hp": 3.72, "dmg": 2.10, "spd": 1.32},
			{"spawn": {"wraith": 20}, "elite": ["captain", "yecha"], "elite_hp": 1.50, "hp": 4.04, "dmg": 2.20, "spd": 1.34},
			{"spawn": {"brute": 22, "halberd": 18, "wraith": 20}, "hp": 4.38, "dmg": 2.32, "spd": 1.36},
			# 终波：黑衣人。Boss 血量倍率 1.55（与黑风煞主同级，低于天道盟大长老的 1.60）——
			# 它的"难"来自弹幕形态而不是血量，堆血只会把终局战拉成读条。
			{"spawn": {"wraith": 14}, "elite": "wumian", "elite_hp": 1.55, "hp": 4.75, "dmg": 2.44, "spd": 1.38},
		],
	},
]


## ================= 轮回劫 · 无尽 =================
##
## 四关通关之后没有"第五关"——故事在第四关讲完了。留下来的是街机式的无尽：
##   同一个角色、同一套构筑，看能撑到第几波。
##
## 实现方式与关卡完全不同：波次**不在表里，而在代码里按索引生成**。
## 生成器必须是纯函数（同样的 i 永远得到同样的波次）——
## main.gd 的 _spawn_enemy 每放一只怪都会重新调用 LevelDB.wave()，
## 一旦在里面用全局随机，同一波敌人会各自带上不同的血量倍率。
## 所以这里用「按 i 播种的局部 RandomNumberGenerator」，并把结果缓存。
const ENDLESS_INDEX: int = -1
const ENDLESS_ID: String = "endless"
## 名义上限：给 wave_count() 一个确数，也让 HUD/结算有东西可比。
## 300 波远远超过任何构造成的极限，本质是"不会到达"。
const ENDLESS_WAVE_CAP: int = 300

## 无尽模式的四段主题，每 5 波换一段，走完四段（20 波）算一轮「轮回」。
## 复用四关的美术与配音（TYPES 里已经有的 17 个兵种），零新增素材。
const ENDLESS_THEMES: Array[Dictionary] = [
	{
		"name": "龙脊村", "pool": ["grunt", "frog", "brute", "bone"],
		"elite": "golem", "boss": "golem", "tint": Color(0.70, 0.80, 0.74),
	},
	{
		"name": "阴风山脉", "pool": ["grunt", "brute", "bone", "robot", "spitter"],
		"elite": "warden", "boss": "yeti", "tint": Color(0.62, 0.70, 0.86),
	},
	{
		"name": "天阙城", "pool": ["ember", "halberd", "grunt", "bone", "robot"],
		"elite": "captain", "boss": "tianjiang", "tint": Color(0.72, 0.68, 0.86),
	},
	{
		"name": "黑煞源头", "pool": ["wraith", "judge", "bone", "ember", "halberd"],
		"elite": "yecha", "boss": "wumian", "tint": Color(0.52, 0.46, 0.72),
	},
]

## 血量 / 伤害曲线的线性段斜率（转指数之前的起步段）
const ENDLESS_HP_LINEAR: float = 0.085
const ENDLESS_DMG_LINEAR: float = 0.05

## 指数段的底数与拐点，四个数全部由 balance_sim 扫描得出（human 档、满局外成长）：
##
##   hp 1.095 / dmg 1.062 / 拐点 8 —— 中位第 **52** 波、单局 750 秒。
##     远超设计目标：玩家构筑在二三十波前后就到顶了，之后的波次只是在比谁更有耐心。
##   hp 1.22  / dmg 1.085         —— 中位 35 波、600 秒，仍然偏长。
##   hp 1.35  / dmg 1.12          —— 中位 16 波、331 秒，偏短，而且方差过小
##     （四轮 16/16/18），几乎没有"这一局手感特别好"的空间。
##   **hp 1.28 / dmg 1.10（采用）** —— 中位 20 波、370 秒，分布 17 / 35 / 17 / 20：
##     通常停在第 20 波前后，运气好能滚到 35 波。
##     这个方差是刻意保留的——无限模式一旦方差归零，重复游玩就没有意义了。
##
## 这四个做成 var 而不是 const，是为了让 balance_sim 能用 --ehp= / --edmg= 扫描。
var endless_hp_exp: float = 1.28
var endless_dmg_exp: float = 1.10
var endless_hp_knee: int = 5
var endless_dmg_knee: int = 5
## 移速线性爬但封顶 1.5 —— 超过这个数小怪会追得上玩家的基础 205，走位彻底失效。
const ENDLESS_SPD_STEP: float = 0.010
const ENDLESS_SPD_CAP: float = 1.5
## 同屏杂兵总数：起始 10，每波 +1.25，封顶 46（MAX_ENEMIES=96 留足余量给援军）。
const ENDLESS_COUNT_BASE: int = 10
const ENDLESS_COUNT_STEP: float = 1.25
const ENDLESS_COUNT_CAP: int = 46

## 生成结果的缓存：避免同一波被反复重算（每波要被调用几十次）
var _endless_cache: Dictionary = {}

## 无尽模式的虚拟关卡描述。level(-1) 返回它，
## 这样所有读关卡元信息的代码（HUD、结算、选关）都不需要特判。
const ENDLESS_LEVEL: Dictionary = {
	"id": ENDLESS_ID,
	"name": "轮回劫 · 无尽",
	"sub": "四段轮回反复上门，撑到第几波算第几波",
	"tag": "无尽",
	"win_head": "轮回结束了",
	"lose_head": "倒在第 %d 波",
	"tag_color": Color(0.95, 0.62, 0.95),
	"bg_tint": Color(0.60, 0.52, 0.68),
	"inter": 2.2,
	"batch": 12,
	"gap": 0.62,
	"waves": [],
}

## 选关界面写入、main.gd 读取。放在 autoload 上而不是靠场景参数传递，
## 是因为 change_scene_to_file 不携带参数，而为此新建一个全局又太重。
var selected_level: int = 0


func level_count() -> int:
	return LEVELS.size()


## 无尽用 -1 这个哨兵索引，正式关卡是 0..level_count()-1。
func is_endless(index: int) -> bool:
	return index == ENDLESS_INDEX


func level(index: int) -> Dictionary:
	if is_endless(index):
		return ENDLESS_LEVEL
	if index < 0 or index >= LEVELS.size():
		return {}
	return LEVELS[index]


func level_name(index: int) -> String:
	return String(level(index).get("name", "未知道路"))


# ---------------- 关卡空间（v1.0） ----------------
#
# 从"无限竞技场"改成"有边界的可走区域"：基调是上下窄、左右长，
# 但形状不一定规则——第一关是带慢波起伏的长带，第三关是哑铃（两个战场 + 一条走廊）。
#
# 为什么单独成表而不塞进 LEVELS：形状与配色要反复调，混在波次数据里会越来越难读，
# 而且改一次形状不该动到任何平衡数值。
#
# kind     —— band（长带）/ dumbbell（哑铃）
# hw / hh  —— 半宽 / 半高。hh 决定"上下能走多深"，是这个改造的核心参数
# ripple   —— 边缘起伏幅度，0 就是直边（太像跑道，不好看）
# neck     —— 腰部收缩比例，0~0.9
# ground   —— assets/tiles/ 下的瓦片名；tile 是每块瓦片的世界像素
# tint     —— 地面整体染色，用来和该关的 bg_tint 对齐
const ARENAS: Dictionary = {
	"l1": {
		"kind": "band", "hw": 1700.0, "hh": 430.0, "ripple": 55.0, "neck": 0.0,
		"ground": "ground_dirt", "tile": 64.0, "tint": Color(0.92, 0.88, 0.82), "rocks": 6,
	},
	"l2": {
		"kind": "band", "hw": 2400.0, "hh": 380.0, "ripple": 80.0, "neck": 0.18,
		"ground": "ground_grass", "tile": 64.0, "tint": Color(0.88, 0.94, 1.00), "rocks": 10,
	},
	"l3": {
		"kind": "dumbbell", "hw": 2200.0, "hh": 470.0, "waist": 620.0, "corridor": 210.0,
		"ground": "ground_stone", "tile": 64.0, "tint": Color(0.94, 0.92, 0.96), "rocks": 8,
	},
	"l4": {
		"kind": "band", "hw": 3000.0, "hh": 330.0, "ripple": 95.0, "neck": 0.0,
		"ground": "ground_path", "tile": 64.0, "tint": Color(0.88, 0.84, 0.96), "rocks": 12,
	},
	"endless": {
		"kind": "band", "hw": 2600.0, "hh": 420.0, "ripple": 70.0, "neck": 0.10,
		"ground": "ground_stone", "tile": 64.0, "tint": Color(0.90, 0.88, 0.92), "rocks": 9,
	},
}


## 该关的可走区域参数。查不到就按无尽那套（保证永远有东西可画）。
func arena_of(index: int) -> Dictionary:
	var id := String(level(index).get("id", ENDLESS_ID))
	if ARENAS.has(id):
		return ARENAS[id]
	return ARENAS[ENDLESS_ID]



func wave_count(level_index: int) -> int:
	if is_endless(level_index):
		return ENDLESS_WAVE_CAP
	var w = level(level_index).get("waves", [])
	return (w as Array).size()


func wave(level_index: int, wave_index: int) -> Dictionary:
	if is_endless(level_index):
		return endless_wave(wave_index)
	var ws: Array = level(level_index).get("waves", [])
	if wave_index < 0 or wave_index >= ws.size():
		return {}
	var lv := level(level_index)
	var w: Dictionary = ws[wave_index]
	# 关卡级血量总闸：整关难度只动这一个数就能整体升降，不必逐波手改 24 行。
	# 与 late_pressure 的分工：hp_scale 平移整条曲线，press 只抬后段斜率。
	var hp_scale := hp_scale_override if hp_scale_override >= 0.0 else float(lv.get("hp_scale", 1.0))
	var dmg_scale := dmg_scale_override if dmg_scale_override >= 0.0 else float(lv.get("dmg_scale", 1.0))
	var press := press_override if press_override >= 0.0 else float(lv.get("press", late_pressure))
	var count_scale := count_scale_override if count_scale_override >= 0.0 else float(lv.get("count_scale", 1.0))
	# 开局爬坡：只在 wave_index < early_until 时生效，线性淡出，不与 count_scale 冲突
	var early := early_scale_override if early_scale_override >= 0.0 else float(lv.get("early_scale", 1.0))
	var early_until := int(lv.get("early_until", 6))
	if early_until_override > 0:
		early_until = early_until_override
	var count_mult := count_scale
	if early != 1.0 and wave_index < early_until:
		var prog := clampf(float(wave_index) / float(early_until), 0.0, 1.0)
		count_mult = count_scale * lerpf(early, 1.0, prog)
	if hp_scale == 1.0 and dmg_scale == 1.0 and press <= 0.0 and is_equal_approx(count_mult, 1.0):
		return w
	# 只有声明了 late_from 的关卡才加压：第一关是教学关，加了会破坏"容易通关"的定位
	var from := int(lv.get("late_from", -1))
	var k := 1.0
	if press > 0.0 and from >= 0 and wave_index >= from:
		# 线性递增而不是一刀切：突然抬高会让某一波变成不可逾越的墙，
		# 而逐波爬升能让玩家感知到"越来越吃力"，失败点也会分散在不同波次。
		var prog := float(wave_index - from + 1) / maxf(float(ws.size() - from), 1.0)
		k = 1.0 + press * prog
	var w2: Dictionary = w.duplicate()
	w2["hp"] = float(w.get("hp", 1.0)) * hp_scale * k
	w2["dmg"] = float(w.get("dmg", 1.0)) * dmg_scale * k
	if not is_equal_approx(count_mult, 1.0):
		# 每类至少留 1 只：缩到 0 会让那一波"空场"，玩家白等一个休整期，
		# 而且精英波的护卫没了会让节奏突然断掉。
		var sp: Dictionary = w.get("spawn", {})
		var sp2: Dictionary = {}
		for t in sp:
			sp2[String(t)] = maxi(1, int(round(float(sp[t]) * count_mult)))
		w2["spawn"] = sp2
	return w2


## 配平用：某一波最终生效的血量倍率（含 hp_scale 与后段加压）。
## balance_sim 与自查脚本都读它，避免各自算一遍导致口径不一致。
func effective_hp(level_index: int, wave_index: int) -> float:
	return float(wave(level_index, wave_index).get("hp", 1.0))


## 节奏参数：关卡可覆盖全局默认值（第二关就是靠这三项把密度拉满的）。
##
## wave_index 只对无尽模式有意义：它的 batch / gap 随波次收紧
## （越往后涌入越快、每批越多），正式关卡传 -1，走关卡自己的固定配置。
func intermission(level_index: int, wave_index: int = -1) -> float:
	if is_endless(level_index):
		# 休整从 2.6s 一路压到 1.2s：前 10 波给足喘息，之后逼玩家在空隙里做决定
		return maxf(1.2, 2.6 - 0.035 * float(maxi(wave_index, 0)))
	return float(level(level_index).get("inter", INTERMISSION))


func batch_size(level_index: int, wave_index: int = -1) -> int:
	if is_endless(level_index):
		return mini(12 + int(float(maxi(wave_index, 0)) * 0.35), 24)
	return int(level(level_index).get("batch", BATCH_SIZE))


func batch_gap(level_index: int, wave_index: int = -1) -> float:
	if is_endless(level_index):
		return maxf(0.42, 0.66 - 0.006 * float(maxi(wave_index, 0)))
	return float(level(level_index).get("gap", BATCH_GAP))


# ================= 轮回劫 · 波次生成 =================

## 按索引生成一波。纯函数 + 缓存：
##   同样的 i 必须永远返回同样的结果 —— main.gd 每放一只怪都会重读一次 wave()，
##   若此处混入全局随机，同一波的杂兵会各自拿到不同的血量倍率，
##   表现为"同样的煞卒有的两下一个、有的要七八下"。
func endless_wave(i: int) -> Dictionary:
	if _endless_cache.has(i):
		return (_endless_cache[i] as Dictionary)
	var w := _make_endless_wave(maxi(i, 0))
	_endless_cache[i] = w
	return w


func _make_endless_wave(i: int) -> Dictionary:
	# 局部 RNG：种子只由波次索引决定，因此是纯函数
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5EED + i * 0x9E37

	var hp: float
	var dmg: float
	if i <= endless_hp_knee:
		hp = 1.0 + ENDLESS_HP_LINEAR * float(i)
	else:
		var k := float(i - endless_hp_knee)
		hp = (1.0 + ENDLESS_HP_LINEAR * float(endless_hp_knee)) * pow(endless_hp_exp, k)
	if i <= endless_dmg_knee:
		dmg = 1.0 + ENDLESS_DMG_LINEAR * float(i)
	else:
		var dk := float(i - endless_dmg_knee)
		dmg = (1.0 + ENDLESS_DMG_LINEAR * float(endless_dmg_knee)) * pow(endless_dmg_exp, dk)
	var spd := minf(1.0 + ENDLESS_SPD_STEP * float(i), ENDLESS_SPD_CAP)

	var theme: Dictionary = ENDLESS_THEMES[(i / 5) % ENDLESS_THEMES.size()]
	var loop := i / (5 * ENDLESS_THEMES.size())
	var pool: Array = theme["pool"]

	# 杂兵数量：按随机权重摊到本主题的几种类型上，保证每波构成都不一样，
	# 但不会出现"整波只有一种怪"的极端结果（每类至少 3 只）。
	var n := mini(ENDLESS_COUNT_BASE + int(float(i) * ENDLESS_COUNT_STEP), ENDLESS_COUNT_CAP)
	var weights: Array = []
	var totalw := 0
	for _k in pool.size():
		var wv := rng.randi_range(3, 12)
		weights.append(wv)
		totalw += wv
	var spawn: Dictionary = {}
	var assigned := 0
	for k in pool.size():
		var budget := n - assigned
		var remaining_types := pool.size() - k
		if budget <= 0 or remaining_types <= 0:
			break
		var c: int
		if remaining_types == 1:
			c = budget
		else:
			c = int(round(float(n) * float(weights[k]) / float(totalw)))
			c = clampi(c, 1, maxi(1, budget - (remaining_types - 1)))
		assigned += c
		spawn[String(pool[k])] = c

	var out := {"spawn": spawn, "hp": hp, "dmg": dmg, "spd": spd}
	# 每 5 波（每段轮回的第 5 波）出一段的精英；第 20 / 40 / 60 波出该段 Boss。
	#
	# 精英血量不乘波次倍率（见 enemy.setup：精英只吃 elite_hp），
	# 所以这里必须用「目标有效血量 ÷ 该精英的基础血量」反推 elite_hp，
	# 否则远古ISO似的低级精英（煞傀 520）在后期会变成纸糊的。
	if i % (5 * ENDLESS_THEMES.size()) == (5 * ENDLESS_THEMES.size()) - 1:
		var boss_id := String(theme["boss"])
		out["elite"] = boss_id
		out["elite_hp"] = endless_elite_hp(boss_id, hp, loop, true)
	elif i % 5 == 4:
		var elite_id := String(theme["elite"])
		out["elite"] = elite_id
		out["elite_hp"] = endless_elite_hp(elite_id, hp, loop, false)
	return out


## 由目标有效血量反推 elite_hp。目标是"精英永远是这一波里最硬的那个，
## 但不能硬到把它打死的时间比清杂兵长十倍"。
## 系数取正式关卡的经验值：精英 ≈ 0.65 × 波次倍率 × 基础血，Boss ≈ 0.30 × 波次倍率 × 基础血。
func endless_elite_hp(type_id: String, wave_hp: float, loop: int, is_boss: bool) -> float:
	var base := float(EnemyDB_BASE_HP.get(type_id, 1000.0))
	var target := (780.0 if is_boss else 480.0) * wave_hp
	target *= 1.0 + (0.10 if is_boss else 0.06) * float(loop)
	return target / maxf(base, 1.0)


## 精英与 Boss 的基础血量。敌人 TYPES 挂在 enemy.gd 上（Enemy.TYPES），
## 但 level_db 是 autoload、初始化比场景早，直接引用 class_name 是安全的；
## 之所以还是抄一份常量，是为了让这里的公式不依赖 Enemy 场景是否被加载。
const EnemyDB_BASE_HP: Dictionary = {
	"golem": 520.0, "warden": 900.0, "captain": 1500.0, "yecha": 1250.0,
	"yeti": 3200.0, "tianjiang": 5200.0, "wumian": 6200.0,
}


## 某一波属于哪一段地域（HUD 用它显示当前所在的轮回段落）
func endless_realm_name(wave_index: int) -> String:
	var t: Dictionary = ENDLESS_THEMES[(maxi(wave_index, 0) / 5) % ENDLESS_THEMES.size()]
	return String(t.get("name", ""))


## 本关是否解锁：第一关永远开放，后续关卡需要通关前一关。
## 无尽模式单独处理：只要通关过任意一关就开放——
## 它是给"还想再打一会儿"的人准备的，不该锁在终章之后。
func is_unlocked(index: int) -> bool:
	if is_endless(index):
		return GameState.get_flag("cleared_" + String(level(0).get("id", "l1")))
	if index <= 0:
		return true
	var prev := level(index - 1)
	var key := "cleared_" + String(prev.get("id", ""))
	return bool(GameState.get_flag(key))


## 通关一关时调用，解锁下一关并落盘。
## 无尽模式不写"通关"标记：它没有终点，写任何 cleared_ 都会污染选关解锁链。
func mark_cleared(index: int) -> void:
	if is_endless(index):
		return
	var lv := level(index)
	if lv.is_empty():
		return
	GameState.set_flag("cleared_" + String(lv.get("id", "")), true)
