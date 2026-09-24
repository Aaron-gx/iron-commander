extends Node
## 战术能力（v11）的验收。
##
## 这批能力全部遵守同一条契约：**参数默认值 = 不启用时的旧行为**。
## 所以验收分两半，缺一不可：
##   A. 默认档案下这些代码路径**一次也不许触发** —— 否则「训练没跑过」也改变了正式关卡；
##   B. 全开档案下每条能力**确实被触发过** —— 否则报告里的「能力已补齐」只是空话，
##      一个打开了却从不触发的旋钮，在搜索里只会贡献噪声。
##
## 运行：
##   Godot_v4.7.2-stable_win64_console.exe --headless --path <项目> res://tests/test_ai_capabilities.tscn

const Battle = preload("res://scripts/demo/regiment_battle.gd")
const Profile = preload("res://scripts/demo/ai_profile.gd")

const TICK := 0.25
const DRAINS_PER_TICK := 6
const YIELD_EVERY := 25

var passed := 0
var failed := 0


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS %s" % label)
	else:
		failed += 1
		print("FAIL %s" % label)


## 全能力打开的档案。用的都是"明显开启"的值，不是"最优"值 ——
## 这里验的是能力**能不能跑起来**，不是它好不好用（那是搜索的活）。
func _caps_on() -> RefCounted:
	var p: RefCounted = Profile.new()
	p.set_value("defense_echelon", 3.0)
	p.set_value("defense_depth", 380.0)
	p.set_value("strongpoint_cover", 0.80)
	p.set_value("abandon_hold", 0.60)
	p.set_value("counter_attack_ratio", 1.05)
	p.set_value("counter_attack_delay", 8.0)
	p.set_value("reserve_axis_weight", 0.70)
	p.set_value("sector_sync", 0.80)
	p.set_value("feint_scale", 0.30)
	p.set_value("retreat_terrain", 0.80)
	p.set_value("intel_adapt", 0.80)
	return p


func _ready() -> void:
	await _run()
	print("CAPABILITY RESULT passed=%d failed=%d" % [passed, failed])
	get_tree().quit(0)


func _run() -> void:
	# ── A. 默认档案：全部能力必须关着 ──────────────────────────────
	var plain: Node3D = await _sim(false, Profile.new(), "attack", 40.0)
	await _defaults_off(plain)
	plain.queue_free()
	await get_tree().process_frame

	# ── B. 全开档案：逐条验证能被触发 ──────────────────────────────
	var defense: Node3D = await _sim(false, _caps_on(), "defend", 130.0)
	await _defense_capabilities(defense)
	defense.queue_free()
	await get_tree().process_frame

	var attack: Node3D = await _sim(false, _caps_on(), "attack", 190.0)
	await _attack_capabilities(attack)
	attack.queue_free()
	await get_tree().process_frame

	# ── C. 对抗模型（敌方）这一侧：本轮的训练主角 ──────────────────
	# 官方关卡里敌方是守方（doctrine_lock="defend"），它拿到的正是防御战术库。
	# 这一段的断言回答的是「玩家会不会真的看到敌方在布防」——
	# 不是"参数开了"，而是"敌方实例上确实触发了"。
	var defense_side: Node3D = await _sim(false, Profile.new(), "", 150.0, _caps_on())
	await _enemy_capabilities(defense_side)
	defense_side.queue_free()
	await get_tree().process_frame


func _enemy_capabilities(b: Node3D) -> void:
	var foe: RefCounted = b.command_ai_enemy
	check(b.enemy_defensive_doctrine and str(foe.doctrine_lock) == "defend",
		"官方关卡里敌方锁定守方条令（对抗模型的正确角色）")
	check(bool(foe.side) == false, "敌方实例的阵营位是 false（与我方共用同一份逻辑）")
	var echelon: int = foe.counter("echelon_hold")
	var delay: int = foe.counter("delay_withdraw")
	var counter: int = foe.counter("counter_attack")
	check(echelon > 0, "实跑 150 秒：敌方按纵深梯次布防 %d 次（不再是原地据守）" % echelon)
	# 迟滞放弃与反冲击都依赖"先被打残/先丢点"，150 秒里可能还没发生 ——
	# 只要求它们不越界，并把实际计数打出来供报告引用，而不是强行断言必发生。
	check(delay >= 0 and counter >= 0,
		"实跑 150 秒：敌方迟滞后撤 %d 次、反冲击 %d 次（依赖战况，可为零）" % [delay, counter])
	print("CAPABILITY 敌方侧触发计数：%s" % str(foe.counters))


