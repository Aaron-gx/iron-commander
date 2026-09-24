extends SceneTree

## GDExtension 加载闸门 + 原生内核正确性/收益验证。
##
## 用法：godot --headless --path iron_commander --script res://tests/verify_native_kernels.gd
##
## 刻意全部通过 ClassDB 反射调用，而不是直接写 `PerfKernels.new()`：
## 如果扩展加载失败，直接引用类名会让本脚本**无法解析**，报错信息指向这个测试文件，
## 而真正的原因（DLL 没被加载）被埋在下面。反射版本能干净地报出"类不存在"。
##
## 为什么 M0 要测这三件事：
##   1. 引擎是否真的加载了扩展 —— 这是整条原生化路线的前提，不通过就要换回退方案；
##   2. 绑定表是否可用（add/ping）—— DLL 加载成功但绑定坏掉是另一种失败；
##   3. 打包数组的进出与真实收益 —— 后续所有内核都靠 Packed 数组传参，
##      这里先证明这条路走得通、而且真的比 GDScript 快。

const EXTENSION_PATH := "res://perf_kernels.gdextension"
const CLASS_NAME := "PerfKernels"

var _pass := 0
var _fail := 0


func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok:
		_pass += 1
	else:
		_fail += 1


func _initialize() -> void:
	_run()
	print("NATIVE RESULT passed=%d failed=%d" % [_pass, _fail])
	quit()


func _run() -> void:
	# ---- 1. 扩展是否被引擎加载 ----
	var manager: Object = Engine.get_singleton("GDExtensionManager")
	_check(manager != null, "GDExtensionManager 单例可用")
	if manager != null:
		var loaded: bool = manager.call("is_extension_loaded", EXTENSION_PATH)
		_check(loaded, "扩展已加载：%s" % EXTENSION_PATH)
		if not loaded:
			# 自动扫描没有命中时，手动加载一次并把引擎原样的错误码打出来。
			# 错误码是唯一的有效线索：DLL 打不开、入口符号找不到、API 版本不匹配，
			# 三种情况在这里的返回值不同，靠猜很容易修错方向。
			var err: int = manager.call("load_extension", EXTENSION_PATH)
			print("提示：load_extension() 返回错误码 %d（0=OK，其余见 GDExtensionManager.Error）" % err)
			loaded = bool(manager.call("is_extension_loaded", EXTENSION_PATH))
			_check(loaded, "手动 load_extension 后扩展已加载")

	var exists: bool = ClassDB.class_exists(CLASS_NAME)
	_check(exists, "原生类已注册：%s" % CLASS_NAME)
	if not exists:
		print("提示：检查 iron_commander/bin/ 下是否存在 perf_kernels.windows.template_debug.x86_64.dll，")
		print("      以及 perf_kernels.gdextension 的 entry_symbol 是否为 perf_kernels_library_init。")
		return

	# ---- 2. 实例化与绑定表 ----
	var kernels: Object = ClassDB.instantiate(CLASS_NAME)
	_check(kernels != null, "可实例化 %s" % CLASS_NAME)
	if kernels == null:
		return

	_check(String(kernels.call("ping")) == "perf_kernels ok", "ping() 返回握手标记")
	_check(int(kernels.call("add", 2, 3)) == 5, "add(2,3) == 5")
	_check(int(kernels.call("add", -7, 7)) == 0, "add(-7,7) == 0")

	# ---- 3. 打包数组进出的正确性 ----
	var sample := PackedFloat64Array([100.0, 1500.0, 2500.0, 5000.0])
	var tiers: PackedInt32Array = kernels.call("classify_tiers", sample, 900.0, 2000.0, 4500.0)
	_check(tiers.size() == 4, "classify_tiers 返回长度与输入一致")
	var expected := PackedInt32Array([0, 1, 2, 3])
	_check(tiers == expected, "档位判定正确：100→全频 / 1500→半 / 2500→四分之一 / 5000→休眠（得到 %s）" % str(Array(tiers)))

	var empty := PackedFloat64Array()
	var empty_tiers: PackedInt32Array = kernels.call("classify_tiers", empty, 900.0, 2000.0, 4500.0)
	_check(empty_tiers.size() == 0, "空输入返回空输出（不崩溃）")

	# 边界必须与 GDScript 侧 `>` 语义一致，不能变成 `>=`。
	var edge := PackedFloat64Array([900.0, 2000.0, 4500.0])
	var edge_tiers: PackedInt32Array = kernels.call("classify_tiers", edge, 900.0, 2000.0, 4500.0)
	_check(edge_tiers == PackedInt32Array([0, 1, 2]), "恰好等于阈值时归入较近档（与 GDScript 的 > 语义一致）")

	# ---- 4. 与 GDScript 逐元素一致性（同一批随机距离） ----
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260922
	var count := 2532
	var distances := PackedFloat64Array()
	distances.resize(count)
	for i in count:
		distances[i] = rng.randf_range(0.0, 6000.0)
	var native_tiers: PackedInt32Array = kernels.call("classify_tiers", distances, 900.0, 2000.0, 4500.0)
	var mismatch := 0
	for i in count:
		var d: float = distances[i]
		var want := 0
		if d > 4500.0:
			want = 3
		elif d > 2000.0:
			want = 2
		elif d > 900.0:
			want = 1
		if native_tiers[i] != want:
			mismatch += 1
	_check(mismatch == 0, "2532 个单位档位与 GDScript 参考实现逐元素一致（差异 %d 个）" % mismatch)

	# ---- 5. 收益量化：同一批数据，原生 vs GDScript ----
	var rounds := 300
	var start_native := Time.get_ticks_usec()
	for r in rounds:
		kernels.call("classify_tiers", distances, 900.0, 2000.0, 4500.0)
	var native_usec := Time.get_ticks_usec() - start_native

	var start_script := Time.get_ticks_usec()
	for r in rounds:
		var out := PackedInt32Array()
		out.resize(count)
		for i in count:
			var d: float = distances[i]
			var tier := 0
			if d > 4500.0:
				tier = 3
			elif d > 2000.0:
				tier = 2
			elif d > 900.0:
				tier = 1
			out[i] = tier
	var script_usec := Time.get_ticks_usec() - start_script

	var native_ms := float(native_usec) / 1000.0 / float(rounds)
	var script_ms := float(script_usec) / 1000.0 / float(rounds)
	print("BENCH native_ms_per_pass=%.4f script_ms_per_pass=%.4f speedup=%.1fx" % [
		native_ms, script_ms, script_ms / maxf(0.0001, native_ms),
	])
	_check(native_ms < script_ms, "原生档位分类比 GDScript 快（%.4f ms vs %.4f ms / 趟）" % [native_ms, script_ms])
