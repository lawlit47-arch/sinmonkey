## 【已废弃 DEPRECATED — 2026-10-17】
##
## 弟这个角色已从玩法中移除（用户反馈：只留主角）。本文件不再被任何场景或脚本引用，
## 保留仅为便于回溯历史实现，请勿继续修改或重新接入。
## 核心机制「羁绊共鸣」已由「煞意」（player.gd 的 WILL_*）取代。
##
## 弟（悟能）：围绕兄做轨道运动的自动单位
##
## 弟不会死亡、也不吸引敌人，他的作用是：
##   1. 作为伤害来源（桃炮宿主）
##   2. 作为「羁绊共鸣」的另一端——这是本作的核心玩法
## 弟有惯性与速度上限，兄跑得越快弟越容易被甩开，
## 玩家必须主动控制节奏才能维持共鸣带。
class_name Brother
extends CharacterBody2D

const IDLE_DIR := "res://assets/monkey_platform/MonkeyGamePlatform/Monkey/Idle/Idle"
const RUN_DIR := "res://assets/monkey_platform/MonkeyGamePlatform/Monkey/Run/Run"
const SPRITE_HEIGHT := 92.0

var player: Node2D = null
var orbit_radius: float = 88.0
var orbit_speed: float = 1.15
var orbit_dir: float = 1.0

## 弟的行为模式（由升级卡切换）
##   orbit  环绕兄（默认，最容易维持共鸣，但打击面小）
##   roam   主动贴近最近的敌人（打击面大，但距离波动、共鸣更难维持）
##   anchor 驻守原地当炮台（玩家绕着弟打，距离完全由玩家掌控）
var mode: String = "orbit"
var mode_name: String = "环绕"

var _angle: float = 0.0
var _anchor: Vector2 = Vector2.ZERO
var _sprite: AnimatedSprite2D = null


func _ready() -> void:
	add_to_group("brother")
	collision_layer = 0
	collision_mask = 0
	_build_sprite()
	_angle = randf() * TAU


func _build_sprite() -> void:
	_sprite = AnimatedSprite2D.new()
	_sprite.name = "AnimatedSprite2D"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var sf := SpriteFrames.new()
	var idle_paths := PackedStringArray()
	for i in range(1, 4):
		idle_paths.append("%s%d.png" % [IDLE_DIR, i])
	_add_frames(sf, "idle", idle_paths, 6.0, true)
	var run_paths := PackedStringArray()
	for i in range(1, 8):
		run_paths.append("%s%d.png" % [RUN_DIR, i])
	_add_frames(sf, "run", run_paths, 12.0, true)
	_sprite.sprite_frames = sf
	_sprite.play("idle")
	# 弟用偏蓝的色调与兄区分
	_sprite.modulate = Color(0.78, 0.88, 1.0, 1.0)
	add_child(_sprite)
	_fit_scale()


func _add_frames(sf: SpriteFrames, anim: String, paths: PackedStringArray, fps: float, loop: bool) -> void:
	sf.add_animation(anim)
	sf.set_animation_speed(anim, fps)
	sf.set_animation_loop(anim, loop)
	for p in paths:
		var tex := load(p) as Texture2D
		if tex != null:
			sf.add_frame(anim, tex)


func _fit_scale() -> void:
	var tex := load("%s1.png" % IDLE_DIR) as Texture2D
	if tex == null or _sprite == null:
		return
	var h := float(tex.get_size().y)
	if h > 0.0:
		var s := SPRITE_HEIGHT / h
		_sprite.scale = Vector2(s, s)


func _physics_process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Node2D
		return
	var speed_mult: float = 1.0
	if player.has_method("stat"):
		speed_mult = float(player.stat("brother_speed_mult"))
	var cap: float = 260.0 + float(player.stat("move_speed")) * 1.05
	var desired := global_position
	match mode:
		"roam":
			desired = _roam_target(speed_mult, delta)
		"anchor":
			desired = _anchor_target()
		_:
			_angle += orbit_dir * orbit_speed * maxf(0.2, speed_mult) * delta
			desired = player.global_position + Vector2(cos(_angle), sin(_angle)) * orbit_radius
	velocity = (desired - global_position) * 5.5
	if velocity.length() > cap:
		velocity = velocity.normalized() * cap
	move_and_slide()
	_update_animation()


## 游走：靠近最近的敌人并绕着它转，把输出铺开
func _roam_target(speed_mult: float, delta: float) -> Vector2:
	var target: Enemy = null
	var best := 460.0 * 460.0
	for e in Enemy.get_active():
		if e.is_dead:
			continue
		var d := global_position.distance_squared_to(e.global_position)
		if d < best:
			best = d
			target = e
	if target == null:
		_angle += orbit_dir * orbit_speed * maxf(0.2, speed_mult) * delta
		return player.global_position + Vector2(cos(_angle), sin(_angle)) * orbit_radius
	_angle += orbit_dir * orbit_speed * 1.6 * maxf(0.2, speed_mult) * delta
	return target.global_position + Vector2(cos(_angle), sin(_angle)) * 52.0


## 驻守：钉在锚点；兄跑太远时自动召回，避免永久断链
func _anchor_target() -> Vector2:
	if global_position.distance_to(player.global_position) > 300.0:
		_anchor = player.global_position + Vector2(cos(_angle), sin(_angle)) * orbit_radius
	return _anchor


func set_mode(new_mode: String) -> void:
	mode = new_mode
	match new_mode:
		"roam": mode_name = "游走"
		"anchor": mode_name = "驻守"
		_: mode_name = "环绕"
	if new_mode == "anchor":
		_anchor = global_position


func _update_animation() -> void:
	if _sprite == null:
		return
	if velocity.length_squared() > 2500.0:
		if _sprite.animation != &"run":
			_sprite.play("run")
	else:
		if _sprite.animation != &"idle":
			_sprite.play("idle")
	if velocity.x < -8.0:
		_sprite.flip_h = true
	elif velocity.x > 8.0:
		_sprite.flip_h = false


func set_orbit(radius: float, speed: float) -> void:
	orbit_radius = radius
	orbit_speed = speed
