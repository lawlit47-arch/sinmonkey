## 战斗背景音乐（v1.5）
##
## 素材是离线合成的：150 BPM、20 小节、32.000 秒、22050 Hz 单声道，
## 用环形缓冲区生成——所有余响跨过结尾绕回开头，所以循环点在数学上连续，
## 不需要淡入淡出（淡入淡出反而会在循环点留一个音量凹陷）。
##
## 这里只做"播放器 + 音量 + 开关"三件事，曲目本身在 _music_gen.py 里，
## 换曲子只要替换 wav 文件、保持小节长度能被循环点整除即可。
##
## ── v1.5.1：修两个"没声音" ──
## 1) **淡出补间会把下一次播放掐死**：结算时 stop(true) 建了一个 0.35 秒的 tween，
##    淡到 -60dB 再 stop()。玩家点"再来一局"时新关卡已经开始放了，而那条旧 tween
##    还活着——它继续把音量拉到 -60，最后还调了一次 stop()。
##    表现就是"第二关开始就没声"，且不报任何错。现在播放前一律 kill 掉淡出。
## 2) 浏览器自动播放解锁 + 音频设备初始化失败：play() 可能静默失败。
##    加了看门狗（重试）与首次输入补播。
extends Node

const BATTLE_TRACK := "res://assets/audio/battle_loop_150bpm.wav"
## 战斗音乐响度。比音效低一档，但不能太低：网页端用户系统音量常开得不大，
## -9dB 容易被当成"根本没声音"，所以用 -6dB。
const BASE_DB := -6.0

var _player: AudioStreamPlayer = null
## 想放（用户没关声音）；实际有没有放出来看 _player.playing
var _want_play: bool = false
## 重试计数：浏览器解锁音频前会连续失败，别无限刷日志
var _retry: int = 0
## 当前淡出补间。播放前必须 kill，否则它会在新播放上继续把音量拉低再 stop。
var _fade: Tween = null
var _logged: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	_player.bus = "Master"
	_player.volume_db = BASE_DB
	add_child(_player)
	var st := load(BATTLE_TRACK) as AudioStreamWAV
	if st == null:
		push_error("[Music] 加载战斗音乐失败: " + BATTLE_TRACK)
		return
	# 双保险：即便 .import 里的循环开关被重置，运行时也强制打开。
	# ⚠️ 运行时枚举是 0=关闭 1=正向 2=往返 3=倒放，和 .import 里的编号**不一样**。
	#
	# ⚠️⚠️ loop_end 必须写成**真实帧数**，不能写 -1。
	# 实测（Godot 4.6.2）：loop_end = -1 时播放器会在不到 1 秒内自行停止，
	# playing 变回 false、位置归零，而且不报任何错——听感就是"没有音乐"。
	# 换成 loop_end = 帧数 之后，位置正常从 1.58 走到 2.58，循环成立。
	st.loop_mode = AudioStreamWAV.LOOP_FORWARD
	st.loop_begin = 0
	st.loop_end = int(round(st.get_length() * float(st.mix_rate)))
	_player.stream = st
	_sync_from_settings()


func _sync_from_settings() -> void:
	var on := true
	if GameState != null:
		# 独立开关（v1.5.1）：以前挂在"音效"上，玩家关掉音效连音乐一起没了，
		# 而且界面上根本看不出音乐受谁控制。
		on = bool(GameState.get_setting("music"))
	_player.volume_db = BASE_DB if on else -80.0


func play_battle() -> void:
	if _player == null or _player.stream == null:
		push_error("[Music] 没有可播放的音乐流（资源没加载上）")
		return
	# 关键：先掐掉上一次的淡出，否则它会把这次播放的音量拉到 -60 再 stop。
	_kill_fade()
	_sync_from_settings()
	_want_play = true
	_retry = 0
	if not _player.playing:
		_player.play()
	if not _logged:
		_logged = true
		print("[Music] 播放战斗音乐 -> playing=%s driver=%s" % [
			str(_player.playing), AudioServer.get_driver_name()])
	set_process(true)


func stop(fade: bool = false) -> void:
	_want_play = false
	set_process(false)
	if _player == null:
		return
	_kill_fade()
	if not fade:
		_player.stop()
		return
	_fade = create_tween()
	_fade.tween_property(_player, "volume_db", -60.0, 0.35)
	_fade.tween_callback(_player.stop)


func _kill_fade() -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_fade = null


## 看门狗：该放却没在放就重试（最多 20 次）。
## 浏览器在用户手势之前 AudioContext 是 suspended 的，play() 会静默失败。
func _process(_delta: float) -> void:
	if not _want_play or _player == null or _player.stream == null:
		set_process(false)
		return
	if _player.playing:
		set_process(false)
		return
	if _retry >= 20:
		set_process(false)
		return
	_retry += 1
	_player.play()


## 首次输入补播：浏览器的解锁时机就是"用户第一次点击/按键"这一刻。
func _unhandled_input(event: InputEvent) -> void:
	if not _want_play or _player == null or _player.stream == null:
		return
	if _player.playing:
		return
	if event is InputEventMouseButton or event is InputEventKey or event is InputEventScreenTouch:
		_retry = 0
		_player.play()
		set_process(true)


func set_enabled(on: bool) -> void:
	if _player == null:
		return
	_player.volume_db = BASE_DB if on else -80.0


## 当前音量（dB）。设置页的音频自检要显示它——别去摸私有 _player。
func current_db() -> float:
	if _player == null:
		return -99.0
	return _player.volume_db


func is_playing() -> bool:
	return _player != null and _player.playing
