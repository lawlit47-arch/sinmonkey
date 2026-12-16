## 共享特效池：火花 + 伤害飘字
##
## 高频特效（命中、死亡、爆炸）如果每次 new 节点会明显掉帧，
## 这里用固定容量对象池复用节点，暂停时通过 PROCESS_MODE_INHERIT 自动停住。
class_name EffectPool
extends Node2D

const MAX_SPARKS: int = 220
const MAX_TEXTS: int = 44
const DRAG: float = 420.0

# ---------------- pixelfx 序列帧（MIT）----------------
##
## 来源：github.com/patch-gg/pixelfx —— 244 个**代码生成**的像素特效。
## 用 tools/render.mjs --sheet --no-actor 导出透明精灵表，再由根目录
## _pixelfx_bake.py 裁成前 N 帧、统一 8 列，落到 assets/fx/。
##
## 不用 AnimatedSprite2D / SpriteFrames：这里本来就是对象池，
## Sprite2D 的 hframes/vframes + frame 切换最省，一次换帧只改一个 int，
## 不会每次命中都 new 节点或重建 SpriteFrames。
## off 是把贴图里的 pivot 锚点对齐到节点的偏移（Sprite2D.offset）：
## 导出 JSON 的 pivot 才是「撞击点」，直接用贴图中心会让火花飘到一边。
const FX_COLS: int = 8
const FX_FPS: float = 30.0
## 14 种特效可能同时在场（命中 + 暴击 + 死亡 + 拾取 + 大招…），池给 48。
const MAX_FX: int = 48
const FX_SHEETS: Dictionary = {
	# scale 的口径：煞卒视觉高约 50px，特效主体取它的 1.5~2 倍（70~130px）。
	# 第一版按 0.45~0.7 试过，实机 1280 宽屏下只有 40px，几乎看不见。
	# ---- 第一轮：战斗高频反馈 ----
	"hit":    {"frames": 16, "off": [-24.0, 24.0], "scale": 0.80},
	"crit":   {"frames": 28, "off": [-24.0, 38.0], "scale": 0.70},
	"death":  {"frames": 30, "off": [0.0, 34.0],   "scale": 0.90},
	"pickup": {"frames": 30, "off": [0.0, 40.0],   "scale": 0.70},
	"burst":  {"frames": 30, "off": [0.0, 0.0],    "scale": 1.20},
	# ---- 第二轮：剩下的玩法时刻 ----
	"dash":   {"frames": 20, "off": [0.0, 32.0],   "scale": 0.80},
	"wave":   {"frames": 24, "off": [0.0, 56.0],   "scale": 0.90},
	"heal":   {"frames": 24, "off": [0.0, 40.0],   "scale": 1.00},
	"bloom":  {"frames": 20, "off": [0.0, 36.0],   "scale": 0.70},
	"bolt":   {"frames": 18, "off": [0.0, 96.0],   "scale": 0.80},
	"elite":  {"frames": 24, "off": [0.0, 36.0],   "scale": 0.90},
	"slow":   {"frames": 20, "off": [0.0, 22.0],   "scale": 1.00},
	"dot":    {"frames": 20, "off": [0.0, 30.0],   "scale": 1.00},
	"shield": {"frames": 20, "off": [0.0, 26.0],   "scale": 1.00},
	# ---- 第三轮：按关卡色系补的三组 ----
	"slash":   {"frames": 22, "off": [0.0, 32.0],   "scale": 0.75},
	"pow":     {"frames": 24, "off": [0.0, 0.0],    "scale": 0.70},
	"thorn":   {"frames": 24, "off": [-68.0, 32.0], "scale": 0.70},
	"nova":    {"frames": 20, "off": [0.0, 54.0],   "scale": 0.70},
	"eclipse": {"frames": 26, "off": [0.0, 0.0],    "scale": 0.85},
	"void":    {"frames": 24, "off": [0.0, 70.0],   "scale": 0.80},
	"smite":   {"frames": 22, "off": [0.0, 60.0],   "scale": 0.70},
}

var _sparks: Array[ColorRect] = []
var _velocities: Array[Vector2] = []
var _lifetimes: Array[float] = []
var _max_lifetimes: Array[float] = []
var _active: Array[bool] = []
var _next_slot: int = 0

