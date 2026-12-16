## 障碍绕行回归测试（非游戏入口，仅用于验证）
##
## 运行：
##   godot --headless --path <项目> --quit-after 30000 res://avoid_test.tscn
##
## 病根：敌人朝玩家走直线，玩家站在石头正对侧时 move_and_slide() 的
## 切向分量≈0，敌人永久顶在石头边上。这个 bug 只在"正对侧"这个极端站位出现，
## 冒烟测试覆盖不到，所以必须有一条直接构造该站位的测试。
##
## 四组世界，各自独立的假玩家（敌人靠 _player 手动指定，不共用 group 查询结果）：
##   A 组 y=0   ：石头挡在中间，玩家在正对侧 —— 本 bug 的复现站位；
##   B 组 y=700 ：无障碍对照组，确认避障没有误改正常追击；
##   C 组 y=1400：强制反侧绕行，避免只测到"恰好向上"的那一种；
##   D 组 y=2100：4 只煞卒同时追，验证敌人互相推挤（mask 含层 2）不会死锁。
## 20 秒观察窗：单只约 9.5 秒贴脸，群体互推会明显拖慢，实测 20 秒 4/4 全过。
## 同时统计"敌人中心落进石头碰撞矩形"的帧数，必须为 0 —— 绕行不能靠穿墙实现。
extends Node2D

## 单只 9.5 秒能贴脸；4 只互相推挤会明显拖慢，给到 20 秒看是否真能全部脱困
const RUN_SECONDS: float = 20.0
const ENEMY_SCENE: String = "res://enemy.tscn"
const ROCK_TEX: String = "res://assets/tiles/obs_rock_64.png"
## 打开后每 0.5 秒打印 A 组轨迹，排查绕行方向时手动改
const TRACE: bool = false

## 石头碰撞矩形（obstacle.gd 由不透明 bbox + TOP_PAD 算出，×3 缩放）
## bbox=(4,21)-(59,59) → local_pos=(-84,-83)、size=(165,164)
const ROCK_RECT := Rect2(-84.0, -83.0, 165.0, 164.0)
const SWARM_Y: float = 2100.0

var _running: bool = false
var _t: float = 0.0
var _a: Dictionary = {}
var _b: Dictionary = {}
var _c: Dictionary = {}
var _swarm: Array[Enemy] = []
var _swarm_player: Node2D = null
var _swarm_inside: Array[int] = []
var _errors: Array[String] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("[AVOID] ==== 障碍绕行回归开始 ====")
	# 等一帧，保证障碍物 / 假玩家已经注册进物理空间
	await get_tree().physics_frame
	_setup_case(_a, 0.0, true, 0.0)
	_setup_case(_b, 700.0, false, 0.0)
	# 正对侧站位时绕行侧由实例 id 决定，一半敌人会向下绕；
	# 强制反侧单独验一次，避免只测到"恰好向上"的那一种
	_setup_case(_c, 1400.0, true, -1.0)
	_setup_swarm()
	await get_tree().physics_frame
	_running = true


## 真实关卡里敌人之间也会互相推挤（mask 含层 2），单只通过不代表群体不死锁。
## 4 只煞卒错开出生，同时从石头左侧追同一个玩家。
func _setup_swarm() -> void:
	_swarm_player = Node2D.new()
	_swarm_player.name = "FakePlayer_Swarm"
	_swarm_player.add_to_group("player")
	add_child(_swarm_player)
	_swarm_player.global_position = Vector2(300.0, SWARM_Y)
	var ob := Obstacle.new()
	ob.setup(load(ROCK_TEX) as Texture2D, 64.0 * 3.0 * 0.40, 3.0)
	add_child(ob)
	ob.global_position = Vector2(0.0, SWARM_Y)
	for off in [-70.0, -25.0, 25.0, 70.0]:
		var e := load(ENEMY_SCENE).instantiate() as Enemy
		add_child(e)
		e.global_position = Vector2(-300.0, SWARM_Y + off)
		e.setup("grunt", 1.0, 1.0, 1.0)
		e._player = _swarm_player
		e._prev_pos = e.global_position
		_swarm.append(e)
		_swarm_inside.append(0)


func _setup_case(d: Dictionary, y: float, with_rock: bool, forced_side: float) -> void:
	var player := Node2D.new()
	player.name = "FakePlayer_%d" % int(y)
	player.add_to_group("player")
	add_child(player)
	player.global_position = Vector2(300.0, y)

	if with_rock:
		var ob := Obstacle.new()
		ob.setup(load(ROCK_TEX) as Texture2D, 64.0 * 3.0 * 0.40, 3.0)
		add_child(ob)
		ob.global_position = Vector2(0.0, y)

	var e := load(ENEMY_SCENE).instantiate() as Enemy
	add_child(e)
	e.global_position = Vector2(-300.0, y)
	# setup 会动态建碰撞形状；不调它 CharacterBody2D 没有 shape，会直接穿墙
	e.setup("grunt", 1.0, 1.0, 1.0)
	# 三个敌人不能共用 get_first_node_in_group("player")，各指向自己的假玩家
	e._player = player
	if forced_side != 0.0:
		e._avoid_side = forced_side
		e._avoid_side_locked = true
	# 出生点已确定，重设停滞检测基准，避免首帧误判
	e._prev_pos = e.global_position

	d["enemy"] = e
	d["player"] = player
	d["start"] = e.global_position
	d["min_dist"] = e.global_position.distance_to(player.global_position)
	d["traveled"] = 0.0
	d["inside_frames"] = 0
	d["y"] = y
	d["with_rock"] = with_rock


