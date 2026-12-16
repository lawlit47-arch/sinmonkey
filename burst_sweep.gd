## 兄弟合击的横扫特效（纯视觉，伤害由 player 结算）
class_name BurstSweep
extends Node2D

var p1: Vector2 = Vector2.ZERO
var p2: Vector2 = Vector2.ZERO
var half_width: float = 50.0
var life: float = 0.42
var t: float = 0.0


func setup(a: Vector2, b: Vector2, width: float) -> void:
	p1 = to_local(a)
	p2 = to_local(b)
	half_width = width


func _process(delta: float) -> void:
	t += delta
	queue_redraw()
	if t >= life:
		queue_free()


func _draw() -> void:
	var dir := p2 - p1
	if dir.length_squared() < 1.0:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var n := Vector2(-dir.y, dir.x)
	var ext := 46.0
	var a1 := p1 - dir * ext
	var a2 := p2 + dir * ext
	var alpha := clampf(1.0 - t / life, 0.0, 1.0)
	var w := half_width * (0.55 + 0.45 * alpha)
	var pts := PackedVector2Array([
		a1 + n * w, a2 + n * w, a2 - n * w, a1 - n * w,
	])
	draw_colored_polygon(pts, Color(1.0, 0.86, 0.32, 0.55 * alpha))
	draw_colored_polygon([
		a1 + n * w * 0.45, a2 + n * w * 0.45, a2 - n * w * 0.45, a1 - n * w * 0.45,
	], Color(1.0, 1.0, 0.9, 0.75 * alpha))
