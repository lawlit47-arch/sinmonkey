## 主页主视觉（v1.8）—— 程序化「深绿林间」背景
##
## 替换 v1.7 的纯渐变占位（当时注释写明"真背景图还没到位"）。
## 不引外部素材、不花积分：所有层次都用引擎绘制（渐变多边形 / 剪影 / 发光点），
## 且用固定随机种子，任何机器上截图完全一致，方便回归对照。
##
## 层次（后 → 前，同一个 _draw 里按顺序画）：
##   1. 纵向渐变底（树冠透光 → 谷底深暗）
##   2. 远景树冠剪影（两层，亮一档 + 暗一档，波峰错开）
##   3. 天光光柱（左上/右上斜切下来，alpha 随时间缓慢呼吸）
##   4. 近景树干（锥形剪影 + 分枝，避开正中央标题区）
##   5. 地面雾（底部 alpha 渐变带）
##   6. 萤火（发光点，漂移 + 闪烁）与落叶（缓落 + 摆动）
##   7. 四角压暗（径向 vignette，保证边缘文字/按钮对比度）
##
## ⚠️ 整节点每帧 queue_redraw 重画。多边形总数 < 60，实测开销可忽略；
## 若将来加层导致 Web 端掉帧，把静态层拆成子 Node2D 只画一次即可（先不做）。
extends Node2D

const W := 1280.0
const H := 720.0
## 固定种子：确定性生成，截图/回归可复现。改动会推翻主页对照截图。
const SEED := 20261110

## 调色板：全部压在「深绿 + 暖黄」域内，与 Kenney 暖木 UI 同调。
const COL_TOP := Color(0.13, 0.27, 0.16)      # 树冠透光
const COL_MID := Color(0.06, 0.14, 0.10)      # 林中
const COL_BOT := Color(0.02, 0.05, 0.04)      # 谷底
const COL_CANOPY_FAR := Color(0.045, 0.11, 0.075)
const COL_CANOPY_NEAR := Color(0.03, 0.075, 0.05)
const COL_TRUNK := Color(0.018, 0.05, 0.035)
const COL_SHAFT := Color(0.72, 0.92, 0.45)    # 天光，暖黄绿
const COL_FIREFLY := Color(0.95, 0.88, 0.40)
const COL_LEAF := Color(0.20, 0.38, 0.16)

var _time := 0.0
## 发光点贴图 / vignette / 底渐变只生成一次，_draw 里反复用
var _glow_tex: Texture2D = null
var _vignette_tex: Texture2D = null
var _bg_tex: Texture2D = null

## 萤火：出生点 / 漂移半径 / 相位 / 闪烁频率
var _fireflies: Array[Dictionary] = []
## 落叶：x / 下落速度 / 摆动相位 / 旋转速度
var _leaves: Array[Dictionary] = []


func _ready() -> void:
	_glow_tex = _mk_radial_tex(Color(1, 1, 1, 1), Color(1, 1, 1, 0), 64)
	# vignette：中心全透明 → 边缘深暗。径向 from/to 决定半径，四角超出半径取末端色。
	_vignette_tex = _mk_radial_tex(Color(0, 0, 0, 0), Color(0.0, 0.02, 0.01, 0.55), 256)
	# 底渐变：三档色（树冠透光 / 林中 / 谷底），一次插值到位不断层
	var bg_grad := Gradient.new()
	bg_grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	bg_grad.colors = PackedColorArray([COL_TOP, COL_MID, COL_BOT])
	var bg := GradientTexture2D.new()
	bg.gradient = bg_grad
	bg.width = 32
	bg.height = 256
	bg.fill_from = Vector2(0.5, 0.0)
	bg.fill_to = Vector2(0.5, 1.0)
	_bg_tex = bg
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	for _i in 16:
		_fireflies.append({
			"ox": rng.randf_range(60, W - 60),
			"oy": rng.randf_range(H * 0.30, H - 60),
			"rx": rng.randf_range(20, 70),
			"ry": rng.randf_range(10, 36),
			"ph": rng.randf_range(0.0, TAU),
			"sp": rng.randf_range(0.25, 0.6),
			"tw": rng.randf_range(0.8, 2.2),
			"r": rng.randf_range(2.0, 4.0),
		})
	for _i in 9:
		_leaves.append({
			"x0": rng.randf_range(40, W - 40),
			"y0": rng.randf_range(-80, H * 0.5),
			"vy": rng.randf_range(14.0, 30.0),
			"ph": rng.randf_range(0.0, TAU),
			"amp": rng.randf_range(14.0, 34.0),
			"rot": rng.randf_range(0.6, 1.6),
			"s": rng.randf_range(4.0, 7.0),
		})


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	_draw_gradient()
	_draw_canopy_layers()
	_draw_shafts()
	_draw_trunks()
	_draw_mist()
	_draw_fireflies()
	_draw_leaves()
	# vignette 最后画，压住所有层的四角
	draw_texture_rect(_vignette_tex, Rect2(0, 0, W, H), false)


