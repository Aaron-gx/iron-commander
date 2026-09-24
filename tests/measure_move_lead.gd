extends SceneTree

## 量出 `_move_units` **前导扫描**的真实代价。
##
## 为什么要单独量这一项：`move_loop` 是整帧最大单项（发行版实测 10.59ms），而它内部
## 已经拆了 `_mv_guard_us` / `_mv_speed_us` / `_mv_sep_us` / `_mv_clear_us` / `_mv_write_us`
## 五把小计时器 —— 唯独**循环最开头的逐单位筛查没有计时**。那段筛查对全部 2532 个单位
## 做 `alive / possessed / sim_tier / kind / waypoint / path / detailed_ready /
## model.visible / defend_pause / queue`（外加已到达单位的 `state in ARRIVED_STATES`
## 线性搜索），只为得出"这一步它什么都不用做"。
##
## 这个数字直接决定下一步值不值得做：如果它只有 1~2ms，"把前导扫描原生化"就是白做工；
## 如果占 6~8ms，那它是整帧里最大且最集中、也最容易原生化的一块。
##
## 做法：在**真实战场、真实单位状态**上跑一遍合成前导扫描，重复 REPEATS 次取均值。
## 分两个版本测量，因为原循环里既有读也有写：
##   · read_only   —— 只读，完全不动状态
##   · with_write  —— 额外做一次 `u.<probe> = defense`，对应原循环里那次 `u.defend_pause=`
## 两者之差就是"每单位一次 Dictionary 写入"的价格。

const REPEATS := 12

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

	# const 不是属性，`b.get("SIM_TIER_DIVISOR")` 会拿到 null；必须走常量表。
	var consts: Dictionary = b.get_script().get_script_constant_map()
	var divisors: Dictionary = consts["SIM_TIER_DIVISOR"]
	var arrived: Array = consts["ARRIVED_STATES"]

	# 让模拟真的跑一段再测：在起点几乎所有单位都在途，闸门形状会失真。
	b.set("paused", false)
	await create_timer(5).timeout
	b.set("paused", true)

	var squads: Array = b.get("squads")
	var total := squads.size()
	var step_index: int = int(b.get("_sim_step_index"))
	print("MOVE_LEAD units=", total, " step_index=", step_index)
	print("MOVE_LEAD sim_tiers=", b.get("_sim_tier_counts"))

	# ---- 闸门漏斗：每一级各放行多少单位 ----
	var g_alive := 0
	var g_divisor := 0
	var g_plane := 0
	var g_arrived := 0
	var g_mover := 0
	for id in total:
		var u: Dictionary = squads[id]
		if not u.alive or u.get("possessed",false): continue
		g_alive += 1
		var divisor := int(divisors.get(int(u.get("sim_tier",0)),1))
		if divisor > 1 and step_index % divisor != 0: continue
		g_divisor += 1
		if u.kind == "attack_plane": g_plane += 1; continue
		var waypoint: int = u.waypoint
		var path: PackedVector3Array = u.path
		var detailed: bool = u.detailed_ready and u.model.visible
		if waypoint >= path.size() and u.queue.is_empty() and not detailed:
			g_arrived += 1
			continue
		g_mover += 1
	print("MOVE_LEAD gate_alive=", g_alive, " gate_divisor=", g_divisor,
		" gate_plane=", g_plane, " gate_arrived=", g_arrived, " movers=", g_mover)

	# ---- 合成前导扫描：只读 ----
	var rd_us := 0
	for rep in REPEATS:
		var t0 := Time.get_ticks_usec()
		var sink := 0
		for id in total:
			var u: Dictionary = squads[id]
			if not u.alive or u.get("possessed",false): continue
			var divisor := int(divisors.get(int(u.get("sim_tier",0)),1))
			if divisor > 1 and step_index % divisor != 0: continue
			var kind: String = u.kind
			var waypoint: int = u.waypoint
			var path: PackedVector3Array = u.path
			var detailed: bool = u.detailed_ready and u.model.visible
			var defense := maxf(0,float(u.get("defend_pause",0)))
			var queue: Array = u.queue
			var state: String = u.state
			var hit := 0
			if waypoint >= path.size() and queue.is_empty() and not detailed:
				hit = int(state in arrived) + int(u.get("ai_retreat",false))
			sink += kind.length() + waypoint + path.size() + int(detailed) + int(defense) + hit
		rd_us += Time.get_ticks_usec() - t0
		if sink == -1: print("")
	print("MOVE_LEAD scan_readonly_avg_ms=", float(rd_us) / float(REPEATS) / 1000.0)

	# ---- 合成前导扫描：只读 + 每单位一次写入 ----
	# 用固定键名反复覆盖，避免字典增长改变后续测量（键哈希成本与真实的一模一样）。
	var wr_us := 0
	for rep in REPEATS:
		var t0 := Time.get_ticks_usec()
		var sink := 0
		for id in total:
			var u: Dictionary = squads[id]
			if not u.alive or u.get("possessed",false): continue
			var divisor := int(divisors.get(int(u.get("sim_tier",0)),1))
			if divisor > 1 and step_index % divisor != 0: continue
			var kind: String = u.kind
			var waypoint: int = u.waypoint
			var path: PackedVector3Array = u.path
			var detailed: bool = u.detailed_ready and u.model.visible
			var defense := maxf(0,float(u.get("defend_pause",0)))
			var queue: Array = u.queue
			u["__lead_probe"] = defense
			var hit := 0
			if waypoint >= path.size() and queue.is_empty() and not detailed:
				hit = 1
			sink += kind.length() + waypoint + path.size() + int(detailed) + int(defense) + hit
		wr_us += Time.get_ticks_usec() - t0
		if sink == -1: print("")
	print("MOVE_LEAD scan_with_write_avg_ms=", float(wr_us) / float(REPEATS) / 1000.0)

	# ---- 与真实分项对照 ----
	var steps := maxf(1.0, float(step_index))
	var sums: Dictionary = b.get("frame_cost_sums")
	print("MOVE_LEAD real_move_loop_avg_ms=", float(sums.get("move_loop",0.0)) / steps)
	for probe in ["_mv_guard_us", "_mv_speed_us", "_mv_sep_us", "_mv_clear_us", "_mv_write_us"]:
		print("MOVE_LEAD real", probe, "_avg_ms=", float(b.get(probe)) / steps / 1000.0)
	print("MOVE_LEAD done")
	quit()
