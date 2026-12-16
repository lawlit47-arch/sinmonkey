## 渲染守护（Render Guard）—— autoload 单例，节点名 RenderGuard
##
## 背景：用户机器上出现过「打开只有纯灰屏、连标题菜单都没有」的问题。
## 排查结论是显卡驱动／渲染后端不兼容（gl_compatibility 出灰、forward_plus 直接崩），
## 属于环境故障而非项目逻辑错误。这类问题在没有工程师在场时几乎无法自查。
##
## 因此本脚本做两件事：
##   1. 自检：启动约 2.5 秒后采样视口像素，判断画面是否只有清屏色（＝什么都没画出来）。
##   2. 自愈：确认灰屏后，自动用下一个渲染后端重启游戏，直到真正画出内容为止。
##
## 安全约束（必须保持）：
##   - 绝不无限重启：回退链走完即停止，改为输出书面排查指引。
##   - 崩溃也能收敛：用 applied_index（磁盘）与 marker（命令行）双标记，
##     区分「本次就是该配置的首次尝试」与「上次尝试根本没成功」。
##   - 编辑器内（F5 运行）不自动重启，只报告，避免干扰开发与调试。
##   - 可通过 user://render_guard.cfg 的 auto_heal=false 彻底关闭自动重启。
## 注意：本脚本是 autoload，不能再声明与节点同名的 class_name（Godot 会报
## "Class hides an autoload singleton"），因此外部访问走动态取值，见各调用处。
extends Node

const CFG_PATH := "user://render_guard.cfg"
const SEC := "render"
const MARKER_PREFIX := "--render-guard="

## 回退链（index 0 = 项目默认配置，不传任何命令行参数）。
## 顺序由最兼容到最激进；每项都要能通过 --rendering-method / --rendering-driver 生效。
const FALLBACKS: Array[Dictionary] = [
	{"name": "GL 兼容 · ANGLE(D3D11)", "method": "gl_compatibility", "driver": "opengl3_angle"},
	{"name": "GL 兼容 · 原生 OpenGL3", "method": "gl_compatibility", "driver": "opengl3"},
	{"name": "Forward+ · Vulkan", "method": "forward_plus", "driver": "vulkan"},
	{"name": "移动端渲染器 · Vulkan", "method": "mobile", "driver": "vulkan"},
]

## 自检参数
const WARMUP := 2.5          # 启动后等待多少秒才开始采样（避开场景加载与过渡帧）
const SAMPLE_INTERVAL := 0.5  # 采样间隔
const CONFIRM_TIMES := 3      # 连续多少次判定为"空白"才触发回退（3 次 ≈ 1.5 秒）
const BLANK_THRESHOLD := 2    # 不同颜色数 <= 该值即认为"什么都没画"

var index: int = 0            # 当前生效的配置编号（0 = 项目默认）
var applied_index: int = -1   # 磁盘记录的"已下发"编号
var phase: String = "ok"      # ok | attempting | exhausted
var auto_heal: bool = true
var attempts: int = 0

# 自检运行时状态
var _watchdog_on: bool = false
var _elapsed: float = 0.0
var _sample_timer: float = 0.0
var _blank_streak: int = 0
var _last_colors: int = -1
var _status: String = "未自检"
var _overlay: CanvasLayer = null


func _ready() -> void:
	# 升级 / 暂停界面下 tree.paused 为真，诊断快捷键与自检仍需工作
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_cfg()
	set_process(false)
	call_deferred("_boot_resolve")


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	var vp := get_tree().root
	match k.keycode:
		KEY_F1:
			vp.set_input_as_handled()
			toggle_overlay()
		KEY_F2:
			vp.set_input_as_handled()
			force_next()
		KEY_F3:
			vp.set_input_as_handled()
			reset_guard()
			if _overlay != null:
				_overlay.set("force_open", true)


# ==================== 启动决策 ====================

## 决定本次启动该用什么渲染配置；必要时安排一次带参数的重启。
func _boot_resolve() -> void:
	var marker := _marker_from_cmdline()

	# 上一次下发的配置从未成功（崩溃 / 卡死 / 被强杀）→ 判定失败，前进到下一个
	if phase == "attempting" and applied_index != marker:
		attempts += 1
		index = applied_index + 1
		if index > FALLBACKS.size():
			index = 0
			phase = "exhausted"
			_status = "所有渲染后端均失败，已停止自动回退"
			_save_cfg()
			_start_watchdog(false)
			return
		phase = "attempting"

	if phase == "exhausted":
		_start_watchdog(false)
		return

	# 需要把目标配置下发到命令行
	if marker != index:
		if not auto_heal or OS.has_feature("editor"):
			# 编辑器内或用户关闭了自愈：不下发，仅记录现状
			_status = "已检测到可用回退配置，但当前未启用自动重启"
			_start_watchdog(true)
			return
		applied_index = index
		phase = "attempting"
		_save_cfg()
		_restart_with(index)
		return

	# 当前进程已经是目标配置
	if index == 0:
		_status = "使用项目默认渲染配置"
	else:
		_status = "使用回退配置 #%d：%s" % [index, _fallback_name(index)]
	_start_watchdog(true)


