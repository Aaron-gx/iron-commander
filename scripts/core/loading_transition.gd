class_name LoadingTransition
extends CanvasLayer
## 全屏加载过渡界面。
##
## 设计取向：克制、战术感。整屏近黑 + 细线进度条 + 简洁文案，
## 不用霓虹发光、不用漂浮粒子，与主菜单 UI 一致。
##
## 为什么需要它：
## 切到大战场场景时，`grand_battlefield_3d.gd` 会在 `_ready()` 里同步构建
## 18 万顶点地形、1.8 万棵树、河流、城市、导航格…… 这一整段是 CPU 阻塞。
## 如果直接 change_scene，玩家会"点击后黑屏卡住"，看起来像崩溃。
## 本界面在切场景前先绘制，并用 `await` 让渲染器有机会真的把它画出来，
## 再用分帧循环承载场景构建，让玩家看到进度在走。

const TIPS := [
	"河流是三桥装甲走廊的命脉。",
	"占领东岸制高点，俯瞰整条河谷。",
	"重型坦克渡桥最慢，派工兵先行架设浮桥。",
	"雨天视野受限，装甲部队推进要更谨慎。",
	"战报通讯会同步前线的每一次火力呼叫。",
]

## 表现层私有随机源（提示语随机不参与锁步一致性）
var _vrng := RandomNumberGenerator.new()

const COL_TEXT := Color(0.92, 0.90, 0.86)
const COL_DIM := Color(0.66, 0.64, 0.60, 0.82)
const COL_ACCENT := Color(0.90, 0.84, 0.68)

var _root: Control
var _bar_fill: ColorRect
var _bar_bg: ColorRect
var _hint: Label
var _title: Label
var _progress_label: Label
var _stage_label: Label
var _elapsed_label: Label
var _tween: Tween
var _active := false
## 本次加载已经过去的真实秒数。构建是分帧进行的，这个数字会一直走，
## 玩家据此能判断"还在干活"还是"真的死了"。
var _elapsed := 0.0


func _init() -> void:
	layer = 200
	_build_ui()


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.visible = false
	_root.mouse_filter = Control.MOUSE_FILTER_STOP   # 阻断输入，防止切场景时误点
	add_child(_root)

	# 近黑底（不透明，遮住正在构建的 3D 场景）
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.025, 0.025, 0.03)
	_root.add_child(dim)

	# 中央列
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_CENTER)
	col.offset_left = -240
	col.offset_right = 240
	col.add_theme_constant_override("separation", 22)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	_root.add_child(col)

	# 战术标题
	_title = Label.new()
	_title.text = "正在展开战场"
	_title.add_theme_font_size_override("font_size", 30)
	_title.add_theme_color_override("font_color", COL_TEXT)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_title)

	# 副提示
	_hint = Label.new()
	_hint.text = TIPS[0]
	_hint.add_theme_font_size_override("font_size", 14)
	_hint.add_theme_color_override("font_color", COL_DIM)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_hint)

	# 进度条（细线风格）
	_bar_bg = ColorRect.new()
	_bar_bg.custom_minimum_size = Vector2(400, 2)
	_bar_bg.color = Color(1, 1, 1, 0.12)
	col.add_child(_bar_bg)

	_bar_fill = ColorRect.new()
	_bar_fill.custom_minimum_size = Vector2(0, 2)
	_bar_fill.color = COL_ACCENT
	_bar_fill.anchor_left = 0.0
	_bar_fill.anchor_right = 0.0
	_bar_fill.offset_left = 0
	_bar_fill.offset_right = 0
	_bar_bg.add_child(_bar_fill)

	_progress_label = Label.new()
	_progress_label.text = "0%"
	_progress_label.add_theme_font_size_override("font_size", 12)
	_progress_label.add_theme_color_override("font_color", COL_DIM)
	_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_progress_label)

	# 当前构建阶段 + 已用时间。缺了这两行，玩家只能看到一根不动的进度条，
	# 分不清是在构建还是已经卡死。
	_stage_label = Label.new()
	_stage_label.text = "准备中"
	_stage_label.add_theme_font_size_override("font_size", 12)
	_stage_label.add_theme_color_override("font_color", COL_ACCENT)
	_stage_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_stage_label)

	_elapsed_label = Label.new()
	_elapsed_label.text = "已用 0.0 秒"
	_elapsed_label.add_theme_font_size_override("font_size", 11)
	_elapsed_label.add_theme_color_override("font_color", COL_DIM)
	_elapsed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_elapsed_label)


func _process(delta: float) -> void:
	if not _active:
		return
	_elapsed += delta
	if _elapsed_label != null:
		_elapsed_label.text = "已用 %.1f 秒" % _elapsed


## 显示加载界面并开始播放（淡入 + 进度条动画）。
## 返回一个可直接 await 的信号/协程，用于承接后续加载。
func show_loading() -> void:
	if _active:
		return
	_active = true
	_elapsed = 0.0
	_vrng.randomize()
	_hint.text = TIPS[_vrng.randi() % TIPS.size()]
	_root.visible = true
	_root.modulate.a = 0.0

	# 淡入
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 1.0, 0.25)
	# 从 0 开始。旧版这里写死 0.06 且之后再没人调用 set_progress，
	# 于是进度条永远停在 6% —— 看起来就像卡死。真实进度由场景分帧回报。
	set_progress(0.0)
	set_stage("准备中")


## 外部驱动进度：0.0~1.0
func set_progress(p: float) -> void:
	var v := clampf(p, 0.0, 1.0)
	_bar_fill.anchor_right = v
	_progress_label.text = "%d%%" % int(v * 100.0)


## 当前构建阶段文案。
func set_stage(stage: String) -> void:
	if _stage_label != null:
		_stage_label.text = stage


## 加载完成后淡出并隐藏。
func hide_loading() -> void:
	if not _active:
		return
	_active = false
	set_progress(1.0)
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 0.0, 0.3)
	tw.tween_callback(func(): _root.visible = false)


## 简便封装：给一个耗时 Callable，自动显示进度、await 一帧再执行、完成后淡出。
## 用法：await loading.run_async(func():
##            get_tree().change_scene_to_file("res://scenes/demo/grand_battlefield_3d.tscn")
##        )
func run_async(work: Callable) -> void:
	show_loading()
	# 关键：先等一帧，让加载界面真正被渲染出来，否则玩家看到的还是卡顿的黑屏
	await get_tree().process_frame
	await get_tree().process_frame
	work.call()
	await get_tree().process_frame
	hide_loading()
