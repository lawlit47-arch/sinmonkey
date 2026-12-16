extends CanvasLayer

## 触屏操作层（v1.10 · 掌上降妖）
##
## 为什么需要它：前九版的操作全绑在键盘上（WASD / 空格 / E / Q），
## Web 版一旦在手机或平板上打开就是**完全玩不了**——不是手感差，是没有任何入口。
## 这一层只解决"能玩"：左下浮动摇杆走位，右下三颗圆键对应冲刺 / 棍法 / 香蕉，
## 另有一颗暂停键（触屏设备没有 Esc）。
##
## 三条设计约束，对应三个容易踩的坑：
##
## 1. **键盘玩家零打扰**：默认「自动」。桌面端没有触摸事件、
##    `DisplayServer.is_touchscreen_available()` 也是假，于是整层永不出现。
##    只有真收到过 `InputEventScreenTouch`（或系统自报触摸屏）才亮。
##
## 2. **必须走原始触摸事件，不能用 Button + 鼠标模拟**。
##    Godot 默认 `emulate_mouse_from_touch` 只模拟**一个**指针：
##    左手压着摇杆时，右手按技能键那颗"第二个手指"根本不会变成鼠标事件，
##    表现就是"走起来就放不出技能"。所以这里全部自绘 + 自己管 index：
##    按下时记下 `index → 目标`，抬起只释放对应的那根手指。
##
## 3. **动作按下要留最小保持时长（HOLD_MS）**。
##    冲刺 / 棍法 / 香蕉在玩家侧全走 `is_action_just_pressed`，
##    而手机上"按下+抬起"经常落在同一帧里——那一帧结束后
##    `Input.action_press()` 立刻被 `action_release()` 抹掉，
##    玩家侧永远读不到 just_pressed，表现为"点了没反应"。
##    所以按下后至少压 HOLD_MS 再松；期间重复点击不会互相打断。
##
## 走位是唯一**连续量**：`move_vector` 由 player._read_input() 读取并叠加到键盘输入上。
## 其它三个动作一律走 InputMap，player.gd 一行没改。

## 画在局内 HUD（layer 10）之上、暂停菜单（110）之下。
## 暂停菜单与升级三选一都会把整棵树 paused 掉，本层随之隐藏，
## 所以不存在"圆键盖住弹窗"的情况。
const LAYER := 12

# ---- 几何（1280×720 基准坐标，由 canvas_items 拉伸自动适配分辨率）----
## 摇杆停靠位：左下。上半屏留给视线，下半屏是拇指自然落点。
## 实际触摸时摇杆会"贴到手指下面"（浮动摇杆），停靠位只是没按下时的提示。
const STICK_PARK := Vector2(154.0, 548.0)
const STICK_R := 84.0
const KNOB_R := 34.0
## 死区：手指轻微抖动不该让角色漂移
const DEAD_ZONE := 0.12
## 命中判定的额外宽容（触屏点击区）。视觉半径之外再多认 10px，
## 小屏上"差一点点没按到"是最挫败的体验。
const HIT_SLOP := 10.0

const BTN_BURST := Vector2(1150.0, 540.0)
const R_BURST := 56.0
const BTN_DASH := Vector2(1036.0, 606.0)
const R_SIDE := 48.0
const BTN_BANANA := Vector2(1150.0, 408.0)
const BTN_PAUSE := Vector2(976.0, 62.0)
const R_PAUSE := 46.0

## 摇杆活动区：左半屏 + 下 70%。避开顶部的波次/时间读数。
const STICK_ZONE_X := 0.45
const STICK_ZONE_Y := 0.30

## 动作键最小保持时长（毫秒）。120ms ≈ 7 帧 @60fps，
## 足够覆盖 process 与 physics_process 两条读取路径。
const HOLD_MS := 120

# ---- 配色（与 UI 皮肤同源的暖金 + 深棕）----
const C_BASE := Color(0.06, 0.08, 0.07, 0.44)
const C_BASE_ON := Color(0.10, 0.12, 0.10, 0.62)
const C_RING := Color(0.86, 0.72, 0.38, 0.62)
const C_RING_ON := Color(0.98, 0.84, 0.50, 0.95)
const C_KNOB := Color(0.94, 0.88, 0.74, 0.62)
const C_KNOB_ON := Color(1.0, 0.95, 0.82, 0.90)
const C_TEXT := Color(0.97, 0.93, 0.82, 0.95)
const C_TEXT_DIM := Color(0.80, 0.76, 0.66, 0.55)
const C_READY := Color(0.98, 0.82, 0.32, 0.95)