func _restart_with(target: int) -> void:
	if target <= 0:
		return
	var e: Dictionary = FALLBACKS[target - 1]
	var args := PackedStringArray([
		"%s%d" % [MARKER_PREFIX, target],
		"--rendering-method", String(e["method"]),
		"--rendering-driver", String(e["driver"]),
	])
	print("[RenderGuard] 画面自检未通过，正在改用「%s」重启…" % String(e["name"]))
	OS.set_restart_on_exit(true, args)
	get_tree().quit(0)


## 从命令行读取本进程实际使用的配置编号。
## 同时扫描 get_cmdline_args 与 get_cmdline_user_args：
## 不同启动方式（可执行文件 / 编辑器 / 带 -- 分隔）落点不同，只查一处会漏。
func _marker_from_cmdline() -> int:
	var pool: Array = []
	pool.append_array(OS.get_cmdline_args())
	pool.append_array(OS.get_cmdline_user_args())
	for a in pool:
		var s := String(a)
		if s.begins_with(MARKER_PREFIX):
			return int(s.substr(MARKER_PREFIX.length()))
	return 0


## headless 下视口纹理恒为 null，无法采样，必须跳过自检
func _is_headless() -> bool:
	for a in OS.get_cmdline_args():
		if String(a) == "--headless":
			return true
	return DisplayServer.get_name().to_lower().contains("headless")


func _fallback_name(i: int) -> String:
	if i <= 0 or i > FALLBACKS.size():
		return "项目默认"
	return String(FALLBACKS[i - 1]["name"])


# ==================== 空白自检 ====================

func _start_watchdog(heal_enabled: bool) -> void:
	_watchdog_on = heal_enabled and not OS.has_feature("headless")
	if not _watchdog_on:
		return
	_elapsed = 0.0
	_sample_timer = 0.0
	_blank_streak = 0
	set_process(true)


func _stop_watchdog() -> void:
	_watchdog_on = false
	set_process(false)


func _process(delta: float) -> void:
	if not _watchdog_on:
		return
	_elapsed += delta
	if _elapsed < WARMUP:
		return
	_sample_timer += delta
	if _sample_timer < SAMPLE_INTERVAL:
		return
	_sample_timer = 0.0

	var colors := _sample_color_count()
	_last_colors = colors
	if colors < 0:
		# 无法采样（headless / 未就绪），不参与判定
		return

	if colors <= BLANK_THRESHOLD:
		_blank_streak += 1
		_status = "空白帧确认 %d/%d（采样到 %d 种颜色）" % [_blank_streak, CONFIRM_TIMES, colors]
		if _blank_streak >= CONFIRM_TIMES:
			_on_blank_confirmed()
		return

	# 画面正常 → 本配置通过，固化下来并停止自检
	_blank_streak = 0
	_status = "画面正常（采样到 %d 种颜色）" % colors
	_mark_healthy()


func _mark_healthy() -> void:
	_stop_watchdog()
	if phase != "ok" or attempts != 0:
		phase = "ok"
		attempts = 0
		_save_cfg()


func _on_blank_confirmed() -> void:
	_stop_watchdog()
	if not auto_heal or OS.has_feature("editor"):
		_status = "检测到空白画面，但自动回退已关闭（编辑器模式或 auto_heal=false）"
		return
	var next := index + 1
	if next > FALLBACKS.size():
		phase = "exhausted"
		_status = "所有渲染后端均无法出图，已停止自动回退（按 F1 查看详情）"
		_save_cfg()
		_show_overlay()
		return
	_print_manual_guide()
	index = next
	applied_index = next
	phase = "attempting"
	attempts += 1
	_save_cfg()
	_show_overlay()
	_restart_with(next)


