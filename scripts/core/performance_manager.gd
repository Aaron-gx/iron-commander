extends Node

## 全局渲染性能管理器（Autoload 单例）。
## 职责：
##   1. 瓶颈感知的帧率闭环 —— 先判断这一帧是被 CPU 还是被 GPU 拖住的，
##      再决定往哪一侧加/减预算。逻辑瓶颈时降分辨率毫无意义（画面白糊，帧率不动），
##      该收的是"可视距离"；GPU 瓶颈时分辨率与后处理才是正确的旋钮。
##   2. 画质档位（低/中/高）—— 集中管理渲染缩放、MSAA、网格 LOD 阈值、后处理、阴影预算。
##   3. 远景保真度（Distant Fidelity）—— 用一个统一的"可视距离系数"缩放所有
##      距离型开销：网格 LOD 阈值、几何剔除距离、粒子可见距离、太阳阴影距离。
##      原则：玩家看不见的东西不该花钱。这是大战场 RTS 在低端 GPU 上跑几千单位的关键。
##   4. 事件广播 —— 档位/缩放/可视距离变更时通知场景。
## 不承载任何玩法逻辑。
##
## 落地依据（本地实测 + 公开资料）：
##   · Supreme Commander 以 sim/render 解耦 + 战略缩放 + 保真度档位，
##     在 2007 年的入门卡上支撑"每方上千单位"；其中"拉远即降细节"正是本文件的
##     view_distance 思路。
##   · Godot 的 Mesh LOD（root.mesh_lod_threshold）、Visibility ranges(HLOD)、
##     DirectionalLight3D.directional_shadow_max_distance 都是运行时可改且立即生效的。
##
## 注意（踩过的坑）：ProjectSettings.set_setting() 在运行时**不生效**，
## 引擎只在启动时读取一次渲染配置。因此阴影图尺寸这类参数只能靠重启切换，
## 真正能立即生效的是节点属性，本文件只调度节点属性。

## 画质档位枚举。
enum Quality { LOW, MEDIUM, HIGH }

## 诊断覆盖层脚本。延迟到调用时才实例化，避免无谓的节点创建。
const PERF_OVERLAY_SCRIPT := preload("res://scripts/core/perf_overlay.gd")

## 帧率目标（FPS）。低于 DYNAMIC_MIN 会降预算，高于目标 10% 会逐步恢复。
const TARGET_FPS := 60.0
const DYNAMIC_MIN := 50.0

## 动态分辨率的缩放范围（view scaling_3d_scale）。
## 清晰度地板从 0.55 抬到 0.85：0.55~0.7 这一档在 1080P 上已经肉眼可见地糊，
## 而它换来的帧率收益只在 GPU 瓶颈时成立（逻辑瓶颈下分辨率降了、帧率不动）。
## 现在动态调节最多退到 0.85，并且逻辑瓶颈侧根本不会再碰这个旋钮。
const SCALE_MIN := 0.85
const SCALE_MAX := 1.0
const SCALE_STEP := 0.05

## 可视距离系数的调整步长与硬边界。
const VIEW_STEP := 0.05
const VIEW_MIN := 0.35
const VIEW_MAX := 1.0

## 调节节流：每 0.5s 采样一次帧率，避免每帧抖动。
const SAMPLE_INTERVAL := 0.5

## CPU 时间占整帧时间的比例超过该值，判定为逻辑瓶颈。
const CPU_BOUND_RATIO := 0.6

## 各档位的可视距离系数。LOW 只保证近处清晰，远处直接不画。
const VIEW_DISTANCE := {
	Quality.LOW: 0.5,
	Quality.MEDIUM: 0.75,
	Quality.HIGH: 1.0,
}

## 各档位的基准网格 LOD 阈值（1.0 = 感知无损，越大越早切低模）。
## 动态调节时以本表为锚点按视距比例缩放，保证"同一档位 + 同一视距"永远得到同一个值。
const LOD_THRESHOLD := {
	Quality.LOW: 6.0,
	Quality.MEDIUM: 3.0,
	Quality.HIGH: 1.0,
}

## 画质档位变更时发出，参数为档位枚举。
signal quality_changed(level: Quality)

## 渲染缩放变更时发出，参数为当前 scaling_3d_scale。
signal scale_changed(scale: float)

