extends Node
## 主菜单截图工具：用于人工验收界面布局。
##
## 必须作为「场景」运行（--script 模式下自动加载不会注册，main_menu.gd 无法编译）：
##   Godot_v4.7.2-stable_win64_console.exe --path <项目> res://tests/capture_menu.tscn
##
## 可选参数：
##   --out=<路径>    截图输出位置
##   --open=hq       额外截一张指挥部弹窗
##   --open=custom   额外截一张独立战斗面板

var _out := "res://build/shots/menu.png"
var _open := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--open="):
			_open = a.substr(7)
	_run()


func _run() -> void:
	# 默认按 project.godot 里 window_*_override 的实际窗口尺寸截图；
	# 传 --size=WxH 可覆盖（放大到 1080P 便于与设计稿对齐检查）。
	var w := 1280
	var h := 720
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--size="):
			var parts := a.substr(7).split("x")
			if parts.size() == 2:
				w = int(parts[0])
				h = int(parts[1])
	DisplayServer.window_set_size(Vector2i(w, h))
	await get_tree().process_frame
	var menu: Node = load("res://scenes/main_menu/main_menu.tscn").instantiate()
	add_child(menu)

	for i in 20:
		await get_tree().process_frame

	await _shoot(_out)

	if _open == "hq":
		menu.call("_open_hq_dialog")
		for i in 12:
			await get_tree().process_frame
		await _shoot(_out.get_basename() + "_hq.png")
	elif _open == "custom":
		var cp: Variant = menu.get("_custom_panel")
		if cp != null:
			cp.show()
		for i in 12:
			await get_tree().process_frame
		await _shoot(_out.get_basename() + "_custom.png")

	get_tree().quit(0)


func _shoot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img == null:
		print("[CAPTURE] 拿不到画面")
		return
	var real := ProjectSettings.globalize_path(path) if path.begins_with("res://") else path
	DirAccess.make_dir_recursive_absolute(real.get_base_dir())
	var err := img.save_png(real)
	print("[CAPTURE] -> %s (err=%d)" % [real, err])
