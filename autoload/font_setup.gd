extends Node

## 全局中文字体装配。
##
## 背景：Godot 内置默认字体只包含拉丁字符集，中文会渲染成方块/乱码。
## 桌面端能显示是因为可以回退到 Windows 系统中文字体，但网页端（浏览器）
## 拿不到系统字体，必须自带中文字体。
##
## 注意：project.godot 里的 `gui/theme/default_font` 实测并不会应用到运行时默认主题
## （在 headless 下验证过，Label 解析到的仍是引擎内置字体）。必须在运行时显式写入
## ThemeDB.get_default_theme() 才会生效，见 TECHNICAL_DOCUMENTATION.md。
##
## 本节点作为 autoload 排在最先，保证任何 UI 创建之前字体已就绪。
##
## ── v1.2.1：补充字形 ──
## 主字体是一份裁过的子集（393KB），只含当时文案里出现的字。后来改文案加了
## 「商城 / 技能点 / 解锁 / 卡牌」这一类词，`城` 就不在里面——网页端没有系统字体兜底，
## 页面上直接显示一个方块。注意它**不会报错**，只是默默变成豆腐块。
## 处理：单独生成一份只含缺失字形的补充字体（88KB，SIL OFL 许可），挂到主字体的
## fallbacks 上。既不重做整份子集，包体也只多 88KB。
##
## ⚠️ 以后再加新文案，务必跑一次 ui_test 的「字形覆盖」断言：
## 它会扫描项目里所有 .gd / .tscn 的汉字，逐个问默认字体有没有这个字。
const FONT_PATH := "res://assets/fonts/zh_regular.ttf"
const FONT_EXTRA := "res://assets/fonts/zh_extra.ttf"


func _ready() -> void:
	var f := load(FONT_PATH) as Font
	if f == null:
		push_warning("[FontSetup] 加载中文字体失败: " + FONT_PATH)
		return
	var extra := load(FONT_EXTRA) as Font
	if extra != null:
		var fbs := f.fallbacks
		fbs.append(extra)
		f.fallbacks = fbs
		print("[FontSetup] 已挂载补充字形: ", FONT_EXTRA)
	else:
		push_warning("[FontSetup] 补充字形缺失，部分汉字会显示成方块: " + FONT_EXTRA)
	var theme := ThemeDB.get_default_theme()
	theme.default_font = f
	print("[FontSetup] 已应用默认中文字体: ", FONT_PATH)
