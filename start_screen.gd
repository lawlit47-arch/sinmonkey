## 主菜单
##
## 布局（2026-10-17 按反馈重做，2026-10-18 增补技能库）：
##   中央  只有：游戏名 + 「开始游戏」+「商城」——首屏不做任何说明
##   左上  香蕉币
##   右上  「介绍」「技能库」「设置」三个入口，把说明类内容全部挪出首屏
##
## 旧版本把核心机制、操作说明、最佳记录全堆在首屏，一进游戏是一整屏字；
## 这些内容依然要能看到，但必须是玩家主动点开才出现。
extends Node2D

## 首屏右下角的构建标记。每次发版改这里 —— 玩家/自己看到这行才知道跑的是哪一版。
const BUILD_TAG := "v1.25.0 · 扫尘(话语归正)"

var _main_col: VBoxContainer = null
var _shop_col: VBoxContainer = null
## 主页的「商城」按钮：文案里带可花点数，让玩家一眼知道"该去花钱了"
var _shop_btn: Button = null
## 商城列表容器：用引用而不是节点路径（结构一变路径就失效，且不报错）
var _shop_rows: VBoxContainer = null
## 设置页的音频自检标签（成员引用，见 _build_settings_panel）
var _audio_diag: Label = null
## 首屏的"试听战斗音乐"按钮与状态行（排查用，见 _build_main）
var _music_btn: Button = null
var _music_lb: Label = null
var _intro_col: VBoxContainer = null
## 介绍 / 战绩正文挂在 ScrollContainer 里，不是页面的直接子节点。
## 之前用 _intro_col.get_node_or_null("IntroBody") 只查一层 → 永远 null →
## 刷新函数静默 return，整页只剩标题和返回按钮（不报任何错）。
## 与商城 ShopRows 同一条教训：跨层节点一律用成员引用。
var _intro_body: Label = null
var _record_body: Label = null
var _set_col: VBoxContainer = null
var _skill_col: VBoxContainer = null
var _codex_col: VBoxContainer = null
var _record_col: VBoxContainer = null
var _coin_label: Label = null
var _setting_buttons: Dictionary = {}
## 「重看新手引导」按钮：按下后改文案并禁用，给一个"确实生效了"的回执
var _tutorial_btn: Button = null
## 右上角导航按钮：page 名 → Button。打开对应页面时高亮，避免"点了没反应"的错觉
var _nav_buttons: Dictionary = {}
## 图鉴
var _codex_entries: Array[Dictionary] = []
var _codex_list_box: VBoxContainer = null
var _codex_detail_box: VBoxContainer = null
var _codex_buttons: Dictionary = {}
var _codex_selected: int = -1

## 图鉴图标：61 张统一 64×64 的家族图标，由根目录 _codex_icons.py 生成。
## 路径只按 kind/id 推导 —— 以后加新妖物或新兵器，补一张同名图即可，
## 不用改这里的 UI 代码；缺图由 ui_test 的覆盖率断言兜住。
const CODEX_ICON_DIR := "res://assets/codex/"
## 地域的 id 是中文地名，落文件名时换成索引，避免中文资源路径。
const CODEX_REALM_ICON: Dictionary = {
	"龙脊村": 0, "阴风山脉": 1, "天阙城": 2, "黑煞源头": 3,
}
static var _codex_icon_cache: Dictionary = {}
## 技能库
var _skill_entries: Array[Dictionary] = []
var _skill_list_box: VBoxContainer = null
var _skill_detail_box: VBoxContainer = null
var _skill_buttons: Dictionary = {}
var _skill_selected: int = -1
## 修行录（v0.8）
var _deed_col: VBoxContainer = null
var _deed_entries: Array[Dictionary] = []
var _deed_list_box: VBoxContainer = null
var _deed_detail_box: VBoxContainer = null
var _deed_buttons: Dictionary = {}
var _deed_selected: int = -1

## 今日一签（v1.19）。四块独立 Label 而不是一大段文本：
## 签号要按等级上色、签诗要居中、战绩要换色，一整段就做不到这些。
var _daily_col: VBoxContainer = null
var _daily_head: Label = null
var _daily_poem: Label = null
var _daily_luck: Label = null
var _daily_today: Label = null
var _daily_go: Button = null
## 首屏主列上的「今日一签」入口按钮。它的文字随当天状态变（待求 / 再求 / 已斩），
## 由 _refresh_meta_labels() 统一刷新——首屏只有那一个地方会重复调用刷新。
var _daily_btn: Button = null

## 当前打开的子页面："" / "shop" / "intro" / "skills" / "codex" / "records" / "deeds" / "daily" / "settings"
var _page: String = ""


func _ready() -> void:
	var ui := CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	_build(ui)
	_refresh_meta_labels()


func _build(ui: CanvasLayer) -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(root)

	# ---- 背景（v1.8 换新）----
	# 程序化「深绿林间」主视觉：渐变底 + 双层树冠剪影 + 天光光柱 + 树干 +
	# 地面雾 + 萤火/落叶动画 + 四角压暗。零外部素材、固定种子（见 ui/title_backdrop.gd）。
	# 必须第一个 add，压在所有 UI 之下。
	var backdrop := Node2D.new()
	backdrop.name = "TitleBackdrop"
	backdrop.set_script(load("res://ui/title_backdrop.gd"))
	root.add_child(backdrop)

	# ---- 左上：香蕉币 ----
	var coin_box := VBoxContainer.new()
	coin_box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	coin_box.position = Vector2(20, 16)
	coin_box.add_theme_constant_override("separation", 2)
	root.add_child(coin_box)
	_coin_label = _mk_label("", UITheme.FS_NUM)
	_coin_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
	coin_box.add_child(_coin_label)

	# ---- 右上：介绍 / 技能库 / 设置 ----
	var top_right := HBoxContainer.new()
	top_right.add_theme_constant_override("separation", 12)
	root.add_child(top_right)

	var intro_btn := Button.new()
	intro_btn.text = "介绍"
	intro_btn.custom_minimum_size = Vector2(110, 44)
	intro_btn.pressed.connect(_on_open_intro)
	top_right.add_child(intro_btn)
	_nav_buttons["intro"] = intro_btn

	var skill_btn := Button.new()
	skill_btn.text = "技能库"
	skill_btn.custom_minimum_size = Vector2(110, 44)
	skill_btn.pressed.connect(_on_open_skills)
	top_right.add_child(skill_btn)
	_nav_buttons["skills"] = skill_btn

	var codex_btn := Button.new()
	codex_btn.text = "图鉴"
	codex_btn.custom_minimum_size = Vector2(110, 44)
	codex_btn.pressed.connect(_on_open_codex)
	top_right.add_child(codex_btn)
	_nav_buttons["codex"] = codex_btn

	var deed_btn := Button.new()
	deed_btn.text = "修行录"
	deed_btn.custom_minimum_size = Vector2(110, 44)
	deed_btn.pressed.connect(_on_open_deeds)
	top_right.add_child(deed_btn)
	_nav_buttons["deeds"] = deed_btn

	var rec_btn := Button.new()
	rec_btn.text = "战绩"
	rec_btn.custom_minimum_size = Vector2(110, 44)
	rec_btn.pressed.connect(_on_open_records)
	top_right.add_child(rec_btn)
	_nav_buttons["records"] = rec_btn

	var set_btn := Button.new()
	set_btn.text = "设置"
	set_btn.custom_minimum_size = Vector2(110, 44)
	set_btn.pressed.connect(_on_open_settings)
	top_right.add_child(set_btn)
	_nav_buttons["settings"] = set_btn

	# 定位必须等三条按钮都加完：此刻才拿得到真实最小尺寸。
	# ⚠️ 踩坑记录：这里曾写 top_right.position = Vector2(-20, 16)。
	# 锚点落在父节点右边缘时，position 是「相对锚点的偏移」：
	# -20 被解释成"左边缘落在距右边缘 20px 处"，而不是"右边缘内缩 20px"，
	# 于是整条按钮被推出屏幕（实测 x=1260~1614，1280 宽视口里只剩 20px 渣，技能库/设置完全看不见）。
	top_right.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 20)

	# ---- 中央：标题 + 两个按钮（仅此而已） ----
	_main_col = VBoxContainer.new()
	_main_col.set_anchors_preset(Control.PRESET_FULL_RECT)
	_main_col.alignment = BoxContainer.ALIGNMENT_CENTER
	_main_col.add_theme_constant_override("separation", 18)
	# ⚠️ 必须 IGNORE：整列铺满全屏，默认 PASS 会把落在它范围内的点击"上传"给父节点
	# （root 是 STOP，直接吃掉），导致盖在它下面的右上角导航按钮永远点不到。
	# IGNORE 只让容器自身不参与命中判定，它内部的按钮照常可点。
	_main_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_main_col)

	# 标题（v1.7 换新）：主标题用黄绿色英文招牌字（模拟新设计里的手绘艺术字），
	# 下面一行保留中文游戏名。正式标题美术字/标题图到位后替换这两个 Label 即可。
	var title := _mk_label("SINMONKEY", 66)  # 品牌主标：唯一不入 5 档阶梯的例外（见 ui_theme.gd）
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_color", Color(0.66, 0.95, 0.22))
	title.add_theme_color_override("font_shadow_color", Color(0.04, 0.14, 0.04, 0.9))
	title.add_theme_constant_override("shadow_offset_y", 4)
	title.add_theme_constant_override("shadow_offset_x", 2)
	_main_col.add_child(title)

	var subtitle := _mk_label("悟 悟 兄 弟", UITheme.FS_SUB)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", Color(0.94, 0.97, 0.86))
	_main_col.add_child(subtitle)

	# 全通关徽章：四关全部通关后才出现。
	# 不加这一条的话，玩家打完终章回到主菜单会发现"屏幕上什么都没变"，
	# 很容易怀疑自己是不是漏了内容。它不是成就系统，只是一句"你看完了"。
	var badge := _mk_label("全部四关通关 · 话说完了", UITheme.FS_NUM)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.add_theme_color_override("font_color", Color(1.0, 0.90, 0.58))
	badge.name = "AllClearBadge"
	badge.visible = _all_cleared()
	_main_col.add_child(badge)

	# 修行录录满（v0.8）：全部道行拿到。
	# 与「全部通关」分两行显示——通关是"故事看完了"，修行录是"路都走过了"，
	# 后者更难，也更像"这游戏我玩透了"。
	# v1.16：条数改成从 DeedDB.count() 取。原来写死"三十条"，而表已经 37 条了——
	# 徽章是终局奖励，写死的数字会比内容落后好几年，改成动态就再也不会过期。
	var deed_badge := _mk_label("功德圆满 · 修行录 %d 条俱足" % DeedDB.count(), UITheme.FS_NUM)
	deed_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	deed_badge.add_theme_color_override("font_color", Color(0.86, 0.96, 1.0))
	deed_badge.name = "DeedFullBadge"
	deed_badge.visible = GameState.deed_count() >= DeedDB.count()
	_main_col.add_child(deed_badge)

	var btn_col := VBoxContainer.new()
	btn_col.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_col.add_theme_constant_override("separation", 14)
	_main_col.add_child(btn_col)

	var start := Button.new()
	start.theme_type_variation = "PrimaryButton"
	start.text = "进入  [Enter]"
	start.custom_minimum_size = Vector2(300, 64)
	# 新设计里「进入」是紧凑圆角按钮，不是整行宽；收缩并居中
	start.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	start.pressed.connect(_on_start)
	btn_col.add_child(start)

	# 今日一签（v1.19）：放在「进入」正下方。
	# 它是**每日一次**的入口，地位与「进入」同级但更轻——不给 PrimaryButton 皮肤，
	# 否则第一次进游戏的人会以为那才是主按钮。
	var daily := Button.new()
	daily.name = "DailySign"
	daily.custom_minimum_size = Vector2(280, 52)
	daily.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	daily.pressed.connect(_on_open_daily)
	btn_col.add_child(daily)
	_daily_btn = daily

	var shop := Button.new()
	shop.custom_minimum_size = Vector2(280, 56)
	shop.pressed.connect(_on_open_shop)
	btn_col.add_child(shop)
	_shop_btn = shop
	# 技能库关停期间不显示商城入口（v1.4）。按钮和整页都还留着，
	# 重新启用只要把 GameState.SKILL_LIB_ENABLED 改回 true。
	shop.visible = GameState.SKILL_LIB_ENABLED
	_refresh_shop_button()

	# 试听战斗音乐（v1.5.3）
	#
	# 用户反馈"进关卡听不见"，但没法开 F12 看控制台，也找不到设置页里的自检。
	# 那就把入口放到首屏：一个按钮 + 一行状态，点了就知道是哪一环。
	# 这按钮是排查工具，稳定之后可以删掉（或改成"音乐开关"）。
	var mrow := HBoxContainer.new()
	mrow.alignment = BoxContainer.ALIGNMENT_CENTER
	mrow.add_theme_constant_override("separation", 14)
	btn_col.add_child(mrow)

	var try_music := Button.new()
	try_music.name = "TryMusic"
	try_music.custom_minimum_size = Vector2(240, 48)
	try_music.pressed.connect(_on_try_music)
	mrow.add_child(try_music)
	_music_btn = try_music

	var mstate := _mk_label("", UITheme.FS_HINT)
	mstate.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mstate.add_theme_color_override("font_color", Color(0.78, 0.80, 0.86))
	mrow.add_child(mstate)
	_music_lb = mstate
	_refresh_music_row()

	# 构建标记：排查"是不是又在跑旧包"时唯一能肉眼看的东西。
	# 上一轮清怪"没生效"其实是浏览器拿了旧 pck，光看画面分不出新旧。
	# 右下角、低对比、不参与布局，也不会被"按钮是否在视口内"的检查算进去。
	var ver := Label.new()
	ver.name = "BuildTag"
	# 版本号后面直接带上音频驱动与输出设备（v1.5.2）。
	# 排查"没声音"时这条最关键：驱动是 Dummy 就说明音频设备根本没起来，
	# 那时候改游戏代码一点用都没有。放在这里是因为用户找不到设置页里的自检。
	ver.text = "%s　·　音频 %s / %s" % [
		BUILD_TAG, AudioServer.get_driver_name(), AudioServer.get_output_device()]
	ver.add_theme_font_size_override("font_size", UITheme.FS_HINT)
	ver.add_theme_color_override("font_color", Color(1, 1, 1, 0.26))
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ver.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.offset_left = -260
	ver.offset_top = -28
	ver.offset_right = -12
	ver.offset_bottom = -8
	root.add_child(ver)

	_build_shop_panel(root)
	_build_intro_panel(root)
	_build_skill_panel(root)
	_build_codex_panel(root)
	_build_records_panel(root)
	_build_deed_panel(root)
	_build_daily_panel(root)
	_build_settings_panel(root)