## 摇杆向量（-1..1，已归一化）。player._read_input() 读它。
var move_vector: Vector2 = Vector2.ZERO

## 触屏层是否正在显示。变化时发 active_changed，HUD 据此让开摇杆位置。
signal active_changed(shown: bool)
## 触屏没有 Esc：暂停键通过信号交给 main 处理（避免动态调用 _open_pause，见坑 #4）
signal pause_requested

var _canvas: Control = null
var _font: Font = null

var _active: bool = false
## 收到过真实触摸事件（或系统自报触摸屏）才可能亮起
var _touch_seen: bool = false

var _stick_id: int = -1
var _stick_origin: Vector2 = STICK_PARK
var _knob_off: Vector2 = Vector2.ZERO

## index → 目标（"player_dash" / "player_burst" / "player_banana" / "pause"）
var _owners: Dictionary = {}
## 正在被按住的动作（用于画按下态）
var _held: Dictionary = {}
## action → 允许松手的时刻（毫秒）
var _release_at: Dictionary = {}
## action → 已请求松手
var _pending_release: Dictionary = {}

var _player: Node = null
## 玩家煞意满槽值（从脚本常量表读到后缓存，见 _btn_ready）
var _will_max: float = -1.0


func _ready() -> void:
	layer = LAYER
	# 暂停时也要跑：靠 _process 把整层藏起来（暂停菜单会盖在上面）
	process_mode = Node.PROCESS_MODE_ALWAYS
	# set_setting 之后不必重启即生效
	_canvas = Control.new()
	_canvas.name = "TouchCanvas"
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_canvas)
	_canvas.draw.connect(_paint)
	_font = ThemeDB.get_default_theme().default_font
	_build_actions()


## 保证按钮对应的 InputMap 动作存在。
## 正常路径下 player 会在 _enter_tree 里注册；这里补一遍是为了
## "开局第一帧就摸屏幕"时 Input.action_press 不会因为动作不存在而报错。
func _build_actions() -> void:
	for a in ["player_dash", "player_burst", "player_banana"]:
		if not InputMap.has_action(a):
			InputMap.add_action(a)


func _process(_delta: float) -> void:
	_flush_release()
	_sync_active()
	if _active:
		_canvas.queue_redraw()


## 显示态与 _should_show 对齐。抽成函数是因为两处要用：
## 每帧巡检，以及"第一次触摸"时立刻亮起（见 _input）。
func _sync_active() -> void:
	var want := _should_show()
	if want != _active:
		_activate(want)


func _activate(on: bool) -> void:
	if on == _active:
		return
	_active = on
	_reset_all()
	_canvas.queue_redraw()
	active_changed.emit(_active)


## 三条同时满足才显示：设置允许 / 见过触摸 / 局内有活着的玩家。
## 第三条顺带解决了"主菜单与结算页不该出现摇杆"——那些界面没有 player。
func _should_show() -> bool:
	if not GameState.get_setting("touchpad"):
		return false
	if not _touch_seen and not DisplayServer.is_touchscreen_available():
		return false
	if _is_paused():
		return false
	_player = get_tree().get_first_node_in_group("player")
	if _player == null or not is_instance_valid(_player):
		return false
	# ⚠️ `bool(obj.get("x"))` 在 get 返回 null 时会抛
	# "Nonexistent 'bool' constructor"——先判类型再转，别直接套 bool()。
	var dead: Variant = _player.get("is_dead")
	if dead is bool and bool(dead):
		return false
	return true


func _is_paused() -> bool:
	var t := get_tree()
	return t != null and t.paused


func is_active() -> bool:
	return _active


# ================= 输入 =================

func _input(event: InputEvent) -> void:
	# ⚠️ 顺序要紧：先记"见过触摸"，再看是否 active。
	# 反过来的话第一次触摸会被自己挡掉，摇杆永远亮不起来。
	if event is InputEventScreenTouch:
		_touch_seen = true
		# 第一下触摸要"既唤出摇杆、又立刻生效"。
		# 只等 _process 下一帧再亮的话，玩家第一次拖摇杆是完全没反应的
		# ——看起来就像"这游戏触屏坏了"。
		if not _active and _should_show():
			_activate(true)
		if _active:
			_on_touch(event as InputEventScreenTouch)
		return
	if event is InputEventScreenDrag:
		if _active:
			_on_drag(event as InputEventScreenDrag)


func _on_touch(e: InputEventScreenTouch) -> void:
	var p := _to_canvas(e.position)
	if e.pressed:
		_begin_touch(e.index, p)
	else:
		_end_touch(e.index)


