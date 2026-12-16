## 敌人：行为、受击反馈、死亡掉落
##
## 行为类型：
##   chaser  直线追击
##   charger 周期蓄力后高速冲刺（骸兵 / 铁傀）
##   tank    慢速高血、抗击退（煞傀精英）
##   spitter 中距离站位并周期性吐射弹
##   warden  冲锋型精英，残血召唤援军（搜捕队长）
##   boss    雪人：追击 + 冲锋 + 旋转雪球弹幕，半血进入「狂怒」
class_name Enemy
extends CharacterBody2D

static var _active: Array[Enemy] = []
static var _frames_cache: Dictionary = {}
static var _tex_cache: Dictionary = {}

const XP_SCENE: PackedScene = preload("res://xp_gem.tscn")

## 敌人类型表。
##
## 玩法改为「清波次」之后，min_time / weight 这套按时间随机抽取的字段已废弃——
## 每波出什么、出几只全部由 LevelDB 显式写死，配平才能逐波精确控制。
##
## 字段：
##   hp / dmg / speed  基础数值（还会再乘波次倍率）
##   armor   伤害减免比例（0–0.6）。这是本轮新增的"防御"维度：
##           光堆血只会让后期变成纯粹的读条，加防御才能逼玩家去堆穿透／暴击／持续伤害。
##   resist  抗击退（0–1），与 armor 是两条独立的轴
const TYPES: Dictionary = {
	"grunt": {
		"hp": 30.0, "speed": 82.0, "dmg": 7.0, "xp": 1,
		"behavior": "chaser", "scale": 7.2, "size": 22.0,
		"armor": 0.0, "resist": 0.0,
		"frames": ["res://assets/enemy_sprites/tiny_anim/grunt", 2],
		"tint": Color(1, 1, 1, 1),
	},
	"brute": {
		"hp": 95.0, "speed": 68.0, "dmg": 12.0, "xp": 2,
		"behavior": "chaser", "scale": 8.0, "size": 24.0,
		"armor": 0.10, "resist": 0.2,
		"frames": ["res://assets/enemy_sprites/tiny_anim/brute", 2],
		"tint": Color(1, 1, 1, 1),
	},
	"bone": {
		"hp": 110.0, "speed": 95.0, "dmg": 10.0, "xp": 2,
		"behavior": "charger", "scale": 9.25, "size": 22.0,
		"armor": 0.05, "resist": 0.1,
		"frames": ["res://assets/enemy_sprites/tiny_anim/bone", 2],
		"tint": Color(1, 1, 1, 1),
	},
	"robot": {
		"hp": 100.0, "speed": 112.0, "dmg": 9.0, "xp": 2,
		"behavior": "charger", "scale": 13.2, "size": 20.0,
		"armor": 0.12, "resist": 0.1,
		"frames": ["res://assets/enemy_sprites/tiny_anim/robot", 2],
		"tint": Color(0.85, 0.95, 1.0, 1),
	},
	# 唯一的远程单位：逼迫玩家在"拉开距离躲弹"与"贴脸输出"之间取舍。
	"spitter": {
		"hp": 70.0, "speed": 76.0, "dmg": 10.0, "xp": 3,
		"behavior": "spitter", "scale": 7.6, "size": 22.0,
		"armor": 0.0, "resist": 0.0,
		"frames": ["res://assets/enemy_sprites/tiny_anim/spitter", 2],
		"tint": Color(1.0, 0.72, 0.95, 1),
	},
	# 精英：石魔。慢、硬、抗击退，是"必须专门处理"的目标。
	# 贴图：Tiny Creatures 灰石傀儡（Clint Bellanger，CC0），16px 像素风。
	# scale 9.2 = 旧命中半径不变换算：16×9.2×0.31 ≈ 旧 128×1.15×0.31 ≈ 45px。
	"golem": {
		"hp": 520.0, "speed": 36.0, "dmg": 22.0, "xp": 9,
		"behavior": "tank", "scale": 9.2, "size": 34.0,
		"armor": 0.35, "resist": 0.75, "elite": true,
		"frames": ["res://assets/enemy_sprites/tiny_anim/golem", 2],
		"tint": Color(1, 1, 1, 1),
	},
	# 精英：搜捕队长。会冲锋、残血会召唤援军 —— 第二关中段的"手法检查点"。
	# 行为复用 charger + 一套独立的召唤阈值，BOSS 级的血量配冲锋型的速度。
	# 外观换成赤鬼（Tiny Creatures，CC0）染暖红（tint），区分精英身份。
	"warden": {
		"hp": 900.0, "speed": 70.0, "dmg": 24.0, "xp": 14,
		"behavior": "warden", "scale": 9.6, "size": 32.0,
		"armor": 0.30, "resist": 0.6, "elite": true,
		"frames": ["res://assets/enemy_sprites/tiny_anim/warden", 2],
		"tint": Color(1.0, 0.80, 0.72, 1),
	},
	# Boss：黑风煞主。高血高防，冲锋距离长；不再召唤小怪，
	# 主战手段是周期性的「四线旋转雪球弹幕」，半血后弹幕更密、冲锋更频。
	# p2_style = rage：二阶段「狂怒」——节奏加速型，唯一不动形态的那一个。
	"yeti": {
		"hp": 3200.0, "speed": 44.0, "dmg": 28.0, "xp": 70,
		"behavior": "boss", "scale": 16.0, "size": 44.0,
		"armor": 0.45, "resist": 0.9,
		"frames": ["res://assets/enemy_sprites/tiny_anim/yeti", 2],
		"tint": Color(1, 1, 1, 1),
		"p2_style": "rage",
	},

	# ================= 第三关 · 天阙（2026-10-22 新增）=================
	#
	# 设计意图：第二关的难点是"推不动的墙"（高护甲 + 抗击退 + 血量），
	# 第三关刻意换一个压力方向——「甩不掉的群」+「必须处理的冲锋」。
	# 所以三个新单位分别是：全游戏最快的杂兵、第二硬的冲锋兵、会召唤的精英。

	# 血煞：天阙杂兵。速度 128，是全游戏最快的追击型（煞卒 82、机关 112）。
	# 血量低到可以被任何武器顺手清掉，但它成群进场，逼玩家"永远在动"——
	# 第二关能靠站位硬扛，这一关站下来就会被慢慢啃死。
	#
	# ⚠️ 速度是它最敏感的一个数：首轮模拟用 138，perfect bot 的承伤从第二关的
	# 91 飙到 800–1700，24 波无一通关——玩家的 205 移速优势被"永远贴着一圈"
	# 抵消掉了。128 仍有同样的问题（human 档承伤 650–1150，是第二关的两倍），
	# 再降到 118（仍比第二名机关 112 快）后才把承伤拉回可接受的量级。
	# 接触伤害同样压到与煞卒持平的 7：它靠数量与速度吃饭，不该每口也更疼。
	"ember": {
		"hp": 70.0, "speed": 118.0, "dmg": 7.0, "xp": 2,
		"behavior": "chaser", "scale": 7.6, "size": 22.0,
		"armor": 0.0, "resist": 0.0,
		"frames": ["res://assets/enemy_sprites/tiny_anim/ember", 2],
		"tint": Color(1.0, 0.62, 0.52, 1),
	},
	# 执法卫：天阙主力。冲锋型 + 22% 减伤，比骨兵硬得多、比机关稍慢。
	# 定位是"必须单独处理的中量级"：不像煞卒可以靠光环磨死，
	# 冲锋前摇给了躲避窗口，但装甲让远程武器打它明显吃亏。
	"halberd": {
		"hp": 180.0, "speed": 92.0, "dmg": 15.0, "xp": 4,
		"behavior": "charger", "scale": 13.8, "size": 24.0,
		"armor": 0.22, "resist": 0.40,
		"frames": ["res://assets/enemy_sprites/tiny_anim/halberd", 2],
		"tint": Color(1.0, 0.92, 0.70, 1),
	},
	# 精英：执法校尉。冲锋 + 残血召唤，行为复用 warden。
	# 差别在 summon 字段：它召的是执法卫而不是煞卒（见 _check_summon），
	# 召唤物本身就有 22% 减伤，逼玩家在"清援军"和"压本体"之间分资源。
	"captain": {
		"hp": 1500.0, "speed": 80.0, "dmg": 30.0, "xp": 24,
		"behavior": "warden", "scale": 15.6, "size": 32.0,
		"armor": 0.34, "resist": 0.65, "elite": true,
		"summon": "halberd",
		"frames": ["res://assets/enemy_sprites/tiny_anim/captain", 2],
		"tint": Color(0.88, 0.95, 1.0, 1),
	},
	# Boss：天道盟大长老。黑风煞主的上位版——血更厚、甲更高、冲锋更远，
	# 弹幕换成金色（proj_tint），弹速更快（见 _fire_snow_barrage 的 boss 分级）。
	# 行为完全复用 boss 状态机：二阶段咆哮 + 冲锋落地震 + 加密弹幕都保留，
	# 不为新 Boss 另起一套逻辑——新逻辑意味着新的卡关可能，而它只能靠模拟兜底。
	#
	# v1.12 起 p2_style = decree：二阶段「天条宣判」——**放弃冲锋**，
	# 改为站定外推、把四线旋转弹幕换成瞄准型五道扇形戟光。
	# 这是三种二阶段里唯一一个"减少位移"的形态：玩家换到稳定的输出窗口，
	# 代价是不能再靠绕圈躲弹（扇形是盖住你站的那一片，不是绕着你转）。
	"tianjiang": {
		"hp": 5200.0, "speed": 52.0, "dmg": 34.0, "xp": 120,
		"behavior": "boss", "scale": 20.4, "size": 44.0,
		"armor": 0.50, "resist": 0.90,
		"frames": ["res://assets/enemy_sprites/tiny_anim/tianjiang", 2],
		"tint": Color(1.0, 0.90, 0.60, 1),
		"proj_tint": Color(1.0, 0.85, 0.35, 1),
		"proj_speed": 205.0,
		"p2_style": "decree",
	},
	# ================= 第四关 · 黑煞源头（2026-10-23 新增）=================
	#
	# 设计意图：前三关的压力分别来自「厚度」（L1）、「墙」（L2）、「群 + 冲锋」（L3）。
	# 第四关换的是**节奏**：地底怨煞速度快、血极薄，但它们不是靠咬死你，
	# 而是靠"永远有一只在你的退路上"逼你持续换位；黑袍祭司则在中距离一直给你压力。
	# 也就是说，前三关教的是"处理目标"，这一关考的是"不停移动的同时还在输出"。
	#
	# 新增 3 个小怪 + 1 个 Boss，全部复现有行为状态机，不新开逻辑分支——
	# 新逻辑意味着新的卡关可能，而这只能靠模拟兜底。

	# 地底怨煞：飘浮的斗篷身影。速度比血煞更快（132），但血量是全场最低（52）。
	# 定位是"走位噪音"：单只咬不死人，可一旦站着不动就会被三四只同时贴上。
	# 半透明（alpha 0.82）既是视觉上的鬼气，也顺手让玩家能看见身后的东西。
	"wraith": {
		"hp": 52.0, "speed": 132.0, "dmg": 8.0, "xp": 2,
		"behavior": "chaser", "scale": 7.3, "size": 22.0,
		"armor": 0.0, "resist": 0.0,
		"frames": ["res://assets/enemy_sprites/tiny_anim/wraith", 2],
		"tint": Color(0.74, 0.88, 1.0, 0.82),
	},
	# 黑袍祭司：黑煞源头的远程单位。行为复用 spitter（维持中距离吐弹），
	# 与吐信妖的区别是弹体更慢但更疼、站位更远（见 _tick_spitter 的距离参数由 TYPES 决定时，
	# 这里靠 contact_damage 与 hp 的配比来体现"不能贴脸打"的身份）。
	"judge": {
		"hp": 130.0, "speed": 72.0, "dmg": 16.0, "xp": 4,
		"behavior": "spitter", "scale": 7.6, "size": 22.0,
		"armor": 0.08, "resist": 0.1,
		"frames": ["res://assets/enemy_sprites/tiny_anim/judge", 2],
		"tint": Color(0.90, 0.82, 1.0, 0.92),
	},
	# 精英：深渊魔卫。带翼恶鬼，行为复用 warden（冲锋 + 残血召唤），
	# 召唤物换成地底怨煞而不是煞卒——援军是"噪音"而不是"第二波压力"，
	# 这与第三关的执法校尉（召硬单位）形成对照。
	"yecha": {
		"hp": 1250.0, "speed": 78.0, "dmg": 28.0, "xp": 20,
		"behavior": "warden", "scale": 9.6, "size": 32.0,
		"armor": 0.30, "resist": 0.55, "elite": true,
		"summon": "wraith",
		"frames": ["res://assets/enemy_sprites/tiny_anim/yecha", 2],
		"tint": Color(1.0, 0.74, 0.78, 1),
	},
	# Boss：黑衣人。它没有手脚，只有一只眼睛，所以主战手段是**直线瞳光**
	# （barrage="beam"）而不是黑风煞主／天道盟大长老那套"四线旋转弹幕"。
	# 冲锋与二阶段咆哮仍复用同一套 boss 状态机（不新开逻辑），
	# 但"每 5 秒扫一次直线"这件事本身就把解法从"绕圈"改成了"横向切入"：
	# 旋转弹幕要求玩家沿切线跑，直线弹幕要求玩家垂直穿过它——
	# 同一个走位习惯在这一关会失效，这是刻意的。
	# v1.12 起 p2_style = open_eye：二阶段「睁眼」——正面瞳光变两道 + **背后加一道**。
	# 正向的解法原样保留（从两道光之间侧身挤过去），被取消的是"绕到它背后就安全"
	# 这条默认答案。它背上一直有第二只眼睛，这一阶段只是终于睁开了。
	"wumian": {
		"hp": 6200.0, "speed": 40.0, "dmg": 32.0, "xp": 150,
		"behavior": "boss", "scale": 20.0, "size": 44.0,
		"armor": 0.48, "resist": 0.90,
		"frames": ["res://assets/enemy_sprites/tiny_anim/wumian", 2],
		"tint": Color(0.92, 0.86, 1.0, 1.0),
		"proj_tint": Color(0.62, 0.80, 1.0, 1.0),
		"proj_speed": 150.0,
		"barrage": "beam",
		"p2_style": "open_eye",
	},

	# 蛤蟆怪：用户指定保留回归的小怪。行为复用 chaser（直线追击），
	# 数值对齐最弱的煞卒，保证"成群出现、靠数量压人"的定位不变。
	# 外观是用户原来的精灵（5 帧 idle 动画，自带腿部/身体律动），64px 源图按
	# scale 1.8 投到屏幕 ≈ 115px，与煞卒同尺寸；命中半径公式自动跟随，平衡零扰动。
	"frog": {
		"hp": 34.0, "speed": 80.0, "dmg": 7.0, "xp": 1,
		"behavior": "chaser", "scale": 1.8, "size": 22.0,
		"armor": 0.0, "resist": 0.0,
		"frames": ["res://assets/enemy_sprites/frog", 5],
		"tint": Color(1, 1, 1, 1),
	},
}