## 是否四关全部通关。直接读 flags 而不调 LevelDB.is_unlocked(level_count)，
## 因为最后那一关没有"下一关"可以代表它已被打通。
func _all_cleared() -> bool:
	for i in range(LevelDB.level_count()):
		var lv := LevelDB.level(i)
		if not bool(GameState.get_flag("cleared_" + String(lv.get("id", "")))):
			return false
	return LevelDB.level_count() > 0


func _mk_label(text: String, size: int) -> Label:
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", size)
	lb.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	lb.add_theme_constant_override("shadow_offset_y", 2)
	return lb


func _mk_spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


# ================= 子页面 =================

func _build_shop_panel(root: Control) -> void:
	_shop_col = _mk_page(root)
	var t := _mk_label("商城 · 技能点解锁卡牌", UITheme.FS_TITLE)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", Color(1.0, 0.8, 0.5))
	_shop_col.add_child(t)

	var sc := _mk_label("", UITheme.FS_BODY)
	sc.name = "ShopCoin"
	sc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sc.add_theme_color_override("font_color", Color(1.0, 0.9, 0.5))
	_shop_col.add_child(sc)

	# 面板底板（v1.2）：以前是一行行字直接浮在黑底上，看着像调试界面。
	# PanelContainer 会自动套用主题里的木质九宫格底板，商城才有"一个界面"的样子。
	var panel := PanelContainer.new()
	panel.name = "ShopPanel"
	panel.custom_minimum_size = Vector2(920, 430)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_shop_col.add_child(panel)

	# 内容会随"解锁进度"变长（最多三十来行），必须上滚动 + 按钮钉底，
	# 否则后面的行会把「返回」挤出屏幕（历史上已经踩过一次）。
	var scroll := ScrollContainer.new()
	scroll.name = "ShopScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)

	var rows := VBoxContainer.new()
	rows.name = "ShopRows"
	rows.add_theme_constant_override("separation", 8)
	# ⚠️ 只设横向填充，纵向绝不能 EXPAND_FILL：
	# 在 ScrollContainer 里纵向填充会把高度钉死成可视高度，内容再多也不滚动。
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	_shop_rows = rows

	var bottom := HBoxContainer.new()
	bottom.name = "ShopBottom"
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_theme_constant_override("separation", 16)
	_shop_col.add_child(bottom)

	var banana := Button.new()
	banana.name = "BuyBanana"
	banana.text = "买香蕉（%d 香蕉币）" % GameState.BANANA_COST
	banana.custom_minimum_size = Vector2(220, 44)
	banana.pressed.connect(_on_buy_banana)
	bottom.add_child(banana)

	var reset := Button.new()
	reset.text = "清空全部存档"
	reset.custom_minimum_size = Vector2(180, 44)
	reset.pressed.connect(_on_reset)
	bottom.add_child(reset)

	bottom.add_child(_mk_back_button())


## 介绍页：把原来堆在首屏的三块说明（背景故事 / 操作 / 核心机制）搬到这里
func _build_intro_panel(root: Control) -> void:
	_intro_col = _mk_page(root)
	var t := _mk_label("介绍", UITheme.FS_TITLE)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
	_intro_col.add_child(t)

	var body := _mk_label("", UITheme.FS_BODY)
	body.name = "IntroBody"
	_intro_body = body
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.custom_minimum_size = Vector2(820, 0)
	body.add_theme_color_override("font_color", Color(0.88, 0.91, 0.96))
	# 正文很长（背景 + 操作 + 核心机制 + 敌人预警 + 技能库指引），直接铺下来整页约 1388px，
	# 而视口只有 720 ——「返回」按钮会被挤到屏幕外点不到（实测 y=1342）。
	# 套一层 ScrollContainer 限高，保证标题与返回按钮永远留在屏幕内。
	var body_scroll := ScrollContainer.new()
	body_scroll.custom_minimum_size = Vector2(860, 440)
	body_scroll.add_child(body)
	_intro_col.add_child(body_scroll)
	_intro_col.add_child(_mk_back_button())


## 技能库：左列表 + 右详情。
## 数据全部来自 UpgradeDB（武器元数据 + 被动卡池 + 套装阈值），
## 新增卡牌只要改 upgrade_db.gd，这里自动跟上，不需要维护第二份文案。
func _build_skill_panel(root: Control) -> void:
	_skill_col = _mk_page(root)
	var t := _mk_label("技能库", UITheme.FS_TITLE)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42))
	_skill_col.add_child(t)

	var hint := _mk_label("游戏中全部可选的武器与被动 · 点击左侧条目查看详情", UITheme.FS_HINT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_color", Color(0.65, 0.70, 0.82))
	_skill_col.add_child(hint)
	_skill_col.add_child(_mk_spacer(8))

	var split := HBoxContainer.new()
	split.alignment = BoxContainer.ALIGNMENT_CENTER
	split.add_theme_constant_override("separation", 20)
	_skill_col.add_child(split)

	# 左：条目列表（可滚动）
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(370, 440)
	split.add_child(scroll)
	_skill_list_box = VBoxContainer.new()
	_skill_list_box.add_theme_constant_override("separation", 4)
	_skill_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_skill_list_box)

	# 右：详情（同样可滚动，防小屏溢出）
	var detail_scroll := ScrollContainer.new()
	detail_scroll.custom_minimum_size = Vector2(500, 440)
	split.add_child(detail_scroll)
	_skill_detail_box = VBoxContainer.new()
	_skill_detail_box.add_theme_constant_override("separation", 6)
	_skill_detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.add_child(_skill_detail_box)

	_skill_col.add_child(_mk_spacer(10))
	_skill_col.add_child(_mk_back_button())


