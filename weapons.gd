## 武器管理器与全部武器实现
##
## 单人制（弟已移除），所有武器都以 player 为宿主。
## 每种武器是一个 Node2D 内部类，由管理器统一 tick，
## 这样暂停整棵场景树时所有武器会一起停住。
##
## ── 视觉改造（2026-10-23）──
## 武器外观从 ColorRect 色块升级为本仓生成的贴图（_artgen.py，CC0）：
## 回风煞刃 = 金身红箍真棍形；香蕉回旋镖 / 毫毛针 / 桃炮弹各有其形；
## 筋斗云 = 脚下留下的一团团云朵（不再是整圈光环）；
## 莲台 = 真正的莲花瓣。所有贴图集中在 assets/weapons/。
class_name WeaponManager
extends Node2D

const TEX_STAFF: Texture2D = preload("res://assets/weapons/staff.png")
const TEX_GLOW: Texture2D = preload("res://assets/weapons/glow.png")
const TEX_BANANA: Texture2D = preload("res://assets/weapons/banana.png")
const TEX_NEEDLE: Texture2D = preload("res://assets/weapons/needle.png")
const TEX_PEACH: Texture2D = preload("res://assets/weapons/peach.png")
const TEX_CLOUD: Texture2D = preload("res://assets/weapons/cloud.png")
const TEX_LOTUS: Texture2D = preload("res://assets/weapons/lotus.png")

var player: Node2D = null
var _weapons: Array[WeaponBase] = []
var _sfx_cd: float = 0.0


# ================= 管理器 =================

func _process(delta: float) -> void:
	if _sfx_cd > 0.0:
		_sfx_cd -= delta
	# 演武录：tick 前把伤害来源切到这件兵器。循环结束后**不清空**——
	# 回旋镖/毫毛针这类飞行物是独立节点，在它们自己的 _process 里命中，
	# 那时要能落到"最后一件 tick 过的兵器"头上，否则单兵器局里所有弹体伤害
	# 都会被记成"其他"，构成面板会直接误导玩家。
	for w in _weapons:
		if w != null and is_instance_valid(w):
			RunStats.set_source(w.weapon_id)
			w.tick(delta)


func setup(p: Node2D) -> void:
	player = p


func world() -> Node2D:
	return get_tree().get_first_node_in_group("arena") as Node2D


## 读取玩家属性。player 声明为 Node2D（避免与 player.gd 形成类型循环依赖），
## 所以这里统一收口，保证返回值是明确的 float 而不是 Variant。
func pstat(key: String) -> float:
	if player == null or not player.has_method("stat"):
		return 0.0
	return float(player.stat(key))


## 当前煞意占满值的比例（0–1）。
## player 声明为 Node2D 以避免与 player.gd 形成类型循环依赖，故这里动态取值；
## WILL_MAX 是脚本常量，取不到时退回 100.0，保证分母永不为 0。
func will_ratio() -> float:
	if player == null:
		return 0.0
	var b := float(player.get("will"))
	var bmax := float(player.get("WILL_MAX"))
	if bmax <= 0.0:
		bmax = 100.0
	return clampf(b / bmax, 0.0, 1.0)


## 根据已拥有的升级同步武器实例与等级
func sync_levels(owned: Dictionary) -> void:
	for key in owned:
		var id := String(key)
		if not id.begins_with("w_"):
			continue
		var wid := id.substr(2)
		var lv := int(owned[key])
		var found: WeaponBase = null
		for w in _weapons:
			if w != null and w.weapon_id == wid:
				found = w
				break
		var evo := int(owned.get("e_" + wid, 0)) > 0
		if found == null:
			found = _make_weapon(wid)
			if found == null:
				continue
			found.weapon_id = wid
			add_child(found)
			_weapons.append(found)
		found.attach(self, lv, evo)


func get_weapons() -> Array[WeaponBase]:
	return _weapons


func _make_weapon(wid: String) -> WeaponBase:
	match wid:
		"staff": return OrbitStaff.new()
		"boomerang": return Boomerang.new()
		"aura": return Aura.new()
		"needle": return Needle.new()
		"cannon": return Cannon.new()
		"thunder": return Thunder.new()
		"lotus": return Lotus.new()
		"cloud": return Cloud.new()
		"bow": return Bow.new()
	return null


## 统一伤害入口：处理暴击、撕裂、减速、音效节流
func deal(enemy: Enemy, base: float, from_pos: Vector2, knock: float, extra_mult: float = 1.0) -> void:
	if enemy == null or not is_instance_valid(enemy) or enemy.is_dead:
		return
	if player == null:
		return
	# 煞意加成：把"持续进攻"直接兑换成输出，而不只是攒大招。
	# will_damage 基础为 1.0，被动卡每层 +0.10；will_ratio 为当前煞意占比。
	var will_mult := 1.0 + (pstat("will_damage") - 1.0) * will_ratio()
	var dmg := base * pstat("damage_mult") * extra_mult * will_mult
	var crit := randf() < pstat("crit")
	if crit:
		dmg *= pstat("crit_mult")
	enemy.apply_damage(dmg, knock * pstat("knockback_mult"), from_pos, crit)
	# 每一下命中都推进煞意 —— 这是"打中人才涨，停手就掉"的充能入口。
	if player != null and player.has_method("add_will"):
		player.add_will(1.3)
	if pstat("dot_damage") > 0.0:
		enemy.apply_dot(pstat("dot_damage"), 3.0)
	if pstat("slow_on_hit") > 0.0:
		enemy.apply_slow(pstat("slow_on_hit"), 1.2)
	if _sfx_cd <= 0.0:
		_sfx_cd = 0.06
		if crit:
			Sfx.play_crit()
		else:
			Sfx.play_hit()


func nearest_enemy(from: Vector2, max_dist: float = 100000.0) -> Enemy:
	var best: Enemy = null
	var best_d := max_dist * max_dist
	for e in Enemy.get_active():
		if e.is_dead:
			continue
		var d := from.distance_squared_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best


func spawn_projectile(node: Node2D, pos: Vector2) -> void:
	var w := world()
	if w == null:
		w = self
	w.add_child(node)
	node.global_position = pos


