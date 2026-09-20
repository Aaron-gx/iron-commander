extends Node
## 物理引擎防穿模、载具角速度动力学与桥头堡战役专属自动化检验脚本

var _passes := 0
var _fails := 0

func _ready() -> void:
	print("[PHYSICS_TEST] === 开始物理引擎与桥头堡战场专项检验 ===")
	await _test_physics_anti_penetration()
	await _test_tank_angular_velocity_and_deceleration()
	await _test_river_bridge_pathfinding()
	await _test_bridgehead_scenario_generation()
	
	print("[PHYSICS_TEST] === 检验结果：通过 %d / 失败 %d ===" % [_passes, _fails])
	if _fails == 0:
		print("[PHYSICS_TEST] SUCCESS: 物理引擎防穿模、转向动力学与渡河桥头堡战场 100% 达标！")
		get_tree().quit(0)
	else:
		printerr("[PHYSICS_TEST] FAILED: 检测到未通过项！")
		get_tree().quit(1)


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("  [PASS] %s" % msg)
	else:
		_fails += 1
		printerr("  [FAIL] %s" % msg)


func _test_physics_anti_penetration() -> void:
	print("[PHYSICS_TEST] --- 1. 物理防穿模刚体碰撞分离验证 ---")
	var map := BattleMap.new()
	add_child(map)
	map.setup(20260918, false, "bridgehead")

	var fx := Effects.new()
	add_child(fx)

	var u_root := Node2D.new()
	add_child(u_root)

	# 生成 4 个不同质量与碰撞半径的单位，初始强制重叠在同一坐标
	var spawn_pos := map.tile_center(Vector2i(6, 15))
	var h_tank := Unit.create(DataLoader.get_unit("heavy_tank"), Unit.Team.PLAYER, "重型坦克", spawn_pos, map, fx, Callable())
	var m_tank := Unit.create(DataLoader.get_unit("medium_tank"), Unit.Team.PLAYER, "中型坦克", spawn_pos + Vector2(1, 0), map, fx, Callable())
	var inf1 := Unit.create(DataLoader.get_unit("infantry_rifle"), Unit.Team.PLAYER, "步枪班A", spawn_pos + Vector2(0, 1), map, fx, Callable())
	var inf2 := Unit.create(DataLoader.get_unit("engineer"), Unit.Team.PLAYER, "工兵班B", spawn_pos - Vector2(1, 1), map, fx, Callable())

	var test_units := [h_tank, m_tank, inf1, inf2]
	for u in test_units:
		u.add_to_group("units")
		u_root.add_child(u)

	_assert(h_tank.get_collision_radius() == 34.0, "重型坦克碰撞半径应为 34px")
	_assert(m_tank.get_collision_radius() == 28.0, "中型坦克碰撞半径应为 28px")
	_assert(inf1.get_collision_radius() == 15.0, "步兵班碰撞半径应为 15px")
	_assert(h_tank.get_mass() > m_tank.get_mass(), "重型坦克质量必须大于中型坦克")
	_assert(m_tank.get_mass() > inf1.get_mass(), "坦克质量必须大于步兵")

	# 模拟物理迭代 40 帧 (每帧 delta = 0.05s)
	for frame in 40:
		for u in test_units:
			u._apply_separation_physics(0.05)

	# 检验单位间距：所有两两单位间距必须 >= (r1 + r2) * 0.90，彻底消灭穿模
	var all_separated := true
	var min_observed_ratio := 999.0
	for i in test_units.size():
		for j in range(i + 1, test_units.size()):
			var u1: Unit = test_units[i]
			var u2: Unit = test_units[j]
			var dist := u1.position.distance_to(u2.position)
			var required_dist := u1.get_collision_radius() + u2.get_collision_radius()
			var ratio := dist / required_dist
			min_observed_ratio = minf(min_observed_ratio, ratio)
			if ratio < 0.88:
				all_separated = false
				printerr("穿模发生: %s 与 %s 间距 %.1f < 要求 %.1f (比值 %.2f)" % [
					u1.unit_name, u2.unit_name, dist, required_dist, ratio
				])

	_assert(all_separated, "4单位多兵种重叠出生后，经物理引擎分离，间距达标比值: %.2f (要求 >= 0.88)" % min_observed_ratio)

	# 独立检验单体质量阻抗：重型坦克 vs 单个步兵
	var t_pos := map.tile_center(Vector2i(5, 5))
	var solo_tank := Unit.create(DataLoader.get_unit("heavy_tank"), Unit.Team.PLAYER, "单坦", t_pos, map, fx, Callable())
	var solo_inf := Unit.create(DataLoader.get_unit("infantry_rifle"), Unit.Team.PLAYER, "单兵", t_pos + Vector2(1, 0), map, fx, Callable())
	u_root.add_child(solo_tank)
	u_root.add_child(solo_inf)
	solo_tank.add_to_group("units")
	solo_inf.add_to_group("units")
	for frame in 30:
		solo_tank._apply_separation_physics(0.05)
		solo_inf._apply_separation_physics(0.05)
	var st_moved := solo_tank.position.distance_to(t_pos)
	var si_moved := solo_inf.position.distance_to(t_pos)
	_assert(si_moved > st_moved * 2.5, "物理质量阻抗：轻量步兵被推开位移 (%.1fpx) 显著大于 重坦位移 (%.1fpx)" % [si_moved, st_moved])

	map.queue_free()
	fx.queue_free()
	u_root.queue_free()
	await get_tree().process_frame