# ---------------- 实例状态 ----------------

var type_id: String = "grunt"
var max_health: float = 26.0
var health: float = 26.0
var move_speed: float = 80.0
var contact_damage: float = 6.0
var xp_value: int = 1
var behavior: String = "chaser"
var knockback_resist: float = 0.0
var body_size: float = 22.0
## 视觉外接命中半径（像素）。
##
## 历史包袱：所有命中判定原来都写死 body_size * 0.5——煞傀只有 17px，
## 而贴图缩放后视觉半宽超过 100px，玩家必须"穿模进身体"才能打出伤害。
## 现在按贴图实际尺寸 × scale 换算，武器 / 玩家 / 接触伤害全部改用这个值，
## 原则是"看得见就打得到"，又不把整张方框都算成身体：
##   小怪（64×64 @1.8）≈ 36，煞傀（43×49 @2.6）≈ 40，黑风煞主（80×80 @3.2）≈ 79
var hit_radius: float = 22.0
## 伤害减免比例。与 knockback_resist 是两条独立的轴：
## 前者决定"好不好打死"，后者决定"能不能推开"。
var armor: float = 0.0
var is_elite: bool = false
var is_boss: bool = false
var is_dead: bool = false
## 狂躁标记：见 apply_enrage()。波次制下"最后一只打不死"会永久卡关，
## 这个标记是兜底机制的唯一开关（每波只触发一次，由 main.gd 控制）。
var is_enraged: bool = false

var _player: Node2D = null
## 可走区域缓存（v1.0）。见 _stay_in_arena()：懒加载，取不到就当无边界。
var _arena_ref: ArenaShape = null
var _arena: Node2D = null
var _sprite: Node = null
var _base_modulate: Color = Color(1, 1, 1, 1)
var _flash: float = 0.0
var _contact_cd: float = 0.0
var _knockback: Vector2 = Vector2.ZERO
var _knock_time: float = 0.0
var _slow_time: float = 0.0
var _slow_amount: float = 0.0
var _dot_dps: float = 0.0
var _dot_time: float = 0.0
var _dot_tick: float = 0.0

# 冲锋 / Boss 状态机
var _state: String = "chase"
var _state_time: float = 0.0
var _charge_dir: Vector2 = Vector2.RIGHT
var _next_charge: float = 2.5
var _summon_flags: int = 0
## Boss 阶段：1 = 常规，2 = 狂怒（血量首次压到一半以下触发，一次性）。
## 暴露为公共字段：HUD 与 content_test 都靠它断言阶段切换是否真的发生。
var phase: int = 1
# 远程单位开火计时
var _fire_cd: float = 1.2
# 黑风煞主雪球弹幕计时
var _next_snowball: float = 3.0
var _snow_volley: int = 0
var _snow_angle: float = 0.0
var _volley_timer: float = 0.0
## 弹幕外观与弹速：默认雪白慢速（黑风煞主），第三关天道盟大长老改为金色更快。
## 拆成字段而不是写死在 _fire_snow_barrage 里，是为了让"换皮"Boss 只改配置。
var _proj_tint: Color = Color(0.82, 0.90, 0.98, 1)
var _proj_speed: float = 165.0
## 弹幕形态：cross = 四线径向旋转（黑风煞主 / 天道盟大长老）；beam = 直线瞳光（黑衣人）。
## 做成配置字段而不是给黑衣人另写一套状态机：状态机的每个分支都意味着
## 新的卡关可能，而复用同一条状态转移路径只需保证两种形态都"可躲、可预判"。
var _barrage: String = "cross"
## 二阶段形态（v1.12）：由 TYPES.p2_style 决定，默认 rage。
##   rage     狂怒 —— 冲锋加密 + 弹幕加密（黑风煞主，v0.5 起的原形态，未改）
##   decree   天条宣判 —— 放弃冲锋 + 瞄准型五道扇形戟光（天道盟大长老）
##   open_eye 睁眼     —— 瞳光正面两道 + 背后一道（黑衣人）
## 三种形态共用同一条 boss 状态机，只换"发射什么"和"要不要冲锋"，
## 不新增状态——新增状态就等于新增一种卡死可能，而这只能靠模拟兜底。
var _p2_style: String = "rage"

