## 地域装饰层（v1.22「故地生景」）—— 给每一关一段能"看出地方"的地面氛围
##
## 诚实清单里挂了很久的一条：四关与轮回劫四段地域只有 bg_tint 换色调 + 兵种组合，
## 地面上除了障碍物（rocks）几乎看不出差别。这一层补的就是"地面叙事"：
##   第一关 雪夜龙脊村 —— 落雪 + 石桥边的枯叶（家，冷里带暖）
##   第二关 踏雪寻仇   —— 雪垄 + 冰棱（阴风山脉之上，冷）
##   第三关 天阙问罪   —— 碎金砖缝 + 云纹（天庭，金白）
##   第四关 黑煞源头问心   —— 幽火 + 彼岸花 + 裂纹（黑煞源头，紫）
##   轮回劫四段地域   —— 按地域主题切换（复用上面四套）
##
## 设计约束（很重要，别破坏）：
##   1. 纯程序化、零素材、零积分——全部用 CanvasItem 的 draw_* 画，固定种子可复现。
##   2. 只画在可走多边形内（复用 ArenaShape.contains 的判定），且不遮挡角色可读性：
##      所有元素 alpha 压得极低（0.10~0.30），z_index=-14 卡在地面(-15)之上、障碍(-1)/角色之下。
##      ⚠️ 曾经设成 -16（在地面之下）→ 被不透明地面完全盖住、四主题装饰从未真正显示；
##         headless 只查 z<0 抓不到，靠真机探针目检才发现。别再调回地面之下。
##   3. 完全不碰碰撞、刷怪、寻路、数值——它是一个纯 Node2D，没有物理体，谁都不读它。
##   4. 静态：setup 时算一次元素表，元素位置/种子不再变。唯一动态是幽火/雪粒的极缓呼吸
##      （周期 ~3.9s），用 _process 节流到 12fps 重画（v1.23 修正：此前误写成每帧重画）；
##      set_animated(false) 可完全关掉动态重画（测试与截图探针里关掉，保证确定性）。
##
## 为什么不用贴图瓦片：现有 ground_*.png 已经铺满地面，装饰是"叠在上面的第二层氛围"，
## 用贴图还要再管一套 UV/重复/缺字式导入；draw_* 一次成型，改主题只改函数。
class_name ArenaDecor
extends Node2D

## 主题键：与关卡 id / 轮回劫地域名一一对应（见 theme_for_id / theme_for_realm）
const THEMES: Array[String] = ["l1", "l2", "l3", "l4"]
## 固定种子基准：同一关每次进图案一致，"记住这块地"才有意义（同 arena_shape 的理念）
const SEED_BASE := 20261206
## 装饰 z_index：必须在地面(-15)之上才看得见，又在障碍(-1)/角色之下才不遮可读性。
## 地面是不透明填充，若装饰 z < -15 会被完全盖住（v1.22 首版踩过，真机目检才发现）。
const DECOR_Z := -14
## 呼吸重绘节流间隔（v1.23「静水微澜」）：呼吸用 sin(_time*1.6)，周期约 3.9s，
## 12fps 采样肉眼完全无损。此前 _process 每帧 queue_redraw，150 元素×多 draw 调用
## 全速重画是纯浪费（且头部注释声称"低频"，与实现不符）。相位 _time 仍每帧累加保证连续。
const REDRAW_INTERVAL: float = 1.0 / 12.0

var _polygon: PackedVector2Array = PackedVector2Array()
var _bounds: Rect2 = Rect2()
var _theme: String = "l1"
var _seed: int = SEED_BASE
var _items: Array = []          # 每个元素：{pos, kind, s, rot, ph}
var _animated: bool = true
var _time: float = 0.0
var _redraw_acc: float = 0.0
var _throttled_redraws: int = 0  # 测试接口：_process 触发的节流重绘次数


func _ready() -> void:
	z_index = DECOR_Z


## 一次性配置：多边形（世界坐标）+ 主题键 + 可选种子。关卡切换时复用同一节点。
func setup(polygon: PackedVector2Array, theme_key: String, seed_value: int = SEED_BASE) -> void:
	_polygon = polygon
	_theme = theme_key if THEMES.has(theme_key) else "l1"
	_seed = seed_value
	_recalc_bounds()
	_generate()
	queue_redraw()