func _build_settings_panel(root: Control) -> void:
	_set_col = _mk_page(root)
	var t := _mk_label("设置", UITheme.FS_TITLE)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
	_set_col.add_child(t)

	var hint := _mk_label("局内设置，立即生效并自动保存", UITheme.FS_HINT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_color", Color(0.65, 0.70, 0.82))
	_set_col.add_child(hint)

	# 设置项越加越多（音效/音乐/震动/飘字 + 自检 + 三个按钮），
	# 全部平铺会把「返回」顶到 720 视口外（实测底边 748）。
	# 按项目惯例：内容滚动 + 按钮钉底。
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(900, 430)
	scroll.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_set_col.add_child(scroll)

	var body_col := VBoxContainer.new()
	body_col.add_theme_constant_override("separation", 10)
	# ⚠️ 纵向不能 EXPAND_FILL，否则高度被钉死成可视高度，内容再多也不滚
	body_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body_col)

	for d in GameState.SETTING_DEFS:
		var key := String(d["key"])
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 16)
		body_col.add_child(row)

		var info := _mk_label("%s\n%s" % [String(d["name"]), String(d["desc"])], UITheme.FS_BODY)
		info.custom_minimum_size = Vector2(480, 0)
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(info)

		var cb := CheckButton.new()
		cb.text = "开" if GameState.get_setting(key) else "关"
		cb.button_pressed = GameState.get_setting(key)
		cb.custom_minimum_size = Vector2(90, 40)
		cb.toggled.connect(_on_setting_toggled.bind(key))
		row.add_child(cb)
		_setting_buttons[key] = cb

	body_col.add_child(_mk_spacer(12))

	var def := Button.new()
	def.text = "恢复默认设置"
	def.custom_minimum_size = Vector2(200, 40)
	def.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	def.pressed.connect(_on_reset_settings)
	body_col.add_child(def)

	# 重看新手引导：把"看过了"这个标记清掉，下一局进第一关就会重新播。
	# 引导是局内跟着玩家经历走的（见 main.gd 的 TUTORIAL_STEPS），
	# 没法在这儿当场放一遍，只能重置标记。
	var tut := Button.new()
	tut.text = "重看新手引导"
	tut.custom_minimum_size = Vector2(220, 40)
	tut.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tut.pressed.connect(_on_replay_tutorial)
	body_col.add_child(tut)
	_tutorial_btn = tut

	# ---- 音频自检（v1.5.2）----
	# 用户反馈"听不见"时，最省事的是把状态摊在屏幕上：
	# "没在播"和"播了但设备/音量有问题"是两类完全不同的故障，
	# 靠猜会来回好几轮。
	var diag_title := _mk_label("音频自检", UITheme.FS_BODY)
	diag_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	diag_title.add_theme_color_override("font_color", Color(0.80, 0.88, 1.0))
	body_col.add_child(diag_title)

	var diag := _mk_label("", UITheme.FS_HINT)
	diag.name = "AudioDiag"
	# 用成员引用而不是路径查找：它现在挂在 ScrollContainer 里，
	# 路径是 _set_col/ScrollContainer/body_col/AudioDiag，写死必然失效。
	_audio_diag = diag
	diag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	diag.add_theme_color_override("font_color", Color(0.75, 0.78, 0.86))
	body_col.add_child(diag)

	var beep := Button.new()
	beep.text = "播放测试音（1 秒 440Hz）"
	beep.custom_minimum_size = Vector2(280, 40)
	beep.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	beep.pressed.connect(_on_test_beep)
	body_col.add_child(beep)

	var ver := _mk_label("《悟悟兄弟》 v0.10.0 · Godot 4.6.2", UITheme.FS_HINT)
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ver.add_theme_color_override("font_color", Color(0.45, 0.50, 0.62))
	body_col.add_child(ver)

	# 返回挂在 _set_col 上（不跟内容滚），否则内容一多它会跟着滚出视口
	_set_col.add_child(_mk_back_button())


## 图鉴：局里见过 / 用过的东西自动录入。
##
## 入选列表一次生成、之后只按解锁状态刷新 —— 玩家反复进出页面时
## 不做重复遍历，也不重建按钮（重建会让滚动位置跳回顶部）。
## 数据来源三处，都是各自的权威来源：
##   敌人 LoreDB.enemy_info() + Enemy.TYPES ／ 武器 UpgradeDB.WEAPONS ／ 地域 LevelDB.ENDLESS_THEMES
func _build_codex_panel(root: Control) -> void:
	_codex_col = _mk_page(root)
	var t := _mk_label("图鉴", UITheme.FS_TITLE)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", Color(0.86, 0.82, 1.0))
	_codex_col.add_child(t)

	var hint := _mk_label("见过、用过就自动录入 · 未解锁的条目隐藏数值与说明", UITheme.FS_HINT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_color", Color(0.65, 0.70, 0.82))
	_codex_col.add_child(hint)

	var prog := _mk_label("", UITheme.FS_BODY)
	prog.name = "CodexProgress"
	prog.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prog.add_theme_color_override("font_color", Color(1.0, 0.88, 0.5))
	_codex_col.add_child(prog)
	_codex_col.add_child(_mk_spacer(8))

	var split := HBoxContainer.new()
	split.alignment = BoxContainer.ALIGNMENT_CENTER
	split.add_theme_constant_override("separation", 20)
	_codex_col.add_child(split)

	# 420 → 400（v1.15）：进度条折成两行后，这一列的高度预算刚好把
	# 返回键挤出视口 1px（ui_test 的越界断言抓到的）。列表/详情本身都
	# 在 ScrollContainer 里，高度让 20px 出来不损失任何内容。
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(370, 400)
	split.add_child(scroll)
	_codex_list_box = VBoxContainer.new()
	_codex_list_box.add_theme_constant_override("separation", 4)
	_codex_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_codex_list_box)

	var detail_scroll := ScrollContainer.new()
	detail_scroll.custom_minimum_size = Vector2(500, 400)
	split.add_child(detail_scroll)
	_codex_detail_box = VBoxContainer.new()
	_codex_detail_box.add_theme_constant_override("separation", 6)
	_codex_detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.add_child(_codex_detail_box)

	_codex_col.add_child(_mk_spacer(10))
	_codex_col.add_child(_mk_back_button())


## 战绩页：正式关卡的通关状态 + 轮回劫的排行榜。
## 与图鉴分开的原因是两者的更新频率完全不同：
## 战绩每次进页面都要重读当前值，图鉴在录入瞬间才变。
func _build_records_panel(root: Control) -> void:
	_record_col = _mk_page(root)
	var t := _mk_label("战绩", UITheme.FS_TITLE)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", Color(0.86, 0.82, 1.0))
	_record_col.add_child(t)

	var body := _mk_label("", UITheme.FS_BODY)
	body.name = "RecordBody"
	_record_body = body
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.custom_minimum_size = Vector2(820, 0)
	body.add_theme_color_override("font_color", Color(0.88, 0.91, 0.96))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(860, 440)
	sc.add_child(body)
	_record_col.add_child(sc)
	_record_col.add_child(_mk_back_button())


## 修行录（v0.8）：左列表 + 右详情，与图鉴同构。
##
## 与图鉴的关键差别：**未解锁也照常显示达成条件**。
## 图鉴记的是"见过什么"，藏着没见过的才说得通；
## 修行录记的是"还能做什么"，把目标藏起来它就只剩统计功能了。
func _build_deed_panel(root: Control) -> void:
	_deed_col = _mk_page(root)
	var t := _mk_label("修行录", UITheme.FS_TITLE)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", Color(0.86, 0.96, 1.0))
	_deed_col.add_child(t)

	var hint := _mk_label("一局结束时会拿成绩单来比对 · 达成即发香蕉币", UITheme.FS_HINT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_color", Color(0.65, 0.70, 0.82))
	_deed_col.add_child(hint)

	var prog := _mk_label("", UITheme.FS_BODY)
	prog.name = "DeedProgress"
	prog.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prog.add_theme_color_override("font_color", Color(1.0, 0.88, 0.5))
	_deed_col.add_child(prog)

	# 全部道行俱足之后才出现的收尾字幕（LoreDB.deed_finale）。
	# 平时整条隐藏，不占版面——它只在"全都做到了"的那一刻有意义。
	var fin := _mk_label("", UITheme.FS_BODY)
	fin.name = "DeedFinale"
	fin.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fin.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fin.custom_minimum_size = Vector2(900, 0)
	fin.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	fin.visible = false
	_deed_col.add_child(fin)

	_deed_col.add_child(_mk_spacer(8))

	var split := HBoxContainer.new()
	split.alignment = BoxContainer.ALIGNMENT_CENTER
	split.add_theme_constant_override("separation", 20)
	_deed_col.add_child(split)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(370, 420)
	split.add_child(scroll)
	_deed_list_box = VBoxContainer.new()
	_deed_list_box.add_theme_constant_override("separation", 4)
	_deed_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_deed_list_box)

	var detail_scroll := ScrollContainer.new()
	detail_scroll.custom_minimum_size = Vector2(500, 420)
	split.add_child(detail_scroll)
	_deed_detail_box = VBoxContainer.new()
	_deed_detail_box.add_theme_constant_override("separation", 6)
	_deed_detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.add_child(_deed_detail_box)

	_deed_col.add_child(_mk_spacer(10))
	_deed_col.add_child(_mk_back_button())


