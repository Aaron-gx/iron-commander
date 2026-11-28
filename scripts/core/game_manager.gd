extends Node
## 全局游戏状态：指挥官成长（军衔/技能点/技能树）、任务进度、战役存档、战斗配置传递

const RankSystem := preload("res://scripts/data/rank_system.gd")
const Commander := preload("res://scripts/data/commander.gd")
const SaveSystem := preload("res://scripts/core/save_system.gd")
const Deck := preload("res://scripts/data/deck.gd")

const SAVE_PATH := "user://commander.json"
const RANK_NAMES := ["排长", "连长", "营长", "团长", "旅长", "师长", "军长"]
const REP_THRESHOLDS := [0, 200, 600, 1500, 3000, 6000, 12000]

static func units_for_rank(r: int) -> Array:
	return RankSystem.get_unlocked_units(r)

var commander: Commander = Commander.new()

var commander_name: String:
	get: return commander.name
	set(v): commander.name = v

var rank: int:
	get: return commander.rank
	set(v): commander.rank = v

var reputation: int:
	get: return commander.reputation
	set(v): commander.reputation = v

var total_battles: int:
	get: return commander.total_battles
	set(v): commander.total_battles = v

var victories: int:
	get: return commander.victories
	set(v): commander.victories = v

var units_destroyed: int:
	get: return commander.units_destroyed
	set(v): commander.units_destroyed = v

var units_lost: int:
	get: return commander.units_lost
	set(v): commander.units_lost = v

var skill_points: int:
	get: return commander.skill_points
	set(v): commander.skill_points = v

var unlocked_skills: Array:
	get: return commander.learned_skills
	set(v): commander.learned_skills = v

var completed_missions: Array = []
var campaign_state := {}
var is_sandbox_campaign := false
var sandbox_state := {}

var pending_battle := {}
## 战役发起的手动战斗结果（battle_scene 写入，campaign 读取后清空）
var pending_campaign_battle := {}
## 断箭式遭遇战（3D 大战场栈）：组卡器写入，regiment_battle 消费后清空。
## schema：{deck: {name, cards:{kind:count}}, difficulty: "简单"|"标准"|"困难"}
var pending_skirmish := {}
## 玩家卡组列表（Deck.to_dict() 的数组）。空则视为新玩家，读档后补默认卡组。
var decks: Array = []


func _ready() -> void:
	load_game()


func rank_name() -> String:
	return RankSystem.get_rank_name(commander.rank)


func next_rank_reputation() -> int:
	return RankSystem.get_next_threshold(commander.rank)


## 返回 {rep_gained, promoted_to(或0), rating, skill_points}
func report_battle_result(victory: bool, rating: String, kills: int, losses: int) -> Dictionary:
	commander.total_battles += 1
	commander.units_destroyed += kills
	commander.units_lost += losses
	if victory:
		commander.victories += 1
	var rep_gain := RankSystem.calculate_rep_gain(rating, victory)
	var promoted_to := commander.add_reputation(rep_gain)
	save_game()
	return {"rep_gained": rep_gain, "promoted_to": promoted_to, "skill_points": commander.skill_points}


func grant_reputation(amount: int) -> Dictionary:
	var promoted_to := commander.add_reputation(amount)
	save_game()
	return {"rep_gained": amount, "promoted_to": promoted_to, "skill_points": commander.skill_points}


# ==================== 技能树 ====================

## 学习状态："learned" / "available" / "locked"
func skill_status(id: String) -> String:
	var s := DataLoader.get_skill(id)
	if s.is_empty():
		return "locked"
	if unlocked_skills.has(id):
		return "learned"
	if int(s.get("rank_required", 1)) > rank:
		return "locked"
	var prereq: String = s.get("prerequisite", "")
	if prereq != "" and not unlocked_skills.has(prereq):
		return "locked"
	return "available"


func learn_skill(id: String) -> String:
	var s := DataLoader.get_skill(id)
	if s.is_empty():
		return "未知技能"
	if unlocked_skills.has(id):
		return "已学习该技能"
	if skill_points <= 0:
		return "技能点不足"
	if int(s.get("rank_required", 1)) > rank:
		return "军衔不足（需 %s）" % RANK_NAMES[int(s["rank_required"]) - 1]
	var prereq: String = s.get("prerequisite", "")
	if prereq != "" and not unlocked_skills.has(prereq):
		return "需要先学习前置技能"
	unlocked_skills.append(id)
	skill_points -= 1
	save_game()
	return ""


# ==================== 任务进度 ====================

func complete_mission(id: String) -> void:
	if not completed_missions.has(id):
		completed_missions.append(id)
	save_game()


# ==================== 场景切换 ====================

