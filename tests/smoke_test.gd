extends Node
## 无头冒烟测试 Phase 2/3：战斗全流程 + 装甲/迷雾/天气/工事/士气 + 技能系统 + 战役逻辑
## 详细模式：逐秒快照 + 阵亡日志，用于诊断战斗流程

const MAX_SIM_SECONDS := 300.0
const REAL_DEADLINE_MS := 120000
const VERBOSE := false

const AIAdvisor = preload("res://scripts/core/ai_advisor.gd")
const AdaptiveDifficulty = preload("res://scripts/core/adaptive_difficulty.gd")
const Localization = preload("res://scripts/core/localization.gd")
const AirSupport = preload("res://scripts/battle/air_support.gd")
const StrategicAI = preload("res://scripts/campaign/strategic_ai.gd")
const SettingsDialog = preload("res://scripts/menu/settings_dialog.gd")
const HelpDialog = preload("res://scripts/menu/help_dialog.gd")
const RankSystem = preload("res://scripts/data/rank_system.gd")
const Commander = preload("res://scripts/data/commander.gd")
const SaveSystem = preload("res://scripts/core/save_system.gd")
const IsoRenderer = preload("res://scripts/battle/iso_renderer.gd")
const SpriteLoader = preload("res://scripts/battle/sprite_loader.gd")

var _fails := 0
var _passes := 0


func _ready() -> void:
	print("[SMOKE] === 开始冒烟测试（Phase 1~5 全阶段全量验证） ===")

	await _test_iso_renderer_and_assets()
	await _test_phase4_5_data()
	await _test_commander_and_save_system()
	await _test_skill_system()
	await _test_auto_resolve()
	await _test_weather_logic()
	await _test_campaign_logic()
	await _test_ai_advisor()
	await _test_adaptive_difficulty()
	await _test_localization()
	await _test_air_support()
	await _test_strategic_ai()
	await _test_dialogs()

	await _run_one({
		"tutorial": true, "random_map": false, "seed": 20260910,
		"player": {"infantry_rifle": 3, "infantry_mg": 1, "infantry_mortar": 1},
		"enemy": {"infantry_rifle": 2, "infantry_mg": 1},
	}, "training")
	await _run_one({
		"tutorial": false, "random_map": false, "seed": 20260910,
		"player": {"infantry_rifle": 3, "infantry_mg": 1, "infantry_mortar": 1},
		"enemy": {"infantry_rifle": 3, "infantry_mg": 1, "infantry_mortar": 1},
	}, "fixed-5v5")
	await _run_one({
		"tutorial": false, "random_map": true, "seed": 777,
		"player": {"infantry_rifle": 3, "infantry_mg": 1, "infantry_mortar": 1},
		"enemy": {"infantry_rifle": 3, "infantry_mg": 1, "infantry_mortar": 1},
	}, "random-5v5")
	await _run_one({
		"tutorial": false, "random_map": false, "seed": 8888, "fog": true, "weather": "clear",
		"player": {"light_tank": 1, "medium_tank": 1, "infantry_at": 1, "infantry_rifle": 1},
		"enemy": {"light_tank": 1, "medium_tank": 1, "infantry_at": 1},
	}, "armor-battle")
	await _run_one({
		"tutorial": false, "random_map": false, "seed": 9999, "fog": true, "weather": "rain",
		"player": {"infantry_rifle": 3, "infantry_mg": 1, "supply_truck": 1},
		"enemy": {"infantry_rifle": 3, "infantry_mg": 1},
	}, "fog-rain-supply")
	# Phase 4/5 联合兵种：重型坦克、侦察车、海军巨炮与空军
	await _run_one({
		"tutorial": false, "random_map": false, "seed": 19440606, "fog": true, "weather": "clear",
		"naval_support": true, "air_support": true, "barrages": 3,
		"player": {"heavy_tank": 1, "recon_car": 1, "infantry_rifle": 2, "supply_truck": 1},
		"enemy": {"medium_tank": 1, "infantry_mg": 2, "infantry_rifle": 2},
	}, "combined-arms-normandy")
	await _test_engineer_fort()

	print("[SMOKE] === 全部完成：通过 %d / 失败 %d ===" % [_passes, _fails])
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(1 if _fails > 0 else 0)


func _ok(cond: bool, label: String) -> void:
	if cond:
		_passes += 1
	else:
		_fails += 1
		push_error("[SMOKE] ✗ %s" % label)


# ==================== 2.5D 等距系统与资产测试 ====================