## 今日一签（v1.19）：签面。
##
## 版面刻意只有一条竖列、没有滚动区——内容固定是"签号 + 四句诗 + 运势 + 今天的战绩"，
## 最长也不过十几行，套滚动反而多一层要维护的东西（也躲开了
## "ScrollContainer 子节点 EXPAND_FILL 被钉死不滚"那个老坑）。
func _build_daily_panel(root: Control) -> void:
	_daily_col = _mk_page(root)

	var t := _mk_label("今日一签", UITheme.FS_TITLE)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_color_override("font_color", Color(1.0, 0.90, 0.52))
	_daily_col.add_child(t)

	# v1.21：第二行交代"签局不动主线"——这是签局最容易吓到人的地方
	# （链走到一半的人会怕"打一局签把命打没了"，而 v1.20 之前确实会）。
	var hint := _mk_label("一天一支 · 过了午夜换签 · 同一支签对所有人都一样\n签局独立：不进关卡进度，也不动你那条命。",
		UITheme.FS_HINT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_color", Color(0.68, 0.74, 0.84))
	_daily_col.add_child(hint)
	_daily_col.add_child(_mk_spacer(4))

	_daily_head = _mk_label("", UITheme.FS_SUB)
	_daily_head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_daily_col.add_child(_daily_head)

	_daily_poem = _mk_label("", UITheme.FS_BODY)
	_daily_poem.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_daily_poem.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	# 签诗是竖着读的四句，行距给足；autowrap 关掉，每句必须自成一行
	_daily_poem.add_theme_constant_override("line_spacing", 6)
	_daily_col.add_child(_daily_poem)

	_daily_luck = _mk_label("", UITheme.FS_BODY)
	_daily_luck.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_daily_luck.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_daily_luck.custom_minimum_size = Vector2(900, 0)
	_daily_luck.add_theme_color_override("font_color", Color(0.84, 0.92, 1.0))
	_daily_col.add_child(_daily_luck)

	_daily_today = _mk_label("", UITheme.FS_HINT)
	_daily_today.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_daily_today.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_daily_today.custom_minimum_size = Vector2(900, 0)
	_daily_today.add_theme_color_override("font_color", Color(1.0, 0.88, 0.55))
	_daily_col.add_child(_daily_today)

	_daily_col.add_child(_mk_spacer(6))

	_daily_go = Button.new()
	_daily_go.name = "SignGo"
	_daily_go.theme_type_variation = "PrimaryButton"
	_daily_go.custom_minimum_size = Vector2(300, 60)
	_daily_go.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_daily_go.pressed.connect(_on_sign)
	_daily_col.add_child(_daily_go)

	_daily_col.add_child(_mk_back_button())


## 今日这一签走哪一关。
##
## 签文定路，但路得先开：玩家的进度如果还没到那一关，硬把场景切过去
## 会出现"进了锁着的关卡"——关卡表本身不拦，拦的是选择界面。
## 所以这里退到"已解锁的最深一关"，并在签面上写明改道了哪一关。
## 不做"锁着就今天别打"：每日玩法的意义是每天都能进来做一件事。
func _daily_level(sign: Dictionary) -> int:
	var want := int(sign.get("level", 0))
	if LevelDB.is_unlocked(want):
		return want
	var best := 0
	for i in range(LevelDB.level_count()):
		if LevelDB.is_unlocked(i):
			best = i
	return best


func _refresh_daily() -> void:
	var sign := DailyDB.sign_of(DailyDB.today_key())
	if sign.is_empty():
		_daily_head.text = "签筒空了"
		_daily_poem.text = "（系统日期读不出来，今天没有签）"
		_daily_luck.text = ""
		_daily_today.text = ""
		_daily_go.disabled = true
		_daily_go.text = "无法求签"
		return
	var pos := DailyDB.position_of(DailyDB.today_key())
	var grade := String(sign.get("grade", ""))
	_daily_head.text = "%s　　（%s）" % [DailyDB.title_of(sign, pos), grade]
	_daily_head.add_theme_color_override("font_color", DailyDB.grade_color(sign))
	_daily_poem.text = "\n".join(DailyDB.poem_lines(sign))

	# 运势：逐条列出这一签要施加的劫数，数值用 TrialDB.effect_lines()——
	# 与图鉴、与轮回劫的数值卡是同一份口径，改表时三处一起变。
	var luck: Array[String] = []
	luck.append(String(DailyDB.GRADE_HINT.get(grade, "")))
	for tid in DailyDB.trial_ids(sign):
		var t := TrialDB.get_trial(String(tid))
		if t.is_empty():
			continue
		luck.append("【%s】%s" % [String(t.get("name", tid)),
			"　".join(TrialDB.effect_lines(t))])
	luck.append(String(sign.get("note", "")))
	var lv := _daily_level(sign)
	var lv_name := LevelDB.level_name(lv)
	if lv != int(sign.get("level", 0)):
		luck.append("（此签所指的路尚未开通，今日改走 %s）" % lv_name)
	else:
		luck.append("今日走：%s" % lv_name)
	_daily_luck.text = "\n".join(luck)

	var today: Array[String] = []
	if not GameState.daily_started_today():
		today.append("今日：还没求")
	elif GameState.daily_cleared_today():
		today.append("今日：已斩（最好成绩 第 %d 波）" % GameState.daily_best_wave)
	else:
		today.append("今日：已求 %d 次 · 最好 第 %d 波" % [
			GameState.daily_tries, GameState.daily_best_wave])
	today.append("连续求签 %d 天　·　累计 %d 天　·　斩签 %d 次" % [
		GameState.daily_streak, GameState.daily_days, GameState.daily_clears])
	_daily_today.text = "\n".join(today)

	_daily_go.disabled = false
	_daily_go.text = "再求一次" if GameState.daily_started_today() else "求 签"


## 求签：钉住"今天"、切到签所指的关卡。
##
## ⚠️ 这里**不做**任何"防作弊"检查（比如今天已经斩过就不许再打）：
## 每日玩法的乐趣在"今天这一签能打到什么程度"，多试几次只记最好成绩，
## 而它不写武志、不写通关——重复打既不吃亏也不占便宜。
func _on_sign() -> void:
	var sign := GameState.start_daily()
	if sign.is_empty():
		return
	LevelDB.selected_level = _daily_level(sign)
	Sfx.play_ui()
	get_tree().change_scene_to_file("res://main.tscn")


func _on_open_daily() -> void:
	_show_page("daily")


## 子页面统一栅格（v1.8）：
##   顶部导航条实测 y=20..64（6 颗 110×44），内容安全区从 y=68 起，留 4px 呼吸。
##   不设 offset_top 时容器按整屏 720 居中，内容高的页面标题会顶到 y=34..42
##   （技能库/图鉴/修行录实测）被导航压住。
##   少了这 68px 高度，返回按钮会被推到 723 出视口，所以行距 12 → 8 补回：
##   7 个子项 × 4px = 24px，最差的页面内容高 651 → 627，底部余 13px。
const TOP_SAFE: float = 68.0

func _mk_page(root: Control) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_top = TOP_SAFE
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 8)
	col.visible = false
	# 同 _main_col：子页面也是铺满全屏的，保持 IGNORE，
	# 这样页面打开时右上角导航仍能直接切换页面，而不是被整页吃掉点击。
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(col)
	return col


func _mk_back_button() -> Button:
	var b := Button.new()
	b.text = "返回  [Esc]"
	b.custom_minimum_size = Vector2(200, 46)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(_on_back)
	return b


# ================= 页面切换 =================

## 首页只显示游戏名与两个按钮；进入任何子页面时把首页整列隐藏。
func _show_page(page: String) -> void:
	_page = page
	_main_col.visible = (page == "")
	_shop_col.visible = (page == "shop")
	_intro_col.visible = (page == "intro")
	_skill_col.visible = (page == "skills")
	_codex_col.visible = (page == "codex")
	_record_col.visible = (page == "records")
	_set_col.visible = (page == "settings")
	_deed_col.visible = (page == "deeds")
	_daily_col.visible = (page == "daily")
	# 右上角导航按钮随页面高亮：当前页对应的那颗亮起来，其余熄灭
	for k in _nav_buttons:
		var b := _nav_buttons[k] as Button
		if b != null:
			b.modulate = Color(1.0, 0.95, 0.80) if String(k) == page else Color(1, 1, 1)
	Sfx.play_ui()
	if page == "shop":
		_rebuild_shop()
	if page == "intro":
		_refresh_intro()
	if page == "skills":
		_refresh_skills()
	if page == "codex":
		_refresh_codex()
	if page == "records":
		_refresh_records()
	if page == "deeds":
		_refresh_deeds()
	if page == "daily":
		_refresh_daily()
	if page == "settings":
		_refresh_settings()
		_refresh_audio_diag()
	if page == "shop":
		# 打开商城必须重填列表：按钮的"点数够不够"是烘进 disabled 的，
		# 不重建就会留着上一次的禁用状态（买完卡回到列表还是灰的）。
		_rebuild_shop()
	_refresh_meta_labels()


func _on_open_shop() -> void:
	_show_page("shop")


func _on_open_intro() -> void:
	_show_page("intro")


func _on_open_skills() -> void:
	_show_page("skills")


func _on_open_codex() -> void:
	_show_page("codex")


func _on_open_records() -> void:
	_show_page("records")


func _on_open_deeds() -> void:
	_show_page("deeds")


func _on_open_settings() -> void:
	_show_page("settings")


func _on_back() -> void:
	_show_page("")


func _refresh_intro() -> void:
	var body := _intro_body
	if body == null:
		return
	var d := LoreDB.prologue()
	var lines: Array = d.get("lines", [])
	body.text = (
		"【背景】\n"
		+ "\n".join(PackedStringArray(lines))
		+ "\n\n【操作】\n"
		+ "WASD / 方向键 移动　　空格 闪避　　E 解放阴丹　　ESC 暂停\n"
		+ "\n【核心机制 · 煞意】\n"
		+ "你体内是阴阳双丹：命中敌人，黑煞翻涌（煞意上涨）；停手不打，理智回笼（煞意衰减）。\n"
		+ "煞意顶满后按 E，解放阴丹横扫一圈，并获得短暂无敌。\n"
		+ "——想变强就得一直打，躲得越久越亏。\n"
		+ "\n【敌人预警】\n"
		+ "所有敌人动手前都有前戏，看懂了就能躲：\n"
		+ "· 蓄力冲锋（骸兵 / 铁傀 / 搜捕队长）：身体微颤，脚下画出红色警示线，\n"
		+ "　沿线即冲锋方向，横向走开即可。\n"
		+ "· 吐煞者：出手前 0.45 秒亮出粉色瞄准线。\n"
		+ "· 黑风煞主：四线旋转黑气起手时有蓝色射线预告，弹幕会整体旋转，别站着挨。\n"
		+ "· 黑衣人：黑光是直线而不是旋转，看它眼睛转向哪儿就往侧面走。\n"
		+ "\n【玩法】\n"
		+ "关卡制：清空一波才进下一波，全部波次清空即通关。\n"
		+ "第一关 5 波，轻松；第二关 20 波，需要手法；第三关 24 波，是群与冲锋；\n"
		+ "第四关 20 波，终章，考的是一边换位一边输出。\n"
		+ "通关任意一关后开放【轮回劫】：无限波次，每 20 波走完一轮四段地域，\n"
		+ "每 5 波在「劫数」里三选一——祝福与代价写在同一张卡上，选了带到局终。\n"
		+ "保底那张不用付账；想赌的那两张，收益越大，这一局走得越险。\n"
		+ "\n【今日一签】\n"
		+ "主菜单「今日一签」：每天摇一支签，签诗是谜面，签上写着今天走哪一关、带什么运。\n"
		+ "同一支签对所有人都一样（同一台机器同一天），过了午夜自动换签。\n"
		+ "签运是现成的劫数：玩家侧相加、敌人侧相乘，与轮回劫同一套规则。\n"
		+ "当天可以反复求，只记最好成绩；签局**不算通关**，也不会写进武志纪录——\n"
		+ "带着签去解锁关卡、去刷个人最佳，都不作数。\n"
		+ "\n【本命兵器 · 一件本命】\n"
		+ "每一轮开局三选一定下一把，此后一整轮只玩这一件，阵亡后才会重选。\n"
		+ "一件兵器要一个人干完清场、点名、保命、拉扯——所以它得多拿升级：\n"
		+ "锁定本命时经验收入 ×" + ("%.2f" % Player.SOLO_XP_MULT)
		+ "，同样的怪、同样一段时间，你升得比放开兵器栏时更快，\n"
		+ "别人五把分掉的升级次数，全落在这一把上。\n"
		+ "兵器等级上限 Lv." + str(UpgradeDB.WEAPON_MAX_LEVEL)
		+ "，通灵要 Lv.6 + 它认的那条引子心得。\n"
		+ "\n【挑战 · 一条命】\n"
		+ "四关是一条命：这一关掉了多少血，下一关开局还是那么多，不会回满。\n"
		+ "升级会产出【技能点】，只能在商城里解锁卡牌——解锁过什么，\n"
		+ "决定了你这一趟往后能抽到什么。香蕉可以按最大生命的 18% 回血，\n"
		+ "回得不多，够你多走一步。\n"
		+ "中途倒下：技能点、已解锁的卡、香蕉、香蕉币全部清零，\n"
		+ "唯一留下的是「这条命最深走到第几关」。\n"
		+ "\n【兵器通灵】\n"
		+ "一件兵器练到 Lv.6、又握着它认的那条心得时，升级里会出现【通灵】：\n"
		+ "名字会变，样子会变，打法也会变——回风煞刃会多出一道反向相追的煞刃，\n"
		+ "风雷步痕留下的痕迹会翻倍。通灵不占武器栏，一局里每件兵器只能来一次。\n"
		+ "左下角兵器格会写出离通灵还差什么；升级时如果某张心得正是你缺的那条，\n"
		+ "它会标成金色【通灵引子】，并且更容易被抽到。\n"
		+ "\n【演武录 · 战后复盘】\n"
		+ "每局结束的结算页会把这一局摊开给你看：总输出与每秒输出、承伤与每分钟承伤、\n"
		+ "受击次数、最长连杀、暴击率、解放了几次阴丹、冲了几次、走了多远、峰值同屏多少、\n"
		+ "有多少时间血量在 35% 以下。再往下是「输出构成」——你的伤害大致由哪几件兵器\n"
		+ "打出来的（持续伤害与反伤单列），以及击杀最多的三种煞物。\n"
		+ "最后有一句判语，只说最该改的一两件事：是出手太少、挨打太多、\n"
		+ "还是一手独撑／摊得太开。通关率不是靠猜的，看这个就知道下一局该练什么。\n"
		+ "\n【武志 · 跨局纪录】\n"
		+ "演武录说的是「这一局哪儿没做好」，武志说的是「你比从前怎样」。\n"
		+ "同一关的每次成绩都会留下六项个人最佳：最远波数、最多击杀、每秒输出、\n"
		+ "挨打最轻、最少险境、最长连杀（后两项越小越好），外加最快通关用时。\n"
		+ "刷新了的那一格会亮成金色并打上 ★——六项全破说明你不是运气好，是练出来了。\n"
		+ "选关时每张卡片也会写上这一关你通关过几次、最远走到第几波。\n"
		+ "\n\n【技能库 / 图鉴 / 战绩 / 修行录】\n"
		+ "武器与被动的完整说明见「技能库」；见过的煞物会自动录进「图鉴」；\n"
		+ "通灵出的形态单独进图鉴的「兵器通灵」一栏；\n"
		+ "关卡通关状态与轮回劫排行见「战绩」；\n"
		+ "「修行录」是一张还没做完的事的清单——每局结束都会拿成绩单来比对，\n"
		+ "达成一条就记一条，并当场发一笔香蕉币。\n"
		+ "\n" + _enemy_table()
	)