var _labels: Array[Label] = []
var _label_vel: Array[Vector2] = []
var _label_life: Array[float] = []
var _label_max: Array[float] = []
var _label_active: Array[bool] = []
var _next_label: int = 0

var _fx_sprites: Array[Sprite2D] = []
var _fx_cfg: Array[Dictionary] = []
var _fx_t: Array[float] = []
var _fx_active: Array[bool] = []
var _fx_next: int = 0
var _fx_tex: Dictionary = {}

## 空闲早退标记（v1.23「静水微澜」）：池里曾有任意特效活动时置 true，_process 遍历后
## 若三类槽位全空则清回 false；无特效时跳过 312 个槽位的空遍历。任何 spawn 入口都会重新置脏。
var _dirty: bool = false
var _tick_count: int = 0  # 测试接口：实际执行槽位遍历的帧数（早退帧不计），验证空闲早退生效


func _enter_tree() -> void:
	add_to_group("effect_pool")


func _ready() -> void:
	for _i in range(MAX_SPARKS):
		var spark := ColorRect.new()
		spark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		spark.z_index = 12
		spark.visible = false
		add_child(spark)
		_sparks.append(spark)
		_velocities.append(Vector2.ZERO)
		_lifetimes.append(0.0)
		_max_lifetimes.append(0.0)
		_active.append(false)

	for _j in range(MAX_TEXTS):
		var lb := Label.new()
		lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lb.z_index = 30
		lb.visible = false
		lb.add_theme_font_size_override("font_size", 16)
		lb.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
		lb.add_theme_constant_override("shadow_offset_x", 2)
		lb.add_theme_constant_override("shadow_offset_y", 2)
		add_child(lb)
		_labels.append(lb)
		_label_vel.append(Vector2.ZERO)
		_label_life.append(0.0)
		_label_max.append(0.0)
		_label_active.append(false)

	# 序列帧池：像素风必须最近邻，否则放大后糊成一片
	for _k in range(MAX_FX):
		var s := Sprite2D.new()
		s.centered = true
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		s.z_index = 14
		s.visible = false
		add_child(s)
		_fx_sprites.append(s)
		_fx_cfg.append({})
		_fx_t.append(0.0)
		_fx_active.append(false)


# ---------------- 火花 ----------------

func spawn_burst(position: Vector2, color: Color, count: int, speed: float, duration: float) -> void:
	for _i in range(count):
		var slot := _acquire_slot()
		if slot < 0:
			return
		var spark := _sparks[slot]
		var size := randf_range(2.0, 5.0)
		spark.size = Vector2(size, size)
		spark.position = position - spark.size / 2.0
		spark.color = color
		spark.modulate = Color.WHITE
		spark.visible = true
		_velocities[slot] = Vector2.from_angle(randf() * TAU) * randf_range(speed * 0.5, speed)
		_lifetimes[slot] = duration
		_max_lifetimes[slot] = duration
		_active[slot] = true
		_dirty = true


# ---------------- 飘字 ----------------

func spawn_text(position: Vector2, text: String, color: Color) -> void:
	var slot := _acquire_label()
	if slot < 0:
		return
	var lb := _labels[slot]
	lb.text = text
	lb.modulate = color
	lb.position = position + Vector2(randf_range(-8, 8), randf_range(-6, 6))
	lb.visible = true
	_label_vel[slot] = Vector2(randf_range(-20, 20), -70.0)
	_label_life[slot] = 0.65
	_label_max[slot] = 0.65
	_label_active[slot] = true
	_dirty = true


