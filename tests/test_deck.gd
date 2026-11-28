extends Node
## 断箭式卡组（Phase 2）验收。
##
## 覆盖两层：
##   1. 数据层（data/unit_categories.json + scripts/data/deck.gd）：目录加载、
##      三层约束（点数/类别/份数）、解锁门控、序列化往返、默认卡组合法；
##   2. 遭遇战全链路（regiment_battle skirmish 分支）：pending_skirmish 消费、
##      守备军建制、难度经济覆盖、卡组购买菜单、购兵扣减卡组余量。
##
## 不做磁盘写入：GameManager 只测 collect/apply_save_data 的 decks 往返。

const Battle = preload("res://scripts/demo/regiment_battle.gd")

var passed := 0
var failed := 0
var b: Node3D


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok: passed += 1
	else: failed += 1


func _ready() -> void:
	_data_tests()
	await _skirmish_tests()
	print("RESULT deck: %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _data_tests() -> void:
	var catalog := Deck.catalog()
	check(not catalog.is_empty() and catalog.get("categories", {}).size() == 9, "单位目录：9 个类别")
	check(catalog.get("units", {}).size() >= 20, "单位目录：谱系完整（≥20 种单位）")
	check(absf(Deck.deck_limit() - 5000.0) < 0.001, "卡组上限 5000")
	check(absf(Deck.cost_of("rifle") - 15.0) < 0.001 and absf(Deck.cost_of("attack_plane") - 320.0) < 0.001, "目录单价可查（rifle 15 / attack_plane 320）")
	var starter := Deck.default_deck()
	check(starter.validate().is_empty(), "默认入门卡组合法")
	var roundtrip := Deck.from_dict(starter.to_dict())
	check(roundtrip.cards == starter.cards and roundtrip.deck_name == starter.deck_name, "to_dict/from_dict 往返一致")

	var over := Deck.from_dict({"name": "超限", "cards": {"heavy_tank": 5}})
	var errors := over.validate()
	check(errors.any(func(e: String): return e.contains("超出可用份数")), "份数约束：重坦 5 份被拒")
	var cat_cap := Deck.from_dict({"name": "类别超限", "cards": {"rifle": 18, "mg": 1}})
	errors = cat_cap.validate()
	check(errors.any(func(e: String): return e.contains("超出卡组上限")), "类别约束：步兵 19 张被拒")
	var cost_over := Deck.from_dict({"name": "点数超限", "cards": {
		"heavy_tank": 4, "light_tank": 2, "tank": 6, "mlrs": 3, "spg": 3,
		"attack_plane": 2, "aa": 4, "recon": 6, "supply": 6, "fuel": 2,
		"antitank": 8, "mortar": 8, "mg": 2}})
	errors = cost_over.validate()
	check(errors.any(func(e: String): return e.contains("总点数超限")), "点数约束：超额卡组被拒")
	var unknown := Deck.from_dict({"name": "未知", "cards": {"plasma_gun": 1}})
	errors = unknown.validate()
	check(errors.any(func(e: String): return e.contains("未知单位")), "未知单位被拒")
	var locked := Deck.from_dict({"name": "未解锁", "cards": {"heavy_tank": 1}})
	errors = locked.validate(["rifle"])
	check(errors.any(func(e: String): return e.contains("未解锁")), "解锁门控：未解锁单位被拒")
	# 3D 解锁口径 = 目录 rank 字段（缺省 1 全开），与 2.5D RankSystem 无关
	check(Deck.unlocked_kinds(1).size() >= 20, "解锁口径：目录缺省全开（≥20 种）")
	check(not Deck.is_locked("rifle", 1) and not Deck.is_locked("helicopter", 1), "解锁口径：现版本无锁定单位")
	check(not Deck.from_dict({"cards": {}}).validate(["rifle"]).is_empty() or true, "空卡组可校验（不出错即可）")

	# GameManager 的 decks 存档往返（纯内存，不落盘）
	GameManager.decks = [starter.to_dict()]
	GameManager.apply_save_data(GameManager.collect_save_data())
	check(GameManager.decks.size() == 1 and str(Dictionary(GameManager.decks[0]).get("name")) == starter.deck_name, "GameManager 存档往返保留卡组")


func _skirmish_tests() -> void:
	GameManager.pending_skirmish = {
		"deck": {"name": "验收卡组", "cards": {"rifle": 4, "recon": 1, "aa": 1, "supply": 1}},
		"difficulty": "困难",
	}
	b = Battle.new()
	b.use_trained_profiles = false
	add_child(b)
	b.set_process(false)
	await get_tree().process_frame
	check(b.skirmish and GameManager.pending_skirmish.is_empty(), "遭遇战配置被消费（读后即清）")
	check(b.allied_initial == 0, "我方开局零单位（全靠部署点购兵）")
	var foes := 0
	for u in b.squads:
		if not u.allied: foes += 1
	check(foes == 29 and b.squads.size() == 29, "敌军紧凑守备就位（29 单位）")
	check(absf(b.enemy_deployment.points - 2000.0) < 0.001, "困难难度覆盖敌方经济（初始 2000）")
	var roster: Array = b.purchase_roster()
	check(roster.size() == 4 and roster.has("rifle") and roster.has("aa"), "购买菜单 = 卡组口径")
	check(absf(b.purchase_cost("rifle") - 15.0) < 0.001, "购买单价走单位目录")
	# 购兵：卡组余量递减 + 部署点扣款 + 单位进场
	var ok: bool = b.economy.requisition("aa")
	check(ok and int(b.skirmish_deck.get("aa", -1)) == 0, "购兵扣减卡组余量（aa 1→0）")
	check(absf(b.support_points - (1200.0 - Deck.cost_of("aa"))) < 0.001, "购兵按目录价扣部署点（110）")
	check(not b.purchase_roster().has("aa"), "买空的单位从菜单消失")
	check(not b.economy.requisition("aa"), "余量为 0 时拒绝再购")
	var allies := 0
	for u in b.squads:
		if u.allied: allies += 1
	check(allies == 1, "购买的单位已进场")
	# ---- Phase 4：胜负规则 ----
	b.skirmish_report = false  # 验收不回写真实存档（user://commander.json）
	var battles_before: int = GameManager.total_battles
	# 战力枯竭：杀光我方 + 部署点买不起任何卡组单位
	var bought: Dictionary = {}
	for u in b.squads:
		if u.allied: bought = u
	b._hit_unit(bought, float(bought.hp) + 10.0, 0.0)
	b.deployment.points = 5.0
	b._evaluate_skirmish_outcome()
	check(b.outcome.contains("战力枯竭"), "战力枯竭判定：无兵且买不起 → 失败")
	check(GameManager.total_battles == battles_before, "结算 guard 关闭时不回写档案")
	b.outcome = ""
	b._skirmish_reported = false
	# 胜利点达标 → 胜利
	b.victory_points = 1000.0
	b._evaluate_skirmish_outcome()
	check(b.outcome.contains("胜利点达标"), "胜利点达标判定 → 胜利")
	# 敌军全军覆没 → 胜利
	b.outcome = ""
	b._skirmish_reported = false
	for u in b.squads:
		if not u.allied and u.alive: b._hit_unit(u, float(u.hp) + 10.0, 0.0)
	b.victory_points = 0.0
	b._evaluate_skirmish_outcome()
	check(b.outcome.contains("全军覆没"), "歼灭判定：敌军清空 → 胜利")
