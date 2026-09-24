class_name ReplayRecorder
extends RefCounted
## 对局录像：命令流天然就是录像格式。
##
## 记录「种子 + 对局配置 + 每 tick 命令批次 + 周期性校验和」，理论上可完整复现整局
## （各端跑确定性模拟）。用于复盘、赛事回放与漂移取证。

const REPLAY_DIR := "user://replays"
const FORMAT_VERSION := 1

var active := false
var config: Dictionary = {}
var seed_value: int = 0
var mode: String = "single"
var batches: Array = []          # [{tick:int, cmds:Array}]
var checksums: Array = []        # [{tick:int, checksum:int}]
var started_at_msec: int = 0
var final_checksum: int = 0
var final_tick: int = 0


func start(p_config: Dictionary, p_seed: int, p_mode: String) -> void:
	config = p_config.duplicate(true)
	seed_value = p_seed
	mode = p_mode
	batches.clear()
	checksums.clear()
	final_checksum = 0
	final_tick = 0
	started_at_msec = Time.get_ticks_msec()
	active = true


func record_tick(tick: int, batch: Array) -> void:
	if not active or batch.is_empty():
		return
	batches.append({"tick": tick, "cmds": _sanitize(batch)})


func record_checksum(tick: int, checksum: int) -> void:
	if not active:
		return
	checksums.append({"tick": tick, "checksum": checksum})


func finish(p_final_checksum: int = 0, p_final_tick: int = 0) -> Dictionary:
	active = false
	final_checksum = p_final_checksum
	final_tick = p_final_tick
	var data := to_dict()
	return data


func to_dict() -> Dictionary:
	return {
		"version": FORMAT_VERSION,
		"mode": mode,
		"seed": seed_value,
		"config": config,
		"duration_ms": maxi(0, Time.get_ticks_msec() - started_at_msec),
		"final_tick": final_tick,
		"final_checksum": final_checksum,
		"tick_count": batches.size(),
		"batches": batches,
		"checksums": checksums,
	}


## 保存到 user://replays/。返回实际写入路径（失败返回空串）。
func save(path: String = "") -> String:
	var target := path
	if target.is_empty():
		var stamp := Time.get_datetime_string_from_system().replace(":", "-")
		target = "%s/%s_%s.json" % [REPLAY_DIR, mode, stamp]
	DirAccess.make_dir_recursive_absolute(REPLAY_DIR)
	var f := FileAccess.open(target, FileAccess.WRITE)
	if f == null:
		push_warning("[ReplayRecorder] 无法写入录像：%s" % target)
		return ""
	f.store_string(JSON.stringify(to_dict()))
	f.close()
	return target


static func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


## 命令批次里可能含 Vector2/Vector2i，序列化前统一转成纯数组，避免 JSON 失败。
func _sanitize(batch: Array) -> Array:
	var out: Array = []
	for c in batch:
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var cmd: Dictionary = (c as Dictionary).duplicate(true)
		if cmd.has("payload") and typeof(cmd["payload"]) == TYPE_DICTIONARY:
			cmd["payload"] = _sanitize_value(cmd["payload"])
		out.append(cmd)
	return out


func _sanitize_value(v):
	match typeof(v):
		TYPE_VECTOR2:
			return [v.x, v.y]
		TYPE_VECTOR2I:
			return [v.x, v.y]
		TYPE_DICTIONARY:
			var d := {}
			for k in v.keys():
				d[k] = _sanitize_value(v[k])
			return d
		TYPE_ARRAY:
			var a := []
			for e in v:
				a.append(_sanitize_value(e))
			return a
		_:
			return v
