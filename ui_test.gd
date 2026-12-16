## UI 冒烟测试（非游戏入口，仅用于验证）
##
## 运行方式：
##   godot --headless --path <项目> --quit-after 600 res://ui_test.tscn
##
## 存在的理由：开始界面整棵 UI 都是代码现场构建的，
## 最常见的死法是"某个子页面从没被打开过，玩家一点就崩"。
## 这里实例化 start_screen，把每个子页面真打开一遍，
## 并遍历技能库全部条目逐一渲染详情，确保没有哪条路径是死的。
extends Node2D

var _errors: Array[String] = []
var _onscreen_checked: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var sc := load("res://start_screen.tscn") as PackedScene
	if sc == null:
		_errors.append("start_screen.tscn 无法加载")
		_report()
		return
	var ss := sc.instantiate()
	add_child(ss)
	await get_tree().process_frame
	await get_tree().process_frame
	_check_onscreen(ss)

	# 逐页打开：商店 / 介绍 / 技能库 / 图鉴 / 战绩 / 修行录 / 今日一签 / 设置
	for page in ["shop", "intro", "skills", "codex", "records", "deeds", "daily", "settings"]:
		ss.call("_show_page", page)
		# 必须等两帧：第一帧只是把页面切为可见，容器的重新排布要到下一帧才落地。
		# 只等一帧就去量矩形，会得到尚未收敛的旧值（实测把返回按钮量成 y=1342 的假报警）。
		await get_tree().process_frame
		await get_tree().process_frame
		if not is_instance_valid(ss):
			_errors.append("打开页面 %s 后界面被销毁" % page)
			_report()
			return
		# 每个子页面打开后都要复查一遍：页面是代码现场构建的，位置算错同样会跑出屏幕
		_check_onscreen(ss)
		print("[UI] ok 页面 %s" % page)

	# ---- 可达性护栏：按钮在屏幕上 ≠ 真的点得到 ----
	#
	# 曾出现两件事叠加：① 右上角三颗导航被算出屏幕外；② 修好位置后仍然点不动——
	# 铺满全屏的容器默认是 PASS，会把落在它范围内的点击"上传"给父节点（root 是 STOP，直接吃掉），
	# 盖在它下面的按钮永远收不到事件。矩形检查对第 ② 种完全无感，所以必须真点一次。
	ss.call("_show_page", "")
	await get_tree().process_frame
	await get_tree().process_frame
	# 对照组：主界面「介绍」没有任何东西盖着。它都点不动，说明本检测方法失效，结论不可用。
	# （v1.4 起「商城」在技能库关停时是隐藏的，不能当对照组）
	_push_click(_btn_center(ss, "介绍"))
	await get_tree().process_frame
	await get_tree().process_frame
	if String(ss.get("_page")) != "intro":
		_errors.append("对照组「介绍」点击无响应（页面仍为「%s」）——点击检测方法失效，可达性结论不可用"
			% String(ss.get("_page")))
	# 设置页的音频自检必须真的写出内容（写不出来等于没有诊断）
	ss.call("_show_page", "settings")
	await get_tree().process_frame
	await get_tree().process_frame
	var diag := _find_label(ss, "输出设备")
	if diag == null:
		_errors.append("设置页没有音频自检信息")
	else:
		print("[UI] ok 音频自检：%s" % String(diag.text).replace("\n", " / "))
	ss.call("_show_page", "")

	for k in ["intro", "skills", "codex", "records", "deeds", "settings"]:
		var b := (ss.get("_nav_buttons") as Dictionary).get(k, null) as Button
		if b == null:
			_errors.append("导航按钮 %s 不存在" % k)
			continue
		_push_click(b.get_global_rect().get_center())
		await get_tree().process_frame
		await get_tree().process_frame
		if String(ss.get("_page")) != k:
			_errors.append("点「%s」没反应（页面仍是「%s」）：按钮被上层容器吃掉了点击"
				% [String(b.text), String(ss.get("_page"))])
		else:
			print("[UI] 可达 ok 导航 %s" % k)

	# 技能库：逐条点击，确保每条详情都能渲染
	ss.call("_show_page", "skills")
	await get_tree().process_frame
	var entries: Array = ss.get("_skill_entries")
	print("[UI] 技能库条目数：%d" % entries.size())
	if entries.size() < 20:
		_errors.append("技能库条目异常偏少：%d（武器 8 + 被动 22 应为 30）" % entries.size())
	for i in range(entries.size()):
		ss.call("_on_skill_picked", i)
		await get_tree().process_frame
		if not is_instance_valid(ss):
			_errors.append("点击第 %d 条技能后界面被销毁" % i)
			_report()
			return

	# 图鉴：锁定态与解锁态各走一遍。
	# 两种状态的详情面板分支不同（解锁态才渲染数值卡与说明），
	# 只测其中一种会让另一条分支长期处于"没人跑过"的状态。
	# 解锁只在内存里做——headless 下 codex_writable 为 false，不会落盘。
	ss.call("_show_page", "codex")
	await get_tree().process_frame
	var saved_codex: Dictionary = GameState.codex.duplicate()
	var centries: Array = ss.get("_codex_entries")
	print("[UI] 图鉴条目数：%d" % centries.size())
	# 条目数直接由五张表算出来，不再写死：v0.7 加了「兵器通灵」一栏（+8），
	# v1.15 加了「劫数」一栏（+13）。写死数字的话每次加内容都要改，
	# 漏改就会变成"少了一栏也没人发现"。
	var expect_codex: int = (LoreDB.enemy_info().size() + UpgradeDB.WEAPONS.size()
		+ UpgradeDB.EVOLUTIONS.size() + LevelDB.ENDLESS_THEMES.size()
		+ TrialDB.TRIALS.size())
	for up in UpgradeDB.UPGRADES:
		if String(up["kind"]) == "passive":
			expect_codex += 1
	if centries.size() != expect_codex:
		_errors.append("图鉴条目数 %d 与四张表算出的 %d 不一致（有分类没接进来）"
			% [centries.size(), expect_codex])
	# 图鉴配图覆盖率：每条都要有对应图标，少一张界面上就留个空白框。
	# 以后加新妖物 / 兵器 / 心得却忘了补图，这里会立刻报出来。
	var miss_icons: Array[String] = []
	for e in centries:
		var p := String(ss.call("_codex_icon_path", e))
		if not ResourceLoader.exists(p):
			miss_icons.append(p)
	if not miss_icons.is_empty():
		_errors.append("图鉴缺图 %d 张：%s" % [miss_icons.size(), ", ".join(miss_icons)])
	else:
		print("[UI] ok 图鉴配图 %d/%d 齐全" % [centries.size(), centries.size()])
	# 文件在还不够，得真的挂到列表按钮上（Button.icon 静默失败不会报错）
	var lbox := ss.get("_codex_list_box") as VBoxContainer
	if lbox != null:
		var with_icon := 0
		for c in lbox.get_children():
			if c is Button and (c as Button).icon != null:
				with_icon += 1
		if with_icon != centries.size():
			_errors.append("图鉴列表只有 %d/%d 条挂上了图标" % [with_icon, centries.size()])
		else:
			print("[UI] ok 图鉴列表 %d 条图标全部挂载" % with_icon)
	for i in range(centries.size()):
		ss.call("_on_codex_picked", i)
		await get_tree().process_frame
		if not is_instance_valid(ss):
			_errors.append("点击第 %d 条图鉴（锁定态）后界面被销毁" % i)
			GameState.codex = saved_codex
			_report()
			return
	for e in centries:
		GameState.codex["%s/%s" % [String(e["kind"]), String(e["id"])]] = true
	ss.call("_show_page", "codex")
	await get_tree().process_frame
	for i in range(centries.size()):
		ss.call("_on_codex_picked", i)
		await get_tree().process_frame
		if not is_instance_valid(ss):
			_errors.append("点击第 %d 条图鉴（解锁态）后界面被销毁" % i)
			GameState.codex = saved_codex
			_report()
			return
	# 详情大图也要真的挂上（最后一次点击后详情仍在树上）
	var dbox := ss.get("_codex_detail_box") as VBoxContainer
	if dbox != null:
		var has_pic := false
		for c in dbox.get_children():
			if c is TextureRect and (c as TextureRect).texture != null:
				has_pic = true
				break
		if not has_pic:
			_errors.append("图鉴详情没有挂上大图")
		else:
			print("[UI] ok 图鉴详情大图已挂载")
	# 劫数条目（v1.16）：副标题与数值卡两处原来都在开天窗——
	# unlocked_codex_meta 漏了 trial 分支（渲染成空标签），详情里也没有数值卡。
	var trial_e: Dictionary = {}
	var trial_idx := -1
	for i in range(centries.size()):
		if String((centries[i] as Dictionary)["kind"]) == "trial":
			trial_e = centries[i]
			trial_idx = i
			break
	if trial_e.is_empty():
		_errors.append("图鉴里找不到劫数条目（TrialDB.TRIALS 没接进图鉴）")
	else:
		# 上一轮循环停在最后一条（恰好也是劫数），但别依赖这个巧合：
		# 显式点一次，详情里渲染的才是这一条。
		ss.call("_on_codex_picked", trial_idx)
		await get_tree().process_frame
		if String(ss.call("unlocked_codex_meta", trial_e)) == "":
			_errors.append("劫数图鉴条目的副标题为空（unlocked_codex_meta 缺 trial 分支）")
		var detail_txt := ""
		for c in dbox.get_children():
			if c is Label:
				detail_txt += String((c as Label).text) + "\n"
		if not detail_txt.contains("自身"):
			_errors.append("劫数图鉴详情没有数值卡（缺「自身 …」一行）")
		elif String(ss.call("unlocked_codex_meta", trial_e)).find("劫数") < 0:
			_errors.append("劫数图鉴副标题没写「劫数」：%s" % String(ss.call("unlocked_codex_meta", trial_e)))
		else:
			print("[UI] ok 劫数图鉴详情：副标题「%s」+ 数值卡齐全"
				% String(ss.call("unlocked_codex_meta", trial_e)))
	print("[UI] ok 图鉴 %d 条，锁定 / 解锁两种详情均渲染正常" % centries.size())
	GameState.codex = saved_codex

	# 劫数三择面板（v1.15）：三张卡都要真的构建出来，选中信号要真的发出来。
	# 它在真实流程里挂在暂停态下，这里只验"结构与交互"，不验暂停互斥
	# （那是 main 的状态机，content_test 的链路段会直接调 apply_trial）。
	var ts := (load("res://ui/trial_select.gd") as Script).new() as CanvasLayer
	add_child(ts)
	var trng := RandomNumberGenerator.new()
	trng.seed = 777
	var tpicks := TrialDB.roll(trng, 3)
	# 第三个参数是本局已押的劫数（v1.16）：面板要把它显示成一行备忘。
	# 这里塞两条一赌一稳，顺便验证"其中赌注 N"的计数。
	ts.call("open_choices", tpicks, 2, ["blood_moon", "breath"])
	await get_tree().process_frame
	var tcards: Array = ts.get("_cards")
	var tids: Array = ts.get("_ids")
	if tcards.size() != 3 or tids.size() != 3:
		_errors.append("劫数面板只建出 %d 张卡 / %d 个 id（期望 3/3）"
			% [tcards.size(), tids.size()])
	else:
		print("[UI] ok 劫数面板三张卡构建正常（%s）" % ", ".join(tids))
	# 已押备忘（v1.16）：一行"已押 2 道：血月、歇口气 · 其中赌注 1"。
	# 面板一旦忘了传 history，这一行就不存在——玩家会以为自己是第一次押。
	var ledger_txt := ""
	for lb in ts.find_children("*", "Label", true, false):
		var t2 := String((lb as Label).text)
		if t2.begins_with("已押"):
			ledger_txt = t2
			break
	if ledger_txt == "":
		_errors.append("劫数面板没有画出「已押」备忘行")
	elif not ledger_txt.contains("已押 2 道") or not ledger_txt.contains("其中赌注 1"):
		_errors.append("劫数面板的已押备忘内容不对：%s" % ledger_txt)
	else:
		print("[UI] ok 劫数面板已押备忘：%s" % ledger_txt)
	var chosen := [""]   # ⚠️ GDScript 的 lambda 按值捕获局部变量，直接捕获 String 收不到写入
	ts.connect("chose", func(id: String) -> void: chosen[0] = id)
	ts.call("_commit", String(tpicks[0]))
	await get_tree().process_frame
	if chosen[0] != String(tpicks[0]):
		_errors.append("劫数面板点选后 chose 信号未发出或内容不符（期望 %s，实际 %s）"
			% [String(tpicks[0]), String(chosen[0])])
	else:
		print("[UI] ok 劫数面板选中信号正常（%s）" % String(chosen[0]))
	ts.queue_free()
	await get_tree().process_frame

	# 修行录（v0.8）：与图鉴一样，锁定 / 解锁两种详情分支都要真的渲染一遍。
	# 解锁只改内存 —— headless 下 unlock_deed 走的是 codex_writable 闸门，不会落盘。
	ss.call("_show_page", "deeds")
	await get_tree().process_frame
	var saved_deeds: Dictionary = GameState.deeds.duplicate()
	var denteries: Array = ss.get("_deed_entries")
	print("[UI] 修行录条目数：%d" % denteries.size())
	if denteries.size() != DeedDB.count():
		_errors.append("修行录条目数 %d 与 DeedDB.count() %d 不一致"
			% [denteries.size(), DeedDB.count()])
	for i in range(denteries.size()):
		ss.call("_on_deed_picked", i)
		await get_tree().process_frame
		if not is_instance_valid(ss):
			_errors.append("点击第 %d 条修行录（未达成态）后界面被销毁" % i)
			GameState.deeds = saved_deeds
			_report()
			return
	for d in denteries:
		GameState.deeds[String(d["id"])] = true
	ss.call("_show_page", "deeds")
	await get_tree().process_frame
	for i in range(denteries.size()):
		ss.call("_on_deed_picked", i)
		await get_tree().process_frame
		if not is_instance_valid(ss):
			_errors.append("点击第 %d 条修行录（已达成态）后界面被销毁" % i)
			GameState.deeds = saved_deeds
			_report()
			return
	print("[UI] ok 修行录 %d 条，未达成 / 已达成两种详情均渲染正常" % denteries.size())
	GameState.deeds = saved_deeds

	# 今日一签（v1.19）：签面必须**真的有字**。
	# 这一页最容易静默失效的地方是"标签建好了但一个字都没填"——
	# 渲染仍然成功、按钮仍然可点、截图里只是一片空白，肉眼要盯很久才发现。
	ss.call("_show_page", "daily")
	await get_tree().process_frame
	await get_tree().process_frame
	_check_onscreen(ss)
	var dhead := ss.get("_daily_head") as Label
	var dpoem := ss.get("_daily_poem") as Label
	var dluck := ss.get("_daily_luck") as Label
	var dtoday := ss.get("_daily_today") as Label
	var dgo := ss.get("_daily_go") as Button
	var dsign := DailyDB.sign_of(DailyDB.today_key())
	if dhead == null or dpoem == null or dluck == null or dtoday == null or dgo == null:
		_errors.append("今日一签页缺控件（签号/签诗/运势/战绩/求签按钮）")
	else:
		if not String(dhead.text).contains(String(dsign.get("name", "@@"))) and not dsign.is_empty():
			_errors.append("今日一签的签号行没写出签名（实测「%s」）" % String(dhead.text))
		var poem_expect := "\n".join(DailyDB.poem_lines(dsign))
		if dsign.is_empty():
			_errors.append("系统日期读不出签")
		elif String(dpoem.text) != poem_expect:
			_errors.append("签诗与 DailyDB 不一致（渲染「%s」）" % String(dpoem.text).replace("\n", "/"))
		if String(dluck.text).strip_edges() == "" or String(dtoday.text).strip_edges() == "":
			_errors.append("今日一签的运势 / 今日战绩是空白")
		if String(dgo.text).strip_edges() == "":
			_errors.append("今日一签的求签按钮没有文字")
		print("[UI] ok 今日一签：%s　·　求签按钮「%s」" % [
			String(dhead.text), String(dgo.text)])
	# 首屏入口按钮的文字必须与当天状态一致（已斩 / 再求 / 待求）
	var entry := String(ss.call("daily_entry_text"))
	if not entry.contains("今日一签"):
		_errors.append("首屏「今日一签」入口文字异常：「%s」" % entry)
	else:
		print("[UI] ok 首屏入口：%s" % entry)

	# 战绩页：写入临时纪录后重开页面，确认排行表能渲染
	ss.call("_show_page", "records")
	await get_tree().process_frame
	_check_onscreen(ss)

	# 设置开关 + 恢复默认
	for d in GameState.SETTING_DEFS:
		ss.call("_on_setting_toggled", not GameState.get_setting(String(d["key"])), String(d["key"]))
	await get_tree().process_frame
	ss.call("_on_reset_settings")
	await get_tree().process_frame
	# 还原默认值，避免污染同一进程里的后续测试
	for d in GameState.SETTING_DEFS:
		GameState.set_setting(String(d["key"]), bool(d["default"]))

	ss.call("_show_page", "")
	await get_tree().process_frame
	await _test_level_select()
	await _test_theme()
	await _test_font_coverage()
	await _test_weapon_select()
	await _test_result_screen()
	_report()