# ================= 基类 =================

class WeaponBase extends Node2D:
	var weapon_id: String = ""
	var level: int = 1
	var mgr: WeaponManager = null
	var timer: float = 0.0
	## 通灵形态开关（v0.7）。由 sync_levels 依据 owned["e_<兵器>"] 写入。
	## 刻意放在基类而不是每个子类各存一份：所有子类的"是否通灵"判定、
	## 测试断言、UI 读取都走同一个字段，不会出现两套真值。
	var evolved: bool = false

	func attach(m: WeaponManager, lv: int, evo: bool = false) -> void:
		mgr = m
		level = lv
		# 先落标志再重建外观：on_attach 里会按 evolved 决定节点数量与配色
		evolved = evo
		on_attach()

	## 通灵后的通用配色：整体镀一层金，让"练成了"这件事在混战里看得出来。
	func evolve_modulate() -> Color:
		return Color(1.0, 0.94, 0.62, 1.0) if evolved else Color(1, 1, 1, 1)

	## 当前形态的"强度快照"：把这件兵器此刻的关键数值摊成一个字典。
	##
	## content_test 用它断言通灵前后数值确实变了。这一点必须显式检查：
	## evolved 只是一个 bool，`evolved = true` 写进去但没有任何分支去读它，
	## 是既不报错也不崩的典型静默失效——玩家只会觉得"通灵了但好像没区别"。
	## 基类只给出最小实现，各子类必须覆盖并把真正参与战斗的数值放进来。
	func power_snapshot() -> Dictionary:
		return {"level": float(level), "evolved": 1.0 if evolved else 0.0}

	func on_attach() -> void:
		pass

	func tick(_delta: float) -> void:
		pass

	func origin_node() -> Node2D:
		return mgr.player

	func area() -> float:
		if mgr == null or mgr.player == null:
			return 1.0
		return mgr.pstat("area_mult")

	func cooldown(v: float) -> float:
		if mgr == null or mgr.player == null:
			return v
		return maxf(0.08, v * mgr.pstat("cd_mult"))

	func clear_visuals() -> void:
		for c in get_children():
			remove_child(c)
			c.queue_free()


# ================= 1. 回风煞刃回旋棍 =================

class OrbitStaff extends WeaponBase:
	## 公转角：棒体绕主角转的方位。
	var _orbit: float = 0.0
	## 自转角：棒体自身翻转的朝向。与公转解耦——这就是"既自转又公转"的来源。
	var _spin: float = 0.0
	## 每根棒体命中同一敌人的冷却，避免自转扫过时被当成高频连击秒杀。
	var _hit_cd: Dictionary = {}

	# ---- 通灵「定海神针」：多一根、更长更厚、扫得更密 ----
	func _count() -> int:
		var c := 1 + (level - 1) / 2
		return c + 1 if evolved else c

	func _len() -> float:
		return 40.0 * (1.28 if evolved else 1.0) * area()

	func _thick() -> float:
		return 9.0 * (1.25 if evolved else 1.0) * area()

	func _radius() -> float:
		return (58.0 + 5.5 * float(level - 1)) * area()

	func _orbit_spd() -> float:
		return 2.5 + 0.22 * float(level - 1)

	func _spin_spd() -> float:
		return 16.0 + 0.8 * float(level - 1)

	func _dmg() -> float:
		var d := 15.0 + 5.0 * float(level - 1)
		return d * (1.35 if evolved else 1.0)

	## 同一敌人的再命中间隔。通灵后缩短，让"多一根 + 更密"真正换算成输出。
	func _hit_gap() -> float:
		return 0.34 if evolved else 0.5

	func power_snapshot() -> Dictionary:
		return {
			"level": float(level), "evolved": 1.0 if evolved else 0.0,
			"blades": float(_count()), "dmg": _dmg(), "len": _len(), "hit_gap": _hit_gap(),
		}

	func on_attach() -> void:
		clear_visuals()
		# 每根棒体一对节点：glow（柔光晕）在下、blade（回风煞刃贴图）在上。
		var count := _count()
		for i in range(count):
			var glow := Sprite2D.new()
			glow.texture = TEX_GLOW
			glow.modulate = Color(1.0, 0.92, 0.42, 0.75) if evolved else Color(1.0, 0.78, 0.28, 0.55)
			glow.z_index = 3
			add_child(glow)
			var blade := Sprite2D.new()
			blade.texture = TEX_STAFF
			blade.z_index = 4
			blade.modulate = evolve_modulate()
			add_child(blade)
		# 重置公转/自转相位，重挂武器时清零，避免跨轮相位泄漏。
		_orbit = 0.0
		_spin = 0.0

	func tick(delta: float) -> void:
		var o := origin_node()
		if o == null:
			return
		var count := _count()
		var orbit_spd := _orbit_spd()
		# 自转角速度：棒体自身翻滚，明显快于公转，让"自己旋转"看得见。
		# 2026-10-19 用户反馈：先"快一点"（5.0→8.0），后"加快很多"（8.0→16.0）。
		# 公转 orbit_spd 保持不变，只调自转。
		var spin_spd := _spin_spd()
		_orbit += orbit_spd * delta
		_spin += spin_spd * delta
		var step := TAU / float(count)
		var radius := _radius()
		var len := _len()
		var thick := _thick()
		var center := o.global_position
		var half_len := len * 0.5
		var half_thick := thick * 0.5
		var dmg := _dmg()

		# —— 视觉：每根棒体按公转方位排布，再按自转朝向翻转 ——
		# 贴图原始 176×26，按命中线段长度等比缩放：看得见的棒长 = 打得到的棒长。
		var tex_len := float(TEX_STAFF.get_size().x)
		for i in range(count):
			var orb := _orbit + step * float(i)
			var pos := Vector2(cos(orb), sin(orb)) * radius
			# 该棒体自转相位：统一 _spin 加每根固定偏移，视觉与判定一致。
			var sp := _spin + float(i) * 0.5
			var glow := get_child(i * 2) as Sprite2D
			var blade := get_child(i * 2 + 1) as Sprite2D
			if glow != null:
				glow.position = pos
				glow.rotation = sp
				glow.scale = Vector2.ONE * (len * 1.7) / float(TEX_GLOW.get_size().x)
			if blade != null:
				blade.position = pos
				blade.rotation = sp
				blade.scale = Vector2.ONE * len / tex_len

		# —— 命中：只有敌人真正蹭到棒体（线段）才扣血，不再是环形 AoE ——
		for e in Enemy.get_active():
			if e.is_dead:
				continue
			var hit_blade_pos := Vector2.ZERO
			var hit := false
			for i in range(count):
				var orb := _orbit + step * float(i)
				var pos := Vector2(cos(orb), sin(orb)) * radius
				# 棒体在世界中的中心 = 主角位置 + 公转偏移
				var blade_world := center + pos
				var sp := _spin + float(i) * 0.5
				# 棒体长条的两个端点（沿自转方向延伸 half_len）
				var dir := Vector2(cos(sp), sin(sp))
				var p1 := blade_world + dir * half_len
				var p2 := blade_world - dir * half_len
				# 敌人中心到棒体线段的距离 ≤ 半厚 + 敌人碰撞半径 → 接触
				if _seg_dist(e.global_position, p1, p2) <= half_thick + e.hit_radius:
					hit = true
					hit_blade_pos = blade_world
					break
			if not hit:
				continue
			var id := e.get_instance_id()
			if _hit_cd.has(id) and float(_hit_cd[id]) > 0.0:
				continue
			mgr.deal(e, dmg, hit_blade_pos, 150.0)
			_hit_cd[id] = _hit_gap()
		_decay(delta)

	## 点到线段最短距离：用于棒体（线段）与敌人的真实接触判定。
	func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
		var ab: Vector2 = b - a
		var denom: float = ab.dot(ab)
		if denom < 0.0001:
			return p.distance_to(a)
		var t: float = (p - a).dot(ab) / denom
		if t < 0.0:
			t = 0.0
		elif t > 1.0:
			t = 1.0
		var proj: Vector2 = a + ab * t
		return p.distance_to(proj)

	func _decay(delta: float) -> void:
		var to_erase: Array = []
		for k in _hit_cd:
			_hit_cd[k] = float(_hit_cd[k]) - delta
			if float(_hit_cd[k]) <= 0.0:
				to_erase.append(k)
		for k in to_erase:
			_hit_cd.erase(k)


