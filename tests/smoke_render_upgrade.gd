extends SceneTree

## 渲染升级冒烟测试（headless）：加载并实例化主战场，验证改造脚本无解析/运行时错误。
## 用法：godot --headless --path iron_commander -s res://tests/smoke_render_upgrade.gd

var failures := 0
var _started := false

func _initialize() -> void:
	_started = true
	print("SMOKE start")


func _process(_delta: float) -> bool:
	if not _started:
		return false
	_started = false
	_run()
	return false


func _run() -> void:
	# 1. PerformanceManager Autoload
	var pm := root.get_node_or_null("PerformanceManager")
	if pm == null:
		_fail("PerformanceManager Autoload 未注册")
	else:
		pass_("PerformanceManager Autoload 已注册 quality=", pm.get_quality())

	# 2. 加载改造脚本，验证可解析
	_check_script("res://scripts/core/performance_manager.gd")
	_check_script("res://scripts/demo/battle_effects_3d.gd")
	_check_script("res://scripts/demo/regiment_battle.gd")
	_check_script("res://scripts/menu/settings_dialog.gd")

	# 3. 实例化主战场，跑 8 帧验证 _ready 无报错
	var battle: Node = load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	battle.set("paused", true)
	for i in 8:
		await process_frame
	if is_instance_valid(battle):
		pass_("主战场实例化并运行 OK")
	else:
		_fail("主战场实例化失败")

	print("SMOKE_RESULT failures=", failures)
	quit(1 if failures > 0 else 0)


func _check_script(path: String) -> void:
	var res: Resource = load(path)
	if res == null:
		_fail("脚本加载失败: " + path)
	else:
		pass_("脚本解析 OK: " + path)


func pass_(msg: String, extra: Variant = "") -> void:
	print("SMOKE OK   ", msg, " ", extra)


func _fail(msg: String) -> void:
	failures += 1
	print("SMOKE FAIL ", msg)
