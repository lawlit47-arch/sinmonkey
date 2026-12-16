## 关卡空间：可走区域（任意形状）+ 边界表现
##
## 这一层的职责只有一个：回答"这个世界哪里能走"。
## 以前竞技场是无限的，敌人从玩家周围 760px 的圆环上随便刷；
## 现在关卡是一条有边界的区域（上下窄、左右长，形状可以是任意多边形），
## 玩家、敌人、刷怪点、相机全都要按这块区域算。
##
## 为什么不直接用 TileMapLayer + 物理墙体：
##   - 物理墙体只能挡住 CharacterBody2D，挡不住"刷怪点该落在哪""相机能推到哪"；
##   - 不规则形状（波浪边、蜂腰、拐角）用瓦片拼要几十上百块，改一次形状要重画；
##   - 这里是纯几何问题，一个多边形 + 最近点求解就够了，且可以脱离场景单独测。
## 视觉上仍然按"多边形填充 + 描边"画，换瓦片只影响 texture，不影响碰撞与刷怪。
##
## 坐标：多边形用**世界坐标**。ArenaShape 本身放在原点，不做位移，
## 这样外部拿到的点可以直接和 global_position 比较，少一层换算。
class_name ArenaShape
extends Node2D

## 边界描边颜色（比地面亮一点，让"哪里不能走"一眼可见）
const EDGE_COLOR := Color(0.09, 0.10, 0.13, 0.92)
const EDGE_WIDTH := 9.0

@export var polygon: PackedVector2Array = PackedVector2Array()

var _floor: Polygon2D = null
var _edge: Line2D = null
## 刷怪/落点的包围盒缓存
var _bounds: Rect2 = Rect2()


func _enter_tree() -> void:
	add_to_group("arena_shape")


# ---------------- 构造 ----------------

## 一次性配置：多边形 + 地面贴图。
func setup(pts: PackedVector2Array, ground: Texture2D = null, tint: Color = Color.WHITE,
		tile_px: float = 64.0) -> void:
	polygon = pts
	_recalc_bounds()
	if _floor == null:
		_floor = Polygon2D.new()
		_floor.name = "Floor"
		_floor.z_index = -15
		# UV 默认取本地坐标，开 repeat 之后贴图会沿多边形自动平铺
		_floor.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		add_child(_floor)
	_floor.polygon = polygon
	_floor.color = tint
	if ground != null:
		_floor.texture = ground
		_apply_tiling(ground, tile_px)
	if _edge == null:
		_edge = Line2D.new()
		_edge.name = "Edge"
		_edge.z_index = -14
		_edge.width = EDGE_WIDTH
		_edge.default_color = EDGE_COLOR
		_edge.joint_mode = Line2D.LINE_JOINT_ROUND
		_edge.begin_cap_mode = Line2D.LINE_CAP_ROUND
		_edge.end_cap_mode = Line2D.LINE_CAP_ROUND
		add_child(_edge)
	var closed := polygon.duplicate()
	if closed.size() > 0:
		closed.append(closed[0])
	_edge.points = closed


## 只换地面贴图（关卡切换时复用同一个节点，不必重建）
func set_ground(ground: Texture2D, tint: Color = Color.WHITE, tile_px: float = 64.0) -> void:
	if _floor == null:
		return
	_floor.color = tint
	if ground == null:
		return
	_floor.texture = ground
	_apply_tiling(ground, tile_px)


## 平铺靠**显式 uv**，不靠 texture_scale。
##
## Polygon2D 不给 uv 时会拿多边形顶点当 uv（= 世界像素），再叠 texture_scale 去缩放，
## 两套缩放叠在一起很容易调不准，而且不给贴图时 uv 的行为也不一样。
## 这里直接写死「每 tile_px 个世界单位 = 一整个纹理」，配合 texture_repeat，
## 平铺结果只由 tile_px 决定。
func _apply_tiling(tex: Texture2D, tile_px: float) -> void:
	var sz := tex.get_size()
	if tile_px <= 0.0 or sz.x <= 0.0:
		return
	_floor.texture_scale = Vector2.ONE
	var uv := PackedVector2Array()
	for p in polygon:
		uv.append(Vector2(p.x / tile_px * sz.x, p.y / tile_px * sz.y))
	_floor.uv = uv


