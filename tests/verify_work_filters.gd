extends SceneTree

## _work_filters 过滤缓存的等价性与失效正确性验证。
##
## 被验证的改动：move_loop 的"铁丝网减速"与 cover_at 的"工事掩护"原本都要遍历
## **全部** field_works（上限 24~48 个）。1500 个移动单位 × 30 个工事 ≈ 每步 45000 次迭代。
## 改动是加一层按用途过滤的缓存，只遍历真候选。
##
## 这类改动不会崩、不会报错 —— 失效时只是"铁丝网不管用了""掩体不加成了"，
## 玩家很难说清哪里不对。所以验证分三层，且**第一层才是真正的证明**：
##
##   1. **不变式（证明）**：_trench_works / _fort_works 必须**恰好等于** field_works 中
##      满足 `kind in TRENCH_KINDS` / `kind in FORT_KINDS` 的子集，且保持原顺序。
##      只要这条成立，"枚举真候选"与"枚举全部再按 kind 过滤"在数学上就是同一件事，
##      等价性由构造保证 —— 不需要靠比对两份代码。
##
##   2. **行为抽查**：在随机点上比对"新写法"与"优化前逐字照抄"的结果，作为第二层保险
##      （能抓到我在第 1 层里把子集定义写错的情况）。
##
##   3. **失效接线（源码护栏）**：field_works 的每个写入点都必须带 _field_works_changed()。
##      这是最容易漏、后果最隐蔽的一环，用源码文本计数守住。

var b: Node
var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run()


func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok:
		_pass += 1
	else:
		_fail += 1


## 优化前 cover_at 的工事部分（逐字照抄）。
func _ref_fort_protection(p: Vector3) -> float:
	var protection := 0.0
	for work in b.field_works:
		if work.kind in b.FORT_KINDS and b._flat_distance(p, work.pos) < 65:
			protection = maxf(protection, 0.65 if work.kind == "bunker" else 0.45)
	return protection


## 优化前 move_loop 的铁丝网减速部分（逐字照抄）。
func _ref_trench_speed(p: Vector3, speed: float) -> float:
	for work in b.field_works:
		if work.kind in b.TRENCH_KINDS and b._flat_distance(p, work.pos) < 45:
			speed *= 0.25
	return speed


## 优化后的铁丝网减速部分（与线上代码同形）。
func _new_trench_speed(p: Vector3, speed: float) -> float:
	for work in b._trench_works:
		var wpos: Vector3 = work.pos
		if absf(p.x - wpos.x) >= 45.0: continue
		if absf(p.z - wpos.z) >= 45.0: continue
		if b._flat_distance(p, wpos) < 45: speed *= 0.25
	return speed