# ---------------- 攻击预警（前戏） ----------------
##
## 玩家反馈："怪物没有攻击动作的前戏，无法预判何时打到身上。"
## 统一画在敌人自身的 _draw() 上（局部坐标即世界方向，敌人节点不旋转）：
##   charge  蓄力冲锋：红色警示线 + 箭头，起手时方向即锁定
##   snow    雪球弹幕：四条旋转射线
##   aim     吐信妖瞄准线
##   contact 精英/Boss 接触伤害预警环
## 注意不能改 _sprite.modulate 做高亮——_update_flash 每帧都会把它重置回
## _base_modulate，所以预警一律走独立绘制 + 位置抖动两条通道。
var _tg_mode: String = "none"
var _tg_dir: Vector2 = Vector2.RIGHT
var _tg_time: float = 0.0

# ---------------- 障碍绕行（v1.8）----------------
##
## 病根：所有追击分支都是「朝玩家一条直线」，而 move_and_slide() 只负责
## 沿碰撞法线把法向速度削掉。玩家站在石头正对侧时，法线恰好与前进方向
## 相反，剩下的切向分量≈0，敌人原地顶住；下一帧又算出同一个方向 → 永久卡死，
## 波次清不掉（表现为"怪聚在石头边上不动"）。
##
## 不上导航网格：同屏上百只敌人烘焙不起，而且一旦改变接敌效率，
## 20 轮收敛出来的平衡基线会整体作废。这里只加一层轻量转向：
##   1. 朝玩家方向打一条**短**射线（112px），只探层 4（障碍），不把同伴当墙；
##   2. 命中就沿障碍**纯切线**走，每帧用新法线刷新切线（等于贴着轮廓滑行），
##      前方畅通且过了保持期才恢复直冲；超时脱不了困就换另一侧重试。
##   3. 绕行侧**锁定**：首次按「哪边更靠近玩家」选，正对侧时两侧等价就用
##      实例 id 定死，之后不再重选。
##
## ⚠️ 三条实测踩过的坑，改这里前务必看 avoid_test.gd 的回归：
##   a. 射线不能用"一直打到玩家"的长射线：敌人会在 300px 外就开始绕，
##      而纯切线不产生朝玩家的推进，结果原地上下循环 12 秒；
##   b. 绕行速度必须是**纯切线**。混入 aim 或碰撞法线 n，都会在矩形凸角处
##      指向障碍内部，被 move_and_slide() 整条削掉，直接卡死在角上；
##   c. 绕行侧不能每帧重选：正对侧时敌人 y 稍变判定就翻面，原地横跳 5 秒。
##
## 蓄力 / 定格 / 冲锋 / 弹幕漂移不介入：它们要么速度接近 0，要么方向是
## 特意锁死给玩家读的（预警线），改了会"表里不一"。远程单位的站位
## （后退 / 横向绕行）是配平调过的，只在狂躁后扑上来时才接管。
const AVOID_MASK: int = 4
const AVOID_PROBE: float = 112.0
const AVOID_HOLD: float = 0.22
const AVOID_MAX: float = 1.8
const AVOID_STALL_TRIGGER: float = 0.16
const AVOID_STALL_RATIO: float = 0.35

var _avoid_time: float = 0.0
var _avoid_side: float = 1.0
## 绕行侧一旦选定就锁住，不每帧重选。见 _avoid_obstacles 的说明。
var _avoid_side_locked: bool = false
var _avoid_tangent: Vector2 = Vector2.RIGHT
var _stall_time: float = 0.0
var _prev_pos: Vector2 = Vector2.ZERO

signal died(enemy: Enemy)
## Boss 进入二阶段时发出（v1.12）。参数是二阶段的"形态 id"，
## 让 main 能按关卡播一句对应台词，而不必在这里反向依赖关卡号。
signal phase2_started(p2_style: String)


static func get_active() -> Array[Enemy]:
	return _active


# ---------------- 生命周期 ----------------

func _ready() -> void:
	add_to_group("enemy")
	_active.append(self)
	_player = get_tree().get_first_node_in_group("player") as Node2D
	_arena = get_tree().get_first_node_in_group("arena") as Node2D
	# 停滞检测靠"上一帧位置"比对，先落一个初值，否则出生首帧会被误判成被挡住
	_prev_pos = global_position
	_next_charge = randf_range(1.8, 3.4)
	_next_snowball = randf_range(2.5, 4.0)


func _exit_tree() -> void:
	_active.erase(self)


func setup(type: String, hp_mult: float, dmg_mult: float, spd_mult: float) -> void:
	type_id = type
	var d: Dictionary = TYPES.get(type, TYPES["grunt"])
	max_health = float(d["hp"]) * hp_mult
	health = max_health
	move_speed = float(d["speed"]) * spd_mult
	contact_damage = float(d["dmg"]) * dmg_mult
	xp_value = int(d["xp"])
	behavior = String(d["behavior"])
	knockback_resist = float(d["resist"])
	body_size = float(d.get("size", 22.0))
	armor = clampf(float(d.get("armor", 0.0)), 0.0, 0.6)
	is_elite = bool(d.get("elite", false))
	is_boss = behavior == "boss"
	_proj_tint = d.get("proj_tint", Color(0.82, 0.90, 0.98, 1)) as Color
	_proj_speed = float(d.get("proj_speed", 165.0))
	_barrage = String(d.get("barrage", "cross"))
	_p2_style = String(d.get("p2_style", "rage"))
	_build_visual(d)


func _build_visual(d: Dictionary) -> void:
	var scale_factor := float(d.get("scale", 1.8))
	var tint: Color = d.get("tint", Color(1, 1, 1, 1))
	if d.has("frames"):
		var arr: Array = d["frames"]
		var sf := _load_frames(String(arr[0]), int(arr[1]))
		var anim := AnimatedSprite2D.new()
		anim.sprite_frames = sf
		anim.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		anim.scale = Vector2(scale_factor, scale_factor)
		anim.modulate = tint
		anim.play("default")
		add_child(anim)
		_sprite = anim
	else:
		var tex := _load_texture(String(d.get("texture", "")))
		var spr := Sprite2D.new()
		spr.texture = tex
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		spr.scale = Vector2(scale_factor, scale_factor)
		spr.modulate = tint
		add_child(spr)
		_sprite = spr
	_base_modulate = tint

	# ---- 命中半径：按贴图实际像素 × 缩放换算 ----
	# 取长边的一半再乘 0.62：圆能覆盖身体主体，又不会把尖角碎片算进去。
	var vis := Vector2.ZERO
	if _sprite is AnimatedSprite2D:
		var anim := _sprite as AnimatedSprite2D
		if anim.sprite_frames != null and anim.sprite_frames.get_frame_count("default") > 0:
			vis = anim.sprite_frames.get_frame_texture("default", 0).get_size()
	elif _sprite is Sprite2D:
		var tex2 := (_sprite as Sprite2D).texture
		if tex2 != null:
			vis = tex2.get_size()
	if vis == Vector2.ZERO:
		vis = Vector2(body_size, body_size) * 2.0
	hit_radius = clampf(maxf(vis.x, vis.y) * scale_factor * 0.31, body_size * 0.5, 150.0)

	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	# 玩家 collision_mask=0 不与敌人物理碰撞，这个圆只决定怪物之间的相互推挤；
	# 跟着视觉放大后，大个子敌人不再互相重叠成一团。
	circle.radius = hit_radius * 0.9
	shape.shape = circle
	add_child(shape)

	if is_boss:
		var bar := ProgressBar.new()
		bar.name = "BossBar"
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.value = 1.0
		bar.size = Vector2(240, 14)
		bar.position = Vector2(-120, -120)
		bar.show_percentage = false
		bar.z_index = 20
		add_child(bar)


static func _load_frames(dir: String, count: int) -> SpriteFrames:
	if _frames_cache.has(dir):
		return _frames_cache[dir] as SpriteFrames
	var sf := SpriteFrames.new()
	# Godot 4 的 SpriteFrames 新建时已自带 "default" 动画，重复添加会报错
	if not sf.has_animation("default"):
		sf.add_animation("default")
	sf.set_animation_speed("default", 8.0)
	sf.set_animation_loop("default", true)
	for i in range(count):
		var tex := load("%s/frame_%d.png" % [dir, i]) as Texture2D
		if tex != null:
			sf.add_frame("default", tex)
	_frames_cache[dir] = sf
	return sf