# ================= 2. 香蕉回旋镖 =================

class Boomerang extends WeaponBase:
	# 通灵「千钧蕉轮」：一次三枚、穿透大增、出手更勤、飞得更远
	func _count() -> int:
		return (1 + (level - 1) / 3) + (2 if evolved else 0)

	func _dmg() -> float:
		return (20.0 + 6.0 * float(level - 1)) * (1.25 if evolved else 1.0)

	func _pierce() -> int:
		return (2 + level / 2) + (8 if evolved else 0)

	func _range() -> float:
		return (230.0 + 16.0 * float(level - 1)) * area() * (1.15 if evolved else 1.0)

	func _cd() -> float:
		return maxf(0.55, 1.75 - 0.06 * float(level - 1)) * (0.85 if evolved else 1.0)

	func power_snapshot() -> Dictionary:
		return {
			"level": float(level), "evolved": 1.0 if evolved else 0.0,
			"count": float(_count()), "dmg": _dmg(), "pierce": float(_pierce()), "range": _range(),
		}

	func tick(delta: float) -> void:
		var o := origin_node()
		if o == null:
			return
		timer -= delta
		if timer > 0.0:
			return
		timer = cooldown(_cd())
		var count := _count()
		var dmg := _dmg()
		var pierce := _pierce()
		var rng := _range()
		var dirv := Vector2.RIGHT
		var _facing: Variant = o.get("facing")
		if _facing is Vector2:
			dirv = _facing as Vector2
		for i in range(count):
			var a := dirv.angle() + (float(i) - float(count - 1) * 0.5) * 0.45
			var shot := BoomerangShot.new()
			shot.setup(mgr, dmg, pierce, rng, Vector2(cos(a), sin(a)), evolved)
			mgr.spawn_projectile(shot, o.global_position)


class BoomerangShot extends Node2D:
	var mgr: WeaponManager = null
	var dmg: float = 0.0
	var pierce: int = 1
	var dist_max: float = 200.0
	var dir: Vector2 = Vector2.RIGHT
	var travelled: float = 0.0
	var returning: bool = false
	var hits: Dictionary = {}
	var spin: float = 0.0
	var _spr: Sprite2D = null

	func setup(m: WeaponManager, d: float, p: int, dist: float, direction: Vector2, evo: bool = false) -> void:
		mgr = m
		dmg = d
		pierce = p
		dist_max = dist
		dir = direction.normalized()
		var ar := mgr.pstat("area_mult")
		_spr = Sprite2D.new()
		_spr.texture = TEX_BANANA
		_spr.scale = Vector2.ONE * (22.0 * ar) / float(TEX_BANANA.get_size().x)
		if evo:
			_spr.scale *= 1.18
			_spr.modulate = Color(1.0, 0.90, 0.55, 1.0)
		_spr.z_index = 6
		add_child(_spr)

	func _process(delta: float) -> void:
		spin += delta * 22.0
		if _spr != null:
			_spr.rotation = spin
		if mgr == null:
			return
		var speed := 540.0
		if not returning:
			global_position += dir * speed * delta
			travelled += speed * delta
			if travelled >= dist_max:
				returning = true
		else:
			var target := mgr.player.global_position
			global_position = global_position.move_toward(target, speed * 1.15 * delta)
			if global_position.distance_to(target) < 16.0:
				queue_free()
				return
		_check_hits()
		if not returning and travelled > dist_max * 3.0:
			queue_free()

	func _check_hits() -> void:
		var ar := mgr.pstat("area_mult")
		var r := 20.0 * ar
		for e in Enemy.get_active():
			if e.is_dead:
				continue
			if global_position.distance_squared_to(e.global_position) > (r + e.hit_radius) * (r + e.hit_radius):
				continue
			var id := e.get_instance_id()
			var n := int(hits.get(id, 0))
			if n >= pierce:
				continue
			hits[id] = n + 1
			mgr.deal(e, dmg, global_position, 120.0)


