## 主战斗场景（竞技场）
##
## 职责：波次调度、刷怪、相机、屏幕震动、升级界面、胜负结算、暂停、剧情字幕。
##
## 玩法（2026-10-17 重构）：
##   原为「活满 6 分钟通关」——时间到了就赢，跟打得怎么样关系不大。
##   现改为「清波次」：每波按 LevelDB 的显式配置成批进场，清空即进入下一波，
##   最后一波清空即通关。压力变成"成批来、清完喘一口"的节奏，
##   玩家能明确看到"还剩几波"，数值也能逐波精确配平。
##
## 角色（同次重构）：
##   去掉了原先绕着玩家转的「弟」。核心机制从"维持双子距离"改为
##   「煞意」——回风煞刃里封着弟弟的意志，打中人才涨，站着不动就掉。
##   详见 player.gd 顶部的说明。
extends Node2D

const ENEMY_SCENE: PackedScene = preload("res://enemy.tscn")
const UPGRADE_SCENE: PackedScene = preload("res://upgrade_screen.tscn")
const RESULT_SCENE: PackedScene = preload("res://result_screen.tscn")
const WEAPON_SELECT_SCRIPT := preload("res://ui/weapon_select.gd")
const TRIAL_SELECT_SCRIPT := preload("res://ui/trial_select.gd")
## 障碍物图标家族（v1.6）：4 型 × 3 阶，整数倍放大 ×3 显示
const OBSTACLE_KINDS: Array[String] = ["rock", "boulder", "stump", "stele"]
const OBSTACLE_BASES: Array[int] = [32, 48, 64]
const OBSTACLE_SCALE := 3.0
const PAUSE_SCENE: PackedScene = preload("res://pause_menu.tscn")
const LORE_SCENE: PackedScene = preload("res://ui/lore_overlay.tscn")
const BG_PATH := "res://assets/monkey_platform/MonkeyGamePlatform/Background/JungleBackground.png"

## 同屏敌人上限。波次制下每波总数由 LevelDB 控制，这里只是安全阀：
## 万一某波配置写得过激（或搜捕队长频繁召唤援军），也不至于把画面糊死。
## 第二关每批放 11 只、间隔 0.7 秒，理论上瞬时需求会超过 80，
## 因此上限提到 96 —— 先保住"压力足够"，再靠帧率实测决定是否回调。
const MAX_ENEMIES: int = 96
const SPAWN_DISTANCE: float = 760.0
## 刷怪时"离玩家至少这么远"的下限（v1.0 带边界关卡里会再被区域钳制）
const SPAWN_MIN_DIST: float = 460.0
## 敌人血量全局倍率（v1.4）。
##
## 起因：用户反馈"怪太脆，很快就能通关"。根因是**玩家这边的成长曲线变了**——
## 单兵器锁定 + 跨关继承构筑之后，同一关能拿到远高于从前的属性，
## 而敌人血量还停在"五兵器时代"的数值，于是后期一路平推。
## 这里只动血量、不动伤害：问题在"打不动"，不在"被秒"。
## 要再调就改这一个数（1.0 = 旧数值）。
const ENEMY_HP_MULT: float = 1.6
## 清场超过多少秒、且剩余不超过几只时，让残兵狂躁（见 _enrage_remaining）
const ENRAGE_AFTER: float = 18.0
const ENRAGE_LEFT: int = 3
## 二级兜底：狂躁之后再拖这么久，残兵开始被"决断"持续掉血直到死亡。
## 狂躁只解决"够不着"，解决不了"打不动"（高护甲 + 玩家不敢贴脸），
## 所以必须有最后一道保险，保证波次一定能推进。
const EXECUTE_AFTER: float = 30.0
## 决断的每秒掉血 = 最大生命的这个比例。按类型分级：
## 小兵 25%（4 秒内必死）、精英 10%、Boss 5%——
## Boss 给得低是为了不把终局战变成"站着等它流血"，它仍然主要靠玩家打死。
const EXECUTE_FRAC_NORMAL: float = 0.25
const EXECUTE_FRAC_ELITE: float = 0.10
const EXECUTE_FRAC_BOSS: float = 0.05

## 新手引导（v0.8）：只在第一关、且从未看过时走一遍。
##
## 为什么现在才加：网页版是要发给别人点开就玩的，
## 而主菜单首屏刻意只留"开始游戏"两个按钮——操作说明全在「介绍」页里，
## 不看那页的人开局 20 秒是完全懵的（不知道兵器自动出手、不知道空格能冲、
## 不知道煞意满了要按 E）。引导放在局内、跟着玩家实际经历走，比一屏字有用。
##
## 时间点刻意从 9 秒开始：第一关开场有一段剧情字幕（LORE_SCENE 共用一个节点，
## 后一条会直接覆盖前一条），引导不能把开场白顶掉。
const TUTORIAL_STEPS: Array[Dictionary] = [
	{"at": 9.0, "title": "走动", "color": Color(0.80, 0.92, 1.0),
		"lines": ["WASD / 方向键移动。", "兵器会自动出手——你只管走位、别站着挨打。"]},
	{"at": 18.0, "title": "闪避", "color": Color(0.80, 0.92, 1.0),
		"lines": ["空格朝当前方向冲一段，冲刺途中撞不到你。", "有几秒冷却，别一次按完。"]},
	{"at": 27.0, "title": "煞意", "color": Color(1.0, 0.88, 0.45),
		"lines": ["打中敌人，煞意上涨；停手不打，它就往下掉。", "底部那根黄条就是它——想变强就得一直打。"]},
	{"at": 40.0, "title": "一条命", "color": Color(1.0, 0.72, 0.72),
		"lines": ["整轮挑战只有一条命：这一关剩多少血，下一关就从多少血开始。",
			"香蕉币可以在商城换香蕉，局内按 Q 吃一根，回得不多。"]},
]
const TUTORIAL_WILL_FULL: Dictionary = {
	"title": "煞意已满", "color": Color(1.0, 0.92, 0.45),
	"lines": ["按 E 解放阴丹：横扫一圈，并获得短暂无敌。"],
}
const TUTORIAL_UPGRADE: Dictionary = {
	"title": "升级三选一", "color": Color(0.86, 0.96, 1.0),
	"lines": ["每次升级都要选一项。数字键 1 / 2 / 3 直接选，R 重抽（每局有限次）。",
		"本命兵器是唯一的成长轴——见到它优先选：开局升不上去，中段会被围死。"],
}

## 触屏版引导（v1.10）：按键说明全部换成摇杆/圆键的说法。
## ⚠️ 必须与 TUTORIAL_STEPS **同长度、同 at 时间点、同标题**——
## content_test 会逐项比对两张表（content_test §_test_tutorial），
## 只改文案、不动节奏，避免两套引导走出不同的局。
const TUTORIAL_STEPS_TOUCH: Array[Dictionary] = [
	{"at": 9.0, "title": "走动", "color": Color(0.80, 0.92, 1.0),
		"lines": ["按住左下摇杆拖动，往哪儿拖往哪儿走。", "兵器会自动出手——你只管走位、别站着挨打。"]},
	{"at": 18.0, "title": "闪避", "color": Color(0.80, 0.92, 1.0),
		"lines": ["点右下「冲刺」键，朝当前方向冲一段，冲刺途中撞不到你。", "有几秒冷却，别连着按。"]},
	{"at": 27.0, "title": "煞意", "color": Color(1.0, 0.88, 0.45),
		"lines": ["打中敌人，煞意上涨；停手不打，它就往下掉。", "底部那根黄条就是它——想变强就得一直打。"]},
	{"at": 40.0, "title": "一条命", "color": Color(1.0, 0.72, 0.72),
		"lines": ["整轮挑战只有一条命：这一关剩多少血，下一关就从多少血开始。",
			"香蕉币可以在商城换香蕉，局内点右下「香蕉」吃一根，回得不多。"]},
]
const TUTORIAL_WILL_FULL_TOUCH: Dictionary = {
	"title": "煞意已满", "color": Color(1.0, 0.92, 0.45),
	"lines": ["点右下「阴丹」键解放阴丹：横扫一圈，并获得短暂无敌。"],
}
const TUTORIAL_UPGRADE_TOUCH: Dictionary = {
	"title": "升级三选一", "color": Color(0.86, 0.96, 1.0),
	"lines": ["每次升级都要选一项，点卡片选中。重抽（每局有限次）点它下方的按钮。",
		"本命兵器是唯一的成长轴——见到它优先选：开局升不上去，中段会被围死。"],
}

var elapsed_time: float = 0.0
var boss_killed: int = 0

## 当前关卡索引（由选关界面写入 LevelDB.selected_level）
## -1 = 轮回劫 · 无尽（波次由 LevelDB 程序化生成，没有终点）
var level_index: int = 0
var wave_index: int = 0
var wave_total: int = 0
var endless: bool = false
## idle / spawning / clearing / intermission / done
var wave_state: String = "idle"