## 采样视口，统计不同颜色数量。
## 返回 -1 表示当前环境无法采样（例如 headless 下视口纹理为 null）。
func _sample_color_count() -> int:
	# 必须前置判断：headless 下 ViewportTexture 对象存在但底层 RID 为空，
	# 调用 get_image() 会让 dummy 驱动打印 "Parameter t is null" 内部错误再返回 null。
	if _is_headless():
		return -1
	var vp := get_tree().root
	if vp == null:
		return -1
	var tex := vp.get_texture()
	if tex == null:
		return -1
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		return -1
	var w: int = img.get_width()
	var h: int = img.get_height()
	if w <= 0 or h <= 0:
		return -1

	var step_x: int = maxi(1, w / 48)
	var step_y: int = maxi(1, h / 27)
	var seen: Dictionary = {}
	for y in range(0, h, step_y):
		for x in range(0, w, step_x):
			seen[img.get_pixel(x, y).to_html(false)] = true
			if seen.size() > BLANK_THRESHOLD:
				return seen.size()
	return seen.size()


# ==================== 配置持久化 ====================

func _load_cfg() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		return
	index = int(cfg.get_value(SEC, "index", 0))
	applied_index = int(cfg.get_value(SEC, "applied_index", -1))
	phase = String(cfg.get_value(SEC, "phase", "ok"))
	auto_heal = bool(cfg.get_value(SEC, "auto_heal", true))
	attempts = int(cfg.get_value(SEC, "attempts", 0))


func _save_cfg() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value(SEC, "index", index)
	cfg.set_value(SEC, "applied_index", applied_index)
	cfg.set_value(SEC, "phase", phase)
	cfg.set_value(SEC, "auto_heal", auto_heal)
	cfg.set_value(SEC, "attempts", attempts)
	var err := cfg.save(CFG_PATH)
	if err != OK:
		push_warning("[RenderGuard] 配置写入失败，错误码 %d" % err)


## 由诊断面板调用：重置守护状态，回到项目默认配置
func reset_guard() -> void:
	index = 0
	applied_index = -1
	phase = "ok"
	attempts = 0
	auto_heal = true
	_save_cfg()
	_status = "守护状态已重置，下次启动回到项目默认配置"


## 由诊断面板调用：强制切到下一个后端
func force_next() -> void:
	var next: int = index + 1
	if next > FALLBACKS.size():
		next = 0
	index = next
	applied_index = next
	phase = "attempting"
	attempts = 0
	_save_cfg()
	if next == 0:
		_status = "已安排回到项目默认配置，重启后生效"
	else:
		_status = "已安排切到「%s」，重启后生效" % _fallback_name(next)
	if OS.has_feature("editor"):
		return
	if next > 0:
		_restart_with(next)
	else:
		OS.set_restart_on_exit(true, PackedStringArray(["%s0" % MARKER_PREFIX]))
		get_tree().quit(0)


# ==================== 诊断面板 ====================

func _show_overlay() -> void:
	if _overlay != null:
		return
	var packed := load("res://ui/diag_overlay.tscn") as PackedScene
	if packed == null:
		return
	_overlay = packed.instantiate() as CanvasLayer
	add_child(_overlay)


func toggle_overlay() -> void:
	if _overlay == null:
		_show_overlay()
		if _overlay != null:
			_overlay.set("force_open", true)
		return
	if _overlay.is_inside_tree():
		var cur := bool(_overlay.get("visible_on"))
		_overlay.set("visible_on", not cur)


func report_lines() -> PackedStringArray:
	var vp: Window = get_tree().root
	# get_setting 返回 Variant，必须显式转成 String，否则推断为 Variant 会被当作错误
	var method := String(ProjectSettings.get_setting("rendering/renderer/rendering_method", "?"))
	var out := PackedStringArray()
	out.append("渲染后端：%s（配置 #%d = %s）" % [method, index, _fallback_name(index)])
	out.append("守护状态：%s" % _status)
	out.append("回退尝试次数：%d" % attempts)
	out.append("视口尺寸：%s" % (("%dx%d" % [vp.size.x, vp.size.y]) if vp != null else "?"))
	out.append("节点总数：%d" % get_tree().get_node_count())
	out.append("自动回退：%s" % ("开启" if auto_heal else "关闭"))
	return out


func _print_manual_guide() -> void:
	print("[RenderGuard] 自动回退已用尽所有后端，请手动排查：")
	print("[RenderGuard]   1) 更新显卡驱动后务必重启电脑（旧驱动未卸载会导致所有后端失败）")
	print("[RenderGuard]   2) 确认系统未禁用硬件加速")
	print("[RenderGuard]   3) 多显卡机器请指定 --gpu-index")
