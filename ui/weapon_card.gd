## 选兵器卡（v1.3）：一张卡 = 一把兵器的展示位
##
## 版式照用户提供的卡牌模板来做。槽位是按素材图量出来的比例，不是估的：
##   圆形区   x 0.17~0.83   y 0.135~0.465   （兵器立绘）
##   名牌     y 0.480~0.545                （兵器名）
##   五星     y 0.580                       （稀有度）
##   药丸     y 0.620~0.660                 （稀有度标签）
##   正文     y 0.680~0.900                 （说明与数值）
##
## 为什么用固定尺寸而不是跟着卡片等比缩放：卡片只有一种显示尺寸（见 CARD_W/CARD_H），
## 固定坐标比一堆锚点更好核对；一旦要换尺寸，只改两个常量。
class_name WeaponCard
extends Control

const CARD_W := 300
const CARD_H := 542

## 稀有度 -> 卡框。三张模板正好对应三档（蓝/金/红）
const FRAME_BY_RARITY := {
	"common": "card_blue",
	"rare": "card_gold",
	"epic": "card_red",
}

## 每张卡框的槽位**各不相同**——三张图是同一套模板的三个稀有度版本，
## 但 AI 生图并没有严格对齐：星位、胶囊、名牌条各差 10~20px。
## 所以这里按图分别量了一份，全部是"相对卡高/卡宽的比例"，不是写死像素，
## 换尺寸时不用重调。
const LAYOUT := {
	"card_red": {"name": 0.478, "star": 0.596, "pill": 0.632, "body": 0.700},
	"card_gold": {"name": 0.482, "star": 0.584, "pill": 0.620, "body": 0.690},
	"card_blue": {"name": 0.470, "star": 0.574, "pill": 0.611, "body": 0.680},
}

const RARITY_TEXT := {"common": "普通", "rare": "稀有", "epic": "史诗"}
const RARITY_COLOR := {
	"common": Color(0.42, 0.62, 0.92),
	"rare": Color(0.86, 0.72, 0.34),
	"epic": Color(0.90, 0.38, 0.32),
}

## 选中回调，参数为兵器 id
signal picked(weapon_id: String)

var weapon_id: String = ""
var _hovered: bool = false
var _stars: int = 3
var _star_color: Color = Color(1.0, 0.85, 0.42)
var _frame_key: String = "card_gold"


func setup(wid: String) -> void:
	weapon_id = wid
	custom_minimum_size = Vector2(CARD_W, CARD_H)
	size = Vector2(CARD_W, CARD_H)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_build()


func _build() -> void:
	var info: Dictionary = UpgradeDB.WEAPONS.get(weapon_id, {})
	var rarity := String(info.get("rarity", "common"))
	_stars = UpgradeDB.rarity_stars(weapon_id)
	_star_color = RARITY_COLOR.get(rarity, Color(1.0, 0.85, 0.42))

	# 卡框
	var frame := TextureRect.new()
	var frame_name := String(FRAME_BY_RARITY.get(rarity, "card_gold"))
	_frame_key = frame_name
	var lay: Dictionary = LAYOUT.get(frame_name, LAYOUT["card_gold"])
	frame.texture = load("res://assets/cards/%s.png" % frame_name) as Texture2D
	frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.stretch_mode = TextureRect.STRETCH_SCALE
	frame.position = Vector2.ZERO
	frame.size = Vector2(CARD_W, CARD_H)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(frame)

	# 圆形区：兵器立绘
	var icon := TextureRect.new()
	var icon_path := "res://assets/weapons/%s.png" % _icon_name(weapon_id)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.position = Vector2(CARD_W * 0.21, CARD_H * 0.155)
	icon.size = Vector2(CARD_W * 0.58, CARD_H * 0.280)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(icon_path):
		icon.texture = load(icon_path) as Texture2D
	add_child(icon)

	# 名牌：兵器名
	var name_lb := _mk_label(String(info.get("name", weapon_id)), UITheme.FS_SUB,
		Color(1.0, 0.93, 0.74))
	name_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lb.position = Vector2(CARD_W * 0.10, CARD_H * float(lay["name"]))
	name_lb.size = Vector2(CARD_W * 0.80, CARD_H * 0.050)
	add_child(name_lb)

	# 药丸：稀有度标签
	var pill := Panel.new()
	var sb := StyleBoxFlat.new()
	var c: Color = RARITY_COLOR.get(rarity, Color.WHITE)
	sb.bg_color = Color(c.r, c.g, c.b, 0.85)
	sb.border_color = Color(1, 1, 1, 0.35)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(9)
	pill.add_theme_stylebox_override("panel", sb)
	pill.position = Vector2(CARD_W * 0.36, CARD_H * float(lay["pill"]))
	pill.size = Vector2(CARD_W * 0.28, CARD_H * 0.036)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(pill)

	var tag := _mk_label(String(RARITY_TEXT.get(rarity, "普通")), UITheme.FS_HINT, Color(0.10, 0.07, 0.04))
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tag.set_anchors_preset(Control.PRESET_FULL_RECT)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(tag)

	# 正文：说明 + 一句关键数值
	var body := _mk_label(_body_text(), UITheme.FS_HINT, Color(0.84, 0.80, 0.71))
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.position = Vector2(CARD_W * 0.14, CARD_H * float(lay["body"]))
	body.size = Vector2(CARD_W * 0.72, CARD_H * 0.190)
	add_child(body)