## 只换主题（轮回劫每 5 波切段时调用）：种子不变，故同一地域的装饰稳定。
func set_theme(theme_key: String) -> void:
	var k := theme_key if THEMES.has(theme_key) else "l1"
	if k == _theme:
		return
	_theme = k
	_generate()
	queue_redraw()


func set_animated(on: bool) -> void:
	_animated = on
	_redraw_acc = 0.0
	if not on:
		_time = 0.0
		queue_redraw()


## 关卡 id → 主题键。endless/未知 id 回落到 l1（切段时再由 set_theme 覆盖）。
static func theme_for_id(level_id: String) -> String:
	match level_id:
		"l2": return "l2"
		"l3": return "l3"
		"l4": return "l4"
		_: return "l1"


## 轮回劫地域名 → 主题键（名字取自 LevelDB.ENDLESS_THEMES 的 name 字段）。
## 四段地域：龙脊村(l1) / 阴风山脉(l2) / 天阙城(l3) / 黑煞源头(l4)。
static func theme_for_realm(realm_name: String) -> String:
	if realm_name.contains("阴风") or realm_name.contains("山脉"):
		return "l2"
	if realm_name.contains("天"):
		return "l3"
	if realm_name.contains("黑煞") or realm_name.contains("源头"):
		return "l4"
	return "l1"


func theme() -> String:
	return _theme


## 测试接口：元素表长度（各关应 > 0 且随主题不同）。
func item_count() -> int:
	return _items.size()


func _recalc_bounds() -> void:
	if _polygon.size() == 0:
		_bounds = Rect2()
		return
	var mn := _polygon[0]
	var mx := _polygon[0]
	for p in _polygon:
		mn = Vector2(minf(mn.x, p.x), minf(mn.y, p.y))
		mx = Vector2(maxf(mx.x, p.x), maxf(mx.y, p.y))
	_bounds = Rect2(mn, mx - mn)


## 生成元素表。密度按每关面积缩放（面积大就多放点，但封顶防止 Web 掉帧）。
## 元素只在多边形内 + 离边界有 margin（贴墙的装饰会被边缘描边切断，很难看）。
func _generate() -> void:
	_items = []
	if not is_valid_polygon():
		return
	var rng := RandomNumberGenerator.new()
	# 主题也参与种子：切段时图案整体换一批，眼睛能察觉"换地方了"
	rng.seed = _seed + theme_offset(_theme)
	var area := _bounds.size.x * _bounds.size.y
	# 横幅地图 ~ 3400×860 ≈ 2.9M；基准 90 个元素，按面积线性缩放，封顶 150
	var count := clampi(int(area / 32000.0), 40, 150)
	var margin := 26.0
	var guard := 0
	var max_guard := count * 24
	while _items.size() < count and guard < max_guard:
		guard += 1
		var p := Vector2(rng.randf_range(_bounds.position.x, _bounds.end.x),
			rng.randf_range(_bounds.position.y, _bounds.end.y))
		if not Geometry2D.is_point_in_polygon(p, _polygon):
			continue
		# 离边界至少 margin：用点到多边形各边的最短距离（与 arena_shape 同口径）
		if _dist_to_edge(p) < margin:
			continue
		var item := {
			"pos": p,
			"kind": _pick_kind(rng),
			"s": rng.randf_range(0.7, 1.35),
			"rot": rng.randf_range(0.0, TAU),
			"ph": rng.randf_range(0.0, TAU),      # 呼吸相位，让同类元素不同步
		}
		_items.append(item)


func is_valid_polygon() -> bool:
	return _polygon.size() >= 3 and _bounds.size.x > 0.0 and _bounds.size.y > 0.0


static func theme_offset(k: String) -> int:
	match k:
		"l2": return 101
		"l3": return 211
		"l4": return 307
		_: return 0


## 点到多边形最短距离（只读查询，和 arena_shape.distance_to_edge 一致，避免两处漂移）。
func _dist_to_edge(p: Vector2) -> float:
	var n := _polygon.size()
	var best := 1.0e20
	for i in range(n):
		var a := _polygon[i]
		var b := _polygon[(i + 1) % n]
		var c := Geometry2D.get_closest_point_to_segment(p, a, b)
		best = minf(best, p.distance_to(c))
	return best


