extends Node
## 战斗场景截图工具：把美术资源实际放进战场渲染一遍，用于人工验收。
##
## 必须作为「场景」运行而不是 --script，否则 project.godot 里的
## GameManager / AudioManager 自动加载不会被注册，battle_scene 无法编译。
##
## 用法：
##   Godot_v4.7.2-stable_win64_console.exe --path <项目> res://tests/capture_battle.tscn -- --mode=combined

var _mode := "combined"
var _out_path := ""
var _zoom := 0.0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out_path = a.substr(6)
		elif a.begins_with("--mode="):
			_mode = a.substr(7)
		elif a.begins_with("--zoom="):
			_zoom = float(a.substr(7))
	_run()


func _run() -> void:
	GameManager.pending_battle = _config_for(_mode)

	var battle: Node = load("res://scenes/battle/battle_scene.tscn").instantiate()
	add_child(battle)

	# 等待部署阶段构建完成
	for i in 30:
		await get_tree().process_frame

	# 可选：拉近镜头，便于检查单位与地形的贴合
	if _zoom > 0.0:
		var cam: Node = battle.get("camera") as Node
		if cam != null:
			cam.set("zoom", Vector2(_zoom, _zoom))
			cam.set("position", Vector2(1024.0, 400.0))

	# 自动部署并直接开打，跳过手操
	if battle.has_method("_auto_deploy"):
		battle._auto_deploy()
	if battle.has_method("_start_combat"):
		battle._start_combat()

	# 让战局推进一会儿，好看到单位与地形细节
	for i in 50:
		await get_tree().process_frame
	await get_tree().create_timer(0.4).timeout
	for i in 8:
		await get_tree().process_frame

	var img: Image = get_viewport().get_texture().get_image()
	if img == null:
		print("[CAPTURE] 拿不到画面")
		get_tree().quit(1)
		return

	var path := _out_path if _out_path != "" else "res://build/shots/battle_%s.png" % _mode
	if path.begins_with("res://"):
		path = ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err := img.save_png(path)
	print("[CAPTURE] %s -> %s (err=%d)" % [_mode, path, err])
	get_tree().quit(0)


func _config_for(mode: String) -> Dictionary:
	var base := {
		"tutorial": false, "random_map": false, "seed": 20260910,
		"scenario": "bridgehead", "title": "黑晓防线 · 河谷都市攻防战",
		"weather": "clear", "fog": false, "barrages": 2,
		"air_support": true, "naval_support": false,
	}
	match mode:
		"city":
			base["random_map"] = true
			base["seed"] = 30006
			base["player"] = {"infantry_rifle": 3, "infantry_mg": 2, "engineer": 1}
			base["enemy"] = {"infantry_rifle": 3, "infantry_mg": 2, "infantry_at": 1}
		"armor":
			base["player"] = {"medium_tank": 2, "light_tank": 2, "infantry_rifle": 2, "apc": 1}
			base["enemy"] = {"heavy_tank": 1, "medium_tank": 2, "infantry_at": 2, "howitzer": 1}
		"all":
			base["player"] = _all_units()
			base["enemy"] = _all_units()
		_:
			base["player"] = {"infantry_rifle": 3, "infantry_mg": 1, "infantry_mortar": 1,
				"light_tank": 1, "medium_tank": 1, "engineer": 1}
			base["enemy"] = {"infantry_rifle": 3, "infantry_mg": 1, "infantry_at": 1,
				"light_tank": 1, "medium_tank": 1}
	return base


func _all_units() -> Dictionary:
	return {
		"infantry_rifle": 2, "infantry_mg": 1, "infantry_mortar": 1,
		"infantry_at": 1, "engineer": 1, "light_tank": 1, "medium_tank": 1,
		"heavy_tank": 1, "apc": 1, "recon_car": 1, "howitzer": 1, "supply_truck": 1,
	}
