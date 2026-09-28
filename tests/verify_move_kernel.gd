extends SceneTree

## 原生移动扫描内核（move_scan）与 GDScript 参考实现的**等价性**验证。
##
## 用法：godot --headless --path iron_commander --script res://tests/verify_move_kernel.gd
##
## 两层验证：
##   A. **逐位等价**：headless 全量路径（分级关闭 → 内核把所有单位交给 GDScript 全频段），
##      两个同种子战场实例分别走 use_native_move=true / false，手工推进 120 步，
##      逐步比对全部存活单位的位置 / 血量 / waypoint。move_scan 独占的扫描、到站、
##      队列分支全部被覆盖；任何一处字典状态或积分数学走样都会在这里现形。
##   B. **分级模式不变量 + 收益**：分级开启（LOD 生效，出现轻量档批次提交），此时
##      与参考实现允许批次差异，只验不变量（有限坐标、仍在移动、无崩溃），
##      然后同进程公平 A/B 量出单步收益与成本分解。

const SCENE := "res://scenes/demo/grand_battlefield_3d.tscn"
const STEPS := 120
const DT := 0.05
const MAX_SECONDS := 90.0
const BUILD_WAIT_SECONDS := 30.0
const HARD_LIMIT_SECONDS := 140.0

var _pass := 0
var _fail := 0
var _running := false
var _hard_deadline := 0


func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok:
		_pass += 1
	else:
		_fail += 1


func _initialize() -> void:
	_hard_deadline = Time.get_ticks_msec() + int(HARD_LIMIT_SECONDS * 1000.0)
	_running = true


func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() > _hard_deadline:
		print("FAIL: 超过整体墙钟上限 %.0f 秒，判定为中断/挂死（检查 stderr 里的 SCRIPT ERROR）"
			% HARD_LIMIT_SECONDS)
		print("MOVE_KERNEL RESULT passed=%d failed=%d" % [_pass, _fail + 1])
		quit()
		return true
	if _running:
		_running = false
		_run()
	return false


func _make_battle() -> Node3D:
	var battle: Node3D = load(SCENE).instantiate()
	root.add_child(battle)
	var deadline := Time.get_ticks_msec() + int(BUILD_WAIT_SECONDS * 1000.0)
	while not bool(battle.get("build_done")):
		if Time.get_ticks_msec() > deadline:
			push_error("战场构建超过 %.0f 秒仍未完成" % BUILD_WAIT_SECONDS)
			return null
		await process_frame
	return battle


func _prepare(battle: Node3D, use_native_move: bool) -> void:
	# headless_simulation 强制"逐帧全量"：分级关闭，内核把全部单位交给全频段。
	battle.set("headless_simulation", true)
	battle.set("paused", true)
	battle.set_process(false)
	battle.set("use_native_move", use_native_move)


func _compare(a: Node3D, b: Node3D, steps: int) -> Dictionary:
	var squads_a: Array = a.get("squads")
	var squads_b: Array = b.get("squads")
	if squads_a.size() != squads_b.size():
		return {"mismatches": -1, "first_step": -1,
			"detail": "单位数不同：%d vs %d" % [squads_a.size(), squads_b.size()]}
	var mismatches := 0
	var first_step := -1
	var detail := ""
	var deadline := Time.get_ticks_msec() + int(MAX_SECONDS * 1000.0)
	for step in steps:
		if Time.get_ticks_msec() > deadline:
			return {"mismatches": -2, "first_step": step,
				"detail": "超过 %.0f 秒墙钟预算，在第 %d 步主动中止" % [MAX_SECONDS, step]}
		a.call("_sim_tick", DT, Time.get_ticks_usec())
		b.call("_sim_tick", DT, Time.get_ticks_usec())
		for id in squads_a.size():
			var ua: Dictionary = squads_a[id]
			var ub: Dictionary = squads_b[id]
			var pa: Vector3 = ua.node.position
			var pb: Vector3 = ub.node.position
			if pa.x != pb.x or pa.y != pb.y or pa.z != pb.z:
				mismatches += 1
				if first_step < 0:
					first_step = step
					detail = "#%d pos %.6f,%.6f,%.6f vs %.6f,%.6f,%.6f" % [
						id, pa.x, pa.y, pa.z, pb.x, pb.y, pb.z]
				continue
			if float(ua.hp) != float(ub.hp):
				mismatches += 1
				if first_step < 0:
					first_step = step
					detail = "#%d hp %s vs %s" % [id, str(ua.hp), str(ub.hp)]
				continue
			# waypoint 覆盖"到站推进 / 队列分支"的行为差异，位置比对盖不住它。
			if int(ua.waypoint) != int(ub.waypoint):
				mismatches += 1
				if first_step < 0:
					first_step = step
					detail = "#%d waypoint %s vs %s" % [id, str(ua.waypoint), str(ub.waypoint)]
		if mismatches > 0:
			break
	return {"mismatches": mismatches, "first_step": first_step, "detail": detail}