func _test_iso_renderer_and_assets() -> void:
	print("[SMOKE] --- 2.5d iso renderer & assets ---")
	# 1. 坐标互逆转换
	var p0 := IsoRenderer.grid_to_screen(0, 0)
	var g0 := IsoRenderer.screen_to_grid(p0)
	_ok(absf(g0.x) < 0.001 and absf(g0.y) < 0.001, "等距原点(0,0)逆变换精确")

	var p_test := IsoRenderer.grid_to_screen(12.5, 18.0)
	var g_test := IsoRenderer.screen_to_grid(p_test)
	_ok(absf(g_test.x - 12.5) < 0.001 and absf(g_test.y - 18.0) < 0.001, "等距任意点(12.5,18.0)逆变换精确")

	# 2. 瓦片整数坐标拾取
	var tile_pick := IsoRenderer.screen_to_grid_tile(p_test)
	_ok(tile_pick.x == 13 and tile_pick.y == 18, "等距瓦片四舍五入拾取对齐正确")

	# 3. 菱形顶点
	var diamond := IsoRenderer.get_iso_diamond_points(32.0, 16.0)
	_ok(diamond.size() == 4, "菱形包含4个顶点")
	_ok(diamond[0] == Vector2(0.0, -16.0) and diamond[2] == Vector2(0.0, 16.0), "菱形南北极点准确")

	# 4. Y-Sort 深度排序
	var z_north := IsoRenderer.get_depth_sort(5, 5)
	var z_south := IsoRenderer.get_depth_sort(6, 5)
	_ok(z_south > z_north, "Y-Sort南侧深度权值严格大于北侧")

	# 5. 包围盒
	var bounds := IsoRenderer.calculate_map_bounds(40, 30)
	_ok(bounds.size.x > 1000.0 and bounds.size.y > 600.0, "等距地图包围盒尺寸合理")

	# 6. 地面贴图加载
	var t_sand := SpriteLoader.get_ground_tile("sand")
	_ok(t_sand != null, "地面沙地贴图成功加载")

	var t_pebble := SpriteLoader.get_ground_tile("plain", 1)
	_ok(t_pebble != null, "沙地碎石变体贴图成功加载")

	var t_road := SpriteLoader.get_ground_tile("road")
	_ok(t_road != null, "道路贴图成功加载")

	var t_crater := SpriteLoader.get_crater_texture()
	_ok(t_crater != null, "弹坑地表贴图成功加载")

	# 7. 建筑与掩体贴图
	var t_wall := SpriteLoader.get_wall_tile()
	_ok(t_wall != null, "体素石墙贴图成功加载")

	var t_wall_ruin := SpriteLoader.get_wall_tile(true)
	_ok(t_wall_ruin != null, "断壁残垣废墟贴图成功加载")

	var t_sandbag := SpriteLoader.get_fort_tile("sandbag")
	_ok(t_sandbag != null, "沙袋掩体贴图成功加载")

	var t_trench := SpriteLoader.get_fort_tile("trench")
	_ok(t_trench != null, "战壕贴图成功加载")

	var t_mine := SpriteLoader.get_fort_tile("mine")
	_ok(t_mine != null, "反坦克地雷贴图成功加载")

	# 8. 自然与单位贴图
	var t_tree := SpriteLoader.get_nature_prop("tree")
	_ok(t_tree != null, "战地松木树木贴图成功加载")

	var t_cactus := SpriteLoader.get_nature_prop("cactus")
	_ok(t_cactus != null, "仙人掌贴图成功加载")

	var t_shrub := SpriteLoader.get_nature_prop("shrub")
	_ok(t_shrub != null, "灌木植被贴图成功加载")

	var t_unit_blue := SpriteLoader.get_unit_texture("infantry_rifle", 0)
	var t_unit_red := SpriteLoader.get_unit_texture("infantry_rifle", 1)
	_ok(t_unit_blue != null and t_unit_red != null, "蓝/红双方步兵贴图成功加载")

	var t_tank := SpriteLoader.get_unit_texture("light_tank", 0)
	_ok(t_tank != null, "战车贴图成功加载")

	var t_heavy := SpriteLoader.get_unit_texture("heavy_tank", 0)
	_ok(t_heavy != null, "重型坦克贴图成功加载")

	var t_truck := SpriteLoader.get_unit_texture("supply_truck", 0)
	_ok(t_truck != null, "补给卡车贴图成功加载")

	var t_wpn := SpriteLoader.get_weapon_texture("cannon_88mm")
	_ok(t_wpn != null, "3D兵器火炮图鉴成功加载")

	var t_exp := SpriteLoader.get_explosion_texture()
	_ok(t_exp != null, "爆炸特效贴图成功加载")


# ==================== Phase 4/5 数据与系统测试 ====================

