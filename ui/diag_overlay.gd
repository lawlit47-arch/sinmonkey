## 诊断面板（F1）
##
## 项目此前所有验证都在 headless 下完成，实机帧率与画面表现属于"未验证项"，
## 而"看不见画面"这类问题又无法靠截图定位（本环境 headless 视口纹理恒为 null）。
## 因此做一个常驻可切换的实时面板，把渲染后端、帧率、守护状态直接摊在屏幕上，
## 用户在实机上按一下 F1 就能把关键信息读出来，无需任何外部工具。
extends CanvasLayer

## 是否显示（由 RenderGuard 通过 set() 控制）
var visible_on: bool = true
## 由守护在检测到异常时创建，强制置顶显示
var force_open: bool = false

var _label: Label = null
var _panel: PanelContainer = null
var _acc: float = 0.0
var _min_fps: float = 9999.0
var _fps_samples: int = 0


func _ready() -> void:
	layer = 120
	# 游戏暂停时（升级/暂停菜单）依然要能看诊断信息
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_apply_visibility()


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_panel.position = Vector2(12, 12)
	_panel.custom_minimum_size = Vector2(430, 0)
	root.add_child(_panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.05, 0.08, 0.82)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	_panel.add_theme_stylebox_override("panel", style)

	_label = Label.new()
	_label.add_theme_font_size_override("font_size", UITheme.FS_HINT)
	_label.add_theme_color_override("font_color", Color(0.82, 0.95, 0.86))
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_label.add_theme_constant_override("shadow_offset_y", 1)
	_panel.add_child(_label)


func _apply_visibility() -> void:
	if _panel != null:
		_panel.visible = visible_on or force_open


func _process(delta: float) -> void:
	_acc += delta
	if _acc < 0.2:
		return
	_acc = 0.0
	_refresh()


func _refresh() -> void:
	if _label == null:
		return
	_apply_visibility()
	if not visible_on and not force_open:
		return

	var fps := Engine.get_frames_per_second()
	if _fps_samples > 3 and fps > 0.0:
		_min_fps = minf(_min_fps, float(fps))
	_fps_samples += 1

	var lines: PackedStringArray = PackedStringArray()
	lines.append("── 诊断面板  F1 显示/隐藏 ──")
	lines.append("FPS：%d　最低：%s　帧耗时：%.2f ms" % [
		int(fps),
		("%d" % int(_min_fps)) if _min_fps < 9999.0 else "--",
		(1000.0 / float(fps)) if fps > 0.0 else 0.0,
	])
	lines.append("显卡：%s" % RenderingServer.get_video_adapter_name())

	var guard := get_node_or_null("/root/RenderGuard")
	if guard != null:
		for l in guard.report_lines():
			lines.append(String(l))

	var scn := get_tree().current_scene
	lines.append("当前场景：%s" % (scn.name if scn != null else "?"))
	lines.append("活跃敌人：%d" % Enemy.get_active().size())

	var p := _find_player()
	if p != null:
		lines.append("玩家：HP %.0f/%.0f　Lv.%d　击杀 %d" % [
			float(p.health), float(p.max_health), int(p.level), int(p.kill_count)
		])
		lines.append("煞意：%.0f/%.0f" % [float(p.will), float(p.WILL_MAX)])

	lines.append("F2 切换渲染后端　F3 重置守护")
	_label.text = "\n".join(lines)


func _find_player() -> Node:
	var scn := get_tree().current_scene
	if scn == null:
		return null
	for c in scn.get_children():
		if is_instance_of(c, Player):
			return c
	return null
