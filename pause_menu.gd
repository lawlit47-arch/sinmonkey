## 暂停菜单
extends CanvasLayer

var arena_ref: Node2D = null


func _ready() -> void:
	layer = 110
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.060, 0.045, 0.035, 0.80)  # 暖棕：与木质 UI 同调
	root.add_child(dim)

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 18)
	root.add_child(col)

	var title := Label.new()
	title.text = "暂停"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", UITheme.FS_TITLE)
	col.add_child(title)

	var tip := Label.new()
	tip.text = "WASD / 方向键 移动　空格 闪避　E 解放阴丹（煞意满时）"
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.add_theme_font_size_override("font_size", UITheme.FS_BODY)
	tip.add_theme_color_override("font_color", Color(0.8, 0.84, 0.92))
	col.add_child(tip)

	var resume := Button.new()
	resume.text = "继续游戏  [Esc]"
	resume.custom_minimum_size = Vector2(240, 50)
	resume.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	resume.pressed.connect(_on_resume)
	col.add_child(resume)

	var quit := Button.new()
	quit.text = "放弃本局并结算"
	quit.custom_minimum_size = Vector2(240, 50)
	quit.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	quit.pressed.connect(_on_quit)
	col.add_child(quit)


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
			_on_resume()


func _on_resume() -> void:
	Sfx.play_ui()
	queue_free()


func _on_quit() -> void:
	Sfx.play_ui()
	if arena_ref != null and arena_ref.has_method("_finish"):
		arena_ref._finish(false)
	queue_free()