@onready var _camera: Camera2D = $Camera2D
@onready var _player: Player = $Player
@onready var _hud: CanvasLayer = $HUD
@onready var _pool: Node2D = $EffectPool
## 背景精灵：轮回劫每 5 波换一段地域，要跟着换色调
var _bg_sprite: Sprite2D = null
## 可走区域（v1.0）。所有"这个世界哪里能走"的判定都走它：
## 玩家/敌人类钳制、刷怪点、相机范围。为 null 时全部退化成旧的无边界行为——
## 这样即使某个场景没挂它，也不会直接崩。
var _arena_shape: ArenaShape = null
## 地域装饰层（v1.22「故地生景」）：纯视觉地面氛围，四关/轮回四段各异。
## 与 arena_shape 平级、复用同一多边形；无碰撞、不碰任何数值，关掉它游戏照常玩。
var _arena_decor: ArenaDecor = null
## 本局开局时的处境（v1.1 挑战）：是否带伤上路、开局血量占比。
## 修行录有两条读它们，必须在开局采下来——结算时 challenge_hp 已被改写。
var _carried_in: bool = false
var _start_hp_pct: float = 1.0
## 相机视口半宽/半高（世界单位），每帧从 zoom 反算，用于限制镜头不越界
var _cam_half: Vector2 = Vector2(470.0, 270.0)
## 本局实际摆下的障碍物数量（测试用）
var _obstacle_count: int = 0
## 正在开局选兵器：此时波次不能开、结算不能触发
var _choosing: bool = false

var _shake_time: float = 0.0
var _shake_strength: float = 0.0
var _upgrade_active: bool = false
var _finished: bool = false
var _paused_menu: bool = false

# ================= 劫数（v1.15，仅轮回劫）=================
## 本局已选的劫数 id，按选择顺序（结算/HUD 都用它显示去向）。
var trials: Array[String] = []
## 签运只施加一次的闸（v1.19）。见 _apply_daily_sign() 的说明。
var _daily_applied: bool = false
## 面板是否正开着（暂停态）。和 _upgrade_active 分开是为了两处 UI 不互相误判。
var _trial_active: bool = false
## headless（平衡模拟 / 回归测试）里没人点卡，直接按"保底纯祝福"自动选。
## 判据沿用 main 里已有的写法：codex_writable 为假就是非真人环境。
var trials_auto: bool = false
## 敌人侧聚合系数，由 _refresh_trial_mods() 在每次选完后重算一次。
## 不放在 _spawn_enemy 里现算：刷怪是每波几十次的调用，不该每次都遍历劫数表。
var _trial_hp: float = 1.0
var _trial_dmg: float = 1.0
var _trial_spd: float = 1.0
## 劫数抽卡用的随机源。刻意不直接用全局 randi()：
## 模拟要让"同一颗种子跑出同一局"可复现，抽卡不能是不可追溯的隐式随机。
var _trial_rng := RandomNumberGenerator.new()

# 波次运行时
var _spawn_queue: Array[String] = []
var _batch_timer: float = 0.0
var _intermission: float = 0.0
var _lore_node: CanvasLayer = null
## 本局已播过字幕的通灵兵器（v0.7）：同一件兵器只播一次
var _evolves_seen: Array[String] = []
# 新手引导运行时（见 TUTORIAL_STEPS）
var _tutorial_active: bool = false
var _tutorial_time: float = 0.0
var _tutorial_timed: int = 0
## 触屏设备上键盘文案全是"按 X"——第一局就按错误的说法教人，宁可整套换掉
var _tutorial_touch: bool = false
var _tutorial_will: bool = false
var _tutorial_upgrade: bool = false
var _clearing_time: float = 0.0
var _enraged_this_wave: bool = false
var _executed_this_wave: bool = false


func _ready() -> void:
	add_to_group("arena")
	randomize()
	# 触屏暂停（v1.10）：手机上没有 Esc，摇杆层只负责发信号，
	# 暂停逻辑仍然只在这一个地方（避免两套暂停入口各写一遍状态）。
	_wire_touch_pause()
	# 演武录是纯内存累加，balance_sim 同一进程里连打几十局，
	# 不重置的话第二局会接着上一局统计。
	RunStats.reset()
	level_index = LevelDB.selected_level
	endless = LevelDB.is_endless(level_index)
	wave_total = LevelDB.wave_count(level_index)
	wave_index = 0
	# 劫数（v1.15）：非真人环境（headless）没有人会点卡，改成自动取保底。
	# 这一行同时是"模拟口径"的开关——balance_sim 测到的曲线永远是"不赌"的下限。
	trials_auto = not GameState.codex_writable
	_trial_rng.randomize()
	_build_background()
	_build_arena()
	# 新手引导：只给"第一次进第一关"的真人。headless（平衡模拟 / 回归测试）里
	# 不播——每局凭空多四条字幕节点，还会把真实存档的 tutorial_done 写掉。
	_tutorial_active = (not endless) and level_index == 0 \
		and not GameState.get_flag("tutorial_done") and GameState.codex_writable
	# 触屏判定（v1.10）：系统自报触摸屏，或本局已经见过真实触摸。
	var _tp := get_node_or_null("/root/TouchControls")
	_tutorial_touch = DisplayServer.is_touchscreen_available() \
		or (_tp != null and bool(_tp.get("_touch_seen")))
	if _player != null:
		_player.level_up.connect(_on_player_level_up)
		_player.death_started.connect(_on_player_death_started)
		_player.player_died.connect(_on_player_died)
	if _hud != null:
		_hud.setup(_player, self)
	_apply_carried_hp()
	if _camera != null and _player != null:
		_camera.global_position = _player.global_position
		_camera.zoom = Vector2(1.35, 1.35)
	# 战斗音乐：放在最前面，保证**任何**进关路径都会响——
	# 之前它挂在"选兵器"分支之后，第一次进关（还没选兵器）会提前 return，
	# 音乐就被跳过了；选卡界面听不到音乐，进关后又要等重载才有声音。
	Music.play_battle()
	# v1.3 开局选兵器：还没选过就先把波次挂起，等玩家点完卡再进关。
	# 这里刻意**不进** endless——轮回劫是附加模式，不参与"一轮一把兵器"的挑战结构。
	if not endless and GameState.chosen_weapon == "":
		_show_weapon_choose()
		return
	# 今日一签（v1.19）：签运必须在"选兵器闸门之后"施加。
	# 闸门会 reload 整个场景——放在它前面的话，第一趟把签施加给旧玩家，
	# 重载后新玩家再来一遍，字幕也会念两遍。放这里正好只走一次。
	_apply_daily_sign()
	# 延迟一帧：_ready 阶段场景树还在构建，直接 add_child 会被拒
	_start_wave.call_deferred(0)


## 施加今日签：把签上的劫数逐条落到玩家/敌人身上，然后念一段签文。
##
## 为什么复用 apply_trial 之外的路径（而不是直接调它）：
##   apply_trial 会**每一条**弹一段「劫数 · XX」字幕。玩家求的是一支签，
##   不是一次抽了两张劫数——连着两段劫数字幕会把"今天有签"这件事讲散。
##   这里合并成一段：签号 → 签诗 → 运（逐条）→ 解签。
##
## 数值口径与轮回劫完全一致：玩家侧 `TrialDB.apply_to_player()`（加法），
## 敌人侧 `_refresh_trial_mods()`（乘算）。这也是本轮**不动任何配平基线**
## 的原因——四关的既有数字一个没改。
func _apply_daily_sign() -> void:
	if not GameState.daily_active:
		return
	# 一道闸：签运只能施加一次。
	# 现在唯一的调用点是 _ready()（每天一局只进一次场景），但这条链有两处
	# 会在同一台 main 上再来一次的可能——选兵器的 reload 与将来任何"补挂"式改动。
	# 而 TrialDB 的玩家侧是**加法**，重复施加不会报错，只会让玩家白拿双份，
	# 或者让敌人乘两次系数（×1.08 ×1.08）。daily_test 有一条断言专门压这个。
	if _daily_applied:
		return
	_daily_applied = true
	var sign := DailyDB.sign_by_id(GameState.daily_sign_id)
	if sign.is_empty():
		# 存档里没有签 id（旧存档 / 手工改过），退回"按今天算"，
		# 而不是静默地什么都不做——空手进去而界面说"今日有签"是最难查的那种错。
		sign = DailyDB.sign_of(DailyDB.today_key())
	if sign.is_empty():
		return
	var ids := DailyDB.trial_ids(sign)
	for tid in ids:
		trials.append(String(tid))
		if _player != null and is_instance_valid(_player):
			TrialDB.apply_to_player(_player, String(tid))
		GameState.unlock_codex("trial", String(tid))
	_refresh_trial_mods()
	if not GameState.codex_writable:
		# headless（平衡模拟 / 回归）不弹字幕：那台机器上没人读，
		# 而每局多一个 CanvasLayer 会让模拟的节点数与真实局不一致。
		return
	var lines: Array = []
	lines.append(String(DailyDB.GRADE_HINT.get(String(sign.get("grade", "")), "")))
	for ln in DailyDB.poem_lines(sign):
		lines.append(String(ln))
	for tid in ids:
		var t := TrialDB.get_trial(String(tid))
		if t.is_empty():
			continue
		var one := "【%s】%s" % [String(t.get("name", tid)), String(t.get("boon", ""))]
		var cost := String(t.get("cost", ""))
		if cost != "":
			one += "　代价 " + cost
		lines.append(one)
	lines.append(String(sign.get("note", "")))
	_show_lore({
		"title": "今日签 · " + DailyDB.title_of(sign, DailyDB.position_of(DailyDB.today_key())),
		"color": DailyDB.grade_color(sign),
		"lines": lines,
	})