func _on_drag(e: InputEventScreenDrag) -> void:
	if e.index == _stick_id:
		_set_knob(_to_canvas(e.position) - _stick_origin)


## 按下分派：先查圆键（它们压在摇杆区之上），再查摇杆区。
func _begin_touch(index: int, p: Vector2) -> void:
	if _owners.has(index):
		return
	var action := _hit_button(p)
	if action == "pause":
		_owners[index] = "pause"
		pause_requested.emit()
		return
	if action != "":
		_owners[index] = action
		_held[action] = true
		press_action(action)
		return
	if _stick_id == -1 and p.x <= _vp().x * STICK_ZONE_X and p.y >= _vp().y * STICK_ZONE_Y:
		_stick_id = index
		_stick_origin = p
		_set_knob(Vector2.ZERO)


func _end_touch(index: int) -> void:
	if index == _stick_id:
		_stick_id = -1
		_stick_origin = STICK_PARK
		_set_knob(Vector2.ZERO)
		return
	var action := String(_owners.get(index, ""))
	if action == "":
		return
	_owners.erase(index)
	if action == "pause":
		return
	# 还有别的指头按着同一颗键就不松（两颗拇指交替按同一键的情况）
	var still := false
	for k in _owners.values():
		if String(k) == action:
			still = true
			break
	if still:
		return
	_held.erase(action)
	release_action(action)


func _hit_button(p: Vector2) -> String:
	if p.distance_to(BTN_BURST) <= R_BURST + HIT_SLOP:
		return "player_burst"
	if p.distance_to(BTN_DASH) <= R_SIDE + HIT_SLOP:
		return "player_dash"
	if p.distance_to(BTN_BANANA) <= R_SIDE + HIT_SLOP:
		return "player_banana"
	if p.distance_to(BTN_PAUSE) <= R_PAUSE + HIT_SLOP:
		return "pause"
	return ""


func _set_knob(off: Vector2) -> void:
	var maxr := STICK_R
	if off.length() > maxr:
		off = off.normalized() * maxr
	_knob_off = off
	var t := off.length() / maxr
	if t < DEAD_ZONE:
		move_vector = Vector2.ZERO
	else:
		# 死区之外重新映射到 0..1，手指微移就能走出"慢走"档
		var k := (t - DEAD_ZONE) / (1.0 - DEAD_ZONE)
		move_vector = off.normalized() * clampf(k, 0.0, 1.0)


## 屏幕坐标 → 画布坐标。
##
## **这里刻意恒等返回**，原因是一条实测出来的契约：
## `Viewport.push_input()` 的文档写得很清楚——`in_local_coords = false`（系统事件的
## 默认路径）时，引擎会先把 `position` 从窗口像素转成**视口坐标**再派发，
## 所以 `_input` 里拿到的 `e.position` 已经在 1280×720 的画布空间里了。
## 再乘一次 `get_final_transform().affine_inverse()` 就是**双重变换**：
## headless 下实测被放大到 (4000, 10920)，所有圆键都点不中。
##
## 顺带一个坑：headless 的窗口尺寸是 (0,0)，`get_final_transform()` 会退化成
## 0.05 倍的畸形缩放，任何依赖它的坐标换算在测试里都不成立。
func _to_canvas(screen_pos: Vector2) -> Vector2:
	return screen_pos


func _vp() -> Vector2:
	var vp := get_viewport()
	if vp == null:
		return Vector2(1280, 720)
	return vp.get_visible_rect().size


# ================= 动作映射 =================

## 按下：立刻 press，并登记"最早什么时候才允许松"。
func press_action(action: String) -> void:
	if not InputMap.has_action(action):
		return
	_pending_release.erase(action)
	Input.action_press(action)
	_release_at[action] = Time.get_ticks_msec() + HOLD_MS


## 松手请求：没压满 HOLD_MS 就挂起，到点在 _flush_release 里真正松开。
func release_action(action: String) -> void:
	if not InputMap.has_action(action):
		return
	var until := int(_release_at.get(action, 0))
	if Time.get_ticks_msec() < until:
		_pending_release[action] = until
	else:
		Input.action_release(action)
		_release_at.erase(action)


func _flush_release() -> void:
	if _pending_release.is_empty():
		return
	var now := Time.get_ticks_msec()
	var done: Array = []
	for a in _pending_release.keys():
		if now >= int(_pending_release[a]):
			Input.action_release(String(a))
			_release_at.erase(String(a))
			done.append(a)
	for a in done:
		_pending_release.erase(a)


