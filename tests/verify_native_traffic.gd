extends SceneTree

## 原生分离力内核（TrafficIndex）与 GDScript 参考实现的**等价性**验证。
##
## 用法：godot --headless --path iron_commander --script res://tests/verify_native_traffic.gd
##
## 做法：实例化两个独立的战场场景（同一固定种子），把它们都切到 headless 逐帧路径、
## 关掉引擎驱动，然后以完全相同的步长手工推进；每一步比对**全部**存活单位的位置与血量。
##
## 为什么必须这样验，而不是只测内核函数：
## 分离力是"每个单位依次提交、后者看得见前者新位置"的顺序敏感算法。内核在单个函数
## 级别可以完全正确，却因为顺序或位置可见性被改动而让整场战斗走向不同。只有端到端
## 逐步比对才能覆盖这一层。
##
## 一个刻意加的保险：若出现差异，本脚本会再跑一组"参考 vs 参考"的对照组。
## 如果对照组也分歧，说明这套手工步进本身不确定（那结论就不能算在内核头上）。

const SCENE := "res://scenes/demo/grand_battlefield_3d.tscn"
## 步数刻意取小：每一步都要把 2532 个单位的坐标与血量逐项比对，GDScript 侧的比较
## 本身就不便宜。120 步（6 秒模拟）已经足够让分离力在拥挤处反复触发，
## 而把整个脚本压在命令行工具的静默超时以内。
const STEPS := 120
const DT := 0.05

## 比对阶段的墙钟预算（秒）。本脚本要建 2~4 个 2500 单位的场景；万一被替换掉的内核
## 遇到病态输入（NaN 之类的未定义行为曾经在这里变成跑不完的循环），必须有个上限让它
## 自己退出并报"超时"，而不是把命令行挂到第二天早上。
const MAX_SECONDS := 90.0

## 等场景构建完成的上限（秒）。**绝不能**用固定秒数等待：这个场景的构建时长随资源
## 缓存冷热在 2~15 秒之间浮动，等短了就会在"半个世界"上跑模拟，得到一堆越界报错
## （而报错会淹没真正的结论）。所以一律轮询 build_done，只把秒数当兜底。
## 取值刻意贴近真实构建耗时上限：一旦脚本编译失败（build_done 永远不会置位），
## 每多等一秒都是纯浪费，而首个实例超时就会直接中止整个脚本。
const BUILD_WAIT_SECONDS := 30.0

var _pass := 0
var _fail := 0
var _running := false
## 整体墙钟上限（秒）。这是最后一道保命阀，必须在 _process 里每帧检查。
##
## 为什么不能只依赖脚本自己走到 quit()：GDScript 的运行时错误（例如"调用了不存在的
## 方法"）会**中止当前函数**。如果那次中断恰好发生在 quit() 之前，_run 就再也不会
## 继续，而 SceneTree 会一直活着 —— 外部只能靠杀进程收场。这个看门狗让"任何提前
## 中断"都必然导致进程退出，而不是留下一个空转的进程。
const HARD_LIMIT_SECONDS := 100.0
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
		# 走到这里说明 _run 中途被打断了（或卡住了）。给出明确结论而不是静默空转。
		print("FAIL: 超过整体墙钟上限 %.0f 秒，判定为中断/挂死（检查 stderr 里的 SCRIPT ERROR）"
			% HARD_LIMIT_SECONDS)
		print("NATIVE_TRAFFIC RESULT passed=%d failed=%d" % [_pass, _fail + 1])
		quit()
		return true
	if _running:
		_running = false
		_run()
	return false


## 建一个战场实例并等它构建完成。返回 null 表示构建超时。
func _make_battle(use_native: bool) -> Node3D:
	var battle: Node3D = load(SCENE).instantiate()
	root.add_child(battle)
	var deadline := Time.get_ticks_msec() + int(BUILD_WAIT_SECONDS * 1000.0)
	while not bool(battle.get("build_done")):
		if Time.get_ticks_msec() > deadline:
			push_error("战场构建超过 %.0f 秒仍未完成" % BUILD_WAIT_SECONDS)
			return null
		await process_frame
	return battle


func _prepare(battle: Node3D, use_native: bool) -> void:
	# headless_simulation 会强制走"逐帧全量"路径：没有分级跳过、没有解耦，
	# 因此两边除了原生内核之外完全同构。
	battle.set("headless_simulation", true)
	battle.set("paused", true)
	battle.set_process(false)
	# 两个内核一起开关：交付形态就是"两个都开"，所以端到端等价验证也应该按交付形态来。
	# 若这里出现分歧，再用各自的专项测试定位到具体是哪一个内核。
	battle.get("tactics").set("use_native_traffic", use_native)
	battle.set("use_native_weapons", use_native)


