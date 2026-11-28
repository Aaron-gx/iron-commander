extends Node
## 断箭式空中力量（Phase 3）验收。
##
## 覆盖三层：
##   1. 对空交战规则（ammunition_catalog）：地面轻武器打不着空中单位、防空打得着、
##      直升机火箭弹（穿甲 3）能打车、航空火力互相可打；
##   2. 直升机（可操控空中单位）：旋翼模型保活、直线航路、贴地高度、燃料消耗、
##      对地交战资格、被击毁计数回收；
##   3. 固定翼出击制（air_wing）：购入登记 → 支援菜单呼叫出击 → 弹药耗尽返航 →
##      落地整备 → 恢复待命；无机可派时拒绝。

const Battle = preload("res://scripts/demo/regiment_battle.gd")
const Ammo = preload("res://scripts/demo/ammunition_catalog.gd")
const Weapons = preload("res://scripts/demo/weapon_profiles.gd")

var passed := 0
var failed := 0
var b: Node3D


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok: passed += 1
	else: failed += 1


func _ready() -> void:
	_rule_tests()
	await _battle_tests()
	print("RESULT air_wing: %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _rule_tests() -> void:
	check(Ammo.armor_factor("rifle", "helicopter") == 0.0, "对空规则：步枪打不着直升机")
	check(Ammo.armor_factor("mg", "attack_plane") == 0.0, "对空规则：机枪打不着固定翼")
	check(Ammo.armor_factor("aa", "helicopter") == 1.0, "对空规则：防空炮打得着直升机")
	check(Ammo.armor_factor("aa", "attack_plane") == 1.0, "对空规则：防空炮打得着固定翼")
	check(Ammo.armor_factor("helicopter", "rifle") == 1.0, "直升机对地：打得着步兵")
	check(Ammo.armor_factor("helicopter", "heavy_tank") == 1.0, "直升机对地：火箭弹（穿甲3）打得着重坦")
	check(Ammo.armor_factor("helicopter", "helicopter") == 1.0, "航空火力互相可交战")
	check(int(Weapons.profile("helicopter").capacity) == 24, "直升机武器档案（24 发火箭弹）")


func _battle_tests() -> void:
	GameManager.pending_skirmish = {
		"deck": {"name": "空中验收", "cards": {"rifle": 2, "helicopter": 1, "attack_plane": 1, "aa": 1}},
		"difficulty": "标准",
	}
	b = Battle.new()
	b.use_trained_profiles = false
	b.ai_economy_buys = false
	add_child(b)
	b.set_process(false)
	await get_tree().process_frame
	b.skirmish_report = false

	# 直升机购入与模型
	var heli_id: int = b._deploy_purchased_unit("helicopter", true, b.airfield(true) + Vector3(-150, 0, 150))
	var heli: Dictionary = b.squads[heli_id]
	check(b.helicopter_count == 1, "直升机计数（原生内核门控用）")
	check(heli.model.get_node_or_null("Rotor") != null, "旋翼枢轴未被静态合并（可旋转）")
	# 直线航路 + 贴地巡航 + 燃料消耗
	var target := Vector3(0, 0, 0)
	check(b.route(heli, target) and heli.path.size() == 1, "直升机走直线航路（不寻路）")
	var before: float = heli.node.position.distance_to(target)
	for i in 8:
		b._move_units(0.5)
	var after: float = heli.node.position.distance_to(target)
	check(after < before - 200.0, "直升机向目标推进（%.0f → %.0f 米）" % [before, after])
	check(absf(heli.node.position.y - (b.surface_height(heli.node.position.x, heli.node.position.z) + 140.0)) < 8.0, "贴地巡航（离地约 140）")
	check(float(heli.get("fuel", 100.0)) < 100.0, "飞行消耗燃料")
	# 对地 / 对空交战资格
	var foe_rifle: Dictionary = b.squads[0]  # 遭遇战守备里第一个单位是敌方 rifle
	foe_rifle.node.position = heli.node.position + Vector3(300, 0, 0)
	foe_rifle.node.position.y = b.surface_height(foe_rifle.node.position.x, foe_rifle.node.position.z)
	b._rebuild_unit_bins()
	check(b._can_fire_at(heli, foe_rifle), "直升机可对地交战")
	check(not b._can_fire_at(foe_rifle, heli), "地面步枪不可对空交战")
	# 防空优先对空
	var aa_id: int = b._deploy_purchased_unit("aa", false, heli.node.position + Vector3(500, 0, 0))
	var aa_unit: Dictionary = b.squads[aa_id]
	var near_ground: Dictionary = b.squads[1]  # 另一个敌方 rifle，摆得比直升机近
	near_ground.node.position = aa_unit.node.position + Vector3(150, 0, 0)
	near_ground.node.position.y = b.surface_height(near_ground.node.position.x, near_ground.node.position.z)
	b._rebuild_unit_bins()
	b._combat_step(0.05)
	check(int(aa_unit.target) == heli_id, "防空优先对空（舍近求远打直升机）")
	# 直升机被击毁 → 计数回收
	b._hit_unit(heli, float(heli.hp) + 10.0, 0.0)
	check(b.helicopter_count == 0, "直升机坠毁后计数回收")

	# ---- 固定翼出击制 ----
	check(b.economy.requisition("attack_plane"), "购入攻击机")
	var plane_id := -1
	for i in b.squads.size():
		if b.squads[i].allied and b.squads[i].kind == "attack_plane" and b.squads[i].alive:
			plane_id = i
	check(plane_id >= 0 and b.air_wing.state_of(plane_id) == "GROUND", "攻击机登记为待命")
	check(b.air_wing.ready_count() == 1, "机群有一架待命")
	check(b.execute_support(Vector3(2000, 0, 500), "fighter"), "支援菜单呼叫 → 固定翼出击")
	check(b.air_wing.state_of(plane_id) == "SORTIE", "飞机进入出击状态")
	# 弹药耗尽 → 返航
	b.squads[plane_id].reserve = 0
	b.air_wing.step(1.0)
	check(b.air_wing.state_of(plane_id) == "RTB", "弹药耗尽自动返航")
	b.squads[plane_id].node.position = b.airfield(true) + Vector3(100, 280, 0)
	b.air_wing.step(1.0)
	check(b.air_wing.state_of(plane_id) == "REARM", "回到机场圈转入整备")
	b.air_wing.step(46.0)
	check(b.air_wing.state_of(plane_id) == "GROUND", "整备完成恢复待命")
	check(int(b.squads[plane_id].ammo) == 120 and int(b.squads[plane_id].reserve) == 360, "整备重置弹药")
	# 坠机 → 除名
	b._hit_unit(b.squads[plane_id], float(b.squads[plane_id].hp) + 10.0, 0.0)
	b.air_wing.step(1.0)
	check(b.air_wing.state_of(plane_id) == "" and b.air_wing.ready_count() == 0, "坠机除名（availability 已在购入时消耗）")

	# ---- Phase 5：烟雾遮蔽 ----
	var p1: Vector3 = b.airfield(true) + Vector3(0, 10, 0)
	var p2: Vector3 = p1 + Vector3(600, 0, 0)
	var clear_before: bool = b.line_of_sight(p1, p2)
	b.smoke_screens.append({"pos": Vector2(p1.x + 300, p1.z), "radius": 170.0, "ttl": 45.0, "puff_timer": 99.0})
	b._sight_cache.clear()
	check(not b.line_of_sight(p1, p2), "烟雾切断视线（对称遮蔽）")
	b.smoke_screens.clear()
	b._sight_cache.clear()
	check(b.line_of_sight(p1, p2) == clear_before, "烟雾消散后视线恢复")
	b.smoke_screens.append({"pos": Vector2(p1.x + 300, p1.z), "radius": 170.0, "ttl": 0.5, "puff_timer": 99.0})
	b._step_support(1.0)
	check(b.smoke_screens.is_empty(), "烟雾到期自动消散")
	b.support_points = 1000.0
	check(b.execute_support(p1 + Vector3(300, 0, 0), "smoke"), "支援菜单布设烟雾")
	check(b.smoke_screens.size() == 1, "烟雾体积登记（半径 170 / 45 秒）")