func _test_phase4_5_data() -> void:
	print("[SMOKE] --- phase 4/5 data ---")
	var units: Dictionary = DataLoader.get_all_units()
	_ok(units.has("heavy_tank"), "应包含重型坦克")
	_ok(units.has("apc"), "应包含装甲输送车")
	_ok(units.has("recon_car"), "应包含侦察车")
	_ok(units.has("howitzer"), "应包含自行榴弹炮")
	_ok(units.size() >= 12, "兵种总数应 >= 12（当前 %d）" % units.size())

	var weapons: Dictionary = DataLoader.get_all_weapons()
	_ok(weapons.has("cannon_88mm"), "包含88mm反坦克炮")
	_ok(weapons.has("howitzer_155mm"), "包含155mm榴弹炮")
	_ok(weapons.has("air_bomb"), "包含航空航弹")
	_ok(weapons.has("naval_shell"), "包含大口径舰炮弹")

	var missions: Dictionary = DataLoader.get_missions()
	var chapters: Array = missions.get("chapters", [])
	_ok(chapters.size() >= 5, "任务章节数应 >= 5（当前 %d）" % chapters.size())
	var total_m := 0
	for c in chapters:
		total_m += (c.get("missions", []) as Array).size()
	_ok(total_m >= 23, "任务总关卡数应 >= 23（当前 %d）" % total_m)

	var hist: Dictionary = DataLoader.get_historical()
	_ok(hist.get("id", "") == "normandy_1944", "历史战役为诺曼底登陆")
	_ok((hist.get("missions", []) as Array).size() == 4, "诺曼底战役包含4个任务")

	var sandbox: Dictionary = DataLoader.get_sandbox()
	_ok((sandbox.get("regions", []) as Array).size() == 24, "沙盘战役包含24个区域")
	_ok((sandbox.get("connections", []) as Array).size() >= 30, "沙盘区域连接网络完整")


func _test_commander_and_save_system() -> void:
	print("[SMOKE] --- commander & save system ---")
	# 1. 军衔体系测试
	_ok(RankSystem.get_rank_name(1) == "排长", "军衔1级名称为排长")
	_ok(RankSystem.get_rank_name(7) == "军长", "军衔7级名称为军长")
	_ok(RankSystem.get_max_units(1) == 4, "排长部队上限为4")
	_ok(RankSystem.get_max_units(7) == 100, "军长部队上限为100")
	var unlocked_1 := RankSystem.get_unlocked_units(1)
	_ok(unlocked_1.has("infantry_rifle"), "排长包含步枪班")
	var unlocked_7 := RankSystem.get_unlocked_units(7)
	_ok(unlocked_7.has("bomber"), "军长包含轰炸机")
	_ok(unlocked_7.size() >= 15, "军长累计解锁兵种应 >= 15")

	# 2. 指挥官成长测试
	var cmd := Commander.new()
	cmd.name = "张将军"
	cmd.rank = 1
	cmd.reputation = 0
	_ok(cmd.rank == 1, "初始军衔为1")
	var prom := cmd.add_reputation(250)
	_ok(prom == 2, "声望达到250应晋升为连长(2)")
	_ok(cmd.skill_points == 2, "每次晋升应获得2点技能点")
	var prom2 := cmd.add_reputation(400)
	_ok(prom2 == 3, "声望达到650应晋升为营长(3)")
	_ok(cmd.skill_points == 4, "累计应有4点技能点")

	# 3. 技能战斗加成测试
	cmd.learned_skills.append("focus_fire")
	_ok(cmd.get_accuracy_bonus() > 0.1, "学习集中火力后命中加成有效")
	cmd.learned_skills.append("iron_wall")
	_ok(cmd.get_defense_bonus() >= 10.0, "学习铁壁后装甲加成有效")
	cmd.learned_skills.append("recon_instinct")
	_ok(cmd.get_sight_bonus() >= 1.0, "学习侦察本能后视野加成有效")

	# 4. SaveSystem 存档与读档测试
	var test_slot := 4
	var save_data := cmd.serialize()
	save_data["completed_missions"] = ["train_1", "train_2"]
	save_data["campaign_state"] = {"turn": 3, "player_regions": ["r1", "r2"]}
	var ok_save := SaveSystem.save_game(test_slot, save_data)
	_ok(ok_save, "SaveSystem 槽位4保存成功")
	_ok(SaveSystem.has_slot(test_slot), "SaveSystem 应存在槽位4")

	var loaded := SaveSystem.load_game(test_slot)
	_ok(not loaded.is_empty(), "SaveSystem 槽位4读取成功")
	_ok(loaded.get("name") == "张将军", "读取的数据姓名正确")
	_ok(int(loaded.get("rank", 1)) == 3, "读取的数据军衔等级正确")
	_ok((loaded.get("completed_missions", []) as Array).size() == 2, "读取的任务完成记录正确")

	var summary := SaveSystem.get_slot_summary(test_slot)
	_ok(summary.get("exists") == true, "槽位摘要存在标记为true")
	_ok(summary.get("commander_name") == "张将军", "槽位摘要指挥官姓名一致")

	var ok_del := SaveSystem.delete_slot(test_slot)
	_ok(ok_del, "槽位4清理删除成功")
	_ok(not SaveSystem.has_slot(test_slot), "删除后槽位4不应存在")


