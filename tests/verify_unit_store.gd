extends SceneTree

## 原生单位存储（SoA）的一致性 + 收益验证。
##
## 两件事必须同时成立：
##
## 1. **一致性**：存储与字典逐字段相等。
##    存储接管了 `alive / possessed / cooldown / reload_remaining / ammo / reserve` 的读取，
##    所以任何绕过存储的直接写入都会让原生扫描读到陈旧值 —— 而且**不报错、不崩溃**，
##    症状是"阵亡单位还能开火"这类最难查的退化。
##    人肉审计写入点不可靠（我正是靠它才敢动手，但它必须被验证），
##    所以这里让 `store_mismatch_count()` 在真实战场上跑一段，把漏掉的点变成数字。
##
## 2. **收益**：同进程 A/B（存储开 vs 关）测 `_step_weapons` 的真实耗时。
##    本机跨进程噪声达 2×，只有同进程对照能归因 —— 这是本项目反复吃过亏的地方。
##
## 用法：godot --headless --path iron_commander -s res://tests/verify_unit_store.gd

const SOAK_SECONDS := 5.0
const AB_SECONDS := 5.0

var b: Node
var store: Object
var _running := false
var passed := 0
var failed := 0


func _initialize() -> void:
	_running = true


func _process(_delta: float) -> bool:
	if _running:
		_running = false
		_run()
	return false


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS ", label)
	else:
		failed += 1
		print("FAIL ", label)


## 在给定开关下测 `_step_weapons` 的每步扫描耗时。
func _measure(use_store: bool, gating := true) -> float:
	b.set("use_native_store", use_store)
	b.set("use_weapon_tier_gating", gating)
	# 让开关生效并让存储重建/停用，再开始计时。
	await create_timer(1.0).timeout
	var scan0 := float(b.get("_wp_scan_us"))
	var steps0 := float(b.get("_sim_step_index"))
	await create_timer(AB_SECONDS).timeout
	var scan1 := float(b.get("_wp_scan_us"))
	var steps1 := float(b.get("_sim_step_index"))
	var steps := maxf(1.0, steps1 - steps0)
	return (scan1 - scan0) / steps / 1000.0


## 测 `combat + intelligence` 两项之和的每步耗时（按模拟步归一，因为两者都是按步计的）。
func _measure_scan(gating: bool) -> float:
	b.set("use_scan_tier_gating", gating)
	await create_timer(1.0).timeout
	var sums0: Dictionary = b.get("frame_cost_sums")
	var base := float(sums0.get("combat", 0.0)) + float(sums0.get("intelligence", 0.0))
	var steps0 := float(b.get("_sim_step_index"))
	await create_timer(AB_SECONDS).timeout
	var sums1: Dictionary = b.get("frame_cost_sums")
	var steps := maxf(1.0, float(b.get("_sim_step_index")) - steps0)
	return ((float(sums1.get("combat", 0.0)) + float(sums1.get("intelligence", 0.0))) - base) / steps