static func _load_texture(path: String) -> Texture2D:
	if path == "":
		return null
	if _tex_cache.has(path):
		return _tex_cache[path] as Texture2D
	var tex := load(path) as Texture2D
	_tex_cache[path] = tex
	return tex


# ---------------- 主循环 ----------------

func _physics_process(delta: float) -> void:
	if is_dead:
		return
	if _flash > 0.0:
		_flash -= delta
	_update_flash()
	if _contact_cd > 0.0:
		_contact_cd -= delta
	if _knock_time > 0.0:
		_knock_time -= delta
		if _knock_time <= 0.0:
			_knockback = Vector2.ZERO
	_update_dot(delta)
	if _slow_time > 0.0:
		_slow_time -= delta
		if _slow_time <= 0.0:
			_slow_amount = 0.0
	# 蓄力抖动只活在 windup / snow_windup 两个状态里，其余状态每帧归零
	if _sprite != null and _state != "windup" and _state != "snow_windup":
		_sprite.position = Vector2.ZERO
	if is_boss:
		_tick_boss(delta)
	elif behavior == "warden":
		_tick_warden(delta)
	elif behavior == "charger":
		_tick_charger(delta)
	elif behavior == "spitter":
		_tick_spitter(delta)
	else:
		_tick_chase(delta)
	_update_telegraph(delta)
	_prev_pos = global_position
	_avoid_obstacles(delta)
	# 避障可能改写 velocity；先存下"这一帧想走多远"，供停滞检测比对
	var want_disp := velocity * delta
	move_and_slide()
	_track_stall(want_disp, delta)
	_stay_in_arena()
	_update_facing()
	if is_boss:
		_update_boss_bar()


## 把敌人钳在可走区域内（v1.0）。
##
## 敌人和玩家一样用 move_and_slide，但区域是不规则多边形、不是物理墙，
## 所以击退、冲锋、Boss 突进都可能把它们推到区域外（表现为站在黑底上）。
## 这里统一收口，任何位移路径最后都会经过它。
func _stay_in_arena() -> void:
	if _arena_ref == null or not is_instance_valid(_arena_ref):
		_arena_ref = get_tree().get_first_node_in_group("arena_shape") as ArenaShape
	if _arena_ref == null or not _arena_ref.is_valid():
		return
	global_position = _arena_ref.clamp_point(global_position, minf(hit_radius * 0.7, 26.0))


# ---------------- 障碍绕行（v1.8）----------------

## 沿 dir 打一条射线，只查层 4（障碍），不把同伴当成墙；长度由调用方给。
## wide=true 补两条斜向短射线，兜住射线擦角 / 敌人嵌进碰撞体的漏检。
func _probe_normal(dir: Vector2, length: float, wide: bool = false) -> Vector2:
	var space := get_world_2d().direct_space_state
	if space == null:
		return Vector2.ZERO
	var ex: Array[RID] = [get_rid()]
	var from := global_position
	var q := PhysicsRayQueryParameters2D.create(
		from, from + dir * length, AVOID_MASK, ex)
	q.hit_from_inside = true
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		return hit.get("normal", Vector2.ZERO) as Vector2
	if wide:
		for ang in [0.5, -0.5]:
			var side := dir.rotated(ang)
			var q2 := PhysicsRayQueryParameters2D.create(
				from, from + side * AVOID_PROBE, AVOID_MASK, ex)
			q2.hit_from_inside = true
			var h2 := space.intersect_ray(q2)
			if not h2.is_empty():
				return h2.get("normal", Vector2.ZERO) as Vector2
	return Vector2.ZERO


## 由碰撞法线求切线（逆时针 90°）。停滞兜底时拿不到法线，用朝玩家方向左转代替。
func _tangent_for(n: Vector2, dir: Vector2) -> Vector2:
	if n != Vector2.ZERO:
		return Vector2(-n.y, n.x).normalized()
	return Vector2(-dir.y, dir.x).normalized()


## 在状态机算出 velocity 之后、move_and_slide() 之前修正前进方向。
## 只改方向、不改速度大小，所以接敌节奏与配平数值完全不受影响。
##
## 三个实测踩过的坑，改这里之前务必看 avoid_test.gd 的回归：
##   1. 判据只能用**短射线**。长射线会让敌人在 300px 外就开始绕，而纯切线
##      不产生朝玩家的推进，实测原地上下循环 12 秒；
##   2. 绕行侧**锁定**，不每帧按"哪边更近玩家"重选。正对侧站位时两侧几乎
##      等价，敌人 y 稍一变化判定就翻面，同样会原地横跳；
##   3. 绕行速度必须走**纯切线**（与法线垂直）。混入 aim 或碰撞法线 n 都会在
##      矩形凸角处指向障碍内部，被 move_and_slide() 整条削掉，直接卡死在角上。
func _avoid_obstacles(delta: float) -> void:
	if _knock_time > 0.0:
		return
	if _state == "windup" or _state == "snow_windup" or _state == "roar" \
			or _state == "charge" or _state == "snow_fire":
		return
	if behavior == "spitter" and not is_enraged:
		return
	var desired := velocity
	var spd := desired.length()
	if spd < 1.0 or spd < _current_speed() * 0.45:
		return
	var to_player := _target_position() - global_position
	var dist := to_player.length()
	var aim := to_player / dist if dist > 1.0 else desired / spd
	# 只探前方一小段：敌人要先直冲到障碍附近才开始绕。
	# 用"一直打到玩家"的长射线会让它在 300px 外就进入绕行，而纯切线不产生
	# 朝玩家的推进，结果永远到不了角上（实测原地上下循环 12 秒）。
	var stalled := _stall_time >= AVOID_STALL_TRIGGER
	var n := _probe_normal(aim, AVOID_PROBE, stalled)

	if n == Vector2.ZERO:
		# 直线畅通：再沿切线保持一小段，免得贴着角立刻转回撞上
		if _avoid_time <= 0.0:
			return
		_avoid_time += delta
		if _avoid_time > AVOID_HOLD:
			_avoid_time = 0.0
			return
		velocity = _avoid_tangent * spd
		return

	# 直线被挡 → 沿障碍轮廓滑行。每帧用新法线刷新切线（法线从左侧面换成
	# 上侧面时，切线自然从"向上"转成"向右"，正好绕过角），side 不再重选。
	var t := _tangent_for(n, aim)
	if _avoid_time <= 0.0:
		if not _avoid_side_locked:
			var score := t.dot(aim)
			if absf(score) < 0.15:
				# 玩家在石头正对侧：两侧几乎等价，用实例 id 定死一侧
				_avoid_side = 1.0 if (get_instance_id() & 1) == 0 else -1.0
			else:
				_avoid_side = 1.0 if score > 0.0 else -1.0
			_avoid_side_locked = true
		_avoid_tangent = t * _avoid_side
		_avoid_time = 0.0001
	else:
		_avoid_time += delta
		# 法线突变导致切线翻向时同步翻 side，保证沿同一侧连续滑行
		if (t * _avoid_side).dot(_avoid_tangent) < 0.0:
			_avoid_side *= -1.0
		_avoid_tangent = t * _avoid_side
		# 这一侧绕不出去（凹角 / 夹缝）：换边重试
		if _avoid_time > AVOID_MAX:
			_avoid_side *= -1.0
			_avoid_tangent = -_avoid_tangent
			_avoid_time = 0.0001
	velocity = _avoid_tangent * spd


## move_and_slide() 之后统计"想走却没走"，作为射线漏检的兜底。
## 必须在 _stay_in_arena() 之前调用：边界钳制造成的位移差不该算成被石头挡住。
func _track_stall(want_disp: Vector2, delta: float) -> void:
	# 60fps 下一帧只走 1~2px，阈值给 2.0 会让停滞检测永远不触发
	if _knock_time > 0.0 or want_disp.length() < 0.5:
		_stall_time = 0.0
		return
	var got := (global_position - _prev_pos).length()
	if got < want_disp.length() * AVOID_STALL_RATIO:
		_stall_time += delta
	else:
		_stall_time = 0.0


func _tick_chase(_delta: float) -> void:
	if _knock_time > 0.0:
		velocity = _knockback
		_clear_contact_telegraph()
		return
	var dir := _target_position() - global_position
	if dir.length_squared() > 1.0:
		velocity = dir.normalized() * _current_speed()
	else:
		velocity = Vector2.ZERO
	_update_contact_telegraph()
	_check_contact()


## 精英 / Boss 的接触伤害预警：玩家进入伤害范围时脚下亮一圈脉冲环。
## 小怪不上这个环——接触伤害低且持续存在，环会闪成一片噪音。
func _update_contact_telegraph() -> void:
	if not (is_elite or is_boss):
		return
	if _player == null or not is_instance_valid(_player):
		return
	var cr := hit_radius * 0.6 + 8.0
	if _contact_cd <= 0.0 and global_position.distance_to(_player.global_position) < cr * 1.15:
		_set_telegraph("contact", Vector2.ZERO)
	else:
		_clear_contact_telegraph()


func _clear_contact_telegraph() -> void:
	if _tg_mode == "contact":
		_set_telegraph("none", Vector2.ZERO)


