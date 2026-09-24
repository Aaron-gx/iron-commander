extends Node
## 音效管理：运行时直接解析 WAV 字节构建 AudioStreamWAV，无需导入系统

const AUDIO_DIR := "res://assets/audio"
const SOUND_NAMES := [
	"rifle", "mg", "mortar", "explosion", "hit", "click", "select",
	"command", "alert", "victory", "defeat", "levelup", "move",
]

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _last_play_time: Dictionary = {}

## 表现层私有随机源（音高抖动不参与锁步一致性）
var _vrng := RandomNumberGenerator.new()


func _ready() -> void:
	_vrng.randomize()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_all()
	for i in 16:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)


func _load_all() -> void:
	for name in SOUND_NAMES:
		var path := "%s/%s.wav" % [AUDIO_DIR, name]
		if not FileAccess.file_exists(path):
			continue
		var stream := _load_wav(path)
		if stream:
			_streams[name] = stream


## 解析 PCM16 WAV，跳过 Godot 资源导入系统
func _load_wav(path: String) -> AudioStreamWAV:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var bytes := f.get_buffer(f.get_length())
	f.close()
	if bytes.size() < 44 or bytes.slice(0, 4) != "RIFF".to_ascii_buffer():
		push_error("AudioManager: 非法 WAV %s" % path)
		return null
	var pos := 12
	var channels := 1
	var sample_rate := 22050
	var data_start := -1
	var data_size := 0
	while pos + 8 <= bytes.size():
		var chunk_id := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var chunk_size := bytes.decode_u32(pos + 4)
		if chunk_id == "fmt ":
			var fmt := bytes.decode_u16(pos + 8)
			channels = bytes.decode_u16(pos + 10)
			sample_rate = bytes.decode_u32(pos + 12)
			if fmt != 1:
				push_error("AudioManager: 仅支持 PCM %s" % path)
				return null
		elif chunk_id == "data":
			data_start = pos + 8
			data_size = chunk_size
			break
		pos += 8 + chunk_size
		if chunk_size % 2 == 1:
			pos += 1
	if data_start < 0:
		push_error("AudioManager: 缺少 data 块 %s" % path)
		return null
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = channels == 2
	stream.data = bytes.slice(data_start, data_start + data_size)
	return stream


func play(sound_name: String, volume_db := 0.0, pitch := 1.0, min_interval := 0.05) -> void:
	if not _streams.has(sound_name):
		return
	var now := Time.get_ticks_msec()
	if _last_play_time.has(sound_name) and now - _last_play_time[sound_name] < int(min_interval * 1000):
		return
	_last_play_time[sound_name] = now
	for p in _players:
		if not p.playing:
			p.stream = _streams[sound_name]
			p.volume_db = volume_db
			p.pitch_scale = _vrng.randf_range(pitch * 0.92, pitch * 1.08)
			p.play()
			return
	var fallback: AudioStreamPlayer = _players[0]
	fallback.stream = _streams[sound_name]
	fallback.volume_db = volume_db
	fallback.pitch_scale = pitch
	fallback.play()
