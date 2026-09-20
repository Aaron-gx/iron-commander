class_name RankSystem extends RefCounted
## 军衔与声望系统（对应策划书 01-兵种与武器.md 第十章 和 04-指挥官成长.md 第一章）

const RANK_NAMES: Array[String] = [
	"排长",  # 1
	"连长",  # 2
	"营长",  # 3
	"团长",  # 4
	"旅长",  # 5
	"师长",  # 6
	"军长",  # 7
]

const REP_THRESHOLDS: Array[int] = [0, 200, 600, 1500, 3000, 6000, 12000]

## 各军衔最大指挥部队规模（策划书 04 §1.1）
const MAX_SQUAD_SIZES: Dictionary = {
	1: 4,    # 排长: 3-4 单位
	2: 8,    # 连长: 6-8 单位
	3: 15,   # 营长: 10-15 单位
	4: 20,   # 团长: 15-20 单位
	5: 30,   # 旅长: 20-30 单位
	6: 50,   # 师长: 30-50 单位
	7: 100,  # 军长: 50+ 单位
}

## 军衔逐级解锁的新增兵种
const RANK_NEW_UNITS: Dictionary = {
	1: ["infantry_rifle", "infantry_mg"],
	2: ["infantry_mortar", "infantry_at", "medic"],
	3: ["sniper", "engineer", "light_tank"],
	4: ["medium_tank", "apc", "howitzer", "supply_truck"],
	5: ["heavy_tank", "self_propelled_artillery", "special_forces", "command_vehicle"],
	6: ["rocket_artillery", "attack_plane", "recon_plane", "signal_squad"],
	7: ["bomber", "fighter"],
}


static func get_rank_name(rank_lvl: int) -> String:
	var idx := clampi(rank_lvl - 1, 0, RANK_NAMES.size() - 1)
	return RANK_NAMES[idx]


static func get_threshold(rank_lvl: int) -> int:
	var idx := clampi(rank_lvl - 1, 0, REP_THRESHOLDS.size() - 1)
	return REP_THRESHOLDS[idx]


static func get_next_threshold(rank_lvl: int) -> int:
	if rank_lvl >= REP_THRESHOLDS.size():
		return REP_THRESHOLDS[-1]
	return REP_THRESHOLDS[rank_lvl]


static func get_max_units(rank_lvl: int) -> int:
	return MAX_SQUAD_SIZES.get(clampi(rank_lvl, 1, 7), 4)


## 获取当前军衔可用全部兵种（累积所有前置军衔解锁项）
static func get_unlocked_units(rank_lvl: int) -> Array:
	var list: Array = []
	for r in range(1, clampi(rank_lvl, 1, 7) + 1):
		for u in RANK_NEW_UNITS.get(r, []):
			if not list.has(u):
				list.append(u)
	return list


## 战斗评价计算声望变动（策划书 04 §1.2）
static func calculate_rep_gain(rating: String, victory: bool) -> int:
	if not victory:
		return -60
	match rating:
		"S": return 200
		"A": return 150
		"B": return 100
		"C": return 60
		"D": return 20
		_: return -30