## 可视距离系数变更时发出。场景据此重设自己的剔除距离与阴影距离。
signal view_distance_changed(view_distance: float)

var _quality := Quality.HIGH
var _dynamic_enabled := true
var _scale := 1.0
var _view_distance := 1.0
var _mesh_lod_threshold := 1.0
var _sample_timer := 0.0
var _fps_accum := 0.0
var _fps_count := 0

## 上一次采样的判定结果，供 HUD / 诊断面板读取。
var _cpu_bound := false
var _last_cpu_ms := 0.0
var _last_frame_ms := 0.0

## 场景注册进来的环境资源（用于后处理降级）。可为 null。
var _env: Environment = null


## 发行版基准模式：`iron_commander.exe --headless -- --bench`
##
## **为什么需要这个入口**：导出产物**不处理 `--script`**。这不是猜测，是三个用例
## 加一个对照组实测出来的：
##   · 对照 `--headless --quit-after 30` → 3 秒正常退出并打印 banner（stdout、PCK、
##     主循环都正常）；
##   · `--script res://tests/verify_native_kernels.gd` → 无输出、不退出；
##   · `--script res://tests/verify_native_kernels.gdc` → 同样（排除"二进制令牌导致
##     找不到脚本"这个假设）；
##   · `--script res://scripts/core/performance_manager.gd`（**必然已打包**的 autoload）
##     → 同样无输出。若 `--script` 被识别，指向一个普通 Node 脚本必然抛出
##     "不是 MainLoop"之类的可见错误，却连一行都没有（排除"tests/ 没进 PCK"）。
##
## 于是 release 上限一直测不到。用户参数是导出产物里**可靠**的入口：Godot 自己不认识
## `--` 之后的参数，原样交给游戏，因此不受上述解析问题影响。
##
## 只在带 `--bench` 时生效；正常运行完全不经过这里。
const RELEASE_BENCH_SCENE := "res://scenes/demo/grand_battlefield_3d.tscn"
const RELEASE_BENCH_SECONDS := 15.0


func _ready() -> void:
	process_priority = -100
	_apply_quality(_quality)
	if OS.get_cmdline_user_args().has("--bench"):
		_run_release_bench()