func _run() -> void:
	b = load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	root.add_child(b)
	b.set("paused", true)
	await create_timer(2).timeout
	b.call("select_all_sectors")

	# 让存储建立起来：首次武器扫描时惰性建立。
	b.set("paused", false)
	await create_timer(1.0).timeout

	store = b.get("_weapon_kernel")
	print("DIAG sim_step_index=", b.get("_sim_step_index"),
		" paused=", b.get("paused"),
		" headless_simulation=", b.get("headless_simulation"),
		" fixed_tick=", b.get("sim_fixed_tick"),
		" kernel_ready=", b.call("_weapon_kernel_ready"),
		" use_weapons=", b.get("use_native_weapons"))
	_check(store != null, "PerfKernels 已加载")
	if store == null:
		print("UNIT_STORE RESULT passed=%d failed=%d" % [passed, failed])
		quit()
		return

	_check(bool(store.call("store_ready")), "存储已建立并完成首次全量同步")
	_check(int(store.call("store_size")) == b.get("squads").size(),
		"存储容量与部队规模一致（%d）" % int(b.get("squads").size()))
	_check(bool(b.call("_store_active")), "武器扫描确实走存储路径")

	# ---- 一致性 soak：任何漏掉的写入点都会在这里现形 ----
	var worst := 0
	var samples := 0
	var deadline := Time.get_ticks_msec() + int(SOAK_SECONDS * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await create_timer(0.25).timeout
		worst = maxi(worst, int(store.call("store_mismatch_count")))
		samples += 1
	_check(worst == 0, "实跑 %d 秒 / %d 次采样内存储与字典零不一致（最坏 %d）"
		% [int(SOAK_SECONDS), samples, worst])

	# ---- 定向验证：阵亡路径必须同步 alive ----
	# 这是最危险的一处 —— 漏了会让阵亡单位继续开火，而在 soak 里未必碰得到
	# （要先有单位被打死）。所以这里直接打死一个来测。
	var squads: Array = b.get("squads")
	var victim := -1
	for id in squads.size():
		var u: Dictionary = squads[id]
		if u.alive and not u.get("possessed", false):
			victim = id
			break
	if victim >= 0:
		_check(bool(store.call("store_is_alive", victim)), "靶子单位在存储里为存活")
		b.call("_hit_unit", squads[victim], 1.0e9, 0.0)
		_check(not bool(squads[victim].alive), "靶子单位在字典里已阵亡")
		_check(not bool(store.call("store_is_alive", victim)),
			"阵亡后存储里的 alive 同步为 false（阵亡路径没漏）")
		_check(int(store.call("store_mismatch_count")) == 0, "阵亡后仍零不一致")
	else:
		_check(false, "找不到可用于阵亡测试的单位")

	# ---- 同进程 A/B ----
	#
	# **交替测量**：先各测一次的写法被负载漂移骗过一次 —— 后半段机器变慢，
	# 于是"字典侧"被高估到 3 倍，得出一个不可信的 3.43x。这里 ON/OFF/ON/OFF
	# 交替跑，取各自均值，把漂移摊到两侧。
	b.set("paused", false)
	var store_samples: Array[float] = []
	var dict_samples: Array[float] = []
	for round_index in 2:
		store_samples.append(await _measure(true))
		dict_samples.append(await _measure(false))
	var with_store := 0.0
	for sample in store_samples:
		with_store += sample
	with_store /= float(store_samples.size())
	var without_store := 0.0
	for sample in dict_samples:
		without_store += sample
	without_store /= float(dict_samples.size())

	# 校准：重新启用并确认真的切回了存储路径。
	b.set("use_native_store", true)
	await create_timer(0.5).timeout
	_check(bool(b.call("_store_active")), "A/B 结束后存储已重新接管扫描")
	print("BENCH store_samples_ms=%s" % str(store_samples))
	print("BENCH dict_samples_ms=%s" % str(dict_samples))
	print("BENCH store_scan_ms=%.3f dict_scan_ms=%.3f speedup=%.3fx saved_ms_per_step=%.3f"
		% [with_store, without_store, without_store / maxf(0.001, with_store),
			without_store - with_store])
	_check(with_store < without_store, "存储路径的扫描快于字典路径")

	# ---- 武器分级门控 ----
	#
	# 门控把移动端已有的分级模拟扩展到武器计时：远处 sleep 档单位只在自己那一趟推进
	# 冷却与装填，跳过的步用 divisor 倍 dt 补回，平均速率不变。
	#
	# 首先要证明**回退路径完全不启用** —— headless 训练与手工步进验收靠逐帧全量，
	# 一旦门控在那里生效，训练基线就会漂移，而这不会有任何报错。
	var gated_before := float(b.get("_wp_gated"))
	b.set("use_native_store", true)
	b.set("use_weapon_tier_gating", true)
	b.set("sim_lod_enabled", false)
	await create_timer(2.0).timeout
	_check(float(b.get("_wp_gated")) == gated_before,
		"关掉分级模拟后武器门控完全未启用（回退路径零漂移）")

	b.set("sim_lod_enabled", true)
	await create_timer(2.0).timeout
	var gated_delta := float(b.get("_wp_gated")) - gated_before
	_check(gated_delta > 0.0, "开启分级模拟后门控确实跳过了单位（%d 个）" % int(gated_delta))

	# 门控的收益：与存储 A/B 同样的交替测法。
	var gate_on_samples: Array[float] = []
	var gate_off_samples: Array[float] = []
	for round_index in 2:
		gate_on_samples.append(await _measure(true, true))
		gate_off_samples.append(await _measure(true, false))
	var gate_on := 0.0
	for sample in gate_on_samples:
		gate_on += sample
	gate_on /= float(gate_on_samples.size())
	var gate_off := 0.0
	for sample in gate_off_samples:
		gate_off += sample
	gate_off /= float(gate_off_samples.size())
	print("BENCH gate_on_samples_ms=%s" % str(gate_on_samples))
	print("BENCH gate_off_samples_ms=%s" % str(gate_off_samples))
	print("BENCH gate_on_ms=%.3f gate_off_ms=%.3f speedup=%.3fx"
		% [gate_on, gate_off, gate_off / maxf(0.001, gate_on)])
	_check(gate_on < gate_off, "分频门控后的武器扫描快于全频扫描")

	# ---- 按游标分片两趟的分频门控（combat / intelligence）----
	#
	# 这两趟本来就按游标分片（每步 132 / 128 个单位），成本却高达 2.8ms / 1.8ms 每帧 ——
	# 因为它们的钱花在**视线射线**上，不是逐单位计时器。门控省下的是"轮到被跳过的
	# 单位时不做索敌判定"。用两项之和的每步增量对比。
	var scan_on_samples: Array[float] = []
	var scan_off_samples: Array[float] = []
	for round_index in 2:
		scan_on_samples.append(await _measure_scan(true))
		scan_off_samples.append(await _measure_scan(false))
	var scan_on := 0.0
	for sample in scan_on_samples:
		scan_on += sample
	scan_on /= float(scan_on_samples.size())
	var scan_off := 0.0
	for sample in scan_off_samples:
		scan_off += sample
	scan_off /= float(scan_off_samples.size())
	print("BENCH scan_on_samples_ms=%s" % str(scan_on_samples))
	print("BENCH scan_off_samples_ms=%s" % str(scan_off_samples))
	print("BENCH scan_on_ms=%.3f scan_off_ms=%.3f speedup=%.3fx"
		% [scan_on, scan_off, scan_off / maxf(0.001, scan_on)])
	_check(scan_on < scan_off, "分频后的 combat+intelligence 扫描快于全频扫描")

	# 回退路径：该门控必须完全不启用，否则训练基线漂移且没有任何报错。
	#
	# 注意先把开关拨回来：上面最后一轮 A/B 采样把 `use_scan_tier_gating` 留在了 false，
	# 不恢复的话这里测的是"开关关着"，当然跳过 0 个 —— 我第一版就是这么写错的。
	b.set("use_scan_tier_gating", true)
	var scan_before := float(b.get("_scan_gated"))
	b.set("sim_lod_enabled", false)
	await create_timer(2.0).timeout
	_check(float(b.get("_scan_gated")) == scan_before,
		"关掉分级模拟后分片扫描门控完全未启用（回退路径零漂移）")
	b.set("sim_lod_enabled", true)
	await create_timer(2.0).timeout
	_check(float(b.get("_scan_gated")) > scan_before,
		"开启分级模拟后分片扫描确实跳过了单位（%d 个）"
		% int(float(b.get("_scan_gated")) - scan_before))

	print("UNIT_STORE RESULT passed=%d failed=%d" % [passed, failed])
	quit()
