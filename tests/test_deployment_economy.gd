extends Node
## 断箭式部署点经济（Phase 1）验收。
##
## 覆盖两层：
##   1. 模块单测（deployment_economy.gd）：收入曲线（衰减/地板/退款）、支出、
##      占领奖励、占区加成、step 累积；
##   2. 战斗接线（regiment_battle）：两侧模块就位、购兵记账（deployment_cost /
##      deployed_value / allied_initial）、击毁退款、支援能力按新汇率扣点、
##      敌方 AI 镜像购兵。
##
## 与训练产物解耦：use_trained_profiles = false —— 出厂默认 = 敌我同规 1200/8.0/1.5，
## 断言数值才有确定答案。

const Battle = preload("res://scripts/demo/regiment_battle.gd")
const Deployment = preload("res://scripts/demo/deployment_economy.gd")

var passed := 0
var failed := 0
var b: Node3D


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok: passed += 1
	else: failed += 1


func _ready() -> void:
	_module_tests()
	b = Battle.new()
	b.use_trained_profiles = false
	add_child(b)
	b.set_process(false)
	await get_tree().process_frame
	_battle_tests()
	print("RESULT deployment_economy: %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _module_tests() -> void:
	var e := Deployment.new()
	check(absf(e.income_rate() - 8.0) < 0.001, "初始收入 = 基础速率 8.0/秒")
	e.commit_deployed(4000.0)
	check(absf(e.income_rate() - 4.0) < 0.001, "部署一半卡组价值 → 收入减半（断箭式衰减）")
	e.commit_deployed(6000.0)
	check(absf(e.income_rate() - 8.0 * 0.2) < 0.001, "超部署 → 收入贴地板 20%")
	e.refund_deployed(6000.0)
	check(absf(e.income_rate() - 4.0) < 0.001, "击毁退款 → 收入恢复")
	e.set_sectors_held(3)
	check(absf(e.income_rate() - (8.0 + 3.0 * 1.5) * 0.5) < 0.001, "占区加成：每区 +1.5/秒")
	e = Deployment.new()
	e.points = 50.0
	check(not e.spend(90.0) and absf(e.points - 50.0) < 0.001, "余额不足拒绝支出且不扣点")
	check(e.spend(50.0) and absf(e.points) < 0.001, "恰好花光允许支出")
	var before := e.points
	e.on_capture()
	check(absf(e.points - (before + 35.0)) < 0.001, "占领据点 +35 部署点")
	e = Deployment.new()
	e.set_sectors_held(2)
	e.step(10.0)
	check(absf(e.points - (1200.0 + (8.0 + 3.0) * 10.0)) < 0.01, "step 按 收入率×dt 累积")


func _battle_tests() -> void:
	check(b.deployment != null and b.enemy_deployment != null, "战斗构建后两侧经济模块就位")
	check(absf(b.support_points - 1200.0) < 0.001, "兼容视图 support_points 读模块余额 1200")
	check(absf(b.enemy_deployment.points - 1200.0) < 0.001, "敌方镜像出厂同规（1200）")
	# 购兵记账（直接走统一入口，绕开「需占军事基地」的场景前置）。
	var squads_before: int = b.squads.size()
	var deployed_before: float = b.deployment.deployed_value
	b.deployment.spend(90.0)
	var id: int = b._deploy_purchased_unit("apc", true, Vector3(-4400, 0, -2470))
	check(b.squads.size() == squads_before + 1 and b.squads[id].allied, "购兵生成我方单位")
	check(absf(b.deployment.deployed_value - deployed_before - 90.0) < 0.001, "购兵计入已部署价值")
	check(absf(float(b.squads[id].get("deployment_cost", 0.0)) - 90.0) < 0.001, "单位携带部署成本标记")
	# 击毁退款
	var hp := float(b.squads[id].hp)
	b._hit_unit(b.squads[id], hp + 10.0, 0.0)
	check(not b.squads[id].alive, "致命伤害击毁单位")
	check(absf(b.deployment.deployed_value - deployed_before) < 0.001, "击毁后部署价值退回")
	# 支援能力汇率：uav 旧表 15 点 × 10 = 150 部署点
	b.support_points = 1000.0
	var ok: bool = b.execute_support(Vector3(200, 0, 200), "uav")
	var uav_cost: float = b.support_cost("uav")
	check(absf(uav_cost - 150.0) < 0.001, "support_cost 按旧表 ×10 折算")
	check(ok and absf(b.support_points - (1000.0 - uav_cost)) < 0.001, "支援能力从部署点扣款")
	# 敌方 AI 镜像购兵
	var foes_before := 0
	for u in b.squads:
		if not u.allied: foes_before += 1
	b.enemy_deployment.points = 10000.0
	b._ai_requisition_step(1.0)
	var foes_after := 0
	for u in b.squads:
		if not u.allied: foes_after += 1
	check(foes_after == foes_before + 1, "敌方镜像经济按档案参数购兵进场")
	check(b.enemy_deployment.points < 10000.0, "敌方购兵扣减镜像点数")