func _test_ai_advisor() -> void:
	print("[SMOKE] --- ai advisor ---")
	var adv := AIAdvisor.get_tactical_advice({
		"my_alive": 5, "enemy_alive": 8, "my_tanks": 0, "enemy_tanks": 2,
		"enemy_mortars": 1, "weather": "rain", "low_ammo": true, "suppressed": 2
	})
	_ok(not (adv.get("suggestions", []) as Array).is_empty(), "应生成战术建议")
	_ok(adv.get("overall", "") != "", "应生成宏观态势总评")

	var rev := AIAdvisor.get_battle_review(true, "S", 10, 0, 120)
	_ok(rev.get("headline", "") != "", "战后复盘应有标题")
	_ok(rev.get("doctrine", "") != "", "战后复盘应有军事箴言")

	var rnd_m := AIAdvisor.generate_random_mission(GameManager.rank)
	_ok(rnd_m.has("mission_id"), "随机任务应有任务ID")
	_ok(rnd_m.has("config"), "随机任务应有战斗配置")


func _test_adaptive_difficulty() -> void:
	print("[SMOKE] --- adaptive difficulty ---")
	var init_mod := AdaptiveDifficulty.get_ai_accuracy_modifier()
	_ok(init_mod >= 0.75 and init_mod <= 1.30, "难度系数范围正常")
	AdaptiveDifficulty.record_battle(true)
	AdaptiveDifficulty.record_battle(true)
	var win_rate_str := AdaptiveDifficulty.get_win_rate_text()
	_ok(win_rate_str != "", "胜率文本生成正常")


func _test_localization() -> void:
	print("[SMOKE] --- localization ---")
	Localization.set_language("zh")
	_ok(Localization.t("game_title") == "铁血指挥官", "中文本地化正常")
	Localization.set_language("en")
	_ok(Localization.t("game_title") == "Iron Commander", "英文本地化正常")
	Localization.set_language("zh")


func _test_air_support() -> void:
	print("[SMOKE] --- air support ---")
	var dummy_map := BattleMap.new()
	add_child(dummy_map)
	dummy_map.setup(1234, false)
	var dummy_fx := Effects.new()
	add_child(dummy_fx)
	var dummy_fog := Fog.new()
	add_child(dummy_fog)
	dummy_fog.setup(dummy_map)

	var air := AirSupport.new()
	add_child(air)
	air.setup(dummy_map, dummy_fx, dummy_fog)
	air.naval_available = true
	air.air_available = true

	_ok(air.can_call_recon(), "侦察机初始可用")
	_ok(air.can_call_strafe(), "攻击机初始可用")
	_ok(air.can_call_bomb(), "轰炸机初始可用")
	_ok(air.can_call_naval(), "舰炮初始可用")

	_ok(air.call_recon(Vector2(500, 500)), "呼叫空中侦察成功")
	_ok(not air.can_call_recon(), "侦察呼叫后进入冷却")
	_ok(air.call_strafe(Vector2(600, 600)), "呼叫攻击机扫射成功")
	_ok(air.call_bomb(Vector2(700, 700)), "呼叫地毯轰炸成功")
	_ok(air.call_naval(Vector2(800, 800)), "呼叫战列舰舰炮成功")

	air.queue_free()
	dummy_fog.queue_free()
	dummy_fx.queue_free()
	dummy_map.queue_free()


func _test_strategic_ai() -> void:
	print("[SMOKE] --- strategic ai ---")
	var s_data := DataLoader.get_sandbox()
	var g := {
		"id": "eg_test", "name": "敌装甲先锋", "region": "s_green_hills",
		"units": ["medium_tank", "medium_tank"], "mp": 2, "supply": 1.0, "starving": 0
	}
	var mock_state := {
		"turn": 1,
		"regions": {"s_green_hills": 1, "s_central_cross": -1},
		"groups": [g]
	}
	var adj := {"s_green_hills": {"s_central_cross": 10}}
	var dec := StrategicAI.decide_group_action(g, mock_state, adj, s_data)
	_ok(dec.has("action"), "战略AI应输出决策动作")