## 弹出三张兵器卡。选中后就地重载本关——重载比"运行中补挂兵器"可靠得多：
## 兵器是在 player._ready 里按 chosen_weapon 装配的，中途补挂要处理一堆已有状态。
func _show_weapon_choose() -> void:
	_choosing = true
	_set_paused(true)
	var sel := CanvasLayer.new()
	sel.set_script(WEAPON_SELECT_SCRIPT)
	add_child(sel)
	# 用字符串名连接：sel 的静态类型是 CanvasLayer，直接写 sel.chose 会被判"访问不存在的属性"
	sel.connect("chose", _on_weapon_chosen)
	sel.call("open_choose", UpgradeDB.random_weapon_choices(3))


func _on_weapon_chosen(wid: String) -> void:
	GameState.set_chosen_weapon(wid)
	await get_tree().process_frame
	var tree := get_tree()
	if tree != null:
		tree.paused = false
	tree.reload_current_scene()


func _build_background() -> void:
	# 背景必须始终铺满相机视野。旧实现用 region_rect=(0,0,9000,9000) +
	# position=(-4500,-4500)，使相机正中的世界 (0,0) 映射到纹理源 (4500,4500)，
	# 远超 2048x2048 的实际纹理，若渲染器不对该区域平铺就会整片透明 → 露出灰底色。
	# 新实现：纹理居中贴在世界 (0,0)，相机正中恒落在纹理有效像素上，不依赖平铺。
	var tex := load(BG_PATH) as Texture2D
	if tex == null:
		var fallback := ColorRect.new()
		fallback.color = Color(0.06, 0.12, 0.08)
		fallback.position = Vector2(-6000, -6000)
		fallback.size = Vector2(12000, 12000)
		fallback.z_index = -20
		add_child(fallback)
		return
	var bg := Sprite2D.new()
	bg.texture = tex
	bg.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	bg.centered = true
	bg.position = Vector2.ZERO
	bg.scale = Vector2(2.0, 2.0)
	bg.z_index = -20
	# 关卡色调：第一关偏暖（家乡），第二关偏冷（阴风山脉之上）
	bg.modulate = LevelDB.level(level_index).get("bg_tint", Color(0.62, 0.72, 0.66, 1.0))
	add_child(bg)
	_bg_sprite = bg


# ================= 可走区域（v1.0） =================

## 按关卡参数生成可走区域。
##
## 这一层决定"这个游戏有没有边界"。以前是无限的，玩家可以一直往一个方向跑，
## 敌人从周围圆环上刷；现在改成有形状的关卡带（上下窄、左右长），
## 于是四件事同时有了依据：玩家撞墙、敌人不越界、刷怪点合法、相机不露出区域外。
func _build_arena() -> void:
	var spec := LevelDB.arena_of(level_index)
	var kind := String(spec.get("kind", "band"))
	var hw := float(spec.get("hw", 2400.0))
	var hh := float(spec.get("hh", 400.0))
	var pts: PackedVector2Array
	if kind == "dumbbell":
		pts = ArenaShape.make_dumbbell(hw, hh,
			float(spec.get("waist", hw * 0.3)), float(spec.get("corridor", 220.0)))
	else:
		pts = ArenaShape.make_band(hw, hh,
			float(spec.get("ripple", 0.0)), float(spec.get("neck", 0.0)), 20261030 + level_index)
	if _arena_shape == null:
		_arena_shape = ArenaShape.new()
		_arena_shape.name = "ArenaShape"
		add_child(_arena_shape)
	var ground_name := String(spec.get("ground", ""))
	var tex: Texture2D = null
	if ground_name != "":
		var path := "res://assets/tiles/%s.png" % ground_name
		if ResourceLoader.exists(path):
			tex = load(path) as Texture2D
	_arena_shape.setup(pts, tex, spec.get("tint", Color.WHITE), float(spec.get("tile", 64.0)))
	if _bg_sprite != null:
		# 区域外的世界压暗一档，让"只能在这块地里走"一眼可见
		_bg_sprite.modulate = (_bg_sprite.modulate as Color) * Color(0.55, 0.58, 0.62, 1.0)
	_build_obstacles(spec)
	_build_decor(spec, pts)


## 地域装饰层（v1.22「故地生景」）：给每关地面叠一层能"看出地方"的氛围。
## 主题取关卡 id（l1..l4）；轮回劫先给 l1 起步，切段时由 _next_wave 的地域分支覆盖。
## 纯视觉：headless 下也建（绘制调用在 headless 是空操作），保证测试口径与真机一致。
func _build_decor(spec: Dictionary, pts: PackedVector2Array) -> void:
	if _arena_decor == null:
		_arena_decor = ArenaDecor.new()
		_arena_decor.name = "ArenaDecor"
		add_child(_arena_decor)
	var level_id := String(LevelDB.level(level_index).get("id", "l1"))
	var theme_key := ArenaDecor.theme_for_id(level_id)
	# 轮回劫：首段地域由 ENDLESS_THEMES[0] 决定（正常关卡不进这个分支）
	if endless:
		var first: Dictionary = LevelDB.ENDLESS_THEMES[0]
		theme_key = ArenaDecor.theme_for_realm(String(first.get("name", "")))
	_arena_decor.setup(pts, theme_key)


## 关卡障碍物：石堆（v1.0）
##
## 位置用固定 seed 生成 —— 地形每次进都不一样的话，"记住哪块石头能卡怪"就失去意义，
## 而且玩家会觉得自己被随机害死。数量由关卡参数控制（宽地图多放几个）。
## 三条摆放规则：离出生点够远、彼此够远、整体离墙 margin 够远（不能卡在墙缝里）。
func _build_obstacles(spec: Dictionary) -> void:
	if _arena_shape == null or not _arena_shape.is_valid():
		return
	var want := int(spec.get("rocks", 0))
	if want <= 0:
		return
	# 障碍物图标家族（v1.6）：4 型 × 3 阶，共 12 张。
	# 原来只有 3 张程序化灰团，四关都长一样、也没有统一的描边和光源。
	# 尺寸用**整数倍**放大（×3）：像素风非整数放大会糊。
	var pool: Array[Dictionary] = []
	for kind in OBSTACLE_KINDS:
		for base in OBSTACLE_BASES:
			var path := "res://assets/tiles/obs_%s_%d.png" % [kind, base]
			if not ResourceLoader.exists(path):
				continue
			var t := load(path) as Texture2D
			if t != null:
				pool.append({"tex": t, "base": base})
	if pool.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 7717 + level_index * 131
	var placed: Array[Vector2] = []
	var tries := 0
	while placed.size() < want and tries < want * 30:
		tries += 1
		var p := _arena_shape.random_point(96.0, rng)
		if p.distance_to(Vector2.ZERO) < 300.0:
			continue
		var ok := true
		for q in placed:
			if p.distance_to(q) < 230.0:
				ok = false
				break
		if not ok:
			continue
		placed.append(p)
		# 尺寸分布刻意偏小：大石头太多会把通道堵住，
		# 玩家在窄段被两块巨石夹住会很难受。
		var pick: Dictionary = pool[rng.randi_range(0, pool.size() - 1)]
		if float(pick["base"]) >= 64.0 and rng.randf() < 0.55:
			pick = pool[rng.randi_range(0, pool.size() - 3)]   # 退回小/中尺寸
		var tex: Texture2D = pick["tex"]
		var disp := float(pick["base"]) * OBSTACLE_SCALE
		var ob := Obstacle.new()
		# v1.7：碰撞体按贴图不透明范围自动生成矩形（见 obstacle.gd）；
		# 这里传的半径只在贴图缺失时兜底，不再决定实际碰撞大小。
		ob.setup(tex, disp * 0.40, OBSTACLE_SCALE)
		ob.position = p
		add_child(ob)
	_obstacle_count = placed.size()


