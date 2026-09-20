class_name DataLoader
extends RefCounted

static var _units: Dictionary
static var _weapons: Dictionary
static var _terrains: Dictionary
static var _skills: Dictionary
static var _missions: Dictionary
static var _campaign: Dictionary
static var _historical: Dictionary
static var _sandbox: Dictionary
static var _loaded := false


static func load_all() -> void:
	if _loaded:
		return
	_units = _load_json("res://data/units.json")
	_weapons = _load_json("res://data/weapons.json")
	_terrains = _load_json("res://data/terrains.json")
	_skills = _load_json("res://data/skills.json")
	_missions = _load_json("res://data/missions.json")
	_campaign = _load_json("res://data/campaign.json")
	_historical = _load_json("res://data/historical.json")
	_sandbox = _load_json("res://data/sandbox.json")
	_loaded = true


static func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("DataLoader: 无法打开 %s" % path)
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		return parsed
	push_error("DataLoader: JSON 解析失败 %s" % path)
	return {}


static func get_unit(id: String) -> UnitDef:
	load_all()
	if _units.has(id):
		return UnitDef.from_dict(_units[id])
	push_error("DataLoader: 未知单位 %s" % id)
	return null


static func get_weapon(id: String) -> WeaponDef:
	load_all()
	if _weapons.has(id):
		return WeaponDef.from_dict(_weapons[id])
	push_error("DataLoader: 未知武器 %s" % id)
	return null


static func get_skill(id: String) -> Dictionary:
	load_all()
	return _skills.get(id, {})


static func get_all_skills() -> Dictionary:
	load_all()
	return _skills


static func get_all_units() -> Dictionary:
	load_all()
	return _units


static func get_all_weapons() -> Dictionary:
	load_all()
	return _weapons


static func get_all_terrains() -> Array[TerrainDef]:
	load_all()
	var list: Array[TerrainDef] = []
	var keys := _terrains.keys()
	keys.sort()
	for k in keys:
		list.append(TerrainDef.from_dict(_terrains[k]))
	return list


static func get_terrain_ids() -> Array:
	load_all()
	var keys := _terrains.keys()
	keys.sort()
	return keys


static func get_missions() -> Dictionary:
	load_all()
	return _missions


static func get_campaign() -> Dictionary:
	load_all()
	return _campaign


static func get_historical() -> Dictionary:
	load_all()
	return _historical


static func get_sandbox() -> Dictionary:
	load_all()
	return _sandbox