func _run() -> void:
	b = load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	root.add_child(b)
	await create_timer(2).timeout
	# 合成夹具不能带 node 字段，而 _step_support 会在 ttl 到期时 queue_free(work.node)。
	# 停掉处理，保证场景自己的逻辑不会碰到我们塞进去的工事。
	b.set("paused", true)
	b.set_process(false)

	# ---- 合成一批覆盖所有类别的工事，位置刻意互相靠近以便制造多命中 ----
	var kinds := ["wire", "hedgehog", "sandbags", "trench", "bunker", "medical_cache", "fuel"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260923
	var injected := 0
	for i in 24:
		var kind: String = kinds[i % kinds.size()]
		var pos := Vector3(rng.randf_range(-120.0, 120.0), 30.0, rng.randf_range(-120.0, 120.0))
		b.field_works.append({"kind": kind, "pos": pos, "ttl": 600.0, "used": false})
		injected += 1
	b._field_works_changed()
	b._work_filters()
	_check(injected == 24, "注入 %d 个合成工事" % injected)
	_check(b.field_works.size() >= 24, "field_works 规模 %d" % b.field_works.size())

	# ---- 第 1 层：不变式（这才是等价性的真证明）----
	var expect_trench: Array = []
	var expect_fort: Array = []
	for work in b.field_works:
		if work.kind in b.TRENCH_KINDS: expect_trench.append(work)
		if work.kind in b.FORT_KINDS: expect_fort.append(work)

	_check(b._trench_works.size() == expect_trench.size(),
		"_trench_works 数量等于 kind in TRENCH_KINDS 的子集（%d vs %d）"
			% [b._trench_works.size(), expect_trench.size()])
	_check(b._fort_works.size() == expect_fort.size(),
		"_fort_works 数量等于 kind in FORT_KINDS 的子集（%d vs %d）"
			% [b._fort_works.size(), expect_fort.size()])

	var order_ok := true
	for i in expect_trench.size():
		if b._trench_works[i] != expect_trench[i]: order_ok = false
	for i in expect_fort.size():
		if b._fort_works[i] != expect_fort[i]: order_ok = false
	_check(order_ok, "两个子集逐元素相同且保持原顺序")

	_check(expect_trench.size() > 0 and expect_fort.size() > 0,
		"夹具同时覆盖铁丝网类（%d）与工事类（%d），否则不变式是空验证"
			% [expect_trench.size(), expect_fort.size()])

	# ---- 第 2 层：行为抽查 ----
	var trench_mismatch := 0
	var fort_mismatch := 0
	var probes := 0
	var px := -140.0
	while px <= 140.0:
		var pz := -140.0
		while pz <= 140.0:
			var p := Vector3(px, 30.0, pz)
			probes += 1
			if _new_trench_speed(p, 1.0) != _ref_trench_speed(p, 1.0): trench_mismatch += 1
			if b.cover_at(p) < _ref_fort_protection(p) - 1e-9: fort_mismatch += 1
			pz += 7.0
		px += 7.0
	_check(trench_mismatch == 0, "%d 个采样点的铁丝网减速系数逐一相同" % probes)
	_check(fort_mismatch == 0, "%d 个采样点的工事掩护下限全部满足（cover_at 未漏掉任何候选）" % probes)

	# ---- 失效行为：追加/移除后必须刷新 ----
	var probe := Vector3(0.0, 30.0, 0.0)
	var before := _new_trench_speed(probe, 1.0)
	b.field_works.append({"kind": "wire", "pos": Vector3(0.0, 30.0, 0.0), "ttl": 600.0, "used": false})
	b._field_works_changed()
	b._work_filters()
	_check(_new_trench_speed(probe, 1.0) < before, "追加铁丝网并使缓存失效后，减速立即生效")
	b._field_works_changed(); b.field_works.remove_at(b.field_works.size() - 1)
	b._work_filters()
	_check(_new_trench_speed(probe, 1.0) == before, "移除后减速回到原值")

	# ---- 第 3 层：源码护栏 ----
	var src := FileAccess.get_file_as_string("res://scripts/demo/regiment_battle.gd")
	var appends := src.count("field_works.append(")
	var guarded_appends := src.count("_field_works_changed(); field_works.append(")
	var removes := src.count("field_works.remove_at(")
	var guarded_removes := src.count("_field_works_changed(); field_works.remove_at(")
	_check(appends > 0 and appends == guarded_appends,
		"field_works.append 的每个写入点都接了失效通知（%d/%d）" % [guarded_appends, appends])
	_check(removes > 0 and removes == guarded_removes,
		"field_works.remove_at 的每个写入点都接了失效通知（%d/%d）" % [guarded_removes, removes])

	# ---- 收益量化：同进程交替 A/B ----
	# 机器上有 IDE/浏览器等 12 线程负载，跨进程整帧基准会漂 20~30%，
	# 所以只在同一进程内交替测两条实现、各取最好一轮，比值才可信。
	# 只用真实 field_works 里的工事做采样点，模拟"单位就在工事附近来回走"的最坏情形。
	var hot: Array[Vector3] = []
	for work in b.field_works:
		var wp: Vector3 = work.pos
		for k in 9:
			hot.append(Vector3(wp.x + float(k % 3) * 40.0, 30.0, wp.z + float(k / 3) * 40.0))
	var rounds := 6
	var new_best := INF
	var ref_best := INF
	# 两个累加器必须声明在循环**外**：循环内声明的话，循环结束后
	# 下面的 _check 会因作用域报 "Identifier not declared" 而整个脚本解析失败。
	var s_new := 1.0
	var s_ref := 1.0
	for r in rounds:
		s_new = 1.0
		var t0 := Time.get_ticks_usec()
		for i in hot.size():
			s_new = _new_trench_speed(hot[i], s_new)
		var t1 := Time.get_ticks_usec()
		if hot.size() > 0:
			new_best = minf(new_best, float(t1 - t0) / float(hot.size()) * 1000.0)

		s_ref = 1.0
		var t2 := Time.get_ticks_usec()
		for i in hot.size():
			s_ref = _ref_trench_speed(hot[i], s_ref)
		var t3 := Time.get_ticks_usec()
		if hot.size() > 0:
			ref_best = minf(ref_best, float(t3 - t2) / float(hot.size()) * 1000.0)

	_check(s_new == s_ref, "A/B 两条实现的减速累积结果一致（%s vs %s）" % [s_new, s_ref])
	print("WORK_FILTERS AB trench_speed new=%.0f ns  ref=%.0f ns  speedup=%.2fx  (candidates %d / all %d)"
		% [new_best, ref_best, ref_best / maxf(0.001, new_best), b._trench_works.size(), b.field_works.size()])

	print("WORK_FILTERS RESULT passed=%d failed=%d probes=%d" % [_pass, _fail, probes])
	quit()