# ================= 主循环 =================

func _process(delta: float) -> void:
	if _upgrade_active or _finished or _trial_active:
		return
	elapsed_time += delta
	# 演武录（v0.9）：险境时长与峰值同屏只在这里累计一次。
	# 放在暂停/升级的提前 return 之后——那段时间内玩家没在挨打也不该被记。
	if _player != null and is_instance_valid(_player):
		var mx := float(_player.stat("max_hp"))
		RunStats.tick(delta, (float(_player.health) / mx) if mx > 0.0 else 1.0, Enemy.get_active().size())
	if _tutorial_active:
		_update_tutorial(delta)
	_update_waves(delta)
	_update_camera(delta)
	_update_shake(delta)


# ================= 波次 =================

func _start_wave(index: int) -> void:
	if index >= wave_total:
		_finish(true)
		return
	wave_index = index
	var w := LevelDB.wave(level_index, index)
	if w.is_empty():
		_finish(true)
		return

	_spawn_queue.clear()
	var spawn: Dictionary = w.get("spawn", {})
	for t in spawn:
		var n := int(spawn[t])
		for _i in range(n):
			_spawn_queue.append(String(t))
	# 洗牌：否则同类型会扎堆进场，视觉上变成"一波青蛙接着一波骷髅"
	_spawn_queue.shuffle()

	# 精英／Boss：优先进场，给玩家明确的"这波不一样"的信号
	var elite = w.get("elite", "")
	if elite is String:
		if String(elite) != "":
			_spawn_elite(String(elite), float(w.get("elite_hp", 1.0)), w)
	elif elite is Array:
		for e in (elite as Array):
			_spawn_elite(String(e), float(w.get("elite_hp", 1.0)), w)

	_batch_timer = 0.0
	_clearing_time = 0.0
	_enraged_this_wave = false
	_executed_this_wave = false
	wave_state = "spawning"

	# 轮回劫：每 5 波换一段地域，抵达瞬间记一次图鉴。
	# 首次录入时优先播"抵达"提示（它自带图鉴录入反馈），其余时候播轮次台词。
	# 两条字幕不能连播——_show_lore 共用一个节点，后一条会直接覆盖前一条。
	var realm_shown := false
	if endless and index % 5 == 0:
		var rt: Dictionary = LevelDB.ENDLESS_THEMES[(index / 5) % LevelDB.ENDLESS_THEMES.size()]
		# 地域色调直接改背景：轮回劫是四段地域反复上门，
		# 眼睛比字幕更早知道"换地方了"
		if _bg_sprite != null and is_instance_valid(_bg_sprite):
			_bg_sprite.modulate = rt.get("tint", Color(0.6, 0.55, 0.68, 1.0))
		# v1.22：地面装饰跟着换主题，换地方不只靠色调——雪垄/金砖/幽火也随之登场
		if _arena_decor != null and is_instance_valid(_arena_decor):
			_arena_decor.set_theme(ArenaDecor.theme_for_realm(String(rt.get("name", ""))))
		if GameState.unlock_codex("realm", String(rt.get("name", "?"))):
			_show_lore({
				"title": "抵达 · %s" % String(rt.get("name", "?")),
				"color": Color(0.92, 0.86, 1.0),
				"lines": ["（图鉴已录入：%s）" % String(rt.get("name", "?"))],
			})
			realm_shown = true

	if endless:
		if index == 0:
			if not realm_shown:
				_show_lore(LoreDB.endless_intro())
		else:
			_show_lore(LoreDB.endless_milestone(index))
		return

	if index == 0:
		# 挑战台词接在关卡台词后面（v1.1）。同一时刻只存在一条字幕，
		# 所以是合并而不是连播——见 LoreDB.challenge_intro 的注释。
		# 今日一签（v1.21）：签局不从链上带血进来，台词也不能说"你带着伤上路"。
		var carried := -1.0 if GameState.daily_active else GameState.challenge_hp
		var mhp := float(_player.stat("max_hp")) if _player != null else 0.0
		_show_lore(LoreDB.challenge_intro(level_index, carried, mhp))
	var ms := LoreDB.milestone(level_index, index)
	if not ms.is_empty():
		_show_lore(ms)
	elif index == wave_total - 1:
		_show_lore(LoreDB.boss_line(level_index))


func _spawn_elite(type_id: String, hp_mult: float, w: Dictionary) -> void:
	if _player == null:
		return
	var e := ENEMY_SCENE.instantiate() as Enemy
	if e == null:
		return
	var angle := randf() * TAU
	var epos := _player.global_position + Vector2(cos(angle), sin(angle)) * 560.0
	# 精英/Boss 的落点也必须落在可走区域内（v1.0）。
	# 这一处曾经漏掉：普通小兵改成区域内采样了，精英却还在用老的 560px 圆环，
	# 于是带高只有 660~860 的关卡里，垂直方向那半边角度全落在区域外——
	# 表现是 Boss 先出现在墙外、下一帧被 _stay_in_arena 硬拽回墙边，
	# 玩家看到的是"镜头外震屏、怪从墙里挤出来"。
	if _arena_shape != null and _arena_shape.is_valid():
		epos = _arena_shape.spawn_point(_player.global_position, 380.0, 640.0, 40.0)
	e.global_position = epos
	e.setup(type_id, hp_mult * ENEMY_HP_MULT * _trial_hp,
		float(w.get("dmg", 1.0)) * _trial_dmg, float(w.get("spd", 1.0)) * _trial_spd)
	e.died.connect(_on_elite_died)
	# Boss 二阶段台词（v1.12）。精英不会发这个信号，连接是空的也无害——
	# 比"先判断是不是 Boss 再连接"少一处可能漏接的分支。
	e.phase2_started.connect(_on_boss_phase2)
	add_child(e)
	add_shake(0.5, 16.0)
	Sfx.play_burst()
	if _pool != null and _pool.has_method("spawn_fx"):
		_pool.spawn_fx("elite", epos)
	GameState.unlock_codex("enemy", type_id)


func _on_elite_died(_e: Enemy) -> void:
	boss_killed += 1


## Boss 半血转阶段时补一句台词（v1.12）。
##
## 只在正式关卡播：轮回劫第 20/40/60 波也会出 Boss，但那时 level_index 指的是
## 当前地域（0–3 循环），拿它去查台词会随机配上"别的关卡"的话，
## 比不说话更糟。所以 here 用 endless 直接短路。
func _on_boss_phase2(_style: String) -> void:
	if endless:
		return
	var data := LoreDB.phase2_line(level_index)
	if data.is_empty():
		return
	_show_lore(data)
	add_shake(0.6, 20.0)


func _update_waves(delta: float) -> void:
	match wave_state:
		"spawning":
			_batch_timer -= delta
			if _batch_timer > 0.0:
				return
			_batch_timer = LevelDB.batch_gap(level_index, wave_index)
			var room := mini(LevelDB.batch_size(level_index, wave_index), MAX_ENEMIES - Enemy.get_active().size())
			for _i in range(room):
				if _spawn_queue.is_empty():
					break
				_spawn_enemy(_spawn_queue.pop_front())
			if _spawn_queue.is_empty():
				wave_state = "clearing"
		"clearing":
			_clearing_time += delta
			var left := Enemy.get_active().size()
			if left == 0:
				_on_wave_cleared()
			elif _clearing_time >= ENRAGE_AFTER and (left <= ENRAGE_LEFT or _clearing_time >= EXECUTE_AFTER):
				# 残兵少、或已经拖得够久（不管剩几只）都进入收尾流程
				_enrage_remaining()
				if _clearing_time >= EXECUTE_AFTER:
					_execute_remaining()
		"intermission":
			_intermission -= delta
			if _intermission <= 0.0:
				_start_wave(wave_index + 1)


## 收尾兜底：清场拖太久时让残兵狂躁，避免"最后一只打不死 → 波次永远不推进"。
## 只对少数残兵生效（ENRAGE_LEFT），满屏敌人时不会误触发。
func _enrage_remaining() -> void:
	if _enraged_this_wave:
		return
	_enraged_this_wave = true
	for e in Enemy.get_active():
		if e != null and is_instance_valid(e) and not e.is_dead:
			e.apply_enrage()