# ================= 3. 玄阴气环光环 =================

class Aura extends WeaponBase:
	var _acc: float = 0.0

	func on_attach() -> void:
		queue_redraw()

	# 通灵「灼日桃环」：范围 +35%、灼烧频率加快（结算间隔缩短）、伤害 +70%
	func _tick_gap() -> float:
		return 0.28 if evolved else 0.4

	func _draw() -> void:
		var r := radius()
		# 内层 + 外层双环（通灵时再叠一圈），玉色转赤——
		# "桃环"烧到通灵已经不是补品了，是日头。
		if evolved:
			draw_circle(Vector2.ZERO, r, Color(1.0, 0.42, 0.30, 0.16))
			draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, Color(1.0, 0.62, 0.32, 0.85), 4.0, true)
			draw_arc(Vector2.ZERO, r * 0.62, 0.0, TAU, 40, Color(1.0, 0.86, 0.45, 0.70), 3.0, true)
		else:
			draw_circle(Vector2.ZERO, r, Color(1.0, 0.55, 0.72, 0.16))
			draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, Color(1.0, 0.65, 0.80, 0.75), 3.0, true)

	func radius() -> float:
		return (66.0 + 9.0 * float(level - 1)) * area() * (1.35 if evolved else 1.0)

	func _dps() -> float:
		return (7.0 + 2.6 * float(level - 1)) * (1.7 if evolved else 1.0)

	func power_snapshot() -> Dictionary:
		return {
			"level": float(level), "evolved": 1.0 if evolved else 0.0,
			"radius": radius(), "dps": _dps(), "tick_gap": _tick_gap(),
		}

	func tick(delta: float) -> void:
		var o := origin_node()
		if o == null:
			return
		_acc += delta
		if _acc < _tick_gap():
			return
		_acc = 0.0
		var dps := _dps()
		var r := radius()
		var center := o.global_position
		for e in Enemy.get_active():
			if e.is_dead:
				continue
			if center.distance_squared_to(e.global_position) > r * r:
				continue
			mgr.deal(e, dps * _tick_gap(), center, 0.0)


# ================= 4. 毫毛针 =================

class Needle extends WeaponBase:
	# 通灵「万针归宗」：三重针雨，穿透目标更多、索敌更远
	func _count() -> int:
		return (1 + (level - 1) / 2) + (2 if evolved else 0)

	func _dmg() -> float:
		return (13.0 + 4.0 * float(level - 1)) * (1.2 if evolved else 1.0)

	func _pierce() -> int:
		return (1 + level / 4) + (4 if evolved else 0)

	func _seek_range() -> float:
		return 620.0 * (1.2 if evolved else 1.0)

	func power_snapshot() -> Dictionary:
		return {
			"level": float(level), "evolved": 1.0 if evolved else 0.0,
			"count": float(_count()), "dmg": _dmg(), "pierce": float(_pierce()), "seek": _seek_range(),
		}

	func tick(delta: float) -> void:
		var o := origin_node()
		if o == null:
			return
		timer -= delta
		if timer > 0.0:
			return
		timer = cooldown(maxf(0.32, 1.05 - 0.055 * float(level - 1)))
		var count := _count()
		var dmg := _dmg()
		var pierce := _pierce()
		var from := o.global_position
		for _i in range(count):
			var target := mgr.nearest_enemy(from, _seek_range())
			var dirv := Vector2.RIGHT
			if target != null:
				dirv = (target.global_position - from).normalized()
			else:
				dirv = Vector2.from_angle(randf() * TAU)
			var shot := NeedleShot.new()
			shot.setup(mgr, dmg, pierce, dirv, evolved)
			mgr.spawn_projectile(shot, from)


class NeedleShot extends Node2D:
	var mgr: WeaponManager = null
	var dmg: float = 0.0
	var pierce: int = 1
	var dir: Vector2 = Vector2.RIGHT
	var life: float = 0.0
	var hits: Dictionary = {}
	var _spr: Sprite2D = null

	func setup(m: WeaponManager, d: float, p: int, direction: Vector2, evo: bool = false) -> void:
		mgr = m
		dmg = d
		pierce = p
		dir = direction.normalized()
		rotation = dir.angle()
		var ar := mgr.pstat("area_mult")
		_spr = Sprite2D.new()
		_spr.texture = TEX_NEEDLE
		_spr.scale = Vector2.ONE * (22.0 * ar) / float(TEX_NEEDLE.get_size().x)
		if evo:
			_spr.scale *= 1.15
			_spr.modulate = Color(0.78, 0.95, 1.0, 1.0)
		_spr.z_index = 6
		add_child(_spr)

	func _process(delta: float) -> void:
		life += delta
		if mgr == null or life > 1.8:
			queue_free()
			return
		var target := mgr.nearest_enemy(global_position, 420.0)
		if target != null:
			var want := (target.global_position - global_position).normalized()
			dir = dir.lerp(want, 5.0 * delta).normalized()
			rotation = dir.angle()
		global_position += dir * 520.0 * delta
		var ar := mgr.pstat("area_mult")
		var r := 15.0 * ar
		for e in Enemy.get_active():
			if e.is_dead:
				continue
			if global_position.distance_squared_to(e.global_position) > (r + e.hit_radius) * (r + e.hit_radius):
				continue
			var id := e.get_instance_id()
			var n := int(hits.get(id, 0))
			if n >= pierce:
				continue
			hits[id] = n + 1
			mgr.deal(e, dmg, global_position, 60.0)
			if int(hits[id]) >= pierce:
				queue_free()
				return


# ================= 5. 桃炮（弟的武器） =================

