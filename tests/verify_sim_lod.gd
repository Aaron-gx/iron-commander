extends SceneTree

## 分级模拟（sim LOD）与战略缩放图标化的行为护栏。
##
## 用法：godot --headless --path iron_commander --script res://tests/verify_sim_lod.gd
##
## 这一层守的是三类**静默失效**（它们不会报错，只会让画面或逻辑悄悄不对）：
##   1. headless 训练/手工步进必须回退到逐帧全量，否则训练结果会随这条规则漂移；
##   2. 关闭分级开关时必须等于"所有单位全频"，否则分级就变成了不可关闭的行为改动；
##   3. 战略视图下不允许出现"该可见却什么都不显示"的单位（模型与图标同时没有）。
##      这是玩家看到的"凭空消失"，也正是 LOD 不变量回归一直在盯的东西。

const SCENE := "res://scenes/demo/grand_battlefield_3d.tscn"

var _pass := 0
var _fail := 0
var _running := false


func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok:
		_pass += 1
	else:
		_fail += 1


func _initialize() -> void:
	_running = true


func _process(_delta: float) -> bool:
	if _running:
		_running = false
		_run()
	return false


func _run() -> void:
	var b: Node3D = load(SCENE).instantiate()
	root.add_child(b)
	# 分帧构建在直接 add_child 时是同步的，但场景初始化仍需几帧才稳定。
	await create_timer(1.5).timeout

	var squads: Array = b.get("squads")
	_check(squads.size() > 0, "场景已构建单位（%d）" % squads.size())

	# ---- 1. 开关与确定性回退 ----
	_check(bool(b.get("sim_fixed_tick")), "默认启用固定步长模拟")
	_check(bool(b.get("sim_lod_enabled")), "默认启用分级模拟")
	b.set("headless_simulation", true)
	_check(not bool(b.call("_sim_decoupled")), "headless 训练路径强制回退（不做解耦与分级）")
	b.set("headless_simulation", false)
	_check(bool(b.call("_sim_decoupled")), "非 headless 时启用解耦")

	var camera: Camera3D = b.get_node("BattlefieldCamera")
	# 相机不再自动跑：本测试要手工摆放它来构造距离，_process 的边界夹取会把位置改回去。
	camera.set_process(false)

	# ---- 2. 关闭分级 = 全频（分级必须是可关闭的） ----
	b.set("sim_lod_enabled", false)
	b.call("_update_soldier_lod")
	var counts: Dictionary = b.get("_sim_tier_counts")
	_check(int(counts["full"]) == squads.size(),
		"关闭分级后所有单位都是全频（%d/%d）" % [int(counts["full"]), squads.size()])

	# ---- 3. 开启分级 + 相机远离部队 = 出现非全频档 ----
	b.set("sim_lod_enabled", true)
	camera.global_position = Vector3(-3300.0, 600.0, -2500.0)
	b.call("_update_soldier_lod")
	counts = b.get("_sim_tier_counts")
	var non_full := int(counts["half"]) + int(counts["quarter"]) + int(counts["sleep"])
	_check(non_full > 0, "相机远离部队时出现非全频档（半 %d / 四 %d / 睡 %d）"
		% [int(counts["half"]), int(counts["quarter"]), int(counts["sleep"])])

	# ---- 4. 交战单位保底全频 ----
	var anchor := -1
	for id in squads.size():
		if bool(squads[id].alive):
			anchor = id
			break
	_check(anchor >= 0, "存在存活单位可作为目标锚点")
	var far_id := -1
	for id in squads.size():
		if bool(squads[id].alive) and int(squads[id].get("sim_tier", 0)) != 0:
			far_id = id
			break
	_check(far_id >= 0, "存在被降频的单位用于验证保底规则")
	if far_id >= 0 and anchor >= 0:
		var far_unit: Dictionary = squads[far_id]
		var was_tier := int(far_unit.get("sim_tier", 0))
		far_unit.target = anchor
		b.call("_update_soldier_lod")
		_check(int(far_unit.get("sim_tier", 0)) == 0,
			"交战中的单位被强制为全频（原档位 %d）" % was_tier)
		far_unit.target = -1
		b.call("_update_soldier_lod")

	# ---- 5. 战略缩放：高空镜头下远处单位改为图标 ----
	camera.global_position = Vector3(0.0, 2000.0, 0.0)
	b.call("_update_soldier_lod")
	_check(bool(b.get("_strategic_mode")), "镜头高于阈值时进入战略视图")
	var icons = b.get("_strategic_icons")
	_check(icons != null, "战略图标层已建立")
	var icon_count := int(b.get("_strategic_count"))
	_check(icon_count > 0, "战略视图下有单位被图标化（%d）" % icon_count)
	if icons != null:
		_check(icons.shown_count() == icon_count,
			"图标层实际显示数与统计一致（层 %d / 统计 %d）" % [icons.shown_count(), icon_count])

	# 不变量：被图标化的单位仍然必须被判定为"有可见表现"，绝不能是 NONE。
	var missing := 0
	for id in squads.size():
		var u: Dictionary = squads[id]
		if not (bool(u.alive) and bool(b.call("is_visible_to_player", u))):
			continue
		if bool(u.get("possessed", false)):
			continue
		if int(b.call("unit_view_state", id)) == 0:
			missing += 1
	_check(missing == 0, "战略视图下不存在'该可见却什么都不显示'的单位（bad=%d）" % missing)

	# ---- 6. 降回低空：图标必须全部收起 ----
	camera.global_position = Vector3(0.0, 400.0, 0.0)
	b.call("_update_soldier_lod")
	_check(not bool(b.get("_strategic_mode")), "镜头降回后退出战略视图")
	_check(int(b.get("_strategic_count")) == 0, "退出战略视图后不再有单位处于图标表现")
	if icons != null:
		_check(icons.shown_count() == 0, "退出战略视图后图标层已全部收起")

	print("SIM_LOD RESULT passed=%d failed=%d" % [_pass, _fail])
	if is_instance_valid(b):
		b.queue_free()
	quit()
