extends Node
## 单兵表现（高模 / impostor）不变量回归。
##
## 要守住的不变量：
##   应当可见的单位（存活 + 已被我方发现 + 未被玩家第一人称接管），
##   在任意相机位姿与任意画质档位下，必须**恰好**显示一种表现 ——
##   要么高模、要么 impostor，绝不允许两者同时被隐藏。
##
## 这是「敌人凭空消失」的机器可验证形式。迷雾导致的不可见是设计行为
## （未被侦察到的敌人本就不该看见），不在本用例的失败范围内；
## 迷雾之外的任何 NONE 都是渲染侧缺陷。
##
## 运行：
##   Godot_v4.7.2-stable_win64_console.exe --path <项目> res://tests/test_unit_visibility.tscn

const Battle = preload("res://scripts/demo/regiment_battle.gd")

## 与 regiment_battle.gd 的 enum View 顺序一致（避开在测试里引用实例上的枚举）。
const VIEW_NONE := 0
const VIEW_IMPOSTOR := 1
const VIEW_MODEL := 2

var b: Node3D
var passed := 0
var failed := 0


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok: passed += 1
	else: failed += 1


func _ready() -> void:
	b = Battle.new()
	# 验收必须与可变的训练产物解耦：固定跑出厂默认档案。

	b.use_trained_profiles = false
	add_child(b)
	b.set_process(false)
	await get_tree().process_frame
	_run()
	print("VISIBILITY RESULT passed=%d failed=%d" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _camera() -> Camera3D:
	var camera: Camera3D = b.get_viewport().get_camera_3d()
	if camera == null:
		camera = b.get_node_or_null("BattlefieldCamera") as Camera3D
		if camera != null: camera.current = true
	return camera


func _find_infantry(allied: bool, near: Vector3) -> int:
	var best := -1
	var best_distance := INF
	for id in b.squads.size():
		var u: Dictionary = b.squads[id]
		if not u.alive or u.allied != allied or not u.kind in b.Models.INFANTRY: continue
		var distance: float = b._flat_distance(u.node.position, near)
		if distance < best_distance:
			best_distance = distance
			best = id
	return best


## 把所有应当可见的单位都过一遍，返回违反不变量的单位 id。
func _violations() -> Array:
	var bad: Array = []
	for id in b.squads.size():
		var u: Dictionary = b.squads[id]
		var presentable: bool = u.alive and b.is_visible_to_player(u) and not u.get("possessed", false)
		var state: int = b.unit_view_state(id)
		if presentable and state == VIEW_NONE: bad.append(id)
		if not presentable and state != VIEW_NONE: bad.append(id)
	return bad


func _place_on_ground(u: Dictionary, x: float, z: float) -> void:
	u.node.position = Vector3(x, b.surface_height(x, z), z)


func _run() -> void:
	check(b.soldier_lod != null, "单兵 impostor 容器已建立")
	check(b.allied_initial == b.enemy_initial,
		"初始兵力严格相等：我军 %d / 敌军 %d" % [b.allied_initial, b.enemy_initial])
	# 9 个步兵兵种 × 敌我两方 = 18 套模板。必须构建期就备好，否则第一次跨过
	# 细节距离要当场实例化 glb、并重建整支步枪的几十个零件（那一帧就是卡顿与空窗）。
	check(b._detail_templates.size() >= 18,
		"高模模板已预热 %d 套（期望 ≥18）" % b._detail_templates.size())
	var camera := _camera()
	if camera == null:
		check(false, "找不到战场相机，无法继续")
		return

	# ---- 1. 把镜头架到我方步兵堆里：应当出现高模，且不变量成立 ----
	var ally := _find_infantry(true, Vector3.ZERO)
	if ally < 0:
		check(false, "找不到我方步兵，无法继续")
		return
	var center: Vector3 = b.squads[ally].node.position
	camera.position = center + Vector3(180.0, 120.0, 180.0)
	camera.look_at(center + Vector3.UP * 8.0)
	b._update_soldier_lod()
	check(b.detail_count > 0,
		"镜头贴到我方步兵时点亮了 %d 个高模（impostor %d）" % [b.detail_count, b.detail_impostor_count])
	check(_violations().is_empty(), "我方视角下没有「两种表现同时隐藏」的单位")
	check(int(b.lod_invariant_fixes) == 0, "兜底检查未被触发（lod_invariant_fixes=0）")

	# ---- 2. 高模确实完整可渲染：模板复用路径不能丢骨架与网格 ----
	var kind: String = b.squads[ally].kind
	var first_model: Node3D = b._detail_model(kind, true)
	var second_model: Node3D = b._detail_model(kind, true)
	check(_has_renderable_mesh(first_model) and _has_renderable_mesh(second_model),
		"%s 的模板两次实例化都带可渲染网格（复用不丢蒙皮）" % kind)
	first_model.free()
	second_model.free()

	# ---- 3. 敌人：走到我方近旁被发现后，必须被表现，不允许凭空消失 ----
	var foe := _find_infantry(false, center)
	if foe < 0:
		check(false, "找不到敌方步兵，无法验证发现后的表现")
	else:
		var fu: Dictionary = b.squads[foe]
		_place_on_ground(fu, center.x + 60.0, center.z)
		b._spot_cache.clear()
		b.visible_contacts.clear()
		b._update_intelligence(0, b.squads.size())
		check(b.is_visible_to_player(fu), "贴到我方 280 米内的敌人被立即发现（近距免检）")
		b._update_soldier_lod()
		var foe_state: int = b.unit_view_state(foe)
		check(foe_state != VIEW_NONE,
			"已发现的敌人接近镜头时被正常表现（state=%d，2=高模 1=impostor）" % foe_state)
		check(fu.node.visible, "已发现的敌人节点可见")
		check(_violations().is_empty(), "敌我混在一起时不变量依然成立")

		# ---- 4. 迷雾语义保持：同一敌人挪到无人观察的远角，就不该被表现 ----
		_place_on_ground(fu, -7000.0, 5300.0)
		b._spot_cache.clear()
		b.visible_contacts.clear()
		b._update_intelligence(0, b.squads.size())
		check(not b.is_visible_to_player(fu), "远离我方且无人观察的敌人不在可见集里")
		b._update_soldier_lod()
		check(b.unit_view_state(foe) == VIEW_NONE, "未被侦察到的敌人仍不可见（战争迷雾按设计保留）")
		check(not fu.node.visible, "未被侦察到的敌人节点隐藏（迷雾语义未被改动）")

	# ---- 5. 迟滞：进入阈值与退出阈值之间，保状态而不是反复弹跳 ----
	var probe: Dictionary = b.squads[ally]
	_place_on_ground(probe, camera.position.x + 640.0, camera.position.z)
	check(is_equal_approx(b._flat_distance(camera.position, probe.node.position), 640.0),
		"探针与相机的水平距离正好 640 米")
	probe.detail_model_on = false
	var want_when_off: bool = b._wants_model(probe, camera)
	probe.detail_model_on = true
	var want_when_on: bool = b._wants_model(probe, camera)
	check(not want_when_off and want_when_on,
		"640 米落在迟滞带内：关着时维持 impostor、开着时维持高模（不闪烁）")
	probe.detail_model_on = false
	_place_on_ground(probe, center.x, center.z)

	# ---- 6. 任意相机位姿都不得产生 NONE ----
	var poses: Array = [
		Vector3(-6200.0, 900.0, 5200.0),
		Vector3(120.0, 2400.0, 120.0),
		Vector3(-980.0, 515.0, 940.0),
	]
	for pose in poses:
		camera.position = pose
		camera.look_at(Vector3.ZERO, Vector3.UP)
		b._update_soldier_lod()
		var bad: Array = _violations()
		check(bad.is_empty(), "相机位姿 %s 下不变量成立（违规 %d 个）" % [str(pose), bad.size()])

	# ---- 7. 低画质档位也不能把应当可见的单位隐藏掉 ----
	b.apply_quality_level(0)
	check(int(b.lod_invariant_fixes) == 0, "切到低画质档位后兜底检查仍为 0")
	camera.position = center + Vector3(180.0, 120.0, 180.0)
	camera.look_at(center + Vector3.UP * 8.0)
	b._update_soldier_lod()
	check(_violations().is_empty(), "低画质档位下没有「两种表现同时隐藏」的单位")
	check(b.detail_count > 0 and b.detail_count <= 24,
		"低画质档位同屏高模被限到 %d 个（上限 24）" % b.detail_count)
	b.apply_quality_level(2)

	# ---- 8. 每帧的移动同步趟也不得制造 NONE ----
	for u in b.squads:
		if u.alive: u.moved = true
	b._sync_soldier_transforms()
	check(_violations().is_empty(), "每帧同步趟之后不变量依然成立")


## 模型里必须至少有一处真正可绘制的网格：模板打包/实例化一旦丢了蒙皮或网格，
## 单位就会以「高模状态」静默变成看不见 —— 这正是要防的那类回归。
func _has_renderable_mesh(model: Node3D) -> bool:
	if model == null: return false
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance: MeshInstance3D = node
		if mesh_instance.mesh != null and mesh_instance.mesh.get_surface_count() > 0: return true
	return false