## 敌人图鉴：把「防御」这一维显式写出来。
## 只给血量不给防御的话，玩家不会理解为什么后期打不动、
## 也就不会主动去拿穿透／暴击／持续伤害——那些卡会显得没有意义。
func _enemy_table() -> String:
	var out := "【敌人】\n"
	for id in LoreDB.enemy_info():
		var info: Dictionary = LoreDB.enemy_info()[id]
		var t: Dictionary = Enemy.TYPES.get(String(id), {})
		if t.is_empty():
			continue
		out += "%s　血 %.0f　防御 %.0f%%　速 %.0f\n　　%s\n" % [
			String(info.get("name", id)),
			float(t.get("hp", 0.0)),
			float(t.get("armor", 0.0)) * 100.0,
			float(t.get("speed", 0.0)),
			String(info.get("note", "")),
		]
	out += "\n（以上为基础值，波次倍率会再乘上去；精英与 Boss 还会额外获得该波的精英血量倍率）"
	return out


func _refresh_settings() -> void:
	for d in GameState.SETTING_DEFS:
		var key := String(d["key"])
		var cb := _setting_buttons.get(key) as CheckButton
		if cb != null:
			var on := GameState.get_setting(key)
			cb.button_pressed = on
			cb.text = "开" if on else "关"


## 把"到底哪一环没声音"摊开写：驱动 / 输出设备 / 音乐是否在播。
func _refresh_audio_diag() -> void:
	var lb := _audio_diag
	if lb == null or not is_instance_valid(lb):
		return
	var playing := Music.is_playing() if Music != null else false
	var vol := Music.current_db() if Music != null else -99.0
	lb.text = "驱动：%s\n输出设备：%s\n音乐：%s（%.0f dB）" % [
		AudioServer.get_driver_name(),
		AudioServer.get_output_device(),
		"播放中" if playing else "未播放",
		vol,
	]


## 测试音：和音乐走同一条 AudioServer，但**不经过** Music 的任何逻辑。
## 能听见它 = 设备与总线没问题，问题在音乐；听不见 = 问题在系统/浏览器。
func _on_test_beep() -> void:
	var n := 44100
	var buf := PackedByteArray()
	buf.resize(n * 2)
	for i in range(n):
		var t := float(i) / 44100.0
		var env := minf(1.0, t * 40.0) * minf(1.0, (1.0 - t) * 8.0)
		var v := int(sin(TAU * 440.0 * t) * env * 12000.0)
		buf.encode_s16(i * 2, v)
	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_16_BITS
	st.mix_rate = 44100
	st.stereo = false
	st.data = buf
	var p := AudioStreamPlayer.new()
	p.stream = st
	p.volume_db = 0.0
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)
	_refresh_audio_diag()


func _on_setting_toggled(pressed: bool, key: String) -> void:
	GameState.set_setting(key, pressed)
	# 音乐开关要立刻生效，不能等下一关
	if key == "music":
		Music.set_enabled(pressed)
	var cb := _setting_buttons.get(key) as CheckButton
	if cb != null:
		cb.text = "开" if pressed else "关"
	Sfx.play_ui()


## 引导标记清掉之后要当场给反馈，否则点了按钮屏幕上什么都没变，
## 玩家会以为没生效（和"点了没反应"是同一种错觉）。
func _on_replay_tutorial() -> void:
	GameState.set_flag("tutorial_done", false)
	Sfx.play_ui()
	if _tutorial_btn != null:
		_tutorial_btn.text = "已重置 · 下次进第一关重播"
		_tutorial_btn.disabled = true


func _on_reset_settings() -> void:
	for d in GameState.SETTING_DEFS:
		GameState.set_setting(String(d["key"]), bool(d["default"]))
	_refresh_settings()
	Sfx.play_ui()


# ================= 技能库 =================

## 汇总全部可选取条目：武器在前，被动按套装分组。
## 每条字段与详情面板共用，保证"列表里看到的"和"点开看到的"永远一致。
func _skill_data() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for wid in UpgradeDB.WEAPONS:
		var w: Dictionary = UpgradeDB.WEAPONS[wid]
		var card := UpgradeDB.get_upgrade("w_" + String(wid))
		out.append({
			"kind": "武器", "name": String(w["name"]),
			"rarity": String(w.get("rarity", "common")),
			"tag": String(w.get("tag", "")),
			"max": 8 if card.is_empty() else int(card.get("max", 8)),
			"desc": String(w.get("desc", "")),
		})
	for tag in UpgradeDB.TAGS:
		for up in UpgradeDB.UPGRADES:
			if String(up["kind"]) != "passive":
				continue
			if String(up.get("tag", "")) != String(tag):
				continue
			out.append({
				"kind": "被动", "name": String(up["name"]),
				"rarity": String(up.get("rarity", "common")),
				"tag": String(tag),
				"max": int(up.get("max", 1)),
				"desc": String(up["desc"]),
			})
	return out


func _refresh_skills() -> void:
	if _skill_entries.is_empty():
		_build_skill_list()
	if _skill_selected < 0 and not _skill_entries.is_empty():
		_on_skill_picked(0)
	else:
		_highlight_skill(_skill_selected)


func _build_skill_list() -> void:
	if _skill_list_box == null:
		return
	for c in _skill_list_box.get_children():
		c.queue_free()
	_skill_buttons.clear()
	_skill_entries = _skill_data()
	var last_kind := ""
	var last_tag := ""
	for i in range(_skill_entries.size()):
		var e: Dictionary = _skill_entries[i]
		# 分组头：武器一个头；被动按套装分头
		var header := ""
		if String(e["kind"]) == "武器":
			if last_kind != "武器":
				header = "── 武器（初始三选一之外的输出手段）"
		else:
			if last_tag != String(e["tag"]):
				var td: Dictionary = UpgradeDB.TAGS.get(String(e["tag"]), {})
				header = "── %s · %s" % [
					UpgradeDB.tag_name(String(e["tag"])), String(td.get("desc", ""))
				]
		if header != "":
			var h := _mk_label(header, UITheme.FS_BODY)
			h.add_theme_color_override("font_color", Color(0.72, 0.78, 0.92))
			_skill_list_box.add_child(h)
		last_kind = String(e["kind"])
		last_tag = String(e["tag"])

		var btn := Button.new()
		btn.text = "%s　[%s]" % [
			String(e["name"]),
			String(UpgradeDB.RARITY_NAME.get(String(e["rarity"]), String(e["rarity"]))),
		]
		btn.custom_minimum_size = Vector2(330, 38)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_color_override(
			"font_color",
			LIST_RARITY_INK.get(String(e["rarity"]), Color(0.17, 0.12, 0.07))
		)
		btn.pressed.connect(_on_skill_picked.bind(i))
		_skill_list_box.add_child(btn)
		_skill_buttons[i] = btn


func _on_skill_picked(i: int) -> void:
	if i < 0 or i >= _skill_entries.size():
		return
	_skill_selected = i
	_highlight_skill(i)
	_show_skill_detail(_skill_entries[i])
	Sfx.play_ui()


func _highlight_skill(i: int) -> void:
	for k in _skill_buttons:
		var b := _skill_buttons[k] as Button
		if b != null:
			b.modulate = Color(1.0, 0.96, 0.82) if int(k) == i else Color(1, 1, 1)


func _show_skill_detail(e: Dictionary) -> void:
	if _skill_detail_box == null:
		return
	for c in _skill_detail_box.get_children():
		c.queue_free()

	var rc: Color = UpgradeDB.RARITY_COLOR.get(String(e["rarity"]), Color(0.8, 0.8, 0.8))
	var title := _mk_label(String(e["name"]), UITheme.FS_SUB)
	title.add_theme_color_override("font_color", rc)
	_skill_detail_box.add_child(title)

	var meta := _mk_label("类型：%s　　稀有度：%s　　最高 Lv.%d" % [
		String(e["kind"]),
		String(UpgradeDB.RARITY_NAME.get(String(e["rarity"]), String(e["rarity"]))),
		int(e["max"]),
	], 15)
	meta.add_theme_color_override("font_color", Color(0.70, 0.76, 0.88))
	_skill_detail_box.add_child(meta)

	var tag := String(e["tag"])
	var td: Dictionary = UpgradeDB.TAGS.get(tag, {})
	if not td.is_empty():
		var tag_lb := _mk_label("套装：%s —— %s" % [
			UpgradeDB.tag_name(tag), String(td.get("desc", ""))
		], 15)
		tag_lb.add_theme_color_override("font_color", UpgradeDB.tag_color(tag))
		_skill_detail_box.add_child(tag_lb)

	_skill_detail_box.add_child(_mk_spacer(8))
	var eff_t := _mk_label("效果", UITheme.FS_BODY)
	eff_t.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
	_skill_detail_box.add_child(eff_t)
	var eff := _mk_label(String(e["desc"]), UITheme.FS_BODY)
	eff.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	eff.custom_minimum_size = Vector2(460, 0)
	eff.add_theme_color_override("font_color", Color(0.88, 0.91, 0.96))
	_skill_detail_box.add_child(eff)

	# 套装阈值：同标签卡牌堆到层数时触发，是"为什么值得专精一个标签"的答案
	var tiers: Dictionary = td.get("tiers", {})
	if not tiers.is_empty():
		_skill_detail_box.add_child(_mk_spacer(10))
		var st := _mk_label("套装效果（同标签卡牌累计层数达标时触发）", UITheme.FS_BODY)
		st.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
		_skill_detail_box.add_child(st)
		var keys: Array = tiers.keys()
		keys.sort_custom(func(a, b): return int(a) < int(b))
		for k in keys:
			var line := _mk_label("　%d 层：%s" % [int(k), String(tiers[k])], UITheme.FS_BODY)
			line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			line.custom_minimum_size = Vector2(460, 0)
			line.add_theme_color_override("font_color", UpgradeDB.tag_color(tag))
			_skill_detail_box.add_child(line)