func _recalc_bounds() -> void:
	if polygon.size() == 0:
		_bounds = Rect2()
		return
	var mn := polygon[0]
	var mx := polygon[0]
	for p in polygon:
		mn = Vector2(minf(mn.x, p.x), minf(mn.y, p.y))
		mx = Vector2(maxf(mx.x, p.x), maxf(mx.y, p.y))
	_bounds = Rect2(mn, mx - mn)


# ---------------- 查询 ----------------

func bounds() -> Rect2:
	if _bounds.size == Vector2.ZERO:
		_recalc_bounds()
	return _bounds


func bounds_center() -> Vector2:
	return bounds().get_center()


func is_valid() -> bool:
	return polygon.size() >= 3


func contains(p: Vector2, margin: float = 0.0) -> bool:
	if not is_valid():
		return true
	if not Geometry2D.is_point_in_polygon(p, polygon):
		return false
	if margin <= 0.0:
		return true
	return distance_to_edge(p) >= margin


## 点到边界的最短距离（用于"离心"判断和钳制）
func distance_to_edge(p: Vector2) -> float:
	if polygon.size() < 2:
		return 99999.0
	var best := 1.0e20
	var n := polygon.size()
	for i in range(n):
		var a := polygon[i]
		var b := polygon[(i + 1) % n]
		var c := Geometry2D.get_closest_point_to_segment(p, a, b)
		best = minf(best, p.distance_to(c))
	return best


## 钳制到可走区域内，并保证离边界至少 margin。
##
## 关键点：**只沿垂直于墙的方向推**。玩家斜着撞墙时，最近点会沿墙滑动，
## 所以手感是"沿墙擦过去"而不是"贴在原地不动"。
func clamp_point(p: Vector2, margin: float = 0.0) -> Vector2:
	if not is_valid():
		return p
	if contains(p, margin):
		return p
	# 找最近的边界点
	var best_d := 1.0e20
	var best_seg := 0
	var best_p := p
	var n := polygon.size()
	for i in range(n):
		var a := polygon[i]
		var b := polygon[(i + 1) % n]
		var c := Geometry2D.get_closest_point_to_segment(p, a, b)
		var d := p.distance_squared_to(c)
		if d < best_d:
			best_d = d
			best_p = c
			best_seg = i
	if margin <= 0.0:
		return best_p
	# 求该边的法线，并判定哪一侧是"里面"——凸多边形不能假设朝向，
	# 凹角处法线会翻向，所以直接试两个方向各探一小步。
	var a2 := polygon[best_seg]
	var b2 := polygon[(best_seg + 1) % n]
	var dir := (b2 - a2)
	if dir.length_squared() < 0.0001:
		return best_p
	dir = dir.normalized()
	var nrm := Vector2(-dir.y, dir.x)
	var probe := maxf(2.0, margin * 0.5)
	var inward := nrm if Geometry2D.is_point_in_polygon(best_p + nrm * probe, polygon) else -nrm
	var out := best_p + inward * margin
	if Geometry2D.is_point_in_polygon(out, polygon) and distance_to_edge(out) >= margin * 0.9:
		return out
	# 兜底：凹角/浅谷处「沿这条边的法线推」可能还是出界。
	# 沿「边界点 → 区域中心」二分，找第一个离边界够远的位置。
	# 选二分而不是"直接朝中心走 margin"，是因为前者能贴到刚好够的位置，
	# 不会在窄处一步跨到区域中央（那会让玩家瞬移一样跳一下）。
	var c := bounds_center()
	if not contains(c, margin):
		if contains(c, 0.0):
			return c
		return best_p
	var lo := 0.0
	var hi := 1.0
	for _i in range(20):
		var mid := (lo + hi) * 0.5
		if contains(best_p.lerp(c, mid), margin):
			hi = mid
		else:
			lo = mid
	return best_p.lerp(c, hi)


## 区域内随机点（margin 内缩）。用拒绝采样，形状再怪也不需要专门的采样算法。
func random_point(margin: float = 0.0, rng: RandomNumberGenerator = null) -> Vector2:
	if not is_valid():
		return Vector2.ZERO
	var r := bounds()
	var use := rng
	if use == null:
		use = RandomNumberGenerator.new()
		use.randomize()
	for _i in range(48):
		var p := Vector2(use.randf_range(r.position.x, r.end.x),
			use.randf_range(r.position.y, r.end.y))
		if contains(p, margin):
			return p
	# 兜底：中心点内缩（形状极端退化时至少不会把东西刷到墙里）
	return clamp_point(r.get_center(), margin)


