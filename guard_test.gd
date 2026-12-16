## 渲染守护自检测试
##
## 与 smoke_test 分开的原因：守护涉及进程重启与磁盘状态，
## 混进主冒烟测试会污染基线。此测试只验证"不产生副作用"的部分：
## 状态机落盘/回读、headless 下采样降级、诊断面板可实例化。
extends Node2D

var _errors: int = 0


func _ready() -> void:
	var guard := get_node_or_null("/root/RenderGuard")
	_check(guard != null, "RenderGuard 已注册为 autoload")
	if guard == null:
		_finish()
		return

	_check(guard.index == 0 or guard.index > 0, "读取到配置编号 index=%d" % guard.index)

	# 1) headless 下无法采样，必须返回 -1 而不是误判为"空白"
	var colors: int = guard._sample_color_count()
	_check(colors == -1, "headless 采样返回 -1（实际 %d，0 会被误判成灰屏）" % colors)

	# 2) 诊断面板可实例化且刷新不报错
	var packed := load("res://ui/diag_overlay.tscn") as PackedScene
	_check(packed != null, "诊断面板场景可加载")
	if packed != null:
		var ov := packed.instantiate() as CanvasLayer
		add_child(ov)
		ov._refresh()
		var lb := ov.get("_label") as Label
		var txt: String = lb.text if lb != null else ""
		_check(txt.length() > 0, "诊断面板输出 %d 字符" % txt.length())
		_check(txt.contains("诊断面板"), "诊断面板标题存在")
		ov.queue_free()

	# 3) 状态落盘 / 回读
	guard.index = 2
	guard.applied_index = 2
	guard.phase = "attempting"
	guard.attempts = 3
	guard._save_cfg()
	guard.index = 0
	guard.applied_index = -1
	guard.phase = "ok"
	guard.attempts = 0
	guard._load_cfg()
	_check(guard.index == 2, "存档回读 index 正确")
	_check(guard.phase == "attempting", "存档回读 phase 正确")
	_check(guard.attempts == 3, "存档回读 attempts 正确")

	# 4) 回退链与状态机边界
	_check(guard.FALLBACKS.size() >= 3, "回退链有 %d 个后端" % guard.FALLBACKS.size())
	_check(guard._fallback_name(0) == "项目默认", "编号 0 映射为项目默认")
	_check(guard._fallback_name(1) != "", "编号 1 有后端名称：%s" % guard._fallback_name(1))
	_check(guard._marker_from_cmdline() == 0, "默认启动无 marker 参数")

	# 5) 恢复干净状态，避免影响后续运行
	guard.reset_guard()
	_check(guard.index == 0 and guard.phase == "ok", "reset_guard 已还原初始状态")

	# 6) 升级卡图标映射（v1.9）：三类卡的路径约定 + 全量素材在盘。
	#    直接实例化升级界面（player_ref 为空时 _roll 会早退，不会崩），
	#    动态调用 _icon_path_for —— 动态方法名拼错不报编译错，必须这样直调。
	var us := (load("res://upgrade_screen.tscn") as PackedScene).instantiate()
	add_child(us)
	_check(String(us._icon_path_for({"kind": "weapon", "weapon": "staff"}))
		== "res://assets/codex/weapon_staff.png", "兵器卡图标路径映射")
	_check(String(us._icon_path_for({"kind": "evolve", "weapon": "staff"}))
		== "res://assets/codex/awaken_staff.png", "通灵卡图标路径映射")
	_check(String(us._icon_path_for({"kind": "passive", "id": "p_damage"}))
		== "res://assets/codex/passive_p_damage.png", "被动卡图标路径映射")
	_check(String(us._icon_path_for({"kind": "generic", "id": "g_damage"})) == "",
		"通用卡无图标，退回套装色块")
	var _miss: int = 0
	for wid in UpgradeDB.WEAPONS:
		if not ResourceLoader.exists("res://assets/codex/weapon_%s.png" % wid):
			_miss += 1
	for up in UpgradeDB.UPGRADES:
		if String(up["kind"]) == "passive" \
				and not ResourceLoader.exists("res://assets/codex/passive_%s.png" % String(up["id"])):
			_miss += 1
	for wid in UpgradeDB.EVOLUTIONS:
		if not ResourceLoader.exists("res://assets/codex/awaken_%s.png" % wid):
			_miss += 1
	_check(_miss == 0, "全量图标素材在盘（缺 %d 张）" % _miss)
	us.queue_free()

	await _test_touch()
	_test_decor()
	_test_perf_guard()

	_finish()


