extends SceneTree

## 渲染升级 CPU 基准（headless）：隔离测量各 CPU 阶段耗时，排除 GPU 干扰。
## 用法：godot --headless --path iron_commander -s res://tests/cpu_bench_render_upgrade.gd
##
## 每个阶段同时给出 **peak（最坏一帧）** 与 **avg（平均每帧）**：
##   · 只看 peak 会误判：HUD/LOD 每 0.1~0.2 秒才跑一次，峰值看着吓人，均值很小；
##   · 只看 avg 会漏掉卡顿源：一次 30ms 的尖峰就是一次肉眼可见的顿挫。
## 标签名与场景内 `frame_costs` / `frame_cost_sums` 的键一一对应。

## [统计键, 输出名] 对。输出名保持与改造前的基线行名兼容（movement_paths → movement）。
const STAGES := [
	["lod", "lod"],
	["effects", "effects"],
	["support", "support"],
	["routes", "routes"],
	["traffic", "traffic"],
	["move_loop", "move_loop"],
	["movement_paths", "movement"],
	["combat", "combat"],
	["vis_drain", "vis_drain"],
	["weapons", "weapons"],
	["view_sync", "view_sync"],
	["frame_total", "frame_total"],
	["intelligence", "intelligence"],
	["command_ai", "command_ai"],
	["slow_tick", "slow_tick"],
	["objectives_ai", "objectives_ai"],
	["hud", "hud"],
]

var b: Node
var _running := false

func _initialize() -> void:
	_running = true

func _process(_delta: float) -> bool:
	if _running:
		_running = false
		_run()
	return false


func _run() -> void:
	b = load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	root.add_child(b)
	b.set("paused", true)
	await create_timer(2).timeout
	b.call("select_all_sectors")
	print("CPU_BENCH units=", b.get("squads").size())
	print("CPU_BENCH sim_fixed_tick=", b.get("sim_fixed_tick"))
	b.set("paused", false)
	var start := Time.get_ticks_usec()
	var elapsed := 0.0
	var frames := 0
	while elapsed < 15.0:
		await process_frame
		var now := Time.get_ticks_usec()
		elapsed = (now - start) / 1000000.0
		frames += 1
	print("CPU_BENCH_RESULT frames=", frames, " wall=", elapsed)
	print("CPU_BENCH max_fps=", frames / maxf(0.001, elapsed))
	print("CPU_BENCH sim_elapsed=", b.get("elapsed"), " sim_step_index=", b.get("_sim_step_index"))
	print("CPU_BENCH sim_tiers=", b.get("_sim_tier_counts"))
	var peaks: Dictionary = b.get("frame_costs")
	var sums: Dictionary = b.get("frame_cost_sums")
	var total_peak := 0.0
	var total_avg := 0.0
	for stage in STAGES:
		var key := String(stage[0])
		var out := String(stage[1])
		var peak := float(peaks.get(key, 0.0))
		var avg := float(sums.get(key, 0.0)) / maxf(1.0, float(frames))
		total_peak += peak
		total_avg += avg
		print("CPU_BENCH ", out, "_peak_ms=", peak, " ", out, "_avg_ms=", avg)
	print("CPU_BENCH total_peak_ms=", total_peak, " total_avg_ms=", total_avg)
	# ---- 帧的其余部分到底去哪了 ----
	#
	# `frame_total` 已经把战斗脚本的 `_process` 归位到约等于各分项之和，整帧与它的差
	# （约 9ms）此前只能笼统叫"引擎侧"。这几个引擎监视器把它拆开：
	#   TIME_PROCESS         —— **所有** Node 的脚本 _process（含 HUD、相机等非战斗节点）
	#   TIME_PHYSICS_PROCESS —— 物理步
	#   node_count / objects —— 场景树规模，用来判断这 9ms 是不是"节点太多"
	# headless 用的是空渲染器，RENDER_* 基本为 0，所以差额主要落在场景树与物理上。
	print("CPU_BENCH_PERF time_process_ms=%.2f time_physics_ms=%.2f"
		% [Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
	print("CPU_BENCH_PERF node_count=%d objects=%d"
		% [b.get_tree().get_node_count(),
			int(Performance.get_monitor(Performance.OBJECT_COUNT))])
	print("CPU_BENCH shots=", b.get("fx").serial, " losses=", b.get("losses"), " kills=", b.get("kills"))
	# 诊断乘数：单次成本 × 每步次数才是收益。没有这三个数，"快了几倍"推断不出"省了几毫秒"——
	# 我上一轮就是漏了这一步，把 surface_height 的 2.5× 错当成 4ms/步。
	var steps := maxf(1.0, float(b.get("_sim_step_index")))
	var terrain_calls := float(b.get("_terrain_calls"))
	print("CPU_BENCH_CALLS sim_steps=", int(steps),
		" terrain_calls=", int(terrain_calls),
		" per_step=", terrain_calls / steps,
		" trench_units=", b.get("_trench_loop_units"),
		" trench_iters=", b.get("_trench_loop_iters"),
		" field_works=", b.get("field_works").size())
	print("CPU_BENCH_MV guard=%.2f speed=%.2f sep=%.2f clear=%.2f write=%.2f  ms/step"
		% [float(b.get("_mv_guard_us")) / steps / 1000.0,
			float(b.get("_mv_speed_us")) / steps / 1000.0,
			float(b.get("_mv_sep_us")) / steps / 1000.0,
			float(b.get("_mv_clear_us")) / steps / 1000.0,
			float(b.get("_mv_write_us")) / steps / 1000.0])
	print("CPU_BENCH_COMBAT units_scanned_per_step=%.1f  （combat 内部构成见 vis_drain 与 combat 两项）"
		% (float(b.get("_combat_units")) / steps))
	print("CPU_BENCH_WP scan=%.2f fire=%.2f candidates_per_step=%.1f gated_per_step=%.1f  ms/step"
		% [float(b.get("_wp_scan_us")) / steps / 1000.0,
			float(b.get("_wp_fire_us")) / steps / 1000.0,
			float(b.get("_wp_candidates")) / steps,
			float(b.get("_wp_gated")) / steps])
	var tactics: RefCounted = b.get("tactics")
	if tactics != null:
		var sf_calls := float(tactics.get("sf_calls"))
		var sf_iters := float(tactics.get("sf_iters"))
		print("CPU_BENCH_SEP space_free_calls=", int(sf_calls),
			" per_step=", sf_calls / steps,
			" iters=", int(sf_iters),
			" iters_per_step=", sf_iters / steps,
			" avg_candidates=", sf_iters / maxf(1.0, sf_calls))
	if is_instance_valid(b):
		b.queue_free()
	quit()
