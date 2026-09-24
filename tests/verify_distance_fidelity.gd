extends SceneTree

## 远景保真度（Distant Fidelity）验收：headless 校验 PerformanceManager 的
## 档位切换、视距缩放、距离剔除、阴影预算是否**真的落到节点属性上**。
## 结果写入 LOG_PATH（Godot 主 exe 是 GUI 子系统，stdout 在外部不易捕获，故自行落盘）。
## 注意：FileAccess 对项目外的绝对路径支持不可靠，因此日志写在 res:// 下。
## 用法：godot --headless --path iron_commander -s res://tests/verify_distance_fidelity.gd

const LOG_PATH := "res://tests/verify_fidelity_result.log"

## 枚举值：LOW=0, MEDIUM=1, HIGH=2（避开在 SceneTree 脚本里引用 PerformanceManager 类型）。
const LOW := 0
const MEDIUM := 1
const HIGH := 2

var failures := 0
var lines: Array[String] = []
var _started := false


func _initialize() -> void:
	_started = true


func _process(_delta: float) -> bool:
	if not _started:
		return false
	_started = false
	_run()
	return false


func _run() -> void:
	# 先落一次盘：即使后面崩了，也能证明脚本确实被执行过。
	_ok("脚本已启动")
	_flush()
	var pm: Node = root.get_node_or_null("PerformanceManager")
	if pm == null:
		_fail("PerformanceManager Autoload 未注册")
		_finish(1)
		return
	_ok("PerformanceManager 已注册")

	# ---- 1. 档位 → 预算：LOW 应该更早切低模、更近视距 ----
	# 注意：渲染缩放的期望值在「清晰化」改造中从 0.7 提到 0.85。
	# 原因见 performance_manager.gd 的 SCALE_MIN / _base_scale：0.7 在 1080P 上
	# 就是 1344×756，属于肉眼可见的糊；低配改为从视距与 LOD 侧省性能。
	pm.set_quality(LOW)
	var lod_low: float = pm.get_mesh_lod_threshold()
	var scale_low: float = pm.get_scale()
	var view_low: float = pm.get_view_distance()
	_expect(is_equal_approx(view_low, 0.5), "LOW 视距应为 0.5，实际 %.2f" % view_low)
	_expect(is_equal_approx(scale_low, 0.85), "LOW 渲染缩放应为清晰度地板 0.85，实际 %.2f" % scale_low)
	_expect(lod_low > 2.0, "LOW 网格 LOD 阈值应显著大于 1.0，实际 %.1f" % lod_low)
	# 任何档位都不许把 MSAA 关掉：边缘锯齿与亚像素闪烁是最伤眼的画质缺陷。
	_expect(root.msaa_3d != Viewport.MSAA_DISABLED,
		"LOW 档也必须保留 MSAA（实际 msaa_3d=%d）" % root.msaa_3d)
	_expect(scale_low >= 0.85, "渲染缩放不得低于 0.85 清晰度地板，实际 %.2f" % scale_low)

	pm.set_quality(HIGH)
	var lod_high: float = pm.get_mesh_lod_threshold()
	var scale_high: float = pm.get_scale()
	var view_high: float = pm.get_view_distance()
	_expect(is_equal_approx(view_high, 1.0), "HIGH 视距应为 1.0，实际 %.2f" % view_high)
	_expect(is_equal_approx(scale_high, 1.0), "HIGH 渲染缩放应为 1.0，实际 %.2f" % scale_high)
	_expect(is_equal_approx(lod_high, 1.0), "HIGH 网格 LOD 阈值应为 1.0，实际 %.1f" % lod_high)
	_expect(lod_low > lod_high, "LOW 的 LOD 阈值必须比 HIGH 更激进（%.1f > %.1f）" % [lod_low, lod_high])

	# ---- 2. 视距确实写进了 root.mesh_lod_threshold ----
	pm.set_quality(LOW)
	_expect(is_equal_approx(root.mesh_lod_threshold, lod_low), "root.mesh_lod_threshold 应被同步为 %.1f，实际 %.1f" % [lod_low, root.mesh_lod_threshold])

	# ---- 3. 距离剔除：同一物件在低配下应被更早剔除 ----
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	root.add_child(mi)
	pm.set_quality(HIGH)
	pm.apply_distance_cull(mi, 1000.0)
	var end_high: float = mi.visibility_range_end
	pm.set_quality(LOW)
	pm.apply_distance_cull(mi, 1000.0)
	var end_low: float = mi.visibility_range_end
	_expect(is_equal_approx(end_high, 1000.0), "HIGH 档剔除距离应为 1000，实际 %.0f" % end_high)
	_expect(is_equal_approx(end_low, 500.0), "LOW 档剔除距离应为 500，实际 %.0f" % end_low)
	_expect(end_low < end_high, "低配必须更早剔除（%.0f < %.0f）" % [end_low, end_high])
	_expect(is_equal_approx(mi.visibility_range_fade_mode, GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED),
		"硬切换模式应关闭淡出（淡出会引入透明混合开销）")
	mi.queue_free()

	# ---- 4. 阴影预算：最低档直接关阴影，中/高档按视距收放 ----
	var sun := DirectionalLight3D.new()
	root.add_child(sun)
	pm.set_quality(LOW)
	pm.apply_shadow_budget(sun)
	_expect(not sun.shadow_enabled, "LOW 档应关闭太阳阴影（阴影是最大的单项 GPU 开销）")

	pm.set_quality(MEDIUM)
	pm.apply_shadow_budget(sun)
	_expect(sun.shadow_enabled, "MEDIUM 档应开启太阳阴影")
	_expect(is_equal_approx(sun.directional_shadow_max_distance, 1600.0 * 0.75),
		"MEDIUM 阴影距离应为 1200，实际 %.0f" % sun.directional_shadow_max_distance)

	pm.set_quality(HIGH)
	pm.apply_shadow_budget(sun)
	_expect(sun.shadow_enabled, "HIGH 档应开启太阳阴影")
	_expect(is_equal_approx(sun.directional_shadow_max_distance, 3500.0),
		"HIGH 阴影距离应为 3500，实际 %.0f" % sun.directional_shadow_max_distance)
	sun.queue_free()

	# ---- 5. 瓶颈判定 API 可用（CPU 逻辑耗时 vs 整帧耗时） ----
	var timing: Vector2 = pm.get_timing_ms()
	_ok("瓶颈判定可用 cpu_bound=%s timing=(cpu %.2fms / frame %.2fms)" % [pm.is_cpu_bound(), timing.x, timing.y])

	# ---- 6. 关掉动态调度后应回到档位固定预算，不再自动加加减减 ----
	pm.set_quality(LOW)
	pm.set_dynamic_enabled(false)
	_expect(is_equal_approx(pm.get_view_distance(), 0.5), "关闭动态调度后 LOW 档视距应回到 0.5，实际 %.2f" % pm.get_view_distance())
	pm.set_dynamic_enabled(true)

	# ---- 7. 主战场实例化：验证 signal 接线与 _ready 无运行时错误 ----
	var scene: PackedScene = load("res://scenes/demo/grand_battlefield_3d.tscn")
	if scene == null:
		_fail("主战场场景加载失败")
		_finish(1)
		return
	var battle: Node = scene.instantiate()
	root.add_child(battle)
	await process_frame
	battle.set("paused", true)
	for i in 6:
		await process_frame
	_expect(is_instance_valid(battle), "主战场实例化并运行 6 帧无崩溃")
	# 切档位不应抛错（会触发 view_distance_changed → 场景重设阴影预算）
	pm.set_quality(LOW)
	await process_frame
	pm.set_quality(HIGH)
	await process_frame
	_ok("运行中切换画质档位未报错")

	# ---- 8. 粒子距离剔除：低配时远处烟尘应更早停止提交绘制 ----
	var fx: Node = battle.get("fx")
	if fx == null:
		_fail("battle.fx 缺失，无法验证粒子剔除")
	else:
		pm.set_quality(HIGH)
		var pnode: MeshInstance3D = fx.call("_acquire")
		var p_end_high: float = pnode.visibility_range_end
		_expect(p_end_high > 0.0, "HIGH 档粒子应带距离剔除，实际 %.0f" % p_end_high)
		pnode.queue_free()
		pm.set_quality(LOW)
		var pnode_low: MeshInstance3D = fx.call("_acquire")
		var p_end_low: float = pnode_low.visibility_range_end
		_expect(p_end_low < p_end_high, "低配粒子剔除距离应更近（%.0f < %.0f）" % [p_end_low, p_end_high])
		pnode_low.queue_free()
		pm.set_quality(HIGH)

	_finish(0)


func _ok(msg: String) -> void:
	lines.append("OK   " + msg)


func _fail(msg: String) -> void:
	failures += 1
	lines.append("FAIL " + msg)


func _expect(cond: bool, msg: String) -> void:
	if cond:
		_ok(msg)
	else:
		_fail(msg)


func _flush() -> void:
	var f := FileAccess.open(LOG_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string("\n".join(lines) + "\n")
	f.close()


func _finish(code: int) -> void:
	lines.append("RESULT failures=%d" % failures)
	_flush()
	quit(1 if failures > 0 else code)