# ---------------------------------------------------------------- 层次实现

func _draw_gradient() -> void:
	# 三档色纵向渐变底（树冠透光 → 林中 → 谷底），放大铺满全屏
	draw_texture_rect(_bg_tex, Rect2(-8, -8, W + 16, H + 16), false)


## 远景树冠：两层波峰剪影。波峰用「每 80px 一个随机高度 + 余弦插值」的伪噪声。
func _draw_canopy_layers() -> void:
	draw_polygon(_canopy_shape(150.0, 46.0, 80.0, SEED + 11), _flat(COL_CANOPY_FAR))
	draw_polygon(_canopy_shape(78.0, 40.0, 64.0, SEED + 23), _flat(COL_CANOPY_NEAR))
	# 顶缘再压一排团簇圆，遮住波峰上沿的生硬感
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 31
	for i in 12:
		var cx := -30.0 + float(i) * (W + 60.0) / 11.0
		var cy := rng.randf_range(-14.0, 30.0)
		var r := rng.randf_range(42.0, 74.0)
		draw_circle(Vector2(cx, cy), r, COL_CANOPY_NEAR)


## 生成「从波峰曲线填到屏底」的闭合多边形。seed 参数让两层波形错开。
func _canopy_shape(base_y: float, variance: float, step: float, seed_v: int) -> PackedVector2Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var n := int(W / step) + 2
	var ys: Array[float] = []
	for i in n:
		ys.append(base_y + rng.randf_range(-variance, variance))
	var pts := PackedVector2Array()
	var seg := 10
	for i in n - 1:
		for j in seg:
			var t := float(j) / float(seg)
			var k := (1.0 - cos(t * PI)) * 0.5   # 余弦缓动，波峰圆润
			pts.append(Vector2(float(i) * step + t * step, ys[i] + (ys[i + 1] - ys[i]) * k))
	pts.append(Vector2(W, ys[n - 1]))
	pts.append(Vector2(W + 40, H + 40))
	pts.append(Vector2(-40, H + 40))
	return pts


## 天光光柱：从顶缘斜切下来的窄四边形，alpha 随时间呼吸。
## 光柱故意压在左右两侧，避开正中标题区（标题要保持最高对比度）。
func _draw_shafts() -> void:
	var a := 0.055 + 0.02 * sin(_time * 0.35)
	var specs := [
		[180.0, 340.0, -130.0], [420.0, 540.0, -90.0], [880.0, 1040.0, 120.0],
	]
	for s in specs:
		var top_l: float = s[0]
		var top_r: float = s[1]
		var drift: float = s[2]
		var pts := PackedVector2Array([
			Vector2(top_l, -10), Vector2(top_r, -10),
			Vector2(top_r + drift + 60.0, H * 0.72),
			Vector2(top_l + drift, H * 0.72),
		])
		draw_polygon(pts, _flat(Color(COL_SHAFT.r, COL_SHAFT.g, COL_SHAFT.b, a)))