## 立刻松掉所有动作并清空触摸状态。
## 两处用途：① 层被隐藏 / 玩家死亡时防止"按键卡住"；
## ② 测试里把状态推回干净值（真实设备上等 120ms 也行，但断言不该依赖时间）。
func _reset_all() -> void:
	for a in _pending_release.keys():
		if InputMap.has_action(String(a)):
			Input.action_release(String(a))
	for a in _release_at.keys():
		if InputMap.has_action(String(a)):
			Input.action_release(String(a))
	_pending_release.clear()
	_release_at.clear()
	_owners.clear()
	_held.clear()
	_stick_id = -1
	_stick_origin = STICK_PARK
	_knob_off = Vector2.ZERO
	move_vector = Vector2.ZERO


## 供测试与退出清理用：不等到点，立刻松开。
func force_release_all() -> void:
	_reset_all()


func _notification(what: int) -> void:
	# 切后台 / 失焦时系统可能吞掉抬起事件，按键会"卡住"——
	# 表现是角色一直朝一个方向跑。失焦即清空。
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT \
			or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_reset_all()


# ================= 绘制 =================

func _paint() -> void:
	if not _active:
		return
	_draw_stick()
	_draw_button(BTN_BURST, R_BURST, "player_burst", "阴丹")
	_draw_button(BTN_DASH, R_SIDE, "player_dash", "冲刺")
	_draw_button(BTN_BANANA, R_SIDE, "player_banana", "香蕉")
	_draw_button(BTN_PAUSE, R_PAUSE, "pause", "暂停")


func _draw_stick() -> void:
	var held := _stick_id != -1
	_canvas.draw_circle(_stick_origin, STICK_R, C_BASE_ON if held else C_BASE)
	_canvas.draw_arc(_stick_origin, STICK_R, 0.0, TAU, 48,
		C_RING_ON if held else C_RING, 3.0, true)
	# 十字刻度：给眼睛一个"回中"的参照
	var tick := C_RING
	for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var a: Vector2 = _stick_origin + d * (STICK_R - 10.0)
		var b: Vector2 = _stick_origin + d * (STICK_R - 3.0)
		_canvas.draw_line(a, b, tick, 2.0, true)
	_canvas.draw_circle(_stick_origin + _knob_off, KNOB_R,
		C_KNOB_ON if held else C_KNOB)


func _draw_button(center: Vector2, radius: float, action: String, label: String) -> void:
	var pressed := _held.has(action)
	var ready := _btn_ready(action)
	var base := C_BASE_ON if pressed else C_BASE
	if not ready:
		base.a *= 0.55
	_canvas.draw_circle(center, radius, base)
	var ring := C_RING_ON if pressed else (C_READY if ready and action != "pause" else C_RING)
	if not ready:
		ring.a *= 0.45
	_canvas.draw_arc(center, radius, 0.0, TAU, 40, ring, 3.0, true)
	if _font == null:
		return
	var fs := 17
	var col := C_TEXT if ready or action == "pause" else C_TEXT_DIM
	var w := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	# draw_string 的 pos 是**基线**，不是左上角：不减去 ascent 就会整块偏下
	var asc := _font.get_ascent(fs)
	var pos := Vector2(center.x - w * 0.5, center.y + asc * 0.5 - 2.0)
	_canvas.draw_string(_font, pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


## 圆键"当前可用吗"——只影响亮度与描边色，不影响能不能按。
## 刻意不做成"灰掉不可按"：手机上手感最差的就是"按了没反应还不告诉你为什么"，
## 按下去至少给个音效/动作反馈，冷却只是短暂状态。
func _btn_ready(action: String) -> bool:
	if action == "pause":
		return true
	var p := _player
	if p == null or not is_instance_valid(p):
		return true
	var will_v: Variant = p.get("will")
	if will_v == null:
		return true
	match action:
		"player_burst":
			# ⚠️ 常量的读取不能走 obj.get("CONST")——取不到（坑 #5）。
			# 只读一次并缓存，别每帧重建整张常量表。
			if _will_max <= 0.0:
				var scr: Script = p.get_script()
				if scr != null:
					var cmap: Dictionary = scr.get_script_constant_map()
					_will_max = float(cmap.get("WILL_MAX", 100.0))
			if _will_max <= 0.0:
				_will_max = 100.0
			return float(will_v) >= _will_max
		"player_dash":
			var cd: Variant = p.get("_dash_cd")
			if cd == null:
				return true
			return float(cd) <= 0.0
		"player_banana":
			return int(GameState.bananas) > 0
	return true