## 最后一道保险：给残兵挂持续伤害，确保它们一定会死。
## apply_dot 只调用一次（内部每 0.25 秒结算一次），不能每帧刷——
## 每帧调用会把 _dot_tick 反复清零，导致每帧都结算一次伤害。
func _execute_remaining() -> void:
	if _executed_this_wave:
		return
	_executed_this_wave = true
	for e in Enemy.get_active():
		if e == null or not is_instance_valid(e) or e.is_dead:
			continue
		var frac := EXECUTE_FRAC_NORMAL
		if e.is_boss:
			frac = EXECUTE_FRAC_BOSS
		elif e.is_elite:
			frac = EXECUTE_FRAC_ELITE
		# ⚠️ 这里曾经把 apply_dot 拼成 aapply_dot：动态调用不会在解析期报错，
		# 只会在真正触发"决断"时打一行 invalid call 然后什么都不做——
		# 也就是说这道"保证波次一定能推进"的最后保险从上线起就没生效过。
		# 由 balance_sim 的日志里那条 main.gd:252 的调用栈暴露出来的。
		e.apply_dot(e.max_health * frac, 60.0)


func _on_wave_cleared() -> void:
	var reached_last := wave_index >= wave_total - 1
	if reached_last and not endless:
		_finish(true)
		return
	# 轮回劫没有"最后一波"，只有玩家倒下。这里给节奏奖励：
	# 每清完 5 波发一次「轮回祝福」，让长局不至于变成纯消耗战。
	if endless and (wave_index + 1) % 5 == 0:
		_maybe_open_trial()
	wave_state = "intermission"
	_intermission = LevelDB.intermission(level_index, wave_index)
	Sfx.play_levelup()
	# 波次清空的即时反馈：彩带打在玩家身上，让"这一波结束了"有个落点
	if _pool != null and _pool.has_method("spawn_fx") and _player != null:
		_pool.spawn_fx("wave", _player.global_position)


## 轮回劫 · 劫数（v1.15）：每 5 波一次三选一，取代原来的"随机祝福"。
##
## 为什么换掉随机祝福：随机发放让长局变成纯消耗战——玩家没有一次决策，
## "撑到第几波"只由运气和手法决定；而构筑在二三十波就吃满上限，
## 之后只是挨打。三选一把每一段轮回变成一次下注：赌得越狠，单一路径越尖，
## 收益与风险的配比由玩家自己定。三张里保底一张纯祝福——
## 不想赌的人永远有地方站，这也是 headless 自动口径选它的原因。
##
## 为什么仍然必须有这份成长（原注释保留）：无尽模式的压力曲线注定会追上玩家，
## 而玩家的构筑在上限就位之后就不再成长——没有外部注入的成长，
## 到达波数会被"构筑上限"钉死，再怎么操作也只能多撑一两波。
## 每 5 波一份正是为了把"手法的上限"和"构筑的上限"重新拉开。
func _maybe_open_trial() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if trials_auto:
		# 自动口径 = 保底卡轮转（确定性）。模拟与回归测试因此永远测到
		# "不赌"的下限曲线，改动前后的对比不会被抽卡运气污染。
		var auto := TrialDB.auto_pick(trials.size())
		if auto != "":
			apply_trial(auto)
		return
	if _trial_active or _finished or _upgrade_active or _paused_menu:
		return
	_trial_active = true
	_set_paused(true)
	var sel := CanvasLayer.new()
	sel.set_script(TRIAL_SELECT_SCRIPT)
	add_child(sel)
	# 用字符串名连接：sel 的静态类型是 CanvasLayer，直接写 sel.chose
	# 会被判"访问不存在的属性"（与 _show_weapon_choose 同一套写法）。
	sel.connect("chose", _on_trial_chosen)
	# 第三个参数是本局已押的劫数（v1.16）：三择面板把它显示成一行备忘。
	# trials 传的是复制品——面板只读，但传引用意味着"面板现在握着 run 的内部账本"，
	# 以后谁在面板里 append 一下就会污染结算账单。
	sel.call("open_choices", TrialDB.roll(_trial_rng, 3), trials.size() + 1, trials.duplicate())


func _on_trial_chosen(id: String) -> void:
	# 面板自毁：只找带 open_choices 的 CanvasLayer，不误伤字幕/HUD。
	for c in get_children():
		if c is CanvasLayer and c.has_method("open_choices"):
			c.queue_free()
	_trial_active = false
	_set_paused(false)
	apply_trial(id)
	# 选卡瞬间可能攒着升级没弹（升级与劫数两套面板都靠暂停互斥，
	# 不能同时开）。延迟一帧再补，绕开"拆树中途 add_child"的引擎限制
	# ——连续升级那处已经踩过同一个坑，见 _on_upgrade_closed 的注释。
	_maybe_open_upgrade.call_deferred()


## 施加一条劫数。单独成函数是因为它有三个调用方：
## 面板回调、headless 自动口径、以及 content_test 的直接断言。
func apply_trial(id: String) -> void:
	if not TrialDB.exists(id):
		return
	trials.append(id)
	var t := TrialDB.get_trial(id)
	var healed := 0.0
	if _player != null and is_instance_valid(_player):
		healed = TrialDB.apply_to_player(_player, id)
	_refresh_trial_mods()
	var lines: Array = [String(t.get("boon", ""))]
	var cost := String(t.get("cost", ""))
	if cost != "":
		lines.append("代价 · " + cost)
	if healed >= 1.0:
		lines.append("（回复 %d 点生命）" % int(round(healed)))
	# 押注反应（v1.17）：赌注卡追加师父的一句话——提醒玩家"这是你自己选的"。
	# 纯祝福没有反应（白拿的东西不需要评点）；headless 自动口径只选保底卡，
	# 所以平衡模拟的字幕流不会被这句话污染。
	var react := LoreDB.trial_react(id)
	if react != "":
		lines.append(react)
	_show_lore({
		"title": "劫数 · %s" % String(t.get("name", id)),
		"color": t.get("color", Color(1.0, 0.9, 0.6)),
		"lines": lines,
	})
	Sfx.play_bond_ready()
	# 图鉴（v1.15）：选过的劫数录入"劫数"一栏。
	# unlock_codex 对已录入项不写盘，重复选同一条不会反复 IO。
	GameState.unlock_codex("trial", id)


## 劫数改完后重算敌人侧系数。刷怪是每波几十次的调用，
## 系数必须缓存成三个浮点数，不能每刷一只都去遍历劫数表。
func _refresh_trial_mods() -> void:
	var m := TrialDB.enemy_mods(trials)
	_trial_hp = float(m.get("hp", 1.0))
	_trial_dmg = float(m.get("dmg", 1.0))
	_trial_spd = float(m.get("spd", 1.0))


func _spawn_enemy(type: String) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var e := ENEMY_SCENE.instantiate() as Enemy
	if e == null:
		return
	var w := LevelDB.wave(level_index, wave_index)
	# 刷怪点（v1.0）：以前是玩家周围 760px 的圆环上随机，
	# 带宽区域上这么做会导致绝大多数角度落在带外、钳制后又全堆在上下墙边。
	# 改成在区域包围盒内采样 + 距离窗口，宽带上自然就是"从左右两端涌过来"。
	var pos: Vector2
	if _arena_shape != null and _arena_shape.is_valid():
		pos = _arena_shape.spawn_point(_player.global_position, SPAWN_MIN_DIST, SPAWN_DISTANCE, 24.0)
	else:
		var angle := randf() * TAU
		pos = _player.global_position + Vector2(cos(angle), sin(angle)) \
			* randf_range(SPAWN_DISTANCE * 0.8, SPAWN_DISTANCE)
	e.global_position = pos
	e.setup(type, float(w.get("hp", 1.0)) * ENEMY_HP_MULT * _trial_hp,
		float(w.get("dmg", 1.0)) * _trial_dmg, float(w.get("spd", 1.0)) * _trial_spd)
	add_child(e)
	# 图鉴：见过的敌人自动录入。unlock_codex 对已录入项不写盘，
	# 所以这条调用在后期几乎零开销（每局每种只有第一次触发 IO）。
	GameState.unlock_codex("enemy", type)


## 本波是否已全部进场。HUD 用它区分"还在出怪"和"只剩残兵"。
func all_spawned() -> bool:
	return wave_state != "spawning"


func remaining_this_wave() -> int:
	return Enemy.get_active().size() + _spawn_queue.size()


# ================= 外部调用接口 =================

## type_id 由召唤者指定（搜捕队长召煞卒，执法校尉召执法卫）。
## 援军血量打七折：它们是"干扰项"而不是第二波压力，不能让清援军比压本体更久。
## 移速倍率固定 1.0 —— 援军是就地冒出来的，不该继承本波的加压移速。
func spawn_minions(pos: Vector2, count: int, type_id: String = "grunt") -> void:
	var w := LevelDB.wave(level_index, wave_index)
	for _i in range(count):
		var e := ENEMY_SCENE.instantiate() as Enemy
		var a := randf() * TAU
		var p := pos + Vector2(cos(a), sin(a)) * randf_range(40.0, 110.0)
		# 援军就地冒出来，但也不能冒到墙外/坑里
		if _arena_shape != null and _arena_shape.is_valid():
			p = _arena_shape.clamp_point(p, 20.0)
		e.global_position = p
		e.setup(type_id, float(w.get("hp", 1.0)) * 0.7 * ENEMY_HP_MULT * _trial_hp,
			float(w.get("dmg", 1.0)) * _trial_dmg, 1.0)
		add_child(e)