## 近景树干：锥形剪影 + 1~2 根分枝。x 位置避开中央 420~860 的标题带。
func _draw_trunks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 47
	var slots := [60.0, 170.0, 300.0, 420.0, 700.0, 880.0, 1010.0, 1160.0]
	for sx in slots:
		# 中央带（420~860）的树只留 15% 概率，且长得矮些
		var in_center: bool = sx > 380.0 and sx < 900.0
		if in_center and rng.randf() > 0.15:
			continue
		var base_w := rng.randf_range(22.0, 38.0)
		var top_w := base_w * rng.randf_range(0.32, 0.45)
		var top_y := rng.randf_range(150.0, 260.0)
		var lean := rng.randf_range(-26.0, 26.0)
		var pts := PackedVector2Array([
			Vector2(sx - base_w * 0.5, H + 10),
			Vector2(sx + base_w * 0.5, H + 10),
			Vector2(sx + lean + top_w * 0.5, top_y),
			Vector2(sx + lean - top_w * 0.5, top_y),
		])
		draw_polygon(pts, _flat(COL_TRUNK))
		# 分枝：从干身中部斜伸出去
		var by := top_y + (H - top_y) * rng.randf_range(0.25, 0.45)
		var dir := -1.0 if rng.randf() > 0.5 else 1.0
		var tip := Vector2(sx + lean + dir * rng.randf_range(50.0, 90.0), by - rng.randf_range(26.0, 52.0))
		draw_line(Vector2(sx + lean * 0.5, by), tip, COL_TRUNK, rng.randf_range(4.0, 8.0))
		# 枝端一小团叶簇
		draw_circle(tip, rng.randf_range(14.0, 24.0), COL_CANOPY_NEAR)


func _draw_mist() -> void:
	# 底部 140px 的雾：alpha 从 0 到 0.5 渐变（深色雾 = 更暗，不是白雾，避免压低对比度）
	var top := H - 150.0
	var pts := PackedVector2Array([
		Vector2(-8, top), Vector2(W + 8, top), Vector2(W + 8, H + 8), Vector2(-8, H + 8),
	])
	var c := Color(0.01, 0.03, 0.02, 0.0)
	var c2 := Color(0.01, 0.03, 0.02, 0.5)
	draw_polygon(pts, PackedColorArray([c, c, c2, c2]))


func _draw_fireflies() -> void:
	for f in _fireflies:
		var t := _time * float(f["sp"]) + float(f["ph"])
		var pos := Vector2(
			float(f["ox"]) + sin(t) * float(f["rx"]),
			float(f["oy"]) + cos(t * 0.8) * float(f["ry"])
		)
		# 亮度：正弦闪烁，never fully dark（0.25 下限，避免"眨没"显得卡顿）
		var a := 0.25 + 0.55 * (0.5 + 0.5 * sin(_time * float(f["tw"]) * TAU))
		var size := float(f["r"]) * 8.0
		draw_texture_rect(_glow_tex, Rect2(pos - Vector2(size, size) * 0.5, Vector2(size, size)), false,
			Color(COL_FIREFLY.r, COL_FIREFLY.g, COL_FIREFLY.b, a * 0.55))
		var core := float(f["r"]) * 2.2
		draw_circle(pos, core, Color(COL_FIREFLY.r, COL_FIREFLY.g, COL_FIREFLY.b, a))


func _draw_leaves() -> void:
	for l in _leaves:
		var t := fmod(_time * float(l["vy"]) + float(l["ph"]) * 40.0, H + 200.0)
		var x := float(l["x0"]) + sin(_time * 0.7 + float(l["ph"])) * float(l["amp"])
		var y := t - 100.0
		var rot := _time * float(l["rot"]) + float(l["ph"])
		var s: float = l["s"]
		draw_set_transform(Vector2(x, y), rot, Vector2.ONE)
		draw_rect(Rect2(-s * 0.5, -s * 0.25, s, s * 0.5), Color(COL_LEAF.r, COL_LEAF.g, COL_LEAF.b, 0.7))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ---------------------------------------------------------------- 工具

func _flat(c: Color) -> PackedColorArray:
	# draw_polygon 的颜色数组允许长度 1（整体填充）或等于点数（逐点插值）
	return PackedColorArray([c])


## 生成一张径向渐变贴图（发光点 / vignette 共用一套写法）
func _mk_radial_tex(inner: Color, outer: Color, size: int) -> Texture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	g.colors = PackedColorArray([inner, outer.lerp(inner, 0.35), outer])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = size
	t.height = size
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	return t
