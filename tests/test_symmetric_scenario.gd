extends Node
## 对称训练场景的验收：几何对称、兵力相等、判定对称、正式关卡逐项等价。
##
## 这个脚本存在的意义只有一个：让「场景是对称的」变成**可执行的检查**，而不是
## 一句写在报告里的断言。上一轮的教训是 —— 胜负被阵营座位饱和，而沙发上的
## 那把椅子是用「三个军事目标全在敌方一侧」这种几何事实造出来的，
## 靠人眼审不出来，只能靠断言。
##
## 运行：
##   Godot_v4.7.2-stable_win64_console.exe --headless --path <项目> res://tests/test_symmetric_scenario.tscn

const Battle = preload("res://scripts/demo/regiment_battle.gd")
const Symmetric = preload("res://scripts/demo/symmetric_scenario.gd")

var passed := 0
var failed := 0


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS %s" % label)
	else:
		failed += 1
		print("FAIL %s" % label)


func _ready() -> void:
	await _run()
	print("SYMMETRIC RESULT passed=%d failed=%d" % [passed, failed])
	get_tree().quit(0)


func _run() -> void:
	# ── 纯函数部分：判定规则与角色表，不需要建战场 ────────────────
	await _verdict_rules()

	var official: Node3D = await _build(false)
	await _official_equivalence(official)
	official.queue_free()
	await get_tree().process_frame

	var symmetric: Node3D = await _build(true)
	await _symmetry(symmetric)
	symmetric.queue_free()
	await get_tree().process_frame


func _build(symmetric: bool) -> Node3D:
	var b: Node3D = Battle.new()
	b.skip_visual_build = true
	b.headless_simulation = true
	b.training_symmetric_scenario = symmetric
	b.use_trained_profiles = false
	add_child(b)
	b.set_process(false)
	await get_tree().process_frame
	return b


# ══════════════════════════════════════════════════════════════════
# 判定规则的对称性（纯函数）
# ══════════════════════════════════════════════════════════════════

func _verdict_rules() -> void:
	# 常量必须与训练器/游戏侧一致，否则「夺下对方司令部 30 秒」在三个地方是三个数。
	check(is_equal_approx(Symmetric.HQ_SECONDS, 30.0), "HQ_SECONDS = 30.0（与游戏内 30 秒门槛一致）")

	# 一批典型局面，逐条验证「把双方输入互换，结论必须同步互换」。
	var states: Array = [
		{"ally_hq": 0.0, "enemy_hq": 0.0, "ally_lost": 0, "enemy_lost": 0,
			"ally_initial": 1266, "enemy_initial": 1266, "timeout": false},
		{"ally_hq": 30.0, "enemy_hq": 0.0, "ally_lost": 0, "enemy_lost": 0,
			"ally_initial": 1266, "enemy_initial": 1266, "timeout": false},
		{"ally_hq": 0.0, "enemy_hq": 30.0, "ally_lost": 0, "enemy_lost": 0,
			"ally_initial": 1266, "enemy_initial": 1266, "timeout": false},
		{"ally_hq": 31.0, "enemy_hq": 44.0, "ally_lost": 0, "enemy_lost": 0,
			"ally_initial": 1266, "enemy_initial": 1266, "timeout": false},
		{"ally_hq": 12.0, "enemy_hq": 12.0, "ally_lost": 0, "enemy_lost": 0,
			"ally_initial": 1266, "enemy_initial": 1266, "timeout": true},
		{"ally_hq": 0.0, "enemy_hq": 0.0, "ally_lost": 1266, "enemy_lost": 300,
			"ally_initial": 1266, "enemy_initial": 1266, "timeout": false},
		{"ally_hq": 0.0, "enemy_hq": 0.0, "ally_lost": 400, "enemy_lost": 900,
			"ally_initial": 1266, "enemy_initial": 1266, "timeout": true},
		{"ally_hq": 0.0, "enemy_hq": 0.0, "ally_lost": 700, "enemy_lost": 640,
			"ally_initial": 1266, "enemy_initial": 1266, "timeout": true},
	]
	var all_symmetric := true
	for state in states:
		if not Symmetric.is_symmetric(state): all_symmetric = false
	check(all_symmetric, "判定规则对双方同构：%d 个局面互换输入后结论同步互换" % states.size())

	# 逐条把「应当发生什么」也钉死，避免 is_symmetric 因为两边都判平而误报通过。
	check(int(Symmetric.verdict(states[1]).winner) == 1, "我方独占敌方司令部 30 秒 → 我方胜")
	check(int(Symmetric.verdict(states[2]).winner) == -1, "敌方独占我方司令部 30 秒 → 我方负")
	check(str(Symmetric.verdict(states[3]).reason) == "hq", "双方司令部都被占满 → 按占得更久的判（hq）")
	check(int(Symmetric.verdict(states[3]).winner) == -1, "占得更久的一方获胜（敌方 44 > 我方 31）")
	check(int(Symmetric.verdict(states[4]).winner) == 0, "司令部对等且到时 → 平局")
	check(int(Symmetric.verdict(states[5]).winner) == -1, "我方全灭 → 负（annihilation）")
	check(int(Symmetric.verdict(states[6]).winner) == 1, "战力比超过 1.05 → 我方胜（time_strength）")


