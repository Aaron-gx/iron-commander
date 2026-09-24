extends SceneTree

## surface_height 与 _tributary_bridge 的"必要条件预筛"等价性证明。
##
## 背景：微基准测得 surface_height 单次 **3.5µs**，而真正的网格插值（_natural_surface）
## 只占 0.95µs —— 其余开销来自 7 座桥 + 5 条支路两个循环，以及 _tributary_bridge 里
## 先算一次 sin()、再对一个**每次调用都新建的数组字面量**遍历 4 次。
## 按每步约 2000 次调用算，这层外壳就是约 7ms/步，占 move_loop 的六成。
##
## 优化手法是"把必要条件提到循环之前"（纯短路重排，AND 链无副作用）。
## **这类改动不会崩、不会报错，只会静默漏判** —— 后果是单位掉进河里、坦克穿进桥里，
## 而且只发生在特定坐标上，靠试玩几乎不可能稳定复现。所以必须穷举比对兜底。
##
## 参照实现是**优化前代码的逐字照抄**（含 _tributary_bridge 的旧版本），
## 因此这里同时独立验证了两处改动，而不是拿新代码跟新代码比。

var b: Node
var _pass := 0
var _fail := 0
var _mismatch_samples: Array[String] = []
var _points := 0


func _initialize() -> void:
	_run()


func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok:
		_pass += 1
	else:
		_fail += 1


## 优化前 _tributary_bridge 的逐字照抄。
func _ref_tributary_bridge(x: float, z: float) -> bool:
	if absf(z - b._tributary_z(x)) > 110.0: return false
	for bx in [1600.0, 3200.0, 4800.0, 6200.0]:
		if absf(absf(x) - bx) < 26.0: return true
	return false


## 优化前 surface_height 的逐字照抄。
func _ref_surface_height(x: float, z: float) -> float:
	if _ref_tributary_bridge(x, z): return 40.0
	for bz in b.BRIDGES:
		if absf(z - bz) <= b.RIVER_DECK_HALF_Z and absf(x) <= 2880: return b._road_surface(x, z, true, bz)
	for rx in [390.0, 610.0, 830.0, 1030.0, 1450.0]:
		if absf(x - rx) <= 20 and absf(z) <= 1600: return b._road_surface(x, z, false, rx)
	return b._natural_surface(x, z)


func _compare(x: float, z: float) -> void:
	_points += 1
	var got: float = b.surface_height(x, z)
	var want: float = _ref_surface_height(x, z)
	if got != want:
		_fail += 1
		if _mismatch_samples.size() < 5:
			_mismatch_samples.append("(%.4f, %.4f) got=%s want=%s" % [x, z, got, want])


