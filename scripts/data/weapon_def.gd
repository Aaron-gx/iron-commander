class_name WeaponDef
extends RefCounted

var id: String
var display_name: String
var weapon_type: String
var damage_soft: int
var damage_hard: int
var armor_penetration: int
var splash_radius: float
var min_range: float
var max_range: float
var optimal_range: float
var accuracy: float
var rate_of_fire: float
var ammo_per_shot: int
var suppression: float
var is_indirect: bool
var requires_deploy: bool


static func from_dict(d: Dictionary) -> WeaponDef:
	var w := WeaponDef.new()
	w.id = d.get("id", "")
	w.display_name = d.get("display_name", w.id)
	w.weapon_type = d.get("weapon_type", "rifle")
	w.damage_soft = int(d.get("damage_soft", 10))
	w.damage_hard = int(d.get("damage_hard", 1))
	w.armor_penetration = int(d.get("armor_penetration", 0))
	w.splash_radius = float(d.get("splash_radius", 0.0))
	w.min_range = float(d.get("min_range", 0.0))
	w.max_range = float(d.get("max_range", 3.0))
	w.optimal_range = float(d.get("optimal_range", w.max_range * 0.7))
	w.accuracy = float(d.get("accuracy", 0.7))
	w.rate_of_fire = float(d.get("rate_of_fire", 1.0))
	w.ammo_per_shot = int(d.get("ammo_per_shot", 1))
	w.suppression = float(d.get("suppression", 0.0))
	w.is_indirect = bool(d.get("is_indirect", false))
	w.requires_deploy = bool(d.get("requires_deploy", false))
	return w


func expected_damage(armor: int) -> float:
	var dmg: float = damage_hard if armor > 0 else damage_soft
	return dmg * accuracy