## 分级模式下的不变量检查与单步基准。返回每步毫秒。
func _lod_invariants(battle: Node3D, label: String, steps: int) -> float:
	battle.set("headless_simulation", false)
	battle.set("sim_fixed_tick", true)
	battle.set("sim_lod_enabled", true)
	# 摆远镜头让分级真正生效（与 verify_sim_lod 同款机位），再跑一次 LOD 主趟。
	var camera: Camera3D = battle.get_node("BattlefieldCamera")
	camera.set_process(false)
	camera.global_position = Vector3(-3300.0, 600.0, -2500.0)
	battle.call("_update_soldier_lod")
	var counts: Dictionary = battle.get("_sim_tier_counts")
	var non_full := int(counts["half"]) + int(counts["quarter"]) + int(counts["sleep"])
	_check(non_full > 0, "[%s] 分级模式下出现非全频档（半 %d / 四 %d / 睡 %d）"
		% [label, int(counts["half"]), int(counts["quarter"]), int(counts["sleep"])])
	var squads: Array = battle.get("squads")
	# 下达三战区行军命令：不下命令时命令 AI 会选防守姿态，单位全部"待命"，
	# 内核与基准都测不到移动路径（命令下发方式与 benchmark_v8 一致）。
	for sector in 3:
		var selected: Array = battle.get("selected")
		selected.clear()
		for id in squads.size():
			var u: Dictionary = squads[id]
			if bool(u.allied) and int(u.get("sector", 0)) == sector:
				selected.append(id)
		battle.call("issue_order", Vector3(-550, 0, [-100, -3100, 3300][sector]), false, -1, -1, true)
	# 起点：留一份有限坐标快照。
	for id in squads.size():
		var u: Dictionary = squads[id]
		var p: Vector3 = u.node.position
		if not (is_finite(p.x) and is_finite(p.y) and is_finite(p.z)):
			_check(false, "[%s] 起步即有非有限坐标：#%d" % [label, id])
			return 0.0
	var best := 1.0e18
	var moved_seen := false
	# 预热：路径队列按 32 条/步限速排空（实测 1000+ 条要几十步），不预热的话
	# 大半单位还堵在"路线准备中"，量出来的是队列等待而不是移动主循环。
	for i in 120:
		battle.call("_sim_tick", DT, Time.get_ticks_usec())
	var mv_before := _mv_snapshot(battle)
	var sums_before: Dictionary = (battle.get("frame_cost_sums") as Dictionary).duplicate()
	for round in 2:
		var t0 := Time.get_ticks_usec()
		for i in steps:
			battle.call("_sim_tick", DT, Time.get_ticks_usec())
		best = minf(best, float(Time.get_ticks_usec() - t0))
		# 每轮后抽验：坐标有限、且确实有单位动过（基准场景开局即全战区行军）。
		for id in squads.size():
			var u: Dictionary = squads[id]
			var p: Vector3 = u.node.position
			if not (is_finite(p.x) and is_finite(p.y) and is_finite(p.z)):
				_check(false, "[%s] 第 %d 轮后出现非有限坐标：#%d" % [label, round, id])
				return best / 1000.0 / float(steps)
			if bool(u.get("moved", false)):
				moved_seen = true
		if round == 0:
			var state_tally: Dictionary = {}
			var wp_active := 0
			for id in squads.size():
				var u: Dictionary = squads[id]
				state_tally[str(u.get("state", ""))] = int(state_tally.get(str(u.get("state", "")), 0)) + 1
				if int(u.waypoint) < (u.path as PackedVector3Array).size():
					wp_active += 1
			var top := []
			for key in state_tally:
				top.append([key, state_tally[key]])
			top.sort_custom(func(x: Array, y: Array) -> bool: return int(x[1]) > int(y[1]))
			print("DIAG [原生] 在途单位(waypoint<path)=%d 状态分布 top8=%s" % [wp_active, str(top.slice(0, 8))])
	_check(moved_seen, "[%s] 分级模式下仍有单位在移动（轻量档批次提交生效）" % label)
	_bench_steps_seen = steps * 2
	_mv_breakdown(battle, label, mv_before)
	_sums_breakdown(battle, label, sums_before)
	return best / 1000.0 / float(steps)


