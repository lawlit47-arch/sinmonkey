## 哥哥（悟空）：玩家操控角色
##
## 职责：移动与闪避、经验升级、属性结算、煞意、解放阴丹、武器宿主。
## 所有数值都走 stat() 读取，升级 / 局外成长 / 套装效果统一在 recalc_stats() 里重算，
## 这样任何时候改动 owned 都不会出现数值漂移。
##
## ── 核心机制：煞意（2026-10-17 重构）──
## 原机制是「双子共鸣」：弟绕着兄转，维持距离就能充能。玩法改成单人之后
## 这套机制没有载体了，于是换成「煞意」：
##   回风煞刃里封着弟弟的意志 —— 打中人才醒，停手就沉下去。
## 设计上的好处：
##   1. 把"输出"和"大招充能"绑在一起，玩家每一下攻击都在推进大招，
##      不再像原共鸣那样"只要走位对就自动满槽"（实测带内时间 90%+，毫无张力）。
##   2. 停手掉、挨打不掉，逼玩家在"躲一波"和"续上煞意"之间取舍——这正是手法空间。
##   3. 剧情自洽：哥哥不会棍法，是弟弟在替他把着那根棒。
class_name Player
extends CharacterBody2D

const FRAMES_DIR := "res://assets/player8d/"
## 按关卡指定主角图套：key = LevelDB.selected_level（0 起，-1 是轮回劫）。
## 没登记的关卡一律回落 FRAMES_DIR（即原有那套），所以新增主角图不影响其它关。
##
## v1.0：全部关卡统一用同一套主角（n097 素材：8 向待机 + 侧视行走 + 死亡 + 举弓）。
## 后面肯定会换，换的时候只改这张表，不要动别处。
const CHAR_DIRS := {
	0: "res://assets/player8d/l1/",
	1: "res://assets/player8d/l1/",
	2: "res://assets/player8d/l1/",
	3: "res://assets/player8d/l1/",
	-1: "res://assets/player8d/l1/",
}
## 某方向缺帧时的降级目标：斜向借用同侧正方向（4 向图套的常规做法）。
## 只在该方向确实没有 idle_<dir>_0.png 时生效，8 向完整图套不受影响。
const DIR_FALLBACK := {"se": "s", "sw": "s", "ne": "n", "nw": "n"}
const SPRITE_HEIGHT := 118.0
## 走路循环最多装几帧（图套有几帧装几帧，缺帧即停）。
## 不同图套的帧数可以差很多：现在的第一关侧视行走是 25 帧，
## 向下走和程序化合成的方向只有 8 帧。所以这里只是上限，不是定值。
const MAX_WALK_FRAMES := 32
## 走路帧率：**所有方向统一，不随帧数变**。
##
## 这一条被踩过：先前为了让"每个循环时长一致"，按 帧数/循环时长 反算帧率，
## 结果 25 帧被推到 40fps，实际画面是原地抖腿。帧率是素材的采样率，
## 不是循环的属性——帧多只代表这一段动画更长（25 帧里装了约 2.8 个跨步），
## 不代表要播得更快。
## 13fps ≈ 8 帧一个跨步 0.62s，和 242px/s 的移速基本不打架（不会明显滑步）。
const WALK_FRAME_FPS := 13.0
## 身体离墙的最小距离（像素）。等于角色贴图宽度的一半左右：
## 太小会看到半个身子插进墙里，太大会让窄通道过不去。
const BODY_MARGIN := 18.0
## 弓射击姿势最多装几帧。n097 的弓箭表实测是「同一个姿势重复 22 格」，
## 三种朝向各只有一张；所以这里按 1 帧装，靠代码里的后坐力位移做"射出去了"。
## 以后补了真动画帧，多出来的会按序自动装上。
const MAX_ATK_FRAMES := 2
## 举弓姿势保持多久。太短看不见，太长会在弹幕里僵住走位手感。
const ATK_BOW_TIME := 0.26
## 死亡动画最多装几帧（一次性，播完停在最后一帧）
const MAX_DEATH_FRAMES := 8
## 死亡动画播完后再停这么久才发结算信号。
## 不停的话最后一帧只露 1/12 秒 ≈ 0.08s，尸体还没看清结算页就盖上来了。
const DEATH_HOLD := 0.22
## 八方向命名：索引 = 朝向扇区，0=东，按顺时针（屏幕 y 向下）每 45° 一档。
## 与 _octant() 的角度换算严格对应，改名字顺序必须同时改那个函数。
const DIR_NAMES: Array[String] = ["e", "se", "s", "sw", "w", "nw", "n", "ne"]

# ---------------- 单兵器法则的补偿（v1.14「一根棍子的道理」） ----------------
#
# 背景（全是实测，见 DEVELOPMENT_LOG §8.32）：
#   v1.3 定了"一轮只玩一把兵器"。这条规则改的是**经验经济的结构**，不只是武器栏：
#   五件兵器时代，同一波敌人被五件兵器分摊清掉，击杀速率约 150 只/分；
#   锁成一件之后只有 28–36 只/分 —— 经验收入直接掉到 1/5。
#   而通关率是"等级 → 升级次数 → 输出"的函数，于是形成死旋：
#       清场慢 → 杀得少 → 升不了级 → 输出更低 → 更清不动
#   实测证据（第三关 human，各 8–16 轮）：
#     · 压密度 ×0.55（只压前 6 波）：0/16，平均波次 2.9 → 3.6，**等级从 8.3 掉到 7.1**
#       —— 少刷怪 = 少经验，自己把自己饿死，方向错了。
#     · 血量压到 25%：仍 0/5，卡在第 10 波左右（"打不死"不是瓶颈，"打不完"才是）。
#     · 兵器上限 8→12：0/8，平均波次 2.5 —— **够不到**。死的时候总等级才 Lv.8，
#       兵器撑死 Lv.5，抬高天花板对第 2 波没有任何作用。
#     · 经验 ×1.5：1/8（13%），平均波次 11.8，平均 Lv.31。
#     · 经验 ×2.0：8 轮小样本 3/8（38%），**16 轮复核 3/16（19%）**——小样本虚高，
#       实际贴着 L3 目标下限（20%），L4 更是 0–6%。
#   所以单兵器法则真正的补偿维度是**经验**：它同时修好"等级不够"和
#   "兵器等级上不去"两件事（一件兵器分到的升级次数变多）。
#   v1.14 定档 ×3.0，四关 16 轮 human 复核全部落在目标区间：
#     L1 100% / L2 38% / L3 44% / L4 31%（×2 时为 ? / 13% / 19% / 0%，见 §8.32）。
#
# 只在本命兵器锁定时生效：card 池全开的实验口径（--freepool）里 chosen_weapon 被清空，
# 拿的是五兵器，不该再吃这份补偿——这也是它挂在这里而不是写进 base_stats 的原因。
const SOLO_XP_MULT: float = 3.0