## 每个主题的母题池。权重用"数组里重复出现"实现（简单直观，不引入额外权重字段）。
func _pick_kind(rng: RandomNumberGenerator) -> String:
	var pool: Array[String]
	match _theme:
		"l2":
			pool = ["snowdrift", "snowdrift", "icicle", "icicle", "snowflake"]
		"l3":
			pool = ["tile_seam", "tile_seam", "cloud", "cloud", "gold_dust"]
		"l4":
			pool = ["wisp", "wisp", "flower", "crack", "crack"]
		_:
			pool = ["dead_leaf", "dead_leaf", "snowflake", "stone_chip"]
	return pool[rng.randi_range(0, pool.size() - 1)]


func _process(delta: float) -> void:
	if not _animated or _items.is_empty():
		return
	# 相位每帧累加（连续），但重绘按 REDRAW_INTERVAL 节流到 12fps。
	_time += delta
	_redraw_acc += delta
	if _redraw_acc >= REDRAW_INTERVAL:
		_redraw_acc -= REDRAW_INTERVAL
		_throttled_redraws += 1
		queue_redraw()


## 测试接口：返回 _process 触发的节流重绘次数（验证节流确实生效、不是每帧重画）。
func throttled_redraws() -> int:
	return _throttled_redraws


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	if _items.is_empty():
		return
	for it in _items:
		var pos: Vector2 = it["pos"]
		var s: float = it["s"]
		var rot: float = it["rot"]
		var ph: float = it["ph"]
		var breathe := 1.0
		if _animated:
			breathe = 0.85 + 0.15 * sin(_time * 1.6 + ph)
		match String(it["kind"]):
			"dead_leaf":
				_draw_leaf(pos, s, rot, Color(0.58, 0.40, 0.28, 0.24 * breathe))
			"snowflake":
				_draw_snowflake(pos, s, Color(0.90, 0.94, 1.0, 0.22 * breathe))
			"stone_chip":
				_draw_chip(pos, s, rot, Color(0.42, 0.44, 0.40, 0.20))
			"snowdrift":
				_draw_drift(pos, s, Color(0.86, 0.92, 1.0, 0.16 * breathe))
			"icicle":
				_draw_icicle(pos, s, Color(0.70, 0.86, 1.0, 0.26))
			"tile_seam":
				_draw_seam(pos, s, rot, Color(0.86, 0.78, 0.48, 0.18))
			"cloud":
				_draw_cloud(pos, s, Color(0.92, 0.90, 1.0, 0.14 * breathe))
			"gold_dust":
				_draw_dot(pos, s * 1.6, Color(1.0, 0.88, 0.52, 0.30 * breathe))
			"wisp":
				_draw_wisp(pos, s, Color(0.60, 0.92, 1.0, 0.28 * breathe))
			"flower":
				_draw_flower(pos, s, rot, Color(0.86, 0.32, 0.52, 0.26 * breathe))
			"crack":
				_draw_crack(pos, s, rot, Color(0.30, 0.22, 0.42, 0.28))


func _flat(c: Color) -> PackedColorArray:
	# draw_polygon 颜色数组允许长度 1（整体填充）或等于点数（逐点插值）
	return PackedColorArray([c])


func _diamond(p: Vector2, rx: float, ry: float, rot: float, c: Color) -> void:
	var pts := PackedVector2Array([
		Vector2(rx, 0), Vector2(0, ry), Vector2(-rx, 0), Vector2(0, -ry)])
	var cs := Transform2D(rot, p)
	var out := PackedVector2Array()
	for v in pts:
		out.append(cs * v)
	draw_polygon(out, _flat(c))


func _draw_leaf(p: Vector2, s: float, rot: float, c: Color) -> void:
	_diamond(p, 9.0 * s, 4.0 * s, rot, c)
	draw_line(p, p + (Vector2.RIGHT.rotated(rot)) * 7.0 * s, Color(c.r, c.g, c.b, c.a * 0.6), 1.0)