## 结算页（v0.9 新增覆盖）。
##
## 它此前从没进过 UI 测试——它只在打完一局时出现，而"打完一局"在测试里代价太高。
## 结果就是本次往里塞了演武录整整 5–8 行之后，没人能回答
## "1280×720 下按钮还留没留在屏幕里"。这里直接构造一局的成绩单把它顶起来量。
##
## 属性必须在 add_child **之前**设好：结算页在 _ready() 里就把整屏构建完了，
## 之后再改属性不会影响已经生成的标签。
func _test_result_screen() -> void:
	print("[UI] ---- 结算页 ----")
	var sc := load("res://result_screen.tscn") as PackedScene
	if sc == null:
		_errors.append("result_screen.tscn 无法加载")
		return
	var rev := {
		"time": 240.0, "dmg": 24000.0, "dps": 100.0, "taken": 300.0, "taken_per_min": 75.0,
		"hits_taken": 40, "healed": 120.0, "kills": 420, "kills_per_min": 105.0,
		"hits": 900, "crit_rate": 12.5, "bursts": 6, "dashes": 30, "distance": 9000.0,
		"peak_enemies": 48, "danger_ratio": 0.12, "best_streak": 22,
		"lives": 1.5, "lives_per_min": 0.38,
		"srcs": [["staff", 0.62], ["cloud", 0.21], ["dot", 0.12], ["other", 0.05]],
		"top_kills": [["grunt", 300], ["brute", 60], ["bone", 40]],
	}
	# 武志（v0.10）：**用真实 API 生成**，不手写字典。
	# 手写的话字段名一旦在实现里改了（比如 broken 改成 new_records），
	# 这里照样全绿、结算页却渲染不出东西——契约漂移是抓不到的。
	# 走两局：第一局建档，第二局全面更好 → 拿第二局的返回值喂给结算页，
	# 那才是玩家真会看到的形态（有历史、有 ★ 、刚首次通关）。
	var path_before := GameState.save_path
	var w_before := GameState.codex_writable
	var rec_before: Dictionary = GameState.records.duplicate(true)
	GameState.save_path = "user://_ui_test_save.cfg"
	GameState.codex_writable = true
	GameState.records.clear()
	var worse := rev.duplicate()
	worse["kills"] = 120
	worse["dps"] = 40.0
	worse["lives_per_min"] = 0.80
	worse["danger_ratio"] = 0.35
	worse["best_streak"] = 5
	GameState.record_run(0, worse, false, 8, 200.0)
	var rec := GameState.record_run(0, rev, true, 20, 240.0)
	if rec.is_empty():
		_errors.append("武志 record_run 返回空字典（在可写模式下不该为空）")
	if (rec.get("broken", []) as Array).size() < 3:
		_errors.append("武志第二局应至少破 3 项，实际 %d" % (rec.get("broken", []) as Array).size())
	GameState.records = rec_before
	GameState.save_game()
	GameState.codex_writable = w_before
	GameState.save_path = path_before
	DirAccess.remove_absolute("user://_ui_test_save.cfg")
	# 两种结局各来一遍：判语分支不同（通关多一段解锁提示），布局高度也不同
	for state in ["won", "lost"]:
		var rs := sc.instantiate()
		rs.set("won", state == "won")
		rs.set("survive_time", 240.0)
		rs.set("kills", 420)
		rs.set("level", 28)
		rs.set("reward", 320)
		rs.set("boss_killed", 3)
		rs.set("level_index", 0)
		rs.set("wave_reached", 20 if state == "won" else 13)
		rs.set("wave_total", 20)
		rs.set("owned", {"w_staff": 6, "w_cloud": 3, "e_staff": 1, "p_hp": 2})
		rs.set("review", rev)
		rs.set("record", rec)
		add_child(rs)
		await get_tree().process_frame
		await get_tree().process_frame
		_check_onscreen(rs)
		_check_no_overflow(rs)
		if _find_label(rs, "演武录") == null:
			_errors.append("结算页（%s）没有渲染出演武录" % state)
		if _find_label(rs, "输出构成") == null:
			_errors.append("结算页（%s）没有渲染出输出构成" % state)
		# 判语必须显示成人话，不能是 flag id
		if _find_label(rs, "「") == null:
			_errors.append("结算页（%s）没有渲染出判语" % state)
		if _find_label(rs, "武志") == null:
			_errors.append("结算页（%s）没有渲染出武志" % state)
		# 挑战（v1.1）：单命连闯在流程上必须是通的——
		# 通关态要有"带伤继续进下一关"，失败态不能有（命都没了继续什么）。
		# 这一条不在屏幕里被点到的按钮，等于挑战模式只有一半。
		var cont_btn := _find_button(rs, "带伤继续")
		if state == "won":
			if cont_btn == null:
				_errors.append("结算页（won）没有「带伤继续」按钮——挑战流程是断的")
			else:
				_expect_clickable(rs, cont_btn, "结算页（won）带伤继续")
				print("[UI] ok 结算页 won 态有「带伤继续」")
		elif cont_btn != null:
			_errors.append("结算页（lost）不该出现「带伤继续」")
		# 挑战进度行：单命模式下"这条命走到第几关"是唯一长期账，必须看得见
		if _find_label(rs, "挑战进度") == null:
			_errors.append("结算页（%s）没有渲染出挑战进度" % state)
		var nbroken := (rec.get("broken", []) as Array).size()
		if _find_label(rs, "刷新 %d 项" % nbroken) == null:
			_errors.append("结算页（%s）没有渲染出破纪录条数（应为 %d 项）" % [state, nbroken])
		if _find_label(rs, "最快通关") == null:
			_errors.append("结算页（%s）没有渲染出最快通关用时" % state)
		print("[UI] ok 结算页 %s 态" % state)

		# 商城入口已全部收到主菜单（v1.0.4）：结算页只报"你还有多少技能点"，
		# 不再就地开商店。这里守住"别又长回来"——多一个入口就多一处要维护的点击路径。
		if _find_button(rs, "商城") != null:
			_errors.append("结算页（%s）又出现商城按钮了" % state)
		if GameState.SKILL_LIB_ENABLED and _find_label(rs, "技能点") == null:
			_errors.append("结算页（%s）没有显示技能点" % state)
		rs.queue_free()
		await get_tree().process_frame

	# ---- 最大内容量压力：结算页每一行都顶满 ----
	#
	# v0.9 的教训是"内容还会继续变长"：加演武录 5–8 行就把按钮顶到屏幕外
	# （1280×720 下 y=702、底边 754 > 720）。v0.10 又加了武志这块，
	# 所以这里故意把**所有**会变长的部分同时拉到最大值——5 条新道行、
	# 两条判语、破纪录 + 首次通关 + 最快通关——再验一次按钮还在不在屏幕里。
	# 只测"平均一局"是抓不到这种叠加的。
	var big_rev := rev.duplicate()
	big_rev["lives_per_min"] = 1.4   # > 0.95 → tanky
	big_rev["danger_ratio"] = 0.45   # > 0.28 → danger
	var big_deeds: Array[String] = []
	for d in DeedDB.entries():
		big_deeds.append(String((d as Dictionary).get("id", "")))
		if big_deeds.size() >= 5:
			break
	var big := sc.instantiate()
	big.set("won", true)
	big.set("survive_time", 400.0)
	big.set("kills", 900)
	big.set("level", 40)
	big.set("reward", 900)
	big.set("boss_killed", 6)
	big.set("level_index", 3)
	big.set("wave_reached", 20)
	big.set("wave_total", 20)
	big.set("owned", {
		"w_staff": 8, "w_cloud": 8, "w_lotus": 8, "w_fan": 8, "w_ring": 8,
		"e_staff": 1, "e_cloud": 1, "e_lotus": 1, "e_fan": 1, "e_ring": 1, "p_hp": 5,
	})
	big.set("review", big_rev)
	big.set("record", rec)
	big.set("new_deeds", big_deeds)
	add_child(big)
	await get_tree().process_frame
	await get_tree().process_frame
	_check_onscreen(big)
	_check_no_overflow(big)
	for needle in ["武志", "修行录 · 新得 5 条", "挨得太多", "险境太久"]:
		if _find_label(big, needle) == null:
			_errors.append("压力用例缺少「%s」" % needle)
	# 内容再长也必须能滚：滚动容器的内容高度必须大于可视高度，
	# 否则就是"内容被钉死成可视高度、多出来的看不见"（Godot 4 的 EXPAND_FILL 陷阱）
	var sc_node := _find_scroll(big)
	if sc_node == null:
		_errors.append("压力用例找不到滚动容器")
	elif sc_node.get_child(0) != null:
		var inner := sc_node.get_child(0) as Control
		if inner.size.y <= sc_node.size.y:
			_errors.append("压力用例内容高 %.0f 未超过可视高 %.0f——滚动容器没起作用"
				% [inner.size.y, sc_node.size.y])
		else:
			print("[UI] ok 压力用例可滚动（内容 %.0f > 可视 %.0f）" % [inner.size.y, sc_node.size.y])
	print("[UI] ok 结算页压力用例（5 条道行 + 2 条判语 + 武志）")
	big.queue_free()
	await get_tree().process_frame

	# 轮回劫：武志六项里的"最远波数"与它自己的轮回纪录完全重复，
	# 而且没有"通关时间"可比，所以这一态必须**不显示**武志、但照常显示轮回纪录。
	var el := sc.instantiate()
	el.set("won", false)
	el.set("survive_time", 300.0)
	el.set("kills", 600)
	el.set("level", 30)
	el.set("reward", 500)
	el.set("boss_killed", 4)
	el.set("level_index", LevelDB.ENDLESS_INDEX)
	el.set("wave_reached", 16)
	el.set("wave_total", 16)
	el.set("owned", {"w_staff": 6, "w_cloud": 3})
	el.set("review", rev)
	el.set("record", rec)
	el.set("endless_summary", {
		"best_wave": 16, "best_time": 300.0, "best_kills": 600,
		"new_best": true, "runs": 3,
	})
	add_child(el)
	await get_tree().process_frame
	await get_tree().process_frame
	_check_onscreen(el)
	_check_no_overflow(el)
	if _find_label(el, "武志") != null:
		_errors.append("轮回劫结算页显示了武志（它的纪录已在轮回纪录里，会印两遍）")
	if _find_label(el, "轮回纪录") == null:
		_errors.append("轮回劫结算页没有显示轮回纪录")
	print("[UI] ok 结算页轮回劫态（无武志、有轮回纪录）")
	el.queue_free()
	await get_tree().process_frame


