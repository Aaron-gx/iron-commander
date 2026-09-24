class_name PerfOverlay
extends CanvasLayer
## 帧率 / 瓶颈诊断覆盖层（可开关）。
##
## 存在理由：帧率问题的第一手证据必须在玩家自己的机器上看到，而不是靠猜。
## 它把三件事摆在屏幕上：
##   1. 帧率与帧时间 —— 直接对照 16.67ms 的 60 帧预算；
##   2. CPU 逻辑耗时与瓶颈判定 —— PerformanceManager 用 CPU 占整帧的比例判定的，
##      这决定"降分辨率"到底有没有用（逻辑瓶颈时降分辨率只会让画面变糊、帧率不动）；
##   3. 当前画质档位 / 视距 / 渲染缩放 / 网格 LOD / 模拟频率与模拟档位分布。
##
## 数据源：/root/PerformanceManager（Autoload）。额外统计由场景通过
## PerformanceManager.set_sim_stats() 推入，本文件不做任何玩法查询。
##
## 开关：F3。默认隐藏 —— 诊断层不该出现在正常游戏画面里。

## 开关热键。
const TOGGLE_KEY := KEY_F3
## 文本刷新间隔。诊断文本每帧重排会自己变成开销来源，这里按 4Hz 刷新。
const REFRESH_INTERVAL := 0.25

const COL_TITLE := Color(0.72, 0.90, 0.98)
const COL_TEXT := Color(0.82, 0.87, 0.90)
const COL_OK := Color(0.60, 0.95, 0.70)
const COL_WARN := Color(0.98, 0.82, 0.42)
const COL_BAD := Color(0.99, 0.55, 0.48)

var _panel: PanelContainer
var _label: Label
var _timer := 0.0
## 场景可选的额外行提供者，返回 String（空串表示不追加）。
var _extra_provider: Callable = Callable()


func _ready() -> void:
	# 永远置顶、永远处理（暂停时也要能看）。
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	visible = false
	set_process_unhandled_key_input(true)


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "PerfOverlayPanel"
	_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_panel.offset_left = 16.0
	_panel.offset_top = 16.0
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.03, 0.045, 0.76)
	sb.border_color = Color(0.45, 0.72, 0.85, 0.34)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 11.0
	sb.content_margin_right = 11.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	_label = Label.new()
	_label.name = "PerfOverlayLabel"
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", 14)
	_label.add_theme_color_override("font_color", COL_TEXT)
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_label.add_theme_constant_override("shadow_offset_x", 1)
	_label.add_theme_constant_override("shadow_offset_y", 1)
	_panel.add_child(_label)


func _process(delta: float) -> void:
	if not visible:
		return
	_timer += delta
	if _timer < REFRESH_INTERVAL:
		return
	_timer = 0.0
	_label.text = _compose()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == TOGGLE_KEY:
		toggle()


## 外部也可直接调用（HUD 按钮 / 测试）。
func toggle() -> void:
	set_enabled(not visible)


func set_enabled(enabled: bool) -> void:
	visible = enabled
	_timer = REFRESH_INTERVAL


func is_enabled() -> bool:
	return visible


## 注入额外行（例如场景自己的单位/LOD 统计）。传空 Callable 可清除。
func set_extra_provider(provider: Callable) -> void:
	_extra_provider = provider


## 组装诊断文本。任何取数失败都降级为一行提示，绝不抛错。
func _compose() -> String:
	var fps := float(Engine.get_frames_per_second())
	var frame_ms := 1000.0 / maxf(1.0, fps)
	var lines := PackedStringArray()
	lines.append("性能诊断  ·  F3 开关")
	lines.append("FPS %.1f    帧 %.2f ms    (60帧预算 16.67 ms)" % [fps, frame_ms])

	var pm := get_node_or_null("/root/PerformanceManager")
	if pm == null:
		lines.append("PerformanceManager 未注册")
	else:
		var timing: Vector2 = pm.get_timing_ms()
		var cpu_ms: float = timing.x
		var overhead_ms := maxf(0.0, frame_ms - cpu_ms)
		lines.append("CPU 逻辑 %.2f ms    余量 %.2f ms" % [cpu_ms, overhead_ms])
		lines.append("判定 %s" % _verdict(fps, pm.is_cpu_bound()))
		lines.append("画质 %s   视距 %.2f   渲染缩放 %.2f   网格LOD %.1f" % [
			_quality_name(int(pm.get_quality())),
			float(pm.get_view_distance()),
			float(pm.get_scale()),
			float(pm.get_mesh_lod_threshold()),
		])
		lines.append("垂直同步 %s    动态调度 %s" % [
			_vsync_name(),
			"开" if pm.is_dynamic_enabled() else "关",
		])
		var sim: Dictionary = pm.get_sim_stats()
		if not sim.is_empty():
			lines.append("模拟 %s" % _sim_line(sim))
	if _extra_provider.is_valid():
		var extra: Variant = _extra_provider.call()
		if extra is String and String(extra) != "":
			lines.append(String(extra))
	return "\n".join(lines)


func _verdict(fps: float, cpu_bound: bool) -> String:
	if fps >= 55.0:
		return "充裕（已接近或达到 60 帧）"
	if fps >= 45.0:
		return "轻微不足"
	if cpu_bound:
		return "CPU 逻辑瓶颈 · 降分辨率无用，应收视距/降模拟频率"
	return "GPU 渲染瓶颈 · 可降分辨率/后处理/阴影"


func _sim_line(sim: Dictionary) -> String:
	var mode := String(sim.get("mode", "?"))
	var hz := float(sim.get("hz", 0.0))
	var head := "%s %.0fHz" % [mode, hz] if hz > 0.0 else mode
	var icons := int(sim.get("icons", 0))
	var tail := "" if icons <= 0 else "   图标 %d" % icons
	return "%s   全 %d / 半 %d / 四 %d / 睡 %d%s" % [
		head,
		int(sim.get("full", 0)),
		int(sim.get("half", 0)),
		int(sim.get("quarter", 0)),
		int(sim.get("sleep", 0)),
		tail,
	]


func _quality_name(level: int) -> String:
	match level:
		0:
			return "低"
		1:
			return "中"
		_:
			return "高"


func _vsync_name() -> String:
	match DisplayServer.window_get_vsync_mode():
		DisplayServer.VSYNC_DISABLED:
			return "关闭"
		DisplayServer.VSYNC_ENABLED:
			return "开启(1帧)"
		DisplayServer.VSYNC_ADAPTIVE:
			return "自适应"
		DisplayServer.VSYNC_MAILBOX:
			return "邮箱"
		_:
			return "未知"