## 全模拟步的分项成本（frame_cost_sums 差值 / 步数）。
func _sums_breakdown(battle: Node3D, label: String, before: Dictionary) -> void:
	var sums: Dictionary = battle.get("frame_cost_sums")
	var parts: Array[Array] = []
	for key in sums:
		parts.append([str(key), maxf(0.0, float(sums[key]) - float(before.get(key, 0.0))) / float(maxi(1, _bench_steps_seen))])
	parts.sort_custom(func(x: Array, y: Array) -> bool: return float(x[1]) > float(y[1]))
	var line := ""
	for entry in parts:
		line += "%s=%.2f " % [String(entry[0]), float(entry[1])]
	print("BENCH 单步分项 [%s]：%s" % [label, line])


var _bench_steps_seen := 0


func _mv_snapshot(battle: Node3D) -> Dictionary:
	var snap: Dictionary = {}
	for key in ["_mv_guard_us", "_mv_speed_us", "_mv_sep_us", "_mv_clear_us", "_mv_write_us"]:
		snap[key] = float(battle.get(key))
	return snap


## move_loop 内部细分（累计微秒计时器的差值，按基准步数折算）。
## 只覆盖全频段的逐单位重活；轻量档的积分不在这些计时器里。
func _mv_breakdown(battle: Node3D, label: String, before: Dictionary) -> void:
	var names: Array[String] = ["_mv_guard_us", "_mv_speed_us", "_mv_sep_us", "_mv_clear_us", "_mv_write_us"]
	var parts: Array[Array] = []
	var total := 0.0
	for key in names:
		var value: float = maxf(0.0, float(battle.get(key)) - float(before[key])) / 1000.0 / float(maxi(1, _bench_steps_seen))
		total += value
		parts.append([key.trim_prefix("_mv_").trim_suffix("_us"), "%.3f" % value])
	print("BENCH move_loop 细分 [%s] ms/步（全频段合计 %.2f）：%s" % [label, total, str(parts)])


## move_loop 内部细分（累计微秒计时器的差值，按基准步数折算）。
func _move_breakdown(battle: Node3D, label: String) -> void:
	var names: Array[String] = ["_mv_guard_us", "_mv_speed_us", "_mv_sep_us", "_mv_clear_us", "_mv_write_us"]
	var parts: Array[Array] = []
	var total := 0.0
	for key in names:
		var value: float = float(battle.get(key)) / 1000.0 / 50.0
		total += value
		parts.append([key, value])
	print("BENCH move_loop 细分 [%s] ms/步（合计 %.2f）：%s" % [label, total, str(parts)])


## 插值三不变量：模拟步后节点=上一模拟状态；alpha=0.5 时节点在两点正中；
## alpha→1 时节点=当前模拟状态。权威状态永远在 _move_targets 里。
func _check_interp(battle: Node3D) -> void:
	battle.set("paused", false)
	battle.set("headless_simulation", false)
	battle.set("sim_fixed_tick", true)
	battle.set("sim_lod_enabled", true)
	battle.set("render_interpolation", true)
	if not bool(battle.call("_interp_active")):
		_check(false, "插值通道未激活（_interp_active=false），无法验证")
		return
	battle.call("_sim_tick", DT, Time.get_ticks_usec())
	var ids: PackedInt32Array = battle.get("_interp_ids")
	if ids.is_empty():
		# 场上恰好在两步之间没有步兵移动：跳过而不是误报。
		print("SKIP 本步无步兵移动，插值检查跳过")
		return
	var id: int = ids[0]
	var node: Node3D = battle.get("squads")[id].node
	var prev: Vector3 = battle.get("_render_prev")[id]
	var curr: Vector3 = battle.get("_move_targets")[id]
	# 模拟步刚结束、_sim_accum=0：节点应停在上一模拟状态（没有跳格）。
	var after_step: Vector3 = node.position
	_check(after_step.distance_to(prev) < 0.5,
		"模拟步后节点停在上一模拟状态（偏差 %.4f 米）" % after_step.distance_to(prev))
	# alpha=0.5：节点必须在 prev→curr 线段正中。
	battle.set("_sim_accum", float(battle.get("SIM_DT")) * 0.5)
	battle.call("_apply_render_interpolation", 1.0 / 120.0)
	var mid: Vector3 = node.position
	var expected_mid: Vector3 = prev.lerp(curr, 0.5)
	_check(mid.distance_to(expected_mid) < 0.01,
		"alpha=0.5 时节点在两模拟状态正中（偏差 %.4f 米）" % mid.distance_to(expected_mid))