## 选关界面：关卡卡片是横向排开的，加第三关之后最容易出的错是"第三张卡被挤出屏幕"。
## start_screen 的页面检查覆盖不到这里（它是另一个场景），所以单独开一段。
## 关键点是**先解锁全部关卡再量**——未解锁的卡片按钮是 disabled，
## 而布局溢出只在卡片真正铺满一行时才会暴露。
func _test_level_select() -> void:
	print("[UI] ---- 选关界面 ----")
	# 直接改字典而不走 set_flag：后者会落盘，把测试用的解锁状态写进玩家存档。
	var saved_flags: Dictionary = GameState.flags.duplicate()
	for i in range(LevelDB.level_count()):
		var prev := LevelDB.level(i - 1)
		if not prev.is_empty():
			GameState.flags["cleared_" + String(prev.get("id", ""))] = true
	var sc := load("res://level_select.tscn") as PackedScene
	if sc == null:
		_errors.append("level_select.tscn 无法加载")
		GameState.flags = saved_flags
		return
	var ls := sc.instantiate()
	add_child(ls)
	# 等两帧：容器排布要下一帧才落地，与上面页面检查同理
	await get_tree().process_frame
	await get_tree().process_frame
	_check_onscreen(ls)
	var enter := 0
	for b in _collect_buttons(ls):
		var t := String((b as Button).text) if b is Button else ""
		if t.contains("进") or t.contains("解锁"):
			enter += 1
	# 4 关 + 1 张「轮回劫」卡片：无尽不进 level_count()，却同样要占一个格位。
	# 少算它会让最后一张卡被挤出屏幕而测试全绿。
	var expected_cards := LevelDB.level_count() + 1
	if enter != expected_cards:
		_errors.append("选关卡片数 %d 与预期 %d 不一致（关卡 %d + 轮回劫 1）"
			% [enter, expected_cards, LevelDB.level_count()])
	else:
		print("[UI] ok 选关卡片 %d 张，全部在视口内" % enter)
	# 真正点一下：位置在屏幕内 ≠ 点得到（full rect 的容器会把点击全吞掉）。
	# v1.0.3 就是这条抓出来的：铺满全屏的关卡容器把「返回」的点击全吃了。
	if _find_button(ls, "商城") != null:
		_errors.append("选关页又出现商城按钮了（入口应只在主菜单）")
	var ls_back := _find_button(ls, "返回")
	if ls_back != null:
		_expect_clickable(ls, ls_back, "选关页返回")
	ls.queue_free()
	GameState.flags = saved_flags


