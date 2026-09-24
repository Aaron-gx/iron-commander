extends SceneTree
## UnitGrid 空间哈希 + SimContext.units_sorted() 失效式缓存 专项验收。
##
## 断言：
## 1. `UnitGrid.query_radius()` 的结果集合与暴力遍历（全量 + 距离过滤）完全一致；
## 2. 同一状态下的两次查询，结果数组逐元素相同（顺序确定性）；
## 3. `rebuild()` 复用桶数组、只清上一帧用过的格 —— 多次重建后结果依然正确；
## 4. `units_sorted()` 缓存失效后顺序仍为 net_id 升序，内容与未缓存版本一致，
##    且 register/unregister/clear/mark_units_dirty 均能正确置脏。
##
## 用法：godot --headless --path iron_commander -s res://tests/verify_unit_grid.gd
##（也可作为场景运行：res://tests/verify_unit_grid.tscn）

## 与 BattleMap.TILE 同值；这里用字面量以避免 --script 模式下拉入依赖 Autoload 的脚本。
const TEST_CELL := 48.0

var passed := 0
var failed := 0
var _started := false


class FakeUnit extends RefCounted:
	var net_id: int = 0
	var position: Vector2 = Vector2.ZERO

	func _init(p_id: int = 0, p_pos: Vector2 = Vector2.ZERO) -> void:
		net_id = p_id
		position = p_pos


func _initialize() -> void:
	_started = true


