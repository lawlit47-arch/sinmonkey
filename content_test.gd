## 内容回归测试（非游戏入口，仅用于验证）
##
## 运行方式：
##   godot --headless --path <项目> --quit-after 3000 res://content_test.tscn
##
## 存在的理由：冒烟测试与平衡模拟都是"随机抽卡"，一局最多碰到十几张卡，
## 卡池里总有相当一部分内容从没被真正执行过——一旦某张卡的效果代码写错，
## 只有玩家抽到它时才会崩。这里把每一件武器、每一张被动、每一种敌人
## 全部强制装载并实跑若干帧，确保"能抽到就能安全运行"。
extends Node2D

const TICK_FRAMES: int = 6
const WEAPON_LEVEL: int = 3
## 测试期间的临时存档：unlock_codex / record_endless / unlock_deed 内部都会
## save_game()，只要它们写的是真实路径，测试数据就进了玩家存档且不可还原。
## 这里统一改道，测完删掉。
const TEMP_SAVE := "user://_content_test_save.cfg"
const TEMP_SAVE_NAME := "_content_test_save.cfg"

var _main: Node2D = null
var _player: Player = null
var _errors: Array[String] = []
var _weapons_done: int = 0
var _passives_done: int = 0
var _enemy_types_done: int = 0
var _lore_done: int = 0
var _boss_phase_done: int = 0
var _boss_barrage_done: int = 0
var _p2_identity_done: int = 0
var _evolve_done: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	print("[CONTENT] ==== 内容回归测试开始 ====")
	# v1.3：开局会弹"选兵器"三选一，没选过就不启动波次。
	# 这些回归测的是"关卡跑起来之后"的行为，所以先假装已经在一轮挑战里。
	GameState.chosen_weapon = "staff"
	_main = load("res://main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	_player = get_tree().get_first_node_in_group("player") as Player
	if _player == null:
		print("[CONTENT] 致命：找不到 player")
		get_tree().quit(1)
		return
	_run()


## 主角图套按关卡切换：第一关用 assets/player8d/l1/（4 向图），其它关回落默认 8 向图套。
## 必须有直接断言 —— 只有"选第一关"才会走到的分支，没人调用就永远静默不报错。
func _check_player_variants() -> void:
	var keep := LevelDB.selected_level
	var cases := [
		[0, "res://assets/player8d/l1/", "l1"],
		[3, "res://assets/player8d/l1/", "l1"],
		# v1.0 起全部关卡共用同一套主角；"回落默认图套"这条路只能用
		# 一个没登记过的关卡号来验（99 不是真关卡，_pick_frames_dir 只读数字）。
		[99, String(Player.FRAMES_DIR), "default"],
	]
	for c in cases:
		LevelDB.selected_level = int(c[0])
		var p: Player = load("res://player.tscn").instantiate()
		add_child(p)
		await get_tree().process_frame
		var tag := "第%d关" % (int(c[0]) + 1)
		var kind := String(c[2])
		_expect("%s 帧目录" % tag, p._frames_dir == String(c[1]), p._frames_dir)
		var sf: SpriteFrames = p._sprite.sprite_frames
		var bad := ""
		for d in Player.DIR_NAMES:
			var ni := sf.get_frame_count("idle_%s" % d)
			var nr := sf.get_frame_count("run_%s" % d)
			if ni < 1:
				bad += " idle_%s=%d" % [d, ni]
			if nr < 1:
				bad += " run_%s=%d" % [d, nr]
		_expect("%s 八向动画无空帧" % tag, bad == "", bad if bad != "" else "8/8 满帧")
		var walk_s := sf.get_frame_count("run_s")
		var bob := p._walk_bob_dirs
		if kind == "l1":
			# 第一关：四向都有真走路帧，斜向借正方向的帧。
			# 注意：这套图现在四向都有走路帧，所以不该有任何方向落在颠步名单里。
			# 将来若换成"只有待机帧"的新图套，这条断言会失败 —— 那是提醒去复核缺帧降级，
			# 不是代码坏了。
			#
			# 各方向帧数**不再强求相等**（v0.9.2）：侧视行走来自 25 帧的真素材，
			# 向下走只有 8 帧。真正该守的不变量是**帧率一致**——
			# 帧率是素材的采样率，不是循环的属性；按帧数去反算帧率会把多帧序列播成抖腿。
			_expect("%s 下向走路帧数" % tag, walk_s == 8, str(walk_s))
			_expect("%s 东向用满侧视 25 帧" % tag, sf.get_frame_count("run_e") == 25,
					str(sf.get_frame_count("run_e")))
			var short := ""
			var bad_fps := ""
			for d in Player.DIR_NAMES:
				var n := sf.get_frame_count("run_%s" % d)
				var sp := sf.get_animation_speed("run_%s" % d)
				if n < 6:
					short += " run_%s=%d" % [d, n]
					continue
				if not is_equal_approx(sp, Player.WALK_FRAME_FPS):
					bad_fps += " run_%s=%.1f" % [d, sp]
			_expect("%s 八向都有走路循环" % tag, short == "",
					short if short != "" else "≥6 帧")
			_expect("%s 八向走路帧率一致" % tag, bad_fps == "",
					bad_fps if bad_fps != "" else "%.1ffps" % Player.WALK_FRAME_FPS)
			_expect("%s 无颠步方向" % tag, bob.is_empty(), str(bob.keys()))
			_expect("%s 走路循环帧率" % tag, is_equal_approx(sf.get_animation_speed("run_s"), 13.0),
					str(sf.get_animation_speed("run_s")))
			# 闪避（v0.9.3）：不再用站姿旋转。这条断言同时守住两件事——
			# 没给团身帧时不能凭空建 roll 空动画；闪避时贴图不许再转。
			_expect("%s 无团身帧时不留 roll 动画" % tag, not sf.has_animation("roll"),
					"存在 roll 动画" if sf.has_animation("roll") else "无 roll 动画")
			p.facing = Vector2.RIGHT
			p.is_dashing = true
			# 闪避时 _process_dash 会把 velocity 顶到 dash_speed，动画分支靠它判"在动"
			p.velocity = Vector2(600, 0)
			p._sprite.rotation = 0.0
			p._update_animation(0.1)
			_expect("%s 闪避仍用跑动帧" % tag, String(p._sprite.animation).begins_with("run_"),
					String(p._sprite.animation))
			_expect("%s 闪避不再旋转贴图" % tag, is_zero_approx(p._sprite.rotation),
					str(p._sprite.rotation))
			p.is_dashing = false
			# 举弓姿势（v0.9.2）：这张表平时只在"弓刚打出一箭"的那一帧才用到，
			# 不直接调一次就等于永远没测过。n097 的弓箭表是同一个姿势重复 22 格，
			# 三种朝向各只有一张，所以帧数是 1 而不是一个循环。
			var atk_bad := ""
			for d in Player.DIR_NAMES:
				var n := sf.get_frame_count("atk_%s" % d)
				if n < 1:
					atk_bad += " atk_%s=%d" % [d, n]
			_expect("%s 八向举弓姿势齐全" % tag, atk_bad == "",
					atk_bad if atk_bad != "" else "8/8")
			# 斜向必须借正方向，否则 atk_se 会是空动画
			var atk_same := sf.get_frame_texture("atk_se", 0) == sf.get_frame_texture("atk_s", 0)
			_expect("%s 举弓斜向降级到 s" % tag, atk_same,
					"se 与 s 同帧" if atk_same else "se 独立成帧")
			p.play_bow_attack(Vector2.RIGHT)
			p._update_animation(0.0)
			_expect("%s 举弓切到 atk_e" % tag, String(p._sprite.animation) == "atk_e",
					String(p._sprite.animation))
			p._update_animation(Player.ATK_BOW_TIME + 0.01)
			_expect("%s 举弓结束回落" % tag, String(p._sprite.animation) != "atk_e",
					String(p._sprite.animation))
			var has_death := sf.has_animation("death")
			var dn := sf.get_frame_count("death") if has_death else 0
			var dloop := sf.get_animation_loop("death") if has_death else true
			_expect("%s 死亡动画帧数" % tag, has_death and dn == 5,
					("%d 帧" % dn) if has_death else "缺失")
			_expect("%s 死亡动画不循环" % tag, has_death and not dloop, str(dloop))
			# 死亡延迟是本轮唯一「只在死亡时才会走到」的分支，必须直接调用它验证，
			# 否则没人调用就永远不知道有没有生效。
			var hold := p._play_death()
			_expect("%s 死亡动画时长" % tag, is_equal_approx(hold, float(dn) / 12.0), "%.3fs" % hold)
			_expect("%s 死亡已切到 death 动画" % tag, String(p._sprite.animation) == "death",
					String(p._sprite.animation))
			var same := sf.get_frame_texture("idle_se", 0) == sf.get_frame_texture("idle_s", 0)
			_expect("%s 待机斜向降级到 s" % tag, same, "se 与 s 同帧" if same else "se 独立成帧")
		else:
			# 默认图套：8 向齐全、4 帧走路，一个都不该进颠步名单
			_expect("%s 下向走路帧数" % tag, walk_s == 4, str(walk_s))
			_expect("%s 无颠步方向" % tag, bob.is_empty(), str(bob.keys()))
			var diff := sf.get_frame_texture("idle_ne", 0) != sf.get_frame_texture("idle_s", 0)
			_expect("%s 斜向为独立帧" % tag, diff, "ne 未串到 s")
			# 默认图套没有死亡帧，不能凭空建一个空动画（play() 会报错）
			_expect("%s 无死亡帧时不留空动画" % tag, not sf.has_animation("death"),
					"存在 death 动画" if sf.has_animation("death") else "无 death 动画")
			# 同理：没有 atk_bow_* 的图套不该建出空动画
			_expect("%s 无举弓帧时不留空动画" % tag, not sf.has_animation("atk_s"),
					"存在 atk_s 动画" if sf.has_animation("atk_s") else "无 atk_s 动画")
			p.play_bow_attack(Vector2.RIGHT)
			_expect("%s 无举弓帧时调用不报错" % tag, String(p._sprite.animation) != "atk_e",
					String(p._sprite.animation))
			_expect("%s 无死亡帧时时长为 0" % tag, is_equal_approx(p._play_death(), 0.0),
					str(p._play_death()))
		p.free()
	LevelDB.selected_level = keep


## 死亡两阶段：清场信号必须**立刻**发，结算信号必须**等动画播完**。
## 只能直接调用验证 —— "结算页会不会提前盖住死亡帧"跑一遍完整对局是看不出来的。
func _check_death_flow() -> void:
	var keep := LevelDB.selected_level
	LevelDB.selected_level = 0
	var p: Player = load("res://player.tscn").instantiate()
	add_child(p)
	await get_tree().process_frame
	var st := [false]
	var dn := [false]
	p.death_started.connect(func() -> void: st[0] = true)
	p.player_died.connect(func() -> void: dn[0] = true)
	p._die()
	await get_tree().process_frame
	_expect("死亡瞬间发出清场信号", st[0], str(st[0]))
	_expect("死亡瞬间不弹结算", not dn[0], str(dn[0]))
	await get_tree().create_timer(1.0).timeout
	_expect("动画播完后才发结算信号", dn[0], str(dn[0]))
	p.free()
	LevelDB.selected_level = keep


## 清场必须真的清到静态注册表归零。
## 只 queue_free 不查结果的话，Enemy._active 里留死引用会让波次判定一起错。
func _check_enemy_clear() -> void:
	_main._spawn_enemy("grunt")
	_main._spawn_enemy("grunt")
	await get_tree().process_frame
	var before := Enemy.get_active().size()
	_expect("清场前场上有怪", before >= 2, str(before))
	_main._clear_all_enemies()
	await get_tree().process_frame
	await get_tree().process_frame
	_expect("清场后敌人归零", Enemy.get_active().is_empty(), str(Enemy.get_active().size()))


func _run() -> void:
	await _check_player_variants()
	await _check_death_flow()
	await _check_enemy_clear()
	await _test_weapons()
	await _check_bow()
	await _test_arena()
	await _check_obstacles()
	await _check_obstacle_icons()
	await _check_elite_spawn()
	await _test_music()
	await _test_weapon_lock()
	await _test_solo_xp()
	await _test_upgrade_pool()
	await _test_challenge()
	await _test_passives()
	await _test_enemy_types()
	await _test_tag_bonuses()
	await _test_boss_phase()
	await _test_boss_barrage()
	await _test_boss_phase2_identity()
	await _test_summon()
	await _test_execute_fallback()
	await _test_evolutions()
	_test_levels()
	_test_endless()
	await _test_trials()
	_test_codex()
	_test_contracts()
	_test_lore()
	_test_deeds()
	_test_daily_sign()
	_test_evolve_hints()
	_test_tutorial()
	await _test_tutorial_runtime()
	await _test_hud_weapon_row()
	await _test_run_stats()
	_test_stat_hooks()
	_test_records()
	# 放最后：它会让玩家真死一次，main 会走 _finish() 并暂停
	await _check_death_clears_field()
	_report()


## 走**真实链路**验证死亡清场：真 main + 真 player + 真 take_damage。
## 前面 _check_death_flow 只验证了信号时序，_check_enemy_clear 只验证了清场函数本身，
## 都不断言"main 有没有把信号接上"—— 所以必须再补这一条。
func _check_death_clears_field() -> void:
	for _i in range(3):
		_main._spawn_enemy("grunt")
	await get_tree().process_frame
	await get_tree().process_frame
	var before := Enemy.get_active().size()
	_expect("死亡前场上有怪", before >= 3, str(before))
	# 前面的受伤埋点测试会把玩家留在受击无敌帧里，不清掉 take_damage 会直接早退
	_player.is_invincible = false
	_player.health = float(_player.stat("max_hp"))
	_player.take_damage(99999.0)
	await get_tree().process_frame
	await get_tree().process_frame
	var after := Enemy.get_active().size()
	_expect("真实链路：死亡瞬间清场", after == 0, "%d -> %d" % [before, after])


## 接口契约：把 `has_method()` 守卫从"静默跳过"变回"会报警的失败"。
##
## 为什么需要它：项目里大量跨节点调用都写成
##   `if _player.has_method("take_damage"): _player.take_damage(...)`
## 这类守卫的本意是防"目标不是我期待的类型"，副作用是**方法名拼错时它会直接跳过，
## 不打任何日志**——与本轮修掉的 `aapply_dot` 是同一类失效，只是更隐蔽：
## 敌人伤害、伤害飘字、经验掉落全都能一声不响地停掉。
##
## 所以这里显式列出所有被调用方必须存在的方法，用 ClassDB 逐个断言。
## 以后重命名方法时，改漏的地方会在这里暴露，而不是在实机上表现为"某些东西没反应"。
## ⚠️ 用脚本的 `get_script_method_list()` 而不是 `ClassDB.class_has_method()`：
## GDScript 的 `class_name` 类不会出现在 ClassDB 里（实测返回 false），
## 拿它做断言会得到一整屏假报警。
const CONTRACT: Array[Dictionary] = [
	{
		"label": "Player", "script": "res://player.gd",
		"methods": ["take_damage", "report_damage", "on_enemy_killed", "stat", "heal",
			"recalc_stats", "apply_upgrade", "weapon_count", "on_pickup", "release_slam"],
		"props": [],
	},
	{
		# 注意敌人受伤接口叫 apply_damage（take_damage 是玩家那边的名字）
		"label": "Enemy", "script": "res://enemy.gd",
		"methods": ["setup", "apply_damage", "apply_dot", "apply_enrage", "apply_slow"],
		"props": [],
	},
	{
		"label": "经验道具", "script": "res://xp_gem.gd",
		"methods": [], "props": ["xp_amount"],
	},
]


func _test_contracts() -> void:
	print("[CONTENT] ---- 接口契约 ----")
	for c in CONTRACT:
		var scr := load(String(c["script"])) as Script
		if scr == null:
			_errors.append("契约检查无法加载 %s" % String(c["script"]))
			continue
		var mnames := {}
		for m in scr.get_script_method_list():
			mnames[String((m as Dictionary).get("name", ""))] = true
		for m in (c["methods"] as Array):
			if not mnames.has(String(m)):
				_errors.append("%s（%s）缺少被调用的方法「%s」——has_method 守卫会静默跳过"
					% [String(c["label"]), String(c["script"]), String(m)])
		if not (c["props"] as Array).is_empty():
			var pnames := {}
			for p in scr.get_script_property_list():
				pnames[String((p as Dictionary).get("name", ""))] = true
			for p in (c["props"] as Array):
				if not pnames.has(String(p)):
					_errors.append("%s（%s）缺少属性「%s」——用 set(\"%s\", …) 赋值会静默无效"
						% [String(c["label"]), String(c["script"]), String(p), String(p)])

	# 竞技场（main.gd）由 HUD / 敌人 / 投射物三方动态调用
	for m in ["add_shake", "spawn_minions", "spawn_dash_trail", "remaining_this_wave", "all_spawned"]:
		if not _main.has_method(m):
			_errors.append("main.gd 缺少被调用的方法「%s」" % m)
	# 特效池（enemy.gd 用 has_method("spawn_burst") 调它）
	var pool_node := get_tree().get_first_node_in_group("effect_pool")
	if pool_node == null:
		_errors.append("找不到 effect_pool 分组节点（特效接口无人实现）")
	elif not pool_node.has_method("spawn_burst"):
		_errors.append("EffectPool 缺少 spawn_burst（敌人死亡特效会被静默跳过）")
	if pool_node != null:
		if not pool_node.has_method("spawn_fx"):
			_errors.append("EffectPool 缺少 spawn_fx（pixelfx 序列帧不会播放）")
		else:
			# 直接遍历配置表，而不是在测试里抄一份清单：
			# 以后加特效忘了贴图 / 拼错 key，这里会立刻报，不会静默留白框。
			# ⚠️ const 不能用 obj.get() 取（会返回 null），必须走 get_script_constant_map。
			var sheets: Dictionary = pool_node.get_script().get_script_constant_map()["FX_SHEETS"]
			var missing := 0
			for fx_key in sheets:
				var p := "res://assets/fx/%s.png" % String(fx_key)
				if not ResourceLoader.exists(p):
					_errors.append("缺 pixelfx 精灵表: " + p)
					missing += 1
				pool_node.call("spawn_fx", String(fx_key), Vector2.ZERO)
			print("[CONTENT] ✓ pixelfx %d 张精灵表 + spawn_fx 全部直接调用（缺 %d）"
				% [sheets.size(), missing])

	print("[CONTENT] ✓ 契约齐全：Player %d 项 / Enemy %d 项 / 竞技场 5 项 / 特效池 / 经验道具"
		% [(CONTRACT[0]["methods"] as Array).size(), (CONTRACT[1]["methods"] as Array).size()])


## 轮回劫 · 无尽：波次是**运行时生成**的，没有任何静态表可以校对，
## 一旦生成器退化（随机数污染、索引越界、某一波产出空字典）
## 表现会是"某一波突然没怪"或"整波敌人血量不一致"，而且很难复现。
## 这里把前 ENDLESS_CHECK 波全部生成两遍逐一比对。
const ENDLESS_CHECK: int = 60


func _test_endless() -> void:
	print("[CONTENT] ---- 轮回劫 · 无尽 ----")
	if not LevelDB.is_endless(LevelDB.ENDLESS_INDEX):
		_errors.append("LevelDB.is_endless(-1) 为 false，无尽索引未生效")
	var total_waves := LevelDB.wave_count(LevelDB.ENDLESS_INDEX)
	if total_waves < 100:
		_errors.append("轮回劫波数上限只有 %d，过低" % total_waves)

	var last_hp := 0.0
	var last_dmg := 0.0
	var total_mobs := 0
	var elites := 0
	var bosses := 0
	for wi in range(ENDLESS_CHECK):
		var w := LevelDB.wave(LevelDB.ENDLESS_INDEX, wi)
		var again := LevelDB.wave(LevelDB.ENDLESS_INDEX, wi)
		if w.is_empty():
			_errors.append("轮回劫第 %d 波生成了空波次" % (wi + 1))
			continue
		# 纯函数校验：同索引两次调用必须完全一致。
		# 这一条挡住的是"在 wave() 里用全局随机"的回归——
		# main.gd 每放一只怪都重读一次 wave()，非纯会让同波敌人血量各不相同。
		var wstr := str(w)
		if wstr != str(again):
			_errors.append("轮回劫第 %d 波两次生成结果不一致（生成器非纯函数）" % (wi + 1))

		var spawn: Dictionary = w.get("spawn", {})
		if spawn.is_empty():
			_errors.append("轮回劫第 %d 波没有任何杂兵" % (wi + 1))
		var n := 0
		for key in spawn:
			if not Enemy.TYPES.has(String(key)):
				_errors.append("轮回劫第 %d 波引用了不存在的敌人「%s」" % [wi + 1, String(key)])
				continue
			var c := int(spawn[key])
			if c <= 0:
				_errors.append("轮回劫第 %d 波的「%s」数量为 %d" % [wi + 1, String(key), c])
			n += c
		total_mobs += n
		if n < 8:
			_errors.append("轮回劫第 %d 波只有 %d 只杂兵，密度过低" % [wi + 1, n])
		if n > 60:
			_errors.append("轮回劫第 %d 波有 %d 只杂兵，超过同屏安全阀" % [wi + 1, n])

		var hp := float(w.get("hp", 1.0))
		var dmg := float(w.get("dmg", 1.0))
		if hp + 0.0001 < last_hp:
			_errors.append("轮回劫第 %d 波血量倍率 %.3f 低于前一波 %.3f" % [wi + 1, hp, last_hp])
		if dmg + 0.0001 < last_dmg:
			_errors.append("轮回劫第 %d 波伤害倍率 %.3f 低于前一波 %.3f" % [wi + 1, dmg, last_dmg])
		if float(w.get("spd", 1.0)) > 1.55:
			_errors.append("轮回劫第 %d 波移速倍率 %.2f 超过封顶 1.55" % [wi + 1, float(w.get("spd", 1.0))])
		last_hp = hp
		last_dmg = dmg

		# 精英 / Boss 周期：每 5 波一段，第 19/39/59 波是 Boss
		var elite = w.get("elite", "")
		if wi % 20 == 19:
			if String(elite) == "" or not bool(Enemy.TYPES.get(String(elite), {}).get("boss", 0)):
				# wumian 等 Boss 的 behavior 是 "boss"，这里用 is_boss 的判定口径
				if String(Enemy.TYPES.get(String(elite), {}).get("behavior", "")) != "boss":
					_errors.append("轮回劫第 %d 波应当出现 Boss，实际为「%s」" % [wi + 1, String(elite)])
			bosses += 1
		elif wi % 5 == 4:
			if String(elite) == "" or not bool(Enemy.TYPES.get(String(elite), {}).get("elite", false)):
				_errors.append("轮回劫第 %d 波应当出现精英，实际为「%s」" % [wi + 1, String(elite)])
			elites += 1
		elif String(elite) != "":
			_errors.append("轮回劫第 %d 波不该有精英却出现了「%s」" % [wi + 1, String(elite)])
		if String(elite) != "" and float(w.get("elite_hp", 0.0)) <= 0.0:
			_errors.append("轮回劫第 %d 波的 elite_hp 为 0，精英会是秒杀级脆皮" % (wi + 1))

	# 节奏三件套必须随波次收紧（或不放松）
	var b0 := LevelDB.batch_size(LevelDB.ENDLESS_INDEX, 0)
	var b50 := LevelDB.batch_size(LevelDB.ENDLESS_INDEX, 50)
	if b50 <= b0:
		_errors.append("轮回劫每批数量未随波次增长（0 波 %d → 50 波 %d）" % [b0, b50])
	if LevelDB.batch_gap(LevelDB.ENDLESS_INDEX, 50) >= LevelDB.batch_gap(LevelDB.ENDLESS_INDEX, 0):
		_errors.append("轮回劫批次间隔未随波次缩短")
	if LevelDB.intermission(LevelDB.ENDLESS_INDEX, 50) >= LevelDB.intermission(LevelDB.ENDLESS_INDEX, 0):
		_errors.append("轮回劫休整时间未随波次缩短")

	print("[CONTENT] ✓ 前 %d 波生成正常：杂兵 %d 只，精英 %d 波，Boss %d 波，"
		% [ENDLESS_CHECK, total_mobs, elites, bosses]
		+ "第 10/30/60 波生效血量 %.2f / %.2f / %.2f"
		% [
			LevelDB.effective_hp(LevelDB.ENDLESS_INDEX, 9),
			LevelDB.effective_hp(LevelDB.ENDLESS_INDEX, 29),
			LevelDB.effective_hp(LevelDB.ENDLESS_INDEX, 59),
		])


## 轮回劫 · 劫数（v1.15）。三层各验一遍：
##   数据层 — 表结构自检 + 保底/赌注两池划分；
##   规则层 — roll 的结构保证（3 张 / 去重 / 恰好 1 张保底 / 保底位置会洗）、
##            enemy_mods 乘算叠乘、apply_to_player 对真实 player 的数值效果；
##   链路层 — main.apply_trial 记账 + 敌人系数缓存刷新 + 未知 id 忽略 + 自动口径。
func _test_trials() -> void:
	print("[CONTENT] ---- 劫数 ----")
	var errs := TrialDB.validate()
	if not errs.is_empty():
		_errors.append("劫数表自检失败：%s" % ", ".join(errs))
	else:
		print("[CONTENT] ✓ 劫数表结构自检通过（%d 条）" % TrialDB.count())

	var safe := TrialDB.safe_ids()
	var trade := TrialDB.trade_ids()
	_expect("保底池非空（不想赌的人要有地方站）", safe.size() >= 1, "%d 条" % safe.size())
	_expect("赌注池非空（三选一要有得赌）", trade.size() >= 2, "%d 条" % trade.size())

	# roll：200 次种子抽样。每把都要求 3 张、互不重复、恰好 1 张保底；
	# 另计保底出现位置——永远在第一张说明位置洗牌失效，五波之后玩家就只看一张卡了。
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261121
	var bad := 0
	var safe_first := 0
	for _i in range(200):
		var picks := TrialDB.roll(rng, 3)
		var uniq := {}
		var safe_n := 0
		for pid in picks:
			uniq[String(pid)] = true
			if bool(TrialDB.get_trial(String(pid)).get("safe", false)):
				safe_n += 1
		if picks.size() != 3 or uniq.size() != 3 or safe_n != 1:
			bad += 1
		if picks.size() > 0 and bool(TrialDB.get_trial(String(picks[0])).get("safe", false)):
			safe_first += 1
	_expect("roll 结构保证（200 次抽样）", bad == 0, "异常 %d 次" % bad)
	_expect("保底卡位置会洗开", safe_first > 0 and safe_first < 200, "在首位 %d/200 次" % safe_first)

	# 敌人侧：乘算叠乘而不是相加——相加会让后期劫数失去威胁感（见 trial_db 注释）
	var m0 := TrialDB.enemy_mods([])
	_expect("无劫数时敌人系数全为 1",
		absf(float(m0["hp"]) - 1.0) < 0.0001 and absf(float(m0["dmg"]) - 1.0) < 0.0001
		and absf(float(m0["spd"]) - 1.0) < 0.0001, str(m0))
	var m1 := TrialDB.enemy_mods(["blood_moon"])
	_expect("血月敌血 ×1.15", absf(float(m1["hp"]) - 1.15) < 0.0001, str(m1["hp"]))
	var m2 := TrialDB.enemy_mods(["blood_moon", "all_in"])
	_expect("两条血量劫数乘算 ×1.38",
		absf(float(m2["hp"]) - 1.15 * 1.20) < 0.0001, str(m2["hp"]))

	# 玩家侧：拿真实 player 实例验证 recalc_stats 生效与回血量
	var tp: Player = load("res://player.tscn").instantiate()
	add_child(tp)
	await get_tree().process_frame
	var base_hp := tp.stat("max_hp")
	var base_dmg := tp.stat("damage_mult")
	var base_cd := tp.stat("cd_mult")
	var base_xp := tp.stat("xp_mult")
	var healed := TrialDB.apply_to_player(tp, "iron_bone")
	_expect("铁骨最大生命 ×1.24",
		absf(tp.stat("max_hp") - base_hp * 1.24) < 0.5,
		"%.0f → %.0f" % [base_hp, tp.stat("max_hp")])
	_expect("铁骨伤害 -8%", absf(tp.stat("damage_mult") - (base_dmg - 0.08)) < 0.0001,
		"%.2f → %.2f" % [base_dmg, tp.stat("damage_mult")])
	_expect("铁骨无回血（healed=0）", healed <= 0.0, "%.1f" % healed)
	# 回血按当前缺口的 35% 算，满血时 healed 恒为 0——先制造缺口再验。
	tp.health = tp.stat("max_hp") * 0.3
	var healed2 := TrialDB.apply_to_player(tp, "breath")
	_expect("歇口气有实际回血", healed2 > 0.0, "%.1f" % healed2)
	_expect("两次劫数按加法叠（24% + 5% = 29%）",
		absf(tp.stat("max_hp") - base_hp * 1.29) < 1.0,
		"%.0f（基准 %.0f）" % [tp.stat("max_hp"), base_hp])
	TrialDB.apply_to_player(tp, "mad_fire")
	_expect("癫火冷却 -16%", absf(tp.stat("cd_mult") - (base_cd - 0.16)) < 0.0001,
		"%.2f → %.2f" % [base_cd, tp.stat("cd_mult")])
	TrialDB.apply_to_player(tp, "greed_wolf")
	_expect("贪狼经验 +35%（加在单兵器倍率之后，不再被 ×3 放大）",
		absf(tp.stat("xp_mult") - (base_xp + 0.35)) < 0.0001,
		"%.2f → %.2f" % [base_xp, tp.stat("xp_mult")])
	tp.queue_free()

	# 链路层：直接走 main.apply_trial（headless 下 codex_writable=false，
	# unlock_codex 不落盘，这里不会污染玩家图鉴）。
	var before: int = _main.trials.size()
	_main.apply_trial("blood_moon")
	_expect("main 记账 + 系数缓存刷新",
		_main.trials.size() == before + 1 and _main.trials.has("blood_moon")
		and absf(float(_main.get("_trial_hp")) - 1.15) < 0.0001,
		"trials=%d hp=%.3f" % [_main.trials.size(), float(_main.get("_trial_hp"))])
	_main.apply_trial("_no_such_trial_")
	_expect("未知劫数被忽略", _main.trials.size() == before + 1,
		"trials=%d" % _main.trials.size())
	_expect("自动口径为保底卡（模拟与回归的下限曲线）",
		bool(TrialDB.get_trial(TrialDB.auto_pick(0)).get("safe", false))
		and bool(TrialDB.get_trial(TrialDB.auto_pick(1)).get("safe", false))
		and _main.trials_auto == (not GameState.codex_writable),
		"%s / %s" % [TrialDB.auto_pick(0), TrialDB.auto_pick(1)])
	# 数值卡（v1.16）：图鉴详情用 effect_lines 把数值摊开。
	# 两件事必须钉住：① 表里每个数值键都有中文标签——否则以后给劫数加一个新属性
	# （比如"击退抗性"）会静默地不出现在图鉴里，玩家永远看不见那一行；
	# ② 敌人侧按**乘算**口径写（×1.15），与 enemy_mods 一致——口径不一致
	# 等于图鉴在教玩家错误的算法。
	var missing_keys := TrialDB.unlabeled_keys()
	_expect("劫数数值键全部有中文标签", missing_keys.is_empty(), ", ".join(missing_keys))
	var bm_lines := TrialDB.effect_lines(TrialDB.get_trial("blood_moon"))
	var bm_txt := "\n".join(bm_lines)
	_expect("血月数值卡两行且数值正确（伤害 +18% / 敌人生命 ×1.15）",
		bm_lines.size() == 2 and bm_txt.contains("伤害 +18%")
		and bm_txt.contains("敌人生命 ×1.15"), bm_txt)
	# 负值必须带减号显示：琉璃是"伤害 +30% / 最大生命 -15%"
	var gl_txt := "\n".join(TrialDB.effect_lines(TrialDB.get_trial("glass")))
	_expect("负值照常显示（最大生命 -15%）", gl_txt.contains("最大生命 -15%"), gl_txt)
	# 保底卡没有敌人侧那一行：歇口气 self 只有 heal + hp_pct
	var br_lines := TrialDB.effect_lines(TrialDB.get_trial("breath"))
	_expect("纯祝福卡不画对敌行",
		br_lines.size() == 1 and String(br_lines[0]).begins_with("自身"), str(br_lines))

	# 押注反应（v1.17）：LoreDB.TRIAL_REACT 必须与**赌注池** id 集合完全对齐——
	# 少了是押注时静默丢一句台词，多了是永远放不出来的孤儿；保底卡则必须没有
	# （白拿的东西不需要评点，且 headless 自动口径只选保底，配了反应会污染模拟字幕流）。
	var react_missing: Array[String] = []
	for tid in trade:
		if LoreDB.trial_react(String(tid)) == "":
			react_missing.append(String(tid))
	_expect("每张赌注卡都有押注反应台词", react_missing.is_empty(), ", ".join(react_missing))
	var react_orphan := 0
	for rk in LoreDB.TRIAL_REACT:
		var rt := TrialDB.get_trial(String(rk))
		if rt.is_empty() or bool(rt.get("safe", false)):
			react_orphan += 1
	_expect("押注反应无孤儿条目且保底卡不配反应", react_orphan == 0,
		"孤儿/误配 %d 条" % react_orphan)
	# 新赌注卡（v1.17）抽查：破戒是全表最狠的输出档，数值卡两行都要对得上；
	# 敌人侧系数走 enemy_mods 纯函数口径。
	var bv_txt := "\n".join(TrialDB.effect_lines(TrialDB.get_trial("broke_vow")))
	_expect("破戒数值卡（伤害 +40% / 敌人伤害 ×1.15）",
		bv_txt.contains("伤害 +40%") and bv_txt.contains("敌人伤害 ×1.15"), bv_txt)
	var dl_mod := TrialDB.enemy_mods(["death_lotus"])
	var te_mod := TrialDB.enemy_mods(["twin_edge"])
	_expect("夺命莲敌血 ×1.10 / 双刃敌速 ×1.14",
		absf(float(dl_mod["hp"]) - 1.10) < 0.0001
		and absf(float(te_mod["spd"]) - 1.14) < 0.0001,
		"%s / %s" % [dl_mod["hp"], te_mod["spd"]])
	# 四张新卡的图鉴图标必须在盘（生成脚本漏一张就是图鉴里的灰色空位）
	var icons_ok := true
	var icon_miss := ""
	for nid in ["broke_vow", "death_lotus", "borrow_wind", "twin_edge"]:
		if not FileAccess.file_exists("res://assets/codex/trial_%s.png" % String(nid)):
			icons_ok = false
			icon_miss += String(nid) + " "
	_expect("新劫数图标四张齐", icons_ok, icon_miss)

	# 记账要撤干净，别让后面的检查段带着劫数系数跑
	_main.trials.clear()
	_main._refresh_trial_mods()


## 图鉴与轮回纪录的读写。
##
## ⚠️ 必须做现场恢复：这两套 API 会写真实存档（user://wuwu_save.cfg），
## 测试进程一次性"见到"全游戏内容，照常落盘的话玩家下次进游戏
## 会看到一个 100% 完成的图鉴。这里翻转 codex_writable 打开写入、
## 验证完把内存与磁盘都还原回去。
func _test_codex() -> void:
	print("[CONTENT] ---- 图鉴 / 轮回纪录 ----")
	var codex_before: Dictionary = GameState.codex.duplicate()
	var runs_before := GameState.endless_runs
	var best_before := GameState.endless_best_wave
	var time_before := GameState.endless_best_time
	var kills_before := GameState.endless_best_kills
	var board_before: Array[String] = GameState.endless_board.duplicate()
	var writable_before := GameState.codex_writable
	var path_before := GameState.save_path
	_drop_temp_save()
	GameState.save_path = TEMP_SAVE
	GameState.codex_writable = true

	# 用专属探针 id，避免与"本进程早些时候真的见过某只怪"互相干扰
	var probe := "_test_probe"
	GameState.codex.erase("enemy/" + probe)
	if GameState.unlock_codex("enemy", probe) == false:
		_errors.append("图鉴首次录入应返回 true")
	if GameState.unlock_codex("enemy", probe) == true:
		_errors.append("图鉴重复录入应返回 false")
	if not GameState.has_codex("enemy", probe):
		_errors.append("图鉴录入后 has_codex 应为 true")
	if GameState.has_codex("enemy", "_no_such_enemy_"):
		_errors.append("图鉴对不存在的 id 返回了 true")
	# 本进程里 main.tscn 真在跑波次，其它敌人条目可能已被录入；
	# 只校验探针自身的计数，避免断言依赖彼此无关的解锁状态
	if GameState.codex_count("enemy", [probe]) != 1:
		_errors.append("图鉴计数错误，期望 1，实际 %d" % GameState.codex_count("enemy", [probe]))

	# 断言只针对下面刚录入的这 7 条，所以必须从空榜开始。
	# 不清的话，玩家真实存档里的轮回成绩（或真跑了一局无尽留下的记录）
	# 会把首名顶掉，表现为"换台机器 / 隔一天再跑就报错"，而代码一行没动。
	GameState.endless_board.clear()
	GameState.endless_best_wave = 0
	GameState.endless_best_time = 0.0
	GameState.endless_best_kills = 0
	# 排行榜：先按波数、同波按时间排序，且只保留 5 条
	for i in range(7):
		GameState.record_endless(10 + i, 100.0 + float(i) * 10.0, 100 + i, 20 + i)
	if GameState.endless_board_entries().size() != GameState.ENDLESS_BOARD_SIZE:
		_errors.append("轮回排行榜条目数应为 %d，实际 %d"
			% [GameState.ENDLESS_BOARD_SIZE, GameState.endless_board_entries().size()])
	var top: Dictionary = (GameState.endless_board_entries() as Array)[0]
	if int(top.get("wave", 0)) != 16:
		_errors.append("轮回排行榜首名应为第 16 波，实际第 %d 波" % int(top.get("wave", 0)))
	if GameState.endless_best_wave != 16:
		_errors.append("轮回最佳波数应为 16，实际 %d" % GameState.endless_best_wave)
	print("[CONTENT] ✓ 图鉴读写正常，轮回排行榜保留前 %d 条（首名第 %d 波）"
		% [GameState.endless_board_entries().size(), int(top.get("wave", 0))])

	# 还原现场并落盘，避免把测试结果写进玩家的真实存档
	GameState.codex = codex_before
	GameState.endless_runs = runs_before
	GameState.endless_best_wave = best_before
	GameState.endless_best_time = time_before
	GameState.endless_best_kills = kills_before
	GameState.endless_board = board_before
	GameState.codex_writable = writable_before
	GameState.save_game()
	# 还原真实路径并删掉临时存档。少了这一步，本测试每次运行都会往
	# 玩家存档里塞 7 条假的轮回纪录（历史遗留：排行榜曾变成 5 条一模一样的
	# "16|160.0|106|26"，那就是连着跑了好几次测试的结果）。
	GameState.save_path = path_before
	_drop_temp_save()


# ---------------- 武器 ----------------

func _test_weapons() -> void:
	print("[CONTENT] ---- 武器 ----")
	var ids: Array[String] = []
	for k in UpgradeDB.WEAPONS:
		ids.append(String(k))
	ids.sort()
	for wid in ids:
		var card := "w_" + wid
		var up := UpgradeDB.get_upgrade(card)
		if up.is_empty():
			_errors.append("武器 %s 在 WEAPONS 中存在，但卡池缺少 %s" % [wid, card])
			continue
		# 逐件单独装载，避免某件武器崩掉后连带掩盖其它武器的结果
		var owned_before: Dictionary = _player.owned.duplicate()
		for _i in range(WEAPON_LEVEL):
			_player.apply_upgrade(card)
		_spawn_dummies(6)
		await _frames(TICK_FRAMES)
		var inst := _find_weapon(wid)
		if inst == null:
			_errors.append("武器 %s 未生成实例" % wid)
		else:
			_weapons_done += 1
			print("[CONTENT] ✓ %s（%s）Lv.%d 实例运行正常" % [
				String(UpgradeDB.WEAPONS[wid]["name"]), wid, WEAPON_LEVEL
			])
		# 还原，让下一件武器在干净状态下测试
		_player.owned = owned_before
		_player.recalc_stats()


## 可走区域（v1.0）
##
## 这一组守的是"边界真的存在，而且钳制之后一定还在里面"。
## 很容易写出"看起来有墙、跑过去却穿出去"的实现：clamp 的最近点求解在凹角
## 和窄缝处会退化，退化成返回边界点（= 站在墙上）或干脆返回原值（= 穿出去）。
## 所以这里用**随机撒点 + 断言全部落在区域内**来兜，不靠肉眼。
func _test_arena() -> void:
	print("[CONTENT] ---- 可走区域 ----")
	var total := LevelDB.level_count()
	for i in range(total + 1):
		var li := (LevelDB.ENDLESS_INDEX if i == total else i)
		var spec := LevelDB.arena_of(li)
		var tag := "区域%d" % i
		var hw := float(spec.get("hw", 2400.0))
		var hh := float(spec.get("hh", 400.0))
		var pts: PackedVector2Array
		if String(spec.get("kind", "band")) == "dumbbell":
			pts = ArenaShape.make_dumbbell(hw, hh,
				float(spec.get("waist", hw * 0.3)), float(spec.get("corridor", 220.0)))
		else:
			pts = ArenaShape.make_band(hw, hh,
				float(spec.get("ripple", 0.0)), float(spec.get("neck", 0.0)), 20261030 + li)
		var a := ArenaShape.new()
		add_child(a)
		a.setup(pts, null, Color.WHITE, 64.0)
		_expect("%s 多边形有效" % tag, a.is_valid(), "%d 个顶点" % pts.size())
		var b := a.bounds()
		# 设计的基调：上下窄、左右长。宽高比小于 3 就说明这个关卡的形状不合适。
		_expect("%s 左右远大于上下" % tag, b.size.x > b.size.y * 3.0,
				"%.0f x %.0f" % [b.size.x, b.size.y])
		_expect("%s 中心点在区域内" % tag, a.contains(b.get_center()), str(b.get_center()))

		# 撒点：区域外 500px 的范围内随机取点，钳制后必须全部回到区域内
		var rng := RandomNumberGenerator.new()
		rng.seed = 991
		var bad := 0
		var worst := 0.0
		for _k in range(300):
			var p := Vector2(
				rng.randf_range(b.position.x - 500.0, b.end.x + 500.0),
				rng.randf_range(b.position.y - 500.0, b.end.y + 500.0))
			var q := a.clamp_point(p, 18.0)
			if not a.contains(q, 0.5):
				bad += 1
				worst = maxf(worst, a.distance_to_edge(q))
		_expect("%s 钳制后仍在区域内" % tag, bad == 0,
				"%d 个点出界" % bad if bad > 0 else "300/300")

		# 区域内点不该被乱动
		var inside := b.get_center()
		_expect("%s 区域内点不被挪动" % tag, a.clamp_point(inside, 18.0) == inside,
				str(inside))

		# 刷怪点：必须落在区域内，且（在够大的地图上）离玩家不小于下限
		var sp := a.spawn_point(Vector2.ZERO, 400.0, 900.0, 24.0)
		_expect("%s 刷怪点在区域内" % tag, a.contains(sp, 1.0), str(sp))
		a.queue_free()


## 精英 / Boss 落点（v1.0）
##
## 这一条是补漏：普通小兵改成"区域内采样"之后，精英还在用老的 560px 圆环，
## 而带高只有 660~860，垂直那半边角度全在区域外——
## 表现是 Boss 先出现在墙外、下一帧被硬拽回墙边（镜头外震屏、怪从墙里挤出来）。
## 这种"错一帧就看不见"的问题只能直接调函数验。
func _check_elite_spawn() -> void:
	print("[CONTENT] ---- 精英落点 ----")
	if _main._arena_shape == null:
		_errors.append("精英落点：主场景没有可走区域")
		return
	var before := {}
	for e in Enemy.get_active():
		before[e.get_instance_id()] = true
	_main._spawn_elite("golem", 0.68, {})
	var spawned: Enemy = null
	for e in Enemy.get_active():
		if not before.has(e.get_instance_id()):
			spawned = e
			break
	_expect("精英已生成", spawned != null,
			"场上新增 %d 只" % (Enemy.get_active().size() - before.size()))
	if spawned == null:
		return
	_expect("精英落在可走区域内",
			_main._arena_shape.contains(spawned.global_position, 1.0),
			"%s（区域 %s）" % [str(spawned.global_position), str(_main._arena_shape.bounds())])
	# 顺手验一下距离：不该贴脸出现
	var d := spawned.global_position.distance_to(_main._player.global_position)
	_expect("精英不会贴脸生成", d > 240.0, "%.0f px" % d)


## 升级池永不枯竭（v1.4）
##
## 这一条守的是"Lv.32 时三选一没有牌可发、界面卡死"那个 bug（用户截图）。
## 做法：把所有卡都点到上限，再抽一次，必须仍然发得出 3 张。
## 这类 bug 只在"玩得够久"时出现，手测很难复现，必须用极端状态直接压。
func _test_upgrade_pool() -> void:
	print("[CONTENT] ---- 升级池枯竭防护 ----")
	var keep_w := GameState.chosen_weapon
	var keep_owned := GameState.challenge_owned
	var keep_lv := GameState.challenge_level_lv
	GameState.chosen_weapon = "staff"

	# 极端状态：除通用卡外全部点满
	var maxed := {}
	for up in UpgradeDB.UPGRADES:
		var cap := int(up.get("max", 1))
		if cap > 0:
			maxed[String(up["id"])] = cap
	var got := UpgradeDB.roll_options(maxed, 60, 1, 3)
	_expect("所有有限卡点满后仍能发牌", got.size() == 3,
			"%d 张：%s" % [got.size(), str(got.map(func(c): return c["id"]))])
	# 通用卡必须真的会被发到。
	# 不能要求"每次都有"：所有兵器点满时进化卡权重 320，会把三张位全占掉，
	# 那是合法牌不是空池。真正要保证的是"抽得到"（g_* 是唯一永不枯竭的来源）。
	var saw_generic := false
	for _i in range(50):
		for c in UpgradeDB.roll_options(maxed, 60, 1, 3):
			if String(c["id"]).begins_with("g_"):
				saw_generic = true
	_expect("通用卡抽得到", saw_generic, str(saw_generic))

	# 连抽 200 次都不能有空池
	var empty_times := 0
	for _i in range(200):
		if UpgradeDB.roll_options(maxed, 60, 1, 3).is_empty():
			empty_times += 1
	_expect("连抽 200 次无空池", empty_times == 0, "%d 次空" % empty_times)

	# 技能库关停：所有卡都应视为已解锁
	var locked := ""
	for up in UpgradeDB.UPGRADES:
		if not GameState.is_card_unlocked(String(up["id"])):
			locked += " " + String(up["id"])
	_expect("技能库关停后全部卡可用", locked == "",
			locked if locked != "" else "全部 %d 张" % UpgradeDB.UPGRADES.size())

	# 跨关继承：存进去的构筑能原样恢复
	var build := {"w_staff": 5, "p_damage": 4, "g_hp": 7}
	GameState.carry_build(build, 23)
	var back := GameState.unpack_owned(GameState.pack_owned(GameState.challenge_owned))
	_expect("构筑能打包回读", back == build, str(back))
	_expect("等级一并继承", GameState.challenge_level_lv == 23, str(GameState.challenge_level_lv))
	var p := load("res://player.tscn").instantiate() as Player
	add_child(p)
	await get_tree().process_frame
	_expect("新一关沿用旧构筑", int(p.owned.get("g_hp", 0)) == 7 and int(p.level) == 23,
			"lv=%d owned=%s" % [int(p.level), str(p.owned.keys())])
	p.queue_free()
	await get_tree().process_frame

	GameState.chosen_weapon = keep_w
	GameState.challenge_owned = keep_owned
	GameState.challenge_level_lv = keep_lv


## 障碍物图标家族（v1.6）
##
## 守的是"家族完整"：4 型 × 3 阶一张都不能少。
## 少一张不会报错——主场景会静默地从池子里跳过它，
## 表现是"关卡里只剩两三种障碍物"，几乎不可能靠肉眼发现。
func _check_obstacle_icons() -> void:
	print("[CONTENT] ---- 障碍物图标家族 ----")
	var expect := {"rock": [32, 48, 64], "boulder": [32, 48, 64],
		"stump": [32, 48, 64], "stele": [32, 48, 64]}
	var missing := ""
	var n := 0
	for kind in expect:
		for base in expect[kind]:
			var path := "res://assets/tiles/obs_%s_%d.png" % [kind, base]
			if not ResourceLoader.exists(path):
				missing += " " + path.get_file()
				continue
			var tex := load(path) as Texture2D
			if tex == null:
				missing += " " + path.get_file() + "(载入失败)"
				continue
			n += 1
			var w := tex.get_width()
			var h := tex.get_height()
			if w != base or h != base:
				_errors.append("%s 尺寸应为 %dx%d，实际 %dx%d"
					% [path.get_file(), base, base, w, h])
	_expect("12 张图标齐全且尺寸正确", missing == "",
		missing if missing != "" else "%d 张" % n)


## 挑战 / 商城（v1.0）
##
## 这一组守的是四件"错了不会报错、只会让游戏变得没意义"的事：
##   1. 未解锁的卡漏进升级池 → 商城形同虚设；
##   2. 点数不够也能解锁 → 技能点变成摆设；
##   3. 死亡以后解锁/点数没清 → 单命压力消失；
##   4. 死亡把挑战纪录一起清了 → 唯一该留下的东西没了。
##
## headless 下 unlock_gate 默认是关的（要跑完整卡池的平衡基线），
## 所以这里必须临时打开才能验闸门本身。
func _test_challenge() -> void:
	print("[CONTENT] ---- 挑战 / 商城 ----")
	var gate := GameState.unlock_gate
	var pts := GameState.skill_points
	var unl: Dictionary = GameState.unlocked_cards.duplicate()
	var ban := GameState.bananas
	var hp := GameState.challenge_hp
	var coins := GameState.coins
	var bl := GameState.challenge_best_level
	var bk := GameState.challenge_best_kills
	GameState.unlock_gate = true
	GameState.skill_points = 0
	GameState.unlocked_cards.clear()
	GameState.bananas = 0
	GameState.coins = 400

	# 技能库（卡牌解锁）已暂时关停：下面这些断言测的是"没解锁的卡买不了 / 点数够才能买"，
	# 关停后所有卡都算已解锁，断言必然失败。代码保留，SKILL_LIB_ENABLED 改回 true 就自动恢复。
	if not GameState.SKILL_LIB_ENABLED:
		print("[CONTENT] —— 技能库已关停，跳过解锁相关断言 ——")
	else:
		# ---- 解锁闸门 ----
		_expect("开局自带卡默认解锁", GameState.is_card_unlocked("w_staff"), "w_staff")
		_expect("高级卡初始是锁的", not GameState.is_card_unlocked("w_cannon"), "w_cannon")
		_expect("点数不足时买不了", not GameState.unlock_card("w_cannon", 10), "应为 false")
		GameState.skill_points = 10
		var ok := GameState.unlock_card("w_cannon", 10)
		_expect("点数够就能买", ok, str(ok))
		_expect("买完扣点", GameState.skill_points == 0, str(GameState.skill_points))
		_expect("买完立刻解锁", GameState.is_card_unlocked("w_cannon"), "w_cannon")
		_expect("重复购买被拒", not GameState.unlock_card("w_cannon", 10), "应为 false")

		# ---- 未解锁的卡不能进升级池 ----
		GameState.unlocked_cards.clear()
		var pool_ids := {}
		for _i in range(120):
			for c in UpgradeDB.roll_options({}, 10, 0, 3):
				pool_ids[String(c["id"])] = true
		var leak := ""
		for id in pool_ids:
			if not GameState.is_card_unlocked(String(id)):
				leak += " %s" % String(id)
		_expect("未解锁的卡不进升级池", leak == "",
				leak if leak != "" else "%d 种全部合法" % pool_ids.size())
		# 已经拿过层数的卡即使锁着也要能继续升级，否则"手里有、升不了"
		var owned_one := {"w_bow": 1}
		var seen_bow := false
		for _i in range(60):
			for c in UpgradeDB.roll_options(owned_one, 10, 1, 3):
				if String(c["id"]) == "w_bow":
					seen_bow = true
		_expect("已持有的卡即使锁着也能继续升级", seen_bow, str(seen_bow))

	# ---- 香蕉 ----
	GameState.bananas = 2
	var healed := GameState.eat_banana(100.0, 50.0)
	_expect("吃香蕉按比例回血", absf(healed - 100.0 * GameState.BANANA_HEAL_PCT) < 0.01,
			"%.2f" % healed)
	_expect("吃一根少一根", GameState.bananas == 1, str(GameState.bananas))
	_expect("满血时吃不到", GameState.eat_banana(100.0, 100.0) == 0.0, "应为 0")
	GameState.bananas = 0
	_expect("没香蕉时吃不到", GameState.eat_banana(100.0, 10.0) == 0.0, "应为 0")
	var bought := GameState.buy_banana()
	_expect("香蕉币能换香蕉", bought and GameState.bananas == 1, str(bought))

	# ---- 死亡清零，但挑战纪录留着 ----
	GameState.skill_points = 9
	GameState.unlocked_cards["w_bow"] = true
	GameState.bananas = 3
	GameState.challenge_best_level = 0
	GameState.challenge_best_kills = 0
	GameState.record_challenge(2, 123)
	GameState.wipe_challenge()
	_expect("死亡清空技能点", GameState.skill_points == 0, str(GameState.skill_points))
	_expect("死亡清空已解锁卡", GameState.unlocked_cards.is_empty(),
			str(GameState.unlocked_cards.keys()))
	_expect("死亡清空香蕉", GameState.bananas == 0, str(GameState.bananas))
	_expect("挑战纪录保留",
			GameState.challenge_best_level == 2 and GameState.challenge_best_kills == 123,
			"%d 关 / %d 杀" % [GameState.challenge_best_level, GameState.challenge_best_kills])

	# ---- 跨关血量 ----
	GameState.carry_hp(37.5)
	_expect("跨关血量记住", is_equal_approx(GameState.challenge_hp, 37.5),
			str(GameState.challenge_hp))

	# ---- 跨关血量 / 技能点必须落盘 ----
	# 不落盘的话"关掉网页再进来"等于回满血，单命规则被刷新绕过。
	var path_save := GameState.save_path
	var w_save := GameState.codex_writable
	_drop_temp_save()
	GameState.save_path = TEMP_SAVE
	GameState.codex_writable = true
	GameState.carry_hp(42.0)
	GameState.skill_points = 7
	GameState.save_game()
	GameState.challenge_hp = -1.0
	GameState.skill_points = 0
	GameState.load_save()
	_expect("跨关血量能落盘回读", is_equal_approx(GameState.challenge_hp, 42.0),
			str(GameState.challenge_hp))
	_expect("技能点能落盘回读", GameState.skill_points == 7, str(GameState.skill_points))
	GameState.save_path = path_save
	GameState.codex_writable = w_save
	_drop_temp_save()

	# ---- 技能点产出（v1.1）----
	# 抽成 GameState.skill_per_level 是为了配平，但配平旋钮最容易变成"改了没生效"：
	# main.gd 里要是还写着常数 1，这个变量就永远只是个摆设。
	_expect("技能点产出默认 1 点/级", GameState.skill_per_level == 1,
			str(GameState.skill_per_level))
	var main_src := _read_source("res://main.gd")
	_expect("main.gd 走 GameState.skill_per_level 加点（不是写死 1）",
			main_src.contains("add_skill_points(GameState.skill_per_level)"),
			"未找到调用")
	_expect("main.gd 在开局采下 carried / start_hp_pct",
			main_src.contains("_carried_in = GameState.challenge_hp > 0.0")
				and main_src.contains("_start_hp_pct = _player.health"),
			"修行录两条挑战道行依赖它")
	_expect("main.gd 在死亡时写下 wiped_once 标记",
			main_src.contains("GameState.set_flag(\"wiped_once\", true)"),
			"「从头再来」读它")
	# 终章通关必须收尾这一趟：不收的话 challenge_hp 带着终章的伤，
	# 下一趟开第一关会带伤开局，而 challenge_level 停在 4 会让「起行」永不播出。
	# 只看"终章收尾"那一小段：死亡分支里也有 wipe_challenge 与 coins = 0，
	# 整段一起 grep 会把"通关也把币清了"这个错误放过去。
	# 取命中位置往后 500 字符——够装下那段注释与紧随其后的 wipe 调用。
	var settle := main_src.split("func _settle_challenge")[1] if main_src.contains("func _settle_challenge") else ""
	var i_end := settle.find("level_index >= LevelDB.level_count() - 1")
	var chunk := settle.substr(i_end, mini(500, settle.length() - i_end)) if i_end >= 0 else ""
	_expect("终章通关会收尾这一趟（wipe，但不清香蕉币）",
			i_end >= 0 and chunk.contains("GameState.wipe_challenge()")
				and not chunk.contains("coins = 0"),
			"缺收尾分支" if i_end < 0 else "收尾段内容不符")

	# ---- 挑战台词（v1.1）----
	_expect("挑战台词 5 句齐全", int(LoreDB.table_sizes().get("CHALLENGE", 0)) == 5,
			str(LoreDB.table_sizes().get("CHALLENGE", 0)))
	var cl_empty := true
	for k in ["start", "carry", "critical", "wipe", "clear"]:
		var cl := LoreDB.challenge_line(k)
		var ls: Array = cl.get("lines", [])
		if ls.is_empty() or String(cl.get("title", "")) == "":
			cl_empty = false
			_errors.append("挑战台词「%s」缺标题或正文" % k)
	_expect("五句台词都有标题与正文", cl_empty, "")
	_expect("未知 key 返回空字典（让调用方自己跳过）",
			LoreDB.challenge_line("nope").is_empty(), "应为空")

	# 合并口径：带伤 → 接 carry / critical；血线告急 → critical；第一关首次 → start
	var plain := LoreDB.challenge_intro(1, -1.0, 100.0)
	var intro1 := LoreDB.level_intro(1)
	_expect("不带伤进非首关：只给关卡台词",
			(plain.get("lines", []) as Array).size() == (intro1.get("lines", []) as Array).size(),
			"%d vs %d" % [(plain.get("lines", []) as Array).size(),
				(intro1.get("lines", []) as Array).size()])
	var carried_l := LoreDB.challenge_intro(1, 80.0, 100.0)
	_expect("带伤续行：台词比关卡台词长",
			(carried_l.get("lines", []) as Array).size() > (intro1.get("lines", []) as Array).size(),
			"未接上 carry")
	var carried_c := LoreDB.challenge_intro(1, 20.0, 100.0)
	var cc_lines: Array = carried_c.get("lines", [])
	_expect("血线告急时换成更急的一句",
			cc_lines.size() > 0 and String(cc_lines[cc_lines.size() - 1]).contains("跑不动"),
			String(cc_lines[cc_lines.size() - 1]) if cc_lines.size() > 0 else "空")
	GameState.challenge_level = 0
	var start_l := LoreDB.challenge_intro(0, -1.0, 100.0)
	var sl_lines: Array = start_l.get("lines", [])
	_expect("第一次出发：接上「起行」",
			sl_lines.size() > (LoreDB.level_intro(0).get("lines", []) as Array).size(),
			"未接上 start")

	# ---- 还原现场 ----
	GameState.unlock_gate = gate
	GameState.skill_points = pts
	GameState.unlocked_cards = unl
	GameState.bananas = ban
	GameState.challenge_hp = hp
	GameState.coins = coins
	GameState.challenge_best_level = bl
	GameState.challenge_best_kills = bk


## 战斗音乐（v1.5）
##
## 守三件事：曲子能加载、**循环真的打开了**、长度对得上 BPM 与小节数。
## 循环开关最容易掉：.import 里改的是"导入时"的默认值，一旦重新导入或换文件
## 就会回到默认（Detect From WAV），而 WAV 本身没有循环标记 —— 于是音乐放一遍就停，
## 而且不会报任何错。所以这里直接查运行时资源的 loop_mode。
func _test_music() -> void:
	print("[CONTENT] ---- 战斗音乐 ----")
	var st := load("res://assets/audio/battle_loop_150bpm.wav") as AudioStreamWAV
	if st == null:
		_errors.append("战斗音乐加载失败")
		return
	_expect("循环模式已打开", st.loop_mode == AudioStreamWAV.LOOP_FORWARD,
			"loop_mode=%d（0=关闭 1=正向 2=往返 3=倒放）" % int(st.loop_mode))
	# 150 BPM × 4 拍 × 20 小节 = 80 拍 = 32.0 秒
	var want := 32.0
	var got := st.get_length()
	_expect("长度 = 20 小节", absf(got - want) < 0.05, "%.3f s（应为 %.1f）" % [got, want])
	_expect("单声道（省一半包体）", not st.stereo, str(st.stereo))
	# ⚠️ 这条是血泪：loop_end = -1（"到末尾"）在 Godot 4.6 上会让播放器
	# 不到 1 秒就自行停止，playing 变 false、位置归零，且**不报错**。
	# 必须写成真实帧数。
	var frames := int(round(st.get_length() * float(st.mix_rate)))
	_expect("循环终点是真实帧数（不能写 -1）", st.loop_end > 0 and absi(st.loop_end - frames) <= 2,
		"loop_end=%d 应为 %d" % [st.loop_end, frames])
	print("[CONTENT] ok 战斗音乐 %.2fs / %d Hz / 循环已开" % [got, int(st.mix_rate)])


## 单兵器锁定（v1.3）
##
## 这一轮的核心规则：一整轮只玩一把兵器，锁到死。
## 它有三条容易写错的边界，全在这里守住：
##   1. 抽卡不能抽重复、必须都来自 WEAPONS 表；
##   2. 锁定之后，**别的兵器的卡不许进升级池**（否则等于中途换兵器）；
##   3. 死亡必须把锁解开（否则下一轮强制玩同一把，等于规则失效）。
func _test_weapon_lock() -> void:
	print("[CONTENT] ---- 单兵器锁定 ----")
	var keep := GameState.chosen_weapon

	# 1) 抽三张不重复
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var c3 := UpgradeDB.random_weapon_choices(3, rng)
	_expect("抽三张兵器卡", c3.size() == 3, "%d 张：%s" % [c3.size(), str(c3)])
	var uniq := {}
	for id in c3:
		uniq[id] = true
		if not UpgradeDB.WEAPONS.has(id):
			_errors.append("抽到了不存在的兵器：%s" % id)
	_expect("三张不重复", uniq.size() == c3.size(), str(uniq.size()))
	# 稀有度星级
	_expect("星级随稀有度", UpgradeDB.rarity_stars("staff") == 3
		and UpgradeDB.rarity_stars("bow") == 4
		and UpgradeDB.rarity_stars("thunder") == 5,
		"普通3/稀有4/史诗5")

	# 2) 锁定后别的兵器不进池
	GameState.chosen_weapon = "bow"
	var leak := ""
	for _i in range(80):
		for c in UpgradeDB.roll_options({}, 10, 1, 3):
			var id := String(c["id"])
			if not id.begins_with("w_"):
				continue
			if id != "w_bow":
				leak += " " + id
	_expect("锁定后只出本命兵器的卡", leak == "",
		leak if leak != "" else "80 次三选一，只出现 w_bow")
	# 本命兵器必须真的出得来（否则就是"锁住了但抽不到"，比不锁还糟）
	var got_bow := false
	for _i in range(80):
		for c in UpgradeDB.roll_options({}, 10, 1, 3):
			if String(c["id"]) == "w_bow":
				got_bow = true
	_expect("本命兵器能被抽到", got_bow, str(got_bow))

	# 3) 玩家只挂一把兵器
	# ⚠️ 必须先清掉"跨关继承"的构筑：本轮新增了 carry_build，
	# 主场景跑完一局会把上一套构筑写进 challenge_owned，
	# 不清的话这里量到的就是"上一关带过来的"而不是"开局该有的"。
	var keep_build := GameState.challenge_owned
	var keep_lv := GameState.challenge_level_lv
	GameState.challenge_owned = {}
	GameState.challenge_level_lv = 1
	GameState.chosen_weapon = "bow"
	var p := load("res://player.tscn").instantiate() as Player
	add_child(p)
	await get_tree().process_frame
	var wcount := 0
	for k in p.owned:
		if String(k).begins_with("w_"):
			wcount += 1
	_expect("开局只挂一把兵器", wcount == 1, "%d 把：%s" % [wcount, str(p.owned.keys())])
	_expect("挂的是选定的那把", int(p.owned.get("w_bow", 0)) == 1, str(p.owned.keys()))
	p.queue_free()
	await get_tree().process_frame
	GameState.challenge_owned = keep_build
	GameState.challenge_level_lv = keep_lv

	# 4) 死亡解锁
	GameState.chosen_weapon = "bow"
	GameState.wipe_challenge()
	_expect("死亡后解锁兵器", GameState.chosen_weapon == "", str(GameState.chosen_weapon))

	GameState.chosen_weapon = keep


## 单兵器法则的经验补偿（v1.14「一根棍子的道理」）
##
## 为什么要单独钉一条：这条规则改的是**经验曲线**，它不改变任何一次攻击的表现，
## 所以"改坏了"的形态不是崩溃，而是"通关率悄悄变成 0%"或者"五兵器口径被重复加成"。
## 后者尤其隐蔽——模拟里 --freepool 会把 chosen_weapon 清空，正是靠这条断言
## 才能保证"清空 = 不吃补偿"这件事没有被别的路径破坏。
func _test_solo_xp() -> void:
	print("[CONTENT] ---- 单兵器经验补偿 ----")
	var keep := GameState.chosen_weapon
	var up := UpgradeDB.get_upgrade("w_staff")
	_expect("兵器卡上限走规则常量",
		UpgradeDB.card_max(up) == UpgradeDB.WEAPON_MAX_LEVEL,
		"%d / %d" % [UpgradeDB.card_max(up), UpgradeDB.WEAPON_MAX_LEVEL])
	_expect("通用卡仍是无限上限", UpgradeDB.card_max(UpgradeDB.get_upgrade("g_damage")) <= 0,
		str(UpgradeDB.card_max(UpgradeDB.get_upgrade("g_damage"))))

	# 锁定 → 不锁，同一实例两次重算，比值必须正好是 SOLO_XP_MULT
	var p := _player
	GameState.chosen_weapon = ""
	p.recalc_stats()
	var free_xp := float(p.stat("xp_mult"))
	GameState.chosen_weapon = "staff"
	p.recalc_stats()
	var solo_xp := float(p.stat("xp_mult"))
	var ratio := solo_xp / maxf(free_xp, 0.0001)
	_expect("锁定本命后经验倍率 ×%.2f" % Player.SOLO_XP_MULT,
		is_equal_approx(ratio, float(Player.SOLO_XP_MULT)),
		"实测 ×%.3f（%.3f → %.3f）" % [ratio, free_xp, solo_xp])
	# 补偿必须真的落到 gain_xp 上，而不只是躺在 stats 里。
	# 把 xp_to_next 临时顶到天上，避免这 10 点经验顺手触发一次升级、
	# 把 xp 清零导致断言读到 0（升级会扣经验，这是设计行为，不是 bug）。
	if not p.is_dead:
		var xp_before := int(p.xp)
		var next_before := int(p.xp_to_next)
		p.xp = 0
		p.xp_to_next = 9999999
		p.gain_xp(10)
		var gained := int(p.xp)
		p.xp = xp_before
		p.xp_to_next = next_before
		var want := int(round(10.0 * solo_xp * float(p.xp_mult_bonus)))
		_expect("经验真的按补偿入账", gained == want,
			"10 点经验 → %d 点（期望 %d，倍率 %.2f）" % [gained, want, solo_xp])
	GameState.chosen_weapon = keep


## 障碍物（v1.0）
##
## 摆放是随机的，但不该出现"石堆卡在墙外""石堆堵住出生点"。
## 这两条都是肉眼很难稳定复现的（换一局位置又变了），所以用真实关卡实例直接查。
func _check_obstacles() -> void:
	print("[CONTENT] ---- 障碍物 ----")
	var spec := LevelDB.arena_of(_main.level_index)
	var want := int(spec.get("rocks", 0))
	_expect("按关卡参数摆够石堆", int(_main._obstacle_count) == want,
			"%d / %d" % [int(_main._obstacle_count), want])
	var outside := 0
	var near_spawn := 0
	var n := 0
	for c in _main.get_children():
		if not (c is Obstacle):
			continue
		n += 1
		var p: Vector2 = (c as Obstacle).global_position
		if _main._arena_shape == null or not _main._arena_shape.contains(p, 1.0):
			outside += 1
		if p.distance_to(Vector2.ZERO) < 280.0:
			near_spawn += 1
	_expect("石堆都在可走区域内", outside == 0, "%d / %d 在区域外" % [outside, n])
	_expect("石堆不堵出生点", near_spawn == 0, "%d 个离出生点太近" % near_spawn)


## 逐日弓（v0.9.2）
##
## 这条测试存在的唯一理由：弓的"延迟出弦"只在拉弓后的 0.09 秒里发生。
## 平时它藏在 tick 的队列里，一旦 _fire 拼错方法名或者条件写反，
## 表现是"人物会拉弓、但永远没有箭"，战斗里极难判定是 bug 还是运气。
## 所以直接推一次 tick 把队列走到底。
func _check_bow() -> void:
	print("[CONTENT] ---- 逐日弓 ----")
	var keep: Dictionary = _player.owned.duplicate()
	_player.owned = {"w_bow": 1}
	_player.recalc_stats()
	if _player.weapons == null:
		_errors.append("逐日弓：玩家没有 WeaponManager")
		return
	_player.weapons.sync_levels(_player.owned)
	var inst := _find_weapon("bow")
	if inst == null:
		_errors.append("逐日弓未生成实例")
		_player.owned = keep
		_player.recalc_stats()
		return
	_spawn_dummies(3)
	await _frames(2)

	# headless 的帧间隔不受 vsync 限制，2 帧就可能超过 DRAW_DELAY，
	# 箭在 await 期间就飞出去了。所以下面不再 await，手动把冷却与队列清零后
	# 同步推两次 tick —— 这样"队列里挂着箭"这一刻一定能观察到。
	inst.set("timer", 0.0)
	inst.set("_queue", [])
	inst.call("tick", 0.0)
	var q1: Array = inst.get("_queue")
	_expect("逐日弓拉弓后箭挂在队列里", q1.size() >= 1, "队列 %d" % q1.size())

	# 推过 DRAW_DELAY：队列排空，且场上真的多了一支箭
	var host: Node = _player.weapons.world()
	if host == null:
		host = _player.weapons
	var pre := {}
	for c in host.get_children():
		pre[c.get_instance_id()] = true
	inst.call("tick", 0.2)
	var q2: Array = inst.get("_queue")
	var fresh := 0
	for c in host.get_children():
		if not pre.has(c.get_instance_id()):
			fresh += 1
	_expect("逐日弓拉满后队列排空", q2.is_empty(), "队列 %d" % q2.size())
	_expect("逐日弓出弦后场上多了一支箭", fresh >= 1, "新增 %d 个节点" % fresh)

	# 通灵形态必须是扇形三箭（否则 evolved 分支等于没接）
	var before: Dictionary = inst.call("power_snapshot") as Dictionary
	_player.apply_upgrade("e_bow")
	var evo_inst := _find_weapon("bow")
	var after: Dictionary = evo_inst.call("power_snapshot") as Dictionary
	_expect("逐日弓通灵后多出两支箭",
			float(after.get("shots", 0.0)) == float(before.get("shots", 0.0)) + 2.0,
			"%s -> %s" % [before.get("shots"), after.get("shots")])

	_player.owned = keep
	_player.recalc_stats()


func _find_weapon(wid: String) -> Node:
	if _player.weapons == null:
		return null
	for w in _player.weapons.get_weapons():
		if w != null and w.weapon_id == wid:
			return w
	return null


# ---------------- 被动 ----------------

func _test_passives() -> void:
	print("[CONTENT] ---- 被动 ----")
	for up in UpgradeDB.UPGRADES:
		if String(up["kind"]) != "passive":
			continue
		var id := String(up["id"])
		# 取到该卡允许的最大层数，确保所有分支（含边界）都被走过
		var mx := int(up.get("max", 1))
		var before: Dictionary = _player.stats.duplicate()
		for _i in range(mx):
			_player.apply_upgrade(id)
		_spawn_dummies(4)
		await _frames(2)
		var changed := false
		for k in _player.stats:
			if absf(float(_player.stats[k]) - float(before.get(k, 0.0))) > 0.0001:
				changed = true
				break
		if not changed:
			_errors.append("被动 %s（%s）满层后没有任何属性变化，疑似未接线" % [
				id, String(up.get("name", id))
			])
		else:
			_passives_done += 1
		# 还原
		_player.owned.erase(id)
		_player.recalc_stats()


# ---------------- 兵器通灵（v0.7） ----------------
#
# 这一组测试的存在理由与 _test_contracts 一致：通灵链路里有三处"错了也不吭声"的地方
#   1. EVOLUTIONS 表漏配一种兵器 → 那件兵器永远没法通灵，谁也不会报错；
#   2. roll_options 忘了把通灵卡拉进池 → 卡片永远不出现，玩家以为还没到条件；
#   3. weapons.gd 里 evolved 标志写了但没人读 → 选完卡片之后跟没选一模一样。
# 前两条靠数据表与抽取断言兜住，第三条靠 power_snapshot() 的数值对比兜住。
func _test_evolutions() -> void:
	print("[CONTENT] ---- 兵器通灵 ----")
	var n_forms := UpgradeDB.EVOLUTIONS.size()
	if n_forms != UpgradeDB.WEAPONS.size():
		_errors.append("通灵形态数 %d 与兵器数 %d 不一致" % [n_forms, UpgradeDB.WEAPONS.size()])
	var sizes: Dictionary = LoreDB.table_sizes()
	if int(sizes.get("EVOLVE_LORE", 0)) != n_forms:
		_errors.append("EVOLVE_LORE 条目数 %d 与通灵形态数 %d 不一致" % [
			int(sizes.get("EVOLVE_LORE", 0)), n_forms
		])

	for wid in UpgradeDB.WEAPONS:
		var id := String(wid)
		var card := UpgradeDB.evolve_id(id)
		var ev: Dictionary = UpgradeDB.EVOLUTIONS.get(id, {})
		if ev.is_empty():
			_errors.append("兵器 %s 没有通灵形态定义" % id)
			continue

		# 表完整性：引子心得必须真实存在，兵器志必须有一条
		var cat := String(ev["catalyst"])
		if UpgradeDB.get_upgrade(cat).is_empty():
			_errors.append("兵器 %s 的引子心得「%s」不在卡池里" % [id, cat])
		if LoreDB.evolve_lore(id).is_empty():
			_errors.append("兵器 %s 缺少通灵兵器志（LoreDB.EVOLVE_LORE）" % id)

		# 条件闸门：等级不足 / 没有引子 / 已通灵 三种情况都必须不成立
		var req := int(ev["req"])
		if UpgradeDB.evolve_ready({"w_" + id: req, cat: 1}, id) != true:
			_errors.append("兵器 %s 满足 Lv.%d + %s 却判定为不可通灵" % [id, req, cat])
		if UpgradeDB.evolve_ready({"w_" + id: req - 1, cat: 1}, id) != false:
			_errors.append("兵器 %s 等级不足时仍判定为可通灵" % id)
		if UpgradeDB.evolve_ready({"w_" + id: req}, id) != false:
			_errors.append("兵器 %s 缺少引子心得时仍判定为可通灵" % id)
		if UpgradeDB.evolve_ready({"w_" + id: req, cat: 1, card: 1}, id) != false:
			_errors.append("兵器 %s 已通灵后仍判定为可通灵（会重复出现同一张卡）" % id)

		# 运行时：同等级下先取未通灵快照，再通灵取一次，逐项对比
		var owned_before: Dictionary = _player.owned.duplicate()
		_player.owned = {"w_" + id: req}
		_player.recalc_stats()
		if _player.weapons != null:
			_player.weapons.sync_levels(_player.owned)
		var inst := _find_weapon(id)
		if inst == null:
			_errors.append("兵器 %s 未生成实例，无法测试通灵" % id)
			_player.owned = owned_before
			_player.recalc_stats()
			continue
		var before: Dictionary = inst.call("power_snapshot") as Dictionary

		_player.owned[cat] = 1
		_player.apply_upgrade(card)
		var after_inst := _find_weapon(id)
		if after_inst == null:
			_errors.append("兵器 %s 通灵后实例丢失" % id)
			_player.owned = owned_before
			_player.recalc_stats()
			continue
		if bool(after_inst.get("evolved")) != true:
			_errors.append("兵器 %s 的 evolved 标志未被 sync_levels 写入" % id)
		var after: Dictionary = after_inst.call("power_snapshot") as Dictionary

		var changed := 0
		for k in after:
			var b := float(before.get(k, 0.0))
			var a := float(after[k])
			if absf(a - b) > 0.0001:
				changed += 1
		# level 与 evolved 本身必然变，要求之外还要有 ≥2 个战斗数值真的动了
		if changed < 3:
			_errors.append("兵器 %s 通灵后只有 %d 项数值变化，疑似 evolved 分支没接上" % [id, changed])
		else:
			_evolve_done += 1
			print("[CONTENT] ✓ %s → %s（%d 项数值提升）" % [
				String(UpgradeDB.WEAPONS[id]["name"]), String(ev["name"]), changed - 2
			])

		# 实跑若干帧：确保通灵后的 itick / 投射物 / _draw 都不会炸
		_spawn_dummies(6)
		await _frames(TICK_FRAMES)
		_player.owned = owned_before
		_player.recalc_stats()
		if _player.weapons != null:
			_player.weapons.sync_levels(_player.owned)

	# 抽取闸门：不满足条件时一次都不该出现
	var cold := {"w_staff": 6}
	for _i in range(20):
		for o in UpgradeDB.roll_options(cold, 30, 1, 3):
			if bool((o as Dictionary).get("evolve", false)):
				_errors.append("未持有引子心得时仍抽到了通灵卡")
	# 满足条件时应该抽得到（20 次仍未出现才算异常——该类卡权重最高，不可能一直落空）
	var warm := {"w_staff": 6, "p_area": 1}
	var appeared := false
	for _i in range(20):
		for o in UpgradeDB.roll_options(warm, 30, 1, 3):
			if String((o as Dictionary).get("id", "")) == "e_staff":
				appeared = true
	if not appeared:
		_errors.append("满足通灵条件但连续 20 次都没抽到通灵卡，卡片没进池")


# ---------------- 敌人 ----------------

func _test_enemy_types() -> void:
	print("[CONTENT] ---- 敌人 ----")
	for key in Enemy.TYPES:
		var t := String(key)
		var e := load("res://enemy.tscn").instantiate() as Enemy
		if e == null:
			_errors.append("敌人场景无法实例化")
			break
		e.global_position = _player.global_position + Vector2(120.0, 0.0)
		# 血量拉到 200 倍：前面的武器测试会在玩家身上留下武器实例，
		# 用原始血量会让小怪在几帧内被打死，被误判成"自行销毁"。
		e.setup(t, 200.0, 1.0, 1.0)
		_main.add_child(e)
		await _frames(TICK_FRAMES)
		if not is_instance_valid(e):
			_errors.append("敌人 %s 在 %d 帧内自行销毁" % [t, TICK_FRAMES])
		else:
			_enemy_types_done += 1
			print("[CONTENT] ✓ 敌人 %s（基础 HP %.0f 速度 %.0f）运行正常" % [
				t, float(Enemy.TYPES[key]["hp"]), float(Enemy.TYPES[key]["speed"])
			])
			e.queue_free()

	# 图鉴覆盖：介绍页按 LoreDB.ENEMY_INFO 逐条列出敌人的血/防/速，
	# 漏掉一种只会"少一行"，不会报错，属于典型的静默缺失，必须在这里挡住。
	var info := LoreDB.enemy_info()
	for key in Enemy.TYPES:
		if not info.has(String(key)):
			_errors.append("敌人 %s 缺少 LoreDB.ENEMY_INFO 图鉴条目" % String(key))
	for key in info:
		if not Enemy.TYPES.has(String(key)):
			_errors.append("图鉴条目「%s」在 Enemy.TYPES 中不存在" % String(key))
	print("[CONTENT] ✓ 敌人图鉴覆盖 %d / %d" % [mini(info.size(), Enemy.TYPES.size()), Enemy.TYPES.size()])


# ---------------- Boss 阶段 ----------------

## Boss id 从 TYPES 里按 behavior 筛出来，而不是写死 "yeti"。
## 第三关加了天道盟大长老之后，写死一个 id 会让新 Boss 完全没有回归覆盖——
## 而"新 Boss 到底会不会进二阶段"恰恰是最容易静默失效的一处。
func _boss_ids() -> Array[String]:
	var ids: Array[String] = []
	for key in Enemy.TYPES:
		if String(Enemy.TYPES[key].get("behavior", "")) == "boss":
			ids.append(String(key))
	ids.sort()
	return ids


## Boss 二阶段必须能在掉到半血时真正触发，否则只是永远不出现的"设计"。
## 直接把血量压到 50% 以下（绕过 apply_damage 的护甲折算与死亡判定），
## 跑几帧后断言 phase==2，并确认切换过程没有崩溃。
func _test_boss_phase() -> void:
	print("[CONTENT] ---- Boss 阶段 ----")
	var ids := _boss_ids()
	if ids.is_empty():
		_errors.append("Enemy.TYPES 中没有任何 behavior=boss 的单位")
		return
	for bid in ids:
		var e := load("res://enemy.tscn").instantiate() as Enemy
		if e == null:
			_errors.append("Boss 场景无法实例化")
			return
		e.global_position = _player.global_position + Vector2(400.0, 0.0)
		e.setup(bid, 1.0, 1.0, 1.0)
		_main.add_child(e)
		await _frames(TICK_FRAMES)
		if not is_instance_valid(e):
			_errors.append("Boss %s 在阶段测试启动时自行销毁" % bid)
			continue
		if e.phase != 1:
			_errors.append("Boss %s 初始阶段应为 1，实为 %d" % [bid, e.phase])
		# 直接压到半血以下，触发二阶段
		e.health = e.max_health * 0.45
		# ⚠️ 不能用"等固定帧数"来判定：_tick_boss 在击退状态下会**提前 return**，
		# 把阶段判定整段跳过。玩家武器一直在打它，击退期间就可能覆盖测试窗口。
		# 改成"轮询到超时"，既不受击退影响，也不会因为帧率抖动而假红。
		var waited := 0
		while waited < 90 and is_instance_valid(e) and e.phase != 2:
			await _frames(1)
			waited += 1
		if not is_instance_valid(e):
			_errors.append("Boss %s 在二阶段切换中崩溃/被销毁" % bid)
			continue
		if e.phase != 2:
			_errors.append("Boss %s 半血后未进入二阶段（phase=%d，等了 %d 帧）"
				% [bid, e.phase, waited])
		else:
			_boss_phase_done += 1
			print("[CONTENT] ✓ Boss %s 半血进入二阶段" % bid)
		e.queue_free()


## Boss 弹幕回归：Boss 按反馈去掉了小怪召唤，主战手段改为弹幕。
## 这里断言三件事：
##   1. 整场战斗 _summon_flags 保持 0（不再召唤）
##   2. 弹幕真的打得出来（enemy_projectile 组里出现弹体）
##   3. 弹体数量与形态匹配：cross 一轮 4 发径向；beam 一轮 5 发同向直线
##      —— 形态配错（例如把 beam 的场记写成 cross）不会报错，只会让终局战
##      变成"什么都没有发生"，所以必须按形态断言。
## 直接把 _next_snowball 压到 0.05 触发起手，跑足蓄势 + 两轮射击的时间。
func _test_boss_barrage() -> void:
	print("[CONTENT] ---- Boss 弹幕 ----")
	for bid in _boss_ids():
		var e := load("res://enemy.tscn").instantiate() as Enemy
		if e == null:
			_errors.append("Boss 场景无法实例化（弹幕测试）")
			return
		e.global_position = _player.global_position + Vector2(400.0, 0.0)
		# 血量拉到 200 倍：前面的武器测试会在玩家身上留下武器实例，
		# 用原始血量可能让 Boss 在 130 帧里被残余输出打死，误判成"自行销毁"。
		e.setup(bid, 200.0, 1.0, 1.0)
		_main.add_child(e)
		await _frames(TICK_FRAMES)
		if not is_instance_valid(e):
			_errors.append("Boss %s 在弹幕测试启动时自行销毁" % bid)
			continue
		e._next_snowball = 0.05
		# ⚠️ 不能靠"数帧"等结果：headless 下帧率不受 vsync 限制，130 帧实测只相当于零点几秒
		# 游戏时间（末态刚进 snow_fire、轮次还是 0，一发都没射出）。
		# 改成按累计游戏时间等待，并轮询状态机，与帧率彻底解耦。
		var waited := 0.0
		var guard := 0
		while waited < 3.5 and guard < 8000:
			await get_tree().process_frame
			waited += get_process_delta_time()
			guard += 1
			if not is_instance_valid(e) or e._snow_volley >= 2:
				break
		if not is_instance_valid(e):
			_errors.append("Boss %s 在弹幕测试中崩溃/被销毁" % bid)
			continue
		if e._summon_flags != 0:
			_errors.append("Boss %s 仍然会召唤小怪（_summon_flags=%d），应已去除" % [bid, e._summon_flags])
		var live := get_tree().get_nodes_in_group("enemy_projectile").size()
		# 期望值按形态给：cross 每轮 4 发、beam 每轮 5 发。
		# 用 >= 而不是 ==：等待期间可能已经打了两轮。
		var need := 5 if e._barrage == "beam" else 4
		if live < need:
			# 失败时把状态机现场一起报出来，否则只知道"没射出"，不知道卡在哪一步
			_errors.append("Boss %s 弹幕未按预期射出（形态=%s 期望≥%d 在飞弹体仅 %d 个）｜末态=%s 状态计时=%.2fs "
				% [bid, e._barrage, need, live, e._state, e._state_time]
				+ "轮次=%d 下次弹幕=%.2fs 下次冲锋=%.2fs 距玩家=%.0f"
				% [e._snow_volley, e._next_snowball, e._next_charge,
					(e.global_position.distance_to(_player.global_position) if _player != null else -1.0)])
		else:
			_boss_barrage_done += 1
			var label := "直线瞳光" if e._barrage == "beam" else "四线旋转"
			print("[CONTENT] ✓ Boss %s %s弹幕正常（形态=%s，在飞弹体 %d 个，且不召唤小怪）" % [bid, label, e._barrage, live])
		e.queue_free()


# ---------------- Boss 二阶段分化（v1.12） ----------------

## 三个 Boss 的二阶段必须**形态互不相同**，而不是同一套"加速"换三次颜色。
##
## 这条断言存在的理由：v0.5–v1.11 期间三个 Boss 的二阶段完全共用一套逻辑
## （冲锋加密 + 弹幕加密），差别只有颜色。退回那种状态不会报错、不会崩，
## 只会让终章战重新变回"更硬的第三关"——所以必须由测试把分化钉死。
func _test_boss_phase2_identity() -> void:
	print("[CONTENT] ---- Boss 二阶段分化 ----")
	var ids := _boss_ids()
	var known := ["rage", "decree", "open_eye"]
	var styles: Array[String] = []
	var names: Array[String] = []
	for bid in ids:
		var e := load("res://enemy.tscn").instantiate() as Enemy
		if e == null:
			_errors.append("Boss 场景无法实例化（二阶段分化测试）")
			return
		e.global_position = _player.global_position + Vector2(400.0, 0.0)
		# 血量放大：前面的武器测试可能留下残余输出，原血量会被打死
		e.setup(bid, 200.0, 1.0, 1.0)
		_main.add_child(e)
		await _frames(TICK_FRAMES)
		if not is_instance_valid(e):
			_errors.append("Boss %s 在二阶段分化测试启动时自行销毁" % bid)
			continue
		var style := String(e._p2_style)
		if not known.has(style):
			_errors.append("Boss %s 的 p2_style=%s 不在已知形态 %s 里" % [bid, style, str(known)])
		styles.append(style)
		# 直接调 _enter_phase2：半血触发链路已由 _test_boss_phase 覆盖，
		# 这里只验"转阶段之后是什么形态"
		e._enter_phase2()
		if e.phase != 2:
			_errors.append("Boss %s 调用 _enter_phase2 后 phase=%d" % [bid, e.phase])
		var nm := String(e.phase2_name())
		if nm.strip_edges().is_empty():
			_errors.append("Boss %s 的二阶段名字为空" % bid)
		names.append(nm)
		e.queue_free()
		await _frames(2)

	if not styles.is_empty():
		var uniq := {}
		for s in styles:
			uniq[s] = true
		if uniq.size() != styles.size():
			_errors.append("Boss 二阶段形态重复：%s（三者必须互不相同，否则分化等于没做）" % str(styles))
		else:
			print("[CONTENT] ✓ 三种二阶段形态互不相同：%s" % str(styles))
	var uniq_name := {}
	for n in names:
		uniq_name[n] = true
	if uniq_name.size() != names.size():
		_errors.append("Boss 二阶段名字重复：%s" % str(names))

	# 台词表：第一关没有阶段 Boss，第 2–4 关必须各有台词
	if not LoreDB.phase2_line(0).is_empty():
		_errors.append("LoreDB.phase2_line(0) 应为空（第一关没有二阶段 Boss）")
	for li in range(1, 4):
		var d: Dictionary = LoreDB.phase2_line(li)
		if d.is_empty() or (d.get("lines", []) as Array).is_empty():
			_errors.append("LoreDB.phase2_line(%d) 缺台词" % li)

	# 接线存活（源码级）：这一层的失败在运行时看不见——
	# 信号没连上 / HUD 没读名字，游戏照跑，只是台词和字永远不出现。
	var mtext := _read_source("res://main.gd")
	if not mtext.contains("phase2_started.connect("):
		_errors.append("main.gd 没有连接 phase2_started —— 二阶段台词永远不会播")
	if not mtext.contains("func _on_boss_phase2"):
		_errors.append("main.gd 缺 _on_boss_phase2 处理函数")
	var htext := _read_source("res://hud.gd")
	if not htext.contains("phase2_name()"):
		_errors.append("hud.gd 没有读 phase2_name() —— 血条不会显示二阶段名")
	_p2_identity_done = styles.size()

	await _test_p2_decree()
	await _test_p2_open_eye()


## 收集当前场上的敌方弹体（弹幕测试与分化测试共用）
func _collect_projectiles() -> Array:
	var out: Array = []
	for c in _main.get_children():
		if c.is_in_group("enemy_projectile"):
			out.append(c)
	return out


func _clear_projectiles() -> void:
	for c in _collect_projectiles():
		c.queue_free()


## 「天条宣判」专项：① 二阶段不再冲锋 ② 一轮扇形正好五道且张开 0.6 rad。
##
## 第 ① 条是这一形态的**全部意义**：它用"减少位移"换"覆盖式弹幕"。
## 若冲锋没被关掉，扇形就变成了纯加码，两边都会变难。
func _test_p2_decree() -> void:
	var bid := ""
	for k in Enemy.TYPES:
		if String(Enemy.TYPES[k].get("p2_style", "")) == "decree":
			bid = String(k)
	if bid.is_empty():
		_errors.append("没有任何 Boss 使用 decree 形态（天条宣判）")
		return
	var e := load("res://enemy.tscn").instantiate() as Enemy
	if e == null:
		_errors.append("Boss 场景无法实例化（decree 测试）")
		return
	e.global_position = _player.global_position + Vector2(400.0, 0.0)
	e.setup(bid, 200.0, 1.0, 1.0)
	_main.add_child(e)
	await _frames(TICK_FRAMES)
	if not is_instance_valid(e):
		_errors.append("Boss %s 在 decree 测试中自行销毁" % bid)
		return
	e._enter_phase2()
	# 跳过 1.1 秒定格咆哮，直接落在 chase 上验"该冲的时候冲不冲"
	e._state = "chase"
	e._state_time = 0.0
	e._next_charge = -100.0
	e._next_snowball = 99.0
	await _frames(60)
	if not is_instance_valid(e):
		_errors.append("Boss %s 在 decree 冲锋抑制测试中崩溃" % bid)
		return
	if e._state == "windup" or e._state == "charge":
		_errors.append("Boss %s 二阶段仍在冲锋（状态=%s），宣判形态应取消冲锋" % [bid, e._state])
	else:
		print("[CONTENT] ✓ %s 二阶段不再冲锋（状态=%s）" % [bid, e._state])

	_clear_projectiles()
	await _frames(2)
	e._snow_angle = 0.0
	e._fire_snow_barrage()
	await _frames(1)
	var shots := _collect_projectiles()
	if shots.size() != 5:
		_errors.append("Boss %s 宣判扇形应为 5 发，实为 %d 发" % [bid, shots.size()])
	else:
		var lo := 99.0
		var hi := -99.0
		for s in shots:
			var d: Vector2 = s.get("dir")
			var a := d.angle()
			lo = minf(lo, a)
			hi = maxf(hi, a)
		if absf((hi - lo) - 0.6) > 0.02:
			_errors.append("Boss %s 宣判扇形张角 %.3f rad，应为 0.60" % [bid, hi - lo])
		else:
			print("[CONTENT] ✓ %s 宣判扇形 5 发、张角 0.60 rad" % bid)
	if e._volley_max() != 4:
		_errors.append("Boss %s 宣判形态一轮应为 4 轮齐射，实为 %d" % [bid, e._volley_max()])
	_clear_projectiles()
	e.queue_free()


## 「睁眼」专项：瞳光从左/右/正前改为「正面两道 + 背后一道」。
## 关键断言是**存在一对方向相反的弹道**——那条背后的光柱才是形态差异本身，
## 少了它，"睁眼"就只是把三道换成两道而已。
func _test_p2_open_eye() -> void:
	var bid := ""
	for k in Enemy.TYPES:
		if String(Enemy.TYPES[k].get("p2_style", "")) == "open_eye":
			bid = String(k)
	if bid.is_empty():
		_errors.append("没有任何 Boss 使用 open_eye 形态（睁眼）")
		return
	var e := load("res://enemy.tscn").instantiate() as Enemy
	if e == null:
		_errors.append("Boss 场景无法实例化（open_eye 测试）")
		return
	e.global_position = _player.global_position + Vector2(400.0, 0.0)
	e.setup(bid, 200.0, 1.0, 1.0)
	_main.add_child(e)
	await _frames(TICK_FRAMES)
	if not is_instance_valid(e):
		_errors.append("Boss %s 在 open_eye 测试中自行销毁" % bid)
		return
	# 一阶段：单条
	if e._beam_dirs(0.0).size() != 1:
		_errors.append("Boss %s 一阶段瞳光应为 1 条，实为 %d" % [bid, e._beam_dirs(0.0).size()])
	e._enter_phase2()
	if e._beam_dirs(0.0).size() != 3:
		_errors.append("Boss %s 睁眼形态瞳光应为 3 条，实为 %d" % [bid, e._beam_dirs(0.0).size()])
	_clear_projectiles()
	await _frames(2)
	e._snow_angle = 0.0
	e._fire_beam_volley()
	await _frames(1)
	var shots := _collect_projectiles()
	# 3 条车道 × 5 发 = 15
	if shots.size() != 15:
		_errors.append("Boss %s 睁眼一轮瞳光应为 15 发（3 道 × 5），实为 %d" % [bid, shots.size()])
	else:
		var dirs: Array[Vector2] = []
		for s in shots:
			var d: Vector2 = s.get("dir")
			if not dirs.has(d):
				dirs.append(d)
		var opposite := false
		var front := 0
		for i in range(dirs.size()):
			if absf(dirs[i].angle()) < 0.6:
				front += 1
			for j in range(i + 1, dirs.size()):
				if dirs[i].dot(dirs[j]) < -0.9:
					opposite = true
		if not opposite:
			_errors.append("Boss %s 睁眼缺少背后那道瞳光（没有方向相反的一对弹道）" % bid)
		elif front != 2:
			_errors.append("Boss %s 睁眼正面应为 2 道，实为 %d" % [bid, front])
		else:
			print("[CONTENT] ✓ %s 睁眼：正面 2 道 + 背后 1 道" % bid)
	if e._volley_max() != 6:
		_errors.append("Boss %s 睁眼一轮应为 6 轮，实为 %d（多出背后那道应扣掉一轮）" % [bid, e._volley_max()])
	_clear_projectiles()
	e.queue_free()


# ---------------- 精英召唤 ----------------

## 搜捕队长 / 执法校尉半血会召唤援军，援军类型由 TYPES.summon 决定。
## 这条链路跨两个文件（enemy._check_summon → main.spawn_minions），
## 且第三个参数是后加的——写错不会报错，只会"援军刷不出来"，属于静默失效。
## 所以这里断言两件事：召唤真的触发了，而且召出来的确实是配置里那种兵。
func _test_summon() -> void:
	print("[CONTENT] ---- 精英召唤 ----")
	var ids: Array[String] = []
	for key in Enemy.TYPES:
		if Enemy.TYPES[key].has("summon") or String(Enemy.TYPES[key].get("behavior", "")) == "warden":
			ids.append(String(key))
	ids.sort()
	if ids.is_empty():
		_errors.append("没有任何会召唤的精英，召唤回归形同虚设")
		return
	for id in ids:
		var e := load("res://enemy.tscn").instantiate() as Enemy
		if e == null:
			_errors.append("敌人场景无法实例化（召唤测试）")
			return
		e.global_position = _player.global_position + Vector2(300.0, 0.0)
		e.setup(id, 1.0, 1.0, 1.0)
		_main.add_child(e)
		await _frames(TICK_FRAMES)
		if not is_instance_valid(e):
			_errors.append("精英 %s 在召唤测试启动时自行销毁" % id)
			continue
		e.health = e.max_health * 0.5
		# 按累计游戏时间等，不数帧：headless 帧率不受 vsync 限制（见弹幕测试里的说明）
		var waited := 0.0
		var guard := 0
		while waited < 2.0 and guard < 4000:
			await get_tree().process_frame
			waited += get_process_delta_time()
			guard += 1
			if not is_instance_valid(e) or e._summon_flags > 0:
				break
		if not is_instance_valid(e):
			_errors.append("精英 %s 在召唤过程中崩溃/被销毁" % id)
			continue
		if e._summon_flags == 0:
			_errors.append("精英 %s 半血后没有触发召唤（_summon_flags 仍为 0）" % id)
			e.queue_free()
			continue
		var want := String(Enemy.TYPES[id].get("summon", "grunt"))
		var found := false
		for other in Enemy.get_active():
			if other != null and is_instance_valid(other) and other != e and other.type_id == want:
				found = true
				break
		if not found:
			_errors.append("精英 %s 召唤的援军类型不是配置里的「%s」（可能刷不出来）" % [id, want])
		else:
			print("[CONTENT] ✓ 精英 %s 半血召唤「%s」援军" % [id, want])
		e.queue_free()


# ---------------- 波次兜底（决断） ----------------

## 「决断」是波次制的最后一道保险：清场超过 30 秒仍打不完，残兵会被挂持续伤害
## 直到死亡。它保证"高护甲 + 玩家不敢贴脸"这种死锁一定能解开。
##
## 这条测试存在的直接原因：main.gd 里把它写成了 `e.aapply_dot(...)`（拼错一个字母），
## 动态调用在解析期不报错，只有真的触发时才打一行 invalid call 然后什么都不做——
## **这道保险从上线起就没生效过**，而所有现有测试都不会覆盖到它
## （冒烟测试只跑 30 秒，恰好卡在触发阈值上；平衡模拟跑得到，但那条 ERROR 埋在几千行日志里）。
##
## 这里直接调一次 _execute_remaining，然后断言敌人血量真的在掉。
func _test_execute_fallback() -> void:
	print("[CONTENT] ---- 波次兜底（决断） ----")
	var e := load("res://enemy.tscn").instantiate() as Enemy
	if e == null:
		_errors.append("敌人场景无法实例化（决断测试）")
		return
	e.global_position = _player.global_position + Vector2(600.0, 0.0)
	# 血量拉到很大：确保测的是"持续伤害在扣血"，而不是"一轮就被打死"这种巧合
	e.setup("grunt", 50.0, 1.0, 1.0)
	_main.add_child(e)
	await _frames(TICK_FRAMES)
	if not is_instance_valid(e):
		_errors.append("敌人在决断测试启动时自行销毁")
		return
	# 重置本波的触发标记，否则前面的波次流程可能已经把它置 true
	_main.set("_executed_this_wave", false)
	var before := e.health
	_main.call("_execute_remaining")
	# 持续伤害每 0.25 秒结算一次，按累计游戏时间等 0.6 秒（不数帧，见弹幕测试说明）
	var waited := 0.0
	var guard := 0
	while waited < 0.6 and guard < 3000:
		await get_tree().process_frame
		waited += get_process_delta_time()
		guard += 1
		if not is_instance_valid(e):
			break
	if not is_instance_valid(e):
		# 血量 30×50=1500，0.6 秒最多掉 25%×1500×0.6=225，不该死
		_errors.append("敌人在决断测试中被秒杀，扣血速度异常")
		return
	if e.health >= before - 0.01:
		_errors.append("「决断」没有造成任何伤害（血量 %.1f → %.1f）：main._execute_remaining 里的"
			% [before, e.health] + " apply_dot 调用可能又拼错了，波次死锁的最后保险失效")
	else:
		print("[CONTENT] ✓ 决断持续伤害生效（0.6 秒内 %.1f → %.1f）" % [before, e.health])
	e.queue_free()


# ---------------- 套装 ----------------

func _test_tag_bonuses() -> void:
	print("[CONTENT] ---- 套装阈值 ----")
	for tag in UpgradeDB.TAGS:
		var t := String(tag)
		var def: Dictionary = UpgradeDB.TAGS[tag]
		var tiers: Dictionary = def.get("tiers", {})
		if tiers.is_empty():
			continue
		# 造出该标签的满层配置，验证两层阈值都能触发且不报错
		var owned_bak: Dictionary = _player.owned.duplicate()
		var need := 0
		for th in tiers:
			need = maxi(need, int(th))
		var pool: Array[String] = []
		for up in UpgradeDB.UPGRADES:
			if String(up.get("tag", "")) == t:
				pool.append(String(up["id"]))
		if pool.is_empty():
			_errors.append("标签 %s 定义了套装效果，但没有任何被动属于该标签" % t)
			continue
		var given := 0
		while given < need:
			for pid in pool:
				if given >= need:
					break
				var up := UpgradeDB.get_upgrade(pid)
				var mx := int(up.get("max", 1))
				var cur := int(_player.owned.get(pid, 0))
				if cur < mx:
					_player.apply_upgrade(pid)
					given += 1
		var counts := UpgradeDB.count_tags(_player.owned)
		_player.recalc_stats()
		var got := int(counts.get(t, 0))
		if got < need:
			_errors.append("标签 %s 只能堆到 %d 层，达不到最高阈值 %d" % [t, got, need])
		else:
			print("[CONTENT] ✓ 标签 %s 达到 %d 层，套装效果已应用" % [String(def["name"]), got])
		_player.owned = owned_bak
		_player.recalc_stats()


# ---------------- 关卡 / 波次配置 ----------------

## 波次表是纯数据，写错敌人 id 不会在启动时报错，
## 只会在打到那一波时刷不出来（或刷出一堆"隐形敌人"）。这里静态全扫一遍。
func _test_levels() -> void:
	print("[CONTENT] ---- 关卡 / 波次配置 ----")
	for li in range(LevelDB.level_count()):
		var lv := LevelDB.level(li)
		var waves: Array = lv.get("waves", [])
		if waves.is_empty():
			_errors.append("关卡 %d（%s）没有波次" % [li, String(lv.get("name", "?"))])
			continue
		var total := 0
		var last_hp := 0.0
		for wi in range(waves.size()):
			var w: Dictionary = waves[wi]
			var spawn: Dictionary = w.get("spawn", {})
			var n := 0
			for key in spawn:
				var t := String(key)
				if not Enemy.TYPES.has(t):
					_errors.append("关卡 %d 第 %d 波引用了不存在的敌人类型「%s」" % [li, wi + 1, t])
					continue
				n += int(spawn[key])
			total += n
			var elites = w.get("elite", "")
			if elites is String:
				if String(elites) != "" and not Enemy.TYPES.has(String(elites)):
					_errors.append("关卡 %d 第 %d 波精英类型「%s」不存在" % [li, wi + 1, String(elites)])
			elif elites is Array:
				for e in elites:
					if not Enemy.TYPES.has(String(e)):
						_errors.append("关卡 %d 第 %d 波精英类型「%s」不存在" % [li, wi + 1, String(e)])
			# 血量倍率必须单调不减：中途回落会让难度曲线出现"变简单"的突兀感
			var hp := float(w.get("hp", 1.0))
			if hp + 0.0001 < last_hp:
				_errors.append("关卡 %d 第 %d 波血量倍率 %.2f 低于前一波 %.2f" % [li, wi + 1, hp, last_hp])
			last_hp = hp
		# 生效倍率 = 表里写的值 × hp_scale × 后段加压，是玩家真正面对的数字。
		# 只打印表里值会让人误判难度（第二关末波表里 5.00，实际 12.0）。
		print("[CONTENT] ✓ %s：%d 波，共 %d 只敌人，末波血量倍率 %.2f（生效 %.2f）" % [
			String(lv.get("name", "?")), waves.size(), total, last_hp,
			LevelDB.effective_hp(li, waves.size() - 1)
		])


# ---------------- 剧情 ----------------

## 剧情是"氛围层"，不会崩游戏，但文本缺失会让章节位置出现一段空白字幕，
## 所以这里把每一条都走一遍：校验字段完整，并真正实例化一次字幕节点播一遍。
func _test_lore() -> void:
	print("[CONTENT] ---- 剧情 ----")
	# ---- 结构完整性 ----
	# LoreDB.ending() 在索引越界时会**静默回退到最后一个结局**，
	# level_intro()/boss_line() 则返回空字典（字幕直接不弹）。
	# 这两种失败都不会报错、不会崩，只会让新加的关卡"没有故事"——
	# 因此必须在这里显式断言数组长度覆盖关卡数。
	var n_lv := LevelDB.level_count()
	var tables := LoreDB.table_sizes()
	# 只校验**按关卡索引取值**的表。table_sizes() 里还有按武器编号（EVOLVE_LORE）
	# 与按分档（RECORD_TIERS 只有 1/2/3+ 三档）取值的，它们与关卡数无关，
	# 混进来断言会误报——v0.10 加武志台词时就撞上了（3 < 4 被判成少写一关）。
	for k in LoreDB.per_level_tables():
		if int(tables.get(k, 0)) < n_lv:
			_errors.append("剧情表 %s 只有 %d 条，少于关卡数 %d（越界会静默回退到上一条结局）"
				% [String(k), int(tables.get(k, 0)), n_lv])
	# 另外三种口径各自单独断言，免得以后新增表又混进上一条
	if int(tables.get("EVOLVE_LORE", 0)) != UpgradeDB.WEAPONS.size():
		_errors.append("通灵台词 %d 条，与武器数 %d 不符"
			% [int(tables.get("EVOLVE_LORE", 0)), UpgradeDB.WEAPONS.size()])
	if int(tables.get("RECORD_FIRST_CLEAR", 0)) != n_lv:
		_errors.append("首次通关台词 %d 条，与关卡数 %d 不符"
			% [int(tables.get("RECORD_FIRST_CLEAR", 0)), n_lv])
	if int(tables.get("RECORD_TIERS", 0)) != 3:
		_errors.append("破纪录台词应有 3 档（1/2/3+），实为 %d 条"
			% int(tables.get("RECORD_TIERS", 0)))

	# ---- 玩家可见名称不得回流旧话语（v1.25 守卫）----
	# v1.24 把敌人/机制全改成黑煞话语，但 hud 兜底名与 Boss 二阶段名各存一份，
	# 曾各漏掉"石像鬼/雪人王/雪原狂怒"三处。这里对玩家真正看得见的两个来源
	# （图鉴 ENEMY_INFO 的 name、phase2_name()）集中设闸，防再次两处各写、慢慢调歪。
	var stale_names: Array[String] = [
		"石像鬼", "雪人王", "巡天将", "巡山将", "天枢校尉", "金甲卫",
		"赤妖", "小妖", "判官", "幽魂", "夜叉", "无面", "棍意", "神级棍法",
		"雪原狂怒", "花果山", "雪线", "幽冥",
	]
	var visible_names: Array[String] = []
	for key in LoreDB.enemy_info():
		visible_names.append(String((LoreDB.enemy_info()[key] as Dictionary).get("name", "")))
	for bid in ["yeti", "tianjiang", "wumian"]:
		var probe := (load("res://enemy.tscn") as PackedScene).instantiate() as Enemy
		if probe != null:
			probe.setup(bid, 1.0, 1.0, 1.0)
			visible_names.append(String(probe.phase2_name()))
			probe.queue_free()
	for vn in visible_names:
		for stale in stale_names:
			if vn.contains(stale):
				_errors.append("玩家可见名称「%s」仍是旧话语「%s」" % [vn, stale])

	var entries: Array[Dictionary] = []
	entries.append(LoreDB.prologue())
	# 关卡制：intro / boss_line / ending 全部按关卡索引取，逐关校验
	for li in range(LevelDB.level_count()):
		entries.append(LoreDB.level_intro(li))
		entries.append(LoreDB.boss_line(li))
		entries.append(LoreDB.ending(li, true))
		entries.append(LoreDB.ending(li, false))
		# 里程碑是稀疏表，很多波次没有——只校验"有内容的那些"
		for wi in range(LevelDB.wave_count(li)):
			var ms := LoreDB.milestone(li, wi)
			if not ms.is_empty():
				entries.append(ms)

	var ok_count := 0
	for d in entries:
		var title := String(d.get("title", ""))
		var lines: Array = d.get("lines", [])
		if title == "" or lines.size() == 0:
			_errors.append("剧情条目缺少 title 或 lines：%s" % title)
			continue
		if not (d.get("color", null) is Color):
			_errors.append("剧情条目「%s」缺少 color" % title)
			continue
		ok_count += 1
	_lore_done = ok_count

	# 真正播一遍：字幕节点必须能实例化、能 play、不会因为字体/布局崩溃
	var scene := load("res://ui/lore_overlay.tscn") as PackedScene
	if scene == null:
		_errors.append("剧情字幕场景 res://ui/lore_overlay.tscn 无法加载")
		return
	var ov := scene.instantiate()
	if ov == null:
		_errors.append("剧情字幕场景无法实例化")
		return
	_main.add_child(ov)
	ov.play(LoreDB.prologue())
	await _frames(3)
	if not is_instance_valid(ov):
		_errors.append("剧情字幕节点在 play 后立刻被销毁，疑似生命周期错误")
	else:
		print("[CONTENT] ✓ 剧情字幕节点可实例化并播放（共校验 %d 条文本）" % _lore_done)
		ov.queue_free()


# ---------------- 工具 ----------------

func _spawn_dummies(n: int) -> void:
	for i in range(n):
		var e := load("res://enemy.tscn").instantiate() as Enemy
		if e == null:
			return
		var a := TAU * float(i) / float(n)
		e.global_position = _player.global_position + Vector2(cos(a), sin(a)) * 70.0
		e.setup("grunt", 6.0, 1.0, 1.0)
		_main.add_child(e)


func _frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame


## 修行录（v0.8）
##
## 两条必须守住的性质：
##   1. 表本身是完整的（id 唯一、分类合法、奖励为正、有名称有描述）；
##   2. 每一条都**真的能被达成**——DEEDS 里加了一条却忘了在 evaluate 里写分支，
##      它就会永远返回 false，玩家一辈子拿不到，而没有任何报错。
##      这类"静默失效"正是 v0.7 修过的 aapply_dot 那一类，所以这里用
##      覆盖式断言堵住：构造几张极端成绩单，要求全部条目至少被其中一张命中。
func _test_deeds() -> void:
	print("[CONTENT] ---- 修行录 ----")
	var seen: Dictionary = {}
	for d in DeedDB.DEEDS:
		var id := String(d["id"])
		if seen.has(id):
			_errors.append("修行录 id 重复：%s" % id)
		seen[id] = true
		if not (DeedDB.CATS as Array).has(String(d["cat"])):
			_errors.append("修行录 %s 的分类「%s」不在 CATS 里" % [id, String(d["cat"])])
		if int(d.get("reward", 0)) <= 0:
			_errors.append("修行录 %s 的奖励必须为正，实际 %d" % [id, int(d.get("reward", 0))])
		if String(d.get("name", "")) == "" or String(d.get("desc", "")) == "":
			_errors.append("修行录 %s 缺名称或描述" % id)
	print("[CONTENT] ✓ 修行录 %d 条，id 唯一 / 分类合法 / 奖励为正" % DeedDB.count())
	if (LoreDB.deed_finale().get("lines", []) as Array).is_empty():
		_errors.append("修行录的收尾字幕（LoreDB.deed_finale）为空")

	# ---- 覆盖率：几张极端成绩单的并集必须命中全部条目 ----
	var saved_flags: Dictionary = GameState.flags.duplicate()
	var saved_meta: Dictionary = GameState.meta.duplicate()
	var saved_codex: Dictionary = GameState.codex.duplicate()
	for i in range(LevelDB.level_count()):
		GameState.flags["cleared_" + String(LevelDB.level(i).get("id", ""))] = true
	for md in GameState.META_DEFS:
		GameState.meta[String(md["key"])] = int(md["max"])
	for eid in LoreDB.enemy_info():
		GameState.codex["enemy/" + String(eid)] = true

	var saved_best_lv := GameState.challenge_best_level
	GameState.challenge_best_level = 4   # 「走得最深」
	GameState.flags["wiped_once"] = true # 「从头再来」
	# v1.14：「九般兵器」读的是跨局记账（weapon_clear_*），成绩单里没有这个量——
	# 这里直接铺三把兵器的通关记录，等价于"用三把兵器各通了一次关"。
	# 不铺的话覆盖率断言会把它判成"永远达不成"，而它其实是可达的。
	for wid in ["staff", "boomerang", "aura"]:
		GameState.flags["weapon_clear_" + String(wid)] = true

	var covered: Dictionary = {}
	# 劫数（v1.16）：从表里现取"赌注"与"保底"两组 id，不写死名字——
	# 劫数表以后增删一条，这里的用例跟着变，不会出现"名字改了所以断言失效"。
	var bet_ids: Array = []
	var safe_ids: Array = []
	for t in TrialDB.TRIALS:
		if bool(t.get("safe", false)):
			safe_ids.append(String(t.get("id", "")))
		else:
			bet_ids.append(String(t.get("id", "")))
	var calm_picks: Array = []
	for i in range(6):
		calm_picks.append(safe_ids[i % safe_ids.size()])
	var cases: Array[Dictionary] = [
		_deed_ctx(true, false, 8, 40, 20),   # 通关、八件兵器、满级
		_deed_ctx(true, false, 1, 20, 20),   # 通关、只带一件兵器、低等级
		_deed_ctx(false, false, 8, 40, 20),  # 倒在最后一波
		# 轮回劫第 40 波，押了 8 道全是赌注 → 三条赌注条目一起点亮
		_deed_ctx(false, true, 8, 40, 40, bet_ids.slice(0, 8)),
		# 同一局数的"克制派"：6 道全是保底、撑到第 30 波 → 只点亮「一笔不签」
		_deed_ctx(false, true, 8, 30, 30, calm_picks),
	]
	# 挑战那条线：单命走到第四关并通关（level_index 3 起才够「三关一口气」）
	var deep := _deed_ctx(true, false, 8, 40, 20)
	deep["level_index"] = 3
	cases.append(deep)
	# 签运（v1.19）：一条**连签三天并斩下**的签局成绩单。
	# 三条签运道行共用这一张：它同时满足"求过 / 通关 / 连续三天"，
	# 单张就能覆盖三条，不必再造两张。
	var sign_case := _deed_ctx(true, false, 8, 40, 20)
	sign_case["daily"] = true
	sign_case["daily_streak"] = 3
	# v1.21：签局通关**不计入关卡进度**——这份成绩单照样要能点亮三条签运，
	# 但绝不能顺带点亮「正式通关」那六条（见下面的反向用例）。
	sign_case["official_clear"] = false
	cases.append(sign_case)
	# 反向：签局的"没通关"不该点亮「上上签」。
	# 覆盖率断言只看并集，抓不到"条件写宽了"，所以这条单独判。
	var sign_lost := _deed_ctx(false, false, 8, 20, 20)
	sign_lost["daily"] = true
	sign_lost["daily_streak"] = 1
	if DeedDB.evaluate("d_sign_clear", sign_lost):
		_errors.append("签局没通关却点亮了「上上签」")
	if DeedDB.evaluate("d_sign_streak", sign_lost):
		_errors.append("只求了一天却点亮了「三日不辍」")
	if DeedDB.evaluate("d_sign_first", _deed_ctx(true, false, 8, 40, 20)):
		_errors.append("常规局（非签局）点亮了「求得一签」")

	# ---- v1.21：签局不点亮"正式通关"那六条 ----
	#
	# 签局带着当天的运气（TrialDB 白给的加成），拿它去点亮
	# 「一器通神 / 通灵问心 / 举重若轻 / 带伤上山 / 三关一口气 / 从头再来」
	# 等于用运气换进度；更糟的是「九般兵器」读的是 main 那个
	# weapon_clear_* 记账——三趟签局 L1 就能凑满三把兵器。
	# 判据统一走 ctx.official_clear（main 算），这里逐条压"不该亮"。
	var sign_clear := _deed_ctx(true, false, 1, 20, 20)
	sign_clear["daily"] = true
	sign_clear["official_clear"] = false
	sign_clear["level_index"] = 3     # 终章也照压：签局不该有"关卡进度"这回事
	for id in ["d_low_level_clear", "d_five_weapons", "d_awaken3",
			"d_trial_hurt", "d_trial_l3", "d_trial_return"]:
		if DeedDB.evaluate(String(id), sign_clear):
			_errors.append("签局通关点亮了正式通关条目 %s" % String(id))
	# 反向的一半：同一个成绩单把 official_clear 换成 true 就必须成立，
	# 否则上面的断言只是证明"条件被写死成 false 了"。
	sign_clear["official_clear"] = true
	for id in ["d_low_level_clear", "d_five_weapons", "d_awaken3",
			"d_trial_hurt", "d_trial_l3", "d_trial_return"]:
		if not DeedDB.evaluate(String(id), sign_clear):
			_errors.append("正式通关条目 %s 在 official_clear=true 时不成立（条件被写死了）"
				% String(id))
	# 缺字段的老成绩单：按 won 与模式位现推，不能因为没这个字段就一条都不亮
	var legacy := _deed_ctx(true, false, 1, 20, 20)
	legacy.erase("official_clear")
	if not DeedDB.evaluate("d_low_level_clear", legacy):
		_errors.append("缺 official_clear 的老成绩单没有按 won 现推（兼容性破了）")
	var legacy_daily := _deed_ctx(true, false, 1, 20, 20)
	legacy_daily.erase("official_clear")
	legacy_daily["daily"] = true
	if DeedDB.evaluate("d_low_level_clear", legacy_daily):
		_errors.append("缺 official_clear 时签局没有被现推成 false")
	print("[CONTENT] ✓ 签局与正式通关条目已隔离（6 条 + 兼容退化）")
	for ctx in cases:
		for id in DeedDB.satisfied(ctx):
			covered[String(id)] = true
	var missed: Array[String] = []
	for d in DeedDB.DEEDS:
		if not covered.has(String(d["id"])):
			missed.append(String(d["id"]))
	if not missed.is_empty():
		_errors.append("修行录有 %d 条在任何成绩单下都达不成（多半是 evaluate 漏了分支）：%s"
			% [missed.size(), "、".join(missed)])
	else:
		print("[CONTENT] ✓ 修行录 %d 条全部可达（覆盖率断言通过）" % DeedDB.count())

	# 武志三条的**反向**用例：上面几张成绩单给的是满值，只能证明"达得到"，
	# 证明不了"不该达成时不达成"——把 >= 写成 <= 覆盖率照样全绿。
	var neg := _deed_ctx(true, false, 8, 40, 20)
	neg["broken"] = 0
	neg["runs"] = 1
	neg["clean"] = false
	for id in ["d_return_path", "d_break_three", "d_clean_record"]:
		if DeedDB.evaluate(id, neg):
			_errors.append("武志道行 %s 在不该达成时返回了 true（条件写反了）" % id)
	# 单独验「干净的一趟」的两个条件是**与**关系：只破纪录但复盘有毛病 → 不算
	var half := _deed_ctx(true, false, 8, 40, 20)
	half["broken"] = 6
	half["clean"] = false
	if DeedDB.evaluate("d_clean_record", half):
		_errors.append("「干净的一趟」在复盘有毛病时仍然达成（应要求破纪录与无毛病同时成立）")
	print("[CONTENT] ✓ 武志三条道行反向用例通过")

	# 劫数四条（v1.16）的反向用例。这几条的条件相互交错
	# （局数够不够 / 是不是全赌 / 波数够不够），覆盖率断言只证明"达得到"，
	# 必须逐条把"不该达成"的情形也钉住。
	var calm6 := _deed_ctx(false, true, 8, 30, 30, calm_picks)
	if DeedDB.evaluate("d_bet_first", calm6):
		_errors.append("「押第一注」在只选保底卡时仍然达成（赌注判定失效）")
	if DeedDB.evaluate("d_bet_all_in", calm6):
		_errors.append("「一路赌到底」在只选保底卡时仍然达成")
	if not DeedDB.evaluate("d_bet_calm", calm6):
		_errors.append("「一笔不签」在 6 道保底卡 + 第 30 波时没有达成")
	var calm_low := _deed_ctx(false, true, 8, 20, 20, calm_picks)
	if DeedDB.evaluate("d_bet_calm", calm_low):
		_errors.append("「一笔不签」在只到第 20 波时仍然达成（波数条件失效）")
	var few := _deed_ctx(false, true, 8, 30, 30, bet_ids.slice(0, 6))
	if DeedDB.evaluate("d_bet_seven", few):
		_errors.append("「七劫在身」在只押 6 道时仍然达成")
	var mixed := _deed_ctx(false, true, 8, 30, 30, bet_ids.slice(0, 4) + [safe_ids[0]])
	if DeedDB.evaluate("d_bet_all_in", mixed):
		_errors.append("「一路赌到底」在夹了一张保底卡时仍然达成（应要求一次保底都没拿）")
	# 正式关卡里不该出现劫数：即使成绩单里被塞了 id，四条也必须判 false
	var formal := _deed_ctx(true, false, 8, 40, 20, bet_ids)
	for id in ["d_bet_first", "d_bet_seven", "d_bet_all_in", "d_bet_calm"]:
		if DeedDB.evaluate(String(id), formal):
			_errors.append("劫数道行 %s 在正式关卡（endless=false）里被判成立" % String(id))
	# 缺字段（老成绩单没有 trials）时四条必须安静地判 false，不能崩
	var no_trials := _deed_ctx(false, true, 8, 40, 40)
	no_trials.erase("trials")
	for id in ["d_bet_first", "d_bet_seven", "d_bet_all_in", "d_bet_calm"]:
		if DeedDB.evaluate(String(id), no_trials):
			_errors.append("劫数道行 %s 在成绩单缺 trials 字段时被判成立" % String(id))
	print("[CONTENT] ✓ 劫数四条道行反向用例通过（赌注/保底/波数/正式关卡/缺字段）")

	# 挑战四条（v1.1）的反向用例：
	# 「带伤上山」「三关一口气」读的是开局处境，条件写反的后果是
	# "满血开局的普通一局也发这两条"——覆盖率断言抓不到，必须单独压一遍。
	var fresh := _deed_ctx(true, false, 8, 40, 20)
	fresh["carried"] = false
	fresh["start_hp_pct"] = 1.0
	for id in ["d_trial_hurt", "d_trial_l3"]:
		if DeedDB.evaluate(id, fresh):
			_errors.append("挑战道行 %s 在满血开局时返回了 true（应要求带伤）" % id)
	var healthy := _deed_ctx(true, false, 8, 40, 20)
	healthy["carried"] = true
	healthy["start_hp_pct"] = 0.9
	if DeedDB.evaluate("d_trial_hurt", healthy):
		_errors.append("「带伤上山」在九成血开局时仍然达成（阈值 55% 写反了）")
	var no_flag := _deed_ctx(true, false, 8, 40, 20)
	GameState.flags["wiped_once"] = false
	if DeedDB.evaluate("d_trial_return", no_flag):
		_errors.append("「从头再来」在没被清算过时就达成（wiped_once 没接上）")
	GameState.flags["wiped_once"] = true
	GameState.challenge_best_level = 1
	if DeedDB.evaluate("d_trial_deep4", no_flag):
		_errors.append("「走得最深」在只到第一关时就达成")
	GameState.challenge_best_level = 4
	print("[CONTENT] ✓ 挑战四条道行反向用例通过")

	# ---- v1.14：三条被单兵器法则改写的条目 ----
	# 改写的风险不在"达得到"（覆盖率管这个），而在"条件写松了"：
	# d_five_weapons 漏掉 won → 没通关也发 60 币；d_awaken3 漏掉关卡门槛 →
	# 第一关就点亮终章条目。这类错误覆盖率断言永远抓不到，只能逐条压反向。
	var solo_ok := _deed_ctx(true, false, 1, 40, 20)     # 一件兵器 · 满级 · 通关
	if not DeedDB.evaluate("d_five_weapons", solo_ok):
		_errors.append("「一器通神」在单兵器满级通关时应达成")
	if DeedDB.evaluate("d_five_weapons", _deed_ctx(false, false, 1, 40, 20)):
		_errors.append("「一器通神」在没通关时返回了 true（漏了 won）")
	# _deed_ctx 把兵器一律给满级，压"没练满"必须自己换一张单子
	var low_weapon := _deed_ctx(true, false, 1, 40, 20)
	low_weapon["owned"] = {"w_staff": 3}
	if DeedDB.evaluate("d_five_weapons", low_weapon):
		_errors.append("「一器通神」在兵器只到 Lv.3 时返回了 true")
	if DeedDB.evaluate("d_weapon_max", low_weapon):
		_errors.append("「炉火纯青」在兵器只到 Lv.3 时返回了 true")

	if not DeedDB.evaluate("d_awaken3", deep):
		_errors.append("「通灵问心」在带通灵之器通关终章时应达成")
	var no_evolve := _deed_ctx(true, false, 1, 40, 20)
	no_evolve["level_index"] = 3
	no_evolve["evolved"] = []
	if DeedDB.evaluate("d_awaken3", no_evolve):
		_errors.append("「通灵问心」在没通灵时返回了 true（漏了 evolved）")
	var shallow := _deed_ctx(true, false, 1, 40, 20)
	shallow["level_index"] = 1
	if DeedDB.evaluate("d_awaken3", shallow):
		_errors.append("「通灵问心」在只打到第二关时返回了 true（关卡门槛错了）")

	# 「九般兵器」读跨局 flag：先把记账临时压成两把，确认门槛是 3 而不是 2。
	var keep_clears: Dictionary = {}
	for wid in UpgradeDB.WEAPONS:
		var ck := "weapon_clear_" + String(wid)
		keep_clears[ck] = GameState.flags.get(ck, false)
		GameState.flags[ck] = (String(wid) == "staff" or String(wid) == "boomerang")
	if DeedDB.evaluate("d_solo_weapon", solo_ok):
		_errors.append("「九般兵器」在两把兵器通关时就达成（门槛应 ≥3）")
	for ck in keep_clears:
		GameState.flags[ck] = keep_clears[ck]
	if not DeedDB.evaluate("d_solo_weapon", solo_ok):
		_errors.append("「九般兵器」在三把兵器各自通关后应达成")
	print("[CONTENT] ✓ 单兵器改写三条（一器通神 / 通灵问心 / 九般兵器）正反向用例通过")

	# ---- 解锁 API：首次 true / 重复 false / 发币 / headless 闸门 ----
	var saved_deeds: Dictionary = GameState.deeds.duplicate()
	var saved_coins := GameState.coins
	var saved_writable := GameState.codex_writable
	var saved_path := GameState.save_path
	_drop_temp_save()
	GameState.save_path = TEMP_SAVE
	GameState.codex_writable = true
	GameState.deeds.erase("d_step_out")
	var coins_before := GameState.coins
	if not GameState.unlock_deed("d_step_out"):
		_errors.append("修行录首次解锁应返回 true")
	if GameState.coins != coins_before + DeedDB.reward_of("d_step_out"):
		_errors.append("修行录解锁后未发放香蕉币（期望 +%d）" % DeedDB.reward_of("d_step_out"))
	if GameState.unlock_deed("d_step_out"):
		_errors.append("修行录重复解锁应返回 false")
	GameState.codex_writable = false
	if GameState.unlock_deed("d_lv20"):
		_errors.append("headless（codex_writable=false）下不该解锁修行录")
	GameState.codex_writable = saved_writable
	print("[CONTENT] ✓ 修行录解锁：首次 true / 重复 false / 正确发币 / headless 不落盘")

	# ---- 结算页建议（next_suggestions）：只给未达成的、按奖励升序、全达成后为空 ----
	var sug := DeedDB.next_suggestions(2)
	if sug.size() != 2:
		_errors.append("next_suggestions(2) 应返回 2 条，实际 %d 条" % sug.size())
	else:
		for s in sug:
			if GameState.has_deed(String((s as Dictionary)["id"])):
				_errors.append("next_suggestions 返回了已达成的条目")
		if int((sug[0] as Dictionary)["reward"]) > int((sug[1] as Dictionary)["reward"]):
			_errors.append("next_suggestions 未按奖励升序（最容易的应排在最前）")
	for d in DeedDB.DEEDS:
		GameState.deeds[String(d["id"])] = true
	if not DeedDB.next_suggestions(2).is_empty():
		_errors.append("全部道行已达成时，next_suggestions 应返回空")
	GameState.deeds = saved_deeds
	print("[CONTENT] ✓ 结算页建议：只给未达成 / 按门槛升序 / 全达成后为空")

	# 还原现场，并**再落一次盘**把写脏的东西盖回去。
	#
	# ⚠️ 这一步不能省：unlock_deed() 内部会调 save_game()，
	# 而上面为了测"能解锁"把 codex_writable 临时置成了 true，
	# 于是 d_step_out 会被真写进玩家存档（实测 [deeds] 里多了一条）。
	# 只还原内存是不够的——文件里那一条还在，玩家下次打开会看到
	# 一条自己没拿过的道行。还原之后必须再写一次。
	GameState.flags = saved_flags
	GameState.meta = saved_meta
	GameState.codex = saved_codex
	GameState.deeds = saved_deeds
	GameState.coins = saved_coins
	GameState.challenge_best_level = saved_best_lv
	GameState.codex_writable = true
	GameState.save_game()
	GameState.codex_writable = saved_writable
	GameState.save_path = saved_path
	_drop_temp_save()


## 今日一签（v1.19）
##
## 这个系统有三块"错了也不报错"的地方，测试专门盯这三块：
##   1. **签表结构**：祝福写成了赌注卡、签诗只有三句、关卡下标越界——
##      界面照样能画出来，只是那一签的意义变了；
##   2. **日期映射**：同一天必须永远同一支签（否则玩家刷新一下就换签），
##      相邻两天必须不同（否则"每天一支"是假的），跨月跨年不能算错；
##   3. **记账**：连续天数（昨天 +1 / 断档归 1 / 同日不变）与"当天最好成绩"——
##      这两条都没法靠真人跑测，只能纯函数断言。
func _test_daily_sign() -> void:
	print("[CONTENT] ---- 今日一签 ----")
	var errs := DailyDB.validate()
	for e in errs:
		_errors.append("今日一签：" + String(e))
	_expect("签表 %d 支，结构自检通过（祝福取自保底池 / 代价取自赌注池 / 四句签诗）"
		% DailyDB.count(), errs.is_empty(), "、".join(errs))

	# ---- 日期映射 ----
	var d1 := "2026-11-24"
	var d2 := "2026-11-25"
	var s1 := DailyDB.sign_of(d1)
	var s1b := DailyDB.sign_of(d1)
	var s2 := DailyDB.sign_of(d2)
	_expect("同一天读到同一支签（刷新不换签）",
		String(s1.get("id", "")) != "" and String(s1.get("id", "")) == String(s1b.get("id", "")),
		String(s1.get("id", "")))
	_expect("相邻两天是两支不同的签",
		String(s1.get("id", "")) != String(s2.get("id", "")),
		"%s / %s" % [String(s1.get("id", "")), String(s2.get("id", ""))])
	# 整轮转回来：隔 count() 天必定是同一支（取模的核心性质）
	var cycle_day := "2026-12-08"   # 2026-11-24 + 14 天
	_expect("隔 %d 天转回同一支签" % DailyDB.count(),
		String(DailyDB.sign_of(cycle_day).get("id", "")) == String(s1.get("id", "")),
		String(DailyDB.sign_of(cycle_day).get("id", "")))
	_expect("签号与位置一致（第 N 签 = 表里第 N 条）",
		DailyDB.position_of(d1) == DailyDB.day_index(d1) % DailyDB.count(),
		"%d" % DailyDB.position_of(d1))
	_expect("非法日期返回空签（不崩、不取第 0 支）",
		DailyDB.sign_of("2026-13-40").is_empty() and DailyDB.sign_of("不是日期").is_empty(),
		"ok")
	# 跨月 / 跨年：手写闰年表最容易在这里翻车，所以用引擎换算并压边界
	_expect("跨月前一天（2026-12-01 → 11-30）",
		DailyDB.prev_day("2026-12-01") == "2026-11-30", DailyDB.prev_day("2026-12-01"))
	_expect("跨年前一天（2027-01-01 → 2026-12-31）",
		DailyDB.prev_day("2027-01-01") == "2026-12-31", DailyDB.prev_day("2027-01-01"))
	_expect("闰年二月（2028-03-01 → 2028-02-29）",
		DailyDB.prev_day("2028-03-01") == "2028-02-29", DailyDB.prev_day("2028-03-01"))

	# ---- 连续天数（纯函数）----
	var today := "2026-11-24"
	_expect("昨天求过 → 连续 +1", DailyDB.next_streak("2026-11-23", today, 2) == 3,
		"%d" % DailyDB.next_streak("2026-11-23", today, 2))
	_expect("今天已求过 → 连续不变", DailyDB.next_streak(today, today, 5) == 5,
		"%d" % DailyDB.next_streak(today, today, 5))
	_expect("断了两天 → 从头算 1", DailyDB.next_streak("2026-11-21", today, 7) == 1,
		"%d" % DailyDB.next_streak("2026-11-21", today, 7))
	_expect("从没求过 → 1", DailyDB.next_streak("", today, 0) == 1,
		"%d" % DailyDB.next_streak("", today, 0))
	_expect("连续天数上限不会因旧值异常而丢（今天已求过时保底 1）",
		DailyDB.next_streak(today, today, 0) == 1,
		"%d" % DailyDB.next_streak(today, today, 0))

	# ---- 签面文本 ----
	_expect("签号中文数字（第 1 支 / 第 10 支 / 第 14 支）",
		DailyDB.title_of(s1, 0).begins_with("第一签")
		and DailyDB.title_of(s1, 9).begins_with("第十签")
		and DailyDB.title_of(s1, 13).begins_with("第十四签"),
		"%s / %s / %s" % [DailyDB.title_of(s1, 0), DailyDB.title_of(s1, 9), DailyDB.title_of(s1, 13)])
	for s in DailyDB.SIGNS:
		if DailyDB.poem_lines(s).size() != 4:
			_errors.append("签「%s」的签诗不是四句" % String(s.get("name", "?")))
		if DailyDB.trial_ids(s).is_empty():
			_errors.append("签「%s」没有施加任何劫数" % String(s.get("name", "?")))
		# 敌人侧系数必须都是 ≥1 的乘数：写成 0.85 这种"降低敌人"的形式
		# 在 TrialDB 里不存在，但万一有人往 enemy 里塞负数，这里会先炸
		var m := TrialDB.enemy_mods(DailyDB.trial_ids(s))
		if float(m.get("hp", 0.0)) < 1.0 or float(m.get("dmg", 0.0)) < 1.0 \
				or float(m.get("spd", 0.0)) < 1.0:
			_errors.append("签「%s」的敌人系数出现小于 1 的项（乘算口径写反了）"
				% String(s.get("name", "?")))
	_expect("签面文本与敌人乘算口径一致", true, "ok")

	# ---- 记账（临时存档 + 关掉落盘）----
	var saved_path := GameState.save_path
	var saved_writable := GameState.codex_writable
	var saved := {
		"day": GameState.daily_day, "best": GameState.daily_best_wave,
		"cleared": GameState.daily_cleared, "tries": GameState.daily_tries,
		"streak": GameState.daily_streak, "days": GameState.daily_days,
		"clears": GameState.daily_clears, "active": GameState.daily_active,
		"sign": GameState.daily_sign_id,
	}
	_drop_temp_save()
	GameState.save_path = TEMP_SAVE
	# 关掉落盘：这一节全是"改内存再断言"，真写下去会把玩家的签记录清掉
	GameState.codex_writable = false
	GameState.daily_day = ""
	GameState.daily_days = 0
	GameState.daily_streak = 0
	GameState.daily_best_wave = 0
	GameState.daily_cleared = false
	GameState.daily_tries = 0
	GameState.daily_clears = 0
	var started := GameState.start_daily()
	_expect("求签返回今天的签且钉住日期",
		not started.is_empty() and GameState.daily_day == DailyDB.today_key()
		and GameState.daily_active,
		GameState.daily_day)
	_expect("首次求签：天数 1 / 连续 1", GameState.daily_days == 1 and GameState.daily_streak == 1,
		"%d / %d" % [GameState.daily_days, GameState.daily_streak])
	GameState.start_daily()
	_expect("同一天再求：天数与连续都不变",
		GameState.daily_days == 1 and GameState.daily_streak == 1,
		"%d / %d" % [GameState.daily_days, GameState.daily_streak])

	var r1 := GameState.record_daily(false, 5)
	_expect("输在第五波：记 5 且算今日最好", int(r1.get("best", 0)) == 5
		and bool(r1.get("improved", false)) and not bool(r1.get("cleared", true)),
		JSON.stringify(r1))
	var r2 := GameState.record_daily(true, 20)
	_expect("随后通关：记 20 / 已斩 / 斩签计数 1",
		int(r2.get("best", 0)) == 20 and bool(r2.get("cleared", false))
		and GameState.daily_clears == 1, JSON.stringify(r2))
	var r3 := GameState.record_daily(true, 8)
	_expect("又打一局只到第 8 波：最好成绩不倒退 / 斩签计数不重复累加",
		int(GameState.daily_best_wave) == 20 and GameState.daily_clears == 1
		and not bool(r3.get("improved", true)),
		"%d / %d" % [GameState.daily_best_wave, GameState.daily_clears])
	# 跨午夜：daily_day 已经不是今天，这局一律不计账（也不该清掉昨天的成绩）
	GameState.daily_day = "2000-01-01"
	var r4 := GameState.record_daily(true, 24)
	_expect("非本日的局不计账（跨午夜结算）",
		not bool(r4.get("counted", true)) and int(GameState.daily_best_wave) == 20,
		JSON.stringify(r4))

	# 还原现场
	GameState.daily_day = String(saved["day"])
	GameState.daily_best_wave = int(saved["best"])
	GameState.daily_cleared = bool(saved["cleared"])
	GameState.daily_tries = int(saved["tries"])
	GameState.daily_streak = int(saved["streak"])
	GameState.daily_days = int(saved["days"])
	GameState.daily_clears = int(saved["clears"])
	GameState.daily_active = bool(saved["active"])
	GameState.daily_sign_id = String(saved["sign"])
	GameState.codex_writable = saved_writable
	GameState.save_path = saved_path
	_drop_temp_save()


## 新手引导（v0.8）
##
## 引导本身是"跟着玩家经历走"的，headless 里根本不会激活，
## 所以这里能验的只有两件事：常量表本身是完整有序的，
## 以及 headless 下确实没被激活（激活了就会把 tutorial_done 写进真实存档）。
func _test_tutorial() -> void:
	print("[CONTENT] ---- 新手引导 ----")
	if _main == null:
		_errors.append("main 场景未实例化，无法检查引导常量")
		return
	# 常量挂在脚本类上，不在实例属性表里（Object.get 取不到 const），
	# 必须走脚本的常量表。LoreDB 里那条注释说的就是同一件事。
	var main_script := load("res://main.gd") as Script
	var consts: Dictionary = main_script.get_script_constant_map() if main_script != null else {}
	var steps := consts.get("TUTORIAL_STEPS", []) as Array
	if steps.is_empty():
		_errors.append("main.gd 的 TUTORIAL_STEPS 为空")
		return
	var last := -1.0
	for s in steps:
		var d := s as Dictionary
		var at := float(d.get("at", -1.0))
		if at <= last:
			_errors.append("引导步骤时间点必须递增：%s 排在上一步 %s 之后" % [at, last])
		last = at
		if (d.get("lines", []) as Array).is_empty():
			_errors.append("引导步骤「%s」没有正文" % String(d.get("title", "?")))
	for key in ["TUTORIAL_WILL_FULL", "TUTORIAL_UPGRADE"]:
		var d := consts.get(key, {}) as Dictionary
		if (d.get("lines", []) as Array).is_empty():
			_errors.append("引导常量 %s 为空" % key)
	# v1.20 数据守卫：balance_sim 十六轮实证（§8.38）——前 120 秒只拿到
	# 1 次本命兵器卡的两局全死在第 4 波，≥2 次的 14 局全部越过。
	# 「优先升级本命兵器」这条提示必须留在升级引导里，不许静默丢失。
	for key in ["TUTORIAL_UPGRADE", "TUTORIAL_UPGRADE_TOUCH"]:
		var du := consts.get(key, {}) as Dictionary
		var joined := "、".join((du.get("lines", []) as Array))
		if not joined.contains("本命兵器"):
			_errors.append("引导常量 %s 丢了「本命兵器优先升级」提示（§8.38 实证依据）" % key)
	# v1.10 触屏版引导：必须与键盘版**同长度、同时间点、同标题**，
	# 只允许文案不同——否则两套引导会走出不同的局。
	var steps_t := consts.get("TUTORIAL_STEPS_TOUCH", []) as Array
	if steps_t.size() != steps.size():
		_errors.append("触屏引导步骤数(%d)与键盘版(%d)不一致" % [steps_t.size(), steps.size()])
	else:
		for i in steps.size():
			var a := steps[i] as Dictionary
			var b := steps_t[i] as Dictionary
			if float(a.get("at", 0.0)) != float(b.get("at", 0.0)):
				_errors.append("触屏引导第 %d 步时间点不一致" % (i + 1))
			if String(a.get("title", "")) != String(b.get("title", "")):
				_errors.append("触屏引导第 %d 步标题不一致" % (i + 1))
			if (b.get("lines", []) as Array).is_empty():
				_errors.append("触屏引导第 %d 步没有正文" % (i + 1))
	for key in ["TUTORIAL_WILL_FULL_TOUCH", "TUTORIAL_UPGRADE_TOUCH"]:
		var dt := consts.get(key, {}) as Dictionary
		if (dt.get("lines", []) as Array).is_empty():
			_errors.append("引导常量 %s 为空" % key)
	if bool(_main.get("_tutorial_active")):
		_errors.append("headless 下新手引导不该激活（会把 tutorial_done 写进玩家存档）")
	if bool(_main.get("_tutorial_touch")):
		_errors.append("headless 下不该判定为触屏设备")
	print("[CONTENT] ✓ 引导 %d 步有序且正文完整（含触屏版），headless 下未激活" % steps.size())


## 引导的**运行时**验证（v0.8）
##
## 引导只在"真人 + 第一关 + 没看过"时激活，而本测试跑在 headless 里——
## 也就是说它默认永远走不到，前面 `_test_tutorial` 只能验常量表。
## 于是这里手工把闸门打开、造一个真的竞技场实例，把三条定时提示推进过去，
## 确认"能走到结算这一步"而不只是"表写得对"。
##
## ⚠️ 开 `codex_writable` 会连带打开 `set_flag → save_game()`，
## 所以必须同时把存档改道到临时文件，否则会把 `tutorial_done` 写进玩家存档。
func _test_tutorial_runtime() -> void:
	print("[CONTENT] ---- 新手引导（运行时） ----")
	var saved_flags: Dictionary = GameState.flags.duplicate()
	var saved_writable := GameState.codex_writable
	var saved_path := GameState.save_path
	var saved_level := LevelDB.selected_level
	_drop_temp_save()
	GameState.save_path = TEMP_SAVE
	GameState.codex_writable = true
	GameState.flags.erase("tutorial_done")
	LevelDB.selected_level = 0

	var m: Node = load("res://main.tscn").instantiate()
	add_child(m)
	await _frames(2)
	if not bool(m.get("_tutorial_active")):
		_errors.append("第一关 + 未看过 + 可写存档时，新手引导应被激活")
	# 直接推进时间：等真实 27 秒不现实，而 _update_tutorial 只依赖累计时间
	m.call("_update_tutorial", 30.0)
	if int(m.get("_tutorial_timed")) != 3:
		_errors.append("推进 30 秒后三条定时提示都应播完，实际播了 %d 条"
			% int(m.get("_tutorial_timed")))
	m.call("_update_tutorial", 0.1)
	if int(m.get("_tutorial_timed")) != 3:
		_errors.append("定时提示播完后不应再自增（越界）")
	# 煞意满 → 事件型提示
	var p := m.get("_player") as Player
	if p != null:
		p.will = 100.0
		m.call("_update_tutorial", 0.0)
		if not bool(m.get("_tutorial_will")):
			_errors.append("棍意满时未触发「按 E」提示")
	else:
		_errors.append("引导实例里找不到 player")
	print("[CONTENT] ✓ 引导运行时可达：3 条定时 + 棍意事件均正常推进")

	m.queue_free()
	await _frames(1)
	GameState.flags = saved_flags
	GameState.codex_writable = saved_writable
	GameState.save_path = saved_path
	LevelDB.selected_level = saved_level
	_drop_temp_save()


## HUD 兵器栏的布局护栏（v0.8）
##
## v0.8 给兵器格加了一行通灵进度提示，最坏情况是**5 件兵器同时持有、
## 且每件都在显示最长的那条文案**（"缺 硕大无朋"）。左下角是 HBox，
## 每格变宽会整体向右推，理论上可能撞上底部的煞意槽或直接出屏。
## ui_test 的矩形护栏只覆盖主菜单与选关，**战斗 HUD 从来没人量过**——
## 这里补上，并且刻意用最坏情况去量。
func _test_hud_weapon_row() -> void:
	print("[CONTENT] ---- HUD 兵器栏布局 ----")
	var hud := _main.get_node_or_null("HUD") if _main != null else null
	if hud == null or _player == null:
		_errors.append("找不到 HUD 或 player，无法量兵器栏")
		return
	var saved_owned: Dictionary = _player.owned.duplicate()
	var n := 0
	for wid in UpgradeDB.WEAPONS:
		if n >= 5:
			break
		_player.owned["w_" + String(wid)] = 6  # Lv.6：通灵提示最长的那一档
		n += 1
	hud.call("rebuild_weapons")
	await _frames(2)
	var box := hud.get("_weapon_box") as Control
	if box == null:
		_errors.append("HUD 的 _weapon_box 为空")
		_player.owned = saved_owned
		return
	var vp := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	var r := box.get_global_rect()
	if not vp.encloses(r):
		_errors.append("HUD 兵器栏（5 件 + 通灵提示）超出视口：矩形 (%.0f,%.0f %.0fx%.0f)，视口 %.0fx%.0f"
			% [r.position.x, r.position.y, r.size.x, r.size.y, vp.size.x, vp.size.y])
	else:
		print("[CONTENT] ✓ HUD 兵器栏最坏情况（5 件 + 通灵提示）仍在视口内：宽 %.0f / 视口 %.0f"
			% [r.size.x, vp.size.x])
	_player.owned = saved_owned
	hud.call("rebuild_weapons")


## 删掉测试用的临时存档。
func _drop_temp_save() -> void:
	var d := DirAccess.open("user://")
	if d != null and d.file_exists(TEMP_SAVE_NAME):
		d.remove(TEMP_SAVE_NAME)


## 构造一张"什么都拉满"的成绩单。weapon_n / lv / wave 由调用方指定，
## 因为「一器通神」（只持一件兵器满级通关）和"多兵器"的条目天生互斥，
## 一张单子覆盖不了全部条目。
## trials（v1.16）是轮回劫押过的劫数 id 列表：四条押注条目全靠它判，
## 但"押满七道"与"一笔不签"互相排斥，必须由不同的成绩单分别覆盖。
func _deed_ctx(won: bool, endless: bool, weapon_n: int, lv: int, wave: int,
		trials: Array = []) -> Dictionary:
	var owned: Dictionary = {}
	var n := 0
	for wid in UpgradeDB.WEAPONS:
		if n < weapon_n:
			owned["w_" + String(wid)] = 8
			n += 1
	var p := 0
	for up in UpgradeDB.UPGRADES:
		if String(up["kind"]) == "passive" and p < 12:
			owned[String(up["id"])] = 1
			p += 1
	var evolved: Array[String] = ["staff", "cloud", "lotus"]
	return {
		"won": won, "endless": endless, "level_index": -1 if endless else 0,
		"wave_reached": wave, "wave_total": 20, "kills": 900, "level": lv,
		"time": 600.0, "boss_killed": 5, "owned": owned, "evolved": evolved,
		# 挑战（v1.1）：带伤上路、开局只剩四成血。
		# 「三关一口气」要 level_index >= 2，单独再加一张成绩单。
		"carried": true, "start_hp_pct": 0.40,
		# 武志三项（v0.10）：默认给满，让全部道行都能被这几张极端成绩单覆盖。
		# 反向用例单独写在 _test_deeds 里——覆盖率只看并集，抓不到"条件写反"。
		"runs": 9, "broken": 6, "clean": true,
		# 劫数（v1.16）：空数组默认，轮回劫的用例按需传入。
		"trials": trials.duplicate(),
		# 今日一签（v1.19）：默认不是签局、连续天数为 0，
		# 三条签运道行因此不会在这几张"常规局"成绩单上被误点亮。
		"daily": false, "daily_streak": 0,
		# v1.21：是不是"计入关卡进度的通关"。main 会真算它传进来，
		# 这里默认按常规局给（won 且非无尽），签局的用例必须自己改成 false。
		"official_clear": won and not endless,
	}


## 通灵「明路」（v0.8）：兵器练够了却还差那张心得时，
## 系统必须能算出缺的是哪一张——HUD 提示与抽卡加权都依赖它。
func _test_evolve_hints() -> void:
	print("[CONTENT] ---- 通灵进度提示 ----")
	var staff_cat := UpgradeDB.evolve_catalyst("staff")
	if staff_cat == "":
		_errors.append("staff 没有配置引子心得")
		return
	if UpgradeDB.pending_catalysts({"w_staff": 6}).has(staff_cat) == false:
		_errors.append("兵器达标（Lv.6）且缺引子时，pending_catalysts 应给出 %s" % staff_cat)
	if UpgradeDB.pending_catalysts({"w_staff": 5}).has(staff_cat):
		_errors.append("兵器等级不够时不应催玩家找引子")
	var owned_have: Dictionary = {"w_staff": 6}
	owned_have[staff_cat] = 1
	if UpgradeDB.pending_catalysts(owned_have).has(staff_cat):
		_errors.append("已经握着引子了，不该再催")
	if UpgradeDB.pending_catalysts({"w_staff": 6, "e_staff": 1}).has(staff_cat):
		_errors.append("已通灵的兵器不该再出现在待办里")

	var card := UpgradeDB.make_card(UpgradeDB.get_upgrade(staff_cat), {"w_staff": 6})
	if String(card.get("awaken_for", "")) != UpgradeDB.weapon_name("staff"):
		_errors.append("引子心得卡未标出可唤醒的兵器（awaken_for=%s）"
			% String(card.get("awaken_for", "<空>")))
	var plain := UpgradeDB.make_card(UpgradeDB.get_upgrade(staff_cat), {})
	if String(plain.get("awaken_for", "")) != "":
		_errors.append("没有对应兵器时，心得卡不该带通灵引子标记")
	print("[CONTENT] ✓ 通灵引子识别正常（缺引子 / 已持有 / 已通灵三态正确）")


## 演武录（v0.9）：局内统计。
##
## 这里验三件事，缺一不可：
##   1. 累加与派生算得对（dps / 暴击率 / 构成排序 / 连杀窗口）；
##   2. **埋点真的接在战斗流程上**——用真实敌人与玩家各打一下，
##      而不是只测 RunStats 自己（统计器算得再对，没人调它也是零）；
##   3. 判语的 flag 与 LoreDB 的文案一一对应（加了判语没写文案 = 结算页开天窗）。
func _test_run_stats() -> void:
	print("[CONTENT] ---- 演武录统计 ----")
	RunStats.reset()
	RunStats.set_source("staff")
	RunStats.add_damage(100.0, false)
	RunStats.add_damage(50.0, true)
	RunStats.add_dot(30.0)
	RunStats.add_taken(40.0, 100.0)  # 最大生命 100 → 折合掉 0.4 条命
	RunStats.add_heal(10.0)
	for _i in range(3):
		RunStats.add_kill("grunt")
	RunStats.add_burst()
	RunStats.add_dash()
	RunStats.add_move(320.0)
	# 一次 tick 推进 10 秒、血量 20%（险境内）、同屏 12
	RunStats.tick(10.0, 0.2, 12)

	var s := RunStats.snapshot()
	_expect("演武录 总输出", absf(float(s.get("dmg", 0.0)) - 180.0) < 0.01, "%.1f" % float(s.get("dmg", 0.0)))
	_expect("演武录 DPS", absf(float(s.get("dps", 0.0)) - 18.0) < 0.01, "%.1f" % float(s.get("dps", 0.0)))
	_expect("演武录 暴击率", absf(float(s.get("crit_rate", 0.0)) - 50.0) < 0.01, "%.1f" % float(s.get("crit_rate", 0.0)))
	_expect("演武录 每分钟承伤", absf(float(s.get("taken_per_min", 0.0)) - 240.0) < 0.01, "%.1f" % float(s.get("taken_per_min", 0.0)))
	_expect("演武录 掉命折算", absf(float(s.get("lives", 0.0)) - 0.4) < 0.001, "%.2f" % float(s.get("lives", 0.0)))
	_expect("演武录 险境占比", absf(float(s.get("danger_ratio", 0.0)) - 1.0) < 0.01, "%.2f" % float(s.get("danger_ratio", 0.0)))
	_expect("演武录 峰值同屏", int(s.get("peak_enemies", 0)) == 12, str(s.get("peak_enemies", 0)))
	_expect("演武录 连杀", int(s.get("best_streak", 0)) == 3, str(s.get("best_streak", 0)))
	_expect("演武录 击杀分类", int(s.get("kills", 0)) == 3, str(s.get("kills", 0)))
	# 构成必须按占比降序：第一是回风煞刃（100/180），第二是持续伤害（30/180）
	var srcs: Array = s.get("srcs", [])
	if srcs.size() < 2:
		_errors.append("演武录 输出构成条目不足（%d 条）" % srcs.size())
	else:
		_expect("演武录 构成首位", String((srcs[0] as Array)[0]) == "staff", String((srcs[0] as Array)[0]))
		_expect("演武录 构成次位", String((srcs[1] as Array)[0]) == "dot", String((srcs[1] as Array)[0]))

	# 连杀窗口：隔 4 秒（> STREAK_WINDOW）再杀，串子必须断开另起
	RunStats.reset()
	RunStats.add_kill("grunt")
	RunStats.add_kill("grunt")
	RunStats.tick(4.0, 1.0, 0)
	RunStats.add_kill("grunt")
	_expect("演武录 连杀窗口", int(RunStats.snapshot().get("best_streak", 0)) == 2,
		str(RunStats.snapshot().get("best_streak", 0)))

	# ---- 埋点真的接上了 ----
	if _main != null and _player != null:
		RunStats.reset()
		var e := (load("res://enemy.tscn") as PackedScene).instantiate()
		_main.add_child(e)
		e.setup("grunt", 1.0, 1.0, 1.0)
		e.apply_damage(12.0, 0.0, Vector2.ZERO, false)
		if float(RunStats.snapshot().get("dmg", 0.0)) <= 0.0:
			_errors.append("敌人 apply_damage 没有记进演武录——伤害埋点没接上")
		RunStats.reset()
		e.apply_damage(99999.0, 0.0, Vector2.ZERO, false)
		if int(RunStats.snapshot().get("kills", 0)) != 1:
			_errors.append("敌人死亡没有记进演武录——击杀埋点没接上")

		var saved_hp := _player.health
		_player.health = float(_player.stat("max_hp"))
		_player.is_invincible = false
		RunStats.reset()
		_player.take_damage(7.0)
		if float(RunStats.snapshot().get("taken", 0.0)) <= 0.0:
			_errors.append("玩家 take_damage 没有记进演武录——承伤埋点没接上")
		_player.health = saved_hp
		print("[CONTENT] ✓ 敌人 / 玩家埋点均已接上")

	# ---- 判语覆盖：每个 flag 都要能被触发，且都有文案 ----
	# 每张单子只让**一条**判语成立（其余项都设成正常值），
	# 这样"该触发的没触发"和"不该触发的乱触发"就能被分开看出来。
	var vd_cases: Dictionary = {
		"low_output": {"time": 120.0, "kills_per_min": 10.0, "lives_per_min": 0.1, "danger_ratio": 0.0,
			"srcs": [["staff", 0.5], ["cloud", 0.5]], "bursts": 5, "dashes": 5},
		"tanky": {"time": 120.0, "kills_per_min": 100.0, "lives_per_min": 2.0, "danger_ratio": 0.0,
			"srcs": [["staff", 0.5], ["cloud", 0.5]], "bursts": 5, "dashes": 5},
		"danger": {"time": 120.0, "kills_per_min": 100.0, "lives_per_min": 0.1, "danger_ratio": 0.5,
			"srcs": [["staff", 0.5], ["cloud", 0.5]], "bursts": 5, "dashes": 5},
		"one_trick": {"time": 120.0, "kills_per_min": 100.0, "lives_per_min": 0.1, "danger_ratio": 0.0,
			"srcs": [["staff", 0.95], ["cloud", 0.05]], "bursts": 5, "dashes": 5},
		"scatter": {"time": 120.0, "kills_per_min": 100.0, "lives_per_min": 0.1, "danger_ratio": 0.0,
			"srcs": [["staff", 0.3], ["cloud", 0.3], ["lotus", 0.3], ["dot", 0.1]], "bursts": 5, "dashes": 5},
		"no_burst": {"time": 120.0, "kills_per_min": 100.0, "lives_per_min": 0.1, "danger_ratio": 0.0,
			"srcs": [["staff", 0.5], ["cloud", 0.5]], "bursts": 0, "dashes": 5},
		"no_dash": {"time": 120.0, "kills_per_min": 100.0, "lives_per_min": 0.1, "danger_ratio": 0.0,
			"srcs": [["staff", 0.5], ["cloud", 0.5]], "bursts": 5, "dashes": 0},
		"clean": {"time": 120.0, "kills_per_min": 100.0, "lives_per_min": 0.1, "danger_ratio": 0.0,
			"srcs": [["staff", 0.5], ["cloud", 0.5]], "bursts": 5, "dashes": 5},
		# 结局两条（v1.16）：所有比率项都正常，只有「怎么结束的」不同。
		# 这两张单子是 §8.31.4 那个遗留的最小复现：活 140 秒死在第三波，
		# 除了结局以外一切"看起来正常"，旧逻辑会把它念成 clean。
		"early_fold": {"time": 140.0, "kills_per_min": 40.0, "lives_per_min": 0.1, "danger_ratio": 0.0,
			"srcs": [["staff", 0.5], ["cloud", 0.5]], "bursts": 5, "dashes": 5,
			"died": true, "progress": 0.2},
		"close": {"time": 300.0, "kills_per_min": 40.0, "lives_per_min": 0.1, "danger_ratio": 0.0,
			"srcs": [["staff", 0.5], ["cloud", 0.5]], "bursts": 5, "dashes": 5,
			"died": true, "progress": 0.8},
	}
	var flags := LoreDB.review_flags()
	if flags.size() != vd_cases.size():
		_errors.append("判语文案条目（%d）与可触发情形（%d）不一致：%s"
			% [flags.size(), vd_cases.size(), "、".join(flags)])
	for flag in vd_cases:
		var got := RunStats.verdicts(vd_cases[flag] as Dictionary)
		if not got.has(String(flag)):
			_errors.append("判语「%s」按设计情形没有触发（实际得到 %s）" % [String(flag), "、".join(got)])
		var txt := LoreDB.review_text(String(flag))
		if txt.is_empty() or String(txt.get("title", "")) == "" or String(txt.get("line", "")) == "":
			_errors.append("判语「%s」在 LoreDB.REVIEW 里没有文案" % String(flag))
	# 「煞意满了不倒」的时长门槛（v1.1 从 120s 降到 75s）：
	# 这条最容易悄悄失守——120 秒时它在第一关**永远不会生效**
	# （第一关平均 102 秒就打完了），而教学关恰恰最需要它。
	# 覆盖率断言用的是 120 秒的单子，把门槛改回 120 也照样全绿，所以必须单独压两边。
	var short_nb := {"time": 90.0, "kills_per_min": 100.0, "lives_per_min": 0.1, "danger_ratio": 0.0,
		"srcs": [["staff", 0.5], ["cloud", 0.5]], "bursts": 0, "dashes": 5}
	_expect("90 秒没放棍法就会被提醒（门槛不该高过第一关时长）",
		(RunStats.verdicts(short_nb) as Array).has("no_burst"),
		"、".join(RunStats.verdicts(short_nb)))
	var shorter_nb := {"time": 40.0, "kills_per_min": 100.0, "lives_per_min": 0.1, "danger_ratio": 0.0,
		"srcs": [["staff", 0.5], ["cloud", 0.5]], "bursts": 0, "dashes": 5}
	_expect("40 秒的短局不念（还没到该提醒的时候）",
		not (RunStats.verdicts(shorter_nb) as Array).has("no_burst"),
		"、".join(RunStats.verdicts(shorter_nb)))
	# 反过来：判语最多给两条（三条以上就没人读了）
	var many := RunStats.verdicts(vd_cases["low_output"] as Dictionary)
	_expect("演武录 判语条数", many.size() <= 2, str(many.size()))

	# 结局判语的三条边界（v1.16）：
	#   ① 通关局不能念「差一口气」（died=false）
	#   ② 无尽局（progress=-1）不能念「半路折了」——那个模式本来只有死这一种结局
	#   ③ 「半路折了」必须排在第一条：它比任何打法问题都更该被先说
	var win_case := (vd_cases["clean"] as Dictionary).duplicate()
	win_case["died"] = false
	win_case["progress"] = 1.0
	_expect("通关局念「走得干净」而不是「差一口气」",
		"、".join(RunStats.verdicts(win_case)) == "clean",
		"、".join(RunStats.verdicts(win_case)))
	var endless_case := (vd_cases["clean"] as Dictionary).duplicate()
	endless_case["died"] = true
	endless_case["progress"] = -1.0
	_expect("无尽局（没有总波数）不判「半路折了 / 差一口气」",
		"、".join(RunStats.verdicts(endless_case)) == "clean",
		"、".join(RunStats.verdicts(endless_case)))
	# v1.18 阈值收口（0.35 → 0.40）的两条边界：L2 实测有局死在 20 波的第 7 波
	# （恰 35%），旧线把它念成"就差一步"——20 波里倒在第 7 波离"差一步"差得远。
	var mid_death := (vd_cases["clean"] as Dictionary).duplicate()
	mid_death["died"] = true
	mid_death["progress"] = 0.36
	_expect("死在 36%（旧 35% 线上）要判「半路折了」，不能念「就差一步」",
		"、".join(RunStats.verdicts(mid_death)) == "early_fold",
		"、".join(RunStats.verdicts(mid_death)))
	var late_death := (vd_cases["clean"] as Dictionary).duplicate()
	late_death["died"] = true
	late_death["progress"] = 0.45
	_expect("死在 45%（半路折了线之外）仍归「就差一步」",
		"、".join(RunStats.verdicts(late_death)) == "close",
		"、".join(RunStats.verdicts(late_death)))
	var fold_case := {"time": 140.0, "kills_per_min": 10.0, "lives_per_min": 0.1, "danger_ratio": 0.0,
		"srcs": [["staff", 0.5], ["cloud", 0.5]], "bursts": 5, "dashes": 5,
		"died": true, "progress": 0.1}
	var fold_got := RunStats.verdicts(fold_case)
	_expect("「半路折了」排在第一条（同时命中清得太慢时）",
		fold_got.size() == 2 and String(fold_got[0]) == "early_fold", "、".join(fold_got))
	# set_outcome 的除零保护：无尽模式 wave_total=0 时必须给 -1，不能算出 inf/nan
	RunStats.reset()
	RunStats.set_outcome(true, 12, 0)
	_expect("set_outcome 在无总波数时给 -1（不除零）",
		absf(float(RunStats.snapshot().get("progress", 0.0)) + 1.0) < 0.0001,
		str(RunStats.snapshot().get("progress", 0.0)))
	RunStats.reset()
	RunStats.set_outcome(true, 7, 20)
	_expect("set_outcome 正确折算进度（7/20 = 0.35）",
		absf(float(RunStats.snapshot().get("progress", 0.0)) - 0.35) < 0.0001,
		str(RunStats.snapshot().get("progress", 0.0)))
	RunStats.reset()


## 演武录的埋点散落在四个文件里，且都是"顺手加一行"——
## 任何一次重构把它们删掉，统计会静默归零而没有任何报错。
## 这里用源码文本断言把它们钉住（与 CONTRACT 同一思路：静默失效必须有出口）。
const STAT_HOOKS: Array[Dictionary] = [
	{"file": "res://main.gd", "needle": "RunStats.reset()"},
	{"file": "res://main.gd", "needle": "RunStats.tick("},
	{"file": "res://main.gd", "needle": "RunStats.snapshot()"},
	# 结局（v1.16）：少了这一行，判语里的 died/progress 永远是默认值，
	# 「半路折了」与「差一口气」会静默地一条都不出现——而且不报错。
	{"file": "res://main.gd", "needle": "RunStats.set_outcome("},
	{"file": "res://balance_sim.gd", "needle": "RunStats.set_outcome("},
	{"file": "res://enemy.gd", "needle": "RunStats.add_damage("},
	{"file": "res://enemy.gd", "needle": "RunStats.add_dot("},
	{"file": "res://enemy.gd", "needle": "RunStats.add_kill("},
	{"file": "res://player.gd", "needle": "RunStats.add_taken("},
	{"file": "res://player.gd", "needle": "RunStats.add_heal("},
	{"file": "res://player.gd", "needle": "RunStats.add_burst()"},
	{"file": "res://player.gd", "needle": "RunStats.add_dash()"},
	{"file": "res://weapons.gd", "needle": "RunStats.set_source("},
]


## 武志（v0.10）读写与闸门。
##
## 重点在两个方向的记录项都要走到：dir=1（波数/击杀/输出/连杀，越大越好）
## 与 dir=-1（挨打/险境，越小越好）。只测前者的话，把 lives 的比较方向写反
## ——写成 `v > ov`——完全测不出来：数据会显示"挨打纪录越刷越高"。
##
## 存档改道与图鉴测试同一套（TEMP_SAVE + codex_writable 临时打开），
## 否则 balance_sim 的几十局模拟会把纪录写成模拟数据。
func _test_records() -> void:
	print("[CONTENT] ---- 武志（跨局纪录） ----")
	var writable_before := GameState.codex_writable
	var path_before := GameState.save_path
	var records_before: Dictionary = GameState.records.duplicate(true)
	_drop_temp_save()
	GameState.save_path = TEMP_SAVE
	GameState.codex_writable = true
	GameState.records.clear()

	var a := {"kills": 100, "dps": 50.0, "lives_per_min": 0.50, "danger_ratio": 0.20, "best_streak": 7}
	var r1 := GameState.record_run(0, a, false, 9, 120.0)
	_expect("首局 first 为真", bool(r1.get("first", false)), str(r1.get("first", false)))
	_expect("首局不计破纪录", (r1.get("broken", []) as Array).is_empty(),
		str((r1.get("broken", []) as Array).size()))
	_expect("首局 runs 为 1", int(r1.get("runs", 0)) == 1, str(r1.get("runs", 0)))

	# 全面更好的一局：六项都该破
	var b := {"kills": 200, "dps": 80.0, "lives_per_min": 0.30, "danger_ratio": 0.10, "best_streak": 12}
	var r2 := GameState.record_run(0, b, true, 14, 300.0)
	var b2: Array = r2.get("broken", [])
	_expect("全面变好应破 6 项", b2.size() == 6, str(b2.size()))
	_expect("首次通关 first_clear 为真", bool(r2.get("first_clear", false)), str(r2.get("first_clear", false)))
	_expect("最快通关记为 300 秒", absf(float(r2.get("best_time", 0.0)) - 300.0) < 0.01,
		str(r2.get("best_time", 0.0)))
	_expect("通关计数为 1", int(r2.get("clears", 0)) == 1, str(r2.get("clears", 0)))

	# 全面更差的一局：一项都不该破，且历史最佳必须纹丝不动
	var c := {"kills": 50, "dps": 30.0, "lives_per_min": 0.90, "danger_ratio": 0.40, "best_streak": 3}
	var r3 := GameState.record_run(0, c, false, 5, 90.0)
	_expect("全面变差不应破纪录", (r3.get("broken", []) as Array).is_empty(),
		str((r3.get("broken", []) as Array).size()))
	var best3: Dictionary = r3.get("best", {})
	_expect("历史最佳未被差局拉低（击杀）", int(best3.get("kills", 0)) == 200, str(best3.get("kills", 0)))
	# dir=-1 的两项：更差（更大）也不许刷新最佳
	_expect("历史最佳未被差局拉高（挨打）", absf(float(best3.get("lives", -1.0)) - 0.30) < 0.001,
		str(best3.get("lives", -1.0)))
	_expect("历史最佳未被差局拉高（险境）", absf(float(best3.get("danger", -1.0)) - 0.10) < 0.001,
		str(best3.get("danger", -1.0)))
	_expect("失败局不刷新最快通关", bool(r3.get("new_best_time", true)) == false,
		str(r3.get("new_best_time", true)))

	# 只把 dir=-1 的两项做得更好：验证"越小越好"的方向没写反
	var d := {"kills": 60, "dps": 40.0, "lives_per_min": 0.10, "danger_ratio": 0.02, "best_streak": 4}
	var r4 := GameState.record_run(0, d, false, 6, 100.0)
	var b4: Array = r4.get("broken", [])
	_expect("挨打更轻应破纪录", b4.has("lives"), str(b4))
	_expect("险境更少应破纪录", b4.has("danger"), str(b4))
	_expect("击杀变少不算破纪录", not b4.has("kills"), str(b4))

	# 更快通关：best_time 取更小值
	var e := {"kills": 210, "dps": 90.0, "lives_per_min": 0.05, "danger_ratio": 0.01, "best_streak": 14}
	var r5 := GameState.record_run(0, e, true, 14, 250.0)
	_expect("更快通关刷新纪录", bool(r5.get("new_best_time", false)), str(r5.get("new_best_time", false)))
	_expect("最快通关取更小值", absf(float(r5.get("best_time", 0.0)) - 250.0) < 0.01,
		str(r5.get("best_time", 0.0)))
	_expect("第二次通关不算首次", bool(r5.get("first_clear", true)) == false,
		str(r5.get("first_clear", true)))
	_expect("局数累计为 5", int(r5.get("runs", 0)) == 5, str(r5.get("runs", 0)))

	# 编码 / 解码往返：存档是扁平字符串，字段顺序一旦错位就全串位
	var rec := GameState.get_record(0)
	var rt := GameState._decode_record(GameState._encode_record(rec))
	var same := true
	for k in rec:
		if absf(float(rec[k]) - float(rt.get(k, -999.0))) > 0.001:
			same = false
	_expect("纪录编解码往返一致", same, GameState._encode_record(rec))
	_expect("空串解码为空字典", GameState._decode_record("").is_empty(), "''")
	_expect("缺字段解码为空字典", GameState._decode_record("1|2|3").is_empty(), "1|2|3")

	# 真的落盘了：直接读临时存档文件验证，而不是只看内存
	GameState.save_game()
	var cfg := ConfigFile.new()
	if cfg.load(TEMP_SAVE) != OK:
		_errors.append("武志临时存档读不回来")
	else:
		var s := String(cfg.get_value(GameState.SECTION_RECORDS, "l0", ""))
		_expect("存档里写进了 l0 纪录", s != "" and GameState._decode_record(s).size() > 0, s)

	# headless 闸门：不可写时必须**连内存都不记**
	GameState.codex_writable = false
	var before_size := GameState.records.size()
	var r6 := GameState.record_run(1, e, true, 20, 200.0)
	_expect("不可写时返回空字典", r6.is_empty(), str(r6.size()))
	_expect("不可写时内存也不记", GameState.records.size() == before_size and not GameState.records.has("l1"),
		str(GameState.records.size()))

	# 还原现场
	GameState.codex_writable = writable_before
	GameState.records = records_before
	GameState.save_game()
	GameState.save_path = path_before
	_drop_temp_save()

	# ---- 真实链路的顺序断言 ----
	#
	# headless 下 record_run 返回空字典，所以"main 有没有真的调它"在这套测试里
	# 根本测不出来（返回值与"没调用"长得一样）。只能退回源码级断言：
	# ① 调用还在；② 它在修行录**之前**——修行录有三条读本局破纪录数，
	# 顺序反了那三条会永远差一局，而且不报错。
	var src := FileAccess.open("res://main.gd", FileAccess.READ)
	if src == null:
		_errors.append("无法读取 main.gd，武志调用链检查跳过")
		return
	var text := src.get_as_text()
	src.close()
	var i_rec := text.find("GameState.record_run(")
	var i_deed := text.find("_evaluate_deeds(")
	if i_rec < 0:
		_errors.append("main.gd 里找不到 GameState.record_run()——武志埋点被删了")
	elif i_deed < 0:
		_errors.append("main.gd 里找不到 _evaluate_deeds()")
	elif i_rec > i_deed:
		_errors.append("main.gd 里武志（record_run）必须排在修行录（_evaluate_deeds）之前")
	else:
		print("[CONTENT] ✓ 武志调用链存活且顺序正确")


## 读一份脚本文本。源码级断言用：有些契约（调用顺序、字段名）在运行时
## 观察不到——headless 下被闸门挡掉的函数返回值全是默认值，
## 光看返回值分不清"没调用"和"被挡了"。
func _read_source(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_errors.append("无法读取 %s" % path)
		return ""
	var txt := f.get_as_text()
	f.close()
	return txt


func _test_stat_hooks() -> void:
	print("[CONTENT] ---- 演武录埋点存活 ----")
	for h in STAT_HOOKS:
		var path := String((h as Dictionary)["file"])
		var needle := String((h as Dictionary)["needle"])
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			_errors.append("无法读取 %s，埋点检查跳过" % path)
			continue
		var txt := f.get_as_text()
		f.close()
		if not txt.contains(needle):
			_errors.append("%s 里找不到「%s」——演武录埋点被删了" % [path, needle])


## 小断言：失败时统一记进 _errors，顺便打印实测值方便复现。
func _expect(label: String, ok: bool, got: String) -> void:
	if ok:
		print("[CONTENT] ✓ %s（%s）" % [label, got])
	else:
		_errors.append("%s 不符（实测 %s）" % [label, got])


func _report() -> void:
	print("")
	print("[CONTENT] ---- 汇总 ----")
	print("[CONTENT] 武器通过     : %d / %d" % [_weapons_done, UpgradeDB.WEAPONS.size()])
	print("[CONTENT] 被动通过     : %d" % _passives_done)
	print("[CONTENT] 敌人类型通过 : %d / %d" % [_enemy_types_done, Enemy.TYPES.size()])
	print("[CONTENT] Boss 阶段     : %d / %d" % [_boss_phase_done, _boss_ids().size()])
	print("[CONTENT] Boss 弹幕     : %d / %d" % [_boss_barrage_done, _boss_ids().size()])
	print("[CONTENT] Boss 二阶段形态 : %d / %d" % [_p2_identity_done, _boss_ids().size()])
	print("[CONTENT] 通灵形态通过 : %d / %d" % [_evolve_done, UpgradeDB.EVOLUTIONS.size()])
	print("[CONTENT] 剧情条目校验 : %d" % _lore_done)
	print("[CONTENT] 错误条目     : %d" % _errors.size())
	for e in _errors:
		print("[CONTENT] ✗ %s" % e)
	print("[CONTENT] ==== 内容回归测试结束 ====")
	get_tree().quit(0 if _errors.is_empty() else 1)
