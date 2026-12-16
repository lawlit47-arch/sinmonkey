## 结算界面：通关 / 失败统计 + 本局构筑回顾 + 结局剧情
##
## 关卡制改版后，这里要额外显示「打到第几波 / 共几波」——
## 波次制的核心反馈就是进度，玩家失败时最想知道的是"差几波"。
extends CanvasLayer

var won: bool = false
var survive_time: float = 0.0
var kills: int = 0
var level: int = 1
var reward: int = 0
var boss_killed: int = 0
var owned: Dictionary = {}
## 关卡制新增字段，由 main.gd 的 _finish() 写入
var level_index: int = 0
var wave_reached: int = 0
var wave_total: int = 0
## 轮回劫的结算摘要，由 main.gd 写入（普通关卡为空）
var endless_summary: Dictionary = {}
## 这一局押过的劫数 id（v1.15，轮回劫结算行用；主线为空不显示）。
var trials: Array = []
## 本局新解锁的修行录条目 id（v0.8）。奖励已由 GameState.unlock_deed 加过币，
## 这里只负责把"换来了什么"摆出来。
var new_deeds: Array[String] = []
## 演武录成绩单（v0.9）：由 main._finish() 传入 RunStats.snapshot()。
## 为空字典时整块跳过——例如直接实例化本场景做 UI 测试时。
var review: Dictionary = {}
## 下一关的索引（v1.1）：通关后"带伤继续"要去的地方。
## 存成成员而不是就地算，是因为键盘（Enter）与按钮走的是两条路，
## 两处各算一遍就会分叉。
var _next_index: int = -1