## 与 tests/cpu_bench_render_upgrade.gd 同口径，但跑在**导出产物**里。
## 结果同时打印到 stdout 与写进 user:// —— 导出的 GUI 程序 stdout 可能被重定向或缓冲，
## 落盘一份才不会"什么都没拿到"。
func _run_release_bench() -> void:
	_bench_lines.clear()
	# 把真实收到的参数打出来：上一轮 A/B 里我传了 `--no-native` 却打印出 native_disabled=0，
	# 说明参数根本没送到（Start-Process 的参数拼接或 Godot 的 `--` 解析有一处不对）。
	# 不看到原始值就无法判断那一组对照是否有效 —— 而无效的对照比没有对照更误导。
	_bench_emit("RELEASE_BENCH user_args=%s" % str(OS.get_cmdline_user_args()))
	_bench_emit("RELEASE_BENCH user_dir=%s" % OS.get_user_data_dir())

	# 基准期间关掉动态画质调节，否则闭环会在测量中途改预算，数字就不是同一个配置下的。
	_dynamic_enabled = false

	await get_tree().process_frame
	var battle: Node = load(RELEASE_BENCH_SCENE).instantiate()
	get_tree().root.add_child(battle)
	battle.set("paused", true)
	# 分帧构建需要时间：地形网格、导航、掩体都要就绪，否则测的是半成品。
	await get_tree().create_timer(3.0).timeout
	battle.call("select_all_sectors")
	_bench_emit("RELEASE_BENCH units=%d" % int(battle.get("squads").size()))
	_bench_emit("RELEASE_BENCH terrain_grid=%d" % (battle.get("_terrain_grid") as PackedFloat32Array).size())

	# `--no-native` 是排查开关：`unpausing_sim` 之后整段静默、连 120 帧的进度点都不出现，
	# 说明卡死在**第一个模拟步**里；而编辑器 debug 版从不发生这种事 —— 高度可疑是原生内核
	# 在 release 优化下的问题。把两个内核都关掉再跑一次，就能一刀切开"是不是原生"。
	if OS.get_cmdline_user_args().has("--no-native"):
		battle.set("use_native_weapons", false)
		var t: Object = battle.get("tactics")
		if t != null:
			t.set("use_native_traffic", false)
		_bench_emit("RELEASE_BENCH native_disabled=1")
	else:
		_bench_emit("RELEASE_BENCH native_disabled=0")

	_bench_emit("RELEASE_BENCH unpausing_sim")
	battle.set("paused", false)
	var start := Time.get_ticks_usec()
	var frames := 0
	var elapsed := 0.0
	while elapsed < RELEASE_BENCH_SECONDS:
		await get_tree().process_frame
		elapsed = (Time.get_ticks_usec() - start) / 1000000.0
		frames += 1
		# 每 120 帧打一次进度：上一次运行在 `terrain_grid` 之后整段静默消失，
		# 而连 stderr 都没有后续 —— 那是进程级终止（崩溃）的特征，不是逻辑走完。
		# 最后一个进度点能区分"一开模拟就崩"与"跑一会儿才崩"。
		if frames % 120 == 0:
			_bench_emit("RELEASE_BENCH progress t=%.1f frames=%d" % [elapsed, frames])
	_bench_emit("RELEASE_BENCH loop_done frames=%d" % frames)

	var denom := maxf(1.0, float(frames))
	_bench_emit("RELEASE_BENCH frames=%d wall=%.3f max_fps=%.2f frame_ms=%.2f"
		% [frames, elapsed, frames / maxf(0.001, elapsed), 1000.0 * elapsed / denom])
	_bench_emit("RELEASE_BENCH sim_step_index=%d sim_elapsed=%.2f"
		% [int(battle.get("_sim_step_index")), float(battle.get("elapsed"))])
	_bench_emit("RELEASE_BENCH sim_tiers=%s" % str(battle.get("_sim_tier_counts")))

	var sums: Dictionary = battle.get("frame_cost_sums")
	var accounted := 0.0
	for key in sums.keys():
		accounted += float(sums[key]) / denom
	# 注意 accounted 会把 traffic 与 move_loop 同时算进 movement，故比实际略高（与 bench 同口径）。
	for key in ["traffic", "move_loop", "weapons", "routes", "view_sync", "lod", "hud",
			"combat", "intelligence", "slow_tick", "command_ai"]:
		_bench_emit("RELEASE_BENCH %s_avg_ms=%.3f" % [key, float(sums.get(key, 0.0)) / denom])
	_bench_emit("RELEASE_BENCH accounted_sum_avg_ms=%.3f" % accounted)

	var tactics: Node = battle.get("tactics")
	_bench_emit("RELEASE_BENCH native_traffic=%s native_weapons=%s" % [
		str(tactics != null and tactics.get("_native") != null),
		str(battle.get("_weapon_kernel") != null)])
	_bench_emit("RELEASE_BENCH bench_done=1")

	var out := FileAccess.open("user://release_bench.txt", FileAccess.WRITE)
	if out != null:
		out.store_string("\n".join(_bench_lines))
		out.close()
		print("RELEASE_BENCH written_to=user://release_bench.txt")

	# 留几帧给 stdout 缓冲，再退出。
	for i in 3:
		await get_tree().process_frame
	get_tree().quit()


func _process(delta: float) -> void:
	if not _dynamic_enabled:
		return
	_sample_timer += delta
	_fps_accum += delta
	_fps_count += 1
	if _sample_timer >= SAMPLE_INTERVAL:
		_sample_timer = 0.0
		_adapt()


## 采样一次，判断瓶颈侧，然后只调对症的旋钮。
## CPU 占比高 ⇒ 逻辑瓶颈：降分辨率救不了帧率，改为收窄可视距离。
## CPU 占比低 ⇒ GPU 瓶颈：分辨率、后处理才是该动的地方。
func _adapt() -> void:
	if _fps_count <= 0:
		return
	var fps := float(_fps_count) / maxf(0.0001, _fps_accum)
	_fps_accum = 0.0
	_fps_count = 0
	if fps <= 0.0:
		return
	_last_frame_ms = 1000.0 / fps
	_last_cpu_ms = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	_cpu_bound = _last_cpu_ms >= _last_frame_ms * CPU_BOUND_RATIO
	if fps < DYNAMIC_MIN:
		if _cpu_bound:
			# 逻辑瓶颈：降分辨率换不来帧率（画面变糊、帧率纹丝不动），只收视距。
			# 视距收到下限就到此为止 —— 绝不越过瓶颈侧去动分辨率这个错误的旋钮。
			if _view_distance > VIEW_MIN:
				_set_view_distance(_view_distance - VIEW_STEP)
		else:
			# GPU 瓶颈：分辨率才是正确的旋钮。
			_set_scale(maxf(SCALE_MIN, _scale - SCALE_STEP))
	elif fps > TARGET_FPS * 1.1:
		# 有余量：先把分辨率还回去，再加视距。
		if _scale < SCALE_MAX - 0.0001:
			_set_scale(minf(SCALE_MAX, _scale + SCALE_STEP))
		elif _view_distance < VIEW_MAX - 0.0001:
			_set_view_distance(minf(VIEW_MAX, _view_distance + VIEW_STEP))