func _test_dialogs() -> void:
	print("[SMOKE] --- settings & help & camera ---")
	var settings := SettingsDialog.new()
	add_child(settings)
	_ok(settings != null, "系统设置对话框实例化正常")
	settings.queue_free()

	var handbook := HelpDialog.new()
	add_child(handbook)
	_ok(handbook != null, "军事作战手册对话框实例化正常")
	handbook.queue_free()

	var save_dlg := SaveLoadDialog.new()
	add_child(save_dlg)
	_ok(save_dlg != null, "存档对话框实例化正常")
	save_dlg.queue_free()

	# 自由摄像机缩放、旋转与归正功能测试
	var cam := BattleCamera.new()
	add_child(cam)
	var dummy_map := BattleMap.new()
	add_child(dummy_map)
	dummy_map.setup(1234, false)
	cam.setup(dummy_map, Vector2(500, 500))
	_ok(cam.zoom == Vector2.ONE, "摄像机初始缩放应为 1.0")
	cam.rotate_view(BattleCamera.ROTATION_STEP)
	_ok(is_equal_approx(cam._target_rotation, PI / 4.0), "向右旋转 45 度目标值正常")
	cam.rotate_view(-BattleCamera.ROTATION_STEP)
	_ok(is_equal_approx(cam._target_rotation, 0.0), "向左旋转 45 度归正正常")
	cam.zoom_by(1.2)
	_ok(cam.zoom.x > 1.0, "放大摄像机正常")
	cam.reset_view()
	_ok(cam.zoom == Vector2.ONE and cam.rotation == 0.0, "重置视角正常")
	cam.queue_free()
	dummy_map.queue_free()


# ==================== 技能系统 ====================

func _test_skill_system() -> void:
	print("[SMOKE] --- skill-system ---")
	var snap := {
		"rank": GameManager.rank, "skill_points": GameManager.skill_points,
		"unlocked": (GameManager.unlocked_skills as Array).duplicate(),
	}
	GameManager.rank = 3
	GameManager.skill_points = 2
	GameManager.unlocked_skills = []

	_ok(GameManager.skill_status("inspire_charge") == "available", "rank1 无前置应可学")
	_ok(GameManager.skill_status("focus_fire") == "locked", "rank3 有前置应锁定")
	_ok(GameManager.skill_status("flank_tactics") == "locked", "前置未学应锁定")
	_ok(GameManager.learn_skill("flank_tactics") != "", "前置缺失学习应失败")
	_ok(GameManager.learn_skill("inspire_charge") == "", "学习鼓舞冲锋")
	_ok(GameManager.skill_points == 1, "技能点应扣减")
	_ok(GameManager.skill_status("flank_tactics") == "available", "前置已学应可学")
	_ok(GameManager.learn_skill("flank_tactics") == "", "学习侧翼战术")
	_ok(GameManager.skill_points == 0, "技能点归零")
	_ok(GameManager.learn_skill("focus_fire") != "", "技能点不足应失败")
	_ok(GameManager.skill_status("blitzkrieg") == "locked", "rank6 超出军衔应锁定")

	GameManager.rank = snap["rank"]
	GameManager.skill_points = snap["skill_points"]
	GameManager.unlocked_skills = snap["unlocked"]
	GameManager.save_game()
	print("[SMOKE] skill-system: 完成")


# ==================== 自动结算 ====================

func _test_auto_resolve() -> void:
	print("[SMOKE] --- auto-resolve ---")
	var strong: Array = ["infantry_rifle", "infantry_rifle", "light_tank", "infantry_mg", "infantry_mortar"]
	var weak: Array = ["infantry_rifle"]
	var r: Dictionary = AutoResolve.resolve(strong, weak)
	_ok(bool(r["attacker_wins"]), "优势方应获胜 ratio=%.2f" % float(r["ratio"]))
	var r2: Dictionary = AutoResolve.resolve(weak, strong, 1.0, 1.0, 1.5)
	_ok(not bool(r2["attacker_wins"]), "劣势方应失败 ratio=%.2f" % float(r2["ratio"]))
	var r3: Dictionary = AutoResolve.resolve([], [])
	_ok(bool(r3["attacker_wins"]), "空对空攻方胜")

	var after: Array = AutoResolve.apply_losses(["a", "b", "c", "d"], 2)
	_ok(after.size() == 2, "损失扣除应剩2 got=%d" % after.size())
	var pw: float = AutoResolve.group_power(["medium_tank"], 0.5)
	_ok(pw > 0.0, "半补给战力应>0 got=%.1f" % pw)
	print("[SMOKE] auto-resolve: 完成")


# ==================== 天气与迷雾 ====================

func _test_weather_logic() -> void:
	print("[SMOKE] --- weather/fog-logic ---")
	_ok(WeatherSys.sight_mult("fog") < 1.0 and WeatherSys.sight_mult("fog") <= 0.5, "浓雾视野应减半")
	_ok(WeatherSys.speed_mult("rain") < 1.0, "雨天移速应降低")
	_ok(WeatherSys.acc_mult("night") < 1.0, "夜间命中应降低")
	_ok(WeatherSys.sight_mult("clear") == 1.0, "晴天无惩罚")
	for i in 30:
		var w := WeatherSys.random_weather(RandomNumberGenerator.new())
		_ok(WeatherSys.valid(w), "随机天气应合法 got=%s" % w)
		if not WeatherSys.valid(w):
			break
	print("[SMOKE] weather/fog-logic: 完成")