class Cannon extends WeaponBase:
	# 通灵「破界回风煞刃」：双发、范围 +50%、伤害 +40%
	func _dmg() -> float:
		return (30.0 + 9.0 * float(level - 1)) * (1.4 if evolved else 1.0)

	func _radius() -> float:
		return (52.0 + 5.0 * float(level - 1)) * area() * (1.5 if evolved else 1.0)

	func power_snapshot() -> Dictionary:
		return {
			"level": float(level), "evolved": 1.0 if evolved else 0.0,
			"dmg": _dmg(), "radius": _radius(), "shots": 2.0 if evolved else 1.0,
		}

	func tick(delta: float) -> void:
		var o := origin_node()
		if o == null:
			return
		timer -= delta
		if timer > 0.0:
			return
		timer = cooldown(maxf(0.5, 2.0 - 0.09 * float(level - 1)))
		var target := mgr.nearest_enemy(o.global_position, 700.0)
		if target == null:
			return
		var dmg := _dmg()
		var radius := _radius()
		var shot := CannonShot.new()
		shot.setup(mgr, dmg, radius, target.global_position, evolved)
		mgr.spawn_projectile(shot, o.global_position)
		if evolved:
			var second: Enemy = null
			var best_d := 700.0 * 700.0
			for e in Enemy.get_active():
				if e.is_dead or e == target:
					continue
				var d := o.global_position.distance_squared_to(e.global_position)
				if d < best_d:
					best_d = d
					second = e
			if second != null:
				var shot2 := CannonShot.new()
				shot2.setup(mgr, dmg, radius, second.global_position, true)
				mgr.spawn_projectile(shot2, o.global_position)


class CannonShot extends Node2D:
	var mgr: WeaponManager = null
	var dmg: float = 0.0
	var radius: float = 50.0
	var target_pos: Vector2 = Vector2.ZERO
	var life: float = 0.0
	var _spr: Sprite2D = null

	func setup(m: WeaponManager, d: float, r: float, target: Vector2, evo: bool = false) -> void:
		mgr = m
		dmg = d
		radius = r
		target_pos = target
		_spr = Sprite2D.new()
		_spr.texture = TEX_PEACH
		_spr.scale = Vector2.ONE * 26.0 / float(TEX_PEACH.get_size().x)
		if evo:
			_spr.scale *= 1.3
			_spr.modulate = Color(1.0, 0.85, 0.45, 1.0)
		_spr.z_index = 6
		add_child(_spr)

	func _process(delta: float) -> void:
		life += delta
		if mgr == null:
			return
		global_position = global_position.move_toward(target_pos, 460.0 * delta)
		if _spr != null:
			_spr.rotation += delta * 9.0
		if global_position.distance_to(target_pos) < 12.0 or life > 2.5:
			_explode()

	func _explode() -> void:
		var center := global_position
		for e in Enemy.get_active():
			if e.is_dead:
				continue
			if center.distance_squared_to(e.global_position) > (radius + e.hit_radius) * (radius + e.hit_radius):
				continue
			mgr.deal(e, dmg, center, 220.0)
		var pool := get_tree().get_first_node_in_group("effect_pool")
		if pool != null:
			pool.spawn_burst(center, Color(1.0, 0.6, 0.75, 0.95), 10, 190.0, 0.32)
			# 莲花/玄阴气环系是粉色：复用金色范围表，tint 成粉
			if pool.has_method("spawn_fx"):
				pool.spawn_fx("bloom", center, 1.0, Color(1.0, 0.66, 0.82))
				# 回风煞刃冲击的落点补一记像素爆炸：原来只有粒子点和一层粉，落点不够"实"
				pool.spawn_fx("pow", center, 0.9)
		queue_free()


# ================= 6. 雷霆云 =================

class Thunder extends WeaponBase:
	# 通灵「九霄雷动」：多劈两道、落下更快、炸点更大
	func _strikes() -> int:
		return (1 + (level - 1) / 3) + (2 if evolved else 0)

	func _dmg() -> float:
		return (45.0 + 14.0 * float(level - 1)) * (1.35 if evolved else 1.0)

	func _radius() -> float:
		return (66.0 + 6.0 * float(level - 1)) * area() * (1.25 if evolved else 1.0)

	func power_snapshot() -> Dictionary:
		return {
			"level": float(level), "evolved": 1.0 if evolved else 0.0,
			"strikes": float(_strikes()), "dmg": _dmg(), "radius": _radius(),
		}

	func tick(delta: float) -> void:
		var o := origin_node()
		if o == null:
			return
		timer -= delta
		if timer > 0.0:
			return
		timer = cooldown(maxf(0.6, 2.4 - 0.1 * float(level - 1)))
		var strikes := _strikes()
		var dmg := _dmg()
		var radius := _radius()
		var used: Array = []
		for _i in range(strikes):
			var target := _pick_target(o.global_position, used)
			if target == null:
				break
			used.append(target.get_instance_id())
			var marker := StrikeMarker.new()
			marker.setup(mgr, dmg, radius, target, evolved)
			mgr.spawn_projectile(marker, target.global_position)

	func _pick_target(from: Vector2, used: Array) -> Enemy:
		var best: Enemy = null
		var best_d := 720.0 * 720.0
		for e in Enemy.get_active():
			if e.is_dead:
				continue
			if used.has(e.get_instance_id()):
				continue
			var d := from.distance_squared_to(e.global_position)
			if d < best_d:
				best_d = d
				best = e
		return best


