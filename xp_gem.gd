## 经验桃：向玩家吸附的经验球
##
## 不依赖物理 Area，直接做距离判定 + 加速吸附，
## 上百个球同屏时开销也可控。
extends Node2D

const COLLECT_DIST := 22.0
const MAGNET_ACCEL := 1500.0
const MAX_SPEED := 900.0

static var _gem_tex: Texture2D = null

var xp_amount: int = 1

var _player: Node2D = null
var _vel: Vector2 = Vector2.ZERO
var _delay: float = 0.18
var _sprite: Sprite2D = null
var _bob: float = 0.0


func _ready() -> void:
	add_to_group("xp_gem")
	_player = get_tree().get_first_node_in_group("player") as Node2D
	_bob = randf() * TAU
	_sprite = Sprite2D.new()
	_sprite.texture = _get_texture()
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var tier := _tier()
	var s := 1.0
	match tier:
		0:
			_sprite.modulate = Color(0.35, 0.95, 1.0, 1.0)
			s = 0.9
		1:
			_sprite.modulate = Color(0.35, 0.6, 1.0, 1.0)
			s = 1.5
		2:
			_sprite.modulate = Color(1.0, 0.85, 0.25, 1.0)
			s = 2.0
	_sprite.scale = Vector2(s, s)
	_sprite.centered = true
	add_child(_sprite)


func _process(delta: float) -> void:
	if _delay > 0.0:
		_delay -= delta
		return
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node2D
		return
	var to_player := _player.global_position - global_position
	var dist := to_player.length()
	var magnet_val: Variant = _player.get("pickup_radius")
	var radius: float = 90.0
	if magnet_val != null:
		radius = float(magnet_val)
	if dist < COLLECT_DIST:
		if _player.has_method("gain_xp"):
			_player.gain_xp(xp_amount)
		_collected()
		return
	if dist < radius:
		var pull := 1.0 - dist / radius
		_vel += to_player.normalized() * MAGNET_ACCEL * delta * (0.4 + pull)
		if _vel.length() > MAX_SPEED:
			_vel = _vel.normalized() * MAX_SPEED
	else:
		_vel = _vel.move_toward(Vector2.ZERO, 900.0 * delta)
	global_position += _vel * delta
	_bob += delta * 6.0
	if _sprite != null:
		_sprite.position = Vector2(0.0, sin(_bob) * 2.5)
		_sprite.rotation += delta * 1.6


func _collected() -> void:
	if _player != null and _player.has_method("on_pickup"):
		_player.on_pickup()
	# 拾取瞬间一圈像素粒子；位置必须在 queue_free 之前取
	var pool := get_tree().get_first_node_in_group("effect_pool")
	if pool != null and pool.has_method("spawn_fx"):
		pool.spawn_fx("pickup", global_position)
	queue_free()


func _tier() -> int:
	if xp_amount >= 10:
		return 2
	if xp_amount >= 4:
		return 1
	return 0


static func _get_texture() -> Texture2D:
	if _gem_tex != null:
		return _gem_tex
	var size := 16
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in range(size):
		for x in range(size):
			var dx := absf(float(x) - 7.5) / 7.5
			var dy := absf(float(y) - 7.5) / 7.5
			var d := dx + dy
			if d <= 1.0:
				var a := clampf(1.15 - d * 0.9, 0.0, 1.0)
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
			else:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
	_gem_tex = ImageTexture.create_from_image(img)
	return _gem_tex