## 武志（v0.10）：GameState.record_run() 的返回值。
## headless 下该函数返回空字典，整块跳过；首次打某关时 best 就是本局值，
## 六项对比改成只报本局，不再显示"最佳"（否则每一行都是自己的镜像）。
var record: Dictionary = {}
## 今日一签（v1.19）：main._finish() 传进来的当天记账（record_daily 的返回值）。
## 空字典 = 这局没有记账（常规关卡 / 轮回劫 / 跨午夜结算的局）。
var daily: Dictionary = {}
var daily_sign_id: String = ""
## v1.21：本局**是不是签局**——由 main 显式传，不再从 `daily` 字典的形状反推。
##
## 反推在 v1.19 里其实成立（跨午夜那一路返回的是 `counted=false` 的非空字典），
## 但它把两个概念绑在了一起：「今天记没记账」是结果，「这一局是什么模式」是原因。
## 哪天 record_daily 改成"跨午夜返回空字典"（一个很自然的收尾写法），
## 「带伤继续」就会在签局结算页上冒出来——点下去带着签运进下一关、
## 而且 daily_active 还挂着，那一关又不写通关。
## 一个 bool 比一个"形状约定"硬得多。
var is_daily: bool = false


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.075, 0.058, 0.045, 0.94)  # 暖棕：与木质 UI 同调
	root.add_child(dim)

	# 版面从"一整列居中"改成"上滚动 + 下按钮"：
	# v0.9 往结算页加了演武录（5–8 行）之后，1280×720 下三个按钮直接被顶到
	# 屏幕外（实测 y=702、底边 754 > 720），玩家点不到"再来一局"。
	# 内容还会继续变长（新道行一次能来五条），靠压缩行距只能治标——
	# 内容区可滚动、按钮栏钉在底部，才是无论塞多少都稳的写法。
	var wrap := VBoxContainer.new()
	wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(wrap)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	wrap.add_child(scroll)

	var col := VBoxContainer.new()
	# 只填横向：滚动容器里的子节点一旦在纵向也 EXPAND_FILL，
	# 高度会被钉死成可视高度，内容再多也不滚动（Godot 4 的既有行为）。
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 12)
	scroll.add_child(col)

	# 标题：优先取 LevelDB 里逐关写好的 "win_head"。
	# 之前是按索引硬编码（第一关一句、中间一句、最后一关一句），
	# 加到第四关时第三关的"名字要回来了"会直接错位到新的最后一关——
	# 这类"关卡数一变文案就错"的写法统一改成数据驱动。
	var head: String
	if LevelDB.is_endless(level_index):
		# 轮回劫永远不会 won，标题直接按波数给反馈
		head = "倒在第 %d 波" % maxi(wave_reached, 1)
	elif won:
		var d := LevelDB.level(level_index)
		head = String(d.get("win_head", ""))
		if head == "":
			head = "通关！"
	else:
		head = "倒下了……"
	var title := Label.new()
	title.text = head
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", UITheme.FS_TITLE)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35) if won else Color(1.0, 0.45, 0.45))
	col.add_child(title)

	var path_lb := Label.new()
	if LevelDB.is_endless(level_index):
		path_lb.text = "%s　·　打到第 %d 波" % [LevelDB.level_name(level_index), maxi(wave_reached, 1)]
	else:
		path_lb.text = "%s　·　第 %d / %d 波" % [LevelDB.level_name(level_index), wave_reached, wave_total]
	path_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	path_lb.add_theme_font_size_override("font_size", UITheme.FS_SUB)
	path_lb.add_theme_color_override("font_color", Color(0.95, 0.90, 0.72))
	col.add_child(path_lb)

	# 轮回劫的历史纪录在这里给：玩家最需要的反馈是"比上次多撑了几波"
	if not endless_summary.is_empty():
		var best_w := int(endless_summary.get("best_wave", 0))
		var rec := Label.new()
		rec.text = "轮回纪录：第 %d 波　（最好成绩 %s，共挑战 %d 次）" % [
			best_w,
			GameState.format_time(float(endless_summary.get("best_time", 0.0))),
			int(endless_summary.get("runs", 0)),
		]
		rec.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rec.add_theme_font_size_override("font_size", UITheme.FS_NUM)
		rec.add_theme_color_override("font_color", Color(0.86, 0.80, 1.0))
		col.add_child(rec)
		if bool(endless_summary.get("new_best", false)):
			var nb := Label.new()
			nb.text = "★ 新纪录"
			nb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			nb.add_theme_font_size_override("font_size", UITheme.FS_SUB)
			nb.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
			col.add_child(nb)

	# 劫数（v1.15）：这一局押过的账要在这里列出来。结算页是唯一能把
	# "为什么撑到这一波"说全的地方——劫数决定成长路径，成长路径决定波数。
	if LevelDB.is_endless(level_index) and not trials.is_empty():
		var tl := Label.new()
		tl.text = "劫数 · %s" % TrialDB.names_of(trials)
		tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tl.add_theme_font_size_override("font_size", UITheme.FS_BODY)
		tl.add_theme_color_override("font_color", Color(0.95, 0.76, 0.88))
		col.add_child(tl)

	# 今日一签（v1.19）：签局单独交代"这一签求成什么样"。
	# 它不讲通关与否——签局本来就不算通关（见 main._finish 的说明），
	# 讲的是"今天的签，你把它走到了第几波，比今天之前好没好"。
	if bool(daily.get("counted", false)):
		var dl := Label.new()
		var sig := DailyDB.sign_by_id(daily_sign_id)
		var sig_name := String(sig.get("name", "无名"))
		if bool(daily.get("cleared", false)) and bool(daily.get("improved", false)):
			dl.text = "今日签「%s」· 斩下 · 第 %d 波（今日最好）" % [sig_name, int(daily.get("best", 0))]
		elif bool(daily.get("cleared", false)):
			dl.text = "今日签「%s」· 已斩（最好 第 %d 波）" % [sig_name, int(daily.get("best", 0))]
		else:
			dl.text = "今日签「%s」· 止于第 %d 波（今日最好 第 %d 波）" % [
				sig_name, int(daily.get("wave", 0)), int(daily.get("best", 0))]
		dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		dl.add_theme_font_size_override("font_size", UITheme.FS_NUM)
		dl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.55))
		col.add_child(dl)
		if int(daily.get("streak", 0)) > 1:
			var st := Label.new()
			st.text = "连续求签 %d 天" % int(daily.get("streak", 0))
			st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			st.add_theme_font_size_override("font_size", UITheme.FS_BODY)
			st.add_theme_color_override("font_color", Color(0.80, 0.92, 0.88))
			col.add_child(st)
		# v1.21：赢了却"没解锁下一关"，必须在这里说清楚——
		# 签局不算通关是老规则，但结算页只写"斩下"、不写"不计进度"，
		# 玩家看到的就是"我明明赢了，它没认"。
		if won:
			var unch := Label.new()
			unch.text = "签局不进关卡进度 —— 这一关的通关标记没有写下。"
			unch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			unch.add_theme_font_size_override("font_size", UITheme.FS_HINT)
			unch.add_theme_color_override("font_color", Color(0.76, 0.80, 0.90))
			col.add_child(unch)
	elif not daily.is_empty():
		# 跨午夜结算：这一局开局时是昨天，结束时已是今天，两边都不能算。
		# 不写这一行的话，玩家会以为"打了签局但系统没记"——那是更难查的困惑。
		var late := Label.new()
		late.text = "今日签 · 过了午夜，这一局不计入新签"
		late.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		late.add_theme_font_size_override("font_size", UITheme.FS_HINT)
		late.add_theme_color_override("font_color", Color(0.78, 0.80, 0.86))
		col.add_child(late)

	var sub := Label.new()
	sub.text = "存活 %s / 击杀 %d / 等级 Lv.%d / 击破精英 %d" % [
		GameState.format_time(survive_time), kills, level, boss_killed
	]
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", UITheme.FS_NUM)
	sub.add_theme_color_override("font_color", Color(0.82, 0.86, 0.94))
	col.add_child(sub)

	var reward_lb := Label.new()
	# 技能点必须在这里露出来：它是"这一关挣的、下一关才能花"的东西，
	# 不显示的话玩家打完一关根本不知道手里有得买。
	if won:
		if GameState.SKILL_LIB_ENABLED:
			reward_lb.text = "获得香蕉币 +%d（共 %d）　　技能点 %d（回主菜单 · 商城 解锁卡牌）" % [
				reward, GameState.coins, GameState.skill_points]
		else:
			reward_lb.text = "获得香蕉币 +%d（共 %d）" % [reward, GameState.coins]
	else:
		# 失败时香蕉币已按"单命"规则清零，还写"获得 +N（共 0）"会自相矛盾
		reward_lb.text = "挑战失败：技能点 / 已解锁卡牌 / 香蕉 / 香蕉币已全部清零"
		reward_lb.add_theme_color_override("font_color", Color(1.0, 0.62, 0.62))
	reward_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reward_lb.add_theme_font_size_override("font_size", UITheme.FS_NUM)
	reward_lb.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
	col.add_child(reward_lb)

	# 挑战（v1.1）：单命规则的解释层。
	# 只写"全部清零"不给说法，玩家读到的是惩罚；给一句台词，读到的是代价。
	# 轮回劫不参与挑战，整块跳过（与武志同一规则）。
	if not LevelDB.is_endless(level_index):
		var cl: Dictionary = {}
		if not won:
			cl = LoreDB.challenge_line("wipe")
		elif level_index >= LevelDB.level_count() - 1:
			cl = LoreDB.challenge_line("clear")
		if not cl.is_empty():
			var cw := Label.new()
			var cls: Array = cl.get("lines", [])
			var parts: Array[String] = []
			for ln in cls:
				parts.append(String(ln))
			cw.text = "「%s」" % "　".join(parts)
			cw.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cw.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cw.add_theme_font_size_override("font_size", UITheme.FS_BODY)
			cw.add_theme_color_override("font_color", Color(0.92, 0.84, 0.74))
			col.add_child(cw)

		var prog := Label.new()
		prog.text = "挑战进度：本趟走到第 %d 关　·　历史最深 第 %d 关（%d 杀）" % [
			maxi(level_index + 1, 1), GameState.challenge_best_level, GameState.challenge_best_kills
		]
		prog.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		prog.add_theme_font_size_override("font_size", UITheme.FS_BODY)
		prog.add_theme_color_override("font_color", Color(0.86, 0.88, 0.96))
		col.add_child(prog)

	# 演武录（v0.9）：结算页此前只报"活了多久 / 杀了多少"这类结果，
	# 回答不了"哪儿输的"。这里把本局的输出、承伤、构成、连杀摊开，
	# 末尾再给一句判语——它是"下一局该怎么改"的唯一入口。
	if not review.is_empty():
		col.add_child(_mk_spacer(2))
		var rh := Label.new()
		rh.text = "演武录 · 本局复盘"
		rh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rh.add_theme_font_size_override("font_size", UITheme.FS_NUM)
		rh.add_theme_color_override("font_color", Color(0.80, 0.90, 1.0))
		col.add_child(rh)

		var t := maxf(float(review.get("time", 0.0)), 0.001)
		var l1 := Label.new()
		l1.text = "输出 %.0f（每秒 %.0f）　承伤 %.0f（约 %.1f 条命）　受击 %d 次" % [
			float(review.get("dmg", 0.0)), float(review.get("dps", 0.0)),
			float(review.get("taken", 0.0)), float(review.get("lives", 0.0)),
			int(review.get("hits_taken", 0)),
		]
		l1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l1.add_theme_font_size_override("font_size", UITheme.FS_BODY)
		l1.add_theme_color_override("font_color", Color(0.88, 0.90, 0.98))
		col.add_child(l1)

		var l2 := Label.new()
		l2.text = "最长连杀 %d　暴击 %.0f%%　解放阴丹 %d 次　冲刺 %d 次　走位 %.0f 米　峰值同屏 %d　险境 %.0f%%" % [
			int(review.get("best_streak", 0)), float(review.get("crit_rate", 0.0)),
			int(review.get("bursts", 0)), int(review.get("dashes", 0)),
			float(review.get("distance", 0.0)) / 32.0, int(review.get("peak_enemies", 0)),
			float(review.get("danger_ratio", 0.0)) * 100.0,
		]
		l2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l2.custom_minimum_size = Vector2(900, 0)
		l2.add_theme_font_size_override("font_size", UITheme.FS_BODY)
		l2.add_theme_color_override("font_color", Color(0.78, 0.82, 0.94))
		col.add_child(l2)

		var comp := _src_summary()
		if comp != "":
			var l3 := Label.new()
			l3.text = "输出构成：" + comp
			l3.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l3.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l3.custom_minimum_size = Vector2(900, 0)
			l3.add_theme_font_size_override("font_size", UITheme.FS_BODY)
			l3.add_theme_color_override("font_color", Color(1.0, 0.86, 0.52))
			col.add_child(l3)

		var kl := _kill_summary()
		if kl != "":
			var l4 := Label.new()
			l4.text = "击杀榜：" + kl
			l4.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l4.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l4.custom_minimum_size = Vector2(900, 0)
			l4.add_theme_font_size_override("font_size", UITheme.FS_BODY)
			l4.add_theme_color_override("font_color", Color(0.82, 0.94, 0.80))
			col.add_child(l4)

		for flag in RunStats.verdicts(review):
			var vd: Dictionary = LoreDB.review_text(String(flag))
			if vd.is_empty():
				continue
			var vt := Label.new()
			vt.text = "「%s」%s" % [String(vd.get("title", "")), String(vd.get("line", ""))]
			vt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			vt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vt.custom_minimum_size = Vector2(820, 0)
			vt.add_theme_font_size_override("font_size", UITheme.FS_BODY)
			vt.add_theme_color_override("font_color", Color(0.95, 0.78, 0.90) if String(flag) != "clean" else Color(0.75, 1.0, 0.82))
			col.add_child(vt)

	# 武志（v0.10）：演武录说"这局哪儿没做好"，武志说"你比从前怎样"。
	# 后者才是长期驱动——人能接受输，接受不了"白打了一晚上"。
	# 轮回劫**不显示**武志：它本来就有"最远波数 + 排行榜 + 新纪录"那一套，
	# 而武志六项里的"最远波数"与 endless_best_wave 完全重复、且没有"通关时间"可比，
	# 摆上去只是把同一个数字印两遍。
	if not record.is_empty() and not LevelDB.is_endless(level_index):
		col.add_child(_mk_spacer(2))
		var is_first := bool(record.get("first", false))
		var runs_n := int(record.get("runs", 1))
		var rh2 := Label.new()
		rh2.text = "武志 · %s　%s" % [
			LevelDB.level_name(level_index),
			("首次" if is_first else "第 %d 次挑战" % runs_n),
		]
		rh2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rh2.add_theme_font_size_override("font_size", UITheme.FS_NUM)
		rh2.add_theme_color_override("font_color", Color(1.0, 0.88, 0.62))
		col.add_child(rh2)

		var cur: Dictionary = record.get("cur", {})
		var best: Dictionary = record.get("best", {})
		var broken: Array = record.get("broken", [])
		# 六项排成两行 × 三项：每项一个独立 Label 才能单独给破纪录的那项上金色，
		# 拼成一整行字符串的话整行只能有一个颜色，★ 就白标了。
		var metrics: Array = GameState.RECORD_METRICS
		for start in range(0, metrics.size(), 3):
			var hb := HBoxContainer.new()
			hb.alignment = BoxContainer.ALIGNMENT_CENTER
			hb.add_theme_constant_override("separation", 26)
			col.add_child(hb)
			for i in range(start, mini(start + 3, metrics.size())):
				var m: Dictionary = metrics[i]
				var mk := String(m["key"])
				var cv := float(cur.get(mk, 0.0))
				var bv := float(best.get(mk, GameState.NO_RECORD))
				var is_new := broken.has(mk)
				var txt := "%s %s" % [String(m["name"]), GameState.format_record(mk, cv)]
				if not is_first:
					txt += "　最佳 %s" % GameState.format_record(mk, bv)
				if is_new:
					txt += " ★"
				var cell := Label.new()
				cell.text = txt
				cell.add_theme_font_size_override("font_size", UITheme.FS_BODY)
				cell.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45) if is_new else Color(0.76, 0.82, 0.94))
				hb.add_child(cell)

		# 首次通关时下面那句关卡台词已经说了"第一次"，这里再讲一遍就是废话
		if is_first and not bool(record.get("first_clear", false)):
			var fst := Label.new()
			fst.text = "第一次走这条路——纪录从这一局开始。"
			fst.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			fst.add_theme_font_size_override("font_size", UITheme.FS_BODY)
			fst.add_theme_color_override("font_color", Color(0.80, 0.86, 1.0))
			col.add_child(fst)
		else:
			var rl := LoreDB.record_line(broken.size())
			if broken.size() > 0:
				var br := Label.new()
				br.text = "★ 刷新 %d 项个人最佳" % broken.size()
				br.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				br.add_theme_font_size_override("font_size", UITheme.FS_BODY)
				br.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
				col.add_child(br)
				Sfx.play_deed()
			if rl != "":
				var rl2 := Label.new()
				rl2.text = "「%s」" % rl
				rl2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				rl2.add_theme_font_size_override("font_size", UITheme.FS_BODY)
				rl2.add_theme_color_override("font_color", Color(0.95, 0.90, 0.72))
				col.add_child(rl2)
			# 一项没破时给一句宽慰：一片没有 ★ 的数字容易被读成"我退步了"。
			# 第三局起才说——前两局数据太少，"不如从前"没有说服力。
			if broken.is_empty() and runs_n >= 3:
				var rg := Label.new()
				rg.text = "「%s」" % LoreDB.regress_line()
				rg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				rg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				rg.custom_minimum_size = Vector2(820, 0)
				rg.add_theme_font_size_override("font_size", UITheme.FS_BODY)
				rg.add_theme_color_override("font_color", Color(0.82, 0.86, 0.98))
				col.add_child(rg)

		# 首次通关该关的一句剧情
		if bool(record.get("first_clear", false)):
			var fc := Label.new()
			fc.text = "「%s」" % LoreDB.first_clear_line(level_index)
			fc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			fc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			fc.custom_minimum_size = Vector2(780, 0)
			fc.add_theme_font_size_override("font_size", UITheme.FS_BODY)
			fc.add_theme_color_override("font_color", Color(1.0, 0.92, 0.66))
			col.add_child(fc)
		if bool(record.get("new_best_time", false)):
			var bt := Label.new()
			bt.text = "最快通关 %s" % GameState.format_time(float(record.get("best_time", 0.0)))
			bt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			bt.add_theme_font_size_override("font_size", UITheme.FS_BODY)
			bt.add_theme_color_override("font_color", Color(0.72, 0.96, 1.0))
			col.add_child(bt)

	# 首次通关时提示解锁了什么，否则玩家不知道下一关开了；
	# 已是最后一关则改为"全部通关"的收尾提示——不给提示会让人以为还差一关。
	# v1.21：签局不算通关，也就没有"解锁"——再写这行就是在撒谎
	# （上面那行小字刚说过"通关标记没有写下"，这里转头就"已解锁"）。
	if won and not LevelDB.is_endless(level_index) and not is_daily:
		var next := level_index + 1
		if next < LevelDB.level_count():
			var un := Label.new()
			un.text = "已解锁：%s" % LevelDB.level_name(next)
			un.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			un.add_theme_font_size_override("font_size", UITheme.FS_NUM)
			un.add_theme_color_override("font_color", Color(0.55, 0.95, 0.70))
			col.add_child(un)
		else:
			var un := Label.new()
			un.text = "全部关卡通关——故事讲完了，剩下的交给香蕉币"
			un.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			un.add_theme_font_size_override("font_size", UITheme.FS_NUM)
			un.add_theme_color_override("font_color", Color(1.0, 0.92, 0.60))
			col.add_child(un)

	# 修行录（v0.8）：本局换来了哪几条道行。
	# 放在结局字幕之前——它是"这一局到底赚到什么"的最后一块，
	# 而结局文字是收尾，不该被夹在中间。
	if not new_deeds.is_empty():
		var dt := Label.new()
		dt.text = "修行录 · 新得 %d 条道行" % new_deeds.size()
		dt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		dt.add_theme_font_size_override("font_size", UITheme.FS_NUM)
		dt.add_theme_color_override("font_color", Color(0.86, 0.96, 1.0))
		col.add_child(dt)
		for did in new_deeds:
			var d := DeedDB.get_deed(did)
			if d.is_empty():
				continue
			var line := Label.new()
			line.text = "· %s　（%s　+%d 币）" % [
				String(d.get("name", did)),
				DeedDB.cat_name(String(d.get("cat", ""))),
				int(d.get("reward", 0)),
			]
			line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			line.add_theme_font_size_override("font_size", UITheme.FS_BODY)
			line.add_theme_color_override("font_color", DeedDB.cat_color(String(d.get("cat", ""))))
			col.add_child(line)
		# 顺带给出总进度：让玩家知道自己离"全都走过"还有多远，
		# 而不只是"这局拿到了 2 条"。
		var prog := Label.new()
		prog.text = "修行录 %d / %d" % [GameState.deed_count(), DeedDB.count()]
		prog.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		prog.add_theme_font_size_override("font_size", UITheme.FS_HINT)
		prog.add_theme_color_override("font_color", Color(0.72, 0.80, 0.95))
		col.add_child(prog)
		Sfx.play_deed()
	# 这局一条都没拿到时，给两条够得着的目标。
	# "再来一局"需要一个具体理由，而不只是"再试一次"。
	if new_deeds.is_empty():
		var todo := DeedDB.next_suggestions(2)
		if not todo.is_empty():
			var th := Label.new()
			th.text = "下一局可以试试"
			th.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			th.add_theme_font_size_override("font_size", UITheme.FS_BODY)
			th.add_theme_color_override("font_color", Color(0.72, 0.80, 0.95))
			col.add_child(th)
			for t in todo:
				var line := Label.new()
				var desc := String((t as Dictionary).get("desc", ""))
				line.text = "· %s —— %s" % [
					String((t as Dictionary).get("name", "")),
					desc.split("\n")[0] if desc != "" else "",
				]
				line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				line.add_theme_font_size_override("font_size", UITheme.FS_HINT)
				line.add_theme_color_override("font_color", DeedDB.cat_color(String((t as Dictionary).get("cat", ""))))
				col.add_child(line)
			var prog2 := Label.new()
			prog2.text = "修行录 %d / %d" % [GameState.deed_count(), DeedDB.count()]
			prog2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			prog2.add_theme_font_size_override("font_size", UITheme.FS_HINT)
			prog2.add_theme_color_override("font_color", Color(0.72, 0.80, 0.95))
			col.add_child(prog2)

	col.add_child(_mk_spacer(4))

	# 结局剧情：胜利与失败各有文本。用 LoreDB 而不是写死在这里，
	# 改剧情时只需动那一个文件。
	var ending: Dictionary = (
		LoreDB.endless_ending() if LevelDB.is_endless(level_index) else LoreDB.ending(level_index, won)
	)
	if not ending.is_empty():
		var end_title := Label.new()
		end_title.text = String(ending.get("title", ""))
		end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		end_title.add_theme_font_size_override("font_size", UITheme.FS_SUB)
		end_title.add_theme_color_override("font_color", ending.get("color", Color(0.9, 0.9, 0.95)))
		col.add_child(end_title)

		var end_body := Label.new()
		end_body.text = "\n".join(PackedStringArray(ending.get("lines", [])))
		end_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		end_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		end_body.custom_minimum_size = Vector2(760, 0)
		end_body.add_theme_font_size_override("font_size", UITheme.FS_BODY)
		end_body.add_theme_color_override("font_color", Color(0.85, 0.88, 0.95))
		col.add_child(end_body)

	var build_lb := Label.new()
	build_lb.text = _build_summary()
	build_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	build_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	build_lb.custom_minimum_size = Vector2(860, 0)
	build_lb.add_theme_font_size_override("font_size", UITheme.FS_HINT)
	build_lb.add_theme_color_override("font_color", Color(0.75, 0.80, 0.92))
	col.add_child(build_lb)

	col.add_child(_mk_spacer(6))

	# 按钮栏挂在 wrap 而不是 col 上：它不跟着内容滚走，永远留在屏幕底
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	wrap.add_child(row)

	# 挑战（v1.1）：通关之后最想做的事是"带着这点血继续走"，
	# 而不是重打这一关。没有这个按钮，单命连闯在流程上是断的——
	# 玩家得先退回主菜单再进选关页，途中还会被商城截住。
	_next_index = level_index + 1
	# 今日一签（v1.19）：签局不给「带伤继续」。
	# 签文定的是**这一关**的路，带着它去下一关等于用今天的运气偷下一关的通关；
	# 而且 daily_active 还挂着，下一关会再被施加一次签运——同一支签吃两遍。
	# v1.21：判据改成 is_daily（main 显式传），不再看 daily 字典空不空——
	# 那是在用一个"记账结果"的形状反推"这一局是什么模式"（见 is_daily 的注释）。
	var can_continue := _can_continue()
	if can_continue:
		var cont := Button.new()
		cont.text = "带伤继续 · %s  [Enter]" % LevelDB.level_name(_next_index)
		cont.custom_minimum_size = Vector2(250, 52)
		cont.pressed.connect(_on_continue)
		row.add_child(cont)

	var again := Button.new()
	again.text = "再来一局  [%s]" % ("R" if can_continue else "Enter")
	again.custom_minimum_size = Vector2(220, 52)
	again.pressed.connect(_on_again)
	row.add_child(again)

	var pick := Button.new()
	pick.text = "换一关  [Space]"
	pick.custom_minimum_size = Vector2(200, 52)
	pick.pressed.connect(_on_pick)
	row.add_child(pick)

	var home := Button.new()
	home.text = "返回主菜单  [Esc]"
	home.custom_minimum_size = Vector2(220, 52)
	home.pressed.connect(_on_home)
	row.add_child(home)


