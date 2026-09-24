extends SceneTree

## 量出"在场景树里的节点数量"对整帧的贡献。
##
## 动机：`frame_total` 已经把战斗脚本的 `_process` 完全归位（各分项之和 ≈ frame_total），
## 而整帧比它高出约 9ms。同一轮基准打印出 **node_count=18628 / objects=30357** ——
## 2532 个单位平均摊到 7 个节点，而 `time_physics_ms` 只有 0.09。
## 若那 9ms 主要是场景树的逐节点开销（约 0.5us/节点/帧），那么"减少在树节点"就是
## 当前唯一没被碰过、且与脚本优化正交的大块。
##
## 做法：**同一进程内前后对照**。先测基线，再把非全频（远处）单位的 node 从场景树摘掉
## （其子节点随之下树），再测一段。跨进程噪声在本项目里达 2×，单看帧率分不清改动有没有用，
## 所以必须同进程比。
##
## 这只是一次性测量脚本：摘节点会破坏表现层（LOD/impostor 逻辑假定节点在树上），跑完即退出。

const PHASE_SECONDS := 6.0

## 按渲染帧计的阶段。
const PER_FRAME := ["frame_total", "view_sync", "lod", "effects"]

## 按模拟步计的阶段。
const PER_STEP := ["move_loop", "weapons", "routes", "traffic", "combat"]

var b: Node
var _running := false


func _initialize() -> void:
	_running = true


func _process(_delta: float) -> bool:
	if _running:
		_running = false
		_run()
	return false


## 逐阶段增量，而不是只给一个总数。
##
## 因为"摘节点"这一段反而变慢了 —— 只看总数无法判断是**引擎侧的逐节点开销**变了，
## 还是**表现层脚本**被触发了额外工作（例如 impostor 反复重建）。这两者的结论完全相反：
## 前者说明"减少在树节点"是净收益，后者说明"直接摘"这条实现路子走不通。
##
## 注意单位：`frame_total`/`view_sync`/`lod` 是按渲染帧计的，`move_loop`/`weapons`/
## `routes`/`traffic` 是按**模拟步**计的，所以分别除以帧数与步数，不能混。
func _phase(label: String) -> void:
	var sums0: Dictionary = b.get("frame_cost_sums")
	var base := {}
	for key in PER_FRAME + PER_STEP:
		base[key] = float(sums0.get(key, 0.0))
	var steps0 := float(b.get("_sim_step_index"))

	var start := Time.get_ticks_usec()
	var frames := 0
	var elapsed := 0.0
	while elapsed < PHASE_SECONDS:
		await process_frame
		elapsed = (Time.get_ticks_usec() - start) / 1000000.0
		frames += 1

	var sums1: Dictionary = b.get("frame_cost_sums")
	var fdiv := maxf(1.0, float(frames))
	var sdiv := maxf(1.0, float(b.get("_sim_step_index")) - steps0)
	var parts := "frame_total=%.2f" % ((float(sums1.get("frame_total", 0.0)) - base["frame_total"]) / fdiv)
	for key in PER_FRAME:
		if key == "frame_total":
			continue
		parts += " %s=%.2f" % [key, (float(sums1.get(key, 0.0)) - base[key]) / fdiv]
	for key in PER_STEP:
		parts += " %s/step=%.2f" % [key, (float(sums1.get(key, 0.0)) - base[key]) / sdiv]
	print("NODE_COST %s frames=%d steps=%d fps=%.2f frame_ms=%.2f nodes=%d | %s"
		% [label, frames, int(sdiv), frames / maxf(0.001, elapsed),
			1000.0 * elapsed / fdiv, get_node_count(), parts])


func _run() -> void:
	b = load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	root.add_child(b)
	b.set("paused", true)
	await create_timer(2).timeout
	b.call("select_all_sectors")

	# const 不是属性，必须走常量表。
	var consts: Dictionary = b.get_script().get_script_constant_map()
	var divisors: Dictionary = consts["SIM_TIER_DIVISOR"]

	b.set("paused", false)
	await _phase("baseline")

	# 摘掉非全频（远处）单位的节点。它们本来就在屏幕上只有几个像素。
	var squads: Array = b.get("squads")
	var detached := 0
	for id in squads.size():
		var u: Dictionary = squads[id]
		var divisor := int(divisors.get(int(u.get("sim_tier", 0)), 1))
		if divisor <= 1:
			continue
		var node = u.get("node")
		if node is Node and (node as Node).get_parent() != null:
			(node as Node).get_parent().remove_child(node)
			detached += 1
	print("NODE_COST detached=%d nodes_now=%d" % [detached, get_node_count()])

	await _phase("detached")

	# 再摘一层：把剩下的单位节点也摘掉，得到"零单位节点"的上界。
	var detached2 := 0
	for id in squads.size():
		var u: Dictionary = squads[id]
		var node = u.get("node")
		if node is Node and (node as Node).get_parent() != null:
			(node as Node).get_parent().remove_child(node)
			detached2 += 1
	print("NODE_COST detached_all=%d nodes_now=%d" % [detached2, get_node_count()])

	await _phase("detached_all")
	print("NODE_COST done")
	quit()
