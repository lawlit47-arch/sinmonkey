## 程序化音效系统（autoload，节点名 Sfx）
##
## 项目内没有音频素材，也不引入外部资源，因此所有音效都在运行时用
## 16bit PCM 波形合成到 AudioStreamWAV 里播放。好处是零素材依赖，
## 坏处是音色偏电子风——对肉鸽这种快节奏类型反而合适。
extends Node

const MIX_RATE := 22050
const POOL_SIZE := 14

## 波形类型
const W_SINE := 0
const W_SQUARE := 1
const W_NOISE := 2
const W_SWEEP := 3

var _pool: Array[AudioStreamPlayer] = []
var _next: int = 0
var _cache: Dictionary = {}
var _enabled: bool = true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.volume_db = -8.0
		add_child(p)
		_pool.append(p)


# ---------------- 对外接口 ----------------

## 设置页的音效总开关。由 GameState._apply_setting 调用，
## 也可以直接调用；设置会由 GameState 落盘。
func set_enabled(value: bool) -> void:
	_enabled = value


func is_enabled() -> bool:
	return _enabled


func play_hit() -> void:
	_play("hit")


func play_crit() -> void:
	_play("crit")


func play_levelup() -> void:
	_play("levelup")


func play_bond_ready() -> void:
	_play("bond_ready")


func play_burst() -> void:
	_play("burst")


func play_hurt() -> void:
	_play("hurt")


func play_death() -> void:
	_play("death")


func play_pickup() -> void:
	_play("pickup")


func play_ui() -> void:
	_play("ui")


func play_win() -> void:
	_play("win")


## 兵器通灵（v0.7）：一段上行五度双音，与 levelup 区分开——
## 通灵是"成了"，不是"又升一级"，听感上要更像一件东西被点亮。
func play_evolve() -> void:
	_play("evolve")


## 修行录解锁（v0.8）：一声清磬。
## 与 evolve（660Hz 长音 = "成了"）区分开——道行是"记下来了"，
## 要短、要清，像敲一下磬，不要跟通灵抢同一个听感位置。
func play_deed() -> void:
	_play("deed")


# ---------------- 内部实现 ----------------

func _play(kind: String) -> void:
	if not _enabled or _pool.is_empty():
		return
	var stream := _get_stream(kind)
	if stream == null:
		return
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stop()
	p.stream = stream
	p.play()


func _get_stream(kind: String) -> AudioStreamWAV:
	if _cache.has(kind):
		return _cache[kind] as AudioStreamWAV
	var stream: AudioStreamWAV = null
	match kind:
		"hit":
			stream = _make(W_SQUARE, 420.0, 0.06, 0.35)
		"crit":
			stream = _make(W_SWEEP, 900.0, 0.12, 0.45)
		"levelup":
			stream = _make(W_SWEEP, 300.0, 0.45, 0.5)
		"bond_ready":
			stream = _make(W_SINE, 880.0, 0.3, 0.4)
		"burst":
			stream = _make(W_NOISE, 120.0, 0.35, 0.6)
		"hurt":
			stream = _make(W_SWEEP, 220.0, 0.2, 0.5)
		"death":
			stream = _make(W_SWEEP, 160.0, 1.0, 0.6)
		"pickup":
			stream = _make(W_SINE, 1200.0, 0.05, 0.22)
		"ui":
			stream = _make(W_SQUARE, 660.0, 0.05, 0.22)
		"win":
			stream = _make(W_SWEEP, 520.0, 0.9, 0.55)
		"evolve":
			stream = _make(W_SINE, 660.0, 0.55, 0.42)
		"deed":
			stream = _make(W_SINE, 990.0, 0.35, 0.34)
		_:
			return null
	_cache[kind] = stream
	return stream


## 合成一段 16bit 单声道 PCM 波形。
func _make(wave: int, freq: float, duration: float, volume: float) -> AudioStreamWAV:
	var n := maxi(1, int(float(MIX_RATE) * duration))
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	var sweep_to := freq * 2.2 if wave == W_SWEEP else freq
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var progress := float(i) / float(n)
		var f := lerpf(freq, sweep_to, progress)
		phase += TAU * f / float(MIX_RATE)
		var s := 0.0
		match wave:
			W_SINE:
				s = sin(phase)
			W_SQUARE:
				s = 1.0 if sin(phase) >= 0.0 else -1.0
				s *= 0.6
			W_NOISE:
				s = randf_range(-1.0, 1.0) * (1.0 - progress * 0.7)
			W_SWEEP:
				s = sin(phase) * 0.8 + sin(phase * 0.5) * 0.2
		# 指数型包络，避免爆音
		var env := pow(1.0 - progress, 1.8)
		var v := int(clampf(s * env * volume, -1.0, 1.0) * 32000.0)
		data.encode_s16(i * 2, v)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = data
	return stream