class StrikeMarker extends Node2D:
	var mgr: WeaponManager = null
	var dmg: float = 0.0
	var radius: float = 60.0
	var target: Enemy = null
	var wait: float = 0.42
	var done: bool = false
	var evo: bool = false

	func setup(m: WeaponManager, d: float, r: float, t: Enemy, ev: bool = false) -> void:
		mgr = m
		dmg = d
		radius = r
		target = t
		evo = ev
		wait = 0.30 if ev else 0.42

	func _process(delta: float) -> void:
		wait -= delta
		if target != null and is_instance_valid(target):
			global_position = target.global_position
		queue_redraw()
		if wait <= 0.0 and not done:
			done = true
			_strike()
			queue_free()

	func _strike() -> void:
		var center := global_position
		for e in Enemy.get_active():
			if e.is_dead:
				continue
			if center.distance_squared_to(e.global_position) > (radius + e.hit_radius) * (radius + e.hit_radius):
				continue
			mgr.deal(e, dmg, center, 180.0)
			# 通灵后雷印会留下焦痕：一段真实的持续伤害，不只是视觉。
			if evo:
				e.apply_dot(dmg * 0.18, 2.5)
		var pool := get_tree().get_first_node_in_group("effect_pool")
		if pool != null:
			pool.spawn_burst(center, Color(0.6, 0.8, 1.0, 0.95), 12, 210.0, 0.3)
			if pool.has_method("spawn_fx"):
				pool.spawn_fx("bolt", center)
		# 落雷闪光：一道锯齿闪电，0.14 秒即逝
		if mgr != null:
			var bolt := BoltFlash.new()
			mgr.spawn_projectile(bolt, center)
		Sfx.play_burst()

	func _draw() -> void:
		var r := radius
		var alpha := 0.25 + 0.35 * absf(sin(wait * 18.0))
		draw_circle(Vector2.ZERO, r, Color(0.5, 0.75, 1.0, alpha * 0.25))
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 32, Color(0.8, 0.92, 1.0, alpha + 0.2), 2.5, true)
		# 顶部预告小雷云（三团重叠）
		var bob := sin(wait * 20.0) * 2.0
		for off in [Vector2(-15, -r * 0.25 + bob), Vector2(0, -r * 0.38 + bob), Vector2(15, -r * 0.25 + bob)]:
			draw_circle(off, 11.0, Color(0.72, 0.82, 0.98, 0.60))
		draw_circle(Vector2(0, -r * 0.38 + bob), 7.0, Color(0.9, 0.95, 1.0, 0.65))


## 落雷闪光：纯视觉，锯齿闪电 0.14 秒淡出
class BoltFlash extends Node2D:
	var t: float = 0.0

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()
		if t > 0.14:
			queue_free()

	func _draw() -> void:
		var a := clampf(1.0 - t / 0.14, 0.0, 1.0)
		var h := 110.0
		var pts := PackedVector2Array([
			Vector2(-3, -h), Vector2(9, -h * 0.45), Vector2(2, -h * 0.45),
			Vector2(11, 0), Vector2(-2, -h * 0.10), Vector2(4, -h * 0.10),
			Vector2(-7, -h * 0.50), Vector2(0, -h * 0.50),
		])
		draw_colored_polygon(pts, Color(1.0, 0.97, 0.75, a))
		draw_polyline(
			PackedVector2Array([Vector2(-3, -h), Vector2(9, -h * 0.45), Vector2(2, -h * 0.45), Vector2(11, 0)]),
			Color(1.0, 1.0, 0.95, a * 0.9), 2.0
		)


# ================= 7. 同心莲台 =================
##
## 设计意图：让核心机制（煞意）不只服务于大招，也直接参与日常输出。
## 莲台把煞意值直接换算成持续伤害并绕自身旋转——
## 打得越凶，莲台越亮、越痛；停手躲一波，它立刻暗下去。
## （原为绕"兄与弟的中点"旋转，玩法改单人后改为绕自身。）
class Lotus extends WeaponBase:
	var _angle: float = 0.0
	var _acc: float = 0.0

	func on_attach() -> void:
		queue_redraw()

	func _draw() -> void:
		var r := damage_radius()
		# 淡光域（通灵后转成金印色）
		if evolved:
			draw_circle(Vector2.ZERO, r, Color(1.0, 0.88, 0.40, 0.16))
		else:
			draw_circle(Vector2.ZERO, r, Color(1.0, 0.85, 0.35, 0.09))
		# 像素莲花贴图（2026-10-23 换 AI 像素风贴图，随节点旋转缓转）
		var tex: Texture2D = TEX_LOTUS
		if tex != null:
			var tsz := tex.get_size()
			var draw_sz := tsz * (r * 1.84 / maxf(tsz.x, 1.0))
			draw_texture_rect(tex, Rect2(Vector2.ZERO - draw_sz * 0.5, draw_sz), false,
				Color(1.0, 0.96, 0.72, 0.96) if evolved else Color(1, 1, 1, 0.92))
		else:
			draw_circle(Vector2.ZERO, r * 0.5, Color(1.0, 0.60, 0.70, 0.5))

	func damage_radius() -> float:
		return (54.0 + 7.0 * float(level - 1)) * area() * (1.25 if evolved else 1.0)

	func _base_dmg() -> float:
		return (11.0 + 3.4 * float(level - 1)) * (1.4 if evolved else 1.0)

	func power_snapshot() -> Dictionary:
		return {
			"level": float(level), "evolved": 1.0 if evolved else 0.0,
			"radius": damage_radius(), "orbit": orbit_radius(), "base_dmg": _base_dmg(),
		}

	func orbit_radius() -> float:
		return (44.0 + 5.0 * float(level - 1)) * area() * (1.1 if evolved else 1.0)

	## 伤害随煞意缩放：普通 0.45→1.9 倍；通灵「莲华心印」0.55→2.6 倍。
	## 通灵刻意把两端都抬高：停手时的下限不至于太惨，
	## 而打满时的上限才配得上"把一件兵器练成另一件"这件事。
	func will_scale() -> float:
		if mgr == null:
			return 1.0
		if evolved:
			return 0.55 + 2.05 * mgr.will_ratio()
		return 0.45 + 1.45 * mgr.will_ratio()

	func tick(delta: float) -> void:
		var o := origin_node()
		if o == null or mgr == null:
			return

		var center := o.global_position
		# 通灵后逆旋：两朵莲台（视觉上仍是同一朵）看得出"换了套心法"
		var spin := (1.5 + 0.10 * float(level - 1)) * (1.25 if evolved else 1.0)
		_angle += delta * spin * (-1.0 if evolved else 1.0)
		global_position = center + Vector2(cos(_angle), sin(_angle)) * orbit_radius()
		# 花瓣缓慢反转，与公转形成层次感（伤害判定是圆形，不受旋转影响）
		rotation = -_angle * 0.6

		_acc += delta
		if _acc < 0.35:
			return
		_acc = 0.0
		var dmg := _base_dmg() * will_scale()
		var r := damage_radius()
		var c := global_position
		for e in Enemy.get_active():
			if e.is_dead:
				continue
			if c.distance_squared_to(e.global_position) > r * r:
				continue
			mgr.deal(e, dmg, c, 60.0)


