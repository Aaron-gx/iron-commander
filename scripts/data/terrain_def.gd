class_name TerrainDef
extends RefCounted

var id: String
var display_name: String
var height: int
var move_cost: float
var move_cost_vehicle: float
var defense_bonus: int
var blocks_sight: bool
var stealth_bonus: float
var color: Color


static func from_dict(d: Dictionary) -> TerrainDef:
	var t := TerrainDef.new()
	t.id = d.get("id", "")
	t.display_name = d.get("display_name", t.id)
	t.height = int(d.get("height", 0))
	t.move_cost = float(d.get("move_cost_infantry", 1.0))
	t.move_cost_vehicle = float(d.get("move_cost_vehicle", t.move_cost))
	t.defense_bonus = int(d.get("defense_bonus_infantry", 0))
	t.blocks_sight = bool(d.get("blocks_sight", false))
	t.stealth_bonus = float(d.get("stealth_bonus", 0.0))
	t.color = Color(d.get("color", "#8FBC5A"))
	return t
