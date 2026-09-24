extends RefCounted
## 步兵手持武器族：rifle/mg/antitank/mortar/sniper/engineer/medic/radio/assault。
## 约定：+X 枪口方向，Muzzle 为 Marker3D（开火口），挂在 Torso/Weapon 下。
const Kit = preload("res://scripts/models/kit.gd")
const Sculpt = preload("res://scripts/demo/sculpted_meshes.gd")


static func _cyl(parent: Node3D, name: String, p: Vector3, r: float, h: float, mat: Variant, sides := 10) -> MeshInstance3D:
	return Kit.cylinder(parent, name, p, r, h, mat, -1, sides)


static func _extrude(parent: Node3D, name: String, outline: PackedVector2Array, width: float, mat: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = name
	node.mesh = Sculpt.extrude(outline, width)
	node.material_override = Kit.material(mat)
	parent.add_child(node)
	return node


## 返回武器节点（root.name="Weapon"），含 Muzzle Marker3D。
static func build(kind: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Weapon"
	match kind:
		"antitank": _rpg(root)
		"engineer": _engineer(root)
		"mortar": _mortar_tube(root)
		"mg": _machine_gun(root)
		"sniper": _rifle(root, true)
		"assault": _rifle(root, false, true)
		_: _rifle(root, false, false)
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = _muzzle_pos(kind)
	root.add_child(muzzle)
	return root


static func _muzzle_pos(kind: String) -> Vector3:
	match kind:
		"antitank": return Vector3(10, 0, 0)
		"sniper": return Vector3(11, 0, 0)
		"mg": return Vector3(8, 0, 0)
		"mortar": return Vector3(8, 8, 0)
		"engineer": return Vector3(7, -6, 0)
		_: return Vector3(5, 0, 0)


## RPG 火箭筒：发射筒 + 弹头 + 瞄具 + 握把 + 保险。
static func _rpg(root: Node3D) -> void:
	Kit.rod(root, "LauncherTube", Vector3(-5, 0, 0), Vector3(9, 0, 0), 0.9, "armor")
	# 前后喇叭口。
	_cyl(root, "VentBell", Vector3(-5.5, 0, 0), 1.4, 1.5, "dark").rotation.z = -PI * 0.5
	_cyl(root, "FrontBell", Vector3(9.5, 0, 0), 1.6, 1.8, "dark", 0.9).rotation.z = -PI * 0.5
	# 超口径破甲弹头（前端锥形 + 安定翼）。
	_cyl(root, "WarheadBody", Vector3(11, 0, 0), 1.5, 3.5, "camo", 0.3).rotation.z = -PI * 0.5
	for i in 4:
		var fin := Kit.box(root, "Fin", Vector3(9.8, 0, 0), Vector3(1.6, 0.15, 3.4), "metal")
		fin.rotation.x = i * PI * 0.5
	# 光学瞄具 + 握把 + 肩托。
	Kit.box(root, "SightMount", Vector3(0, 1.4, 0), Vector3(1.5, 0.8, 0.8), "metal")
	_cyl(root, "SightTube", Vector3(0.5, 2.0, 0), 0.5, 2.5, "glass").rotation.z = PI * 0.5
	Kit.box(root, "ForeGrip", Vector3(3, -1.2, 0), Vector3(0.7, 1.8, 0.7), "dark")
	Kit.box(root, "RearGrip", Vector3(-3.5, -1.0, 0), Vector3(0.7, 1.5, 0.7), "dark").rotation.z = 0.2
	Kit.box(root, "ShoulderPad", Vector3(-4.2, 0.5, 0), Vector3(1.0, 1.5, 2.0), "dark")


## 工兵：探雷器（长杆 + 探测盘）+ 炸药包。
static func _engineer(root: Node3D) -> void:
	Kit.rod(root, "DetectorStem", Vector3(0, 0, 0), Vector3(7, -7, 0), 0.18, "metal")
	_cyl(root, "DetectorCoil", Vector3(7.8, -7.5, 0), 2.6, 0.4, "dark", 16)
	Kit.box(root, "DetectorBody", Vector3(0, 0.5, 0), Vector3(1.5, 1.0, 1.0), "metal")
	# 背负炸药包。
	Kit.box(root, "ChargeSatchel", Vector3(-2, -1, 2), Vector3(3.0, 3.0, 2.0), "camo")
	for z in [-1, 1]:
		Kit.box(root, "SatchelStrap", Vector3(-2, -1, 2 + z), Vector3(3.2, 3.2, 0.3), "dark")
	Kit.rod(root, "Detonator", Vector3(-2, 1, 2), Vector3(-1, 2.5, 2), 0.15, "metal")


## 迫击炮（手持座钣与炮管示意，实际部署在地面）。
static func _mortar_tube(root: Node3D) -> void:
	Kit.rod(root, "CarryTube", Vector3(0, 0, 0), Vector3(10, 6, 0), 0.9, "metal")
	_cyl(root, "BasePlate", Vector3(-1, -1, 0), 2.5, 0.5, "armor", 12)


## 通用步枪：枪托/机匣轮廓、护木、弹匣、瞄具、枪口。
static func _rifle(root: Node3D, sniper := false, assault := false) -> void:
	var length := 15.0 if sniper else 10.5 if assault else 9.5
	# 枪托（轮廓挤出）。
	_extrude(root, "Stock", PackedVector2Array([
		Vector2(-5.2, -1.1), Vector2(-5.2, 0.9), Vector2(-3.0, 0.9), Vector2(-1.6, 0.5),
		Vector2(-1.6, -0.3), Vector2(-3.6, -0.5), Vector2(-4.0, -1.1)
	]), 0.8, "wood" if sniper else "dark")
	# 机匣（轮廓挤出，含抛壳窗）。
	_extrude(root, "Receiver", PackedVector2Array([
		Vector2(-2.0, -0.6), Vector2(-2.0, 0.55), Vector2(-1.4, 0.85), Vector2(1.9, 0.85),
		Vector2(2.4, 0.4), Vector2(2.1, -0.6)
	]), 0.9, "metal")
	# 护木（含散热孔）。
	Kit.box(root, "Handguard", Vector3(3.2, 0.05, 0), Vector3(2.6, 0.9, 0.85), "dark")
	for i in 5:
		for side in [-1, 1]:
			Kit.box(root, "VentSlot", Vector3(2.3 + i * 0.45, 0.1, side * 0.44), Vector3(0.22, 0.3, 0.04), "dark")
	# 导轨齿。
	for i in 9:
		Kit.box(root, "RailTooth", Vector3(-1.4 + i * 0.55, 0.85, 0), Vector3(0.22, 0.18, 0.9), "metal")
	Kit.box(root, "EjectionPort", Vector3(0.3, 0.2, 0.44), Vector3(1.2, 0.35, 0.05), "dark")
	Kit.rod(root, "ChargingHandle", Vector3(-0.7, 0.4, 0), Vector3(-0.7, 0.4, 0.8), 0.1, "metal")
	# 枪管 + 准星 + 枪口。
	Kit.rod(root, "Barrel", Vector3(2.2, 0.1, 0), Vector3(length - 4, 0.1, 0), 0.22, "metal")
	Kit.box(root, "FrontSight", Vector3(length - 4.5, 0.7, 0), Vector3(0.4, 0.9, 0.4), "metal")
	_cyl(root, "MuzzleBrake", Vector3(length - 3.6, 0.1, 0), 0.32, 0.7, "metal").rotation.z = -PI * 0.5
	_cyl(root, "Bore", Vector3(length - 3.25, 0.1, 0), 0.18, 0.03, "dark").rotation.z = -PI * 0.5
	# 弹匣（轮廓挤出，弧度）。
	_extrude(root, "Magazine", PackedVector2Array([
		Vector2(0.2, -0.4), Vector2(1.3, -0.4), Vector2(1.4, -1.5), Vector2(1.9, -2.5),
		Vector2(0.9, -2.7), Vector2(0.3, -1.6)
	]), 0.6, "dark")
	# 扳机护圈 + 扳机 + 握把。
	for side in [-1, 1]:
		Kit.rod(root, "TriggerGuard", Vector3(-1.4, -0.7, side * 0.3), Vector3(-1.1, -1.4, side * 0.3), 0.08, "metal")
		Kit.rod(root, "TriggerGuardB", Vector3(-1.1, -1.4, side * 0.3), Vector3(0, -1.4, side * 0.3), 0.08, "metal")
	Kit.rod(root, "Trigger", Vector3(-0.6, -0.5, 0), Vector3(-0.4, -1.1, 0), 0.09, "metal")
	Kit.box(root, "PistolGrip", Vector3(-1.0, -1.1, 0), Vector3(0.6, 1.8, 0.7), "dark").rotation.z = 0.22
	# 瞄具。
	if sniper:
		Kit.rod(root, "Scope", Vector3(-0.5, 1.5, 0), Vector3(3.5, 1.5, 0), 0.55, "dark")
		Kit.sphere(root, "ScopeLens", Vector3(3.5, 1.5, 0), Vector3(0.12, 0.4, 0.4), "glass")
		Kit.box(root, "ScopeMount", Vector3(0.5, 1.0, 0), Vector3(0.5, 0.8, 0.5), "metal")
	elif assault:
		for side in [-1, 1]:
			Kit.box(root, "ReflexFrame", Vector3(0.5, 1.25, side * 0.45), Vector3(0.3, 0.8, 0.12), "metal")
		Kit.box(root, "ReflexTop", Vector3(0.5, 1.68, 0), Vector3(0.3, 0.12, 1.0), "metal")
		Kit.sphere(root, "ReflexLens", Vector3(0.5, 1.45, 0), Vector3(0.1, 0.35, 0.35), "glass")


## 通用机枪：重管、两脚架、弹链箱、枪托、瞄具。
static func _machine_gun(root: Node3D) -> void:
	var length := 12.5
	_extrude(root, "Receiver", PackedVector2Array([
		Vector2(-2.2, -0.7), Vector2(-2.2, 0.6), Vector2(-1.5, 0.9), Vector2(2.0, 0.9),
		Vector2(2.6, 0.45), Vector2(2.2, -0.7)
	]), 1.0, "metal")
	Kit.box(root, "Handguard", Vector3(3.4, 0.05, 0), Vector3(3.0, 1.0, 0.9), "dark")
	for i in 6:
		for side in [-1, 1]:
			Kit.box(root, "CoolingSlot", Vector3(2.4 + i * 0.42, 0.1, side * 0.47), Vector3(0.22, 0.3, 0.04), "dark")
	Kit.rod(root, "Barrel", Vector3(2.4, 0.1, 0), Vector3(length - 3, 0.1, 0), 0.3, "metal")
	_cyl(root, "BarrelShroud", Vector3(length - 6, 0.1, 0), 0.5, 4.0, "metal").rotation.z = PI * 0.5
	_cyl(root, "MuzzleBrake", Vector3(length - 2.8, 0.1, 0), 0.36, 0.8, "metal").rotation.z = -PI * 0.5
	# 弹链箱 + 帆布弹链。
	Kit.box(root, "AmmoBox", Vector3(-0.5, -1.5, 1.6), Vector3(2.6, 3.0, 2.0), "armor")
	for i in 4:
		Kit.box(root, "BeltLink", Vector3(0.3 + i * 0.5, -0.6 - i * 0.15, 1.0), Vector3(0.4, 0.2, 0.5), "brass")
	# 两脚架。
	for side in [-1, 1]:
		Kit.rod(root, "Bipod", Vector3(4.5, 0, 0), Vector3(6.5, -4.0, side * 2.2), 0.2, "metal")
		Kit.box(root, "BipodFoot", Vector3(6.5, -4.1, side * 2.2), Vector3(0.5, 0.3, 0.5), "metal")
	# 枪托 + 提把 + 简易瞄具。
	_extrude(root, "Stock", PackedVector2Array([
		Vector2(-5.0, -1.0), Vector2(-5.0, 0.9), Vector2(-3.0, 0.9), Vector2(-1.8, 0.5),
		Vector2(-1.8, -0.3), Vector2(-3.5, -0.5), Vector2(-3.9, -1.0)
	]), 0.85, "dark")
	Kit.rod(root, "CarryHandle", Vector3(-0.5, 1.2, 0), Vector3(2.0, 1.2, 0), 0.15, "metal")
	Kit.box(root, "RearSight", Vector3(-1.0, 1.1, 0), Vector3(0.5, 0.6, 0.5), "metal")
	Kit.box(root, "PistolGrip", Vector3(-1.0, -1.1, 0), Vector3(0.65, 1.8, 0.7), "dark").rotation.z = 0.22
	Kit.rod(root, "Trigger", Vector3(-0.6, -0.5, 0), Vector3(-0.4, -1.0, 0), 0.09, "metal")