func _tick_charger(delta: float) -> void:
	if _knock_time > 0.0:
		velocity = _knockback
		return
	_state_time += delta
	match _state:
		"chase":
			var dir := _target_position() - global_position
			if dir.length_squared() > 1.0:
				velocity = dir.normalized() * _current_speed()
			_next_charge -= delta
			if _next_charge <= 0.0 and dir.length() < 420.0:
				_state = "windup"
				_state_time = 0.0
				# 起手即锁定方向并画警示线：玩家能横向跑掉，这才叫"前戏"
				_charge_dir = dir.normalized() if dir.length() > 0.01 else Vector2.RIGHT
				_set_telegraph("charge", _charge_dir)
		"windup":
			velocity = velocity.move_toward(Vector2.ZERO, 600.0 * delta)
			# 起手抖动：身体微颤 = "它要动了"
			if _sprite != null:
				_sprite.position = Vector2(randf_range(-2.5, 2.5), randf_range(-2.5, 2.5))
			if _state_time >= 0.42:
				_state = "charge"
				_state_time = 0.0
				_set_telegraph("none", Vector2.ZERO)
		"charge":
			velocity = _charge_dir * _current_speed() * 3.4
			if _state_time >= 0.32:
				_state = "chase"
				_state_time = 0.0
				_next_charge = randf_range(2.4, 4.0)
	_check_contact()


## 搜捕队长 = 冲锋型精英 + 残血召唤。
## 与 Boss 的区别：血量只有 Boss 的三分之一，但速度接近两倍，
## 因此威胁来自"被它冲到"而不是"打不死它"——逼玩家练闪避时机。
func _tick_warden(delta: float) -> void:
	_tick_charger(delta)
	_check_summon()


func _tick_boss(delta: float) -> void:
	if _knock_time > 0.0:
		velocity = _knockback
		return
	# 二阶段触发：血量首次压到一半以下 → 进入「狂怒」（一次性）
	if phase < 2 and health <= max_health * 0.5:
		_enter_phase2()
	_state_time += delta
	match _state:
		"roar":
			# 定格咆哮：明确的"它急了"信号，也是收尾阶段一次短暂的喘息
			velocity = Vector2.ZERO
			if _state_time >= 1.1:
				_state = "chase"
				_state_time = 0.0
				_next_charge = randf_range(1.6, 2.6)
		"chase":
			var dir := _target_position() - global_position
			if dir.length_squared() > 1.0:
				velocity = dir.normalized() * _current_speed()
			# 「天条宣判」阶段不再冲锋（v1.12）：它站定宣判，把"追你"换成"盖住你"。
			# 冲锋计时直接不推进而不是置一个很大的数——后者在阶段回退/复用时
			# 会留下一个"永远不冲锋"的残留值，排查起来看不出因果。
			var no_charge := _p2_style == "decree" and phase >= 2
			if not no_charge:
				_next_charge -= delta
			_next_snowball -= delta
			if _next_snowball <= 0.0:
				# 弹幕起手：玩家在射程内才放，免得朝空气输出
				if dir.length() < 640.0:
					_state = "snow_windup"
					_state_time = 0.0
					_snow_angle = dir.angle() if dir.length() > 0.01 else randf() * TAU
					_set_telegraph("snow", Vector2(cos(_snow_angle), sin(_snow_angle)))
				else:
					_next_snowball = 1.0
			elif _next_charge <= 0.0 and not no_charge:
				_state = "windup"
				_state_time = 0.0
				_charge_dir = dir.normalized() if dir.length() > 0.01 else Vector2.RIGHT
				_set_telegraph("charge", _charge_dir)
		"windup":
			velocity = velocity.move_toward(Vector2.ZERO, 900.0 * delta)
			if _sprite != null:
				_sprite.position = Vector2(randf_range(-3.0, 3.0), randf_range(-3.0, 3.0))
			# 二阶段蓄势更短（0.7 → 0.62），压迫更紧
			if _state_time >= (0.62 if phase >= 2 else 0.7):
				_state = "charge"
				_state_time = 0.0
				_set_telegraph("none", Vector2.ZERO)
				_charge_dir = (_target_position() - global_position).normalized()
		"charge":
			velocity = _charge_dir * _current_speed() * (4.4 if phase >= 2 else 4.2)
			if _state_time >= 0.6:
				_state = "chase"
				_state_time = 0.0
				# 二阶段冲锋更频繁（3.0–4.6 → 2.7–4.2）
				_next_charge = randf_range(2.7, 4.2) if phase >= 2 else randf_range(3.0, 4.6)
				if phase >= 2:
					_slam_shockwave()
		"snow_windup":
			# 扎地蓄势：四条射线缓慢摆动，预告"弹幕会转"
			velocity = velocity.move_toward(Vector2.ZERO, 500.0 * delta)
			if _sprite != null:
				_sprite.position = Vector2(randf_range(-2.0, 2.0), randf_range(-2.0, 2.0))
			var sway := _snow_angle + sin(_state_time * 3.0) * 0.25
			_tg_dir = Vector2(cos(sway), sin(sway))
			# 直线弹幕的起手给得更长（1.0 / 0.85 秒）：它是一堵墙而不是一圈雨，
			# 玩家必须在起手阶段就决定"从哪边穿过去"，读不出来就只能硬吃。
			var windup_time := (0.85 if phase >= 2 else 1.0) if _barrage == "beam" else (0.7 if phase >= 2 else 0.85)
			if _state_time >= windup_time:
				_state = "snow_fire"
				_state_time = 0.0
				_snow_angle = sway  # 起手最后一刻的摆动角度就是真实发射角，保持表里一致
				_snow_volley = 0
				_volley_timer = 0.0
				_set_telegraph("none", Vector2.ZERO)
		"snow_fire":
			# 射击时缓慢向玩家漂移（0.25 倍速）：保持压迫，主体仍是个躲弹窗口
			var drift := (_target_position() - global_position).normalized() * _current_speed() * 0.25
			velocity = velocity.move_toward(drift, 300.0 * delta)
			_volley_timer -= delta
			if _volley_timer <= 0.0:
				_fire_snow_barrage()
				_snow_volley += 1
				# 二阶段弹幕更密：0.30 → 0.24 一轮，6 轮 → 9 轮
				_volley_timer = 0.24 if phase >= 2 else 0.30
				if _snow_volley >= _volley_max():
					_state = "chase"
					_state_time = 0.0
					_next_charge = randf_range(1.4, 2.6)
					_next_snowball = randf_range(3.8, 5.2) if phase >= 2 else randf_range(4.5, 6.5)
	_check_contact()


## Boss 二阶段统一入口（v1.12 起按 p2_style 分化）。
##
## 三种形态共享的三条红线：
##   1. **不动 HP、不动接触伤害**——平衡是 20 轮模拟收敛出来的，
##      阶段化只换"攻击的形状"，不换"每口更疼"。
##   2. 一律用 1.1 秒定格咆哮做预告与喘息，两边的收益互相抵消。
##   3. 不新增状态机状态：只在既有 chase/windup/charge/snow_* 里换"发射什么"。
##
## 形态差异（全部只改"形状"，攻击总量近似）：
##   rage     狂怒 —— 冲锋更密（3.0–4.6 → 2.7–4.2s）+ 弹幕 6→9 轮。加速型。
##   decree   天条宣判 —— 取消冲锋，四线旋转弹幕换成瞄准型五道扇形（4 轮）。换解法型。
##   open_eye 睁眼     —— 正面两道 + 背后一道瞳光（7→6 轮）。封死角型。
func _enter_phase2() -> void:
	if phase >= 2 or is_dead:
		return
	phase = 2
	_state = "roar"
	_state_time = 0.0
	# 持续染色必须写 _base_modulate：_update_flash 会在非闪白帧把 modulate 重置回它。
	# 三个 Boss 各用自己的色系做阶段转换：冰蓝不进天阙、紫黑不进雪原。
	_base_modulate = _p2_tint()
	if _sprite != null:
		_sprite.modulate = _base_modulate
	# 演出：屏震 + 雪尘冲击波（都不碰数值）
	if _arena != null and is_instance_valid(_arena) and _arena.has_method("add_shake"):
		_arena.add_shake(0.6, 22.0)
	_slam_shockwave()
	Sfx.play_burst()
	var phase_pool := get_tree().get_first_node_in_group("effect_pool")
	if phase_pool != null and phase_pool.has_method("spawn_fx"):
		match _p2_style:
			"decree":
				phase_pool.spawn_fx("smite", global_position, 1.0)
			"open_eye":
				phase_pool.spawn_fx("eclipse", global_position, 1.0)
			"rage":
				phase_pool.spawn_fx("nova", global_position, 1.1)
			_:
				phase_pool.spawn_fx("burst", global_position, 0.8)
	# 通知外面（main 拿它播台词）。发信号放在演出之后：
	# 台词浮层不该挡住"它变色了"这一眼最关键的反馈。
	phase2_started.emit(_p2_style)


## 二阶段的角色染色。红=狂怒、金=宣判、紫白=睁眼。
func _p2_tint() -> Color:
	match _p2_style:
		"decree":
			return Color(1.0, 0.82, 0.42, 1.0)
		"open_eye":
			return Color(0.86, 0.62, 1.0, 1.0)
		_:
			return Color(1.0, 0.30, 0.26, 1.0)