# ==================== 战役逻辑 ====================

func _test_campaign_logic() -> void:
	print("[SMOKE] --- campaign-logic ---")
	var data: Dictionary = DataLoader.get_campaign()
	var rids := {}
	for r in data["regions"]:
		rids[String(r["id"])] = r
	_ok(rids.size() >= 8, "战役区域应≥8 got=%d" % rids.size())
	for c in data["connections"]:
		_ok(rids.has(String(c["from"])) and rids.has(String(c["to"])),
			"连接引用存在区域 %s-%s" % [c["from"], c["to"]])
		if not (rids.has(String(c["from"])) and rids.has(String(c["to"]))):
			return
	for rid in (data["enemy"]["garrisons"] as Dictionary).keys():
		_ok(rids.has(String(rid)), "驻军引用存在区域 %s" % rid)

	# 快照战役状态，测试后恢复
	var snap_state: Dictionary = GameManager.campaign_state.duplicate(true)
	GameManager.campaign_state = {}
	GameManager.pending_campaign_battle = {}

	var scene: PackedScene = load("res://scenes/campaign/campaign_scene.tscn")
	var cs = scene.instantiate()
	add_child(cs)
	await get_tree().process_frame
	await get_tree().process_frame

	_ok(not cs.state.is_empty(), "战役状态应初始化")
	_ok((cs.state["groups"] as Array).size() > 0, "应有作战编队")
	var p_groups: int = cs._groups_of(0).size()
	var regions0: int = (cs.state["regions"] as Dictionary).values().count(0)
	_ok(p_groups >= 1 and regions0 >= 2, "我方编队/区域应≥1/2 got=%d/%d" % [p_groups, regions0])

	# 敌方回合 ×3 + 补给/增援/饥饿/胜利判定
	for i in 3:
		cs._enemy_phase()
		cs._recalc_supply()
		cs._spawn_reinforcements()
		cs._starvation()
		cs.state["turn"] = int(cs.state["turn"]) + 1
		cs._check_victory()
	_ok(true, "敌方回合推演无崩溃 turn=%d" % int(cs.state["turn"]))

	# 自动结算一场进攻：我方编队攻打相邻敌区
	var g0: Dictionary = {}
	for g in cs._groups_of(0):
		if not (g["units"] as Array).is_empty():
			g0 = g
			break
	if g0.is_empty():
		_ok(false, "应存在非空我方编队")
	else:
		var target := ""
		for rid in (cs._adj[String(g0["region"])] as Dictionary).keys():
			if int(cs.state["regions"][rid]) == 1:
				target = String(rid)
				break
		if target == "":
			_ok(true, "无可攻打相邻敌区（跳过自动结算）")
		else:
			var def_before: int = cs._defenders_of(target).size()
			cs._auto_battle(g0, target)
			_ok(true, "自动结算执行无崩溃（敌守军 %d→%d）" % [def_before, cs._defenders_of(target).size()])

	# 手动战斗结果回传
	var g1: Dictionary = {}
	for g in cs._groups_of(0):
		if not (g["units"] as Array).is_empty():
			g1 = g
			break
	if not g1.is_empty():
		var target2 := ""
		for rid in (cs._adj[String(g1["region"])] as Dictionary).keys():
			if int(cs.state["regions"][rid]) == 1 and not cs._defenders_of(rid).is_empty():
				target2 = String(rid)
				break
		if target2 != "":
			cs.state["pending"] = {"group": g1["id"], "region": target2, "origin": String(g1["region"])}
			GameManager.pending_campaign_battle = {
				"victory": true, "retreated": false,
				"player_survivors": (g1["units"] as Array).duplicate(),
				"enemy_survivors": [],
			}
			cs._apply_pending_battle()
			_ok(int(cs.state["regions"][target2]) == 0, "手动战斗胜利应占领 %s" % target2)
			_ok(GameManager.pending_campaign_battle.is_empty(), "待处理结果应清空")
		else:
			_ok(true, "无手动战斗目标（跳过）")

	cs.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame

	GameManager.campaign_state = snap_state
	GameManager.pending_campaign_battle = {}
	GameManager.save_game()
	print("[SMOKE] campaign-logic: 完成")


# ==================== 工兵工事 ====================