# ================= 8. 筋斗云 =================
##
## 设计意图：balance_sim 三轮实测里，唯一撑到 256 秒的那局是被"敌人堆到 108 只"淹死的
## ——玩家缺的不是单体伤害，而是随走位持续生效的群体伤害。
## 筋斗云把"移动"这个本作最高频的动作直接兑换成输出：
## 每移动一段距离就在身后留下一片云，踩到的敌人持续掉血并被减速。
## 于是"边跑边打"从被动逃命变成了主动的拉怪与割草手段。
class Cloud extends WeaponBase:
	## 每移动这么远落一片云。约等于 0.2 秒的常规移动距离，
	## 刻意设得比闪避位移小，让一次闪避能拉出一条完整的云带。
	const DROP_DIST: float = 38.0
	const TICK: float = 0.4

	var _last_pos: Vector2 = Vector2.ZERO
	var _has_last: bool = false
	var _patches: Array[Node2D] = []

	func damage() -> float:
		return (8.0 + 2.4 * float(level - 1)) * (1.5 if evolved else 1.0)

	func radius() -> float:
		return (42.0 + 4.5 * float(level - 1)) * area() * (1.15 if evolved else 1.0)

	func slow_amount() -> float:
		# 通灵后减速更深，但留 0.65 上限：完全定住的敌人会让后期失去读图的必要
		return minf((0.18 + 0.03 * float(level - 1)) + (0.12 if evolved else 0.0), 0.65)

	func life() -> float:
		return (3.0 + 0.25 * float(level - 1)) * (1.6 if evolved else 1.0)

	## 同屏云片上限。不设上限的话后期铺满屏幕，既拖帧率也遮视线。
	func max_patches() -> int:
		return (6 + level) * (2 if evolved else 1)

	func power_snapshot() -> Dictionary:
		return {
			"level": float(level), "evolved": 1.0 if evolved else 0.0,
			"dmg": damage(), "radius": radius(), "slow": slow_amount(),
			"life": life(), "patches": float(max_patches()),
		}

	func tick(_delta: float) -> void:
		var o := origin_node()
		if o == null or mgr == null:
			return
		var p := o.global_position
		if not _has_last:
			_last_pos = p
			_has_last = true
			return
		if p.distance_to(_last_pos) >= DROP_DIST:
			_last_pos = p
			_drop(p)
		# 云片已被回收但引用还在数组里，这里顺手清掉，避免数组无限增长
		for i in range(_patches.size() - 1, -1, -1):
			var n := _patches[i]
			if n == null or not is_instance_valid(n):
				_patches.remove_at(i)

	func _drop(pos: Vector2) -> void:
		while _patches.size() >= max_patches():
			var oldest := _patches[0]
			_patches.remove_at(0)
			if oldest != null and is_instance_valid(oldest):
				oldest.queue_free()
		var patch := CloudPatch.new()
		patch.setup(mgr, damage(), radius(), slow_amount(), life(), evolved)
		# 必须挂到竞技场而不是武器节点下：武器节点挂在玩家身上，
		# 挂在这里的云片会跟着玩家一起移动，变成"贴身光环"而不是"留下的痕迹"。
		mgr.spawn_projectile(patch, pos)
		_patches.append(patch)


class CloudPatch extends Node2D:
	var mgr: WeaponManager = null
	var dmg: float = 0.0
	var rad: float = 40.0
	var slow: float = 0.0
	var life: float = 3.0
	var age: float = 0.0
	var _tick: float = 0.0
	var evo: bool = false

	func setup(m: WeaponManager, d: float, r: float, s: float, l: float, ev: bool = false) -> void:
		mgr = m
		dmg = d
		rad = r
		slow = s
		life = l
		evo = ev
		queue_redraw()

	func _process(delta: float) -> void:
		life -= delta
		age += delta
		if life <= 0.0:
			queue_free()
			return
		_tick -= delta
		if _tick > 0.0:
			return
		_tick = Cloud.TICK
		for e in Enemy.get_active():
			if e.is_dead:
				continue
			if global_position.distance_squared_to(e.global_position) > (rad + e.hit_radius) * (rad + e.hit_radius):
				continue
			mgr.deal(e, dmg, global_position, 0.0)
			if slow > 0.0:
				e.apply_slow(slow, 0.7)

	## 云团外观（2026-10-23 重做）：脚下留下一小朵像素积云贴图（AI 像素风）——
	## 3 大 1 小错位叠放 + 底部投影，随生命周期淡出、轻轻起伏。不再是"整圈光环"。
	func _draw() -> void:
		# 尾段淡出：让玩家一眼看出哪朵云快消失了
		var a := clampf(life / 0.8, 0.0, 1.0)
		var wob := sin(age * 3.2) * 1.6
		var r := rad
		var tex: Texture2D = TEX_CLOUD
		if tex == null:
			draw_circle(Vector2.ZERO, r * 0.6, Color(0.90, 0.96, 1.0, 0.30 * a))
			return
		# 底部投影（云的"脚"）
		draw_circle(Vector2(0, r * 0.34 + wob), r * 0.72, Color(0.55, 0.76, 1.0, 0.10 * a))
		# 云团主体：左、中（大）、右、顶（小）——错位叠成一小朵积云
		var puffs := [
			[Vector2(-r * 0.46, r * 0.06 + wob * 0.7), r * 0.84],
			[Vector2(r * 0.46, r * 0.08 + wob * 0.7), r * 0.80],
			[Vector2(0, -r * 0.22 + wob), r * 1.04],
			[Vector2(-r * 0.14, -r * 0.42 + wob * 1.2), r * 0.60],
		]
		var tsz := tex.get_size()
		# 通灵「云海无涯」：云被日头晒成金边，远远看是一条铺到天边的云路
		var tint := Color(1.0, 0.92, 0.66, a) if evo else Color(1, 1, 1, a)
		for p in puffs:
			var off: Vector2 = p[0]
			var wdt: float = p[1]
			var hgt := wdt * tsz.y / maxf(tsz.x, 1.0)
			draw_texture_rect(tex, Rect2(off - Vector2(wdt, hgt) * 0.5, Vector2(wdt, hgt)), false, tint)


