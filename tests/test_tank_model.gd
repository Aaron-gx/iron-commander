extends Node

const Tank = preload("res://scripts/demo/tank_model_3d.gd")
var failures := 0
var passed := 0


func _ready() -> void:
	var model := Tank.create()
	add_child(model)
	model.set_process(false)
	check(model.has_node("Turret/GunPitch/MainGun/Muzzle"), "炮塔 → 俯仰轴 → 炮管 → 炮口层级完整")
	check(model.has_node("Tracks/LeftTread00") and model.has_node("Tracks/RightTread55"), "左右履带为独立履带板")
	check(model.has_node("Tracks/LeftRoadWheel6") and model.has_node("Tracks/RightRoadWheel6"), "两侧七组负重轮存在")
	var hull_before: Transform3D = model.get_node("Chassis").transform
	model.aim_at(Vector3(0, 34, 100))
	check(absf(model.turret.rotation.y + PI / 2) < 0.01, "正 Z 目标炮塔指向正确")
	check(model.get_node("Chassis").transform == hull_before, "炮塔旋转不带动车体")
	model.aim_at(Vector3(0, 34, -100))
	check(absf(model.turret.rotation.y - PI / 2) < 0.01, "负 Z 目标炮塔指向正确")
	model.set_gun_speed(100)
	model._process(1.0)
	check(is_equal_approx(model.gun_pitch.rotation.z, deg_to_rad(16)), "炮管抬高限位 +16°")
	model.set_gun_speed(-100)
	model._process(1.0)
	check(is_equal_approx(model.gun_pitch.rotation.z, deg_to_rad(-8)), "炮管压低限位 −8°")
	model.set_gun_speed(0)
	model.turret.rotation.y = 0
	model.gun_pitch.rotation.z = 0
	check(model.get_muzzle_world_position().distance_to(Vector3(59, 34, 0)) < 0.01, "炮口世界坐标随炮控层级正确转换")
	check(model.get_node("RigAnimations").has_animation("turret_360"), "360° 转塔演示动画可用")
	check(model.get_node("RigAnimations").has_animation("gun_elevation"), "炮管俯仰演示动画可用")
	var packed: PackedScene = load("res://assets/models/tank/iron_medium_tank.tscn")
	var saved: Node = packed.instantiate()
	var count_before := count_meshes(saved)
	add_child(saved)
	check(count_meshes(saved) == count_before, "原生模型重载不重复生成几何体")
	check(saved.get("turret") != null and saved.get("gun_pitch") != null, "原生模型重载后炮控引用有效")
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var err := document.append_from_file("res://assets/models/tank/iron_medium_tank.glb", state)
	check(err == OK, "GLB 文件可重新解析")
	if err == OK:
		var glb_scene := document.generate_scene(state)
		check(count_meshes(glb_scene) > 200, "GLB 保留细分建模部件")
		check(glb_scene.find_child("GunPitch", true, false) != null, "GLB 保留炮管俯仰枢轴")
		glb_scene.free()
	print("[TANK_TEST] 通过 %d / 失败 %d" % [passed, failures])
	get_tree().quit(0 if failures == 0 else 1)


func count_meshes(node: Node) -> int:
	var count := 1 if node is MeshInstance3D else 0
	for child in node.get_children(): count += count_meshes(child)
	return count


func check(ok: bool, message: String) -> void:
	if ok:
		passed += 1
		print("[PASS] " + message)
	else:
		failures += 1
		print("[FAIL] " + message)
