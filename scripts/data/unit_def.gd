class_name UnitDef
extends RefCounted

var id: String
var display_name: String
var category: String
var max_hp: int
var armor: int
var speed: float
var sight_range: float
var stealth: float
var squad_size: int
var ammo_capacity: int
var fuel_capacity: int
var cargo_capacity: int
var base_morale: int
var morale_recovery: int
var rout_threshold: int
var can_capture: bool
var can_build: bool
var weapon_ids: Array
var deploy_time: float
var exp_reward: int


static func from_dict(d: Dictionary) -> UnitDef:
	var u := UnitDef.new()
	u.id = d.get("id", "")
	u.display_name = d.get("display_name", u.id)
	u.category = d.get("category", "infantry")
	u.max_hp = int(d.get("max_hp", 100))
	u.armor = int(d.get("armor", 0))
	u.speed = float(d.get("speed", 3.0))
	u.sight_range = float(d.get("sight_range", 5.0))
	u.stealth = float(d.get("stealth", 0.0))
	u.squad_size = int(d.get("squad_size", 10))
	u.ammo_capacity = int(d.get("ammo_capacity", 100))
	u.fuel_capacity = int(d.get("fuel_capacity", 0))
	u.cargo_capacity = int(d.get("cargo_capacity", 0))
	u.base_morale = int(d.get("base_morale", 100))
	u.morale_recovery = int(d.get("morale_recovery", 5))
	u.rout_threshold = int(d.get("rout_threshold", 20))
	u.can_capture = bool(d.get("can_capture", false))
	u.can_build = bool(d.get("can_build", false))
	u.weapon_ids = d.get("weapons", [])
	u.deploy_time = float(d.get("deploy_time", 0.0))
	u.exp_reward = int(d.get("exp_reward", 40))
	return u


func is_vehicle() -> bool:
	return category == "vehicle"