func spawn_dash_trail(pos: Vector2) -> void:
	if _pool != null and _pool.has_method("spawn_burst"):
		_pool.spawn_burst(pos, Color(0.7, 0.85, 1.0, 0.7), 8, 120.0, 0.24)
	if _pool != null and _pool.has_method("spawn_fx"):
		_pool.spawn_fx("dash", pos)


func add_shake(duration: float, strength: float) -> void:
	# 设置项：关掉屏幕震动后完全不抖，缓解 3D 眩晕
	if not GameState.get_setting("shake"):
		return
	_shake_time = maxf(_shake_time, duration)
	_shake_strength = maxf(_shake_strength, strength)


# ================= 挑战（v1.0）=================

## 单命：把上一关结束时剩下的血带进这一关。
##
## 顺序很关键——必须等 HUD 与属性初始化完（recalc_stats 之后）再写 health，
## 否则 max_hp 还是默认值，血量会被钳到一个错误的数上。
func _apply_carried_hp() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if endless:
		# 轮回劫本来就是一次性长局，没有"下一关"，不吃也不改跨关血量。
		# ⚠️ 这里曾经写过 carry_hp(-1.0) —— 那会把主线的跨关血量清零：
		# 打完第一关剩 42 血，去玩一把轮回劫再回来，第二关就满血了。
		# 换个模式不该偷偷修好你的伤。
		return
	var max_hp := float(_player.stat("max_hp"))
	# 今日一签（v1.21）：签局是"独立的一天"，不接主线那条命。
	#
	# v1.19 只挡了"写通关"与"写武志"，忘了挡这里——于是链走到第三关的人
	# 顺手点了今天一签，开局就拿链的血和构筑打一局白嫖，死了更是整趟归零
	# （_settle_challenge 的死亡分支会 wipe + 清币 + 写 wiped_once）。
	# daily_test §4 把这三条路（吃血 / 推链 / 清链）逐条钉住了。
	if GameState.daily_active:
		_player.health = max_hp
		_player.health_changed.emit(max_hp, max_hp)
		_start_hp_pct = 1.0
		return
	# 开局处境要在这里采下来（v1.1）：_settle_challenge 会在结算时改写
	# challenge_hp，等到那时再读，拿到的就是"下一关的血"了。
	_carried_in = GameState.challenge_hp > 0.0
	if GameState.challenge_hp > 0.0:
		_player.health = clampf(GameState.challenge_hp, 1.0, max_hp)
		_player.health_changed.emit(_player.health, max_hp)
	else:
		_player.health = max_hp
		_player.health_changed.emit(max_hp, max_hp)
	_start_hp_pct = _player.health / maxf(max_hp, 1.0)


## 一局结束时的挑战结算：赢了带走血，死了清空。
func _settle_challenge(won: bool) -> void:
	# 轮回劫不属于"挑战"：它本身就是一个独立长局，有自己的排行榜，
	# 赢了也带不到下一关。硬套单命/清零规则会把它变成一个纯粹赔钱的模式。
	if endless:
		return
	# 今日一签（v1.21）：签局同样不属于"挑战"，而且**两边都不能动**——
	# 赢了不该把签局的残血与构筑写进链（等于用今天的运气偷下一关），
	# 死了更不该清算主线的链（第 4 条断言就是压这个）。
	# 签局与主线的关系就一句话：进来打一局，不碰那条命。
	if GameState.daily_active:
		return
	var lv_now: int = (level_index + 1) if level_index >= 0 else 0
	if won:
		if level_index >= LevelDB.level_count() - 1:
			# 终章通关 = 这一趟走完了。
			#
			# ⚠️ 这里必须收尾：不收的话 challenge_hp 还留着终章剩下的血，
			# 玩家回主菜单再开第一关会**带着终章的伤开局**，
			# 而 challenge_level 停在 4，「起行」那句台词也永远不再播——
			# 新的一趟看起来像上一趟的续集。
			#
			# 收尾的方式是 wipe（技能点 / 解锁 / 香蕉一并清空）而不是保留：
			# 保留会让下一趟带着整套构筑开局，"每一趟都得重新构建"这条
			# 在通关一次之后就失效了。香蕉币**不清**——那是死亡的惩罚，
			# 通关是奖励，钱得留下。
			GameState.wipe_challenge()
		else:
			if _player != null and is_instance_valid(_player):
				GameState.carry_hp(float(_player.health))
				# v1.4：构筑也带到下一关（用户要求"能力不清除，数值保留"）。
				# 注意终章那条分支走的是 wipe，不带——一趟走完就该重新开始。
				GameState.carry_build(_player.owned, _player.level)
			GameState.challenge_level = maxi(GameState.challenge_level, lv_now)
		GameState.record_challenge(lv_now, int(_player.kill_count) if _player != null else 0)
	else:
		# 死亡：技能点 / 解锁卡牌 / 香蕉 / 香蕉币全清。
		# 挑战纪录要**先记再清**，它是唯一留下的东西。
		GameState.record_challenge(lv_now, int(_player.kill_count) if _player != null else 0)
		GameState.wipe_challenge()
		GameState.coins = 0
		# 修行录「从头再来」读这个标记：被清算过一次，还能再通关一次才算数。
		# 必须在这里写——wipe 之后就再没有"这一趟"的痕迹了。
		GameState.set_flag("wiped_once", true)
		GameState.save_game()


# ================= 相机 =================

func _update_camera(delta: float) -> void:
	if _camera == null or _player == null or not is_instance_valid(_player):
		return
	var want := _camera.global_position.lerp(_player.global_position, 1.0 - exp(-9.0 * delta))
	# 镜头不能越过可走区域（v1.0）。带边界关卡里这是必须的：
	# 玩家贴着左墙走时，不钳制就会露出半屏区域外的黑底，一眼看出地图有边。
	want = _clamp_camera(want)
	_camera.global_position = want


## 把镜头中心钳到"视口仍然覆盖在区域内"的位置。
##
## 当区域比视口还小时（上下只有 800px、视口高 533px，勉强够），
## 该轴无法钳制就直接居中——否则玩家上下走时画面会来回弹。
func _clamp_camera(p: Vector2) -> Vector2:
	if _arena_shape == null or not _arena_shape.is_valid():
		return p
	if _camera != null:
		var vs := get_viewport_rect().size
		_cam_half = Vector2(vs.x / (2.0 * maxf(_camera.zoom.x, 0.01)),
			vs.y / (2.0 * maxf(_camera.zoom.y, 0.01)))
	var b := _arena_shape.bounds()
	var out := p
	if b.size.x > _cam_half.x * 2.0:
		out.x = clampf(p.x, b.position.x + _cam_half.x, b.end.x - _cam_half.x)
	else:
		out.x = b.get_center().x
	if b.size.y > _cam_half.y * 2.0:
		out.y = clampf(p.y, b.position.y + _cam_half.y, b.end.y - _cam_half.y)
	else:
		out.y = b.get_center().y
	return out


func _update_shake(delta: float) -> void:
	if _camera == null:
		return
	if _shake_time <= 0.0:
		_camera.offset = Vector2.ZERO
		return
	_shake_time -= delta
	var falloff := clampf(_shake_time / 0.5, 0.0, 1.0)
	_camera.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake_strength * falloff


# ================= 新手引导 =================

func _update_tutorial(delta: float) -> void:
	_tutorial_time += delta
	var steps := _tutorial_steps()
	# 用 while 而不是 if：一条一帧的写法在掉帧（或测试里一次性推进 30 秒）时
	# 会把"该播的"拖成"每帧播一条"，而字幕共用一个节点，
	# 后一条会顶掉前一条——结果变成只看见最后一条。到点的全部播掉。
	while _tutorial_timed < steps.size():
		var s: Dictionary = steps[_tutorial_timed]
		if _tutorial_time < float(s.get("at", 0.0)):
			break
		_show_lore(s)
		_tutorial_timed += 1
	# "煞意满了按 E"这条必须等真的满了才说——
	# 玩家没看见那根条子涨满就被塞一句操作说明，等于没说。
	if not _tutorial_will and _player != null and is_instance_valid(_player):
		if float(_player.will) >= 100.0:
			_tutorial_will = true
			_show_lore(TUTORIAL_WILL_FULL_TOUCH if _tutorial_touch else TUTORIAL_WILL_FULL)
	_maybe_finish_tutorial()