func _collect_buttons(n: Node) -> Array[Node]:
	var out: Array[Node] = []
	for c in n.get_children():
		if c is Button:
			out.append(c)
		out.append_array(_collect_buttons(c))
	return out


## 布局护栏：交互按钮必须完整落在视口内。
##
## 存在的理由：本测试是直接调 _show_page() 打开页面的，完全绕过了"按钮在屏幕上哪个位置"这件事。
## 于是曾经出现过——右上角「技能库」「设置」被算出屏幕外（锚点在右边缘时又写了 position，
## 偏移量被当成绝对位置），测试全绿而实机根本点不到。这条护栏专门堵这个洞。
##
## 只检查不在 ScrollContainer 里的按钮：滚动内容本来就会超出可视区，那是正常的。
func _check_onscreen(root: Node) -> void:
	var vp := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	_scan_onscreen(root, vp, false)
	if _errors.is_empty():
		print("[UI] 屏幕内检查：受检按钮 %d 个，全部在视口内" % _onscreen_checked)


func _scan_onscreen(n: Node, vp: Rect2, in_scroll: bool) -> void:
	for c in n.get_children():
		var nested_scroll := in_scroll or (c is ScrollContainer)
		if c is Control:
			var ctl := c as Control
			# 必须用 is_visible_in_tree()：Control.visible 只反映自身，
			# 隐藏页面的子节点依然返回 true，会把别的页面的旧矩形当成当前页的问题重复报错。
			if ctl.is_visible_in_tree() and c is Button and not nested_scroll:
				_onscreen_checked += 1
				var r := ctl.get_global_rect()
				if not vp.encloses(r):
					_errors.append("按钮「%s」跑到屏幕外：矩形 %s 超出视口 %s" % [
						String(ctl.text), _fmt_rect(r), _fmt_rect(vp)])
		_scan_onscreen(c, vp, nested_scroll)


