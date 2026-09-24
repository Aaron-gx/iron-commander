extends SceneTree

## 移动阶段各几何查询的**单次成本**微基准（ns/次）。
##
## 用法：godot --headless --path iron_commander --script res://tests/bench_geometry_calls.gd
##
## 为什么需要它：B1 要把 _move_units 的几何部分批量化，但"该移植谁"必须由实测决定。
## 本任务里我已有三次假设被实测推翻（`in` 线性搜索、`_sync_soldier_transforms` 被当成 10ms、
## `.gdc` 被当成 `--script` 失效的原因），每次都很贵。所以在写任何 C++ 之前先测。
##
## 为什么不用 callv：第一版用 `callv(method, args)` 传 `[xs, zs]`，结果 callv 把整个
## PackedFloat64Array 当成了参数列表（报 "Method expected 2 argument(s), but called with
## 30000"），并把错误刷屏拖到超时。所以这里写成**唯一的显式计时循环**，
## 每个候选各自一段 —— 啰嗦，但没有间接层，读数才可信。
##
## 标定：`_flat_distance` 是两次减法加一次 length，用它作为"动态调用开销 +
## 极少量算术"的基线。绝对值有偏差，但各项之间的相对关系可信 —— 决策要的正是后者。

const ITERS := 30000
const WARMUP := 3000

var b: Node


func _initialize() -> void:
	_run()


func _ms_per_call(t0: int, t1: int) -> float:
	return float(t1 - t0) * 1000.0 / float(ITERS)


func _report(label: String, ns: float, baseline: float, per_step_calls: int) -> void:
	var net := ns - baseline
	print("GEOM %-22s raw=%7.1f ns  net=%7.1f ns  est_calls/step=%-5d  est_ms/step=%6.2f"
		% [label, ns, net, per_step_calls, net * float(per_step_calls) / 1e6])


## 优化前 _tributary_bridge 的逐字照抄（用于 A/B 对照）。
func _ref_tributary_bridge(x: float, z: float) -> bool:
	if absf(z - b._tributary_z(x)) > 110.0: return false
	for bx in [1600.0, 3200.0, 4800.0, 6200.0]:
		if absf(absf(x) - bx) < 26.0: return true
	return false


## 优化前 surface_height 的逐字照抄（用于 A/B 对照）。
func _ref_surface_height(x: float, z: float) -> float:
	if _ref_tributary_bridge(x, z): return 40.0
	for bz in b.BRIDGES:
		if absf(z - bz) <= b.RIVER_DECK_HALF_Z and absf(x) <= 2880: return b._road_surface(x, z, true, bz)
	for rx in [390.0, 610.0, 830.0, 1030.0, 1450.0]:
		if absf(x - rx) <= 20 and absf(z) <= 1600: return b._road_surface(x, z, false, rx)
	return b._natural_surface(x, z)