func _draw_snowflake(p: Vector2, s: float, c: Color) -> void:
	# 六角：三条过中心的短线，低成本且一眼是雪
	for i in 3:
		var d := Vector2.RIGHT.rotated(float(i) * PI / 3.0) * (6.0 * s)
		draw_line(p - d, p + d, c, 1.4)


func _draw_chip(p: Vector2, s: float, rot: float, c: Color) -> void:
	_diamond(p, 5.0 * s, 3.0 * s, rot, c)


func _draw_drift(p: Vector2, s: float, c: Color) -> void:
	# 雪垄：三枚扁椭圆叠出堆积感
	draw_circle(p, 12.0 * s, c)
	draw_circle(p + Vector2(-8.0 * s, 3.0 * s), 8.0 * s, Color(c.r, c.g, c.b, c.a * 0.8))
	draw_circle(p + Vector2(9.0 * s, 2.0 * s), 9.0 * s, Color(c.r, c.g, c.b, c.a * 0.8))


func _draw_icicle(p: Vector2, s: float, c: Color) -> void:
	# 冰棱：细长倒三角 + 一点高光
	var pts := PackedVector2Array([
		p, p + Vector2(4.0 * s, 0), p + Vector2(2.0 * s, 20.0 * s)])
	draw_polygon(pts, _flat(c))
	draw_line(p + Vector2(2.0 * s, 3.0 * s), p + Vector2(2.0 * s, 15.0 * s),
		Color(1, 1, 1, c.a * 1.2), 1.0)


func _draw_seam(p: Vector2, s: float, rot: float, c: Color) -> void:
	# 金砖缝：一条短线 + 一道横向短接（像砖角）
	var a := p - Vector2.RIGHT.rotated(rot) * (14.0 * s)
	var b := p + Vector2.RIGHT.rotated(rot) * (14.0 * s)
	draw_line(a, b, c, 1.6)
	var mid := p
	draw_line(mid, mid + Vector2.DOWN.rotated(rot) * (8.0 * s), c, 1.2)


func _draw_cloud(p: Vector2, s: float, c: Color) -> void:
	# 如意云：三段圆弧拼一朵，天阙的轻盈感
	draw_arc(p, 10.0 * s, 0.0, PI, 8, c, 2.0)
	draw_arc(p + Vector2(-6.0 * s, 0), 7.0 * s, PI, TAU, 6, c, 1.6)
	draw_arc(p + Vector2(6.0 * s, 0), 7.0 * s, PI, TAU, 6, c, 1.6)


func _draw_dot(p: Vector2, s: float, c: Color) -> void:
	draw_circle(p, 2.6 * s, c)


func _draw_wisp(p: Vector2, s: float, c: Color) -> void:
	# 幽火：外晕 + 内芯，两层辉光；低频呼吸由 breathe 提供
	draw_circle(p, 9.0 * s, Color(c.r, c.g, c.b, c.a * 0.35))
	draw_circle(p, 4.0 * s, Color(c.r, c.g, c.b, c.a * 1.4))
	draw_circle(p, 1.8 * s, Color(0.95, 1.0, 1.0, c.a * 1.6))


func _draw_flower(p: Vector2, s: float, rot: float, c: Color) -> void:
	# 彼岸花：五瓣 + 一点蕊
	for i in 5:
		var a := rot + float(i) * TAU / 5.0
		draw_circle(p + Vector2.RIGHT.rotated(a) * (6.0 * s), 3.2 * s, c)
	draw_circle(p, 2.0 * s, Color(0.98, 0.85, 0.55, c.a))


func _draw_crack(p: Vector2, s: float, rot: float, c: Color) -> void:
	# 裂纹：一条三折的折线
	var d1 := Vector2.RIGHT.rotated(rot)
	var d2 := Vector2.RIGHT.rotated(rot + 0.7)
	var d3 := Vector2.RIGHT.rotated(rot - 0.5)
	var a := p - d1 * (12.0 * s)
	var b := a + d1 * (10.0 * s)
	var cc := b + d2 * (9.0 * s)
	var e := cc + d3 * (11.0 * s)
	draw_line(a, b, c, 1.4)
	draw_line(b, cc, c, 1.4)
	draw_line(cc, e, c, 1.4)