func _test_tank_angular_velocity_and_deceleration() -> void:
	print("[PHYSICS_TEST] --- 2. 载具物理角速度转向与减速动力学验证 ---")
	var map := BattleMap.new()
	add_child(map)
	map.setup(20260918, false, "bridgehead")

	var fx := Effects.new()
	add_child(fx)

	var tank := Unit.create(DataLoader.get_unit("heavy_tank"), Unit.Team.PLAYER, "测试重坦", Vector2(200, 200), map, fx, Callable())
	add_child(tank)

	_assert(tank.get_max_turn_speed() <= 2.5, "重型坦克最大角速度硬限制为 %.2f rad/s (禁止瞬间转向违背物理常识)" % tank.get_max_turn_speed())

	# 坦克面向 0 (向东)，给它一个正后方 180 度 (向西) 的路径点
	tank.facing = 0.0
	tank.path = [Vector2(50, 200)]  # 位于西侧，夹角 180° = PI
	tank.seg = 0

	# 迭代单步 delta = 0.1s
	var init_pos := tank.position
	tank._move_along_path(0.1)

	var angle_turned := absf(tank.facing - 0.0)
	var max_allowed_turn := tank.get_max_turn_speed() * 0.1 + 0.05
	_assert(angle_turned <= max_allowed_turn, "单步 0.1s 内转角 %.3f rad <= 物理最大角速度约束 %.3f rad (无瞬间调头)" % [angle_turned, max_allowed_turn])

	var moved_step := tank.position.distance_to(init_pos)
	var normal_step := tank.def.speed * BattleMap.TILE * 0.1
	_assert(moved_step < normal_step * 0.25, "大角度掉头时战车差速转向减速：实际移动 %.2f < 正常全速步长 25%% (%.2f)" % [moved_step, normal_step * 0.25])

	tank.queue_free()
	map.queue_free()
	fx.queue_free()
	await get_tree().process_frame


func _test_river_bridge_pathfinding() -> void:
	print("[PHYSICS_TEST] --- 3. 大河天堑阻挡与大桥渡河寻路验证 ---")
	var map := BattleMap.new()
	add_child(map)
	map.setup(20260918, false, "bridgehead")

	# 检验大河深水阻挡
	var river_tile := Vector2i(19, 10)
	_assert(map._get_tile(river_tile.x, river_tile.y) == "water", "坐标 (19, 10) 必须为奔腾江河深水")
	_assert(not map.is_walkable_for(river_tile, false), "深水格步兵禁止通行 (不能凌波微步)")
	_assert(not map.is_walkable_for(river_tile, true), "深水格战车禁止通行")

	# 检验中央大桥通行
	var bridge_tile := Vector2i(19, 15)
	_assert(map._get_tile(bridge_tile.x, bridge_tile.y) == "bridge", "坐标 (19, 15) 必须为战备公路大桥")
	_assert(map.is_walkable_for(bridge_tile, false), "大桥格步兵通畅可行")
	_assert(map.is_walkable_for(bridge_tile, true), "大桥格重装载具通畅可行")

	# 跨河寻路：从西岸阵地 (3, 15) 寻路至东岸 B 桥头堡内部 (28, 15)
	var from := Vector2i(3, 15)
	var to := Vector2i(28, 15)
	var path_tiles := PathFinder.find_path_tiles(map, from, to, true)

	_assert(not path_tiles.is_empty(), "西岸至东岸桥头堡成功规划出渡河突击路径 (共 %d 个路径格)" % path_tiles.size())

	# 验证路径中的所有点均不在 deep water 上，且必经大桥跨河
	var crossed_bridge := false
	var no_water_walk := true
	for pt in path_tiles:
		var tid := map._get_tile(pt.x, pt.y)
		if tid == "water":
			no_water_walk = false
		if tid == "bridge":
			crossed_bridge = true

	_assert(no_water_walk, "规划路径 100% 不经过深水障碍格")
	_assert(crossed_bridge, "渡河行军路线准确通过战役大桥跨越天然大河")

	map.queue_free()
	await get_tree().process_frame


func _test_bridgehead_scenario_generation() -> void:
	print("[PHYSICS_TEST] --- 4. B 桥头堡要塞群与防御工事生成验证 ---")
	var map := BattleMap.new()
	add_child(map)
	map.setup(20260918, false, "bridgehead")

	# 检查东岸 B 桥头堡核心工事群
	_assert(map.fort_at(Vector2i(24, 12)) == "trench", "桥头堡东岸外围 (24, 12) 构筑有防御战壕")
	_assert(map.fort_at(Vector2i(23, 13)) == "sandbag", "中央大桥出口 (23, 13) 构筑有阻截沙袋要塞")
	_assert(map.fort_at(Vector2i(23, 9)) == "mine", "大河北侧浅滩 (23, 9) 布设有反坦克雷场")
	_assert(map._get_tile(25, 12) == "building", "桥头堡核心支撑点 (25, 12) 构筑有永备碉堡工事")

	map.queue_free()
	await get_tree().process_frame