## 开启/关闭动态调度。关闭后会回到当前画质档位的固定预算（不再自动加加减减）。
func set_dynamic_enabled(enabled: bool) -> void:
	_dynamic_enabled = enabled
	if not enabled:
		_set_scale(_base_scale())
		_set_view_distance(float(VIEW_DISTANCE[_quality]))


func is_dynamic_enabled() -> bool:
	return _dynamic_enabled


func set_quality(level: Quality) -> void:
	if level == _quality:
		return
	_apply_quality(level)


func get_quality() -> Quality:
	return _quality


func get_scale() -> float:
	return _scale


## 当前可视距离系数（0.35 ~ 1.0）。场景用它缩放自己的剔除与 LOD 距离。
func get_view_distance() -> float:
	return _view_distance


## 当前生效的网格 LOD 阈值。数字越大，越早切换到低模。
func get_mesh_lod_threshold() -> float:
	return _mesh_lod_threshold


## 上一次采样是否判定为逻辑（CPU）瓶颈。
func is_cpu_bound() -> bool:
	return _cpu_bound


## 诊断用：最近一次采样的 CPU 逻辑耗时与整帧耗时（毫秒）。
func get_timing_ms() -> Vector2:
	return Vector2(_last_cpu_ms, _last_frame_ms)


## 场景推入的模拟侧诊断数据（模拟频率与档位分布）。
## 本管理器只负责存储与转发，不解释其内容 —— 模拟的语义属于场景。
var _sim_stats: Dictionary = {}

## 发行版基准的输出缓冲。GDScript 不支持嵌套函数，所以用成员 + 辅助方法。
var _bench_lines := PackedStringArray()


func _bench_emit(text: String) -> void:
	_bench_lines.append(text)
	print(text)
	printerr(text)
	# 每次都落盘并显式 close。
	#
	# 这是唯一可靠的通道：导出产物是 GUI 子系统程序，stdout 是块缓冲的；
	# 而 stderr 只在**连到交互式控制台**时才无缓冲 —— 一旦被重定向到文件，
	# 它同样是块缓冲的。所以两条流都会在 quit() 时把尾部内容丢掉，
	# 表现为"前几行在、关键结论不在"。显式 close 的 FileAccess 不受此影响。
	var out := FileAccess.open("user://release_bench.txt", FileAccess.WRITE)
	if out != null:
		out.store_string("\n".join(_bench_lines))
		out.close()


## 场景把当前模拟频率与各档位单位数推给管理器，供诊断覆盖层显示。
func set_sim_stats(stats: Dictionary) -> void:
	_sim_stats = stats


func get_sim_stats() -> Dictionary:
	return _sim_stats


## 在指定场景下挂一个帧率/瓶颈诊断覆盖层（F3 开关）。
## 两个可玩场景共用这一份实现，避免各自维护一套诊断 UI。
## 重复调用返回已有实例，不会挂出第二个。
func attach_overlay(parent: Node) -> Node:
	if parent == null:
		return null
	var existing := parent.get_node_or_null("PerfOverlay")
	if existing != null:
		return existing
	var overlay := PERF_OVERLAY_SCRIPT.new()
	overlay.name = "PerfOverlay"
	parent.add_child(overlay)
	return overlay