# ================= 9. 逐日弓（v0.9.2） =================
#
# 设计定位：九件兵器里没有一件"要你自己瞄准"的。毫毛针会追踪、桃炮会自己找落点，
# 全是松开手也能打的。逐日弓反过来——箭走直线、不追踪、飞得快、贯穿整条线，
# 站位对不对直接决定收益。它给"想主动打输出"的玩家一个出口，
# 又不至于变成需要精确操作的动作游戏：索敌仍然自动，玩家只需要挑时机站好。
#
# 与毫毛针的区别必须一眼看得出来，否则两件兵器会读成同一件：
#   针：短、慢、追踪、单发、穿透少
#   箭：长、快、直线、穿透多、命中瞬间人物有一个拉弓姿势

class Bow extends WeaponBase:
	## 已经拉满、等待出弦的箭。每项 {t, dir, dmg, pierce}。
	##
	## 刻意不用 create_timer：定时器的默认 process_always = true，
	## 暂停菜单打开时它照样倒数，一恢复就把箭放出去——
	## 而所有兵器都是靠 WeaponManager 的 tick 驱动的，暂停即停。
	## 这里自己数，和别的兵器共享同一套暂停语义。
	var _queue: Array = []

	## 拉弓到出弦的延迟。必须有：箭和人同一帧出去，看起来就是"凭空飞箭"。
	const DRAW_DELAY := 0.09

	# ---- 通灵「射日神弓」：一次三箭扇形，穿透更深、威力更高 ----
	func _count() -> int:
		return 1 + (2 if evolved else 0)

	func _dmg() -> float:
		return (20.0 + 6.5 * float(level - 1)) * (1.35 if evolved else 1.0)

	func _pierce() -> int:
		return (2 + level / 3) + (3 if evolved else 0)

	func _cd() -> float:
		return maxf(0.45, 1.05 - 0.06 * float(level - 1))

	func _range() -> float:
		return 780.0 * (1.15 if evolved else 1.0)

	func power_snapshot() -> Dictionary:
		return {
			"level": float(level), "evolved": 1.0 if evolved else 0.0,
			"dmg": _dmg(), "pierce": float(_pierce()), "shots": float(_count()), "cd": _cd(),
		}

	func on_attach() -> void:
		# 换等级会重建实例状态，没放出去的箭不能留着
		_queue.clear()

	func tick(delta: float) -> void:
		# 1) 先把拉满的箭放出去
		if not _queue.is_empty():
			var keep: Array = []
			for q in _queue:
				q["t"] = float(q["t"]) - delta
				if float(q["t"]) <= 0.0:
					_fire(q["dir"], float(q["dmg"]), int(q["pierce"]))
				else:
					keep.append(q)
			_queue = keep
		# 2) 冷却到了就重新拉弓
		var o := origin_node()
		if o == null:
			return
		timer -= delta
		if timer > 0.0:
			return
		timer = cooldown(_cd())
		var target := mgr.nearest_enemy(o.global_position, _range())
		if target == null:
			return
		var dirv := (target.global_position - o.global_position)
		if dirv.length_squared() < 0.0001:
			return
		dirv = dirv.normalized()
		var n := _count()
		for i in range(n):
			# 通灵后三箭等角散开；单发时角度恒为 0，不做无谓的旋转
			var ang := 0.0 if n <= 1 else deg_to_rad(-12.0 + 12.0 * float(i))
			_queue.append({
				"t": DRAW_DELAY, "dir": dirv.rotated(ang),
				"dmg": _dmg(), "pierce": _pierce(),
			})
		# 3) 人物举弓。这一步是这件兵器的"手感"所在，缺了就像箭凭空出现
		if mgr.player != null and mgr.player.has_method("play_bow_attack"):
			mgr.player.play_bow_attack(dirv)

	func _fire(dirv: Vector2, dmg: float, pierce: int) -> void:
		var o := origin_node()
		if o == null:
			return
		var shot := ArrowShot.new()
		shot.setup(mgr, dmg, pierce, dirv, evolved)
		# 箭从身体前方一点出弦：从脚底生成会在近身时穿过自己的贴图
		mgr.spawn_projectile(shot, o.global_position + dirv * 18.0)


class ArrowShot extends Node2D:
	var mgr: WeaponManager = null
	var dmg: float = 0.0
	var pierce: int = 1
	var dir: Vector2 = Vector2.RIGHT
	var life: float = 0.0
	var hits: Dictionary = {}
	var _spr: Sprite2D = null

	func setup(m: WeaponManager, d: float, p: int, direction: Vector2, evo: bool = false) -> void:
		mgr = m
		dmg = d
		pierce = p
		dir = direction.normalized()
		rotation = dir.angle()
		var ar := mgr.pstat("area_mult")
		_spr = Sprite2D.new()
		# 复用毫毛针的贴图（48x8）但只拉长不加厚：箭比针长一倍、细一圈，
		# 混战里也能分清"这是我的追踪针还是那条直线箭"
		_spr.texture = TEX_NEEDLE
		_spr.scale = Vector2(34.0 * ar / 48.0, 0.85 * ar)
		# 通灵后箭尖烧成日头色
		_spr.modulate = Color(1.0, 0.80, 0.42, 1.0) if evo else Color(1.0, 0.96, 0.74, 1.0)
		_spr.z_index = 6
		add_child(_spr)

	func _process(delta: float) -> void:
		life += delta
		if mgr == null or life > 1.4:
			queue_free()
			return
		global_position += dir * 980.0 * delta
		var r := 16.0 * mgr.pstat("area_mult")
		for e in Enemy.get_active():
			if e.is_dead:
				continue
			if global_position.distance_squared_to(e.global_position) > (r + e.hit_radius) * (r + e.hit_radius):
				continue
			var id := e.get_instance_id()
			var n := int(hits.get(id, 0))
			if n >= pierce:
				continue
			hits[id] = n + 1
			mgr.deal(e, dmg, global_position, 90.0)
			if int(hits[id]) >= pierce:
				queue_free()
				return