func _run() -> void:
	b = load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	root.add_child(b)
	# 分帧构建需要时间：_terrain_grid 与导航/掩体都要就绪，否则测到的是
	# 回落路径 (_height_vertex，带 Dictionary 缓存) 而不是要优化的快路径。
	await create_timer(3).timeout

	print("GEOM units=", b.get("squads").size())
	var grid: PackedFloat32Array = b.get("_terrain_grid")
	print("GEOM terrain_grid_size=", grid.size(), " expect=",
		(int(b.get("TERRAIN_COLS")) + 1) * (int(b.get("TERRAIN_ROWS")) + 1))

	var rng := RandomNumberGenerator.new()
	rng.seed = 20260923
	var xs := PackedFloat64Array()
	var zs := PackedFloat64Array()
	xs.resize(ITERS)
	zs.resize(ITERS)
	for i in ITERS:
		xs[i] = rng.randf_range(-7400.0, 7400.0)
		zs[i] = rng.randf_range(-5600.0, 5600.0)

	var a := Vector3(0, 0, 0)
	var c := Vector3(100, 0, 100)

	# --- 标定：平凡函数 ---
	for i in WARMUP:
		b._flat_distance(a, c)
	var t0 := Time.get_ticks_usec()
	for i in ITERS:
		b._flat_distance(a, c)
	var t1 := Time.get_ticks_usec()
	var ns_base := _ms_per_call(t0, t1)
	print("GEOM baseline(_flat_distance)=%.1f ns" % ns_base)

	# --- surface_height ---
	for i in WARMUP:
		b.surface_height(xs[i], zs[i])
	t0 = Time.get_ticks_usec()
	for i in ITERS:
		b.surface_height(xs[i], zs[i])
	t1 = Time.get_ticks_usec()
	var ns_surface := _ms_per_call(t0, t1)

	# --- _natural_surface（surface_height 的主路径）---
	for i in WARMUP:
		b._natural_surface(xs[i], zs[i])
	t0 = Time.get_ticks_usec()
	for i in ITERS:
		b._natural_surface(xs[i], zs[i])
	t1 = Time.get_ticks_usec()
	var ns_natural := _ms_per_call(t0, t1)

	# --- physical_cover.blocks（纯盒体数学，可移植）---
	var ns_blocks := 0.0
	var cover: Node3D = b.get("physical_cover")
	if cover != null:
		var pts := PackedVector3Array()
		pts.resize(ITERS)
		for i in ITERS:
			pts[i] = Vector3(xs[i], 30.0, zs[i])
		for i in WARMUP:
			cover.blocks(pts[i], 4.0)
		t0 = Time.get_ticks_usec()
		for i in ITERS:
			cover.blocks(pts[i], 4.0)
		t1 = Time.get_ticks_usec()
		ns_blocks = _ms_per_call(t0, t1)
	else:
		print("GEOM physical_cover 未找到")

	# 原生 TrafficIndex 的 space_free 不在这里测：它是 GDExtension 调用，
	# 成本已经由"逐单位回调让 move_loop 慢 15%"那次实验反推出来 —— 约 0.9µs/次。
	# 这正是 B1 必须批量而不是逐单位调用原生的原因，见方案里的成本模型。

	# 每步调用次数的估计（来自实测档位与单位构成，是估计不是精确计数）：
	#   · surface_height：每个移动步兵 1 次 + 每个轻量远景车辆 1 次 + 每辆坦克在
	#     _ground_unit 里最多 8 次四点拟合 → 合计约 1800~2600 次/步；
	#   · _natural_surface：surface_height 的主路径调它（另有 _road_surface_uncached
	#     每格首次算 7 次，但 _road_height_cache 命中后稳态很少）；
	#   · physical_cover.blocks：每个非轻量移动单位 1 次 → 约 1200~1500 次/步。
	_report("surface_height", ns_surface, ns_base, 2000)
	_report("_natural_surface", ns_natural, ns_base, 2000)
	_report("cover.blocks", ns_blocks, ns_base, 1350)
	print("GEOM gdextension_call     ~900 ns/call (measured previously; per-unit native calls are a net loss)")

	# --- 同进程 A/B 对照 ---
	# 这台机器上同时跑着 IDE、浏览器、GameViewer 等负载（12 逻辑核），
	# 跨进程的整帧基准会漂 20~30%（同一份代码两次跑出 58ms 与 75ms）。
	# 交替测量两条实现、各自取**最好一轮**，比值才是可信的 ——
	# 负载对所有轮次一视同仁，只会把两者一起推高，不影响比值。
	var new_best := INF
	var ref_best := INF
	for round_i in 5:
		var tn0 := Time.get_ticks_usec()
		for i in ITERS:
			b.surface_height(xs[i], zs[i])
		var tn1 := Time.get_ticks_usec()
		new_best = minf(new_best, float(tn1 - tn0) / float(ITERS))

		var tr0 := Time.get_ticks_usec()
		for i in ITERS:
			_ref_surface_height(xs[i], zs[i])
		var tr1 := Time.get_ticks_usec()
		ref_best = minf(ref_best, float(tr1 - tr0) / float(ITERS))

	print("GEOM AB surface_height  new=%.0f ns  ref=%.0f ns  speedup=%.2fx  saved=%.0f ns/call"
		% [new_best * 1000.0, ref_best * 1000.0, ref_best / maxf(1.0, new_best), (ref_best - new_best) * 1000.0])
	# new_best / ref_best 的单位是 **微秒/次**：µs × 次数 = µs 总量，再 ÷1000 得毫秒。
	# 第一版这里写了 ÷1e6，于是算出来印成 0.00 —— 单位错了，结论方向就看不出来。
	print("GEOM AB est_ms_per_step_saved_at_2000_calls=%.2f" % ((ref_best - new_best) * 2000.0 / 1000.0))

	b.queue_free()
	quit()
