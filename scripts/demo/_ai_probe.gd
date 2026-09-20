extends Node

const Battle = preload("res://scripts/demo/regiment_battle.gd")

var battle: Node3D


func _ready() -> void:
	battle = Battle.new()
	add_child(battle)
	battle.command_ai.stats.verbose = true
	for i in 360:
		await get_tree().process_frame
	var ai = battle.command_ai
	print("PROBE | armies=%d divisions=%d regiments=%d" % [ai.armies.size(), ai.divisions.size(), ai.regiments.size()])
	var roles := {}
	for key in ai.regiments:
		var r: Dictionary = ai.regiments[key]
		roles[r.role] = int(roles.get(r.role, 0)) + 1
	print("PROBE | roles=", roles)
	var sample: Dictionary = ai.regiments[ai.regiments.keys()[0]]
	print("PROBE | 样例 ", sample.name, " 角色=", sample.role, " 成员=", sample.members.size(),
		" 战力=", int(sample.strength), " 完整=", int(sample.full_hp), " 压制=", "%.2f" % sample.suppression,
		" 集结=", str(sample.rally).substr(0, 30))
	for sector in 3:
		var a: Dictionary = ai.army(sector)
		print("PROBE | %s 我方战力=%d 敌方威胁=%d 比=%.2f 条令=%s" % [a.name, int(a.strength), int(a.threat), a.ratio, a.doctrine])
	print("PROBE | command_ai 最大耗时=%.3f ms 总耗时=%s" % [float(battle.frame_costs.get("command_ai", 0.0)), str(battle.frame_costs)])
	print("PROBE | 自测 %.3f ms 平均 / %.3f ms 峰值 / %d 步" % [ai.stats.ms_avg, ai.stats.ms_max, ai.stats.steps])
	var logistics := 0
	var members := 0
	for key in ai.regiments:
		var r: Dictionary = ai.regiments[key]
		members += r.members.size()
		if r.has_logistics: logistics += 1
	print("PROBE | 含后勤的团=%d 成员合计=%d" % [logistics, members])
	get_tree().quit()
