extends Node

## 全局 UI 皮肤（v1.2）
##
## 之前所有界面都是 Godot 默认控件：灰方块按钮、系统字体、没有面板底板——
## 玩家的第一印象是"这是个没做完的原型"。这一次把皮肤做成**一个主题**：
## 改一处，主菜单 / 商城 / 结算页 / 选关页 / 图鉴 / 修行录全部跟着变。
##
## 素材来源：Kenney《UI Pack - Adventure》Double（2×）版本，CC0。
## 四态与配色变体由 _ui_prep.py 按固定规则从同一张底图生成，保证同源
## （同一个圆角、同一条描边），不会出现"四张图各画各的"。
##
## 为什么用 ThemeDB 的默认主题而不是给每个界面塞 theme：
## 所有界面都是代码现场构建的，逐个设 theme 会漏；默认主题改一次全覆盖。
##
## ⚠️ 九宫格边界一律写**具名值**（left/top/right/bottom）。
## Godot 的 patch_margin_* 是左上右下，Unity 的 Border 是左下右上，Cocos 是左右上下——
## 写成位置序列必然接反，写成具名值才能跨引擎复核。
const UI_DIR := "res://assets/ui/"

## 按钮与面板：圆角弧 5px + 描边 3px → 统一 8px
const PATCH_BUTTON := 8
## 进度条：竖条转横条后，左右两端是半径 16 的半圆帽，上下只有 8
const PATCH_BAR_LR := 16
const PATCH_BAR_TB := 8

## 字号阶梯（px）：标题 34 / 副标题 22 / 正文 16 / 辅助 13 / 数值 18
## v1.11 归并完成：全项目页面字号统一走这 5 个常量，改一处全局生效。
## 两个**文档化的例外**（不入阶梯）：
##   1. 主菜单 SINMONKEY 品牌主标 66px（start_screen.gd，视觉锚点，缩到 34 会塌）；
##   2. HUD 兵器格微字 9/10/12px（hud.gd，46px 格子内 13px 会互相挤压串行）。
## 行高统一 1.4 倍；按钮最小点击区 88×88 触屏下限，桌面端用 52 高也够，
## 但视觉尺寸和点击区要分开——custom_minimum_size 已经在各界面设好。
const FS_TITLE := 34
const FS_SUB := 22
const FS_BODY := 16
const FS_HINT := 13
const FS_NUM := 18

## 配色：暖羊皮纸 + 深棕木，配合"西游记/神话"的调子，
## 不用 Kenney 那套蓝色扁平 UI（那是科幻/现代题材的）。
const C_TEXT := Color(0.96, 0.91, 0.79)     # 正文：暖白（深色底板上的字）
const C_TEXT_DIM := Color(0.74, 0.68, 0.57) # 辅助：暗一档
const C_TEXT_OFF := Color(0.55, 0.51, 0.44) # 禁用
const C_ACCENT := Color(0.94, 0.78, 0.35)   # 强调：金

## 按钮上的字必须是**深色**——这一点是量出来的，不是感觉：
## Kenney 的 button_brown 面板中心实测亮度 242/255（近白羊皮纸），
## 上面压暖白字等于白底白字。四个按钮态的面亮度分别是
## 常态 242 / 悬停 255 / 按下 168 / 禁用 205，全部 >140，所以全部用深字。
## 只有红色危险按钮（面亮度 127）例外，它用浅字。
const C_ON_BUTTON := Color(0.17, 0.12, 0.07)      # 按钮字：深木
const C_ON_BUTTON_HOVER := Color(0.36, 0.12, 0.05) # 悬停：暗红棕
const C_ON_BUTTON_OFF := Color(0.45, 0.42, 0.38)   # 禁用：灰棕


