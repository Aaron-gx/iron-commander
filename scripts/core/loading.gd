extends Node
## 全局加载单例（autoload: Loading）
##
## 职责：
## 1. 持有全屏加载过渡界面，切场景后仍存活，能覆盖任何目标场景。
## 2. 协调"分帧构建"：大战场这类重场景把 _ready 里的同步构建拆成许多小段，
##    每段之间让出一帧，并在过程中把进度回报到本单例。这样窗口不会长时间无响应，
##    进度条也才可能真的走动。
##
## 踩过的坑（务必保留这段说明）：
## 早期版本的 prewarm_scene() 会在主菜单空闲期**实例化**整个大战场以"预热着色器"。
## 但该场景 `_ready()` 是一次 13 秒量级的主线程同步构建 —— 结果是刚进主菜单就卡死
## 十几秒，而且预热实例随即被释放，玩家点"开始游戏"时还得从头再算一遍（实测第二次
## 12.8 秒）。现在预热只做线程资源加载（0.5 秒），构建交给下面的分帧流程。
##
## 用法：
##   Loading.show_loading()
##   await Loading.enter_scene_and_wait("res://scenes/demo/grand_battlefield_3d.tscn")
##   Loading.hide_loading()

const LoadingTransitionScript := preload("res://scripts/core/loading_transition.gd")

## 等场景自报构建完成的最长时间（毫秒）。超过就放行，避免真的卡在某处时无限等待。
const BUILD_WAIT_TIMEOUT_MS := 180000

var _transition: CanvasLayer
var _prewarmed_scene: PackedScene   # 线程加载好的 PackedScene（未实例化）
var _prewarm_path := ""
## 下一次场景实例化是否采用分帧构建。由 enter_scene_and_wait() 置位，
## 由场景在 _prepare_build() 里消费（见 grand_battlefield_3d.gd）。
var _staged_next := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_transition = LoadingTransitionScript.new()
	add_child(_transition)


## 显示加载界面
func show_loading() -> void:
	_transition.show_loading()


## 隐藏加载界面
func hide_loading() -> void:
	_transition.hide_loading()


## 设置进度（0~1）
func set_progress(p: float) -> void:
	_transition.set_progress(p)


## 设置当前阶段文案（例如"导航网格"），让玩家知道机器还在干活。
func set_stage(stage: String) -> void:
	_transition.set_stage(stage)


## 场景构建过程中回报进度。progress 为整体进度 0~1，stage 为当前阶段名。
func report_scene_progress(progress: float, stage: String) -> void:
	_transition.set_progress(progress)
	_transition.set_stage(stage)


## 资源后台预加载。只做线程加载，**不实例化** —— 实例化会触发 _ready 里的同步构建。
func prewarm_scene(path: String) -> void:
	if _prewarm_path == path and _prewarmed_scene != null:
		return
	_prewarm_path = path
	await _prewarm(path)


func _prewarm(path: String) -> void:
	if ResourceLoader.load_threaded_request(path) != OK:
		return
	while true:
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			_prewarmed_scene = ResourceLoader.load_threaded_get(path)
			return
		if status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		await get_tree().process_frame


## 同步等待式预加载（用于加载界面显示的加载阶段）。返回加载好的 PackedScene。
func load_scene(path: String) -> PackedScene:
	if _prewarm_path == path and _prewarmed_scene != null:
		return _prewarmed_scene
	return load(path)


## 标记"下一次场景实例化请分帧构建"。
func request_staged_build() -> void:
	_staged_next = true


## 场景在构建开始时消费这个标记，返回 true 表示应当分帧构建。
func consume_staged_build() -> bool:
	var staged := _staged_next
	_staged_next = false
	return staged


## 进入场景：复用已预热的资源，用标准 change_scene_to_packed 切换。
## 加载界面应由调用方先 show，本函数切完后调用方 hide。
func enter_scene(path: String) -> void:
	var ps := load_scene(path)
	if ps == null:
		# 极端回退
		get_tree().change_scene_to_file(path)
		return
	get_tree().change_scene_to_packed(ps)


## 进入重场景并**等到它真正构建完成**才返回。
## 缺了这一步，加载界面会在场景还在分帧构建时就被收起，玩家看到的是半成品世界。
func enter_scene_and_wait(path: String) -> void:
	request_staged_build()
	enter_scene(path)
	var scene: Node = null
	for i in 600:
		await get_tree().process_frame
		var current := get_tree().current_scene
		if current != null and current.scene_file_path == path:
			scene = current
			break
	if scene == null:
		return
	var deadline := Time.get_ticks_msec() + BUILD_WAIT_TIMEOUT_MS
	while is_instance_valid(scene) and scene.get("build_done") == false \
			and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


## 简便封装：显示加载界面 → 进入重场景并等构建完成 → 收起加载界面。
## 战场与装备库的"返回战场"共用这一条路径。
func goto_scene(path: String) -> void:
	show_loading()
	await get_tree().process_frame      # 先让加载界面真的被画出来
	await get_tree().process_frame
	await enter_scene_and_wait(path)
	hide_loading()
