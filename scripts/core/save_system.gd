class_name SaveSystem extends RefCounted
## 存档与读档系统（对应策划书 00-项目总览.md §2.1 与 08-开发计划.md Phase 3）

const RankSystem := preload("res://scripts/data/rank_system.gd")

const SAVE_DIR := "user://saves"
const LEGACY_SAVE_PATH := "user://commander.json"
const MAX_MANUAL_SLOTS := 5
const AUTO_SLOT := 0


static func _ensure_dir() -> void:
	if not DirAccess.dir_exists_absolute(SAVE_DIR):
		DirAccess.make_dir_recursive_absolute(SAVE_DIR)


static func get_slot_path(slot: int) -> String:
	if slot == AUTO_SLOT:
		return "%s/autosave.json" % SAVE_DIR
	return "%s/slot_%d.json" % [SAVE_DIR, slot]


static func save_game(slot: int, data: Dictionary) -> bool:
	_ensure_dir()
	var path := get_slot_path(slot)
	var payload := data.duplicate(true)
	payload["save_time"] = Time.get_datetime_string_from_system()
	payload["save_timestamp"] = int(Time.get_unix_time_from_system())
	payload["slot"] = slot

	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("SaveSystem: 无法写入存档到 " + path)
		return false
	f.store_string(JSON.stringify(payload, "\t"))
	f.close()
	return true


static func load_game(slot: int) -> Dictionary:
	var path := get_slot_path(slot)
	if not FileAccess.file_exists(path):
		# 尝试读取旧单文件存档兼容
		if slot == AUTO_SLOT and FileAccess.file_exists(LEGACY_SAVE_PATH):
			return load_legacy_save()
		return {}

	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	return {}


static func has_slot(slot: int) -> bool:
	var path := get_slot_path(slot)
	if FileAccess.file_exists(path):
		return true
	if slot == AUTO_SLOT and FileAccess.file_exists(LEGACY_SAVE_PATH):
		return true
	return false


static func delete_slot(slot: int) -> bool:
	var path := get_slot_path(slot)
	if FileAccess.file_exists(path):
		var err := DirAccess.remove_absolute(path)
		return err == OK
	return false


static func get_slot_summary(slot: int) -> Dictionary:
	if not has_slot(slot):
		return {"exists": false, "slot": slot}

	var d := load_game(slot)
	if d.is_empty():
		return {"exists": false, "slot": slot}

	var rank_num := int(d.get("rank", 1))
	return {
		"exists": true,
		"slot": slot,
		"is_autosave": (slot == AUTO_SLOT),
		"commander_name": d.get("name", "指挥官"),
		"rank": rank_num,
		"rank_name": RankSystem.get_rank_name(rank_num),
		"reputation": int(d.get("reputation", 0)),
		"victories": int(d.get("victories", 0)),
		"total_battles": int(d.get("total_battles", 0)),
		"save_time": d.get("save_time", "未知时间"),
		"campaign_regions": (d.get("campaign_state", {}) as Dictionary).get("player_regions", []).size(),
	}


static func list_all_slots() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	list.append(get_slot_summary(AUTO_SLOT))
	for i in range(1, MAX_MANUAL_SLOTS + 1):
		list.append(get_slot_summary(i))
	return list


static func load_legacy_save() -> Dictionary:
	if not FileAccess.file_exists(LEGACY_SAVE_PATH):
		return {}
	var f := FileAccess.open(LEGACY_SAVE_PATH, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	return {}