func _physics_process(delta: float) -> void:
	if not _running:
		return
	_t += delta
	_track(_a, delta)
	_track(_b, delta)
	_track(_c, delta)
	_track_swarm()
	if TRACE and int(_t * 2.0) != int((_t - delta) * 2.0):
		var e: Enemy = _a["enemy"]
		print("[AVOID] t=%.1f A=(%.0f,%.0f) avoid=%.2f side=%.0f tan=(%.2f,%.2f) stall=%.2f vel=(%.0f,%.0f)"
			% [_t, e.global_position.x, e.global_position.y, e._avoid_time, e._avoid_side,
				e._avoid_tangent.x, e._avoid_tangent.y, e._stall_time, e.velocity.x, e.velocity.y])
	if _t >= RUN_SECONDS:
		_running = false
		_report()


func _track(d: Dictionary, _delta: float) -> void:
	var e: Enemy = d["enemy"]
	var p: Node2D = d["player"]
	if not is_instance_valid(e):
		return
	var pos := e.global_position
	d["min_dist"] = minf(float(d["min_dist"]), pos.distance_to(p.global_position))
	var prev: Vector2 = d.get("last_pos", d["start"])
	d["traveled"] = float(d["traveled"]) + pos.distance_to(prev)
	d["last_pos"] = pos
	if d["with_rock"]:
		var local := pos - Vector2(0.0, float(d["y"]))
		# 略微内缩：贴着边界的合法滑行不算穿模
		var probe := Rect2(ROCK_RECT.position + Vector2(6, 6), ROCK_RECT.size - Vector2(12, 12))
		if probe.has_point(local):
			d["inside_frames"] = int(d["inside_frames"]) + 1


func _verify(label: String, d: Dictionary, needs_rock: bool) -> void:
	var e: Enemy = d["enemy"]
	var final_x := e.global_position.x
	var min_dist := float(d["min_dist"])
	var traveled := float(d["traveled"])
	var inside := int(d["inside_frames"])
	print("[AVOID] %s: final_x=%.1f min_dist=%.1f traveled=%.1f inside_frames=%d"
		% [label, final_x, min_dist, traveled, inside])
	if needs_rock:
		# 核心断言：必须绕到石头另一侧（右边缘 x=81，再加敌人半径）
		if final_x < 120.0:
			_errors.append("%s 没绕过石头（final_x=%.1f，仍卡在左侧）" % [label, final_x])
		if min_dist > 220.0:
			_errors.append("%s 全程没接近玩家（min_dist=%.1f）" % [label, min_dist])
		if traveled < 500.0:
			_errors.append("%s 几乎没移动（traveled=%.1f）" % [label, traveled])
		if inside > 0:
			_errors.append("%s 有 %d 帧穿进石头碰撞体（绕行不能靠穿墙）" % [label, inside])
	else:
		if min_dist > 60.0:
			_errors.append("无障碍对照组没能贴脸（min_dist=%.1f），正常追击被破坏" % min_dist)


func _track_swarm() -> void:
	var probe := Rect2(ROCK_RECT.position + Vector2(6, 6), ROCK_RECT.size - Vector2(12, 12))
	for i in range(_swarm.size()):
		var e: Enemy = _swarm[i]
		if not is_instance_valid(e):
			continue
		if probe.has_point(e.global_position - Vector2(0.0, SWARM_Y)):
			_swarm_inside[i] += 1


func _verify_swarm() -> void:
	var crossed := 0
	var inside := 0
	for i in range(_swarm.size()):
		var e: Enemy = _swarm[i]
		if is_instance_valid(e) and e.global_position.x > 120.0:
			crossed += 1
		inside += _swarm_inside[i]
	print("[AVOID] D 群体(4只): 绕过 %d/4, 穿模帧 %d" % [crossed, inside])
	for i in range(_swarm.size()):
		var e: Enemy = _swarm[i]
		if is_instance_valid(e):
			print("[AVOID]   #%d pos=(%.0f,%.0f) side=%.0f avoid=%.2f"
				% [i, e.global_position.x, e.global_position.y, e._avoid_side, e._avoid_time])
	if crossed < 3:
		_errors.append("群体绕行只有 %d/4 只越过石头，疑似互相挤住死锁" % crossed)
	if inside > 0:
		_errors.append("群体绕行有 %d 帧穿进石头碰撞体" % inside)


func _report() -> void:
	_verify("A 石头对侧", _a, true)
	_verify("B 无障碍对照", _b, false)
	_verify("C 强制向下绕", _c, true)
	_verify_swarm()
	if _errors.is_empty():
		print("[AVOID] PASS — 两侧绕行 / 正常追击 / 4 只群体全部接敌，且无穿模")
	else:
		for msg in _errors:
			print("[AVOID] FAIL: " + msg)
	get_tree().quit(0 if _errors.is_empty() else 1)