func _ready() -> void:
	var theme := ThemeDB.get_default_theme()
	var btn := _box("btn_normal.png", PATCH_BUTTON)
	var btn_h := _box("btn_hover.png", PATCH_BUTTON)
	var btn_p := _box("btn_pressed.png", PATCH_BUTTON)
	var btn_d := _box("btn_disabled.png", PATCH_BUTTON)
	var pri := _box("btn_primary_normal.png", PATCH_BUTTON)
	var pri_h := _box("btn_primary_hover.png", PATCH_BUTTON)
	var pri_p := _box("btn_primary_pressed.png", PATCH_BUTTON)
	var dgr := _box("btn_danger_normal.png", PATCH_BUTTON)
	var dgr_h := _box("btn_danger_hover.png", PATCH_BUTTON)
	var dgr_p := _box("btn_danger_pressed.png", PATCH_BUTTON)

	# ---- Button ----
	theme.set_stylebox("normal", "Button", btn)
	theme.set_stylebox("hover", "Button", btn_h)
	theme.set_stylebox("pressed", "Button", btn_p)
	theme.set_stylebox("disabled", "Button", btn_d)
	theme.set_stylebox("focus", "Button", btn_h)
	theme.set_color("font_color", "Button", C_ON_BUTTON)
	theme.set_color("font_hover_color", "Button", C_ON_BUTTON_HOVER)
	theme.set_color("font_pressed_color", "Button", C_ON_BUTTON_HOVER)
	theme.set_color("font_disabled_color", "Button", C_ON_BUTTON_OFF)
	theme.set_font_size("font_size", "Button", FS_BODY)
	# 9-slice 的纹理自带描边，内容要往里让一点，否则文字压在框线上
	theme.set_constant("h_separation", "Button", 8)

	# ---- 主行动按钮（开始游戏等）：用浅色底板区分层级 ----
	theme.set_stylebox("normal", "PrimaryButton", pri)
	theme.set_stylebox("hover", "PrimaryButton", pri_h)
	theme.set_stylebox("pressed", "PrimaryButton", pri_p)
	theme.set_stylebox("disabled", "PrimaryButton", btn_d)
	theme.set_stylebox("focus", "PrimaryButton", pri_h)
	# 主按钮面是亮金色（亮度 245），同样必须用深字
	theme.set_color("font_color", "PrimaryButton", C_ON_BUTTON)
	theme.set_color("font_hover_color", "PrimaryButton", C_ON_BUTTON_HOVER)
	theme.set_color("font_pressed_color", "PrimaryButton", C_ON_BUTTON_HOVER)
	theme.set_color("font_disabled_color", "PrimaryButton", C_ON_BUTTON_OFF)
	theme.set_font_size("font_size", "PrimaryButton", FS_SUB)

	# ---- 危险操作（清空存档）----
	theme.set_stylebox("normal", "DangerButton", dgr)
	theme.set_stylebox("hover", "DangerButton", dgr_h)
	theme.set_stylebox("pressed", "DangerButton", dgr_p)
	theme.set_stylebox("disabled", "DangerButton", btn_d)
	theme.set_stylebox("focus", "DangerButton", dgr_h)
	# 红色危险按钮面亮度 127，是全套里唯一需要浅字的按钮
	theme.set_color("font_color", "DangerButton", Color(1.0, 0.94, 0.90))
	theme.set_color("font_hover_color", "DangerButton", Color(1.0, 0.98, 0.94))
	theme.set_color("font_disabled_color", "DangerButton", Color(0.72, 0.66, 0.62))
	theme.set_font_size("font_size", "DangerButton", FS_BODY)

	# ---- Panel / PanelContainer：给整页一块底板 ----
	var panel := _box("panel_dark.png", PATCH_BUTTON)
	theme.set_stylebox("panel", "Panel", panel)
	theme.set_stylebox("panel", "PanelContainer", panel)

	# ---- ProgressBar（生命 / 经验 / 煞意）----
	var bar_bg := _box("bar_bg.png", PATCH_BAR_LR, PATCH_BAR_TB)
	theme.set_stylebox("background", "ProgressBar", bar_bg)
	theme.set_stylebox("fill", "ProgressBar", _box("bar_red.png", PATCH_BAR_LR, PATCH_BAR_TB))
	# 经验条用蓝色、煞意条用金色：这两个用变体类型名区分
	theme.set_stylebox("background", "XpBar", bar_bg)
	theme.set_stylebox("fill", "XpBar", _box("bar_blue.png", PATCH_BAR_LR, PATCH_BAR_TB))
	theme.set_stylebox("background", "WillBar", bar_bg)
	theme.set_stylebox("fill", "WillBar", _box("bar_gold.png", PATCH_BAR_LR, PATCH_BAR_TB))

	# ---- 标题横幅：主菜单游戏名用 ----
	# 左右留 48 是为了保住帘幕两端的垂坠造型，上下只需 8（横幅两边是直边）。
	theme.set_stylebox("panel", "TitleBanner", _box("title_banner.png", 48, 8))

	# ---- 滚动条 ----
	# 默认浅灰滚动条在深绿底 / 橙棕面板上都像一根突兀的竖线。
	# 轨道压成半透明暗色、滑块换成暖金细条，和整套羊皮纸+深棕木皮肤同源。
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.10, 0.12, 0.10, 0.22)
	var grabber := StyleBoxFlat.new()
	grabber.bg_color = Color(0.86, 0.72, 0.38, 0.62)
	grabber.set_corner_radius_all(3)
	var grabber_hi := StyleBoxFlat.new()
	grabber_hi.bg_color = Color(0.98, 0.84, 0.50, 0.88)
	grabber_hi.set_corner_radius_all(3)
	for bar in ["VScrollBar", "HScrollBar"]:
		theme.set_stylebox("scroll", bar, track)
		theme.set_stylebox("scroll_focus", bar, track)
		theme.set_stylebox("grabber", bar, grabber)
		theme.set_stylebox("grabber_highlight", bar, grabber_hi)
		theme.set_stylebox("grabber_pressed", bar, grabber_hi)

	# ---- Label / 通用文字 ----
	theme.set_color("font_color", "Label", C_TEXT)
	theme.set_font_size("font_size", "Label", FS_BODY)
	theme.set_color("font_color", "LineEdit", C_TEXT)

	# ---- CheckBox / Slider：沿用同一套底板，避免一半新皮一半旧皮 ----
	theme.set_stylebox("normal", "CheckBox", btn)
	theme.set_stylebox("hover", "CheckBox", btn_h)
	theme.set_stylebox("pressed", "CheckBox", btn_p)
	theme.set_stylebox("disabled", "CheckBox", btn_d)

	print("[UITheme] 已应用全局皮肤（Kenney UI Pack - Adventure / CC0）")

	# ---- 滚动条自动隐藏（v1.9，UI 规格待定项）----
	# 静止 1.2 秒后淡出，滚动或悬停立刻亮回。全局 node_added 接线：
	# 任何界面里 new 出来的 ScrollContainer 都自动生效，新页面零成本接入。
	get_tree().node_added.connect(_on_node_added)