func start_battle(config: Dictionary) -> void:
	pending_battle = config
	get_tree().change_scene_to_file("res://scenes/battle/battle_scene.tscn")


func start_campaign() -> void:
	is_sandbox_campaign = false
	get_tree().change_scene_to_file("res://scenes/campaign/campaign_scene.tscn")


func goto_main_menu() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn")


func goto_skill_tree() -> void:
	get_tree().change_scene_to_file("res://scenes/menu/skill_tree.tscn")


# ==================== 多人模式 ====================

## 进入多人大厅（建连 / 选模式 / 就绪 / 开局）。
func goto_multiplayer() -> void:
	get_tree().change_scene_to_file("res://scenes/multiplayer/lobby_scene.tscn")


## 进入天梯匹配大厅。
func goto_rank_lobby() -> void:
	get_tree().change_scene_to_file("res://scenes/multiplayer/rank_lobby.tscn")


## 多人对局启动：config 携带 {mode, seed, players|teams, spectator, ...}。
func start_multiplayer(config: Dictionary) -> void:
	pending_battle = config
	get_tree().change_scene_to_file("res://scenes/battle/battle_scene.tscn")


var selected_chapter_idx: int = 0

func goto_mission_select(chapter_idx: int = 0) -> void:
	selected_chapter_idx = chapter_idx
	get_tree().change_scene_to_file("res://scenes/menu/mission_select.tscn")


func goto_historical() -> void:
	get_tree().change_scene_to_file("res://scenes/menu/historical_select.tscn")


func start_sandbox() -> void:
	is_sandbox_campaign = true
	get_tree().change_scene_to_file("res://scenes/campaign/sandbox_scene.tscn")


func goto_random_battle() -> void:
	get_tree().change_scene_to_file("res://scenes/menu/random_battle_gen.tscn")


# ==================== 断箭式遭遇战（3D 大战场） ====================

## 保证至少有一套可用卡组：新玩家/旧档升级时补默认卡组（只补一次，落盘）。
func ensure_default_deck() -> void:
	if not decks.is_empty():
		return
	decks.append(Deck.default_deck().to_dict())
	save_game()


## 当前军衔解锁的单位 kind 列表（卡组解锁门控用）。
func unlocked_unit_kinds() -> Array:
	return RankSystem.get_unlocked_units(rank)


## 组卡器入口。
func goto_army_builder() -> void:
	ensure_default_deck()
	get_tree().change_scene_to_file("res://scenes/menu/army_builder.tscn")


## 遭遇战启动：deck 为 Deck.to_dict()；难度映射敌方镜像经济参数（见 regiment_battle）。
func start_skirmish(deck: Dictionary, difficulty := "标准") -> void:
	pending_skirmish = {"deck": deck.duplicate(true), "difficulty": difficulty}
	get_tree().change_scene_to_file("res://scenes/demo/grand_battlefield_3d.tscn")


# ==================== 存档与多槽位管理 ====================

func collect_save_data() -> Dictionary:
	var data := commander.serialize()
	data["completed_missions"] = completed_missions.duplicate()
	data["campaign_state"] = campaign_state.duplicate(true)
	data["sandbox_state"] = sandbox_state.duplicate(true)
	data["decks"] = decks.duplicate(true)
	return data


func apply_save_data(data: Dictionary) -> void:
	if data.is_empty():
		return
	commander.deserialize(data)
	completed_missions = Array(data.get("completed_missions", [])).duplicate()
	campaign_state = Dictionary(data.get("campaign_state", {})).duplicate(true)
	sandbox_state = Dictionary(data.get("sandbox_state", {})).duplicate(true)
	# 旧档无 decks 字段 → 空列表 → 主菜单首次进入时补默认卡组（见 ensure_default_deck）。
	decks = Array(data.get("decks", [])).duplicate(true)


func save_game() -> void:
	var data := collect_save_data()
	# 写入新槽位架构中的自动存档
	SaveSystem.save_game(SaveSystem.AUTO_SLOT, data)
	# 保持单文件旧格式兼容
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()


func load_game() -> void:
	var data := SaveSystem.load_game(SaveSystem.AUTO_SLOT)
	if data.is_empty() and FileAccess.file_exists(SAVE_PATH):
		data = SaveSystem.load_legacy_save()
	if not data.is_empty():
		apply_save_data(data)


func save_to_slot(slot: int) -> bool:
	return SaveSystem.save_game(slot, collect_save_data())


func load_from_slot(slot: int) -> bool:
	var data := SaveSystem.load_game(slot)
	if data.is_empty():
		return false
	apply_save_data(data)
	save_game()  # 同步为当前活跃自动存档
	return true


func reset_campaign() -> void:
	campaign_state = {}
	save_game()


func reset_sandbox() -> void:
	sandbox_state = {}
	save_game()