func _process(delta: float) -> void:
	# 空闲早退：没有任何活跃特效时，三类槽位（220+44+48）全空，无需每帧空遍历。
	if not _dirty:
		return
	_tick_count += 1
	var any_live := false

	for i in range(MAX_SPARKS):
		if not _active[i]:
			continue
		_lifetimes[i] -= delta
		if _lifetimes[i] <= 0.0:
			_active[i] = false
			_sparks[i].visible = false
			continue
		any_live = true
		var spark := _sparks[i]
		spark.position += _velocities[i] * delta
		_velocities[i] = _velocities[i].move_toward(Vector2.ZERO, DRAG * delta)
		spark.modulate.a = clampf(_lifetimes[i] / _max_lifetimes[i], 0.0, 1.0)

	for j in range(MAX_TEXTS):
		if not _label_active[j]:
			continue
		_label_life[j] -= delta
		if _label_life[j] <= 0.0:
			_label_active[j] = false
			_labels[j].visible = false
			continue
		any_live = true
		var lb := _labels[j]
		lb.position += _label_vel[j] * delta
		_label_vel[j].y += 40.0 * delta
		lb.modulate.a = clampf(_label_life[j] / _label_max[j], 0.0, 1.0)

	for k in range(MAX_FX):
		if not _fx_active[k]:
			continue
		_fx_t[k] += delta
		var idx := int(_fx_t[k] * FX_FPS)
		if idx >= int(_fx_cfg[k]["frames"]):
			_fx_active[k] = false
			_fx_sprites[k].visible = false
			continue
		any_live = true
		_fx_sprites[k].frame = idx

	# 一轮过后没有任何存活槽位 → 清除标记，后续帧直接早退，直到下一次 spawn 置脏。
	_dirty = any_live


# ---------------- pixelfx 序列帧 ----------------

## 播放一张精灵表动画。key 见 FX_SHEETS；池满时直接丢弃，绝不退化成 new 节点。
func spawn_fx(key: String, pos: Vector2, scale_mult: float = 1.0,
		tint: Color = Color.WHITE) -> void:
	var cfg: Dictionary = FX_SHEETS.get(key, {})
	if cfg.is_empty():
		return
	var tex := _fx_texture(key)
	if tex == null:
		return
	var slot := _acquire_fx()
	if slot < 0:
		return
	var s := _fx_sprites[slot]
	s.texture = tex
	s.hframes = FX_COLS
	s.vframes = int(ceil(float(cfg["frames"]) / float(FX_COLS)))
	s.frame = 0
	s.offset = Vector2(float(cfg["off"][0]), float(cfg["off"][1]))
	var sc := float(cfg["scale"]) * scale_mult
	s.scale = Vector2(sc, sc)
	s.modulate = tint
	s.global_position = pos
	s.visible = true
	_fx_cfg[slot] = cfg
	_fx_t[slot] = 0.0
	_fx_active[slot] = true
	_dirty = true


func _fx_texture(key: String) -> Texture2D:
	if _fx_tex.has(key):
		return _fx_tex[key] as Texture2D
	var path := "res://assets/fx/%s.png" % key
	if not ResourceLoader.exists(path):
		return null
	var tex := load(path) as Texture2D
	_fx_tex[key] = tex
	return tex


func _acquire_fx() -> int:
	for i in range(MAX_FX):
		var slot := (_fx_next + i) % MAX_FX
		if not _fx_active[slot]:
			_fx_next = (slot + 1) % MAX_FX
			return slot
	return -1


func _acquire_slot() -> int:
	for i in range(MAX_SPARKS):
		var slot := (_next_slot + i) % MAX_SPARKS
		if not _active[slot]:
			_next_slot = (slot + 1) % MAX_SPARKS
			return slot
	return -1


func _acquire_label() -> int:
	for i in range(MAX_TEXTS):
		var slot := (_next_label + i) % MAX_TEXTS
		if not _label_active[slot]:
			_next_label = (slot + 1) % MAX_TEXTS
			return slot
	return -1


# ---------------- 测试接口（v1.23「静水微澜」性能守卫）----------------

## 返回实际执行槽位遍历的帧数（早退帧不计）。
func tick_count() -> int:
	return _tick_count


## 当前是否有活跃特效（dirty 标记状态）。
func is_dirty() -> bool:
	return _dirty


## 测试用：清空所有槽位并复位计数（不经过 spawn，直接归零以构造"全空"场景）。
func reset_for_test() -> void:
	for i in range(MAX_SPARKS):
		_active[i] = false
		_sparks[i].visible = false
	for j in range(MAX_TEXTS):
		_label_active[j] = false
		_labels[j].visible = false
	for k in range(MAX_FX):
		_fx_active[k] = false
		_fx_sprites[k].visible = false
	_dirty = false
	_tick_count = 0