## 场景把太阳光交进来，档位或视距变化时由本管理器套用阴影预算。
## 阴影最大距离是单个最有效的阴影开销旋钮：采样精度摊在整个距离范围上，
## 收近它同时降低阴影贴图的绘制量与采样成本。
func apply_shadow_budget(sun: DirectionalLight3D) -> void:
	if sun == null:
		return
	match _quality:
		Quality.LOW:
			sun.shadow_enabled = false
		Quality.MEDIUM:
			sun.shadow_enabled = true
			sun.directional_shadow_max_distance = 1600.0 * _view_distance
		Quality.HIGH:
			sun.shadow_enabled = true
			sun.directional_shadow_max_distance = 3500.0 * _view_distance


## 给任意几何实例套上距离剔除。低配时它超出该距离就完全不提交绘制。
## [param base_end] 是该物件在高画质下的自然可视距离（米）。
func apply_distance_cull(gi: GeometryInstance3D, base_end: float, hard_cut := true) -> void:
	if gi == null:
		return
	gi.visibility_range_end = base_end * _view_distance
	gi.visibility_range_end_margin = maxf(2.0, base_end * 0.05)
	gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED if hard_cut else GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


## 场景注册环境资源，让后处理能被档位降级。
func register_environment(env: Environment) -> void:
	_env = env
	_apply_post_process()


## 直接设定渲染缩放并广播。
func _set_scale(value: float) -> void:
	var next := clampf(value, SCALE_MIN, SCALE_MAX)
	if is_equal_approx(next, _scale):
		return
	_scale = next
	get_viewport().scaling_3d_scale = _scale
	scale_changed.emit(_scale)


## 设定可视距离系数并广播。网格 LOD 阈值按视距反比换算：
## 视距收得越近，就越早把远处模型换成低模——无状态换算，不会反复相乘堆叠。
func _set_view_distance(value: float) -> void:
	var next := clampf(value, VIEW_MIN, VIEW_MAX)
	if is_equal_approx(next, _view_distance):
		return
	_view_distance = next
	# 视距相对本档基准收窄多少，LOD 阈值就放大多少倍。
	var base_view := float(VIEW_DISTANCE[_quality])
	_set_mesh_lod_threshold(float(LOD_THRESHOLD[_quality]) * (base_view / maxf(0.2, next)))
	view_distance_changed.emit(_view_distance)


## 网格 LOD 阈值：默认 1.0 是"感知无损"。调大 = 更早切低模，直接砍远处的三角形。
func _set_mesh_lod_threshold(value: float) -> void:
	_mesh_lod_threshold = clampf(value, 1.0, 12.0)
	var root := get_tree().root
	if root != null:
		root.mesh_lod_threshold = _mesh_lod_threshold


## 后处理降级：低配关掉屏幕空间效果。Compatibility 渲染器下这些开关同样有效。
## 只降级、不升级 —— 把场景本来没开的后处理「开起来」等于凭空增加开销，
## 与本项目「零成本清晰化、不新增后处理」的取向相悖。
func _apply_post_process() -> void:
	if _env == null:
		return
	if _quality != Quality.LOW:
		return
	_env.ssao_enabled = false
	_env.glow_enabled = false
	_env.volumetric_fog_enabled = false


## 各档位的基准渲染缩放：低配 0.85、中配 0.925、高配满。
## 原来的低配 0.7 在 1080P 上就是 1344×756，肉眼可见地糊；0.85 是
## 「看得出在降档、但不影响阅读与瞄准」的清晰度地板，其余性能靠视距与 LOD 去省。
func _base_scale() -> float:
	match _quality:
		Quality.LOW:
			return 0.85
		Quality.MEDIUM:
			return 0.925
		_:
			return 1.0


## 应用画质档位到当前 viewport、网格 LOD、后处理与可视距离。
func _apply_quality(level: Quality) -> void:
	_quality = level
	_scale = clampf(_base_scale(), SCALE_MIN, SCALE_MAX)
	get_viewport().scaling_3d_scale = _scale
	# 任何档位都保留 2x MSAA：边缘锯齿与亚像素闪烁是最伤眼的画面缺陷，
	# 而 2x MSAA 的代价远小于「为了它去降一档清晰度」。
	get_viewport().msaa_3d = Viewport.MSAA_2X
	var view: float = VIEW_DISTANCE[level]
	_view_distance = view
	_set_mesh_lod_threshold(float(LOD_THRESHOLD[level]))
	_apply_post_process()
	quality_changed.emit(level)
	# 视距随档位重置，通知场景重设阴影距离与剔除范围。
	view_distance_changed.emit(_view_distance)