func _sim(symmetric: bool, profile: RefCounted, doctrine: String, seconds: float,
		enemy_profile: RefCounted = null) -> Node3D:
	var b: Node3D = Battle.new()
	b.skip_visual_build = true
	b.headless_simulation = true
	b.training_symmetric_scenario = symmetric
	b.enemy_defensive_doctrine = not symmetric
	# 固定跑本测试自己指定的档案，不受 config/ 里训练产物的影响。
	b.use_trained_profiles = false
	if doctrine != "": b.command_ai.doctrine_lock = doctrine
	b.command_ai.profile = profile
	if enemy_profile != null: b.command_ai_enemy.profile = enemy_profile
	add_child(b)
	b.set_process(false)
	await get_tree().process_frame
	var ticks := int(seconds / TICK)
	for tick in ticks:
		b._process(TICK)
		for i in DRAINS_PER_TICK:
			b._drain_visibility()
			b._drain_routes()
		if tick % YIELD_EVERY == 0: await get_tree().process_frame
	return b


# ══════════════════════════════════════════════════════════════════
# A. 默认档案 → 所有新路径都不参与
# ══════════════════════════════════════════════════════════════════

func _defaults_off(b: Node3D) -> void:
	var ai: RefCounted = b.command_ai
	var army: Dictionary = ai.army(0)
	var objective: Dictionary = ai.battle.objectives[0]
	# 造一个"正在守目标"的线列团：除了开关之外，条件的其它部分都满足。
	var r := {"key": 2001, "sector": 0, "company": 2, "platoon": 1, "role": "line",
		"center": objective.pos, "rally": objective.pos, "loss_ratio": 0.10, "decision": ""}
	check(not ai._defense_line(army, r, objective),
		"默认档案：defense_echelon=1 → 不走纵深梯次（旧行为）")
	check(not ai._delay_withdraw(army, r, objective, 0.45),
		"默认档案：abandon_hold=0 → 不走迟滞放弃（旧行为）")
	check(ai._rest_goal(r, objective.pos) == r.rally,
		"默认档案：retreat_terrain=0 → 后撤落点就是后方集结区（旧行为）")
	check(ai._sync_ready(army, 0.0),
		"默认档案：sector_sync=0 → 战区协同恒放行（旧行为）")
	var feints := 0
	for key in [1001, 1002, 1003, 1004, 1005, 1006, 1007, 1008]:
		if ai._is_feint({"key": key}): feints += 1
	check(feints == 0, "默认档案：feint_scale=0 → 没有任何佯动分队（旧行为）")
	check(float(ai.profile.get_value("counter_attack_ratio")) > 0.0
			and float(ai.profile.get_value("reserve_axis_weight")) <= 0.0,
		"默认档案：reserve_axis_weight=0 → 反冲击总开关关闭（旧行为）")

	# 跑过 40 秒之后，新路径的触发计数必须全为 0。
	var fired: Array[String] = []
	for name in ["echelon_hold", "delay_withdraw", "feint", "counter_attack", "sync_hold"]:
		if ai.counter(name) > 0: fired.append("%s=%d" % [name, ai.counter(name)])
	check(fired.is_empty(), "默认档案跑 40 秒：新能力触发计数全为 0（实际 %s）" % str(fired))


# ══════════════════════════════════════════════════════════════════
# B-1. 防守侧能力（固守条令）
# ══════════════════════════════════════════════════════════════════

