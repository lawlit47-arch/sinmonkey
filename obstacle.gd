## 关卡障碍物（v1.0 / v1.7）：石堆、枯木、石碑这类不能穿过去的东西
##
## 只有一件事要保证：玩家和敌人都撞得到、但谁也不会被它顶到区域外。
## 所以它是 StaticBody2D（layer 4），玩家/敌人在自己的 collision_mask 里带上这一位。
##
## ── v1.7 改动 ──
## 旧版碰撞是"压在底部、半径只取显示宽 40% 再打 0.82 折的圆"，只护住石头下半截。
## 角色走到石头上半截没有任何阻挡，再加上石头精灵 z_index=-1 永远画在角色后面，
## 看起来就像"人物站在石头上"。
## 现在改成：按贴图**不透明像素的包围盒**生成矩形，整块可见模型都不可穿。
##
## ⚠️ 顶部还要额外多挡 TOP_PAD：角色的碰撞胶囊在躯干（player.tscn 里 (0,6)、半径 16），
## 而精灵脚底比胶囊底再低约 30px（SPRITE_HEIGHT=118 缩放后脚底在 +52.5，胶囊底在 +22）。
## 不留这段余量的话，碰撞停在石头顶端时脚仍然会插进石头里。
class_name Obstacle
extends StaticBody2D

## 碰撞层：第 3 位（1<<2 = 4）。玩家 layer=1、敌人 layer=2 都不占这一位。
const LAYER: int = 4

## 顶部补偿（世界单位）。见类注释：抵消"脚比碰撞底低"的那段距离，
## 并额外留出 ~19px 空隙——否则角色会站在石头尖端上，看着还是"踩在石头上"。
const TOP_PAD := 50.0

## 纹理资源路径 → 不透明包围盒。同一张石头会被摆很多次，没必要反复扫像素。
static var _bbox_cache: Dictionary = {}


## scale 用**整数倍**（像素风非整数放大会糊边）。
## 纹理采样强制最近邻：即使工程的默认过滤被改成线性，这里也不会糊。
## radius 仅在 tex 为空时兜底（旧行为：脚下一个小圆）。
func setup(tex: Texture2D, radius: float, scale: float = 1.0) -> void:
	collision_layer = LAYER
	collision_mask = 0
	# v1.12：进组，好让"需要知道路障在哪"的地方能枚举到它。
	# 目前唯一的消费者是 balance_sim 的 bot——v1.0 换成有界关卡之后，
	# 它不知道石头挡路，会把玩家顶着石头站到死（见 balance_sim 地形段注释）。
	# 用组而不是给 main 加一个数组：障碍物的生成点在 main，消费点在别处，
	# 组是唯一不需要两边互相引用的做法。
	add_to_group("obstacle")

	if tex == null:
		_fallback_circle(radius)
		return

	var spr := Sprite2D.new()
	spr.texture = tex
	spr.scale = Vector2(scale, scale)
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr.z_index = -1
	add_child(spr)

	# 贴图不透明范围 → 本地矩形。精灵默认居中，纹理像素要先减半张画布再乘缩放。
	var tex_size := Vector2(tex.get_size())
	var bbox := _opaque_rect(tex)
	var local_pos := (bbox.position - tex_size * 0.5) * scale
	var local_size := bbox.size * scale

	# 顶部再抬一截：角色的脚比碰撞底低，不抬就会踩进石头顶端
	local_pos.y -= TOP_PAD
	local_size.y += TOP_PAD

	var rect := RectangleShape2D.new()
	rect.size = local_size
	var col := CollisionShape2D.new()
	col.shape = rect
	col.position = local_pos + local_size * 0.5
	add_child(col)


## 没有贴图时的旧行为：压在底部的一个小圆。
func _fallback_circle(radius: float) -> void:
	var col := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = maxf(8.0, radius * 0.82)
	col.shape = shape
	# 碰撞体压在石堆底部：俯视 3/4 视角里"脚"是接触点
	col.position = Vector2(0, radius * 0.35)
	add_child(col)


## 扫描贴图 alpha，返回不透明像素的包围盒（纹理像素坐标）。
## 阈值 0.12：过滤掉描边的半透明毛边，避免碰撞比视觉再大一圈。
func _opaque_rect(tex: Texture2D) -> Rect2:
	var key := tex.resource_path
	if key != "" and _bbox_cache.has(key):
		return _bbox_cache[key]

	var full := Rect2(Vector2.ZERO, Vector2(tex.get_size()))
	var img := tex.get_image()
	if img == null:
		return full
	var w := img.get_width()
	var h := img.get_height()
	var min_x := w
	var min_y := h
	var max_x := -1
	var max_y := -1
	for y in range(h):
		for x in range(w):
			if img.get_pixel(x, y).a > 0.12:
				if x < min_x: min_x = x
				if x > max_x: max_x = x
				if y < min_y: min_y = y
				if y > max_y: max_y = y

	var out := full
	if max_x >= 0:
		out = Rect2(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1)
	if key != "":
		_bbox_cache[key] = out
	return out
