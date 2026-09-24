extends SceneTree

## **SoA 改造的决定性数字**：把全部热点字段原生读一遍要多少毫秒。
##
## 为什么先测这个再动手：SoA 存储的全部价值取决于**同步能不能便宜**。
## 现有代码每步对每个单位约做 46 次字段读写（分散在 move 前导扫描、guard_ok、
## weapons 扫描、combat、AI 各趟），实测约 29ms/步。如果要引入原生扁平存储，
## 就必须回答：**"把字典里的热点字段读进原生数组"这一趟本身值多少？**
##
##   · 若 ≪ 29ms —— 那么"每步同步一次 + 原生消费"就有成立空间；
##   · 若 ≈ 29ms —— 那么"影子存储"永远不划算，唯一出路是**连写入方一起迁移**
##     （AI/战斗/武器/移动全部改写为写原生数组），那是完全不同量级的工程。
##
## 猜错这一步的代价是一整个重构，所以先量。
##
## 用法：godot --headless --path iron_commander -s res://tests/measure_soa_sync.gd

const REPEATS := 15

## 与原生 HotKeys 一一对应（22 项）。顺序无关，集合必须一致。
const BOOL_FIELDS := ["alive", "possessed", "bombard", "resting", "moved", "hold", "march",
	"ai_retreat", "detailed_ready"]
const NUM_FIELDS := {
	"sim_tier": 0.0,
	"cooldown": 0.0,
	"reload_remaining": 0.0,
	"target": -1.0,
	"building": -1.0,
	"waypoint": 0.0,
	"defend_pause": 0.0,
	"suppression": 0.0,
	"fuel": 100.0,
	"formation_pace": 1.0,
}
const TYPE_FIELDS := ["kind", "state", "stance"]

## 按步计的阶段，用来给出"现有每步总成本"这个对照量。
const PER_STEP_STAGES := ["support", "routes", "traffic", "move_loop", "combat", "weapons",
	"intelligence", "slow_tick", "command_ai"]

var b: Node
var _running := false


func _initialize() -> void:
	_running = true


func _process(_delta: float) -> bool:
	if _running:
		_running = false
		_run()
	return false


## 与原生 probe_field_pass 完全同构的 GDScript 对照趟。
## 折法必须一致，否则校验和对不上就说明我比错了东西。
func _gd_pass(squads: Array) -> float:
	var total := 0.0
	for id in squads.size():
		var u: Dictionary = squads[id]
		var acc := 0.0
		for key in BOOL_FIELDS:
			acc += 1.0 if u.get(key, false) else 0.0
		for key in NUM_FIELDS:
			acc += float(u.get(key, NUM_FIELDS[key]))
		for key in TYPE_FIELDS:
			acc += float(typeof(u.get(key, null)))
		total += acc
	return total


func _run() -> void:
	b = load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	root.add_child(b)
	b.set("paused", true)
	await create_timer(2).timeout
	b.call("select_all_sectors")
	# 跑一段再测：起点几乎所有单位都在途，字段的取值分布与实战中段差别很大。
	b.set("paused", false)
	await create_timer(5).timeout
	b.set("paused", true)

	var squads: Array = b.get("squads")
	if not ClassDB.class_exists("PerfKernels"):
		print("SOA_PROBE FAIL: PerfKernels 不可用")
		quit()
		return
	var kernel: Object = ClassDB.instantiate("PerfKernels")

	var field_count: int = BOOL_FIELDS.size() + NUM_FIELDS.size() + TYPE_FIELDS.size()
	print("SOA_PROBE units=", squads.size(), " fields_per_unit=", field_count)

	# ---- 正确性：两侧校验和必须逐位相同 ----
	var native_result: Dictionary = kernel.call("probe_field_pass", squads)
	var native_sum := float(native_result["checksum"])
	var gd_sum := _gd_pass(squads)
	print("SOA_PROBE native_reads=", native_result["reads"],
		" native_units=", native_result["units"])
	print("SOA_PROBE native_checksum=%.6f" % native_sum)
	print("SOA_PROBE gd_checksum=%.6f" % gd_sum)
	print("SOA_PROBE checksum_match=", absf(native_sum - gd_sum) < 1e-6,
		" delta=%.9f" % (native_sum - gd_sum))

	# ---- 原生一趟的代价 ----
	var native_us := 0
	for rep in REPEATS:
		var t0 := Time.get_ticks_usec()
		var r: Dictionary = kernel.call("probe_field_pass", squads)
		native_us += Time.get_ticks_usec() - t0
		if float(r["checksum"]) == -1.0:
			print("")
	var native_ms := float(native_us) / float(REPEATS) / 1000.0
	print("SOA_PROBE native_pass_avg_ms=%.3f" % native_ms)

	# ---- GDScript 对照趟的代价 ----
	var gd_us := 0
	for rep in REPEATS:
		var t0 := Time.get_ticks_usec()
		var s := _gd_pass(squads)
		gd_us += Time.get_ticks_usec() - t0
		if s == -1.0:
			print("")
	var gd_ms := float(gd_us) / float(REPEATS) / 1000.0
	print("SOA_PROBE gd_pass_avg_ms=%.3f" % gd_ms)

	var reads := float(squads.size()) * float(field_count)
	print("SOA_PROBE native_ns_per_read=%.1f" % (native_ms * 1e6 / maxf(1.0, reads)))
	print("SOA_PROBE gd_ns_per_read=%.1f" % (gd_ms * 1e6 / maxf(1.0, reads)))

	# ---- 对照量：现有每步全部阶段的合计 ----
	var steps := maxf(1.0, float(b.get("_sim_step_index")))
	var sums: Dictionary = b.get("frame_cost_sums")
	var step_total := 0.0
	for key in PER_STEP_STAGES:
		# `_record_cost` 里 `cost:=(now-start)/1000.0`，所以累加和**本身就是毫秒**。
		# 这里再除一次 1000 会让对照量差一千倍 —— 我第一版就犯了，差点据此得出错误结论。
		step_total += float(sums.get(key, 0.0)) / steps
	print("SOA_PROBE sim_steps=%d sim_step_total_ms=%.3f" % [int(steps), step_total])
	print("SOA_PROBE ratio_native_vs_sim=%.3f" % (native_ms / maxf(0.001, step_total)))
	print("SOA_PROBE verdict=", "SYNC_VIABLE" if native_ms < step_total * 0.35 else "SYNC_TOO_EXPENSIVE")
	print("SOA_PROBE done")
	quit()