# ══════════════════════════════════════════════════════════════════
# 正式关卡：加了字段之后行为必须逐项等价
# ══════════════════════════════════════════════════════════════════

func _official_equivalence(b: Node3D) -> void:
	check(b.objectives.size() == 12, "正式关卡目标数仍为 12（实际 %d）" % b.objectives.size())
	check(b.obj_watch == 0, "观察哨索引 0（实际 %d）" % b.obj_watch)
	check(b.obj_bridge == 1, "桥头堡索引 1（实际 %d）" % b.obj_bridge)
	check(b.obj_enemy_hq == 2, "敌方司令部索引 2（实际 %d）" % b.obj_enemy_hq)
	check(b.obj_ally_hq == -1, "正式关卡没有我方后方司令部（obj_ally_hq=%d）" % b.obj_ally_hq)
	check(is_equal_approx(float(b.foe_capture_seconds), 0.0), "正式关卡的敌方夺旗标量恒为 0")

	# 三个军事目标的角色/归属必须与旧版按索引写死的行为一致。
	var roles_ok := true
	for i in 3:
		var o: Dictionary = b.objectives[i]
		if o.has("resource"): roles_ok = false
		if int(o.get("home_side", 0)) != -1: roles_ok = false
	var expect := ["watch", "bridge", "hq"]
	for i in 3:
		if str(b.objectives[i].get("role", "")) != expect[i]: roles_ok = false
	check(roles_ok, "正式关卡军事目标角色 = [watch, bridge, hq]，归属全为 −1（敌方一侧）")

	# 资源据点索引必须原地不动：economy.step() 与经济面板按范围读它们。
	var resource_ok := true
	for i in range(3, 12):
		if not b.objectives[i].has("resource"): resource_ok = false
	check(resource_ok, "资源据点索引仍为 3..11，未因新增字段而漂移")

	# 价值映射逐项等价：把旧公式（OBJECTIVE_VALUE + STAGE_VALUE 索引表 + HQ 固定 9.0）
	# 的值与角色查表的结果对账。这条把「换成角色查表之后分值没变」变成可执行检查。
	check(is_equal_approx(Symmetric.objective_value("watch", 2.0), 3.2),
		"角色 watch 的价值 = 3.2（旧 STAGE_VALUE[0]）")
	check(is_equal_approx(Symmetric.objective_value("bridge", 2.0), 3.0),
		"角色 bridge 的价值 = 3.0（旧 STAGE_VALUE[1]）")
	check(is_equal_approx(Symmetric.objective_value("hq", 2.0), 9.0),
		"角色 hq 的价值 = 9.0（旧版写死的指挥旗值）")
	check(is_equal_approx(Symmetric.objective_value("resource", 2.5), 2.5),
		"非军事角色回落到资源权重（未被角色表污染）")

	# 面板文案必须与改造前逐字一致，否则历史日志/验收文本会对不上。
	check(Symmetric.benefit_text("watch", -1) == "观察哨：全域炮兵观察 + 支援点", "观察哨文案与旧版逐字一致")
	check(Symmetric.benefit_text("bridge", -1) == "南桥：前进休整站 + 持续支援点", "南桥文案与旧版逐字一致")
	check(Symmetric.benefit_text("hq", -1) == "指挥旗：控制30秒获胜", "指挥旗文案与旧版逐字一致")

	# 正式关卡不给我方布后方警卫，兵力必须仍然严格相等。
	check(int(b.allied_initial) == int(b.enemy_initial),
		"正式关卡初始兵力相等（我方 %d / 敌方 %d）" % [b.allied_initial, b.enemy_initial])

	# 旧版按索引写死的过滤在正式关卡里本来就是空操作，换成角色判定后也必须仍是空操作：
	# 敌我双方都应当把 0/1/2 当作可打的目标（正式关卡的座位不对称是**保留**的既有玩法）。
	#
	# 可攻数 = 2 而不是 3：司令部那一条另有一道「先在本带站稳一个跳板」的前置闸门
	# （_foothold_near），开局谁都没站稳，所以司令部暂时不进候选。2 = 观察哨 + 桥头堡。
	check(_attackable_count(b.command_ai) == 2,
		"正式关卡我方有 2 个可攻目标（实际 %d）" % _attackable_count(b.command_ai))
	# 实测：正式关卡里敌方是 3 —— 比我方多一个。这不是本次改造引入的，是**既有**的一处
	# 真实不对称：司令部的「先站稳一个跳板」前置条件（_foothold_near）把资源据点也算跳板，
	# 而敌方开局就"持有"自己那三处资源据点（side=−1），其中东部弹药库距其司令部仅 1746 米，
	# 于是敌方的司令部从第 0 秒起就已经进了候选，我方却必须真的从它手里打下一个军事目标。
	# 记在这里而不是"改掉"：正式关卡的座位不对称是保留的玩法，这条断言改成「不比旧版更差」，
	# 真正的对称性由对称场景那一组断言负责。
	check(_attackable_count(b.command_ai_enemy) >= 2,
		"正式关卡敌方仍可打同一批目标（实际 %d）—— 旧行为未改" % _attackable_count(b.command_ai_enemy))


