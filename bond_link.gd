## 【已废弃 DEPRECATED — 2026-10-17】
##
## 弟已移除，共鸣带玩法不复存在，本文件不再被任何场景或脚本引用。
## 保留仅为便于回溯历史实现，请勿继续修改或重新接入。
##
## 羁绊连线：兄与弟之间的视觉纽带
##
## 这条线本身就是玩法提示：
##   金色 = 处于共鸣带（正在充能）
##   灰蓝 = 断开（羁绊在衰减）
## 同时画出内外圈，让玩家直观理解"保持在两圈之间"。
class_name BondLink
extends Node2D

var player: Node2D = null
var brother: Node2D = null

const COLOR_OK := Color(1.0, 0.85, 0.30, 0.95)
const COLOR_OFF := Color(0.45, 0.55, 0.75, 0.55)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if player == null or brother == null:
		return
	if not is_instance_valid(player) or not is_instance_valid(brother):
		return
	var a := to_local(player.global_position)
	var b := to_local(brother.global_position)
	var d := a.distance_to(b)
	var band: float = float(player.stat("bond_band")) if player.has_method("stat") else 1.0
	var outer: float = 138.0 * band
	var inner: float = maxf(18.0, 46.0 - 12.0 * (band - 1.0))
	var in_band: bool = d >= inner and d <= outer

	# 共鸣带参考圈
	draw_arc(a, outer, 0.0, TAU, 40, Color(1.0, 0.85, 0.3, 0.10), 2.0, true)
	draw_arc(a, inner, 0.0, TAU, 28, Color(1.0, 0.85, 0.3, 0.10), 2.0, true)

	var col := COLOR_OK if in_band else COLOR_OFF
	var width := 4.0 if in_band else 2.0
	var t := Time.get_ticks_msec() / 1000.0
	var pulse := 0.75 + 0.25 * sin(t * 8.0) if in_band else 1.0
	draw_line(a, b, Color(col.r, col.g, col.b, col.a * pulse), width, true)
	draw_circle(a, 6.0, Color(1.0, 0.9, 0.5, 0.85))
	draw_circle(b, 6.0, Color(0.7, 0.85, 1.0, 0.85))
	if in_band:
		# 沿连线流动的共鸣光点
		for i in range(3):
			var f := fmod(t * 0.9 + float(i) * 0.333, 1.0)
			var p := a.lerp(b, f)
			draw_circle(p, 3.5, Color(1.0, 0.95, 0.6, 0.9))