# ---------------- 煞意参数 ----------------
const WILL_MAX: float = 100.0
## 每次命中获得的煞意（乘 will_rate）
const WILL_ON_HIT: float = 1.3
## 每次击杀获得的煞意（乘 will_rate）—— 明显高于命中，奖励"打完一套"
const WILL_ON_KILL: float = 6.0
## 停手后的衰减速度（点/秒）。约 7 秒从满槽掉到底，
## 玩家躲一圈回来还剩一半，躲两圈就清零。
const WILL_DECAY: float = 15.0
## 衰减前的宽限时间：刚打完的这一下不至于立刻开始掉
const WILL_GRACE: float = 1.2

signal health_changed(current: float, maximum: float)
signal xp_changed(current: int, to_next: int, lv: int)
signal will_changed(value: float)
signal level_up(new_level: int)
## 血量清零的瞬间就发（比 player_died 早约 0.4s）。
## 用来清场、停刷这类"不能等动画播完"的事。
signal death_started
## 死亡动画播完之后才发，main 收到它才弹结算/重新挑战。
signal player_died
signal kills_changed(count: int)
## 吃到香蕉（v1.0）：参数是实际回复量，HUD 用它飘一个字
signal banana_eaten(amount: int)
signal stats_changed

# ---------------- 成长 ----------------
var level: int = 1
var xp: int = 0
var xp_to_next: int = 10
## 配平实验开关：全局经验倍率，正式游玩恒为 1.0，只有 balance_sim 会通过命令行注入。
##
## 存在的理由：enemy.gd 全量重写后单只经验普遍下调，第二关 human 档平均等级
## 从 Lv.26.6 掉到 Lv.21.2、通关率跌到 10%。旧版 enemy.gd 已丢失无法比对，
## 因此不逐敌人手调（没有参照值、不可收敛），改用"全局倍率扫描 + 模拟验收"。
## 实验结束后这个值要么被折进 enemy.gd 的经验表，要么连同倍率一起删掉。
var xp_mult_bonus: float = 1.0
var kill_count: int = 0
## 演武录用：上一帧位置，用来累计真实走位距离
var _last_pos: Vector2 = Vector2.ZERO
var pending_levelups: int = 0
var rerolls_left: int = 2
var owned: Dictionary = {}
var tag_counts: Dictionary = {}

# ---------------- 生命 ----------------
var health: float = 110.0
var is_dead: bool = false
var is_invincible: bool = false
var _hit_flash: float = 0.0
var _inv_time: float = 0.0

# ---------------- 煞意 ----------------
var will: float = 0.0
var _will_grace: float = 0.0
var _will_ready_notified: bool = false

# ---------------- 移动 ----------------
var facing: Vector2 = Vector2.RIGHT
var pickup_radius: float = 90.0
var stats: Dictionary = {}

## 轮回祝福（无尽模式每 5 波一次）累积加成。
## 与局外成长 META 的分工：META 跨局持久化，祝福只在本局有效、随角色销毁。
var boon_hp: float = 0.0
var boon_damage: float = 0.0
var boon_speed: float = 0.0
var boon_haste: float = 0.0
var boon_will: float = 0.0

## 轮回劫 · 劫数（v1.15）累积的"自身那一半"。
##
## 与 boon_* 同性质（本局内永久、随角色销毁），单独放一份的理由是语义：
## boon_* 是系统白给的，trial_* 是玩家拿代价换的。结算页/字幕要能分开说，
## 以后要调"劫数收益"和"祝福收益"也不必在同一组数上互相牵扯。
## 写入只走 TrialDB.apply_to_player()——不要在这儿直接加。
## 注意 hp_pct 是**比例**（boon_hp 是固定值），因为劫数撑得越久越该按比例说话。
var trial_hp_pct: float = 0.0
var trial_damage: float = 0.0
var trial_speed: float = 0.0
var trial_haste: float = 0.0
var trial_will: float = 0.0
var trial_xp: float = 0.0

@export var dash_speed: float = 560.0
@export var dash_duration: float = 0.16
@export var dash_cooldown: float = 1.4
var is_dashing: bool = false
var _dash_time: float = 0.0
## 闪避残影的补发节拍（闪避只有 0.16s，靠沿途补粒子表现速度）
var _dash_fx_t: float = 0.0
var _dash_cd: float = 0.0
var _dash_dir: Vector2 = Vector2.RIGHT

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var weapons: WeaponManager = $WeaponManager

## 本局实际使用的帧目录，_build_sprite() 里按关卡决定
var _frames_dir: String = FRAMES_DIR
## 哪些朝向没有真走路帧、要靠程序化颠步补动感（key = 朝向名，如 "w"）
var _walk_bob_dirs: Dictionary = {}
var _bob_t: float = 0.0
## 吃香蕉的冷却（防止连点把手里的香蕉一口气吃光）
var _banana_cd: float = 0.0
## 可走区域缓存（见 _stay_in_arena）
var _arena_ref: ArenaShape = null
## 举弓姿势剩余时间（>0 时动画锁定在 atk_<dir>）
var _atk_t: float = 0.0
var _atk_dir: String = "s"
var _atk_vec: Vector2 = Vector2.DOWN