## 推进两个实例若干步并比对。返回 {"mismatches": int, "first_step": int, "detail": String}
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
		if mismatches > 0:
			break
	return {"mismatches": mismatches, "first_step": first_step, "detail": detail}


func _run() -> void:
	var native: Node3D = await _make_battle(true)
	if native == null:
		# 立刻中止：再建第二个实例只会把同样的超时重演一遍，白等一轮。
		_check(false, "第一个战场实例未在 %.0f 秒内建成 —— 通常是脚本编译失败，"
			% BUILD_WAIT_SECONDS + "请看 stderr 里的 Parse Error")
		print("NATIVE_TRAFFIC RESULT passed=%d failed=%d" % [_pass, _fail])
		quit()
		return
	var reference: Node3D = await _make_battle(false)
	if reference == null:
		_check(false, "第二个战场实例未在 %.0f 秒内建成" % BUILD_WAIT_SECONDS)
		print("NATIVE_TRAFFIC RESULT passed=%d failed=%d" % [_pass, _fail])
		quit()
		return

	_prepare(native, true)
	_prepare(reference, false)
	print("两侧构建完成：单位 %d / %d" % [
		(native.get("squads") as Array).size(), (reference.get("squads") as Array).size()])

	# tactics 是 battle 的一个成员对象，必须先取出来再调它的方法；
	# 写成 battle.call("tactics.xxx") 会去 battle 上找名为 "tactics.xxx" 的方法而报错。
	var native_tactics: Object = native.get("tactics")
	var reference_tactics: Object = reference.get("tactics")
	var native_active: bool = bool(native_tactics.call("is_native_traffic_active"))
	var reference_active: bool = bool(reference_tactics.call("is_native_traffic_active"))
	_check(native_active, "原生实例确实走 TrafficIndex 内核")
	_check(not reference_active, "参考实例确实走 GDScript 实现（use_native_traffic=false）")
	if not native_active:
		print("提示：扩展未加载或 TrafficIndex 未注册，本次等价验证无意义。")
		print("      先运行 --headless --editor --import --quit 再跑本脚本。")
		print("NATIVE_TRAFFIC RESULT passed=%d failed=%d" % [_pass, _fail])
		native.queue_free()
		reference.queue_free()
		quit()
		return

	var units: int = (native.get("squads") as Array).size()
	print("比对单位数 %d，步数 %d，步长 %.3f 秒（模拟 %0.1f 秒）" % [
		units, STEPS, DT, float(STEPS) * DT])

	var result: Dictionary = _compare(native, reference, STEPS)
	var mismatches: int = int(result["mismatches"])
	if mismatches == -2:
		_check(false, "比对超时：%s" % String(result["detail"]))
	elif mismatches == 0:
		_check(true, "%d 步零差异：原生内核与 GDScript 参考实现等价（位置与血量逐单位一致）" % STEPS)
	else:
		_check(false, "出现差异：数量=%s 首个分歧步=%s 明细=%s" % [
			str(mismatches), str(result["first_step"]), String(result["detail"])])
		# 对照组：两个都走 GDScript 的实例是否也能对齐。若对照组分歧，
		# 说明手工步进本身不确定，差异不能归因于内核。
		var control_a: Node3D = await _make_battle(false)
		var control_b: Node3D = await _make_battle(false)
		if control_a == null or control_b == null:
			_check(false, "对照组构建未在预算内完成，无法判定差异归属")
		else:
			_prepare(control_a, false)
			_prepare(control_b, false)
			var control: Dictionary = _compare(control_a, control_b, STEPS)
			_check(int(control["mismatches"]) == 0,
				"对照组（参考 vs 参考）也必须零差异，否则本次结论无效：%s" % String(control["detail"]))
		if control_a != null: control_a.queue_free()
		if control_b != null: control_b.queue_free()

	# 武器内核是惰性探测的，必须等真的跑过一步之后才能确认它挂在哪一边。
	var native_weapon_kernel: Object = native.get("_weapon_kernel")
	var reference_weapon_kernel: Object = reference.get("_weapon_kernel")
	_check(native_weapon_kernel != null, "原生实例确实走 PerfKernels 武器内核")
	_check(reference_weapon_kernel == null, "参考实例的武器计时走 GDScript 实现")

	# 安全阀自检：健全运行下这两个计数必须为 0。一旦非零，说明坐标里出现过
	# NaN/inf，或者格子盒越过了上限 —— 那正是曾经把循环变成"跑不完"的病态输入。
	var native_index: Object = native_tactics.get("_native")
	if native_index != null:
		var invalid := int(native_index.call("invalid_input_count"))
		var overflow := int(native_index.call("overflow_count"))
		var unknown := int(native_index.call("unknown_kind_count"))
		_check(invalid == 0, "内核未收到过非法输入（NaN/inf 计数=%d）" % invalid)
		_check(overflow == 0, "内核的格子盒从未触顶（溢出计数=%d）" % overflow)
		# 非零意味着有兵种没被映射到半径，于是这个单位静默地不再与任何单位互斥。
		_check(unknown == 0, "所有兵种都被映射到半径（未映射计数=%d）" % unknown)
		print("内核统计：活跃单位 %d / 占用格子 %d" % [
			int(native_index.call("active_count")), int(native_index.call("grid_cell_count"))])

	# ---- 收益量化 ----
	# 两个实例此刻处于**完全相同的状态**（刚刚逐单位比对过），所以这是公平的 A/B。
	# 先让双方都下达"全战区进攻"，把 separated_step 逼到高负载（否则单位大多静止，
	# 内核根本不被调用，比出来的是噪声）。
	native.call("select_all_sectors")
	reference.call("select_all_sectors")
	# 成本分解的取样点：记录递增前的累计耗时与步数，之后按差值求"每步"。
	# 直接读 frame_cost_sums 的绝对值会被构建期与建场后的零星 _process 污染，
	# 差值法把这段时间精确切成"就是这 81 个模拟步"。
	var sums_before: Dictionary = (native.get("frame_cost_sums") as Dictionary).duplicate()
	var steps_before: int = int(native.get("_sim_step_index"))
	var ref_sums_before: Dictionary = (reference.get("frame_cost_sums") as Dictionary).duplicate()
	for i in 6:
		native.call("_sim_tick", DT, Time.get_ticks_usec())
		reference.call("_sim_tick", DT, Time.get_ticks_usec())
	# 交错跑多轮、各取最快一轮：同进程内的抖动（GC、调度）会被最小值滤掉。
	var native_best := 1.0e18
	var reference_best := 1.0e18
	var bench_steps := 25
	for round in 3:
		var t0 := Time.get_ticks_usec()
		for i in bench_steps: native.call("_sim_tick", DT, Time.get_ticks_usec())
		native_best = minf(native_best, float(Time.get_ticks_usec() - t0))
		var t1 := Time.get_ticks_usec()
		for i in bench_steps: reference.call("_sim_tick", DT, Time.get_ticks_usec())
		reference_best = minf(reference_best, float(Time.get_ticks_usec() - t1))
	var native_ms := native_best / 1000.0 / float(bench_steps)
	var reference_ms := reference_best / 1000.0 / float(bench_steps)
	print("BENCH 单步模拟 native_ms=%.2f reference_ms=%.2f speedup=%.2fx" % [
		native_ms, reference_ms, reference_ms / maxf(0.0001, native_ms)])
	_check(native_ms < reference_ms,
		"原生分离力让单步模拟更快（%.2f ms vs %.2f ms）" % [native_ms, reference_ms])

	# ---- 单步成本分解 ----
	# 这是决定"下一批原生化该动谁"的唯一依据：改造一段只值 1ms 的代码，
	# 无论做得多漂亮都换不回帧率。全部按"每模拟步"给出，单位毫秒。
	var sums_after: Dictionary = native.get("frame_cost_sums")
	var ref_sums_after: Dictionary = reference.get("frame_cost_sums")
	var steps_after: int = int(native.get("_sim_step_index"))
	var step_count: int = maxi(1, steps_after - steps_before)
	# 两侧都打印：只报原生一侧无法判断某个阶段到底是原生更快还是这一轮更慢。
	_print_breakdown("原生", sums_before, sums_after, step_count)
	_print_breakdown("参考", ref_sums_before, ref_sums_after, step_count)

	print("NATIVE_TRAFFIC RESULT passed=%d failed=%d" % [_pass, _fail])
	native.queue_free()
	reference.queue_free()
	quit()


## 按阶段打印"每模拟步"成本。取前后差值而不是绝对值，避免把构建期与建场后的零星
## _process 混进来；这段差值的边界正好就是刚才跑的这 step_count 个模拟步。
func _print_breakdown(label: String, before_sums: Dictionary, after_sums: Dictionary, step_count: int) -> void:
	var stage_names: Array[String] = [
		"move_loop", "weapons", "traffic", "combat", "intelligence",
		"routes", "support", "command_ai", "objectives_ai",
	]
	var total_ms := 0.0
	var breakdown: Array[Array] = []
	for stage in stage_names:
		var before := float(before_sums.get(stage, 0.0))
		var after := float(after_sums.get(stage, 0.0))
		var per_step := maxf(0.0, after - before) / float(step_count)
		total_ms += per_step
		breakdown.append([stage, per_step])
	breakdown.sort_custom(func(x: Array, y: Array) -> bool: return float(x[1]) > float(y[1]))
	print("BENCH 单步成本分解 [%s]（%d 步，ms/步，合计 %.2f）：" % [label, step_count, total_ms])
	for entry in breakdown:
		print("BENCH   [%s] %-14s %6.3f" % [label, String(entry[0]), float(entry[1])])