func _fmt_rect(r: Rect2) -> String:
	return "(%.0f,%.0f %.0fx%.0f)" % [r.position.x, r.position.y, r.size.x, r.size.y]


## 真实鼠标事件。必须用 push_input 直接喂给视口：
## Input.parse_input_event() 在 headless 下不进视口的 GUI 拾取管线（实测对照组也是 0 次触发）。
func _push_click(p: Vector2) -> void:
	var down := InputEventMouseButton.new()
	down.position = p
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	get_viewport().push_input(down, true)
	var up := InputEventMouseButton.new()
	up.position = p
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	get_viewport().push_input(up, true)


func _btn_center(root: Node, contains: String) -> Vector2:
	var b := _find_button(root, contains)
	if b == null:
		return Vector2.ZERO
	return b.get_global_rect().get_center()


func _find_label(root: Node, contains: String) -> Label:
	for c in root.get_children():
		if c is Label and String((c as Label).text).contains(contains):
			return c as Label
		var r := _find_label(c, contains)
		if r != null:
			return r
	return null


## 全局皮肤（v1.2）
##
## 这一组守的是"皮肤有没有真的生效"。
## 皮肤失效是典型的**静默失败**：贴图路径写错、属性名写错（patch_margin_* ≠ texture_margin_*），
## 游戏照常跑、测试照常绿，只有画面悄悄变回 Godot 默认灰方块。
## 所以这里必须直接查主题对象，而不是看"有没有报错"。
## 开局选兵器（v1.3）
##
## 三张卡是整个改动里唯一的交互入口，坏了就等于进不了游戏。
## 这里直接建浮层、喂三把兵器，验四件事：卡片数、卡上有兵器名、
## 三张都在视口内、点一下能发出 chose 信号。
func _test_weapon_select() -> void:
	print("[UI] ---- 开局选兵器 ----")
	var sel := CanvasLayer.new()
	sel.set_script(load("res://ui/weapon_select.gd"))
	add_child(sel)
	var picks: Array[String] = ["staff", "bow", "thunder"]
	sel.call("open_choose", picks)
	await get_tree().process_frame
	await get_tree().process_frame

	var cards := _collect_type(sel, "Control")
	var found: Array[Node] = []
	for c in cards:
		if c.get_script() != null and String(c.get_script().resource_path).ends_with("weapon_card.gd"):
			found.append(c)
	if found.size() != 3:
		_errors.append("选兵器界面应有 3 张卡，实际 %d 张" % found.size())
	else:
		print("[UI] ok 三张兵器卡已生成")

	# 卡面上要出现对应的兵器名（名字来自 WEAPONS 表，不是写死的）
	for wid in picks:
		var want := String(UpgradeDB.WEAPONS.get(wid, {}).get("name", ""))
		if want != "" and _find_label(sel, want) == null:
			_errors.append("选兵器卡上没有显示兵器名：%s" % want)

	# 卡必须完整在视口内（1280×720，三张 300 宽 + 间距）
	var vp := get_viewport_rect()
	for c in found:
		var r: Rect2 = (c as Control).get_global_rect()
		if r.position.x < -1.0 or r.position.y < -1.0 \
				or r.end.x > vp.size.x + 1.0 or r.end.y > vp.size.y + 1.0:
			_errors.append("选兵器卡超出视口：%s" % _fmt_rect(r))
			break

	# 点第一张：应当发出 chose
	var got := {"id": ""}
	sel.connect("chose", func(id: String) -> void: got["id"] = id)
	var first := found[0] as Control
	_push_click(first.get_global_rect().get_center())
	await get_tree().process_frame
	if String(got["id"]) == "":
		_errors.append("点击兵器卡没有发出 chose 信号")
	else:
		print("[UI] ok 点卡可选兵器（%s）" % String(got["id"]))
	sel.queue_free()
	await get_tree().process_frame