## 按设备选引导文案表（键盘版 / 触屏版，节奏完全一致）
func _tutorial_steps() -> Array[Dictionary]:
	return TUTORIAL_STEPS_TOUCH if _tutorial_touch else TUTORIAL_STEPS


## 四条都播完才算看完。中途死了 / 退了就当作没看过，下次还播。
func _maybe_finish_tutorial() -> void:
	if not _tutorial_active:
		return
	if _tutorial_timed < _tutorial_steps().size() or not _tutorial_will or not _tutorial_upgrade:
		return
	_tutorial_active = false
	GameState.set_flag("tutorial_done", true)


# ================= 剧情字幕 =================

## 字幕只是"氛围层"：不暂停、不抢输入，播完自己销毁。
## 同一时刻只保留一条，新章节直接覆盖旧内容并重置计时。
func _show_lore(data: Dictionary) -> void:
	if data.is_empty():
		return
	if _lore_node == null or not is_instance_valid(_lore_node):
		_lore_node = LORE_SCENE.instantiate() as CanvasLayer
		if _lore_node == null:
			return
		add_child(_lore_node)
	_lore_node.play(data)


# ================= 升级 / 结算 / 暂停 =================

func _on_player_level_up(_new_level: int) -> void:
	# 技能点（v1.0）：升级就是产出，只能拿去商城解锁卡牌。
	# 放在这里而不是 player 里，是因为它同时要照顾"这一局是挑战还是模拟"：
	# headless 下 unlock_gate 已经关掉，加点也只是内存数字，不会写盘。
	GameState.add_skill_points(GameState.skill_per_level)
	_maybe_open_upgrade()


func _maybe_open_upgrade() -> void:
	# _trial_active 也要挡：劫数面板和升级面板都靠 tree.paused 互斥，
	# 两个同时开会让"谁后置 false"决定全局暂停态，表现是面板叠面板。
	if _upgrade_active or _finished or _trial_active:
		return
	if _player == null or _player.pending_levelups <= 0:
		return
	_player.pending_levelups -= 1
	_upgrade_active = true
	_set_paused(true)
	var screen := UPGRADE_SCENE.instantiate() as CanvasLayer
	screen.set("player_ref", _player)
	screen.set("arena_ref", self)
	add_child(screen)
	screen.tree_exited.connect(_on_upgrade_closed)


func _on_upgrade_closed() -> void:
	_upgrade_active = false
	# 一次拾取可能连升多级，这里继续弹出下一张。
	#
	# 必须延迟到下一帧再处理，不能直接在这里 add_child：
	# tree_exited 触发时父节点仍处在"拆除子节点"的流程中，立刻 add_child 会被
	# 引擎拒绝并打印 "Parent node is busy setting up children, add_child() failed"
	# ——表现是连续升级时第二张卡弹不出来，而游戏已经恢复运行，玩家直接被围死。
	if is_inside_tree():
		_continue_upgrades.call_deferred()


## 延迟一帧后决定：还有 pending 就再弹一张，没有才真正解除暂停。
## 中途不能先把 paused 置回 false——否则连升多级会漏进一帧正常运行，
## 玩家在看不见的升级间隙里白白挨打。
func _continue_upgrades() -> void:
	if _player != null and _player.pending_levelups > 0:
		_maybe_open_upgrade()
		return
	# 连升多级时可能一口气拿了两件通灵：等全部结算完再统一播，
	# 否则第二张卡的字幕会把第一张的内容顶掉。
	var lore_shown := _play_pending_evolve_lore()
	# 引导的"升级三选一"这一条只在没有通灵字幕要播时才插进来——
	# 字幕共用一个节点，硬插会把刚通灵的兵器志顶掉。
	if _tutorial_active and not _tutorial_upgrade and not lore_shown:
		_tutorial_upgrade = true
		_show_lore(TUTORIAL_UPGRADE_TOUCH if _tutorial_touch else TUTORIAL_UPGRADE)
		_maybe_finish_tutorial()
	if is_inside_tree():
		var tree := get_tree()
		if tree != null:
			tree.paused = false


## 兵器通灵的字幕与图鉴录入（v0.7）。
##
## 放在这里而不是 apply_upgrade 里，有两个原因：
##   1. 通灵卡是在**暂停的升级界面**里选的，那时刚 add_child 完的剧情浮层
##      会被同一帧的界面拆除流程带走，字幕根本看不见；
##   2. 图鉴要求"见到那一刻就记"——玩家可能在通灵后立刻中途退出，
##      而结算补录（_sync_codex_from_owned）只在正常结束时走。
##
## 返回是否真的播了一条字幕（调用方据此决定能不能插别的字幕）。
## _evolves_seen 保证同一件兵器在一局里只播一次。
func _play_pending_evolve_lore() -> bool:
	if _player == null:
		return false
	var shown := false
	for wid in _player.evolved_weapons():
		if _evolves_seen.has(wid):
			continue
		_evolves_seen.append(wid)
		GameState.unlock_codex("awaken", wid)
		var data: Dictionary = LoreDB.evolve_lore(wid)
		if not data.is_empty():
			_show_lore(data)
			shown = true
	return shown


func _on_player_died() -> void:
	_finish(false)


## 血量清零的瞬间：停刷 + 清场。
## 死亡动画还要播约 0.4s，这期间不能让怪继续围着打，
## 也不能清完又被刷怪计时补一批出来，所以 wave_state 先置 done。
func _on_player_death_started() -> void:
	wave_state = "done"
	_spawn_queue.clear()
	_clear_all_enemies()


## 把场上所有敌人与敌方弹幕一次性清掉。
## 逐个给一团爆散特效再从 Enemy._active 里退场（queue_free 会走 _exit_tree 注销），
## 否则静态注册表会留着死引用的计数，波次判定跟着一起错。
func _clear_all_enemies() -> void:
	var pool := get_tree().get_first_node_in_group("effect_pool")
	for e in Enemy.get_active().duplicate():
		if e == null or not is_instance_valid(e):
			continue
		if pool != null:
			pool.spawn_burst(e.global_position, Color(1.0, 0.72, 0.42, 1.0), 6, 110.0, 0.28)
		e.queue_free()
	for p in get_tree().get_nodes_in_group("enemy_projectile"):
		if p != null and is_instance_valid(p):
			p.queue_free()