## §7 触屏操作层（v1.10）。
##
## 为什么必须把这些断言写在这里，而不是"截图看着对就行"：
## 摇杆和圆键全是**自绘控件**，没有 Button 可点、没有信号可查；
## 唯一能证明它真的能玩的方式，就是把「ScreenTouch/ScreenDrag
## → move_vector / Input 动作」这条链从头跑一遍。
## 另外三条设计约束（多指互不打断 / 最小保持时长 / 隐藏时不留卡键）
## 都是"错了也不会崩、只会手感诡异"的类型，只能靠断言守住。
var _pause_hit: bool = false


func _test_touch() -> void:
	var tc := get_node_or_null("/root/TouchControls")
	_check(tc != null, "TouchControls 已注册为 autoload")
	if tc == null:
		return

	var cmap: Dictionary = tc.get_script().get_script_constant_map()
	_check(tc.has_signal("pause_requested"), "触屏暂停走信号，不动态调 _open_pause")
	_check(tc.get("move_vector") is Vector2, "向外暴露 move_vector 给玩家读")

	# 1) 局外不出现：没有 player 就该整层隐藏（主菜单/结算页不能冒摇杆）
	tc.set("_touch_seen", true)
	_check(not bool(tc.call("_should_show")), "无玩家时不显示触屏层")
	var fake := Node2D.new()
	fake.add_to_group("player")
	add_child(fake)
	_check(bool(tc.call("_should_show")), "局内有玩家时显示触屏层")

	# 2) 设置是总闸（直接改字典，不走 set_setting——那会写盘污染存档）
	GameState.settings["touchpad"] = false
	_check(not bool(tc.call("_should_show")), "设置关掉后整层不出现")
	GameState.settings["touchpad"] = true

	# 3) 摇杆：第一下触摸要"既唤出、又立刻生效"——
	#    若等 _process 下一帧才亮，玩家第一次拖摇杆完全没反应，
	#    看起来就是"这游戏触屏坏了"。
	tc.call("_activate", false)
	_check(not bool(tc.get("_active")), "先压回未激活态")
	var stick_pos := Vector2(200.0, 560.0)
	_push_touch(0, stick_pos, true)
	_check(bool(tc.get("_active")), "第一下触摸立刻唤出触屏层")
	_check(int(tc.get("_stick_id")) == 0, "左下按下 → index 0 接管摇杆")
	_push_drag(0, stick_pos + Vector2(200.0, 0.0))
	var mv: Vector2 = tc.get("move_vector")
	_check(mv.x > 0.8 and absf(mv.y) < 0.01, "右满拖 → move_vector=(%.2f,%.2f)" % [mv.x, mv.y])

	# 4) 多指：左手还压着摇杆，右手按技能键——两件事必须互不打断。
	#    这正是"用 Button + 鼠标模拟"做不到的地方（模拟指针只有一个）。
	var p_dash: Vector2 = cmap["BTN_DASH"]
	_push_touch(1, p_dash, true)
	_check(Input.is_action_pressed("player_dash"), "按冲刺键 → player_dash 按下")
	_check(int(tc.get("_stick_id")) == 0, "第二根手指按技能键不影响摇杆归属")
	var mv2: Vector2 = tc.get("move_vector")
	_check(absf(mv2.x - mv.x) < 0.01, "按技能键时摇杆向量不变")

	# 5) 最小保持时长：抬起后不能立刻松，否则"按下+抬起"同帧会让
	#    is_action_just_pressed 永远读不到（手机上最常见的"点了没反应"）
	_push_touch(1, p_dash, false)
	_check(Input.is_action_pressed("player_dash"), "快抬后仍保持按下 ≥HOLD_MS")

	# 6) 回中 / 抬指
	_push_drag(0, stick_pos)
	_check((tc.get("move_vector") as Vector2).length() < 0.01, "拖回中心 → 死区内归零")
	_push_touch(0, stick_pos, false)
	_check(int(tc.get("_stick_id")) == -1, "抬指 → 摇杆卸载")
	_check((tc.get("move_vector") as Vector2) == Vector2.ZERO, "抬指后 move_vector 归零")

	# 7) 隐藏时必须不留卡键（玩家在按住时死亡 → 角色会一直朝一个方向跑）
	tc.call("force_release_all")
	_check(not Input.is_action_pressed("player_dash"), "force_release_all 立刻松开动作")

	# 8) 另外两颗键的映射 + 点击区下限
	var p_banana: Vector2 = cmap["BTN_BANANA"]
	_push_touch(2, p_banana, true)
	_check(Input.is_action_pressed("player_banana"), "按香蕉键 → player_banana 按下")
	tc.call("force_release_all")
	var p_burst: Vector2 = cmap["BTN_BURST"]
	_push_touch(3, p_burst, true)
	_check(Input.is_action_pressed("player_burst"), "按棍法键 → player_burst 按下")
	tc.call("force_release_all")
	_check(float(cmap["R_SIDE"]) * 2.0 >= 88.0 and float(cmap["R_BURST"]) * 2.0 >= 88.0,
		"圆键直径 %.0f / %.0f ≥ 88（触屏点击区下限）"
		% [float(cmap["R_SIDE"]) * 2.0, float(cmap["R_BURST"]) * 2.0])

	# 9) 暂停键（触屏没有 Esc）
	if not tc.pause_requested.is_connected(_on_touch_pause):
		tc.pause_requested.connect(_on_touch_pause)
	_pause_hit = false
	_push_touch(4, cmap["BTN_PAUSE"] as Vector2, true)
	_check(_pause_hit, "暂停键发出 pause_requested")
	tc.call("force_release_all")

	# 10) 玩家侧真的会读它：move_vector → _read_input()
	tc.set("move_vector", Vector2(0.0, -1.0))
	var p: Player = load("res://player.tscn").instantiate()
	add_child(p)
	await get_tree().process_frame
	var dir: Vector2 = p.call("_read_input")
	_check(dir.y < -0.9, "玩家 _read_input 读到摇杆向上 (%.2f,%.2f)" % [dir.x, dir.y])
	tc.set("move_vector", Vector2.ZERO)

	# 11) HUD 让位：触屏模式兵器格必须离开左下（否则被摇杆压住）
	var h := CanvasLayer.new()
	h.set_script(load("res://hud.gd"))
	add_child(h)
	h.set_process(false)
	var wb: Control = h.get("_weapon_box") as Control
	if wb != null:
		h.call("_on_touch_mode", true)
		_check(wb.position.y >= 88.0 and wb.anchor_top == 0.0,
			"触屏模式兵器格移到左上 (y=%.0f)" % wb.position.y)
		h.call("_on_touch_mode", false)
		# 父容器已铺满视口：BOTTOM_LEFT + offset_top=-120 → 实际 y 应为 720-120
		_check(absf(wb.position.y - 600.0) < 1.0 and wb.anchor_top == 1.0,
			"键盘模式兵器格回到底部 (y=%.0f，飘出屏幕外即失败)" % wb.position.y)
	else:
		_check(false, "HUD 兵器格存在")
	h.queue_free()

	tc.set("_active", false)
	tc.call("force_release_all")
	fake.queue_free()


