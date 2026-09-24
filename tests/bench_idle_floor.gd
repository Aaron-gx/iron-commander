extends SceneTree

## 测量"非模拟地板"：暂停模拟后每帧仍然要花的 CPU。
##
## 为什么这个数最要紧：整帧 = 非模拟地板 + 模拟步 × 每帧步数。
## 目标 16.7ms 能不能达到，取决于地板留了多少余量 —— 地板 6ms 和 12ms，
## 是两条完全不同的优化路线（削表现层 vs 削模拟）。
##
## 做法：构建场景后把 paused 置真。_process 里模拟段被 `if not paused` 整体跳过，
## 而 lod / HUD / view_sync / 场景节点处理照常运行 —— 正好是地板该包含的东西。
##
## 注意：这个数是**下界**。真实运行时相机在动，LOD 与表现层的工作量会更大；
## 而且渲染与 GPU 完全不在这里面（headless）。

var b: Node


func _initialize() -> void:
	_run()


func _run() -> void:
	b = load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	root.add_child(b)
	b.set("paused", true)
	await create_timer(3).timeout
	b.set("paused", true)
	b.call("select_all_sectors")

	print("IDLE units=", b.get("squads").size())
	print("IDLE sim_step_index_before=", b.get("_sim_step_index"))

	var frames := 0
	var start := Time.get_ticks_usec()
	var elapsed := 0.0
	while elapsed < 10.0:
		await process_frame
		elapsed = (Time.get_ticks_usec() - start) / 1000000.0
		frames += 1

	var fps := frames / maxf(0.001, elapsed)
	var frame_ms := 1000.0 / fps
	print("IDLE frames=%d wall=%.3f fps=%.2f frame_ms=%.2f" % [frames, elapsed, fps, frame_ms])
	print("IDLE sim_step_index_after=", b.get("_sim_step_index"), " (必须与 before 相同，否则模拟没被真正暂停)")

	var sums: Dictionary = b.get("frame_cost_sums")
	var n := maxf(1.0, float(frames))
	for key in ["lod", "hud", "view_sync"]:
		print("IDLE %s_avg_ms=%.3f" % [key, float(sums.get(key, 0.0)) / n])
	var accounted := 0.0
	for key in sums.keys():
		accounted += float(sums[key]) / n
	print("IDLE accounted_avg_ms=%.3f  unaccounted(frame-accounted)=%.3f" % [accounted, frame_ms - accounted])

	b.queue_free()
	quit()