func _finish(won: bool) -> void:
	if _finished:
		return
	_finished = true
	wave_state = "done"
	# 结算页不该还放着战斗音乐；淡出 0.35 秒，避免一刀切断。
	Music.stop(true)
	_set_paused(true)
	# 今日一签（v1.19）：签局**不算通关**。
	# 签文会给好处（移速、伤害、回血），拿它去打关卡的"通关率"是作弊——
	# 所以 mark_cleared 与武志的 record_run 都跳过，只记当天的签成绩。
	# 修行录照常判定（它读的是本局成绩单，那确实发生了）。
	var daily_run := GameState.daily_active
	# v1.21：「本局是一次**计入关卡进度**的通关」——正式关卡、非轮回劫、非签局。
	# 这一条判据以前是散在各处的 `won and not endless`，签局上线后有两处漏了。
	# 现在只在这里算一次，往下传（mark_cleared / 兵器通关记账 / 修行录 ctx）。
	var official_clear := won and not endless and not daily_run
	if official_clear:
		LevelDB.mark_cleared(level_index)
	if won:
		Sfx.play_win()
	var kills: int = _player.kill_count if _player != null else 0
	var lv: int = _player.level if _player != null else 1
	var reached: int = wave_index + 1 if won else wave_index
	# 玄阴气环缘的香蕉币加成走玩家属性，必须在 player 还在的时候取出来传进结算
	var coin_mult: float = float(_player.stat("coin_mult")) if _player != null else 1.0
	# 轮回劫永远不可能"通关"，reached 就是清完的波数（失败时也是它）
	var endless_summary: Dictionary = {}
	if endless:
		endless_summary = GameState.record_endless(reached, elapsed_time, kills, lv)
	var reward := GameState.finish_run(elapsed_time, kills, lv, won, coin_mult)
	_settle_challenge(won)
	# 轮回劫永远不会"通关"，拿不到那 150 的通关奖励，
	# 因此按波数与击杀额外折算一份，否则打无尽的收益会明显低于打正式关卡，
	# 玩家自然就不来了。
	if endless:
		var bonus := int(float(kills) * 0.25 + float(reached) * 6.0)
		GameState.add_coins(bonus)
		reward += bonus
	_sync_codex_from_owned()
	# 修行录（v0.8）放在图鉴补录**之后**：
	# 「妖物志」这类条目读的是图鉴完成度，_sync_codex_from_owned 本局刚补录的
	# 条目必须已经落进 GameState，否则玩家明明见满了妖物却拿不到这条道行。
	# 武志必须在修行录**之前**结算：修行录里有三条读的是"本局破了几项纪录"，
	# 而那个数只有 record_run 算得出来。顺序反了它们会永远差一局。
	# 结局（v1.16）必须在快照**之前**写进 RunStats：判语读快照里的
	# died / progress 来区分「打赢了」和「半路倒了」。
	# 轮回劫的 wave_total 是 0（没有终点），set_outcome 内部会给 progress=-1，
	# 于是无尽的死亡不会被念成"半路折了"——那个模式本来就只有死这一种结局。
	RunStats.set_outcome(not won, reached, wave_total)
	var snap := RunStats.snapshot()
	# 今日一签（v1.19）：签局不进武志。
	# 武志记的是"这一关你自己能打到什么程度"，而签局带着当天的额外运气——
	# 让签运去刷个人最佳，等于把纪录变成"等一支上上签"。
	# 传空字典进去，_evaluate_deeds 里那三条武志道行取默认值、不会误点亮。
	var rec: Dictionary = {}
	if not daily_run:
		rec = GameState.record_run(level_index, snap, won, reached, elapsed_time)
	var daily_summary: Dictionary = {}
	if daily_run:
		daily_summary = GameState.record_daily(won, reached)
	var new_deeds := _evaluate_deeds(won, reached, kills, lv, rec, snap, official_clear)
	for did in new_deeds:
		reward += DeedDB.reward_of(did)
	var screen := RESULT_SCENE.instantiate() as CanvasLayer
	screen.set("won", won)
	screen.set("survive_time", elapsed_time)
	screen.set("kills", kills)
	screen.set("level", lv)
	screen.set("reward", reward)
	screen.set("boss_killed", boss_killed)
	screen.set("level_index", level_index)
	screen.set("wave_reached", reached)
	screen.set("wave_total", wave_total)
	screen.set("owned", (_player.owned.duplicate() if _player != null else {}))
	screen.set("endless_summary", endless_summary)
	screen.set("trials", trials.duplicate())
	screen.set("new_deeds", new_deeds)
	screen.set("review", snap)
	screen.set("record", rec)
	# 今日一签（v1.19）：结算是唯一能告诉玩家"今天这一签求成什么样"的地方。
	screen.set("daily", daily_summary)
	screen.set("daily_sign_id", GameState.daily_sign_id)
	# v1.21：模式标记单独传。结算页以前靠 `daily.is_empty()` 反推"是不是签局"，
	# 那是拿记账结果的形状当模式标记用（见 result_screen.is_daily 的注释）。
	screen.set("is_daily", daily_run)
	add_child(screen)


## 拿本局成绩单去比对修行录，返回**本局新解锁**的道行 id。
##
## 判定本身是纯函数（DeedDB.evaluate 只读不写），写盘只在
## GameState.unlock_deed() 里发生——这样 content_test 能用假成绩单
## 直接断言每条分支，不必真的打完一局。
##
## 香蕉币在 unlock_deed 内部已经加过，这里只负责把数字累加到 reward
## （结算页显示的那个"本局共获得"）。
## rec 是武志结果（headless 下为空字典），snap 是演武录成绩单。
## 两者都要传进来：修行录里那三条武志条目读的是"跨局进步"与"本局是否干净"，
## 这两个量分别在武志与演武录里，缺一个就判不了。
## official_clear（v1.21）是"本局是否计入关卡进度"的唯一口径（见 _finish），
## 修行录里所有"通关了某一关"的条目都读它——
## 以前它们直接读 won，签局带着当天的运气也能点亮「九般兵器」那类长线条目。
func _evaluate_deeds(won: bool, reached: int, kills: int, lv: int,
		rec: Dictionary, snap: Dictionary, official_clear: bool) -> Array[String]:
	var evolved: Array[String] = []
	if _player != null and is_instance_valid(_player):
		for wid in _player.evolved_weapons():
			evolved.append(String(wid))
	# v1.14：单兵器法则把"兵器多样性"从局内挤到了局间——
	# 修行录「九般兵器」读的是"几把不同的兵器各自通过关"，这里负责记账。
	# 只认正式关卡的胜利：轮回劫没有"通关"这回事，签局同样不算
	# （v1.21 补：以前这里漏了签局，三趟签局 L1 就能点亮「九般兵器」）。
	if official_clear and GameState.chosen_weapon != "":
		GameState.set_flag("weapon_clear_" + GameState.chosen_weapon, true)
	var vd := RunStats.verdicts(snap)
	var ctx := {
		"won": won,
		"endless": endless,
		"level_index": level_index,
		"wave_reached": reached,
		"wave_total": wave_total,
		"kills": kills,
		"level": lv,
		"time": elapsed_time,
		"boss_killed": boss_killed,
		"owned": (_player.owned.duplicate() if _player != null else {}),
		"evolved": evolved,
		# 武志（v0.10）：同一关挑战过几趟、本局刷新了几项个人最佳。
		# rec 为空（headless）时一律取默认值，三条武志道行不会在模拟里被点亮。
		"runs": int(rec.get("runs", 0)),
		"broken": (rec.get("broken", []) as Array).size(),
		# 判语只有一条且是 "clean" 才算"挑不出毛病"
		"clean": vd.size() == 1 and String(vd[0]) == "clean",
		# 挑战（v1.1）：这一关是不是带着伤开的、开局还剩多少血
		"carried": _carried_in,
		"start_hp_pct": _start_hp_pct,
		# 劫数（v1.16）：本局在轮回劫押过的 id 列表。正式关卡恒为空数组，
		# 四条"押了 N 道"的道行因此只在轮回劫里成立。
		# 复制一份而不是直接给引用：结算页那边也会拿 trials.duplicate()，
		# 两处一旦共享同一个数组，将来谁 append 一下都会串味。
		"trials": trials.duplicate(),
		# 今日一签（v1.19）：签局独有的三个量。
		#   daily      —— 本局是不是签局（正式关卡 / 轮回劫恒为 false）
		#   daily_streak —— 截至本局的连续求签天数（含今天）
		# 「求签」只要求过就算（哪怕当场死了），「上上签」才要求通关。
		"daily": GameState.daily_active,
		"daily_streak": GameState.daily_streak,
		# v1.21：签局**不计入关卡进度**。修行录里所有"通关了某一关"的条目
		# 都读它而不是 won——签文本来就会白给好处，让它去点亮
		# 「九般兵器」「一器通神」这类长线条目，等于用运气换进度。
		"official_clear": official_clear,
	}
	var out: Array[String] = []
	for did in DeedDB.satisfied(ctx):
		if GameState.unlock_deed(did):
			out.append(did)
	return out


## 把本局持有的武器 / 被动录进图鉴。
## 放在结算而不是每次拿卡时，是因为 _maybe_open_upgrade 里 player 的实例
## 正处于久被 pause 的窗口；结算处 owned 已稳定，一次遍历即可。
func _sync_codex_from_owned() -> void:
	if _player == null:
		return
	for key in _player.owned:
		var id := String(key)
		if id.begins_with("w_"):
			GameState.unlock_codex("weapon", id.substr(2))
		elif id.begins_with("e_"):
			GameState.unlock_codex("awaken", id.substr(2))
		else:
			# 剩下的都当被动处理：图鉴里没有对应条目时 unlock_codex 会自然记一条
			# 无关的键，但 owned 里只可能出现 w_ / e_ / 被动三类，所以这里不必再多一层判断
			GameState.unlock_codex("passive", id)


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
			_open_pause()


## 把触屏暂停键接到本局的 _open_pause。
## 只连一次：同一进程里反复进关（测试 / 连打）会重复建 arena 节点，
## 重复 connect 会直接报 "Signal already connected" 并中断 _ready。
func _wire_touch_pause() -> void:
	var tp := get_node_or_null("/root/TouchControls")
	if tp == null or not tp.has_signal("pause_requested"):
		return
	if not tp.pause_requested.is_connected(_open_pause):
		tp.pause_requested.connect(_open_pause)


func _open_pause() -> void:
	if _finished or _upgrade_active or _paused_menu or _trial_active:
		return
	_paused_menu = true
	_set_paused(true)
	var menu := PAUSE_SCENE.instantiate() as CanvasLayer
	menu.set("arena_ref", self)
	add_child(menu)
	menu.tree_exited.connect(func() -> void:
		_paused_menu = false
		_set_paused(false)
	)


## 统一暂停开关：退出游戏时节点可能已被移出场景树，
## 此时调用 get_tree() 本身就会打印 "Parameter data.tree is null"，
## 光判空返回值拦不住，必须先用 is_inside_tree() 挡一道。
func _set_paused(value: bool) -> void:
	if not is_inside_tree():
		return
	var tree := get_tree()
	if tree != null:
		tree.paused = value