func _on_touch_pause() -> void:
	_pause_hit = true


## 触摸事件一律走 push_input，而不是直调 _input：
## 手写事件对象很容易漏字段（index / pressed / position 缺一个就静默不生效），
## 走真实派发路径才能证明"真机上这一下按下去会发生什么"。
func _push_touch(index: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = pos
	e.pressed = pressed
	get_viewport().push_input(e, true)


func _push_drag(index: int, pos: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	get_viewport().push_input(e, true)


## §8 地域装饰层（v1.22「故地生景」）。
##
## 装饰层是"错了也不会崩、只会场面难看或穿帮"的类型，headless 看不见，
## 所以必须靠断言守住：四套主题都在、映射正确、种子可复现、元素落在多边形内、
## 且**没有任何物理体**（它一旦长碰撞就会挡住玩家/子弹，那是最坏的静默 bug）。
func _test_decor() -> void:
	var poly := ArenaShape.make_band(1700.0, 430.0, 55.0, 0.0, 20261030)
	var d := ArenaDecor.new()
	add_child(d)
	d.set_animated(false)  # 关掉呼吸，断言确定

	# 四套主题都产出非空元素
	for t in ArenaDecor.THEMES:
		d.setup(poly, t)
		_check(d.item_count() > 0, "装饰主题 %s 产出 %d 个元素" % [t, d.item_count()])

	# 主题映射：关卡 id
	_check(ArenaDecor.theme_for_id("l1") == "l1", "关卡 id l1 → 装饰主题 l1")
	_check(ArenaDecor.theme_for_id("l3") == "l3", "关卡 id l3 → 装饰主题 l3")
	_check(ArenaDecor.theme_for_id("endless") == "l1", "未知/无尽 id 回落到 l1")
	# 主题映射：轮回地域名（跟随 LevelDB.ENDLESS_THEMES 的 name）
	_check(ArenaDecor.theme_for_realm("龙脊村") == "l1", "地域 龙脊村 → l1")
	_check(ArenaDecor.theme_for_realm("阴风山脉") == "l2", "地域 阴风山脉 → l2")
	_check(ArenaDecor.theme_for_realm("天阙城") == "l3", "地域 天阙城 → l3")
	_check(ArenaDecor.theme_for_realm("黑煞源头") == "l4", "地域 黑煞源头 → l4")

	# 种子确定性：同参数两次 setup 元素数一致
	d.setup(poly, "l4")
	var n1 := d.item_count()
	d.setup(poly, "l4")
	_check(n1 == d.item_count() and n1 > 0, "同种子 setup 确定性（%d==%d）" % [n1, d.item_count()])

	# 切换主题：元素表重建（数量可同，但主题已更新；这里断言 theme() 真的变了）
	d.setup(poly, "l1")
	var t1 := d.theme()
	d.set_theme("l4")
	_check(t1 == "l1" and d.theme() == "l4", "set_theme 切换主题生效（%s→%s）" % [t1, d.theme()])

	# 无物理体：装饰节点不该有 CollisionObject2D 子节点
	# （d 本身静态类型就是 ArenaDecor，天然不可能是物理体，只需查子节点）
	var has_physics := false
	for c in d.get_children():
		var co := c as CollisionObject2D
		if co != null:
			has_physics = true
	_check(not has_physics, "装饰层无碰撞体（不挡玩家/子弹）")

	# 层级：必须夹在地面(-15)之上、障碍(-1)/角色之下——低于地面会被不透明地面完全盖住，
	# 等于/高于障碍会遮住角色可读性。v1.22 首版 z=-16 被盖住，靠真机探针才发现，故此处卡死区间。
	_check(d.z_index > -15 and d.z_index < -1,
		"装饰层 z_index=%d 夹在地面(-15)与障碍(-1)之间" % d.z_index)
	d.queue_free()


## §9 每帧性能守卫（v1.23「静水微澜」）。
##
## 两处"注释说低频/空闲跳过、实现却每帧全速跑"的静默浪费：
##   ① 装饰层呼吸：周期 ~3.9s，却每帧重画 150 元素 → 已节流到 12fps；
##   ② 特效池：312 个槽位即便全空也每帧遍历 → 已加 dirty 早退。
## headless 看不见帧率，因此用可观测计数直接断言"节流/早退真的发生了"，
## 防止日后有人把 interval 调回 0 或删掉 dirty 判断而无人察觉。
func _test_perf_guard() -> void:
	# ---- ① 装饰层：模拟 1 秒 @60fps，重绘次数应≈12 次，远小于 60 ----
	var poly := ArenaShape.make_band(900.0, 300.0, 40.0, 0.0, 20261213)
	var d := ArenaDecor.new()
	add_child(d)
	d.setup(poly, "l4")
	d.set_animated(true)
	d.throttled_redraws()  # 触发一次确保接口存在
	var before := d.throttled_redraws()
	for _i in range(60):
		d._process(1.0 / 60.0)
	var redraws := d.throttled_redraws() - before
	_check(redraws >= 10 and redraws <= 13,
		"装饰层呼吸 60 帧@60fps 节流到 %d 次重绘（目标≈12，未节流会是 60）" % redraws)
	# set_animated(false) 后完全不重绘
	d.set_animated(false)
	var off_before := d.throttled_redraws()
	for _i in range(60):
		d._process(1.0 / 60.0)
	_check(d.throttled_redraws() == off_before,
		"set_animated(false) 后 _process 不再产生重绘")
	d.queue_free()

	# ---- ② 特效池：全空时遍历计数不增长；spawn 后才开始遍历；消亡后重新早退 ----
	var pool := get_tree().get_first_node_in_group("effect_pool") as EffectPool
	if pool == null:
		pool = EffectPool.new()
		add_child(pool)
	pool.reset_for_test()
	var t0 := pool.tick_count()
	for _i in range(30):
		pool._process(1.0 / 60.0)
	_check(pool.tick_count() == t0 and not pool.is_dirty(),
		"特效池全空时 30 帧全部早退（遍历计数 %d→%d）" % [t0, pool.tick_count()])
	# spawn 一个火花后应变脏并开始遍历
	pool.spawn_burst(Vector2.ZERO, Color.WHITE, 4, 100.0, 0.5)
	_check(pool.is_dirty(), "spawn_burst 后置脏标记")
	pool._process(1.0 / 60.0)
	_check(pool.tick_count() > t0, "有活跃特效时执行槽位遍历（计数 %d）" % pool.tick_count())
	# 让所有特效过期后应自动清除脏标记、恢复早退
	for _i in range(60):
		pool._process(1.0 / 60.0)
	_check(not pool.is_dirty(), "特效消亡后 dirty 自动清回 false")
	var t1 := pool.tick_count()
	for _i in range(30):
		pool._process(1.0 / 60.0)
	_check(pool.tick_count() == t1, "恢复空闲后 30 帧再次全部早退")
	pool.reset_for_test()


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_errors += 1
		print("[GUARD] ✗ %s" % msg)
	else:
		print("[GUARD] ✓ %s" % msg)


func _finish() -> void:
	print("[GUARD] ---- 守护测试结束，错误条目 %d ----" % _errors)
	get_tree().quit(0 if _errors == 0 else 1)
