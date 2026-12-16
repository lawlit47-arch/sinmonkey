## 今日一签 · 端到端回归（v1.19，节点名 DailyTest）
##
## 为什么单独一套场景，而不是塞进 content_test：
##   content_test 里那台 main 已经跑到中途了，再往里塞一条"签运"会污染它
##   后面的断言；而这条链**必须是全新的 main**——签运只在 `_ready()` 里
##   施加一次，中途调用测不出"进关时到底有没有生效"。
##
## 这一套只回答五个问题（都是 balance_sim 测不到、ui_test 也测不到的部分）：
##   1. 从 `GameState.start_daily()` 到"进关"这条路上，签运真的落到玩家与敌人身上了吗？
##   2. 选兵器闸门（chosen_weapon 为空时 reload 场景）会不会把签运吃掉两遍？
##   3. 结算时是否记进了**当天**的账（tries / best_wave / cleared）？
##   4. 签局是否**不**写通关标记、不写武志（否则等于用签运去刷进度）？
##   5. 签局是否**不**碰单命链（v1.21）：不吃链的血与构筑、赢了不推链、死了不清链？
##
## 全程改道临时存档 + 关掉落盘，不碰玩家数据。
extends Node


const TEMP_SAVE := "user://_daily_test_save.cfg"

var _errors: Array[String] = []


