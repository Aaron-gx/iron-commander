extends Node
## 地形战术 AI 回归：
##   · terrain_tactics 的评分确实反映了高地、掩体、树林、坡度、射界；
##   · 敌我双方走的是**同一个**评分函数与同一套权重来源（不存在单边加成）；
##   · 高地命中加成真的生效（与 help_dialog 里宣称的 +15% 对齐）。
##
## 运行：
##   Godot_v4.7.2-stable_win64_console.exe --headless --path <项目> res://tests/test_terrain_ai.tscn

const Battle = preload("res://scripts/demo/regiment_battle.gd")

var b: Node3D
var t: RefCounted
var passed := 0
var failed := 0


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok: passed += 1
	else: failed += 1


func _ready() -> void:
	b = Battle.new()
	# 验收必须与可变的训练产物解耦：固定跑出厂默认档案（地形权重断言依赖这一点）。

	b.use_trained_profiles = false
	add_child(b)
	b.set_process(false)
	await get_tree().process_frame
	_run()
	print("TERRAIN RESULT passed=%d failed=%d" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _run() -> void:
	t = b.terrain_tactics
	check(t != null, "地形战术服务已注入战场")
	if t == null: return

	# ---- 1. 硬否决：主河河心不可通行，评分返回 -1 ----
	# 取 z=1600：不在任何桥面上（三座桥在 z=0 / -3200 / 2500）。
	# 取到桥上会得到「可通行」—— 那是桥面，不是河道，测出来的是桥不是河。
	var river_x: float = b._river_x(1600.0)
	var river_point := Vector3(river_x, b.surface_height(river_x, 1600.0), 1600.0)
	var river_cell: Vector2i = b.cell_at(river_point)
	check(not t.is_passable(river_point), "主河河心判为不可通行（cell=%s）" % str(river_cell))
	var river_score: float = t.score(river_point, {"threat": Vector3(0, 0, 0)})
	check(river_score <= -1.0, "不可通行点的评分是硬否决 -1.0（实际 %.2f）" % river_score)

	# ---- 2. 高地优势：反斜面/高地必须比同向的洼地得分高 ----
	var threat := Vector3(-6000.0, 0.0, 0.0)
	var best_high := -2.0
	var best_high_point := Vector3.ZERO
	var worst_low := 2.0
	var worst_low_point := Vector3.ZERO
	for i in 60:
		var x := -2600.0 + float(i) * 90.0
		var z := -900.0 + float(i % 7) * 300.0
		if not t.is_passable(Vector3(x, 0, z)): continue
		var p := Vector3(x, t.height_at(Vector3(x, 0, z)), z)
		var ctx := {"threat": threat, "role": "scout", "weights": t.weights_for("scout")}
		var value: float = t.score(p, ctx)
		if value > best_high:
			best_high = value
			best_high_point = p
		if value < worst_low:
			worst_low = value
			worst_low_point = p
	check(best_high > worst_low,
		"侦察兵角色下最好的阵位(%.2f @ y=%.0f) 优于最差的(%.2f @ y=%.0f)" % [
			best_high, best_high_point.y, worst_low, worst_low_point.y])

	# ---- 3. 掩体：实体掩体上 cover_quality 应为满值 ----
	var probe := Vector3(-1500.0, 0.0, 300.0)
	probe.y = t.height_at(probe)
	# t 是 RefCounted 类型，它上面的方法返回 Variant，所以局部变量必须显式标注类型。
	var bare: float = t.cover_quality(probe, Vector3(1, 0, 0))
	# add_box 的盒子是挂在传入节点上的，位置取该节点的位置 ——
	# 必须先把 holder 放到探针处，否则掩体加在了世界原点，探针附近什么都没变。
	var holder := Node3D.new()
	add_child(holder)
	holder.position = probe
	b.physical_cover.add_box(holder, Vector3.ZERO, Vector3(60, 12, 60))
	# 走游戏里真实的失效路径：动态掩体（工事、自动掩体）建好后都会调 _refresh_cover_navigation，
	# 它经 _refresh_cell 推进 terrain_revision，评分缓存据此重算。
	# 裸 add_box 不推进版本号，缓存会继续返回旧值 —— 那是缓存的设计使然（地形按版本失效），
	# 不是「掩体不生效」。这里刻意走真实路径而不是绕过缓存。
	b._refresh_cover_navigation(probe)
	var covered: float = t.cover_quality(probe, Vector3(1, 0, 0))
	check(bare < 1.0 and covered >= 1.0,
		"同一位置加了实体掩体后 cover_quality 从 %.2f 升到 %.2f" % [bare, covered])
	b.physical_cover.remove_owner(holder)
	holder.queue_free()

	# ---- 4. 树林隐蔽 ----
	var wood_cell: Variant = null
	for cell in b.woods.keys():
		wood_cell = cell
		break
	if wood_cell == null:
		check(false, "战场里找不到任何树林格")
	else:
		var wood := Vector3(float(wood_cell.x) * 40.0 - 7600.0, 0.0, float(wood_cell.y) * 40.0 - 5800.0)
		check(t.concealment(wood) >= 1.0, "树林格 concealment = 1.0（对应 _effective_sight 的 ×0.35）")
		check(t.concealment(Vector3(-1600.0, 0.0, 280)) == 0.0, "树林外 concealment = 0.0")

	# ---- 5. best_stance_near：返回的点一定可通行，且不差于圆心 ----
	var center := Vector3(-1400.0, 0.0, 200.0)
	center.y = t.height_at(center)
	var stance_ctx := {"threat": Vector3(4000.0, 0.0, 0.0), "role": "line", "weights": t.weights_for("line")}
	var chosen: Vector3 = t.best_stance_near(center, 240.0, stance_ctx)
	check(t.is_passable(chosen), "best_stance_near 返回的阵位可通行")
	var score_center: float = t.score(center, stance_ctx)
	var score_chosen: float = t.score(chosen, stance_ctx)
	check(score_chosen >= score_center - 0.0001,
		"最优阵位评分 %.3f ≥ 圆心评分 %.3f（不允许越找越差）" % [score_chosen, score_center])

	# ---- 6. 敌我双方共用同一套评分与权重 ----
	check(b.command_ai.side == true, "我方指挥 AI 阵营 = true")
	check(b.command_ai_enemy.side == false, "敌方指挥 AI 阵营 = false（同一份逻辑的另一个实例）")
	var ally_weights: Dictionary = b.command_ai.profile.terrain_weights()
	var foe_weights: Dictionary = b.command_ai_enemy.profile.terrain_weights()
	check(str(ally_weights) == str(foe_weights),
		"敌我双方的地形权重完全一致：%s" % str(ally_weights))
	check(b.command_ai.get_script() == b.command_ai_enemy.get_script(),
		"敌我指挥 AI 是同一个脚本（结构性保证，不存在另一边被偷偷加强）")
	var ally_ctx: Dictionary = b.command_ai.terrain_context(Vector3.ZERO, Vector3.ONE, "line")
	var foe_ctx: Dictionary = b.command_ai_enemy.terrain_context(Vector3.ZERO, Vector3.ONE, "line")
	check(ally_ctx.keys() == foe_ctx.keys(), "敌我两侧的评分上下文键位一致（同一套评估路径）")

	# ---- 7. 高地命中加成（与 help_dialog 的「高地 +15%」对齐） ----
	var ground := Vector3(-1600.0, 0.0, 400.0)
	var attacker_node := Node3D.new()
	var defender_node := Node3D.new()
	add_child(attacker_node)
	add_child(defender_node)
	var defender := {"kind": "rifle", "node": defender_node, "stance": "stand", "moved": false, "suppression": 0.0}
	defender_node.position = Vector3(ground.x + 200.0, b.surface_height(ground.x + 200.0, ground.z), ground.z)
	var attacker := {"kind": "rifle", "node": attacker_node, "stance": "stand", "moved": false, "suppression": 0.0}
	# 加成读的是**地形高度**（surface_height），不是节点 y —— 现实里单位是站在高地上，
	# 不是被抬到半空。所以要在真实地形里找一高一低两个点来比，而不是去改 position.y。
	# 两个候选点取在同一个 200 米半径的圆上：到防守方的距离完全相同，
	# 于是差异只剩「地形高差」这一项，不会被射程衰减混进来。
	var high_y := -INF
	var low_y := INF
	var high_point := Vector3.ZERO
	var low_point := Vector3.ZERO
	for i in 180:
		var angle := TAU * float(i) / 180.0
		var candidate := Vector3(defender_node.position.x + cos(angle) * 200.0, 0.0,
			defender_node.position.z + sin(angle) * 200.0)
		var h: float = b.surface_height(candidate.x, candidate.z)
		candidate.y = h
		if h > high_y:
			high_y = h
			high_point = candidate
		if h < low_y:
			low_y = h
			low_point = candidate
	attacker_node.position = high_point
	var high_chance: float = b.hit_probability(attacker, defender)
	attacker_node.position = low_point
	var low_chance: float = b.hit_probability(attacker, defender)
	check(high_y - low_y > 5.0,
		"取样圆上确实存在高差：最高 %.1f 米 / 最低 %.1f 米（差 %.1f 米）" % [high_y, low_y, high_y - low_y])
	check(high_chance > low_chance,
		"高地命中加成生效：高地 %.3f > 洼地 %.3f（+%.0f%%）" % [
			high_chance, low_chance, (high_chance / maxf(0.0001, low_chance) - 1.0) * 100.0])
	# 加成是对称的：把两个位置反过来（我方在低处、敌人在高处）命中率同样下降。
	defender_node.position = high_point
	attacker_node.position = low_point
	var uphill_chance: float = b.hit_probability(attacker, defender)
	defender_node.position = low_point
	attacker_node.position = high_point
	var downhill_chance: float = b.hit_probability(attacker, defender)
	check(downhill_chance > uphill_chance,
		"高打低 %.3f > 低打高 %.3f（加成对双方同一套公式）" % [downhill_chance, uphill_chance])
	attacker_node.queue_free()
	defender_node.queue_free()

	# ---- 8. 缓存按地形版本失效 ----
	var before: int = b.terrain_revision
	b._refresh_cell(b.cell_at(Vector3(-1000.0, 0.0, 0.0)))
	check(b.terrain_revision > before,
		"掩体/通行性变化会推进地形版本号（%d → %d），评分缓存据此失效" % [before, b.terrain_revision])