# ================= 图鉴 =================

## 四类条目统一成同一种结构，UI 只需要处理一次。
## 图鉴条目 -> 图标资源路径。
func _codex_icon_path(e: Dictionary) -> String:
	var kind := String(e.get("kind", ""))
	var id := String(e.get("id", ""))
	if kind == "realm":
		return CODEX_ICON_DIR + "realm_%d.png" % int(CODEX_REALM_ICON.get(id, -1))
	return CODEX_ICON_DIR + "%s_%s.png" % [kind, id]


## 取指定尺寸的图标纹理，带缓存。
## 源图统一 64×64，resize 不会变形。列表用 28 —— Button.icon 按纹理原尺寸
## 显示，不预缩放会把 38px 高的按钮撑破；详情用 128。
## dim=true 出暗色剪影版：未解锁条目不该被图标剧透。
func _codex_icon(e: Dictionary, size: int, dim: bool) -> Texture2D:
	var path := _codex_icon_path(e)
	var key := "%s@%d@%s" % [path, size, "dim" if dim else "full"]
	if _codex_icon_cache.has(key):
		return _codex_icon_cache[key] as Texture2D
	if not ResourceLoader.exists(path):
		return null
	var tex := load(path) as Texture2D
	if tex == null:
		return null
	var src := tex.get_image()
	if src == null:
		_codex_icon_cache[key] = tex
		return tex
	var img := src.duplicate() as Image
	img.resize(size, size, Image.INTERPOLATE_LANCZOS)
	if dim:
		for y in range(size):
			for x in range(size):
				var c := img.get_pixel(x, y)
				img.set_pixel(x, y, Color(c.r * 0.30, c.g * 0.32, c.b * 0.38, c.a))
	var out := ImageTexture.create_from_image(img)
	_codex_icon_cache[key] = out
	return out


## unlocked 在每次打开页面时重算（录入可能发生在本局刚刚结束时）。
func _codex_data() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var info: Dictionary = LoreDB.enemy_info()
	for id in info:
		var tid := String(id)
		var t: Dictionary = Enemy.TYPES.get(tid, {})
		if t.is_empty():
			continue
		out.append({
			"kind": "enemy", "id": tid, "locked_name": "未知妖物",
			"name": String((info[tid] as Dictionary).get("name", tid)),
			"desc": String((info[tid] as Dictionary).get("note", "")),
			"is_elite": bool(t.get("elite", false)),
			"stats": t,
		})
	for wid in UpgradeDB.WEAPONS:
		var w: Dictionary = UpgradeDB.WEAPONS[wid]
		out.append({
			"kind": "weapon", "id": String(wid), "locked_name": "未知兵器",
			"name": String(w.get("name", wid)),
			"desc": String(w.get("desc", "")),
			"tag": String(w.get("tag", "")),
			"rarity": String(w.get("rarity", "common")),
		})
	for up in UpgradeDB.UPGRADES:
		if String(up["kind"]) != "passive":
			continue
		out.append({
			"kind": "passive", "id": String(up["id"]), "locked_name": "未知心得",
			"name": String(up.get("name", up["id"])),
			"desc": String(up.get("desc", "")),
			"tag": String(up.get("tag", "")),
			"rarity": String(up.get("rarity", "common")),
		})
	for ewid in UpgradeDB.EVOLUTIONS:
		var ev: Dictionary = UpgradeDB.EVOLUTIONS[ewid]
		var cat_id := String(ev["catalyst"])
		var cat_up := UpgradeDB.get_upgrade(cat_id)
		var cat_name := cat_id if cat_up.is_empty() else String(cat_up.get("name", cat_id))
		out.append({
			"kind": "awaken", "id": String(ewid), "locked_name": "未知通灵",
			"name": "%s（%s）" % [String(ev["name"]), UpgradeDB.weapon_name(String(ewid))],
			"desc": "%s\n通灵条件：%s 练至 Lv.%d，并持有心得「%s」。" % [
				String(ev["desc"]), UpgradeDB.weapon_name(String(ewid)),
				int(ev["req"]), cat_name
			],
			"tag": UpgradeDB.weapon_tag(String(ewid)),
			"rarity": "epic",
		})
	for th in LevelDB.ENDLESS_THEMES:
		out.append({
			"kind": "realm", "id": String(th["name"]), "locked_name": "未知之地",
			"name": String(th["name"]),
			"desc": "轮回劫的一段地域：%s 一带的妖物会在这里成群回来。" % String(th["name"]),
			"pool": th["pool"],
		})
	# 劫数（v1.15）：轮回劫三择里**选中过**即录入。详情把祝福与代价并列写——
	# 图鉴的意义之一就是让人在下一次下注之前想清楚这张卡的成色。
	for t in TrialDB.TRIALS:
		var tid := String(t.get("id", ""))
		var boon := String(t.get("boon", ""))
		var cost := String(t.get("cost", ""))
		var desc := "祝福：%s" % boon
		if cost != "":
			desc += "\n代价：%s" % cost
		else:
			desc += "\n（纯祝福，不必付账）"
		out.append({
			"kind": "trial", "id": tid, "locked_name": "未知劫数",
			"name": String(t.get("name", tid)),
			"desc": desc,
			# v1.16：把结构化的 blessing/cost 也带进条目，详情页才能画数值卡。
			# 直接带原始字典而不是拼好的字符串——卡面文案是给人读的，
			# 数值卡要的是数字，两者将来会分开改（比如调了倍率忘了改文案）。
			"safe": bool(t.get("safe", false)),
			"self": (t.get("self", {}) as Dictionary).duplicate(),
			"enemy": (t.get("enemy", {}) as Dictionary).duplicate(),
		})
	return out


func _refresh_codex() -> void:
	if _codex_entries.is_empty():
		_build_codex_list()
	_refresh_codex_progress()
	if _codex_selected < 0 and not _codex_entries.is_empty():
		_on_codex_picked(0)
	else:
		_highlight_codex(_codex_selected)
		# 解锁状态会随录入变化，选中的条目也要跟着重绘
		_show_codex_detail(_codex_entries[_codex_selected] if _codex_selected >= 0 else {})


func _refresh_codex_progress() -> void:
	var lb := _codex_col.get_node_or_null("CodexProgress") as Label
	if lb == null:
		return
	var enemy_ids: Array = []
	for id in LoreDB.enemy_info():
		enemy_ids.append(String(id))
	var weapon_ids: Array = []
	for wid in UpgradeDB.WEAPONS:
		weapon_ids.append(String(wid))
	var passive_ids: Array = []
	for up in UpgradeDB.UPGRADES:
		if String(up["kind"]) == "passive":
			passive_ids.append(String(up["id"]))
	var awaken_ids: Array = []
	for ewid in UpgradeDB.EVOLUTIONS:
		awaken_ids.append(String(ewid))
	var realm_ids: Array = []
	for th in LevelDB.ENDLESS_THEMES:
		realm_ids.append(String(th["name"]))
	var trial_ids: Array = []
	for t in TrialDB.TRIALS:
		trial_ids.append(String(t.get("id", "")))
	# 六个分类一行放不下（720p 实测会挤出面板），折成两行：
	# 主线五类一行，轮回劫专属一行——它本来就是"另一个模式"的东西。
	lb.text = "妖物 %d/%d　　兵器 %d/%d　　心得 %d/%d　　通灵 %d/%d　　地域 %d/%d\n劫数 %d/%d（轮回劫 · 三择里选中过即录入）" % [
		GameState.codex_count("enemy", enemy_ids), enemy_ids.size(),
		GameState.codex_count("weapon", weapon_ids), weapon_ids.size(),
		GameState.codex_count("passive", passive_ids), passive_ids.size(),
		GameState.codex_count("awaken", awaken_ids), awaken_ids.size(),
		GameState.codex_count("realm", realm_ids), realm_ids.size(),
		GameState.codex_count("trial", trial_ids), trial_ids.size(),
	]


const CODEX_GROUP_NAME: Dictionary = {
	"enemy": "── 妖物（在局里见过即录入）",
	"weapon": "── 兵器（本局拿到过即录入）",
	"passive": "── 心得（本局拿到过即录入）",
	"awaken": "── 兵器通灵（兵器练到 6 级 + 持有对应心得）",
	"realm": "── 地域（轮回劫抵达过即录入）",
	"trial": "── 劫数（轮回劫三择里选中过即录入）",
}


func _build_codex_list() -> void:
	if _codex_list_box == null:
		return
	for c in _codex_list_box.get_children():
		c.queue_free()
	_codex_buttons.clear()
	_codex_entries = _codex_data()
	var last_kind := ""
	for i in range(_codex_entries.size()):
		var e: Dictionary = _codex_entries[i]
		if String(e["kind"]) != last_kind:
			var h := _mk_label(String(CODEX_GROUP_NAME.get(String(e["kind"]), "")), UITheme.FS_BODY)
			h.add_theme_color_override("font_color", Color(0.72, 0.78, 0.92))
			_codex_list_box.add_child(h)
			last_kind = String(e["kind"])
		var unlocked := GameState.has_codex(String(e["kind"]), String(e["id"]))
		var btn := Button.new()
		btn.text = String(e["name"]) if unlocked else String(e["locked_name"])
		btn.custom_minimum_size = Vector2(330, 38)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_color_override("font_color", _codex_list_color(e, unlocked))
		btn.pressed.connect(_on_codex_picked.bind(i))
		# 锁定的条目给暗色剪影：能看出"这里有个东西"，但认不出是什么
		var itex := _codex_icon(e, 28, not unlocked)
		if itex != null:
			btn.icon = itex
		_codex_list_box.add_child(btn)
		_codex_buttons[i] = btn