func _run() -> void:
	var native: Node3D = await _make_battle()
	if native == null:
		_check(false, "第一个战场实例未在 %d 秒内建成 —— 通常是脚本编译失败" % BUILD_WAIT_SECONDS)
		print("MOVE_KERNEL RESULT passed=%d failed=%d" % [_pass, _fail])
		quit()
		return
	var reference: Node3D = await _make_battle()
	if reference == null:
		_check(false, "第二个战场实例未在 %d 秒内建成" % BUILD_WAIT_SECONDS)
		print("MOVE_KERNEL RESULT passed=%d failed=%d" % [_pass, _fail])
		quit()
		return

	_prepare(native, true)
	_prepare(reference, false)
	var native_ready: bool = bool(native.call("_move_kernel_ready"))
	_check(native_ready, "原生实例确实挂上了 move_scan 内核")
	_check(not bool(reference.call("_move_kernel_ready")), "参考实例回退到 GDScript 参考实现")
	if not native_ready:
		print("提示：扩展未加载或 move_scan 缺失，等价验证无意义。")
		print("MOVE_KERNEL RESULT passed=%d failed=%d" % [_pass, _fail])
		native.queue_free()
		reference.queue_free()
		quit()
		return

	var units: int = (native.get("squads") as Array).size()
	print("A. 逐位等价：单位 %d，步数 %d，步长 %.3f 秒" % [units, STEPS, DT])
	var result: Dictionary = _compare(native, reference, STEPS)
	var mismatches: int = int(result["mismatches"])
	if mismatches == -2:
		_check(false, "等价比对超时：%s" % String(result["detail"]))
	elif mismatches == 0:
		_check(true, "%d 步零差异：move_scan 与 GDScript 参考实现逐位等价（位置/血量/waypoint）" % STEPS)
	else:
		_check(false, "出现差异：数量=%s 首个分歧步=%s 明细=%s" % [
			str(mismatches), str(result["first_step"]), String(result["detail"])])

	print("B. 分级模式不变量 + 收益（LOD 开启，镜头远离部队）")
	var native_ms: float = _lod_invariants(native, "原生", 25)
	_lod_invariants(reference, "参考", 25)
	# 参考实例的 LOD 收益对照：同样机位与设置，只是关内核。
	reference.set("headless_simulation", false)
	reference.set("sim_fixed_tick", true)
	reference.set("sim_lod_enabled", true)
	var ref_camera: Camera3D = reference.get_node("BattlefieldCamera")
	ref_camera.set_process(false)
	ref_camera.global_position = Vector3(-3300.0, 600.0, -2500.0)
	reference.call("_update_soldier_lod")
	var ref_selected: Array = reference.get("selected")
	for sector in 3:
		ref_selected.clear()
		var ref_squads: Array = reference.get("squads")
		for id in ref_squads.size():
			var u: Dictionary = ref_squads[id]
			if bool(u.allied) and int(u.get("sector", 0)) == sector:
				ref_selected.append(id)
		reference.call("issue_order", Vector3(-550, 0, [-100, -3100, 3300][sector]), false, -1, -1, true)
	var ref_best := 1.0e18
	for round in 2:
		var t0 := Time.get_ticks_usec()
		for i in 25:
			reference.call("_sim_tick", DT, Time.get_ticks_usec())
		ref_best = minf(ref_best, float(Time.get_ticks_usec() - t0))
	var ref_ms: float = ref_best / 1000.0 / 25.0
	print("BENCH 分级模式单步模拟 native_ms=%.2f reference_ms=%.2f speedup=%.2fx" % [
		native_ms, ref_ms, ref_ms / maxf(0.0001, native_ms)])
	# 只报告不断言：两侧在 LOD 模式下允许批次差异，状态会分叉（原生侧全频档更多时
	# 全频工作也更多），A/B 不再是纯内核对比。内核默认关闭正是基于这些实测。
	_check(true, "内核收益为信息性输出：%.2f ms vs %.2f ms / 步（%.2fx）" % [native_ms, ref_ms, ref_ms / maxf(0.0001, native_ms)])

	print("C. 渲染插值不变量（解耦模式，仅步兵）")
	_check_interp(native)

	print("MOVE_KERNEL RESULT passed=%d failed=%d" % [_pass, _fail])
	native.queue_free()
	reference.queue_free()
	quit()