## 二阶段的名字：HUD 血条与 content_test 共用同一份，
## 避免"文档与界面各写一次、慢慢调歪"这种老问题：两处都读本函数。
func phase2_name() -> String:
	match _p2_style:
		"decree":
			return "天条宣判"
		"open_eye":
			return "睁眼"
		_:
			return "狂怒"


## 冲锋落地砸出一圈雪尘（纯视觉）。冲锋的接触伤害已由 _check_contact 结算，
## 这里不重复造伤，只补"砸地"反馈——二阶段每次冲锋落地都砸，强化节奏。
func _slam_shockwave() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var pool := tree.get_first_node_in_group("effect_pool")
	if pool != null and pool.has_method("spawn_burst"):
		pool.spawn_burst(global_position, Color(0.85, 0.93, 1.0, 0.85), 16, 240.0, 0.42)


## 一轮弹幕打几发。cross 是"扇形密铺"，beam 是"直线推进"，
## 两者的密度手感完全不同，所以上限分开给：直线每多发一道都是多一条命要躲，
## 不能按径向弹幕的数量级去堆。
func _volley_max() -> int:
	if _barrage == "beam":
		# 直线：一阶段 4 道（每道一串），二阶段一分为二——
		# open_eye 多出背后那道之后把总轮数 7→6，保持每轮 3 条光柱的总量不变
		if phase < 2:
			return 4
		return 6 if _p2_style == "open_eye" else 7
	# 天条宣判：每轮 5 发**瞄准型**戟光。瞄准弹的命中率远高于径向弹，
	# 所以轮数从径向的 9 压到 4（20 发／波），总量与 36 发径向大致对冲。
	if _p2_style == "decree" and phase >= 2:
		return 4
	return 9 if phase >= 2 else 6


## 雪球弹幕：四条线，每轮整体旋转一个角度。
## 参考元气骑士雪怪——压迫感来自"必须一直动"的密度，而不是单发伤害：
## 单发只取接触伤害的 0.55，"吃一发不疼、吃一排才亏"。
## 一轮 4 发 × 6 轮（二阶段 9 轮），射击期间 Boss 只以 0.25 倍速漂移，
## 对玩家是"输出窗口"，对 Boss 是"封锁走位"。
func _fire_snow_barrage() -> void:
	if _barrage == "beam":
		# 黑衣人的瞳光：发射瞬间开一个虚空球，让"眼睛"有实体落点
		var vpool := get_tree().get_first_node_in_group("effect_pool")
		if vpool != null and vpool.has_method("spawn_fx"):
			vpool.spawn_fx("void", global_position, 0.9)
		_fire_beam_volley()
		return
	# 「天条宣判」把四线旋转换成瞄准型扇形（v1.12）。
	# 放在旋转弹幕之前判：这是二阶段的**形态替换**，不是叠加。
	if _p2_style == "decree" and phase >= 2:
		_fire_decree_fan()
		return
	var host: Node2D = _arena
	if host == null or not is_instance_valid(host):
		host = get_parent() as Node2D
	if host == null:
		return
	var rot_step := 0.46 if phase >= 2 else 0.34
	var base := _snow_angle + rot_step * float(_snow_volley)
	for i in range(4):
		var ang := base + PI * 0.5 * float(i)
		var d := Vector2(cos(ang), sin(ang))
		var s := Snowball.new()
		s.setup(_player, contact_damage * 0.55, d)
		s.tint = _proj_tint
		s.speed = _proj_speed
		s.queue_redraw()
		# 与吐信弹同组：balance_sim 的躲弹逻辑与未来的弹幕预警都靠它枚举
		s.add_to_group("enemy_projectile")
		host.add_child(s)
		s.global_position = global_position + d * 46.0
	Sfx.play_hit()


## 「天条宣判」：五道金色戟光呈扇形压向**起手时锁定的那一侧**。
##
## 为什么它不是"旋转弹幕加强版"：
##   四线旋转是绕着你转 —— 解法是沿切线跑，永远有安全弧；
##   扇形齐射是盖住你站的那一片 —— 解法是横移离开扇面。
## 同一个"绕圈"肌肉记忆在这里失效，这是天道盟大长老二阶段存在的唯一理由。
##
## 参数：±0.30 rad（≈±17°），400 像素外扇面宽约 240 像素。
## 玩家宽 36、移速 205，0.85 秒起手足够横移 170 像素——
## 也就是说"看懂了就能躲"，没看懂会被扇形整片扫中。
func _fire_decree_fan() -> void:
	var host: Node2D = _arena
	if host == null or not is_instance_valid(host):
		host = get_parent() as Node2D
	if host == null:
		return
	var base := _snow_angle
	for i in range(5):
		var off := (float(i) - 2.0) * 0.15
		var d := Vector2(cos(base + off), sin(base + off))
		var s := Snowball.new()
		s.setup(_player, contact_damage * 0.55, d)
		s.tint = _proj_tint
		s.speed = _proj_speed
		# 205 速 × 4.5 秒 = 922 像素，够覆盖天道盟大长老的交战距离
		s.queue_redraw()
		s.add_to_group("enemy_projectile")
		host.add_child(s)
		s.global_position = global_position + d * 46.0
	Sfx.play_hit()


## 「瞳光」：沿一条直线连发一串弹体，形成一道缓慢推进的"光柱"。
##
## 与径向弹幕的区别（这是它存在的全部理由）：
##   径向弹幕绕着你转 → 解法是**沿切线一直跑**；
##   直线弹幕横在你面前 → 解法是**垂直让开那条线**（二阶段三条线，站到缝里）。
## 同一个走位肌肉记忆在终局战会失效，逼玩家重新读攻击。
##
## 参数刻意保守：弹速 150（雪球 165 / 金弹 205）、单发伤害 0.45 倍接触伤害。
##
## ⚠️ 生成位置是"沿弹道向后排"而不是"向前排"：
##   向前排（46 + 74k）会让第 4 颗直接生成在 342 像素外的**玩家身上**——
##   那等于一发无法闪避的瞬间伤害。向后排（46 - 74k）时整串都压在 Boss 的体积里，
##   一颗一颗从枪口"吐"出来，最远的那颗离 Boss 中心也只有 46 像素，
##   玩家想被瞬秒就得先贴到 Boss 身上（那是另一回事：贴脸本来就要挨接触伤害）。
func _fire_beam_volley() -> void:
	var host: Node2D = _arena
	if host == null or not is_instance_valid(host):
		host = get_parent() as Node2D
	if host == null:
		return
	for d in _beam_dirs(_snow_angle):
		for k in range(5):
			var s := Snowball.new()
			s.setup(_player, contact_damage * 0.45, d)
			s.tint = _proj_tint
			s.speed = _proj_speed
			# 光柱要能穿过整个交战距离：默认 4.5 秒 × 150 = 675 像素，
			# 扣掉队尾藏在 Boss 体内的 250 像素后只剩 425，
			# 玩家一站远这道攻击就完全够不着（等于 Boss 白送一个输出窗口）。
			s.life = 7.0
			s.queue_redraw()
			s.add_to_group("enemy_projectile")
			host.add_child(s)
			# 整串沿弹道向后排，队首在最前（46）、队尾藏在 Boss 体内（-250）
			s.global_position = global_position + d * (46.0 - 74.0 * float(k))
	Sfx.play_hit()


## 瞳光的「车道」方向。**起手预警与真实发射共用这一份**（v1.12 抽出）。
##
## 以前两处各算一遍 spread/lanes，改一处忘另一处就会出现
## "预警画三条、实际打两条"——玩家不可能看出来逻辑错了，
## 只会觉得这一招不公平。抽成一个函数之后，物理上不可能再不同步。
##
##   一阶段：单条，正对起手方向（最好读）。
##   open_eye（黑衣人二阶段）：正面两道（±0.16）+ **背后一道**。
##     正面解法原样保留：两道光在 400 像素外相距 128 像素，
##     玩家宽 36，"站进缝里"是可操作的。
##     被取消的是"绕到它背后躲"——那正是这一阶段想说的话。
##   rage（其余形态的二阶段）：三道（±0.26），把"贴着边走"也堵上。
func _beam_dirs(base: float) -> Array[Vector2]:
	var ang := base
	var out: Array[Vector2] = []
	if phase < 2:
		out.append(Vector2(cos(ang), sin(ang)))
		return out
	var offsets: Array[float] = []
	if _p2_style == "open_eye":
		offsets = [-0.16, 0.16, PI]
	else:
		offsets = [-0.26, 0.0, 0.26]
	for off in offsets:
		out.append(Vector2(cos(ang + off), sin(ang + off)))
	return out


## 召唤援军：只有搜捕队长用（Boss 已按反馈去掉召唤，改打弹幕）。
func _check_summon() -> void:
	var ratio := health / max_health
	var need := 0
	if ratio < 0.65:
		need = 1
	if ratio < 0.35:
		need = 2
	if need > _summon_flags:
		_summon_flags = need
		if _arena != null and _arena.has_method("spawn_minions"):
			# 援军类型按召唤者配：搜捕队长召煞卒，执法校尉召执法卫（TYPES.summon）。
			# 第三个参数可缺省——老调用点只传两个参数也能正常工作。
			var summon_type := String(TYPES.get(type_id, {}).get("summon", "grunt"))
			_arena.spawn_minions(global_position, 4 if need == 1 else 6, summon_type)