## 列表按钮（btn_normal.png 实测 206,179,141 亮米色）上的稀有度墨色。
## UpgradeDB.RARITY_COLOR 是给**深色详情区**用的浅色，直接搬到列表上
## 就是白底白字（技能库列表实测几乎读不出名字）。三档都保持色相区分。
const LIST_RARITY_INK: Dictionary = {
	"common": Color(0.17, 0.12, 0.07),
	"rare":   Color(0.10, 0.22, 0.42),
	"epic":   Color(0.30, 0.10, 0.40),
}


## 列表按钮是**亮米色**面（全局皮肤实测亮度 242），必须压深字。
## 之前直接复用详情标题用的浅色，等于白底白字；配图之后图标清楚了，
## 文字却几乎看不见。详情区是深色底，仍然走 _codex_title_color() 的浅色，
## 两套地方不能共用一套颜色。
func _codex_list_color(e: Dictionary, unlocked: bool) -> Color:
	if not unlocked:
		return Color(0.45, 0.42, 0.38)
	var kind := String(e["kind"])
	if kind == "awaken":
		return Color(0.48, 0.32, 0.06)   # 通灵：深金
	if kind == "realm":
		return Color(0.32, 0.24, 0.48)   # 地域：深紫
	if kind == "trial":
		return Color(0.45, 0.20, 0.30)   # 劫数：深玫红（赌局的颜色）
	if kind == "enemy" and bool(e.get("is_elite", false)):
		return Color(0.50, 0.26, 0.08)   # 精英：深橙
	return Color(0.17, 0.12, 0.07)      # 其余：深木，与全局按钮字同款


func _codex_title_color(e: Dictionary) -> Color:
	# 通灵条目一律走金色：它不是稀有度，是"练成了"的状态
	if String(e["kind"]) == "awaken":
		return Color(1.0, 0.86, 0.42)
	if String(e["kind"]) == "weapon" or String(e["kind"]) == "passive":
		return UpgradeDB.RARITY_COLOR.get(String(e.get("rarity", "common")), Color(0.8, 0.8, 0.8))
	if String(e["kind"]) == "enemy" and bool(e.get("is_elite", false)):
		return Color(1.0, 0.72, 0.45)
	if String(e["kind"]) == "realm":
		return Color(0.86, 0.80, 1.0)
	if String(e["kind"]) == "trial":
		return Color(0.98, 0.78, 0.88)
	return Color(0.86, 0.90, 1.0)


func _on_codex_picked(i: int) -> void:
	if i < 0 or i >= _codex_entries.size():
		return
	_codex_selected = i
	_highlight_codex(i)
	_show_codex_detail(_codex_entries[i])
	Sfx.play_ui()


func _highlight_codex(i: int) -> void:
	for k in _codex_buttons:
		var b := _codex_buttons[k] as Button
		if b != null:
			b.modulate = Color(1.0, 0.96, 0.82) if int(k) == i else Color(1, 1, 1)


func _show_codex_detail(e: Dictionary) -> void:
	if _codex_detail_box == null:
		return
	for c in _codex_detail_box.get_children():
		c.queue_free()
	if e.is_empty():
		return
	var unlocked := GameState.has_codex(String(e["kind"]), String(e["id"]))
	# 图鉴的主角是"见过的那个东西"，所以图在名字前面。
	# 图标自带统一底板，这里不再套 Panel，免得叠出双层边框。
	var ic := TextureRect.new()
	ic.custom_minimum_size = Vector2(128, 128)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.texture = _codex_icon(e, 128, false)
	if not unlocked:
		ic.modulate = Color(0.34, 0.36, 0.44)
	_codex_detail_box.add_child(ic)
	var title := _mk_label(String(e["name"]) if unlocked else String(e["locked_name"]), UITheme.FS_SUB)
	title.add_theme_color_override("font_color", _codex_title_color(e) if unlocked else Color(0.5, 0.53, 0.62))
	_codex_detail_box.add_child(title)

	var meta := _mk_label(unlocked_codex_meta(e) if unlocked else "尚未录入", UITheme.FS_BODY)
	meta.add_theme_color_override("font_color", Color(0.70, 0.76, 0.88))
	_codex_detail_box.add_child(meta)
	_codex_detail_box.add_child(_mk_spacer(8))

	if not unlocked:
		# 通灵条目是**目标**而不是剧透：条件不写出来的话，
		# 玩家永远不知道自己在凑什么，整个系统等于只存在给已经发现它的人。
		if String(e["kind"]) == "awaken":
			var goal := _mk_label("通灵条件", UITheme.FS_BODY)
			goal.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
			_codex_detail_box.add_child(goal)
			var req := _mk_label(String(e["desc"]), UITheme.FS_BODY)
			req.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			req.custom_minimum_size = Vector2(460, 0)
			req.add_theme_color_override("font_color", Color(0.80, 0.84, 0.92))
			_codex_detail_box.add_child(req)
			_codex_detail_box.add_child(_mk_spacer(8))
		var locked_note := _mk_label(
			"在轮回劫的三择里选中过它，就会自动记入图鉴。" if String(e["kind"]) == "trial"
			else "在局里遇到它就会自动记入图鉴。",
			UITheme.FS_BODY)
		locked_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		locked_note.custom_minimum_size = Vector2(460, 0)
		locked_note.add_theme_color_override("font_color", Color(0.62, 0.66, 0.76))
		_codex_detail_box.add_child(locked_note)
		return

	var eff := _mk_label("说明", UITheme.FS_BODY)
	eff.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
	_codex_detail_box.add_child(eff)
	var desc := _mk_label(String(e["desc"]), UITheme.FS_BODY)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(460, 0)
	desc.add_theme_color_override("font_color", Color(0.88, 0.91, 0.96))
	_codex_detail_box.add_child(desc)

	# 敌人额外给一张数值卡：图鉴的意义之一就是把"为什么后期打不动"摊开
	if String(e["kind"]) == "enemy":
		var t: Dictionary = e.get("stats", {})
		var st := _mk_label(
			"生命 %.0f　防御 %.0f%%　移速 %.0f　接触伤害 %.0f　抗击退 %.0f%%" % [
				float(t.get("hp", 0.0)),
				float(t.get("armor", 0.0)) * 100.0,
				float(t.get("speed", 0.0)),
				float(t.get("dmg", 0.0)),
				float(t.get("resist", 0.0)) * 100.0,
			], 15
		)
		st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		st.custom_minimum_size = Vector2(460, 0)
		st.add_theme_color_override("font_color", Color(0.95, 0.82, 0.62))
		_codex_detail_box.add_child(st)
	elif String(e["kind"]) == "realm":
		var pool_txt := PackedStringArray([])
		for p in (e.get("pool", []) as Array):
			var info: Dictionary = LoreDB.enemy_info().get(String(p), {})
			pool_txt.append(String(info.get("name", p)))
		var pl := _mk_label("常驻妖物：" + "、".join(pool_txt), UITheme.FS_BODY)
		pl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pl.custom_minimum_size = Vector2(460, 0)
		pl.add_theme_color_override("font_color", Color(0.80, 0.86, 0.98))
		_codex_detail_box.add_child(pl)
	elif String(e["kind"]) == "trial":
		# 劫数数值卡（v1.16）。格式化在 TrialDB.effect_lines()——它同时被
		# content_test 用来断言"表里每个数值键都有中文标签"，两边共用一份口径。
		for line in TrialDB.effect_lines(e):
			var fx := _mk_label(String(line), UITheme.FS_BODY)
			fx.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			fx.custom_minimum_size = Vector2(460, 0)
			fx.add_theme_color_override("font_color", Color(0.95, 0.84, 0.90))
			_codex_detail_box.add_child(fx)


func unlocked_codex_meta(e: Dictionary) -> String:
	match String(e["kind"]):
		"enemy":
			return "妖物%s" % ("（精英／首领）" if bool(e.get("is_elite", false)) else "")
		"weapon":
			return "武器　%s" % UpgradeDB.tag_name(String(e.get("tag", "")))
		"passive":
			return "被动心得　%s" % UpgradeDB.tag_name(String(e.get("tag", "")))
		"realm":
			return "轮回劫 · 地域"
		"trial":
			# v1.16 补：这一支原来漏了，劫数条目的副标题渲染成空标签
			# （占一行高度、什么也不显示），一眼看过去像"详情页没写完"。
			return "轮回劫 · 劫数　%s" % ("赌注" if not bool(e.get("safe", true)) else "保底")
		"awaken":
			return "兵器通灵　%s" % UpgradeDB.tag_name(String(e.get("tag", "")))
		_:
			return ""


# ================= 战绩 =================

func _refresh_records() -> void:
	var body := _record_body
	if body == null:
		return
	var lines: Array[String] = []
	lines.append("【总览】")
	lines.append("香蕉币 %d　　总局数 %d　　最长存活 %s　　最高击杀 %d　　最高等级 Lv.%d" % [
		GameState.coins, GameState.total_runs,
		GameState.format_time(GameState.best_time),
		GameState.best_kills, GameState.best_level,
	])
	lines.append("")
	# 挑战（v1.1）：单命连闯的进度只在这里有一个全局视角。
	# 局内只能看到"这一关"，而"这条命走过第几关"是挑战模式唯一的长期账。
	lines.append("【挑战 · 一条命】")
	lines.append("历史最深：第 %d 关（%d 杀）　　当前：技能点 %d，已解锁 %d 张卡，香蕉 %d 根" % [
		GameState.challenge_best_level, GameState.challenge_best_kills,
		GameState.skill_points, GameState.unlocked_count(), GameState.bananas,
	])
	lines.append("（死亡清空技能点 / 解锁 / 香蕉 / 香蕉币，只留「最深走到第几关」这笔账）")
	lines.append("")
	lines.append("【关卡】")
	for i in range(LevelDB.level_count()):
		var lv := LevelDB.level(i)
		var cleared := bool(GameState.get_flag("cleared_" + String(lv.get("id", ""))))
		var line := "%s %s　共 %d 波" % [
			"✔" if cleared else "—",
			LevelDB.level_name(i), LevelDB.wave_count(i),
		]
		# 武志（v0.10）：每关的历史摘要。行会变长，但正文在 ScrollContainer 里
		# 且开了自动换行，多几行只是多滚一点，不会把「返回」按钮挤出屏幕。
		var rec := GameState.get_record(i)
		if not rec.is_empty():
			line += "　·　挑战 %d 次" % int(rec.get("runs", 0))
			var cl := int(rec.get("clears", 0))
			if cl > 0:
				line += "，通关 %d 次" % cl
			line += "，最远第 %d 波" % int(rec.get("wave", 0))
			var bt := float(rec.get("best_time", 0.0))
			if bt > 0.0:
				line += "，最快 %s" % GameState.format_time(bt)
		lines.append(line)
	lines.append("")
	lines.append("【轮回劫 · 无尽】")
	if not LevelDB.is_unlocked(LevelDB.ENDLESS_INDEX):
		lines.append("通关任意一关后解锁")
	else:
		lines.append("挑战次数 %d　　最远第 %d 波　　最长 %s　　最高击杀 %d" % [
			GameState.endless_runs, GameState.endless_best_wave,
			GameState.format_time(GameState.endless_best_time), GameState.endless_best_kills,
		])
		var board := GameState.endless_board_entries()
		if board.is_empty():
			lines.append("　　尚无纪录")
		else:
			lines.append("　　排行（按到达波数）：")
			for i in range(board.size()):
				var b: Dictionary = board[i]
				lines.append("　　%d. 第 %d 波　%s　击杀 %d　Lv.%d" % [
					i + 1, int(b["wave"]),
					GameState.format_time(float(b["time"])),
					int(b["kills"]), int(b["level"]),
				])
	body.text = "\n".join(lines)