## 按名字收集某类节点（递归）
func _collect_type(root: Node, cls: String) -> Array[Node]:
	var out: Array[Node] = []
	for c in root.get_children():
		if c.is_class(cls):
			out.append(c)
		out.append_array(_collect_type(c, cls))
	return out


## 字形覆盖（v1.2.1）
##
## 这一条守的是"文案里出现了字体没有的字"。
## 它是纯粹的静默失败：不会报错、不会崩，只是页面上出现一个方块。
## 网页端尤其致命——浏览器拿不到系统字体兜底，桌面端能靠微软雅黑糊弄过去。
## 做法：把项目里所有 .gd / .tscn 的汉字掏出来，逐个问默认字体（含 fallbacks）有没有。
func _test_font_coverage() -> void:
	print("[UI] ---- 字形覆盖 ----")
	var f := ThemeDB.get_default_theme().default_font
	if f == null:
		_errors.append("默认字体为空，中文会全部变方块")
		return
	var files: Array[String] = []
	var stack: Array[String] = ["res://"]
	while not stack.is_empty():
		var d: String = stack.pop_back()
		var da := DirAccess.open(d)
		if da == null:
			continue
		da.list_dir_begin()
		var n := da.get_next()
		while n != "":
			var full := (d.path_join(n) if d != "res://" else "res://" + n)
			if da.current_is_dir():
				if not n.begins_with(".") and n != "build" and n != "_backup":
					stack.append(full)
			elif n.ends_with(".gd") or n.ends_with(".tscn"):
				files.append(full)
			n = da.get_next()
		da.list_dir_end()

	# 只扫**字符串字面量**，不扫注释。
	# 注释里写"微软雅黑""豆腐块"这类说明性文字很常见，那些字永远不会被渲染，
	# 混进来只会制造假警报。
	var str_re := RegEx.new()
	# 匹配 "..." 或 '...'（允许中间带转义），只取字面量里的汉字
	str_re.compile("\"([^\"\\\\]|\\\\.)*\"|'([^'\\\\]|\\\\.)*'")
	var seen := {}
	var missing := ""
	var n_missing := 0
	for path in files:
		var text := _strip_comments(FileAccess.get_file_as_string(path))
		if text == "":
			continue
		for m in str_re.search_all(text):
			var lit := m.get_string()
			for i in range(lit.length()):
				var code := lit.unicode_at(i)
				# 只查中日韩统一表意文字：ASCII / 标点 / 数字不需要管
				if code < 0x4E00 or code > 0x9FFF:
					continue
				if seen.has(code):
					continue
				seen[code] = true
				if not _font_has(f, code):
					n_missing += 1
					if n_missing <= 20:
						missing += String.chr(code)
	if n_missing > 0:
		_errors.append("字体缺 %d 个汉字（前 20 个：%s）——网页端会显示成方块"
			% [n_missing, missing])
	else:
		print("[UI] ok 字形覆盖完整（扫描 %d 个文件，%d 个汉字）" % [files.size(), seen.size()])