func _ready() -> void:
	GameState.save_path = TEMP_SAVE
	GameState.codex_writable = false
	_dir_cleanup()
	# 先把"今天"重置成没求过的状态，避免上一次残留（同一进程里可能跑过别的测试）
	GameState.daily_day = ""
	GameState.daily_best_wave = 0
	GameState.daily_cleared = false
	GameState.daily_tries = 0
	GameState.daily_streak = 0
	GameState.daily_days = 0
	GameState.daily_clears = 0

	# ---- 1. 求签 ----
	var sign := GameState.start_daily()
	if sign.is_empty():
		_errors.append("start_daily 读不出今天的签（系统日期异常？）")
		_report()
		return
	print("[DAILY] 今日签：%s（%s）→ %s ｜ 劫数 %s" % [
		DailyDB.title_of(sign, DailyDB.position_of(DailyDB.today_key())),
		String(sign.get("grade", "")),
		LevelDB.level_name(int(sign.get("level", 0))),
		TrialDB.names_of(DailyDB.trial_ids(sign)),
	])
	var want_ids := DailyDB.trial_ids(sign)
	var want_mods := TrialDB.enemy_mods(want_ids)

	# 本命兵器必须有值：没有的话 main 会先弹选兵器并 reload，
	# 那是另一条路（见下），这里要测的是"直接进关"这条主路。
	GameState.chosen_weapon = "staff"
	LevelDB.selected_level = int(sign.get("level", 0))
	var main: Node = (load("res://main.tscn") as PackedScene).instantiate()
	add_child(main)
	for _i in range(4):
		await get_tree().process_frame

	# ---- 2. 签运落点 ----
	var trials: Array = main.get("trials")
	_expect("签运逐条挂进本局劫数列表",
		trials.size() == want_ids.size() and "、".join(trials) == "、".join(want_ids),
		"、".join(trials))
	# 玩家侧：加法。只要这一签带 self 加成，就必须在 player 的 trial_* 上体现出来。
	var pl := get_tree().get_first_node_in_group("player")
	var self_sum := 0.0
	for tid in want_ids:
		var st: Dictionary = TrialDB.get_trial(String(tid)).get("self", {})
		for k in st:
			self_sum += absf(float(st[k]))
	if pl != null:
		var got := absf(float(pl.get("trial_damage"))) + absf(float(pl.get("trial_speed"))) \
			+ absf(float(pl.get("trial_hp_pct"))) + absf(float(pl.get("trial_haste"))) \
			+ absf(float(pl.get("trial_will"))) + absf(float(pl.get("trial_xp")))
		if self_sum > 0.0:
			_expect("玩家侧加成已落到 player.trial_*（加法口径）", got > 0.0,
				"%.3f" % got)
		else:
			_expect("这一签没有玩家侧加成，player.trial_* 保持 0", got < 0.0001, "%.3f" % got)
	else:
		_errors.append("找不到 player 节点")
	# 敌人侧：乘算系数缓存（刷怪三个口子都读它）
	_expect("敌人侧系数按乘算缓存（hp/dmg/spd）",
		is_equal_approx(float(main.get("_trial_hp")), float(want_mods.get("hp", 1.0)))
		and is_equal_approx(float(main.get("_trial_dmg")), float(want_mods.get("dmg", 1.0)))
		and is_equal_approx(float(main.get("_trial_spd")), float(want_mods.get("spd", 1.0))),
		"%.2f/%.2f/%.2f" % [float(main.get("_trial_hp")), float(main.get("_trial_dmg")),
			float(main.get("_trial_spd"))])
	# 重复施加的防线：进关后手动再调一次 _apply_daily_sign 不该翻倍
	# （这条挡的是"选兵器 reload 之后重跑一遍"那类事故）
	var before := "、".join(trials)
	main.call("_apply_daily_sign")
	_expect("重复调用不会把签运叠加第二遍",
		"、".join(main.get("trials") as Array) == before, "、".join(main.get("trials") as Array))

	# ---- 3. 结算记账 ----
	var snap_level := LevelDB.selected_level
	var cleared_before := bool(GameState.get_flag(
		"cleared_" + String(LevelDB.level(snap_level).get("id", ""))))
	var rec_before: Dictionary = GameState.get_record(snap_level)
	main.set("wave_index", 7)
	main.call("_finish", false)
	for _i in range(3):
		await get_tree().process_frame
	_expect("当天记账：试了 1 次、最好成绩第 7 波（未通关时 reached = wave_index）",
		GameState.daily_tries == 1 and GameState.daily_best_wave == 7,
		"tries=%d best=%d" % [GameState.daily_tries, GameState.daily_best_wave])
	_expect("签局不写通关标记", bool(GameState.get_flag(
		"cleared_" + String(LevelDB.level(snap_level).get("id", "")))) == cleared_before,
		String(LevelDB.level(snap_level).get("id", "")))
	var rec_after: Dictionary = GameState.get_record(snap_level)
	_expect("签局不写武志（局数不变）",
		int(rec_after.get("runs", 0)) == int(rec_before.get("runs", 0)),
		"%d → %d" % [int(rec_before.get("runs", 0)), int(rec_after.get("runs", 0))])
	# 第三次：结算页拿到的 daily 摘要必须是"这一局"的账
	var screen: Node = null
	for c in main.get_children():
		if c is CanvasLayer and c.get("daily") != null:
			if not (c.get("daily") as Dictionary).is_empty():
				screen = c
	_expect("结算页收到当天摘要（计数为 true）",
		screen != null and bool((screen.get("daily") as Dictionary).get("counted", false)),
		"找到" if screen != null else "没找到")

	# ---- 4. 签局不入链（v1.21）----
	#
	# v1.19 立下过"签局不算通关"，但当时只挡了 mark_cleared 与武志——
	# 单命链（challenge_*）与修行录里那些"正式通关"条目照发。
	# 最疼的一条是死亡分支：`_settle_challenge` 会 wipe_challenge() + 香蕉币清零，
	# 于是"链走到第三关顺手点了今天一签、签指第二关、死了"= 整趟链归零。
	# 本节把这条边界钉死在链上：
	#   · 签局开局不吃链的血与构筑（否则是拿链的强度白嫖一局）；
	#   · 签局赢了不推链、不覆盖链的存档；
	#   · 签局死了不清链、不清币、不写 wiped_once。
	var chain_hp := 58.0
	var chain_owned := {"p_damage": 3}
	GameState.challenge_hp = chain_hp
	GameState.challenge_level = 2
	GameState.challenge_level_lv = 9
	GameState.challenge_owned = chain_owned.duplicate()
	GameState.coins = 777
	GameState.skill_points = 5
	GameState.set_flag("wiped_once", false)
	GameState.daily_day = DailyDB.today_key()
	GameState.daily_sign_id = String(sign.get("id", ""))
	GameState.daily_active = true
	LevelDB.selected_level = int(sign.get("level", 0))

	if main != null and is_instance_valid(main):
		main.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child(main)
	for _i in range(4):
		await get_tree().process_frame
	pl = get_tree().get_first_node_in_group("player")
	if pl == null:
		_errors.append("签局（链态）实例化后找不到 player")
		_report()
		return
	var max_hp_now := float(pl.stat("max_hp"))
	_expect("签局开局吃满血，不吃链上剩下的 %.0f" % chain_hp,
		is_equal_approx(float(pl.get("health")), max_hp_now),
		"%.1f / %.1f" % [float(pl.get("health")), max_hp_now])
	_expect("签局开局不继承链的构筑",
		int((pl.get("owned") as Dictionary).get("p_damage", 0)) == 0,
		"p_damage=%d" % int((pl.get("owned") as Dictionary).get("p_damage", 0)))
	_expect("签局开局不算「带伤上路」", not bool(main.get("_carried_in")),
		str(main.get("_carried_in")))

	# 死在半路：链上的一切都必须原样留着
	main.set("wave_index", 3)
	main.call("_finish", false)
	for _i in range(3):
		await get_tree().process_frame
	_expect("签局死亡不清链上的血",
		is_equal_approx(GameState.challenge_hp, chain_hp), "%.1f" % GameState.challenge_hp)
	# 币要分两层看：死亡清算会把它清成 0（旧 bug），而签局本身是**真的打了一局**，
	# 结算该发的币照发——所以判据是"只增不清"，不是"一分不动"。
	_expect("签局死亡不清香蕉币（只增不清）", GameState.coins >= 777,
		str(GameState.coins))
	_expect("签局死亡不清链的构筑",
		GameState.challenge_owned.size() == 1
		and int(GameState.challenge_owned.get("p_damage", 0)) == 3,
		GameState.pack_owned(GameState.challenge_owned))
	_expect("签局死亡不清链的关数与技能点",
		GameState.challenge_level == 2 and GameState.skill_points == 5,
		"第 %d 关 / %d 点" % [GameState.challenge_level, GameState.skill_points])
	_expect("签局死亡不写 wiped_once（那不是一次清算）",
		not GameState.get_flag("wiped_once"), str(GameState.get_flag("wiped_once")))

	# 通关：链同样一动不动（尤其不能被签局剩下的血覆盖）
	if main != null and is_instance_valid(main):
		main.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	main = (load("res://main.tscn") as PackedScene).instantiate()
	add_child(main)
	for _i in range(4):
		await get_tree().process_frame
	main.set("wave_index", maxi(int(main.get("wave_total")) - 1, 0))
	main.call("_finish", true)
	for _i in range(3):
		await get_tree().process_frame
	_expect("签局通关不覆盖链上的血",
		is_equal_approx(GameState.challenge_hp, chain_hp), "%.1f" % GameState.challenge_hp)
	_expect("签局通关不推链的关数", GameState.challenge_level == 2,
		"第 %d 关" % GameState.challenge_level)
	_expect("签局通关不覆盖链的构筑/等级",
		int(GameState.challenge_owned.get("p_damage", 0)) == 3
		and GameState.challenge_level_lv == 9,
		"%s Lv.%d" % [GameState.pack_owned(GameState.challenge_owned),
			GameState.challenge_level_lv])
	# 结算页的两道门（v1.21）：签局通关不给「带伤继续」，且判据不能靠
	# `daily` 字典空不空来反推——那是在拿记账结果的形状当模式标记用。
	var win_screen: Node = null
	for c in main.get_children():
		if c is CanvasLayer and c.get("daily") != null \
				and not (c.get("daily") as Dictionary).is_empty():
			win_screen = c
	_expect("结算页收到 is_daily=true（模式标记显式传）",
		win_screen != null and bool(win_screen.get("is_daily")),
		"找到" if win_screen != null else "没找到")
	if win_screen != null:
		_expect("签局通关不给「带伤继续」", not bool(win_screen.call("_can_continue")),
			str(win_screen.call("_can_continue")))
		win_screen.set("daily", {})
		_expect("daily 字典换成空的也不冒出「带伤继续」",
			not bool(win_screen.call("_can_continue")),
			str(win_screen.call("_can_continue")))
	# 收尾：链是本节自己造的，别留给后面的断言
	GameState.wipe_challenge()
	GameState.coins = 0

	# ---- 5. 换天：签必须换人 ----
	var other := DailyDB.sign_of(DailyDB.prev_day(DailyDB.today_key()))
	_expect("昨天的签与今天不同（换签生效）",
		String(other.get("id", "")) != String(sign.get("id", "")),
		"%s vs %s" % [String(other.get("id", "")), String(sign.get("id", ""))])

	_dir_cleanup()
	_report()


func _expect(label: String, ok: bool, got: String) -> void:
	if ok:
		print("[DAILY] ✓ %s（%s）" % [label, got])
	else:
		_errors.append("%s 不符（实测 %s）" % [label, got])


func _dir_cleanup() -> void:
	var f := FileAccess.open(TEMP_SAVE, FileAccess.WRITE)
	if f != null:
		f.close()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SAVE))


func _report() -> void:
	print("")
	print("[DAILY] ---- 汇总 ----")
	if _errors.is_empty():
		print("[DAILY] 错误条目      : 0")
	else:
		for e in _errors:
			print("[DAILY] x %s" % e)
		print("[DAILY] 错误条目      : %d" % _errors.size())
	print("[DAILY] ==== 今日一签端到端测试结束 ====")
	get_tree().quit(0 if _errors.is_empty() else 1)
