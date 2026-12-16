## 自动化冒烟测试（非游戏入口，仅用于验证）
##
## 运行方式：
##   godot --headless --path <项目> --quit-after 4000 res://smoke_test.tscn
##
## 它会把 main.tscn 挂进来，模拟玩家输入、强制升级、释放解放阴丹、
## 逐波推进（含强制召唤精英），最后触发结算，把关键状态打印到标准输出。
##
## 关卡制改版后这里额外做三件事：
##   1. 校验选关场景能加载（level_select.tscn 是新增的，漏了就是启动即崩）
##   2. 逐波推进，确认波次状态机不会卡在 spawning / intermission
##   3. 打印最终波次进度，便于肉眼确认"第几波"逻辑正确
extends Node2D

const RUN_SECONDS: float = 30.0

var _main: Node2D = null
var _player: Player = null
var _t: float = 0.0
var _dir_timer: float = 0.0
var _moving: bool = false
var _xp_timer: float = 0.0
var _slams: int = 0
var _upgrades_taken: int = 0
var _elite_forced: bool = false
var _finished: bool = false
var _peak_enemies: int = 0
var _move_frames: int = 0
var _waves_seen: Array[String] = []
var _errors: Array[String] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("[SMOKE] ==== 冒烟测试开始 ====")
	_test_scenes()
	# v1.3：开局会弹"选兵器"三选一，没选过就不启动波次。
	# 这些回归测的是"关卡跑起来之后"的行为，所以先假装已经在一轮挑战里。
	GameState.chosen_weapon = "staff"
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	_player = get_tree().get_first_node_in_group("player") as Player
	if _player == null:
		_errors.append("未找到玩家节点")
		print("[SMOKE] 致命：找不到 player")
		get_tree().quit(1)
		return
	print("[SMOKE] 玩家就绪，最大生命 %.0f，移速 %.0f" % [_player.stat("max_hp"), _player.stat("move_speed")])
	print("[SMOKE] 关卡：%s（共 %d 波）" % [
		LevelDB.level_name(int(_main.get("level_index"))), int(_main.get("wave_total"))
	])


## 纯资源层校验：场景文件缺失在编辑器里不报错，运行到 change_scene 才炸
func _test_scenes() -> void:
	var paths := [
		"res://start_screen.tscn",
		"res://level_select.tscn",
		"res://main.tscn",
		"res://result_screen.tscn",
		"res://upgrade_screen.tscn",
		"res://pause_menu.tscn",
		"res://ui/lore_overlay.tscn",
	]
	for p in paths:
		if ResourceLoader.exists(p):
			print("[SMOKE] ✓ 场景存在 %s" % p)
		else:
			_errors.append("场景缺失：%s" % p)


func _process(delta: float) -> void:
	if _player == null:
		return
	_t += delta

	# 升级界面弹出时自动选第一张
	if get_tree().paused and not _finished:
		var screen := _main.get_node_or_null("UpgradeScreen")
		if screen != null and screen.has_method("_pick"):
			screen._pick(0)
			_upgrades_taken += 1
			return

	if _finished:
		return

	_simulate_movement(delta)
	# 输入通路自检：如果 InputMap 注册有误，这里会一直是 0
	if _player.velocity.length_squared() > 1000.0:
		_move_frames += 1
	_feed_xp(delta)
	_try_slam()
	_track_wave()

	var n := Enemy.get_active().size()
	if n > _peak_enemies:
		_peak_enemies = n

	# 强制召唤精英，覆盖精英/Boss 分支代码（等级足够时不会被秒杀）
	if not _elite_forced and _t > 12.0:
		_elite_forced = true
		if _main.has_method("_spawn_elite"):
			var w: Dictionary = LevelDB.wave(int(_main.get("level_index")), int(_main.get("wave_index")))
			_main._spawn_elite("golem", 1.0, w)
			print("[SMOKE] 已强制召唤精英：石像鬼")

	if _t >= RUN_SECONDS:
		_wrap_up()