## 去掉注释（保留字符串内部的 #）
##
## 为什么要这一层：注释里经常**带引号**地举例子，比如中文说明里写 "微软雅黑"。
## 不剥注释的话，这些举例用的字会被当成 UI 文案扫进去，报一堆假缺字。
func _strip_comments(text: String) -> String:
	var out := ""
	for line in text.split("\n"):
		var cut := line.length()
		var in_str := false
		var quote := ""
		var i := 0
		while i < line.length():
			var ch := line[i]
			if in_str:
				if ch == "\\":
					i += 2
					continue
				if ch == quote:
					in_str = false
			else:
				if ch == "\"" or ch == "'":
					in_str = true
					quote = ch
				elif ch == "#":
					cut = i
					break
			i += 1
		out += line.substr(0, cut) + "\n"
	return out


func _font_has(f: Font, code: int) -> bool:
	if f.has_char(code):
		return true
	# fallbacks 只在实际排版时生效，has_char 不会自动往下找，这里自己走一遍
	for fb in f.fallbacks:
		if fb != null and _font_has(fb, code):
			return true
	return false


## 贴图中心区域的平均相对亮度（避开圆角与描边）
func _face_lum(path: String) -> float:
	var tex := load(path) as Texture2D
	if tex == null:
		return 0.5
	var img := tex.get_image()
	if img == null:
		return 0.5
	var w := img.get_width()
	var h := img.get_height()
	var x0 := int(w * 0.35)
	var x1 := int(w * 0.65)
	var y0 := int(h * 0.35)
	var y1 := int(h * 0.65)
	var acc := 0.0
	var n := 0
	for y in range(y0, y1):
		for x in range(x0, x1):
			var c := img.get_pixel(x, y)
			if c.a < 0.8:
				continue
			acc += _rel_lum(c)
			n += 1
	if n == 0:
		return 0.5
	return acc / float(n)


## 两色对比度（WCAG）
func _contrast(a: Color, other_lum: float) -> float:
	var la := _rel_lum(a)
	var hi := maxf(la, other_lum)
	var lo := minf(la, other_lum)
	return (hi + 0.05) / (lo + 0.05)


## WCAG 相对亮度（sRGB -> 线性 -> 加权）
func _rel_lum(c: Color) -> float:
	var f := func(v: float) -> float:
		return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * f.call(c.r) + 0.7152 * f.call(c.g) + 0.0722 * f.call(c.b)


