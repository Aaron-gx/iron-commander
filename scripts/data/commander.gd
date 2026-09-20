class_name Commander extends Resource
## 指挥官数据与成长系统（对应策划书 04-指挥官成长.md 第三章）

const RankSystem := preload("res://scripts/data/rank_system.gd")

@export var name: String = "指挥官"
@export var rank: int = 1
@export var reputation: int = 0
@export var skill_points: int = 0
@export var learned_skills: Array = []
@export var total_battles: int = 0
@export var victories: int = 0
@export var units_lost: int = 0
@export var units_destroyed: int = 0


## 检查是否满足晋升条件，返回最新晋升的军衔等级（未晋升返回 0）
func check_promotion() -> int:
	var promoted_to := 0
	while rank < RankSystem.REP_THRESHOLDS.size() and reputation >= RankSystem.REP_THRESHOLDS[rank]:
		rank += 1
		skill_points += 2  # 每次晋升获得2个技能点
		promoted_to = rank
	return promoted_to


## 增减声望并自动检查晋升
func add_reputation(amount: int) -> int:
	reputation = maxi(0, reputation + amount)
	return check_promotion()


## 指挥官被动/主动技能战斗加成（策划书 04 第二章）
func get_accuracy_bonus() -> float:
	var bonus := 0.0
	if learned_skills.has("focus_fire"):
		bonus += 0.15
	if learned_skills.has("all_out_attack"):
		bonus += 0.15
	return bonus


func get_defense_bonus() -> float:
	var bonus := 0.0
	if learned_skills.has("iron_wall"):
		bonus += 10.0  # 全员步兵获得装甲/防御加成
	if learned_skills.has("trench_master"):
		bonus += 5.0
	return bonus


func get_speed_bonus() -> float:
	var bonus := 0.0
	if learned_skills.has("armor_thrust"):
		bonus += 0.1
	return bonus


func get_sight_bonus() -> float:
	var bonus := 0.0
	if learned_skills.has("recon_instinct"):
		bonus += 1.0  # 全员视野+1
	return bonus


func serialize() -> Dictionary:
	return {
		"name": name,
		"rank": rank,
		"reputation": reputation,
		"skill_points": skill_points,
		"learned_skills": learned_skills.duplicate(),
		"total_battles": total_battles,
		"victories": victories,
		"units_lost": units_lost,
		"units_destroyed": units_destroyed,
	}


func deserialize(data: Dictionary) -> void:
	name = String(data.get("name", "指挥官"))
	rank = clampi(int(data.get("rank", 1)), 1, 7)
	reputation = maxi(0, int(data.get("reputation", 0)))
	skill_points = maxi(0, int(data.get("skill_points", 0)))
	learned_skills = Array(data.get("learned_skills", [])).duplicate()
	total_battles = maxi(0, int(data.get("total_battles", 0)))
	victories = maxi(0, int(data.get("victories", 0)))
	units_lost = maxi(0, int(data.get("units_lost", 0)))
	units_destroyed = maxi(0, int(data.get("units_destroyed", 0)))