func _test_engineer_fort() -> void:
	print("[SMOKE] --- engineer-fort ---")
	GameManager.pending_battle = {
		"tutorial": false, "random_map": false, "seed": 20260910,
		"player": {"engineer": 1, "infantry_rifle": 2},
		"enemy": {"infantry_rifle": 2},
	}
	var scene: PackedScene = load("res://scenes/battle/battle_scene.tscn")
	var battle = scene.instantiate()
	add_child(battle)
	await get_tree().process_frame
	battle._auto_deploy()
	await get_tree().process_frame
	battle._start_combat()
	if battle.phase != 1:
		_ok(false, "工事测试：战斗未能开始 phase=%d" % battle.phase)
		battle.queue_free()
		await get_tree().process_frame
		return

	var engineer = null
	for u in battle.player_units:
		if u != null and is_instance_valid(u) and u.def.can_build:
			engineer = u
			break
	if engineer == null:
		_ok(false, "工事测试：未找到工兵")
		battle.queue_free()
		await get_tree().process_frame
		return

	var tile: Vector2i = battle.map.world_to_tile(engineer.position) + Vector2i(2, 0)
	for d in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2), Vector2i(3, 0)]:
		var t: Vector2i = battle.map.world_to_tile(engineer.position) + d
		if battle.map.in_bounds(t) and battle.map.fort_at(t) == "":
			tile = t
			break
	battle.set_selection([engineer])
	battle._build_armed = "sandbag"
	battle._order_build_at(battle.map.tile_center(tile))
	_ok(engineer.build_order.get("type", "") == "sandbag", "工兵应接受建造命令")

	Engine.time_scale = 40.0
	var waited := 0.0
	while waited < 120.0 and battle.map.fort_at(tile) == "":
		await get_tree().create_timer(2.0).timeout
		waited += 2.0
		if waited > 30.0 and engineer != null and is_instance_valid(engineer) and not engineer.dead:
			# 建造可能被战斗打断，重新下达
			if not engineer.build_order.has("tile") and engineer.map.fort_at(tile) == "":
				battle.set_selection([engineer])
				battle._build_armed = "sandbag"
				battle._order_build_at(battle.map.tile_center(tile))
	Engine.time_scale = 1.0
	_ok(battle.map.fort_at(tile) == "sandbag", "沙袋工事应建成 got=%s waited=%.0f" % [battle.map.fort_at(tile), waited])

	if battle.map.fort_at(tile) == "sandbag":
		var info: Dictionary = BattleMap.FORT_INFO["sandbag"]
		_ok(int(info["defense"]) == 25, "沙袋防御值应=25")

	# 士气系统抽查：模拟重火力下士气应下降但不崩溃
	for u in battle.player_units:
		if u != null and is_instance_valid(u) and not u.dead:
			u.add_suppression(40.0)
			u._update_morale(1.0)
	_ok(true, "士气系统调用无崩溃")

	battle.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	print("[SMOKE] engineer-fort: 完成")


# ==================== 战斗全流程 ====================