func _test_theme() -> void:
	print("[UI] ---- 全局皮肤 ----")
	var th := ThemeDB.get_default_theme()
	if th == null:
		_errors.append("ThemeDB 没有默认主题")
		return
	# 贴图文件必须都在
	var need := [
		"btn_normal.png", "btn_hover.png", "btn_pressed.png", "btn_disabled.png",
		"btn_primary_normal.png", "btn_danger_normal.png",
		"panel_dark.png", "title_banner.png", "bar_bg.png", "bar_red.png", "bar_blue.png", "bar_gold.png",
	]
	var missing := ""
	for n in need:
		if not ResourceLoader.exists("res://assets/ui/" + n):
			missing += " " + n
	if missing != "":
		_errors.append("皮肤贴图缺失：%s" % missing)
	else:
		print("[UI] ok 皮肤贴图齐全（%d 张）" % need.size())

	# 按钮四态：缺态 = 玩家按下时没有任何反馈
	var states := ["normal", "hover", "pressed", "disabled"]
	var miss_state := ""
	for st in states:
		if th.get_stylebox(st, "Button") == null:
			miss_state += " " + st
	if miss_state != "":
		_errors.append("Button 缺少这些态的样式：%s" % miss_state)
	else:
		print("[UI] ok 按钮四态齐全")

	# 九宫格边界没设上 = 贴图被整体拉伸，圆角变成椭圆、描边变粗
	var b := th.get_stylebox("normal", "Button") as StyleBoxTexture
	if b == null:
		_errors.append("Button 常态样式不是贴图样式盒（皮肤没挂上）")
	else:
		if b.texture_margin_left <= 0.0 or b.texture_margin_top <= 0.0:
			_errors.append("按钮九宫格边界为 0（贴图会被整体拉伸）")
		else:
			print("[UI] ok 按钮九宫格边界 L%.0f T%.0f" % [b.texture_margin_left, b.texture_margin_top])
		if b.content_margin_left <= 0.0:
			_errors.append("按钮内容留白为 0（文字会压在描边上）")

	# 字色对比度（WCAG 相对亮度公式）。
	# 这一条是补课：按钮面是近白羊皮纸（实测亮度 0.95），而主题一开始配的是暖白字，
	# 等于白底白字——"字看不清"在测试里全绿，因为没人算过对比度。
	# 现在按 AA 级 4.5:1 卡：按钮字必须压到 0.35 以下，否则直接报错。
	# 按钮面亮度**从贴图里量**，不用我写死的常数——
	# 素材一换（比如把浅色按钮换成深色按钮），常量就失效了，而这里会自动跟着变。
	var face_btn := _face_lum("res://assets/ui/btn_normal.png")
	var face_pri := _face_lum("res://assets/ui/btn_primary_normal.png")
	var face_dgr := _face_lum("res://assets/ui/btn_danger_normal.png")
	var r_btn := _contrast(th.get_color("font_color", "Button"), face_btn)
	if r_btn < 4.5:
		_errors.append("按钮字色对比度不足：%.1f:1（面亮度 %.2f，需 ≥4.5:1）" % [r_btn, face_btn])
	else:
		print("[UI] ok 按钮字色对比度 %.1f:1（面亮度 %.2f）" % [r_btn, face_btn])
	var r_pri := _contrast(th.get_color("font_color", "PrimaryButton"), face_pri)
	if r_pri < 4.5:
		_errors.append("主按钮字色对比度不足：%.1f:1（面亮度 %.2f）" % [r_pri, face_pri])
	var r_dgr := _contrast(th.get_color("font_color", "DangerButton"), face_dgr)
	if r_dgr < 3.0:
		_errors.append("危险按钮字色对比度不足：%.1f:1（面亮度 %.2f，需 ≥3:1）" % [r_dgr, face_dgr])
	else:
		print("[UI] ok 危险按钮字色对比度 %.1f:1（面亮度 %.2f）" % [r_dgr, face_dgr])
	# 正文（深色底板上的字）必须是浅色，否则同样看不见
	if _rel_lum(th.get_color("font_color", "Label")) < 0.6:
		_errors.append("正文色偏暗，在深色面板上会看不清")

	# 进度条三色变体：红=生命 / 蓝=经验 / 金=煞意
	var miss_bar := ""
	for v in ["ProgressBar", "XpBar", "WillBar"]:
		if th.get_stylebox("fill", v) == null:
			miss_bar += " " + v
	if miss_bar != "":
		_errors.append("进度条变体缺少填充样式：%s" % miss_bar)
	else:
		print("[UI] ok 进度条三种变体齐全（红/蓝/金）")


## 「这个按钮真的点得到吗」——按 Godot 的拾取规则模拟一次命中。
##
## ⚠️ 这条是补课：之前验按钮都靠 `pressed.emit()`，那是**直接调回调**，
## 完全绕过命中判定。于是"按钮位置在屏幕内、回调也能跑"全绿，
## 但它被一个铺满全屏的容器盖着——玩家点下去什么都不会发生。
## （v1.0.3 选关页就是这么坏掉的：关卡容器是最后加进来的，压在「返回」上面。）
##
## Godot 的 GUI 拾取：从根往下、**子节点逆序**深度优先，
## 第一个 has_point 成立且 mouse_filter != IGNORE 的 Control 拿走点击。
func _hit_test(root: Node, p: Vector2) -> Control:
	if root is Control:
		var c := root as Control
		if not c.is_visible_in_tree():
			return null
	for i in range(root.get_child_count() - 1, -1, -1):
		var r := _hit_test(root.get_child(i), p)
		if r != null:
			return r
	if root is Control:
		var c2 := root as Control
		if c2.mouse_filter != Control.MOUSE_FILTER_IGNORE and c2.get_global_rect().has_point(p):
			return c2
	return null


## 点击这个按钮，真的会落到它身上吗？落不到就把"挡路的是谁"报出来。
func _expect_clickable(root: Node, btn: Button, what: String) -> void:
	var p := btn.get_global_rect().get_center()
	var got := _hit_test(root.get_tree().root, p)
	if got == btn:
		return
	var who := "（什么都没命中）"
	if got != null:
		who = "%s(%s) filter=%d" % [got.name, got.get_class(), int(got.mouse_filter)]
	_errors.append("%s 点不到：命中被 %s 拿走了（按钮中心 %s）" % [what, who, _fmt_rect(btn.get_global_rect())])


func _find_button(root: Node, contains: String) -> Button:
	for c in root.get_children():
		if c is Button and String((c as Button).text).contains(contains):
			return c as Button
		var r := _find_button(c, contains)
		if r != null:
			return r
	return null


## 横向溢出护栏：并排的行（武志三列）总宽不能超过视口。
##
## 已有的 _check_onscreen 只管 Button——Label 并排撑宽一点点不会被发现，
## 而结算页的横向滚动是**禁用**的，超出部分不会变成可滚动，
## 而是直接画到屏幕外（居中排列时两边各溢出一半，玩家看到的是文字被切掉）。
## 只量纵向高度是不够的，这一条专门量横向。
func _check_no_overflow(root: Node) -> void:
	var vw := get_viewport().get_visible_rect().size.x
	for hb in _collect_hbox(root):
		var w := (hb as Control).get_combined_minimum_size().x
		if w > vw:
			_errors.append("并排行内容宽 %.0f 超出视口宽 %.0f（横向滚动已禁用，会被切掉）" % [w, vw])


func _collect_hbox(root: Node) -> Array[Node]:
	var out: Array[Node] = []
	for c in root.get_children():
		if c is HBoxContainer:
			out.append(c)
		out.append_array(_collect_hbox(c))
	return out


## 找第一个 ScrollContainer。滚动是否真的生效只能量内部子节点高度：
## 纵向 EXPAND_FILL 会把内容高度钉死成可视高度，界面上看着一切正常、
## 底下多出来的行永远滚不到——这条专门抓它。
func _find_scroll(root: Node) -> ScrollContainer:
	for c in root.get_children():
		if c is ScrollContainer:
			return c as ScrollContainer
		var r := _find_scroll(c)
		if r != null:
			return r
	return null


func _report() -> void:
	print("")
	print("[UI] ---- 汇总 ----")
	print("[UI] 错误条目：%d" % _errors.size())
	for e in _errors:
		print("[UI] x %s" % e)
	print("[UI] ==== UI 冒烟测试结束 ====")
	get_tree().quit(0 if _errors.is_empty() else 1)