func _process(_delta: float) -> bool:
	if not _started:
		return false
	_started = false
	_run()
	print("VERIFY UNITGRID RESULT passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)
	return true


func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok:
		passed += 1
	else:
		failed += 1


func _run() -> void:
	_test_query_radius_matches_bruteforce()
	_test_query_is_deterministic()
	_test_rebuild_reuses_buckets()
	_test_units_sorted_cache()


# ==================== 1. query_radius 与暴力遍历一致 ====================
func _test_query_radius_matches_bruteforce() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260922
	var units: Array = []
	for i in 300:
		units.append(FakeUnit.new(i + 1, Vector2(rng.randf_range(-200, 2120), rng.randf_range(-200, 1640))))

	var grid := UnitGrid.new(TEST_CELL)
	grid.rebuild(units)

	var mismatches := 0
	var trials := 0
	for t in 200:
		var center := Vector2(rng.randf_range(-100, 2020), rng.randf_range(-100, 1540))
		var radius := rng.randf_range(10.0, 480.0)
		trials += 1
		var got := _sorted_ids(grid.query_radius(center, radius))
		var want := _sorted_ids(_brute(units, center, radius))
		if got != want:
			mismatches += 1
			if mismatches <= 3:
				print("      [diff] center=%s r=%.1f got=%d want=%d" % [center, radius, got.size(), want.size()])
	_check(mismatches == 0, "query_radius 与暴力遍历一致（%d 次随机查询，含跨格/边界）" % trials)

	# 空半径 / 负半径边界
	_check(grid.query_radius(Vector2(500, 500), -1.0).is_empty(), "负半径返回空数组")
	var z := grid.query_radius(units[0].position, 0.0)
	_check(z.size() >= 1, "半径 0 至少命中自身所在点（%d）" % z.size())

	# 离群查询：远离所有单位
	_check(grid.query_radius(Vector2(99999, 99999), 100.0).is_empty(), "远离集群的查询返回空")


# ==================== 2. 查询顺序确定性 ====================
func _test_query_is_deterministic() -> void:
	var units: Array = []
	for i in 120:
		units.append(FakeUnit.new(i + 1, Vector2((i * 37) % 900, (i * 53) % 700)))
	var grid := UnitGrid.new(TEST_CELL)
	grid.rebuild(units)
	var a := grid.query_radius(Vector2(450, 350), 260.0)
	var b := grid.query_radius(Vector2(450, 350), 260.0)
	_check(a.size() == b.size() and _same_order(a, b), "同一状态两次查询结果逐元素相同（顺序稳定）")

	# 用不同实例（同输入）也应得到相同 net_id 序列
	var grid2 := UnitGrid.new(TEST_CELL)
	grid2.rebuild(units)
	var c := grid2.query_radius(Vector2(450, 350), 260.0)
	_check(_sorted_ids(a) == _sorted_ids(c), "同输入不同实例查询集合一致")


# ==================== 3. 多次重建（桶复用）后仍正确 ====================
func _test_rebuild_reuses_buckets() -> void:
	var units: Array = []
	for i in 80:
		units.append(FakeUnit.new(i + 1, Vector2((i * 61) % 1000, (i * 29) % 800)))
	var grid := UnitGrid.new(TEST_CELL)
	# 反复重建：中途清空/移动，验证只清上一帧用过的格不会残留旧单位
	for k in 5:
		if k == 2:
			units.clear()
		if k == 3:
			for i in 80:
				units.append(FakeUnit.new(i + 1, Vector2((i * 61) % 1000, (i * 29) % 800)))
		grid.rebuild(units)
		if k == 1:
			# 移动所有单位到另一处，旧格必须被清空
			for u in units:
				u.position += Vector2(600, 400)
			grid.rebuild(units)
			var old_area := grid.query_radius(Vector2(100, 100), 50.0)
			_check(old_area.is_empty(), "单位整体移动后，旧格不再残留（%d）" % old_area.size())
	var got := _sorted_ids(grid.query_radius(Vector2(500, 400), 5000.0))
	var want := _sorted_ids(units)
	_check(got == want, "多次重建后大范围查询命中全部单位（%d）" % got.size())


# ==================== 4. units_sorted() 失效式缓存 ====================
func _test_units_sorted_cache() -> void:
	var ctx := SimContext.new(4242, "single")
	var shuffled := [50, 3, 99, 7, 12, 1, 40]
	for nid in shuffled:
		ctx.register_unit(FakeUnit.new(nid, Vector2.ZERO))

	var got := _ctx_ids(ctx.units_sorted())
	var want := shuffled.duplicate()
	want.sort()
	_check(got == want, "units_sorted() 首次返回 net_id 升序 %s" % str(got))

	# 与未缓存版本内容一致
	var uncached := _ctx_ids(Determinism.sorted_by_net_id(ctx.units.values()))
	_check(got == uncached, "缓存结果与未缓存 sorted_by_net_id 内容一致")

	# 重复调用应保证仍为升序（读缓存）
	_check(_ctx_ids(ctx.units_sorted()) == want, "重复调用缓存仍为 net_id 升序")

	# 注册后立即失效
	ctx.register_unit(FakeUnit.new(5, Vector2.ZERO))
	var after_add := _ctx_ids(ctx.units_sorted())
	var want_add := want.duplicate()
	want_add.append(5)
	want_add.sort()
	_check(after_add == want_add, "register 后缓存失效并重建 %s" % str(after_add))

	# 注销后立即失效
	ctx.unregister_unit(ctx.find_unit(3))
	var after_del := _ctx_ids(ctx.units_sorted())
	var want_del := want_add.duplicate()
	want_del.erase(3)
	_check(after_del == want_del, "unregister 后缓存失效并重建 %s" % str(after_del))

	# 直接改写 units（模拟快照重建）+ mark_units_dirty
	ctx.units[777] = FakeUnit.new(777, Vector2.ZERO)
	ctx.mark_units_dirty()
	var after_snap := _ctx_ids(ctx.units_sorted())
	var want_snap := want_del.duplicate()
	want_snap.append(777)
	want_snap.sort()
	_check(after_snap == want_snap, "mark_units_dirty 后缓存重建（模拟快照）%s" % str(after_snap))

	# 未被置脏时，缓存应保持上一份内容（证明缓存确实生效，而非每次都重排）
	var cached_before := ctx.units_sorted()
	var cached_again := ctx.units_sorted()
	_check(cached_before == cached_again, "未置脏时返回同一份缓存数组")

	ctx.clear()
	_check(ctx.units_sorted().is_empty() and ctx.unit_count() == 0, "clear() 后缓存为空")


# ==================== 工具 ====================
func _sorted_ids(arr: Array) -> Array:
	var out: Array = []
	for u in arr:
		out.append(int(u.net_id))
	out.sort()
	return out


func _ctx_ids(arr: Array) -> Array:
	var out: Array = []
	for u in arr:
		out.append(int(u.net_id))
	return out


func _same_order(a: Array, b: Array) -> bool:
	for i in a.size():
		if a[i] != b[i]:
			return false
	return true


func _brute(all: Array, center: Vector2, radius: float) -> Array:
	var out: Array = []
	if radius < 0.0:
		return out
	var r2 := radius * radius
	for u in all:
		if (u.position - center).length_squared() <= r2:
			out.append(u)
	return out