func _current_speed() -> float:
	return move_speed * (1.0 - _slow_amount)


## 远程单位：维持中距离并周期性吐射弹。
## 站位逻辑刻意与"羁绊共鸣带"冲突——玩家想躲弹就得拉开，拉开又会掉羁绊。
func _tick_spitter(delta: float) -> void:
	# 狂躁后放弃站位、直接扑上来。
	# 这是波次制的必要兜底：站位逻辑会让远程单位在玩家靠近时后退，
	# 而玩家（或 bot）一旦选择逃跑，双方速度接近时距离只会越拉越大，
	# 场上永远剩这一只 → 波次永远不推进。实测出现过单只吐信妖拖住 90 秒。
	if is_enraged:
		_set_telegraph("none", Vector2.ZERO)
		_tick_chase(delta)
		return
	if _knock_time > 0.0:
		velocity = _knockback
		return
	var tp := _target_position()
	var d := global_position.distance_to(tp)
	var dir := (tp - global_position).normalized()
	# 站位区间 180–280（初版为 240–360）。
	# 原区间超出了绝大多数武器的射程（回旋棍/光环半径仅 66–100），
	# 导致远程单位"打不到人也死不掉"，balance_sim 实测在 150 秒后堆满同屏上限、
	# 击杀率从 1.67 掉到 0.23。收进 280 以内后，近战型构筑也能处理它们。
	if d < 1.0:
		velocity = Vector2.ZERO
	elif d < 180.0:
		velocity = -dir * _current_speed()
	elif d > 280.0:
		velocity = dir * _current_speed()
	else:
		# 中距离横向绕行，避免站着不动变成活靶
		velocity = Vector2(-dir.y, dir.x) * _current_speed() * 0.6
	_fire_cd -= delta
	if _fire_cd <= 0.0 and d < 520.0 and d > 1.0:
		_fire_cd = randf_range(1.5, 2.3)
		_fire_spit(dir)
		_set_telegraph("none", Vector2.ZERO)
	elif _fire_cd > 0.0 and _fire_cd <= 0.45 and d < 520.0:
		# 吐信前 0.45 秒给出瞄准线：远程攻击唯一的前戏
		_set_telegraph("aim", dir)
	else:
		_set_telegraph("none", Vector2.ZERO)
	_check_contact()


func _fire_spit(dir: Vector2) -> void:
	var host: Node2D = _arena
	if host == null or not is_instance_valid(host):
		host = get_parent() as Node2D
	if host == null:
		return
	var s := Spit.new()
	# 弹体伤害取接触伤害的 0.8：远程可以隔空消耗，但正面硬吃仍亏
	s.setup(_player, contact_damage * 0.8, dir)
	# 归入独立分组：自动测试与未来的"弹幕预警"UI 都靠它枚举在飞弹体，
	# 不必遍历整棵场景树去按类型筛选。
	s.add_to_group("enemy_projectile")
	host.add_child(s)
	s.global_position = global_position + dir * 20.0
	Sfx.play_hit()


func _target_position() -> Vector2:
	if _player != null and is_instance_valid(_player):
		return _player.global_position
	return global_position


func _check_contact() -> void:
	if _contact_cd > 0.0:
		return
	if _player == null or not is_instance_valid(_player):
		return
	# 接触半径跟着命中半径走：煞傀这类大个子不再"摸得到人却撞不到人"
	var rad := hit_radius * 0.6 + 8.0
	if global_position.distance_squared_to(_player.global_position) < rad * rad:
		if _player.has_method("take_damage"):
			_player.take_damage(contact_damage, global_position)
		_contact_cd = 0.75


func _update_dot(delta: float) -> void:
	if _dot_time <= 0.0 or _dot_dps <= 0.0:
		return
	_dot_time -= delta
	_dot_tick -= delta
	if _dot_tick <= 0.0:
		_dot_tick = 0.25
		var dmg := _dot_dps * 0.25
		health -= dmg
		RunStats.add_dot(dmg)
		if _player != null and _player.has_method("report_damage"):
			_player.report_damage(global_position, dmg, false, true)
		if health <= 0.0:
			_die()


# ---------------- 受击 ----------------

func apply_damage(amount: float, knockback: float, from_pos: Vector2, is_crit: bool) -> void:
	if is_dead:
		return
	# 防御：按比例减免，但保底 20% 原始伤害一定生效。
	# 不设保底的话，玩家在没堆到穿透／暴击之前会被高防单位完全卡住，
	# 那不是"有挑战"，是"没有解法"。
	# 持续伤害（_update_dot）不走这里、无视防御 —— 这是撕裂流的存在价值。
	var final_amount := maxf(amount * (1.0 - armor), amount * 0.20)
	health -= final_amount
	# 演武录（v0.9）：统计发生在扣血之后、判死之前——
	# 这一击"打出去多少"就是 final_amount（已过护甲），
	# 溢出的那部分（超过剩余血量）也算进输出，跟玩家的体感一致。
	RunStats.add_damage(final_amount, is_crit)
	_flash = 0.12
	# pixelfx：命中小火花 / 暴击金色爆闪。位置略偏向攻击来源，
	# 让火花出现在"被打到的那一侧"而不是怪的正中心。
	var fx_pool := get_tree().get_first_node_in_group("effect_pool")
	if fx_pool != null and fx_pool.has_method("spawn_fx"):
		var toward := from_pos - global_position
		var fx_at := global_position
		if toward.length_squared() > 1.0:
			fx_at += toward.normalized() * hit_radius * 0.45
		fx_pool.spawn_fx("crit" if is_crit else "hit", fx_at)
	if _player != null and _player.has_method("report_damage"):
		_player.report_damage(global_position, final_amount, is_crit, false)
	if knockback > 0.0:
		var resist := clampf(1.0 - knockback_resist, 0.0, 1.0)
		var dir := global_position - from_pos
		if dir.length_squared() < 0.01:
			dir = Vector2.RIGHT
		_knockback = dir.normalized() * knockback * resist
		_knock_time = 0.16
	if health <= 0.0:
		_die()


## 狂躁：波次制的死锁兜底。
##
## 波次只有在"场上清空"时才推进。如果最后剩下的目标是慢速、高护甲的精英
## （煞傀移速 36、护甲 35%），而玩家只会拉开距离跑，就可能出现双方都碰不到
## 对方的僵持——实测平衡模拟里 bot 曾在第 6 波卡满 1200 秒。
## 人类玩家会主动贴上去打，但这不该是"必须知道的隐藏知识"：
## 清场超过阈值后剩下的残兵主动加速、护甲减半并染成红色，
## 既打破僵持，也给了玩家一个明确的"该收尾了"的信号。
func apply_enrage() -> void:
	if is_enraged or is_dead:
		return
	is_enraged = true
	move_speed *= 1.6
	armor *= 0.5
	# 同理要写 _base_modulate，否则下一帧就被 _update_flash 重置掉
	_base_modulate = Color(1.0, 0.55, 0.5, 1.0)
	if _sprite != null:
		_sprite.modulate = _base_modulate


func apply_slow(amount: float, duration: float) -> void:
	# 只在"从无到有"时播一次：筋斗云会每帧重复施加，每次都播会把
	# 48 个池槽瞬间打满，命中火花反而被挤掉。
	var fresh := _slow_time <= 0.0
	_slow_amount = maxf(_slow_amount, amount)
	_slow_time = maxf(_slow_time, duration)
	if fresh:
		var pool := get_tree().get_first_node_in_group("effect_pool")
		if pool != null and pool.has_method("spawn_fx"):
			pool.spawn_fx("slow", global_position)


func apply_dot(dps: float, duration: float) -> void:
	var fresh := _dot_time <= 0.0
	_dot_dps = maxf(_dot_dps, dps)
	_dot_time = maxf(_dot_time, duration)
	_dot_tick = 0.0
	if fresh:
		var pool := get_tree().get_first_node_in_group("effect_pool")
		if pool != null and pool.has_method("spawn_fx"):
			pool.spawn_fx("dot", global_position)


# ---------------- 死亡 ----------------

func _die() -> void:
	if is_dead:
		return
	is_dead = true
	died.emit(self)
	# 演武录：击杀分类在这里记，因为只有敌人自己知道它是什么兵种
	RunStats.add_kill(type_id)
	var pos := global_position
	if _player != null and _player.has_method("on_enemy_killed"):
		_player.on_enemy_killed(pos, xp_value)
	_spawn_xp(pos)
	_spawn_death_fx(pos)
	queue_free()


func _spawn_xp(pos: Vector2) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var n := 1
	if is_boss:
		n = 14
	elif max_health > 300.0:
		n = 3
	for _i in range(n):
		var gem := XP_SCENE.instantiate()
		gem.global_position = pos + Vector2(randf_range(-16, 16), randf_range(-16, 16))
		gem.set("xp_amount", maxi(1, xp_value))
		parent.add_child(gem)