# ================= 商城 =================

func _rebuild_shop() -> void:
	# 列表内容由 ShopView 统一生成，避免"改价格只改了一处"这种不报错的分叉。
	# 用成员引用而不是节点路径：加了面板那层之后 "ShopScroll/ShopRows" 就失效了，
	# 而路径失效的表现是"列表刷不出来"，不会有任何报错。
	if _shop_rows == null:
		return
	ShopView.fill(_shop_rows, _on_unlock_card, _on_buy, 6)


func _on_unlock_card(card_id: String, price: int) -> void:
	if GameState.unlock_card(card_id, price):
		Sfx.play_evolve()
		_rebuild_shop()
		_refresh_meta_labels()


func _on_buy_banana() -> void:
	if GameState.buy_banana():
		Sfx.play_ui()
		_rebuild_shop()
		_refresh_meta_labels()


func _on_buy(key: String) -> void:
	if GameState.buy(key):
		Sfx.play_levelup()
		_rebuild_shop()
		_refresh_meta_labels()


func _on_reset() -> void:
	GameState.reset_all()
	Sfx.play_ui()
	_rebuild_shop()
	_refresh_meta_labels()


## 试听按钮：点一下开/关战斗音乐，并刷新状态文字。
## 万一 Music 这个 autoload 不存在（编辑器没重启），这里会直接报错——
## 那本身也是答案，比"点了没反应"好。
func _on_try_music() -> void:
	if Music.is_playing():
		Music.stop()
	else:
		Music.play_battle()
	_refresh_music_row()


func _refresh_music_row() -> void:
	if _music_btn == null or _music_lb == null:
		return
	var playing := Music.is_playing()
	_music_btn.text = "停止试听" if playing else "♪ 试听战斗音乐"
	# 状态行把"能不能放"和"有没有在放"分开写：
	# 驱动是 Dummy 时，按多少次都不会有声音，必须先看这一条。
	_music_lb.text = "音乐：%s　·　驱动 %s　·　%s" % [
		"播放中" if playing else "未播放",
		AudioServer.get_driver_name(),
		"音量 %.0f dB" % Music.current_db(),
	]


func _refresh_shop_button() -> void:
	if _shop_btn == null or not GameState.SKILL_LIB_ENABLED:
		return
	# 有未花的技能点就把点数写进按钮文案。商城现在只有这一个入口，
	# 不给提示的话玩家打完一关回来根本不会想到点它。
	if GameState.skill_points > 0:
		_shop_btn.text = "商城　·　技能点 %d 可花" % GameState.skill_points
	else:
		_shop_btn.text = "商城"


func _refresh_meta_labels() -> void:
	_refresh_shop_button()
	if _coin_label != null:
		_coin_label.text = "香蕉币 %d" % GameState.coins
	var sc := _shop_col.get_node_or_null("ShopCoin") as Label
	if sc != null:
		sc.text = "技能点 %d　　香蕉币 %d　　香蕉 %d 根（局内按 Q 吃）　　已解锁 %d 张" % [
			GameState.skill_points, GameState.coins, GameState.bananas, GameState.unlocked_count()
		]
	var bb := _shop_col.get_node_or_null("ShopBottom/BuyBanana") as Button
	if bb != null:
		bb.disabled = GameState.coins < GameState.BANANA_COST
	# 「功德圆满」徽章在打完一局回到首页时要跟着亮起来
	var db := _main_col.get_node_or_null("DeedFullBadge") as Label
	if db != null:
		db.visible = GameState.deed_count() >= DeedDB.count()
	# 今日一签（v1.19）：入口按钮的文字就是"今天的状态"——
	# 还没求 / 求过但没斩下 / 已斩下。玩家不用点进去就知道今天做没做。
	if _daily_btn != null:
		_daily_btn.text = daily_entry_text()


# ================= 今日一签 =================

## 首屏入口按钮上的文字（纯拼接，不读控件状态，方便被 ui_test 直接断言）。
func daily_entry_text() -> String:
	var sign := DailyDB.sign_of(DailyDB.today_key())
	if sign.is_empty():
		return "今日一签"
	if GameState.daily_cleared_today():
		return "今日一签 · 已斩　[T]"
	if GameState.daily_started_today():
		return "今日一签 · 再求一次　[T]"
	return "今日一签 · %s　[T]" % String(sign.get("name", ""))


# ================= 修行录 =================

func _refresh_deeds() -> void:
	if _deed_entries.is_empty():
		_build_deed_list()
	_update_deed_button_labels()
	_refresh_deed_progress()
	# 收尾字幕：全部道行俱足才亮
	var fin := _deed_col.get_node_or_null("DeedFinale") as Label
	if fin != null:
		var full := GameState.deed_count() >= DeedDB.count()
		fin.visible = full
		if full:
			fin.text = "\n".join(PackedStringArray(LoreDB.deed_finale().get("lines", [])))
	if _deed_selected < 0 and not _deed_entries.is_empty():
		_on_deed_picked(0)
	else:
		_highlight_deed(_deed_selected)
		_show_deed_detail(_deed_entries[_deed_selected] if _deed_selected >= 0 else {})


func _build_deed_list() -> void:
	if _deed_list_box == null:
		return
	for c in _deed_list_box.get_children():
		c.queue_free()
	_deed_buttons.clear()
	_deed_entries = DeedDB.entries()
	var last_cat := ""
	var idx := 0
	for d in _deed_entries:
		var cat := String(d["cat"])
		if cat != last_cat:
			last_cat = cat
			var g := _mk_label("%s　%s" % [DeedDB.cat_name(cat), DeedDB.cat_hint(cat)], UITheme.FS_HINT)
			g.add_theme_color_override("font_color", DeedDB.cat_color(cat))
			_deed_list_box.add_child(g)
		var b := Button.new()
		b.custom_minimum_size = Vector2(340, 40)
		b.text = "　"
		# 保留底板：之前用 flat 去掉未选中项的底板，主题默认的深木字
		# 直接压在深绿背景上，整列只剩勾选符号看得见。
		b.add_theme_color_override("font_color", Color(0.17, 0.12, 0.07))
		b.pressed.connect(_on_deed_picked.bind(idx))
		_deed_list_box.add_child(b)
		_deed_buttons[idx] = b
		idx += 1


## 解锁状态每次开页面都要重刷：上一局刚拿到的道行必须立刻在列表里亮起来。
func _update_deed_button_labels() -> void:
	for i in _deed_buttons:
		var b := _deed_buttons[i] as Button
		if b == null or int(i) >= _deed_entries.size():
			continue
		var d: Dictionary = _deed_entries[int(i)]
		var got := GameState.has_deed(String(d["id"]))
		b.text = ("✔ " if got else "□ ") + String(d["name"]) + "　+%d" % int(d["reward"])
		# 用字色表达达成状态，不再整体压暗 modulate —— 压暗会连底板和字一起变灰，
		# 对比度反而更低。选中高亮交给 _highlight_deed。
		b.add_theme_color_override("font_color",
			Color(0.42, 0.26, 0.04) if got else Color(0.28, 0.24, 0.20))


func _refresh_deed_progress() -> void:
	var lb := _deed_col.get_node_or_null("DeedProgress") as Label
	if lb == null:
		return
	var parts: Array[String] = []
	for c in DeedDB.CATS:
		var cs := String(c)
		var got := 0
		var tot := 0
		for d in DeedDB.entries():
			if String(d["cat"]) != cs:
				continue
			tot += 1
			if GameState.has_deed(String(d["id"])):
				got += 1
		parts.append("%s %d/%d" % [DeedDB.cat_name(cs), got, tot])
	parts.append("合计 %d/%d" % [GameState.deed_count(), DeedDB.count()])
	lb.text = "　　".join(parts)


func _on_deed_picked(i: int) -> void:
	if i < 0 or i >= _deed_entries.size():
		return
	_deed_selected = i
	_highlight_deed(i)
	_show_deed_detail(_deed_entries[i])
	Sfx.play_ui()


func _highlight_deed(i: int) -> void:
	for k in _deed_buttons:
		var b := _deed_buttons[k] as Button
		if b != null:
			# 底板必须一直在（深字需要亮底），选中态只做轻微高亮
			b.flat = false
			b.modulate = Color(1.0, 0.96, 0.82) if int(k) == i else Color(1, 1, 1)


func _show_deed_detail(d: Dictionary) -> void:
	if _deed_detail_box == null:
		return
	for c in _deed_detail_box.get_children():
		c.queue_free()
	if d.is_empty():
		return
	var got := GameState.has_deed(String(d["id"]))
	var cat_col := DeedDB.cat_color(String(d["cat"]))

	var nm := _mk_label(String(d["name"]), UITheme.FS_SUB)
	nm.add_theme_color_override("font_color", cat_col)
	_deed_detail_box.add_child(nm)

	var meta := _mk_label("%s　·　%s" % [
		DeedDB.cat_name(String(d["cat"])), "已得道行" if got else "尚未达成"
	], 14)
	meta.add_theme_color_override("font_color", Color(0.70, 0.75, 0.86))
	_deed_detail_box.add_child(meta)

	var body := _mk_label(String(d["desc"]), UITheme.FS_BODY)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(460, 0)
	body.add_theme_color_override("font_color", Color(0.90, 0.93, 0.98))
	_deed_detail_box.add_child(body)

	var rw := _mk_label("达成奖励：+%d 香蕉币%s" % [
		int(d["reward"]), "（已发放）" if got else ""
	], 15)
	rw.add_theme_color_override("font_color", Color(1.0, 0.88, 0.5))
	_deed_detail_box.add_child(rw)


# ================= 入口 =================

func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			if k.keycode == KEY_ENTER and _page == "":
				_on_start()
			elif k.keycode == KEY_T and _page == "":
				# 今日一签（v1.19）：T = 签（qian 的英文 Tip？不是——T 取 "today"）。
				# 放在首屏专用，子页面里不抢键，避免在列表里打字误触。
				_on_open_daily()
			elif k.keycode == KEY_ESCAPE and _page != "":
				_on_back()


func _on_start() -> void:
	Sfx.play_ui()
	# 走常规入口 = 退出签局：不清当天成绩（那在换天时清），
	# 只把"本局是不是签局"这件事关掉，否则关卡选择里挑的关也会带上签运。
	GameState.clear_daily_run()
	get_tree().change_scene_to_file("res://level_select.tscn")