func _run_one(cfg: Dictionary, label: String) -> void:
	print("[SMOKE] --- %s ---" % label)
	GameManager.pending_battle = cfg
	var scene: PackedScene = load("res://scenes/battle/battle_scene.tscn")
	var battle := scene.instantiate()
	add_child(battle)
	await get_tree().process_frame

	if battle.enemy_units.is_empty():
		_ok(false, "%s: 敌方单位生成失败 e=%d" % [label, battle.enemy_units.size()])
		battle.queue_free()
		await get_tree().process_frame
		return

	battle._auto_deploy()
	await get_tree().process_frame
	if battle.player_units.is_empty():
		_ok(false, "%s: 玩家单位部署失败 p=%d" % [label, battle.player_units.size()])
		battle.queue_free()
		await get_tree().process_frame
		return
	battle._start_combat()
	if battle.phase != 1:
		_ok(false, "%s: 战斗未能开始 phase=%d" % [label, battle.phase])
		battle.queue_free()
		await get_tree().process_frame
		return
	_ok(true, "%s: 战斗开始 p=%d e=%d" % [label, battle.player_units.size(), battle.enemy_units.size()])

	# 迷雾/天气验证
	if bool(cfg.get("fog", false)) and battle.fog != null:
		var visible_tiles := 0
		for y in battle.map.MAP_H:
			for x in battle.map.MAP_W:
				if battle.fog.is_visible_tile(Vector2i(x, y)):
					visible_tiles += 1
		_ok(visible_tiles > 10, "%s: 迷雾可见格应>10 got=%d" % [label, visible_tiles])
		var enemy_seen := 0
		for e in battle.enemy_units:
			if e != null and is_instance_valid(e) and e.visible:
				enemy_seen += 1
		_ok(true, "%s: 迷雾敌方可见 %d/%d（初始远处应少见）" % [label, enemy_seen, battle.enemy_units.size()])
	if cfg.has("weather"):
		_ok(battle.weather == String(cfg["weather"]), "%s: 天气应=%s got=%s" % [label, cfg["weather"], battle.weather])

	if VERBOSE:
		for u in battle.player_units:
			u.died.connect(func(unit): print("[SMOKE] t=%.1f 阵亡: %s hp=%d 弹药=%d" % [battle.elapsed, unit.unit_name, unit.hp, unit.ammo]))
			u.ammo_empty.connect(func(unit): print("[SMOKE] t=%.1f 弹药耗尽: %s" % [battle.elapsed, unit.unit_name]))
		for u in battle.enemy_units:
			u.died.connect(func(unit): print("[SMOKE] t=%.1f 敌方阵亡: %s" % [battle.elapsed, unit.unit_name]))

	var all: Array = []
	for u in battle.player_units:
		all.append(u)
	battle.set_selection(all)
	battle._issue_move(Vector2(BattleMap.TILE * 24, BattleMap.TILE * 15), true)
	print("[SMOKE] %s: 部署 %d 单位，战斗开始，已下达攻击移动" % [label, all.size()])

	# 车辆油料检查
	var vehicles := 0
	var vehicles_moving := 0
	for u in battle.player_units:
		if u != null and is_instance_valid(u) and u.is_vehicle():
			vehicles += 1
			if u.fuel > 0.0:
				vehicles_moving += 1
	if vehicles > 0:
		_ok(vehicles_moving == vehicles, "%s: 车辆初始油料应充足 %d/%d" % [label, vehicles_moving, vehicles])

	Engine.time_scale = 40.0
	var sim := 0.0
	var reissued := false
	var start_ms := Time.get_ticks_msec()
	while battle.phase == 1 and sim < MAX_SIM_SECONDS:
		if Time.get_ticks_msec() - start_ms > REAL_DEADLINE_MS:
			push_warning("[SMOKE] %s: 真实时间超限" % label)
			break
		await get_tree().create_timer(2.0).timeout
		sim += 2.0
		if int(sim) % 20 == 0 and sim > 10.0:
			var alive: Array = []
			for u in battle.player_units:
				if u != null and is_instance_valid(u) and not u.dead:
					alive.append(u)
			if not alive.is_empty():
				var target: Unit = null
				var best_d := INF
				for e in battle.enemy_units:
					if e != null and is_instance_valid(e) and not e.dead:
						var d: float = alive[0].position.distance_to(e.position)
						if d < best_d:
							best_d = d
							target = e
				battle.set_selection(alive)
				if target != null:
					battle._issue_attack(target)
					if battle.air_support != null:
						if battle.air_support.can_call_naval():
							battle.air_support.call_naval(target.position)
						elif battle.air_support.can_call_bomb():
							battle.air_support.call_bomb(target.position)
						elif battle.air_support.can_call_recon():
							battle.air_support.call_recon(target.position)
				else:
					battle._issue_move(Vector2(BattleMap.TILE * 30, BattleMap.TILE * 15), true)
	Engine.time_scale = 1.0

	var p_alive: int = battle._alive_count(battle.player_units)
	var e_alive: int = battle._alive_count(battle.enemy_units)
	var phase_names := ["DEPLOY", "COMBAT", "RESULT"]
	var outcome := "phase=%s sim=%.0fs player_alive=%d enemy_alive=%d elapsed=%.0f" % [
		phase_names[battle.phase], sim, p_alive, e_alive, battle.elapsed]
	if battle.phase == 2:
		_ok(true, "%s: %s RESULT-REACHED kills=%d" % [label, outcome, _total_kills(battle)])
	else:
		_fails += 1
		push_error("[SMOKE] %s: 战斗未在时限内结束 %s" % [label, outcome])
		_print_snapshot(battle, sim)
	if VERBOSE:
		_print_snapshot(battle, sim)
	battle.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


func _print_snapshot(battle: Node, sim: float) -> void:
	var lines: Array = []
	for u in battle.player_units:
		if u != null and is_instance_valid(u) and not u.dead:
			lines.append("P[%s hp=%d 弹=%d 状态=%s tgt=%s pos=(%.0f,%.0f)]" % [
				u.unit_name, u.hp, u.ammo, u.status_text(),
				"有" if u._target_valid() else "无", u.position.x, u.position.y])
		elif u != null and is_instance_valid(u):
			lines.append("P[%s 已阵亡]" % u.unit_name)
	for u in battle.enemy_units:
		if u != null and is_instance_valid(u) and not u.dead:
			lines.append("E[%s hp=%d 弹=%d tgt=%s pos=(%.0f,%.0f)]" % [
				u.unit_name, u.hp, u.ammo,
				"有" if u._target_valid() else "无", u.position.x, u.position.y])
	print("[SMOKE] --- t=%.0f ---\n[SMOKE] %s" % [sim, " | ".join(lines)])


func _total_kills(battle: Node) -> int:
	var alive := 0
	for u in battle.enemy_units:
		if u != null and is_instance_valid(u) and not u.dead:
			alive += 1
	return battle.enemy_units.size() - alive