# ================= 初始化 =================

func _enter_tree() -> void:
	_ensure_input()


func _ready() -> void:
	add_to_group("player")
	collision_layer = 1
	# 只和障碍物（layer 4）碰：与敌人仍然靠距离判接触伤害，不走物理
	collision_mask = Obstacle.LAYER
	randomize()
	recalc_stats()
	# v1.3：开局只带**本轮选定的那一把**兵器。
	# 没选过（测试 / 平衡模拟 / 老存档）时回落到回风煞刃回旋棍，
	# 保证任何入口进来都有输出手段，不会开局空手。
	var start_w: String = String(GameState.chosen_weapon)
	if start_w == "" or not UpgradeDB.WEAPONS.has(start_w):
		start_w = "staff"
	owned["w_" + start_w] = 1
	# v1.4：跨关继承上一关攒下的构筑（用户要求"能力不清除，数值带到下一关"）。
	# 放在 recalc_stats 之前，否则属性算完再合并会漏掉这一坨加成。
	# 今日一签（v1.21）：签局不继承——签文本来就白给一两样好处，
	# 再叠上链的整套构筑就成了"用主线的强度打一支签"，两边都不好玩。
	if not GameState.daily_active and not GameState.challenge_owned.is_empty():
		for k in GameState.challenge_owned:
			var n := int(GameState.challenge_owned[k])
			if n > 0:
				owned[String(k)] = n
		level = maxi(1, int(GameState.challenge_level_lv))
	recalc_stats()
	health = stats["max_hp"]
	xp_to_next = _xp_needed()
	_build_sprite()
	if weapons != null:
		weapons.setup(self)
		weapons.sync_levels(owned)
	_emit_all()


## 运行时注册输入动作。
## 两个关键点（否则会静默失效）：
##   1. 必须用 physical_keycode 而非 keycode —— 中文输入法会吞掉逻辑键码
##   2. 必须 pressed = true —— 否则动作只绑到「松开」，is_action_pressed 永远为 false
func _ensure_input() -> void:
	_register_action("player_dash", KEY_SPACE)
	_register_action("player_burst", KEY_E)
	# 吃香蕉（v1.0）：单命 + 跨关不回血，所以"能不能补一口"必须有即时入口，
	# 放在局内按 Q，而不是回主菜单点商店——弹幕里没人有时间跑菜单。
	_register_action("player_banana", KEY_Q)
	_register_action("move_left", KEY_A)
	_register_action("move_left", KEY_LEFT)
	_register_action("move_right", KEY_D)
	_register_action("move_right", KEY_RIGHT)
	_register_action("move_up", KEY_W)
	_register_action("move_up", KEY_UP)
	_register_action("move_down", KEY_S)
	_register_action("move_down", KEY_DOWN)