func _mk_spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


## 输出构成（前三名）。key 是武器 id，两个特殊值：
## "dot" = 撕裂/决断这类持续伤害（不是某件兵器打出来的），
## "other" = 荆棘反伤与连锁爆炸——玩家没出手也在掉血的那部分。
func _src_summary() -> String:
	var srcs: Array = review.get("srcs", [])
	if srcs.is_empty():
		return ""
	var parts: Array[String] = []
	for i in range(mini(srcs.size(), 3)):
		var row: Array = srcs[i]
		var sid := String(row[0])
		var name := "持续伤害" if sid == "dot" else ("反伤·连锁" if sid == "other" else UpgradeDB.weapon_name(sid))
		parts.append("%s %.0f%%" % [name, float(row[1]) * 100.0])
	return "、".join(parts)


func _kill_summary() -> String:
	var rows: Array = review.get("top_kills", [])
	if rows.is_empty():
		return ""
	var parts: Array[String] = []
	for i in range(mini(rows.size(), 3)):
		var row: Array = rows[i]
		parts.append("%s %d" % [LoreDB.enemy_name(String(row[0])), int(row[1])])
	return "、".join(parts)


func _build_summary() -> String:
	if owned.is_empty():
		return "本局未能成型"
	var parts: Array[String] = []
	for key in owned:
		var id := String(key)
		var n := int(owned[key])
		if id.begins_with("w_"):
			var wid := id.substr(2)
			var suffix := ""
			if int(owned.get("e_" + wid, 0)) > 0:
				suffix = "（通灵·%s）" % UpgradeDB.evolve_name(wid)
			parts.append("%s Lv.%d%s" % [UpgradeDB.weapon_name(wid), n, suffix])
		elif id.begins_with("e_"):
			parts.append("通灵·%s" % UpgradeDB.evolve_name(id.substr(2)))
		else:
			var up := UpgradeDB.get_upgrade(id)
			if not up.is_empty():
				parts.append("%s x%d" % [String(up.get("name", id)), n])
	return "本局构筑：" + "、".join(parts)


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			if k.keycode == KEY_ENTER:
				# 通关后 Enter 给"继续下一关"：这一刻玩家想的是往前走，
				# 不是重打。没有下一关时（失败 / 终章）才退回"再来一局"。
				if _can_continue():
					_on_continue()
				else:
					_on_again()
			elif k.keycode == KEY_R:
				_on_again()
			elif k.keycode == KEY_SPACE:
				_on_pick()
			elif k.keycode == KEY_ESCAPE:
				_on_home()


func _go(path: String) -> void:
	var tree := get_tree()
	if tree == null:
		return
	tree.paused = false
	tree.change_scene_to_file(path)


func _on_again() -> void:
	Sfx.play_ui()
	_go("res://main.tscn")


## 带着这一关剩下的血进下一关。
##
## 血量不用在这里传：main._finish() 已经把它写进 GameState.challenge_hp，
## 下一关的 _apply_carried_hp() 会自己读。这里只负责选关与换场景。
func _on_continue() -> void:
	if not _can_continue():
		return
	Sfx.play_ui()
	LevelDB.selected_level = _next_index
	_go("res://main.tscn")


## 「带伤继续」能不能走。按钮（_build）与键盘（Enter）共用这一处判据——
## 两处各算一遍就会分叉，而这里分叉的后果是"回车能进、按钮是灰的"那种鬼故事。
func _can_continue() -> bool:
	if is_daily:
		return false
	return (won and not LevelDB.is_endless(level_index)
		and (level_index + 1) < LevelDB.level_count())


func _on_pick() -> void:
	Sfx.play_ui()
	_go("res://level_select.tscn")


func _on_home() -> void:
	Sfx.play_ui()
	_go("res://start_screen.tscn")