## 兵器 -> 立绘文件名。没有立绘的返回空，卡面就只显示卡框（见下面 _draw 的占位）。
func _icon_name(wid: String) -> String:
	match wid:
		"boomerang": return "banana"
		"aura": return "glow"
		"cloud": return "cloud"
		"lotus": return "lotus"
		"needle": return "needle"
		_: return wid


func _body_text() -> String:
	var info: Dictionary = UpgradeDB.WEAPONS.get(weapon_id, {})
	var desc := String(info.get("desc", ""))
	var tip := ""
	match weapon_id:
		"staff": tip = "近身缠斗 · 越贴脸越强"
		"boomerang": tip = "中距离穿透 · 走位换输出"
		"aura": tip = "贴身灼烧 · 站着也能打"
		"bow": tip = "远程点名 · 怕被围"
		"needle": tip = "高速穿刺 · 单体爆发"
		"cannon": tip = "范围重击 · 慢但疼"
		"thunder": tip = "链式落雷 · 清群"
		"cloud": tip = "机动位移 · 拉扯"
		"lotus": tip = "持续回复 · 站场"
	return desc + "\n\n" + tip


func _mk_label(text: String, fs: int, col: Color) -> Label:
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", fs)
	lb.add_theme_color_override("font_color", col)
	lb.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	lb.add_theme_constant_override("shadow_offset_y", 2)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lb


## 星星用 _draw 画，不依赖字体里有没有 ★。
## 用字体画会有两个问题：字体可能缺字形（我们刚被这件事坑过），
## 以及星与星的间距会随字体度量漂移，对不齐卡面上原有的星位。
func _draw() -> void:
	var lay: Dictionary = LAYOUT.get(_frame_key, LAYOUT["card_gold"])
	var cx := CARD_W * 0.5
	var cy := CARD_H * float(lay["star"])
	var sp := CARD_W * 0.074
	var r := CARD_W * 0.026
	# 只画"已获得"的那几颗实心星，空星交给卡面自带的描边。
	# 自己再画一排空星会和底图错位变成两排——试过。
	for i in range(_stars):
		var x := cx + (float(i) - 2.0) * sp
		_poly_star(Vector2(x, cy), r, _star_color)


func _poly_star(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(10):
		var a := -PI / 2.0 + float(i) * PI / 5.0
		var rr := r if i % 2 == 0 else r * 0.45
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	draw_colored_polygon(pts, col)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			picked.emit(weapon_id)
			accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER:
		_hovered = true
		modulate = Color(1.12, 1.10, 1.02)
		scale = Vector2(1.03, 1.03)
		pivot_offset = Vector2(CARD_W, CARD_H) * 0.5
	elif what == NOTIFICATION_MOUSE_EXIT:
		_hovered = false
		modulate = Color.WHITE
		scale = Vector2.ONE