func _run() -> void:
	b = load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	root.add_child(b)
	# 必须等 _terrain_grid 建好：否则两侧都会走 _height_vertex 回落路径，
	# 比对就失去了意义（测不到要验证的快路径）。
	await create_timer(3).timeout

	var grid: PackedFloat32Array = b.get("_terrain_grid")
	_check(grid.size() == (int(b.get("TERRAIN_COLS")) + 1) * (int(b.get("TERRAIN_ROWS")) + 1),
		"地形网格已就绪（%d 个顶点）" % grid.size())

	# ---- 不变式 1：桥面预筛上界必须覆盖所有桥 + 半进深 ----
	var max_bridge_z := 0.0
	for bz in b.BRIDGES:
		max_bridge_z = maxf(max_bridge_z, absf(bz))
	_check(float(b.BRIDGE_DECK_Z_MAX) >= max_bridge_z + float(b.RIVER_DECK_HALF_Z),
		"BRIDGE_DECK_Z_MAX(%s) >= max|BRIDGES|(%s) + RIVER_DECK_HALF_Z(%s)"
			% [b.BRIDGE_DECK_Z_MAX, max_bridge_z, b.RIVER_DECK_HALF_Z])

	# ---- 不变式 2：支路预筛上界必须覆盖所有支路 + 半宽 ----
	var max_road_x := 0.0
	for rx in b.SIDE_ROADS:
		max_road_x = maxf(max_road_x, absf(rx))
	_check(float(b.SIDE_ROAD_X_MAX) >= max_road_x + 20.0,
		"SIDE_ROAD_X_MAX(%s) >= max|SIDE_ROADS|(%s) + 20.0" % [b.SIDE_ROAD_X_MAX, max_road_x])

	# ---- 不变式 3：_tributary_z 的值域 ± 110 必须落在预筛区间内 ----
	# 预筛区间的推导前提是 |sin| <= 1 且振幅 340、中心 2300。
	# 这里按 x 采样验证实际值域，避免推导前提被将来的改动破坏。
	var tz_min := INF
	var tz_max := -INF
	var tz_probe := -8000.0
	while tz_probe <= 8000.0:
		var tz: float = b._tributary_z(tz_probe)
		tz_min = minf(tz_min, tz)
		tz_max = maxf(tz_max, tz)
		tz_probe += 7.0
	_check(float(b.TRIBUTARY_BRIDGE_Z_MIN) <= tz_min - 110.0 and float(b.TRIBUTARY_BRIDGE_Z_MAX) >= tz_max + 110.0,
		"支流预筛区间 [%s, %s] 覆盖实测 _tributary_z 值域 [%.1f, %.1f] ± 110"
			% [b.TRIBUTARY_BRIDGE_Z_MIN, b.TRIBUTARY_BRIDGE_Z_MAX, tz_min, tz_max])

	# ---- 穷举比对 ----
	# 采样策略：广域均匀 + 逐个几何特征带密集扫（含边界内外 ±ε），
	# 因为漏判只可能发生在这些带的边界上。
	var x := -7400.0
	while x <= 7400.0:
		var z := -5600.0
		while z <= 5600.0:
			_compare(x, z)
			z += 25.0
		x += 25.0

	# 每座桥：z 跨过 bz±60（含 RIVER_DECK_HALF_Z=33 的边界内外），x 覆盖 |x|<=2880 的边界
	for bz in b.BRIDGES:
		var zz := -90.0
		while zz <= 90.0:
			for xx in [-2900.0, -2881.0, -2880.0, -2879.0, -2000.0, 0.0, 2000.0,
					2879.0, 2880.0, 2881.0, 2900.0]:
				_compare(xx, bz + zz)
			zz += 3.0

	# 每座桥：z 边界 BRIDGE_DECK_Z_MAX 附近（3433）的内外
	for xx in [-1200.0, 0.0, 1200.0]:
		for zz in [3399.0, 3400.0, 3429.0, 3432.0, 3433.0, 3434.0, 3466.0, 3467.0]:
			for sign_z in [-1.0, 1.0]:
				_compare(xx, sign_z * zz)

	# 每条支路：x 跨过 rx±20（半宽边界）
	for rx in b.SIDE_ROADS:
		var dz := -1700.0
		while dz <= 1700.0:
			for dx in [-21.0, -20.0, -19.0, 0.0, 19.0, 20.0, 21.0]:
				_compare(rx + dx, dz)
			dz += 11.0
	# 支路 x 上界 1470 内外
	for dx in [-1.0, 0.0, 1.0]:
		for dz in [-1601.0, -1600.0, -1599.0, 0.0, 1599.0, 1600.0, 1601.0]:
			_compare(1470.0 + dx, dz)
			_compare(-1470.0 - dx, dz)

	# 支流：x 扫过整条支流带，z 覆盖 [1850, 2750] 两端与桥心 4 处 x
	var tx := -6800.0
	while tx <= 6800.0:
		for zz2 in [1849.0, 1850.0, 1851.0, 2300.0, 2640.0, 2749.0, 2750.0, 2751.0]:
			_compare(tx, zz2)
		tx += 7.0
	for bx in [1600.0, 3200.0, 4800.0, 6200.0]:
		for dxx in [-27.0, -26.0, -25.0, 0.0, 25.0, 26.0, 27.0]:
			for zz3 in [2200.0, 2300.0, 2400.0]:
				_compare(bx + dxx, zz3)
				_compare(-bx + dxx, zz3)

	if _mismatch_samples.is_empty():
		_check(true, "%d 个采样点全部与优化前实现逐位一致" % _points)
	else:
		for sample in _mismatch_samples:
			print("  MISMATCH " + sample)
		_check(false, "%d/%d 个采样点出现差异" % [_fail, _points])

	b.queue_free()
	print("SURFACE_FASTPATH RESULT passed=%d failed=%d points=%d" % [_pass, _fail, _points])
	quit()