func _simulate_movement(delta: float) -> void:
	_dir_timer -= delta
	if _dir_timer <= 0.0:
		_dir_timer = 0.7
		_release_all()
		_moving = not _moving
		if _moving:
			var pick := randi() % 4
			match pick:
				0: Input.action_press("move_right")
				1: Input.action_press("move_left")
				2: Input.action_press("move_up")
				3: Input.action_press("move_down")


func _release_all() -> void:
	Input.action_release("move_left")
	Input.action_release("move_right")
	Input.action_release("move_up")
	Input.action_release("move_down")


func _feed_xp(delta: float) -> void:
	_xp_timer -= delta
	if _xp_timer <= 0.0:
		_xp_timer = 1.1
		_player.gain_xp(45)


## 煞意满就放解放阴丹：覆盖 release_slam 的圆形冲击 + 横扫两条分支
func _try_slam() -> void:
	if _player.will >= _player.WILL_MAX - 0.1:
		if _player.release_slam():
			_slams += 1


## 波次状态机必须真的往前走：卡在 spawning 或 intermission 都是致命 bug
func _track_wave() -> void:
	var st := String(_main.get("wave_state"))
	var idx := int(_main.get("wave_index"))
	var key := "%d:%s" % [idx, st]
	if _waves_seen.is_empty() or _waves_seen[-1] != key:
		_waves_seen.append(key)


func _wrap_up() -> void:
	_finished = true
	_release_all()

	print("[SMOKE] ---- 运行报告 ----")
	print("[SMOKE] 模拟时长      : %.1f 秒" % _t)
	print("[SMOKE] 竞技场计时    : %.1f 秒" % float(_main.get("elapsed_time")))
	print("[SMOKE] 关卡 / 波次    : %s 第 %d / %d 波（状态 %s）" % [
		LevelDB.level_name(int(_main.get("level_index"))),
		int(_main.get("wave_index")) + 1,
		int(_main.get("wave_total")),
		String(_main.get("wave_state")),
	])
	print("[SMOKE] 波次流转记录  : %s" % " → ".join(_waves_seen))
	print("[SMOKE] 玩家等级      : Lv.%d（经验 %d/%d）" % [_player.level, _player.xp, _player.xp_to_next])
	print("[SMOKE] 玩家生命      : %.0f / %.0f" % [_player.health, _player.stat("max_hp")])
	print("[SMOKE] 击杀数        : %d" % _player.kill_count)
	print("[SMOKE] 同屏敌人峰值  : %d" % _peak_enemies)
	print("[SMOKE] 持有武器数    : %d" % _player.weapon_count())
	print("[SMOKE] 选择升级次数  : %d" % _upgrades_taken)
	print("[SMOKE] 释放棍法次数  : %d" % _slams)
	if _move_frames <= 0:
		_errors.append("输入通路失效：玩家从未移动")
	print("[SMOKE] 输入生效帧数  : %d（0 表示按键注册有问题）" % _move_frames)
	print("[SMOKE] 当前棍意      : %.1f / %.0f" % [_player.will, _player.WILL_MAX])
	print("[SMOKE] 道具/标签     : %s" % str(_player.tag_counts))

	# 波次必须至少推进过一次，否则说明刷怪/清波判定有问题
	if _waves_seen.size() <= 1:
		_errors.append("波次状态机没有推进（%s）" % str(_waves_seen))

	# 触发结算流程，验证 result_screen 能正常构建
	if _main.has_method("_finish"):
		_main._finish(false)
	await get_tree().process_frame
	await get_tree().process_frame
	var res := _main.get_node_or_null("ResultScreen")
	print("[SMOKE] 结算界面构建  : %s" % ("成功" if res != null else "失败"))
	if res == null:
		_errors.append("结算界面未构建")
	print("[SMOKE] 香蕉币余额    : %d" % GameState.coins)
	print("[SMOKE] 错误条目      : %d" % _errors.size())
	for e in _errors:
		print("[SMOKE]   ✗ %s" % e)
	print("[SMOKE] ==== 冒烟测试结束 ====")
	get_tree().quit(0 if _errors.is_empty() else 1)
