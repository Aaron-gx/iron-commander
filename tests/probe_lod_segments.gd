extends SceneTree

## LOD 主趟分段耗时探针：跑 N 趟 _update_soldier_lod，按累计微秒/趟数折算。
## 用法：godot --headless --path iron_commander --script res://tests/probe_lod_segments.gd

const SCENE := "res://scenes/demo/grand_battlefield_3d.tscn"
const PASSES := 30


func _initialize() -> void:
	_run()


func _run() -> void:
	var battle: Node3D = load(SCENE).instantiate()
	root.add_child(battle)
	var deadline := Time.get_ticks_msec() + 30000
	while not bool(battle.get("build_done")):
		if Time.get_ticks_msec() > deadline:
			print("PROBE build timeout")
			quit()
			return
		await process_frame
	var camera: Camera3D = battle.get_node("BattlefieldCamera")
	camera.set_process(false)
	camera.global_position = Vector3(-500.0, 850.0, 1100.0)
	battle.call("_update_soldier_lod")
	for i in PASSES:
		battle.call("_update_soldier_lod")
	var scan: float = float(battle.get("_lod_scan_us_total")) / 1000.0 / PASSES
	var present: float = float(battle.get("_lod_present_us_total")) / 1000.0 / PASSES
	var t0 := Time.get_ticks_usec()
	for i in PASSES:
		battle.call("_update_soldier_lod")
	var total: float = float(Time.get_ticks_usec() - t0) / 1000.0 / PASSES
	print("PROBE lod_per_pass total=%.2fms scan=%.2fms sort+grant+present=%.2fms passes=%d" % [
		total, scan, present, PASSES * 2])
	# 分片模式：连续调用 _update_soldier_lod(true)，记录单帧最大/平均耗时。
	var worst := 0.0
	var sum := 0.0
	var calls := 0
	var completed := 0
	while completed < 5:
		var t1 := Time.get_ticks_usec()
		battle.call("_update_soldier_lod", true)
		var dt_ms: float = float(Time.get_ticks_usec() - t1) / 1000.0
		worst = maxf(worst, dt_ms)
		sum += dt_ms
		calls += 1
		if int(battle.get("_lod_cursor")) == 0:
			completed += 1
	print("PROBE sliced_calls=%d avg=%.2fms worst=%.2fms" % [calls, sum / calls, worst])
	battle.queue_free()
	quit()