const SB_IDLE_SEC := 1.2   # 静止多久后开始淡出
const SB_FADE_SEC := 0.25  # 淡出时长


func _on_node_added(n: Node) -> void:
	if n is ScrollContainer:
		_wire_autohide.call_deferred(n as ScrollContainer)
	elif n is ScrollBar:
		_wire_bar.call_deferred(n as ScrollBar)


func _wire_autohide(sc: ScrollContainer) -> void:
	if not is_instance_valid(sc):
		return
	# ⚠️ 4.6 的 ScrollContainer 没有 get_v_scrollbar() 可调（引擎报 Nonexistent
	# function），滚动条用子节点查找最稳。内部命名带 @ 前缀，按类型找。
	for c in sc.find_children("*", "ScrollBar", true, false):
		_wire_bar(c as ScrollBar)


func _wire_bar(sb: ScrollBar) -> void:
	if sb == null or not is_instance_valid(sb) or sb.has_meta("sb_autohide"):
		return
	sb.set_meta("sb_autohide", true)
	sb.modulate.a = 0.0
	sb.value_changed.connect(_sb_touched.bind(sb))
	sb.mouse_entered.connect(_sb_show.bind(sb))
	sb.mouse_exited.connect(_sb_idle.bind(sb))


func _sb_touched(_value: float, sb: ScrollBar) -> void:
	_sb_show(sb)
	# ⚠️ 4.6 的 VScrollBar 没有 is_hovered()（引擎报 Nonexistent function），
	# 用几何判断代替：鼠标还压在条上就不计时
	var mp := sb.get_global_mouse_position()
	if not sb.get_global_rect().has_point(mp):
		_sb_idle(sb)


func _sb_show(sb: ScrollBar) -> void:
	if not is_instance_valid(sb):
		return
	var tw: Tween = null
	if sb.has_meta("sb_tween"):
		tw = sb.get_meta("sb_tween") as Tween
	if tw != null and tw.is_valid():
		tw.kill()
	sb.modulate.a = 1.0


func _sb_idle(sb: ScrollBar) -> void:
	if not is_instance_valid(sb):
		return
	var tw: Tween = null
	if sb.has_meta("sb_tween"):
		tw = sb.get_meta("sb_tween") as Tween
	if tw != null and tw.is_valid():
		tw.kill()
	tw = sb.create_tween()
	sb.set_meta("sb_tween", tw)
	tw.tween_interval(SB_IDLE_SEC)
	tw.tween_property(sb, "modulate:a", 0.0, SB_FADE_SEC)


## 从九宫格贴图生成一个 StyleBoxTexture。
## 边界给具名值：按钮四边同值；进度条左右是半圆帽，比上下大。
func _box(name: String, margin: int, margin_tb: int = -1) -> StyleBoxTexture:
	var path := UI_DIR + name
	var tex := load(path) as Texture2D
	if tex == null:
		push_warning("[UITheme] 缺少贴图: " + path)
		return null
	# ⚠️ patch_margin_* 在 Godot 4 是 float：传 int 不会报错在编译期，
	# 但运行时会打一行 "Invalid assignment" 然后整块样式失效（按钮变回默认灰方块）。
	var m := float(margin)
	var mt := float(margin_tb if margin_tb > 0 else margin)
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.texture_margin_left = m
	sb.texture_margin_right = m
	sb.texture_margin_top = mt
	sb.texture_margin_bottom = mt
	# 文字/内容往里让：贴图的描边不该被内容压住
	sb.content_margin_left = m
	sb.content_margin_right = m
	sb.content_margin_top = maxf(4.0, mt * 0.5)
	sb.content_margin_bottom = maxf(4.0, mt * 0.5)
	return sb