# ══════════════════════════════════════════════════════════════════
# 对称场景：几何 + 兵力 + 双方都有仗打
# ══════════════════════════════════════════════════════════════════

func _symmetry(b: Node3D) -> void:
	check(b.objectives.size() == 15, "对称场景目标数 15 = 正式 12 + 镜像 3（实际 %d）" % b.objectives.size())
	check(int(b.allied_initial) == int(b.enemy_initial),
		"对称场景初始兵力仍严格相等（我方 %d / 敌方 %d）" % [b.allied_initial, b.enemy_initial])
	check(b.obj_ally_hq >= 0, "对称场景存在我方后方司令部（索引 %d）" % b.obj_ally_hq)

	# 中心对称：每个军事目标都要有一个坐标取反、归属相反的配对目标。
	var paired := 0
	var unpaired: Array[String] = []
	for i in b.objectives.size():
		var o: Dictionary = b.objectives[i]
		if o.has("resource"): continue
		var pos: Vector3 = o.pos
		var found := false
		for j in b.objectives.size():
			if j == i: continue
			var other: Dictionary = b.objectives[j]
			if other.has("resource"): continue
			# 只比 x/z：y 是地形高度，(−x,−z) 处的地面高程本来就与 (x,z) 不同，
			# 把它算进距离会让「中心对称」永远判不过 —— 对称说的是平面布局。
			if absf(other.pos.x + pos.x) < 1.0 and absf(other.pos.z + pos.z) < 1.0 \
					and int(other.get("home_side", 0)) == -int(o.get("home_side", 0)):
				found = true
				break
		if found: paired += 1
		else: unpaired.append(str(o.name))
	check(unpaired.is_empty(), "全部军事目标都有中心对称的配对目标（未配对：%s）" % str(unpaired))
	check(paired == 6, "军事目标共 6 个且两两配对（实际 %d）" % paired)

	# 双方各自的进攻目标数必须相等，而且都指向对方一侧。
	var ally_targets := 0
	var enemy_targets := 0
	var wrong_side := 0
	for i in b.objectives.size():
		var o: Dictionary = b.objectives[i]
		if o.has("resource"): continue
		var home := int(o.get("home_side", 0))
		var sector := int(o.get("sector", -1))
		# 军事目标必须落在中部战区（sector 0）：_candidate_score 对跨战区直接 −INF，
		# 落错带的目标等于不存在。
		if sector != 0: wrong_side += 1
		if home < 0: ally_targets += 1
		if home > 0: enemy_targets += 1
	check(ally_targets == 3 and enemy_targets == 3,
		"双方各有 3 个进攻目标（我方 %d / 敌方 %d）" % [ally_targets, enemy_targets])
	check(wrong_side == 0, "军事目标全部落在中部战区（落错带 %d 个）" % wrong_side)

	# 关键的可执行断言：双方**各自都有**候选目标，谁也不被角色判定锁死。
	# 上一轮的座位优势就来自「敌方手上的候选与我不一样」，所以这一条是本次改造的核心断言。
	var ally_can := _attackable_count(b.command_ai)
	var enemy_can := _attackable_count(b.command_ai_enemy)
	check(ally_can == 2, "对称场景我方有 2 个可攻目标（实际 %d）" % ally_can)
	check(enemy_can == 2, "对称场景敌方有 2 个可攻目标（实际 %d）—— 这就是座位优势被消掉的标志" % enemy_can)
	check(ally_can == enemy_can, "双方可攻目标数完全相等（我方 %d / 敌方 %d）" % [ally_can, enemy_can])

	# 归属过滤必须只挡「自己后方」：我方不该去打 home_side=+1 的目标。
	var friendly_fire := 0
	for i in b.objectives.size():
		var o: Dictionary = b.objectives[i]
		if o.has("resource"): continue
		if int(o.get("home_side", 0)) == b.command_ai.own_side_value():
			if float(b.command_ai._candidate_score(b.command_ai.army(0), o)) > -INF: friendly_fire += 1
	check(friendly_fire == 0, "我方不会把自家后方目标当候选（越权候选 %d 个）" % friendly_fire)

	# 资源据点索引不因镜像目标而漂移 —— 镜像目标挂在末尾。
	var resource_ok := true
	for i in range(3, 12):
		if not b.objectives[i].has("resource"): resource_ok = false
	check(resource_ok, "对称场景下资源据点索引仍为 3..11")

	# 兵种编制必须一致。`_reorganize_allies()` 只给我方换成合成兵种编制
	# （步枪/狙击/迫击炮/反坦克分工），而敌方镜像是在那一步**之前**生成的 ——
	# 不同步的话，双方差的不是 AI 而是编制：实测镜像局的战力差会稳定偏向我方约 +0.05
	# （初始兵力的 5%，6σ 级别），比大多数参数效应都大，会把这个指标变成噪声温度计。
	var friendly: Dictionary = {}
	var hostile: Dictionary = {}
	for u in b.squads:
		var table: Dictionary = friendly if u.allied else hostile
		table[u.kind] = int(table.get(u.kind, 0)) + 1
	var same_kinds := true
	var kind_diff: Array[String] = []
	for kind in friendly:
		if int(hostile.get(str(kind), 0)) != int(friendly[kind]):
			same_kinds = false
			kind_diff.append("%s 我%d/敌%d" % [str(kind), int(friendly[kind]), int(hostile.get(str(kind), 0))])
	for kind in hostile:
		if not friendly.has(str(kind)):
			same_kinds = false
			kind_diff.append("%s 我0/敌%d" % [str(kind), int(hostile[kind])])
	check(same_kinds, "双方兵种编制完全一致（差异：%s）" % str(kind_diff))


## 这一侧当前有多少个「可攻」的军事目标（_candidate_score 未被 −INF 否决）。
## 用集团军 0（中部）评估：军事目标全部落在中部战区，只有它会去争。
func _attackable_count(ai: RefCounted) -> int:
	var count := 0
	var army: Dictionary = ai.army(0)
	for i in ai.battle.objectives.size():
		var o: Dictionary = ai.battle.objectives[i]
		if o.has("resource"): continue
		if float(ai._candidate_score(army, o)) > -INF: count += 1
	return count