func _spawn_death_fx(pos: Vector2) -> void:
	var pool := get_tree().get_first_node_in_group("effect_pool")
	if pool == null:
		return
	var count := 14 if is_boss else 6
	pool.spawn_burst(
		pos,
		Color(randf_range(0.7, 1.0), randf_range(0.2, 0.5), randf_range(0.1, 0.3), 0.95),
		count,
		170.0 if is_boss else 130.0,
		0.35
	)
	# 彩色方块火花保留（便宜、量大），叠一层像素烟雾给死亡一个"散掉"的落点
	if pool.has_method("spawn_fx"):
		pool.spawn_fx("death", pos, 1.35 if is_boss else 1.0)


func _update_flash() -> void:
	if _sprite == null:
		return
	if _flash > 0.0:
		_sprite.modulate = Color(3.5, 3.5, 3.5, 1) if fmod(_flash, 0.07) > 0.035 else Color(1, 0.35, 0.35, 1)
	else:
		_sprite.modulate = _base_modulate


func _update_facing() -> void:
	if _sprite == null:
		return
	if velocity.x < -8.0:
		if "flip_h" in _sprite:
			_sprite.flip_h = true
	elif velocity.x > 8.0:
		if "flip_h" in _sprite:
			_sprite.flip_h = false


func _update_boss_bar() -> void:
	var bar := get_node_or_null("BossBar") as ProgressBar
	if bar != null:
		bar.value = clampf(health / max_health, 0.0, 1.0)


# ---------------- 攻击预警绘制 ----------------

func _set_telegraph(mode: String, dir: Vector2) -> void:
	# 模式与方向都没变就不重设：aim 线每帧刷新方向，但只在真正变化时重置计时
	if _tg_mode == mode:
		if mode == "none" or dir.distance_to(_tg_dir) < 1.0:
			return
	_tg_mode = mode
	_tg_dir = dir
	_tg_time = 0.0
	queue_redraw()


func _update_telegraph(delta: float) -> void:
	if _tg_mode == "none":
		return
	_tg_time += delta
	queue_redraw()


func _draw() -> void:
	match _tg_mode:
		"charge":
			# 蓄力冲锋：红色警示线 + 箭头，起手时方向即锁定
			var pulse := 0.45 + 0.35 * sin(_tg_time * 26.0)
			var end := _tg_dir * 300.0
			draw_line(Vector2.ZERO, end, Color(1.0, 0.25, 0.2, pulse), 6.0)
			draw_line(Vector2.ZERO, end, Color(1.0, 0.75, 0.7, pulse * 0.9), 2.0)
			var head := _tg_dir.angle()
			var stem := end - _tg_dir * 22.0
			var wing_a := stem + Vector2(cos(head + 2.6), sin(head + 2.6)) * 20.0
			var wing_b := stem + Vector2(cos(head - 2.6), sin(head - 2.6)) * 20.0
			draw_colored_polygon(
				PackedVector2Array([end, wing_a, wing_b]),
				Color(1.0, 0.3, 0.25, pulse * 0.85)
			)
		"snow":
			# 弹幕预警：颜色跟随弹体（雪白 / 金色 / 瞳光蓝）
			var pulse := 0.35 + 0.30 * sin(_tg_time * 20.0)
			var base_ang := _tg_dir.angle()
			if _barrage == "beam":
				# 直线瞳光：把真实弹道整条画出来（长度覆盖整个屏幕），
				# 二阶段同时显示多条，玩家能直接看出"从哪两颗之间挤过去"。
				# 方向表来自 _beam_dirs()，与发射共用，永远不会画出不存在的车道。
				# v1.13 加宽：弹体命中半径 15（直径 30px），旧预警只有 10px 线宽、
				# 峰值透明度 0.36——玩家看到的危险带比真实弹道窄一半还多，
				# 四关暗底紫调下尤其读不出来。现在三层递进：34px 软带 ≈ 真实危险区
				# + 余量，12px 中层保色相，2px 白芯锁中心线。
				for d in _beam_dirs(base_ang):
					draw_line(Vector2.ZERO, d * 900.0, Color(_proj_tint.r, _proj_tint.g, _proj_tint.b, pulse * 0.34), 34.0)
					draw_line(Vector2.ZERO, d * 900.0, Color(_proj_tint.r, _proj_tint.g, _proj_tint.b, pulse * 0.60), 12.0)
					draw_line(Vector2.ZERO, d * 900.0, Color(1.0, 1.0, 1.0, pulse * 0.85), 2.0)
			elif _p2_style == "decree" and phase >= 2:
				# 天条宣判：五道扇形。画整片扇区而不是五条细线——
				# 玩家要判断的是"我要不要横移离开这片"，不是"我在哪条线上"。
				draw_arc(Vector2.ZERO, 420.0, base_ang - 0.30, base_ang + 0.30, 24,
					Color(_proj_tint.r, _proj_tint.g, _proj_tint.b, pulse * 0.45), 8.0)
				for i in range(5):
					var a := base_ang + (float(i) - 2.0) * 0.15
					draw_line(Vector2.ZERO, Vector2(cos(a), sin(a)) * 460.0,
						Color(_proj_tint.r, _proj_tint.g, _proj_tint.b, pulse * 0.8), 4.0)
			else:
				# 四线旋转弹幕
				for i in range(4):
					var ang := base_ang + PI * 0.5 * float(i)
					var d := Vector2(cos(ang), sin(ang))
					draw_line(Vector2.ZERO, d * 460.0, Color(_proj_tint.r, _proj_tint.g, _proj_tint.b, pulse * 0.8), 4.0)
		"aim":
			# 吐信瞄准线
			var pulse := 0.40 + 0.30 * sin(_tg_time * 30.0)
			draw_line(Vector2.ZERO, _tg_dir * 240.0, Color(1.0, 0.6, 0.9, pulse), 3.0)
		"contact":
			# 精英接触伤害预警环
			var pulse := 0.35 + 0.30 * sin(_tg_time * 22.0)
			draw_arc(Vector2.ZERO, hit_radius * 0.6 + 14.0, 0.0, TAU, 24, Color(1.0, 0.45, 0.35, pulse), 3.0)


# ================= 远程弹体 =================
##
## 挂在竞技场（而不是敌人）下，否则会跟着发射者一起移动。
class Spit extends Node2D:
	const SPEED: float = 265.0
	const LIFE: float = 3.2
	const HIT_RADIUS: float = 17.0

	var dmg: float = 0.0
	var dir: Vector2 = Vector2.RIGHT
	var life: float = LIFE
	var _target: Node2D = null

	func setup(target: Node2D, d: float, direction: Vector2) -> void:
		_target = target
		dmg = d
		dir = direction.normalized()
		rotation = dir.angle()
		queue_redraw()

	func _draw() -> void:
		draw_circle(Vector2.ZERO, 7.0, Color(0.95, 0.35, 0.85, 0.90))
		draw_circle(Vector2.ZERO, 3.2, Color(1.0, 0.88, 0.98, 1.0))

	func _process(delta: float) -> void:
		life -= delta
		if life <= 0.0:
			queue_free()
			return
		global_position += dir * SPEED * delta
		if _target == null or not is_instance_valid(_target):
			queue_free()
			return
		if bool(_target.get("is_dead")):
			queue_free()
			return
		if global_position.distance_squared_to(_target.global_position) <= HIT_RADIUS * HIT_RADIUS:
			if _target.has_method("take_damage"):
				_target.take_damage(dmg, global_position)
			queue_free()


# ================= 黑风煞主雪球 =================
##
## 与 Spit 同组（enemy_projectile），供 balance_sim 的躲弹逻辑枚举。
## 区别：更慢、更大、更"白"——四线旋转弹幕的压迫感来自数量与持续，
## 单发伤害刻意压低（Boss 接触伤害的 0.55）。
class Snowball extends Node2D:
	const SPEED: float = 165.0
	const LIFE: float = 4.5
	const HIT_RADIUS: float = 15.0

	var dmg: float = 0.0
	var dir: Vector2 = Vector2.RIGHT
	var life: float = LIFE
	var _target: Node2D = null
	## 外观色与弹速由发射者注入（黑风煞主=雪白慢速，天道盟大长老=金色快速）
	var tint: Color = Color(0.82, 0.90, 0.98, 1)
	var speed: float = SPEED

	func setup(target: Node2D, d: float, direction: Vector2) -> void:
		_target = target
		dmg = d
		dir = direction.normalized()
		rotation = dir.angle()
		queue_redraw()

	func _draw() -> void:
		draw_circle(Vector2.ZERO, 8.5, Color(tint.r, tint.g, tint.b, 0.95))
		draw_circle(Vector2.ZERO, 5.0, Color(1.0, 1.0, 1.0, 1.0))
		# 局部 -X 即飞行反方向：节点已按 dir 旋转，尾迹永远拖在身后
		draw_line(Vector2.ZERO, Vector2(-16.0, 0.0), Color(tint.r, tint.g, tint.b, 0.35), 3.0)

	func _process(delta: float) -> void:
		life -= delta
		if life <= 0.0:
			queue_free()
			return
		global_position += dir * speed * delta
		if _target == null or not is_instance_valid(_target):
			queue_free()
			return
		if bool(_target.get("is_dead")):
			queue_free()
			return
		if global_position.distance_squared_to(_target.global_position) <= HIT_RADIUS * HIT_RADIUS:
			if _target.has_method("take_damage"):
				_target.take_damage(dmg, global_position)
			queue_free()
