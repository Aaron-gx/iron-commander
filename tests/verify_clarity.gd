extends SceneTree
## 「零成本清晰化」验收：headless 校验清晰度旋钮是否真的落在**生效的位置**上。
##
## 为什么单独写一个脚本：画质相关的坑几乎全在「写了一个不生效的地方」——
## ProjectSettings.set_setting() 在运行时无效、shader 采样 hint 写错字、
## 贴图导入参数被别的模式覆盖，全都能让「改过了」和「没改」看起来一模一样。
## 所以这里逐项断言「生效位置」的实际取值，而不是断言「我调用过某个函数」。
##
## 结果写入 res://tests/verify_clarity_result.log。
## 用法：godot --headless --path iron_commander -s res://tests/verify_clarity.gd

const LOG_PATH := "res://tests/verify_clarity_result.log"
const SHADER_PATH := "res://shaders/grand_terrain.gdshader"
const IMPORT_PATH := "res://assets/textures/battlefield/leafy_grass_diff.jpg.import"
const IMPORT_PATH_CITY := "res://assets/textures/battlefield/brick_wall_001_diff.jpg.import"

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
	_ok("脚本已启动")
	_flush()

	# ---- 1. 启动期静态旋钮：必须落在项目设置里，重启才生效 ----
	var aniso: int = int(ProjectSettings.get_setting("rendering/textures/default_filters/anisotropic_filtering_level", -1))
	_expect(aniso == 4, "各向异性过滤 = 16x（实际 %d；0 表示完全没开）" % aniso)
	var bias: float = float(ProjectSettings.get_setting("rendering/textures/default_filters/texture_mipmap_bias", 99.0))
	_expect(is_equal_approx(bias, -0.5), "mipmap 偏置 = -0.5（实际 %.2f）" % bias)

	# ---- 2. 默认窗口必须是 1080P 原生分辨率 ----
	var viewport_w: int = int(ProjectSettings.get_setting("display/window/size/viewport_width", 0))
	var override_w: int = int(ProjectSettings.get_setting("display/window/size/window_width_override", 0))
	var override_h: int = int(ProjectSettings.get_setting("display/window/size/window_height_override", 0))
	_expect(viewport_w == 1920, "逻辑视口宽度 = 1920（实际 %d）" % viewport_w)
	_expect(override_w == 0 and override_h == 0,
		"窗口尺寸覆盖已移除（实际 %dx%d）—— 它会把 3D 渲染压到 720p 再放大到 1080p 屏" % [override_w, override_h])

	# ---- 3. 运行时旋钮：清晰度地板与 MSAA ----
	var pm: Node = root.get_node_or_null("PerformanceManager")
	if pm == null:
		_fail("PerformanceManager Autoload 未注册")
		_finish(1)
		return
	var scale_low := 0.0
	var scale_medium := 0.0
	pm.set_quality(0)                       # LOW
	scale_low = float(pm.get_scale())
	var msaa_low: int = root.msaa_3d
	pm.set_quality(1)                       # MEDIUM
	scale_medium = float(pm.get_scale())
	pm.set_quality(2)                       # HIGH
	_expect(scale_low >= 0.85, "低画质档渲染缩放 = %.2f（清晰度地板 0.85）" % scale_low)
	_expect(scale_medium > scale_low, "中画质档缩放 %.2f 高于低画质档 %.2f" % [scale_medium, scale_low])
	_expect(msaa_low != Viewport.MSAA_DISABLED,
		"低画质档仍保留 MSAA（msaa_3d=%d，0 表示被关掉）" % msaa_low)

	# ---- 4. 地形着色器：采样 hint 与细节层 ----
	var shader_text := _read_text(SHADER_PATH)
	var aniso_hints := shader_text.count("filter_linear_mipmap_anisotropic")
	_expect(aniso_hints == 4,
		"地形着色器 4 个 sampler 全部改用各向异性采样（实际 %d 处）" % aniso_hints)
	_expect(shader_text.contains("detail_strength"),
		"地形着色器带可一键关闭的近景细节层 uniform(detail_strength)")
	_expect(shader_text.contains("SPECULAR = 0.10"),
		"地形镜面高光已降到 0.10（减少地面闪斑）")

	# ---- 5. 贴图导入：地面与建筑迎面贴图不再转 VRAM 压缩 ----
	_expect(_import_flag(IMPORT_PATH, "detect_3d/compress_to", "0"),
		"草地贴图 detect_3d/compress_to=0（不转 BC1/BC3，1080P 近景不再有块状伪影）")
	_expect(_import_flag(IMPORT_PATH, "compress/high_quality", "true"),
		"草地贴图 compress/high_quality=true")
	_expect(_import_flag(IMPORT_PATH, "mipmaps/generate", "true"),
		"草地贴图保持 mipmap 生成（各向异性过滤依赖 mip 链）")
	_expect(_import_flag(IMPORT_PATH_CITY, "detect_3d/compress_to", "0"),
		"城区砖墙贴图同样是无损导入")

	# ---- 6. 场景环境：抗疲劳调色与光照对比 ----
	var scene: PackedScene = load("res://scenes/demo/grand_battlefield_3d.tscn")
	if scene == null:
		_fail("主战场场景加载失败")
		_finish(1)
		return
	var battle: Node = scene.instantiate()
	battle.set("skip_visual_build", true)     # 只要环境/光照，不需要那张网格
	root.add_child(battle)
	await process_frame
	var world: Node = battle.get_node_or_null("BattlefieldEnvironment")
	var env: Environment = null
	if world != null: env = world.get("environment")
	_expect(env != null, "战场环境资源已建立")
	if env != null:
		_expect(env.adjustment_enabled, "环境调色已启用（抗疲劳：压对比、提饱和）")
		_expect(env.adjustment_contrast < 1.0, "对比度 %.2f < 1.0（削弱刺眼的明暗硬反差）" % env.adjustment_contrast)
		_expect(env.adjustment_saturation > 1.0, "饱和度 %.2f > 1.0" % env.adjustment_saturation)
	var sun: DirectionalLight3D = battle.get_node_or_null("Sun") as DirectionalLight3D
	_expect(sun != null and sun.light_energy <= 1.0,
		"主光能量 ≤ 1.0（实际 %.2f，降低硬阴影死黑）" % (sun.light_energy if sun != null else -1.0))
	battle.set("paused", true)
	battle.queue_free()
	await process_frame

	_finish(0)


## 读 .import 文本并断言某个 key 的值。贴图导入参数直接决定「1024 的源贴图
## 到了 GPU 上还剩多少有效信息」，是本轮清晰化里最容易被忽略、也最容易被改回去的一项。
func _import_flag(path: String, key: String, expected: String) -> bool:
	var text := _read_text(path)
	return text.contains("%s=%s" % [key, expected])


func _read_text(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return ""
	var text := file.get_as_text()
	file.close()
	return text


func _ok(msg: String) -> void:
	lines.append("OK   " + msg)


func _fail(msg: String) -> void:
	failures += 1
	lines.append("FAIL " + msg)


func _expect(cond: bool, msg: String) -> void:
	if cond: _ok(msg)
	else: _fail(msg)


func _flush() -> void:
	var file := FileAccess.open(LOG_PATH, FileAccess.WRITE)
	if file == null: return
	file.store_string("\n".join(lines) + "\n")
	file.close()


func _finish(code: int) -> void:
	lines.append("RESULT failures=%d" % failures)
	_flush()
	quit(1 if failures > 0 else code)