## 刷怪点：离 from 至少 min_dist、尽量不超过 max_dist 的区域内的点。
##
## 带宽区域的经典问题：如果按"圆周采样"，绝大多数角度会落到带外，
## 钳制之后所有怪都堆在上下墙边。所以这里改成在包围盒内采样 + 距离窗口，
## 宽带上自然就是"从左右两侧涌过来"。
func spawn_point(from: Vector2, min_dist: float, max_dist: float = 1.0e9,
		margin: float = 0.0, rng: RandomNumberGenerator = null) -> Vector2:
	if not is_valid():
		return from + Vector2(min_dist, 0.0)
	var use := rng
	if use == null:
		use = RandomNumberGenerator.new()
		use.randomize()
	var fallback := from
	var ok_any := false
	for _i in range(64):
		var p := random_point(margin, use)
		var d := from.distance_to(p)
		if d < min_dist:
			continue
		if fallback == from:
			fallback = p
			ok_any = true
		if d <= max_dist:
			return p
	if ok_any:
		return fallback
	# 区域内没有一个点离玩家那么远（小地图）：退而求其次，取离玩家最远的角
	var r := bounds()
	var far := r.position
	var best := -1.0
	for corner in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		if not contains(corner, margin):
			continue
		var d2 := from.distance_squared_to(corner)
		if d2 > best:
			best = d2
			far = corner
	return far


# ---------------- 形状生成 ----------------

## 宽横幅：上下窄、左右长，边缘带慢波起伏（不是矩形，但也不会碎成锯齿）。
##
## hw / hh  —— 半宽 / 半高
## ripple   —— 边缘起伏幅度（0 = 直边）
## neck     —— 腰部收缩比例（0~0.9）：0 是等宽带，0.5 是蜂腰
## 用固定 seed 保证同一关每次形状一致——地形随机变化会让"记住路线"失去意义。
static func make_band(hw: float, hh: float, ripple: float = 0.0, neck: float = 0.0,
		seed_value: int = 20261030) -> PackedVector2Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	# 用两组低频正弦做起伏：比纯随机更像"自然边界"，且首尾能对上
	var p1 := rng.randf_range(0.0, TAU)
	var p2 := rng.randf_range(0.0, TAU)
	var steps := 26
	var top: Array[Vector2] = []
	var bottom: Array[Vector2] = []
	for i in range(steps + 1):
		var t := float(i) / float(steps)          # 0..1
		var x := lerpf(-hw, hw, t)
		# 腰部收缩：中间最窄，两端恢复
		var pinch := 1.0 - neck * sin(t * PI)
		var wob := ripple * (0.6 * sin(t * TAU * 1.5 + p1) + 0.4 * sin(t * TAU * 3.0 + p2))
		var y := hh * pinch + wob
		top.append(Vector2(x, -y))
		bottom.append(Vector2(x, y))
	var out := PackedVector2Array()
	for v in top:
		out.append(v)
	for i in range(bottom.size() - 1, -1, -1):
		out.append(bottom[i])
	return out


## 哑铃形：两端宽、中间一条窄通道（适合"两个战场 + 一条走廊"的关卡）
static func make_dumbbell(hw: float, hh: float, waist: float, corridor: float = 220.0,
		steps: int = 16) -> PackedVector2Array:
	var out := PackedVector2Array()
	var half := hw * 0.55
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var x := lerpf(-hw, -half, t)
		var y := lerpf(hh, corridor, smoothstep(0.0, 1.0, t))
		out.append(Vector2(x, -y))
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var x := lerpf(-waist, waist, t)
		out.append(Vector2(x, -corridor))
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var x := lerpf(waist, half, t)
		var y := lerpf(corridor, hh, smoothstep(0.0, 1.0, t))
		out.append(Vector2(x, -y))
	# 下半边镜像，反向走回来
	var lower: Array[Vector2] = []
	for v in out:
		lower.append(Vector2(v.x, -v.y))
	for i in range(lower.size() - 1, -1, -1):
		out.append(lower[i])
	return out
