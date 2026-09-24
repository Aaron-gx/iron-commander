extends SceneTree

## 空主循环基准：什么都不实例化，只测 headless 下 SceneTree 的每帧底噪。
##
## 为什么必须先测这个：bench_idle_floor.gd 测出"暂停模拟后 7.22ms/帧"，
## 我据此推断"引擎侧地板 6.65ms、占 60fps 预算的 40%"，并准备去砍节点数量。
## 但如果这个数其实是**测量方式自身**的代价（headless 主循环 + await process_frame
## 的调度延迟），那它就与场景内容无关，砍节点也换不回来 —— 那会是一次
## 建立在假地板上的架构决策。
##
## 判据：若空场景也跑出同一个量级，则 7.22ms 不是"引擎侧开销"而是"循环底噪"，
## 真实地板要低得多；若空场景能跑出几百上千 fps，则 7.22ms 确实是场景代价。

var b: Node


func _initialize() -> void:
	_run()


func _measure(label: String, seconds: float) -> void:
	var frames := 0
	var start := Time.get_ticks_usec()
	var elapsed := 0.0
	while elapsed < seconds:
		await process_frame
		elapsed = (Time.get_ticks_usec() - start) / 1000000.0
		frames += 1
	var fps := frames / maxf(0.001, elapsed)
	print("EMPTY %-16s frames=%d fps=%.1f frame_ms=%.3f" % [label, frames, fps, 1000.0 / fps])


func _run() -> void:
	# 1) 完全空：没有任何节点。
	await _measure("bare_scenetree", 6.0)

	# 2) 只挂一个空 Node3D，排除"有根节点"这一项的干扰。
	b = Node3D.new()
	root.add_child(b)
	await _measure("one_node3d", 6.0)

	# 3) 挂 5000 个空 Node3D —— 与战场上"每单位一个 node + 一个 model"的量级相当。
	#    如果这一档明显变慢，说明节点数确实是成本；如果不怎么变，地板就是循环底噪。
	for i in 5000:
		var n := Node3D.new()
		b.add_child(n)
	await _measure("5000_node3d", 6.0)

	print("EMPTY engine_max_fps=", Engine.max_fps, " physics_ticks=", Engine.physics_ticks_per_second,
		" physics_interp=", Engine.is_in_physics_frame())
	quit()