func _register_action(action: String, keycode: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var e := InputEventKey.new()
	e.physical_keycode = keycode
	e.pressed = true
	InputMap.action_add_event(action, e)


## 八方向动画构建：
##   idle_<dir>  2 帧（呼吸）×8 方向
##   run_<dir>   N 帧（步行循环）×8 方向
## 新贴图自带透明通道，不再需要旧的 chroma key 着色器（已移除）。
##
## ⚠️ 曾经还有一条 roll（闪避团身）：roll_0.png 其实是 idle_s_0 的复制品
## （见 import_player_l1.py），闪避时拿一张站姿原地旋转 16 rad/s，看起来就是一个
## 站着的人在地上打转。现在闪避直接用当前朝向的 run_<dir>，靠速度与粒子表现。
## 真给了团身帧再加回来，不要再用站姿顶替。
##
## 图套可以是 4 向（只有 s/n/w/e）也可以是 8 向：斜向缺帧时按 DIR_FALLBACK
## 借同侧正方向，所以上图套不必凑齐 8 向。
func _build_sprite() -> void:
	if _sprite == null:
		return
	_frames_dir = _pick_frames_dir()
	_walk_bob_dirs.clear()
	var sf := SpriteFrames.new()
	for d in DIR_NAMES:
		var src := _resolve_dir(d)
		var idle_anim := "idle_%s" % d
		var run_anim := "run_%s" % d
		_add_seq(sf, idle_anim, "idle_%s_" % src, 2, 3.2, true)
		# 走路帧可能还没画（图套可能只有待机帧）：缺帧时先借待机帧顶上并开颠步，
		# 补上 walk_<dir>_*.png 后同名生效，不用改代码。
		var wn := _add_seq(sf, run_anim, "walk_%s_" % src, MAX_WALK_FRAMES, 11.0, true)
		if wn == 0:
			_fill(sf, run_anim, "idle_%s_" % src, 2)
			_walk_bob_dirs[d] = true
		else:
			# 帧率恒定，不随帧数缩放（见 WALK_FRAME_FPS 的注释）
			sf.set_animation_speed(run_anim, WALK_FRAME_FPS)
	# 弓射击姿势：只有 atk_bow_* 存在的图套才建动画。
	# 建了空动画会让 play() 报错，所以先探一张。
	if ResourceLoader.exists("%satk_bow_s_0.png" % _frames_dir):
		for d in DIR_NAMES:
			_add_seq(sf, "atk_%s" % d, "atk_bow_%s_" % _resolve_dir(d), MAX_ATK_FRAMES, 8.0, false)
	# 死亡：一次性动画，不循环，播完停在最后一帧
	if ResourceLoader.exists("%sdeath_0.png" % _frames_dir):
		_add_seq(sf, "death", "death_", MAX_DEATH_FRAMES, 12.0, false)
	_sprite.sprite_frames = sf
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.play("idle_s")
	var tex := load(_frames_dir + "idle_s_0.png") as Texture2D
	if tex != null:
		var s := SPRITE_HEIGHT / float(tex.get_size().y)
		_sprite.scale = Vector2(s, s)


## 按关卡挑帧目录；该关没配主角图时回落默认图套（不改变原有表现）。
func _pick_frames_dir() -> String:
	var lv := -1
	if LevelDB != null:
		lv = LevelDB.selected_level
	var dir := String(CHAR_DIRS.get(lv, ""))
	if dir != "" and ResourceLoader.exists(dir + "idle_s_0.png"):
		return dir
	return FRAMES_DIR


## 朝向 dir 实际该读哪个前缀：本向有图就用本向，否则降级到同侧正方向。
func _resolve_dir(d: String) -> String:
	if ResourceLoader.exists("%sidle_%s_0.png" % [_frames_dir, d]):
		return d
	var fb := String(DIR_FALLBACK.get(d, "s"))
	if ResourceLoader.exists("%sidle_%s_0.png" % [_frames_dir, fb]):
		return fb
	return "s"


## 建动画 + 按序装帧，返回真正装上的帧数。
func _add_seq(sf: SpriteFrames, anim: String, prefix: String, count: int, fps: float, loop: bool) -> int:
	sf.add_animation(anim)
	sf.set_animation_speed(anim, fps)
	sf.set_animation_loop(anim, loop)
	return _fill(sf, anim, prefix, count)


## 只往已建好的动画里装帧。先查存在性再 load()，
## 否则缺帧会刷一屏 "Resource file not found" 红字（headless 测试里尤其脏）。
## 遇到第一个缺帧就停 —— 帧号必须连续，跳号会打乱循环节奏。
func _fill(sf: SpriteFrames, anim: String, prefix: String, count: int) -> int:
	var added := 0
	for i in range(count):
		var path := "%s%s%d.png" % [_frames_dir, prefix, i]
		if not ResourceLoader.exists(path):
			break
		var tex := load(path) as Texture2D
		if tex == null:
			break
		sf.add_frame(anim, tex)
		added += 1
	return added


## 朝向向量 → 8 扇区索引。与 DIR_NAMES 的顺序严格对应：
## angle=0(右)=e，PI/2(下)=s，PI(左)=w，3PI/2(上)=n，中间各占 45°。
func _octant(v: Vector2) -> int:
	if v.length_squared() < 0.0001:
		return 2
	var a := wrapf(v.angle(), 0.0, TAU)
	return int(round(a / (PI * 0.25))) % 8


## 吃香蕉（v1.0）：按 Q 消耗一根，按最大生命的固定比例回血。
##
## 为什么在这里而不是 UI 按钮：单命 + 跨关不回血以后，"补一口"是战斗中的决策，
## 必须能一只手按到。回多少、剩几根都由 GameState 管，这里只负责把它落到 health 上。
func _check_banana_input() -> void:
	if _banana_cd > 0.0:
		_banana_cd -= get_physics_process_delta_time()
	if not Input.is_action_just_pressed("player_banana"):
		return
	if _banana_cd > 0.0:
		return
	var healed := GameState.eat_banana(float(stat("max_hp")), health)
	if healed <= 0.0:
		return
	_banana_cd = GameState.BANANA_CD
	health = minf(health + healed, float(stat("max_hp")))
	health_changed.emit(health, float(stat("max_hp")))
	banana_eaten.emit(int(round(healed)))
	var eat_pool := get_tree().get_first_node_in_group("effect_pool")
	if eat_pool != null and eat_pool.has_method("spawn_fx"):
		eat_pool.spawn_fx("heal", global_position)
	Sfx.play_levelup()


# ================= 属性 =================

func stat(key: String) -> float:
	return float(stats.get(key, 0.0))


func recalc_stats() -> void:
	var old_max := float(stats.get("max_hp", 0.0))
	stats = UpgradeDB.base_stats()
	stats["max_hp"] += 14.0 * float(GameState.meta_level("hp"))
	# 轮回祝福：无尽模式每 5 波注入一次的成长。
	# 必须在这里叠加而不是直接改 stats——stats 每次升级都被整体重建，
	# 直接写会在下一次 recalc 时丢失，表现为"祝福给了，下一次升级就没了"。
	stats["max_hp"] += boon_hp
	stats["damage_mult"] += boon_damage
	stats["move_speed"] *= 1.0 + boon_speed
	stats["will_rate"] += boon_will
	# 劫数（v1.15）：玩家拿代价换来的那一半。
	# 比例式写在 boon 之后、套装 / 被动之前——这样"最大生命 +24%"抬的是
	# 基础血条，而被动给的固定加血不会被劫数跟着放大（否则铁骨 + 生命被动
	# 会互相乘出远超卡面写的数值）。
	# 0.30 是地板：琉璃（最大生命 -15%）可以叠，叠到把血条乘成负数是没意义的状态，
	# 而且 max_hp <= 0 会让所有按比例算伤害/回复的地方一起炸。
	stats["max_hp"] *= maxf(1.0 + trial_hp_pct, 0.30)
	stats["damage_mult"] += trial_damage
	stats["move_speed"] *= 1.0 + trial_speed
	stats["will_rate"] += trial_will
	stats["damage_mult"] += 0.06 * float(GameState.meta_level("dmg"))
	stats["move_speed"] *= 1.0 + 0.03 * float(GameState.meta_level("speed"))
	stats["will_rate"] += 0.08 * float(GameState.meta_level("will"))
	stats["xp_mult"] += 0.10 * float(GameState.meta_level("greed"))
	stats["coin_mult"] += 0.15 * float(GameState.meta_level("greed"))
	# 单兵器法则的经验补偿（v1.14）。放在套装/被动之前，
	# 让"悟性通透"这类乘算加成都作用在补偿之后，避免两条曲线互相放大。
	if UpgradeDB.chosen_weapon() != "":
		stats["xp_mult"] *= SOLO_XP_MULT
	# 劫数经验（贪狼 / 孤注）：加在单兵器倍率**之后**，是加法而不是再乘一次。
	# 放在前面会被 ×3 一起放大——卡面写 +35%，实际变成 +105%，属于文案骗人。
	stats["xp_mult"] += trial_xp
	UpgradeDB.apply_passives(stats, owned)
	tag_counts = UpgradeDB.count_tags(owned)
	UpgradeDB.apply_set_bonuses(stats, tag_counts)
	stats["armor"] = clampf(stats["armor"], 0.0, 0.75)
	stats["cd_mult"] = maxf(stats["cd_mult"] - boon_haste - trial_haste, 0.30)
	stats["crit"] = clampf(stats["crit"], 0.0, 0.85)
	pickup_radius = stats["pickup_radius"]
	if old_max > 0.0 and stats["max_hp"] > old_max:
		health += stats["max_hp"] - old_max
	health = minf(health, stats["max_hp"])
	stats_changed.emit()


## 升到下一级所需经验。
##
## 数值沿革（每一次调整都由 balance_sim 的多轮模拟背书，不要凭感觉改）：
##   1) 5 + 4.5·Lv^1.3 —— 偏陡。实测 230 秒 607 杀才 Lv.11，一整局约 10 次升级，
##      而卡池有 31 张，构筑根本展不开。
##   2) 4 + 3.6·Lv^1.2 —— 到 Lv.11 的累计需求降 34%。
##   3) 3 + 2.9·Lv^1.2 —— 本次（2026-10-19，见 DEVELOPMENT_LOG §8.13）。
##      起因：第二关 human 档平均等级只有 Lv.15、通关率 10%，
##      一度被认为是"难度设计如此"，但倍率扫描证明那其实是**经济死锁**——
##      收入差一点就滚不起来，等级永远追不上波次强度。
##      把累计需求再降 20% 后等级回到 Lv.28 左右，31 张卡的构筑能真正展开。
##      成本降 20% 与收入涨 25% 等价，选前者是因为它是单点常量、不污染敌人数据表。
##
## ⚠️ 已知脆弱点：这条曲线处在正反馈环上（升级快 → 清怪快 → 经验更多 → 升级更快），
##    1.00× → 1.15× 这 15% 的收入差就让通关率从 10% 跳到 90%，之后饱和在 100%。
##    因此**不要**在这里做微调：±10% 的成本改动会大幅摆动难度，
##    真正要调节奏请改 LevelDB 的压力旋钮。
func _xp_needed() -> int:
	return 3 + int(2.9 * pow(float(level), 1.2))


# ================= 主循环 =================

func _physics_process(delta: float) -> void:
	if is_dead:
		return
	_update_timers(delta)
	if is_dashing:
		_process_dash(delta)
	else:
		_process_movement(delta)
	move_and_slide()
	_stay_in_arena()
	# 演武录：走位距离。取移动后的实际位移而不是输入量——
	# 撞墙、被击退这些"没走成"的路不该算进去。
	RunStats.add_move(global_position.distance_to(_last_pos))
	_last_pos = global_position
	_update_regeneration(delta)
	_update_will(delta)
	_check_slam_input()
	_check_banana_input()
	_update_animation(delta)
	_update_flash(delta)


func _update_timers(delta: float) -> void:
	if _dash_cd > 0.0:
		_dash_cd -= delta
	if is_dashing:
		_dash_time -= delta
		if _dash_time <= 0.0:
			is_dashing = false
			is_invincible = false
			velocity = _dash_dir * stat("move_speed")
	if _inv_time > 0.0:
		_inv_time -= delta
		if _inv_time <= 0.0:
			is_invincible = false


## 把玩家钳在可走区域内（v1.0）。
##
## 放在 move_and_slide 之后、而不是靠物理墙体：区域是不规则多边形，
## 拼墙体要上百块瓦片，还得处理凹角。这里一个最近点求解就够，
## 而且只沿墙的法线推，斜着撞墙时是"沿墙擦过去"，不会黏在原地。
##
## 区域节点由 main 在 _ready 里创建，而子节点的 _ready 比父节点早，
## 所以不能在自己 _ready 里取——第一次用到时懒加载，取不到就一直退化无边界。
func _stay_in_arena() -> void:
	if _arena_ref != null and is_instance_valid(_arena_ref):
		if _arena_ref.is_valid():
			global_position = _arena_ref.clamp_point(global_position, BODY_MARGIN)
		return
	var n := get_tree().get_first_node_in_group("arena_shape")
	_arena_ref = n as ArenaShape
	if _arena_ref != null and _arena_ref.is_valid():
		global_position = _arena_ref.clamp_point(global_position, BODY_MARGIN)


func _process_movement(delta: float) -> void:
	var dir := _read_input()
	if dir.length_squared() > 0.001:
		facing = dir.normalized()
		velocity = velocity.move_toward(facing * stat("move_speed"), 1500.0 * delta)
	else:
		velocity = velocity.move_toward(Vector2.ZERO, 1700.0 * delta)
	if Input.is_action_just_pressed("player_dash") and _dash_cd <= 0.0:
		_start_dash()


func _read_input() -> Vector2:
	var x := 0.0
	var y := 0.0
	if _pressed("move_left", "ui_left", KEY_A, KEY_LEFT):
		x -= 1.0
	if _pressed("move_right", "ui_right", KEY_D, KEY_RIGHT):
		x += 1.0
	if _pressed("move_up", "ui_up", KEY_W, KEY_UP):
		y -= 1.0
	if _pressed("move_down", "ui_down", KEY_S, KEY_DOWN):
		y += 1.0
	var v := Vector2(x, y)
	# 触屏摇杆（v1.10）：键盘没按时由摇杆接管；两边同时有就叠加再归一化，
	# 这样"左手摇杆 + 右手按键盘"这类混合场景不会互相抵消。
	var tv := _touch_vector()
	if tv.length_squared() > 0.01:
		v += tv
	return v.normalized() if v.length_squared() > 1.0 else v


## 摇杆向量由 TouchControls autoload 提供（桌面端恒为 0，不影响任何既有路径）。
## 取不到就退化成纯键盘——测试里会单独实例化玩家，不能假设 autoload 一定在。
var _touch_pad: Node = null


func _touch_vector() -> Vector2:
	if _touch_pad == null or not is_instance_valid(_touch_pad):
		_touch_pad = get_node_or_null("/root/TouchControls")
	if _touch_pad == null:
		return Vector2.ZERO
	return _touch_pad.get("move_vector") as Vector2


## 方向输入统一走「动作映射 + 物理按键」双通道。
##
## 为什么不能只依赖动作映射：本工程 project.godot 里没有 [input] 段，
## move_* 是 player 在 _enter_tree() 里运行时注册的；一旦注册的事件
## 匹配不上（输入法吞键、运行时注册被覆盖等），就会静默失效，
## 表现为「方向键能动、WASD 不动」。
## Input.is_key_pressed() 直接查物理按键状态，不经过 InputMap，
## 保证在任何环境下都能响应。
func _pressed(action: String, action2: String, k1: Key, k2: Key) -> bool:
	if Input.is_action_pressed(action):
		return true
	if Input.is_action_pressed(action2):
		return true
	if Input.is_key_pressed(k1):
		return true
	if Input.is_key_pressed(k2):
		return true
	return false


func _start_dash() -> void:
	_dash_dir = facing if facing.length_squared() > 0.1 else Vector2.RIGHT
	is_dashing = true
	is_invincible = true
	# 无敌只有 0.16 秒，给一个罩子让玩家"看见"这段无敌窗口
	var dash_pool := get_tree().get_first_node_in_group("effect_pool")
	if dash_pool != null and dash_pool.has_method("spawn_fx"):
		dash_pool.spawn_fx("shield", global_position)
	_dash_time = dash_duration
	_dash_cd = dash_cooldown * stat("dash_cd_mult")
	_dash_fx_t = 0.05
	RunStats.add_dash()
	var arena := get_tree().get_first_node_in_group("arena")
	if arena != null and arena.has_method("spawn_dash_trail"):
		arena.spawn_dash_trail(global_position)


func _process_dash(delta: float) -> void:
	velocity = _dash_dir * dash_speed
	# 闪避没有专用帧（用的是跑动帧），所以"这是闪避不是跑步"全靠这段时间里的速度感。
	# 起手已经有一发粒子，这里沿路每 0.05s 再补一发，连成一条尾迹。
	_dash_fx_t -= delta
	if _dash_fx_t <= 0.0:
		_dash_fx_t = 0.05
		var arena := get_tree().get_first_node_in_group("arena")
		if arena != null and arena.has_method("spawn_dash_trail"):
			arena.spawn_dash_trail(global_position)


func _update_regeneration(delta: float) -> void:
	var regen := stat("regen")
	if regen > 0.0 and health < stat("max_hp"):
		heal(regen * delta)


# ================= 煞意 =================

## 煞意只靠"打"来涨，停手就掉。
## 这是刻意的选择：原双子共鸣靠走位就能满槽（实测带内时间 90%+），
## 玩家什么都不用做也在变强；煞意必须主动进攻，躲得越久越亏。
func _update_will(delta: float) -> void:
	if _will_grace > 0.0:
		_will_grace -= delta
	else:
		will = maxf(0.0, will - WILL_DECAY * delta)
	will = clampf(will, 0.0, WILL_MAX)
	# 同气连枝：煞意顶满时持续回血。
	# 与"停手就掉煞意"形成对冲——想一直吃回血，就得一直打。
	if will >= WILL_MAX:
		var wh := stat("will_heal")
		if wh > 0.0:
			heal(wh * delta)
	if will >= WILL_MAX and not _will_ready_notified:
		_will_ready_notified = true
		Sfx.play_bond_ready()
	elif will < WILL_MAX:
		_will_ready_notified = false
	will_changed.emit(will)


## 武器命中时调用（由 WeaponManager.deal 统一转发，武器本身不用关心）
func add_will(amount: float) -> void:
	if is_dead:
		return
	will = clampf(will + amount * stat("will_rate"), 0.0, WILL_MAX)
	_will_grace = WILL_GRACE
	will_changed.emit(will)


func _check_slam_input() -> void:
	if will < WILL_MAX:
		return
	if Input.is_action_just_pressed("player_burst"):
		release_slam()


## 解放阴丹 · 横扫：以自身为中心的一道横扫 + 一圈冲击。
##
## 与旧的「兄弟合击」的区别：合击是兄与弟之间的一条线段（依赖弟的位置），
## 棍法改成以玩家为圆心的圆 + 横向扫击，单人也能打出"扫开一圈"的手感。
## 释放瞬间给 0.35 秒无敌，让它在被围住时是解法而不只是伤害。
## 返回值表示是否真的放出去了（煞意不足时为 false），测试脚本据此计数。
func release_slam() -> bool:
	if will < WILL_MAX:
		return false
	var a := global_position
	var reach := 200.0 * stat("area_mult")
	var half_width := 58.0 * stat("area_mult")
	var core := 105.0 * stat("area_mult")
	# 横扫方向垂直于朝向：面朝哪边，就往哪边横着扫出去
	var perp := Vector2(-facing.y, facing.x)
	if perp.length_squared() < 0.01:
		perp = Vector2.RIGHT
	var seg_a := a - perp * reach
	var seg_b := a + perp * reach
	var dmg := (75.0 + 16.0 * float(level)) * stat("damage_mult") * stat("burst_damage_mult")
	for e in Enemy.get_active():
		if e.is_dead:
			continue
		var in_core := a.distance_to(e.global_position) <= core + e.hit_radius
		var in_sweep := _dist_to_segment(e.global_position, seg_a, seg_b) <= half_width + e.hit_radius
		if not in_core and not in_sweep:
			continue
		var crit := randf() < stat("crit")
		var d := dmg * (stat("crit_mult") if crit else 1.0)
		e.apply_damage(d, 430.0 * stat("knockback_mult"), a, crit)

	var arena := get_tree().get_first_node_in_group("arena")
	if arena != null:
		if arena.has_method("add_shake"):
			arena.add_shake(0.35, 14.0)
		var sweep := BurstSweep.new()
		arena.add_child(sweep)
		sweep.setup(seg_a, seg_b, half_width)
		sweep.global_position = Vector2.ZERO
	var pool := get_tree().get_first_node_in_group("effect_pool")
	if pool != null:
		pool.spawn_burst(a, Color(1.0, 0.88, 0.35, 0.95), 14, 260.0, 0.35)
		if pool.has_method("spawn_fx"):
			pool.spawn_fx("burst", a, 1.0)
			# 刀光：让"横扫一圈"有棍的实体感。
			# 素材本身是白蓝色，压在草地/雪地这种浅背景上几乎看不见，tint 成金。
			pool.spawn_fx("slash", a, 1.1, Color(1.0, 0.88, 0.5))
	Sfx.play_burst()
	# 释放瞬间短暂无敌：被围住时按 E 是"解围"而不是"换血"
	_inv_time = 0.35
	is_invincible = true
	RunStats.add_burst()
	will = WILL_MAX * clampf(stat("burst_keep"), 0.0, 0.95)
	_will_ready_notified = false
	will_changed.emit(will)
	return true


static func _dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq < 0.0001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


# ================= 伤害 =================

func take_damage(amount: float, from_pos: Vector2 = Vector2.ZERO) -> void:
	if is_dead or is_invincible:
		return
	var dmg := amount * (1.0 - stat("armor"))
	health = maxf(0.0, health - dmg)
	# 演武录：记的是**实际掉血**（过护甲之后），不是敌人打过来的原始数字。
	# 同时把最大生命传进去——判语用的是"掉了几条命"而不是掉了多少点血，
	# 后者在第四关会比第一关大二十倍，跨关没有可比性。
	RunStats.add_taken(minf(dmg, amount), float(stat("max_hp")))
	_hit_flash = 0.18
	_inv_time = 0.12
	is_invincible = true
	health_changed.emit(health, stat("max_hp"))
	Sfx.play_hurt()
	var arena := get_tree().get_first_node_in_group("arena")
	if arena != null and arena.has_method("add_shake"):
		arena.add_shake(0.18, 7.0)
	var pool := get_tree().get_first_node_in_group("effect_pool")
	if pool != null:
		pool.spawn_text(global_position + Vector2(0, -40), "-%d" % int(round(dmg)), Color(1.0, 0.4, 0.35, 1.0))
	# 荆棘反伤
	var thorns := stat("thorns")
	if thorns > 0.0 and from_pos != Vector2.ZERO:
		for e in Enemy.get_active():
			if e.is_dead:
				continue
			if e.global_position.distance_squared_to(from_pos) < 900.0:
				e.apply_damage(thorns, 0.0, global_position, false)
				# 荆棘反伤得让玩家看见"我被扎了回去"，否则它只是一个隐藏数字。
				# 素材是深绿，压在绿地上等于隐形，提亮到发光绿才跳得出来。
				var tp := get_tree().get_first_node_in_group("effect_pool")
				if tp != null and tp.has_method("spawn_fx"):
					tp.spawn_fx("thorn", e.global_position, 0.8, Color(1.7, 2.1, 1.5))
				break
	if health <= 0.0:
		_die()


func heal(amount: float) -> void:
	if is_dead:
		return
	var before := health
	health = minf(stat("max_hp"), health + amount)
	# 演武录：只记真正回上来的那部分（满血时溢出不计）
	RunStats.add_heal(health - before)
	health_changed.emit(health, stat("max_hp"))


func _die() -> void:
	if is_dead:
		return
	is_dead = true
	set_physics_process(false)
	# 清场/停刷要立刻发生，不能等动画（否则怪会继续围着尸体打 0.4s）
	death_started.emit()
	Sfx.play_death()
	# 先把死亡动画播完再发结算信号。否则 main 立刻 _set_paused(true) 弹结算页，
	# 玩家只看到血条空了就跳页，帧白做。
	var hold := _play_death()
	if hold > 0.0:
		await get_tree().create_timer(hold + DEATH_HOLD).timeout
		if not is_inside_tree():
			return
	player_died.emit()


## 播死亡动画并返回时长；该图套没有死亡帧时返回 0，此时立即结算（旧行为）。
func _play_death() -> float:
	if _sprite == null:
		return 0.0
	var sf := _sprite.sprite_frames
	if sf == null or not sf.has_animation("death"):
		return 0.0
	var n := sf.get_frame_count("death")
	var fps := sf.get_animation_speed("death")
	if n <= 0 or fps <= 0.0:
		return 0.0
	_sprite.offset = Vector2.ZERO
	_sprite.rotation = 0.0
	# 死前可能正处在受击闪红，不清掉会留下一具发红的尸体
	_sprite.modulate = Color.WHITE
	_sprite.play("death")
	return float(n) / fps


## 弓射出时由武器调用：朝 dirv 方向举弓 ATK_BOW_TIME 秒。
##
## 为什么要有这个入口，而不是让武器自己画一个特效：弓这件兵器的"手感"
## 一半在人物动作上——不举弓就等于凭空飞出箭。这里只负责演出，
## 箭的生成与伤害仍在武器类里，两边通过这个函数解耦。
func play_bow_attack(dirv: Vector2) -> void:
	if _sprite == null or is_dead:
		return
	var sf := _sprite.sprite_frames
	if sf == null or not sf.has_animation("atk_s"):
		return
	var v := dirv
	if v.length_squared() < 0.0001:
		v = facing
	if v.length_squared() < 0.0001:
		v = Vector2(0, 1)
	v = v.normalized()
	_atk_vec = v
	_atk_dir = DIR_NAMES[_octant(v)]
	_atk_t = ATK_BOW_TIME


## 敌人调用：显示伤害飘字
func report_damage(pos: Vector2, amount: float, is_crit: bool, is_dot: bool) -> void:
	if is_dot or amount < 1.0:
		return
	var pool := get_tree().get_first_node_in_group("effect_pool")
	if pool == null:
		return
	var col := Color(1.0, 0.85, 0.3, 1.0) if is_crit else Color(1.0, 1.0, 1.0, 0.92)
	pool.spawn_text(pos, "%d" % int(round(amount)), col)


## 敌人调用：击杀结算
func on_enemy_killed(pos: Vector2, _xp: int) -> void:
	kill_count += 1
	kills_changed.emit(kill_count)
	add_will(WILL_ON_KILL)
	var ls := stat("lifesteal_on_kill")
	if ls > 0.0:
		heal(ls)
	var chain := stat("chain_explode")
	if chain > 0.0:
		_chain_explode(pos, chain)


func _chain_explode(pos: Vector2, dmg: float) -> void:
	var radius := 78.0 * stat("area_mult")
	var pool := get_tree().get_first_node_in_group("effect_pool")
	if pool != null:
		pool.spawn_burst(pos, Color(0.45, 0.95, 0.5, 0.9), 8, 180.0, 0.3)
		# 连锁爆炸是绿色系：同一张金色范围表用 tint 染成绿，省一张贴图
		if pool.has_method("spawn_fx"):
			pool.spawn_fx("bloom", pos, 0.9, Color(0.55, 1.0, 0.62))
	for e in Enemy.get_active():
		if e.is_dead:
			continue
		if e.global_position.distance_squared_to(pos) > radius * radius:
			continue
		e.apply_damage(dmg * stat("damage_mult"), 90.0, pos, false)


func on_pickup() -> void:
	Sfx.play_pickup()


# ================= 经验与升级 =================

func gain_xp(amount: int) -> void:
	if is_dead:
		return
	xp += int(round(float(amount) * stat("xp_mult") * xp_mult_bonus))
	while xp >= xp_to_next:
		xp -= xp_to_next
		_level_up()
	xp_changed.emit(xp, xp_to_next, level)


func _level_up() -> void:
	level += 1
	xp_to_next = _xp_needed()
	pending_levelups += 1
	# 0.08 → 0.05：升级变快后，"每次升级回 8% 最大生命"被动提供的总回复量过大，
	# 是 bot 能全程满血通关的主因之一（见 balance_sim 实测记录）。
	heal(stat("max_hp") * 0.06)
	Sfx.play_levelup()
	# 复用棍法的金色光效（缩到 0.6）当升级反馈，不额外加贴图
	var pool := get_tree().get_first_node_in_group("effect_pool")
	if pool != null and pool.has_method("spawn_fx"):
		pool.spawn_fx("burst", global_position, 0.6)
	level_up.emit(level)


## 应用一次升级选择（卡片 id）
func apply_upgrade(card_id: String) -> void:
	owned[card_id] = int(owned.get(card_id, 0)) + 1
	if card_id == "p_hp":
		health += 25.0
	# 通灵（v0.7）：e_<兵器> 只是一次性的形态开关，不进任何属性表。
	# 声音与字幕由 main.gd 负责（那里才拿得到场景树），这里只管数据。
	if card_id.begins_with("e_"):
		Sfx.play_evolve()
	recalc_stats()
	if weapons != null:
		weapons.sync_levels(owned)
	_emit_all()


## 本局已通灵的兵器 id 列表（不含 e_ 前缀）。HUD 与剧情检查都用它。
func evolved_weapons() -> Array[String]:
	var out: Array[String] = []
	for key in owned:
		var id := String(key)
		if id.begins_with("e_") and int(owned[key]) > 0:
			out.append(id.substr(2))
	return out


func is_evolved(wid: String) -> bool:
	return int(owned.get("e_" + wid, 0)) > 0


func weapon_count() -> int:
	var n := 0
	for key in owned:
		if String(key).begins_with("w_"):
			n += 1
	return n


# ================= 表现 =================

## 动画选择：八方向贴图替代旧的左右翻转。
##   冲刺 → run_<朝向扇区>（不换姿势、不旋转，靠速度 + 起手粒子表现）
##   举弓 → atk_<朝向扇区>（一次性锁定 ATK_BOW_TIME，盖住走/待机）
##   移动 → run_<朝向扇区>（按实际速度方向取 8 扇区）
##   静止 → idle_<最后朝向扇区>
func _update_animation(delta: float) -> void:
	if _sprite == null:
		return
	_sprite.rotation = 0.0
	# 举弓：优先于走/待机。只有一张姿势，靠沿瞄准反方向的后坐位移演"放箭"。
	# 不做停步处理——玩家在弹幕里走位时突然定住是最难受的，所以射击不打断移动，
	# 只覆盖贴图。
	if _atk_t > 0.0:
		_atk_t -= delta
		# 减完再判一次：这一帧刚好走完就直接落到下面的常态动画，
		# 否则最后一帧的姿势会多挂一整帧（表现为射完还僵着不动）
		if _atk_t > 0.0:
			var atk := "atk_%s" % _atk_dir
			if String(_sprite.animation) != atk:
				_sprite.play(atk)
			var k := clampf(_atk_t / ATK_BOW_TIME, 0.0, 1.0)
			_sprite.offset = -_atk_vec * (sin(k * PI) * 2.0)
			return
	var moving := velocity.length_squared() > 3600.0
	var dv := velocity if moving else facing
	if dv.length_squared() < 0.0001:
		dv = Vector2(0, 1)
	# 该向没有真走路帧时用上下颠步补跑动感（纯视觉偏移，不影响碰撞）
	var dn := DIR_NAMES[_octant(dv)]
	if moving and _walk_bob_dirs.has(dn):
		_bob_t += delta
		_sprite.offset = Vector2(0.0, -absf(sin(_bob_t * 11.0)) * 3.0)
	else:
		_bob_t = 0.0
		_sprite.offset = Vector2.ZERO
	var anim: String = ("run_%s" if moving else "idle_%s") % dn
	if String(_sprite.animation) != anim:
		_sprite.play(anim)


func _update_flash(delta: float) -> void:
	if _sprite == null:
		return
	if _hit_flash > 0.0:
		_hit_flash -= delta
		_sprite.modulate = Color(1, 0.35, 0.35, 1) if fmod(_hit_flash, 0.08) > 0.04 else Color.WHITE
	else:
		_sprite.modulate = Color.WHITE


func _emit_all() -> void:
	health_changed.emit(health, stat("max_hp"))
	xp_changed.emit(xp, xp_to_next, level)
	kills_changed.emit(kill_count)
	will_changed.emit(will)