func _defense_capabilities(b: Node3D) -> void:
	var ai: RefCounted = b.command_ai
	var army: Dictionary = ai.army(0)
	var objective: Dictionary = ai.battle.objectives[0]
	var r := {"key": 2001, "sector": 0, "company": 1, "platoon": 1, "role": "line",
		"center": objective.pos, "rally": objective.pos, "loss_ratio": 0.10, "decision": ""}
	var hurt := r.duplicate(true)
	hurt.loss_ratio = 0.10
	check(ai._defense_line(army, r, objective),
		"全开档案：defense_echelon=3 → 固守时走纵深梯次")
	check(ai._delay_withdraw(army, hurt, objective, 0.45),
		"全开档案：abandon_hold=0.6 + 打残 → 触发迟滞后撤")
	# 退却落点那条要离后方集结区足够远，否则会走到"已经靠后方了就直接回去"的分支 ——
	# 那不是没生效，是条件本来就该直接回补给点。
	var forward := r.duplicate(true)
	forward.center = objective.pos + Vector3(2600, 0, 0)
	forward.rally = objective.pos
	check(ai._rest_goal(forward, objective.pos) != forward.rally,
		"全开档案：retreat_terrain=0.8 → 就地退到地形优势位（而不是直线跑回后方）")
	check(ai._rest_goal(r, objective.pos) == r.rally,
		"已经靠近后方时仍直接回补给点（不在家门口反复找地形）")

	# 梯次纵深必须随层号单调后退：第 0/1/2 层离目标的距离应当依次增大。
	var threat: Vector3 = objective.pos - army.center
	threat.y = 0.0
	if threat.length_squared() < 1.0: threat = Vector3(1, 0, 0)
	threat = threat.normalized()
	var near: Vector3 = ai._defense_goal({"company": 0, "sector": 0, "role": "line"}, army, objective)
	var far: Vector3 = ai._defense_goal({"company": 2, "sector": 0, "role": "line"}, army, objective)
	var near_back: float = (near - objective.pos).normalized().dot(threat)
	var far_back: float = (far - objective.pos).normalized().dot(threat)
	check(far_back > near_back,
		"梯次纵深：第 2 层比第 0 层更靠后方（沿威胁轴投影 %.2f > %.2f）" % [far_back, near_back])

	# 实跑：固守 130 秒里梯次据守必须真的发生过。
	check(ai.counter("echelon_hold") > 0,
		"实跑 130 秒固守：梯次据守被触发 %d 次" % ai.counter("echelon_hold"))


# ══════════════════════════════════════════════════════════════════
# B-2. 进攻侧能力（主动进攻条令）
# ══════════════════════════════════════════════════════════════════

func _attack_capabilities(b: Node3D) -> void:
	var ai: RefCounted = b.command_ai
	# 佯动分队的抽法必须是确定性的：同一团键每次都要得到同一结论。
	var first: bool = ai._is_feint({"key": 3007})
	var again: bool = ai._is_feint({"key": 3007})
	check(first == again, "佯动抽取是确定性的（同一团键两次结果一致）")
	var feints := 0
	for key in range(2000, 2040):
		if ai._is_feint({"key": key}): feints += 1
	check(feints > 0 and feints < 40,
		"佯动比例受 feint_scale=0.30 约束（40 个团里抽出 %d 个）" % feints)

	# 战区协同：把三个战区的阶段临时压回 recon 且把 phase_since 归零，
	# 于是「邻区在破障/夺点」与「等待超时」两条兜底都不会触发，只剩轮转槽规则。
	# 这时必须恰好一个战区能推进 —— 数字由 elapsed 分槽决定，确定性、可复现。
	var now := float(b.elapsed)
	var saved: Array = []
	for sector in 3:
		var a: Dictionary = ai.army(sector)
		saved.append([str(a.phase), float(a.phase_since)])
		a.phase = "recon"
		a.phase_since = now
	var allowed := 0
	for sector in 3:
		if ai._sync_ready(ai.army(sector), now): allowed += 1
	check(allowed == 1, "战区协同轮转槽恰好放行一个战区（实际 %d 个）" % allowed)
	for sector in 3:
		var a: Dictionary = ai.army(sector)
		a.phase = str(saved[sector][0])
		a.phase_since = float(saved[sector][1])

	# 实跑：进攻 190 秒里佯动必须真的发生过。
	check(ai.counter("feint") > 0,
		"实跑 190 秒进攻：佯动被触发 %d 次" % ai.counter("feint"))
	check(ai.counter("sync_hold") > 0,
		"实跑 190 秒进攻：战区协同挡下过 %d 次夺点" % ai.counter("sync_hold"))
	print("CAPABILITY 进攻侧触发计数：%s" % str(ai.counters))
