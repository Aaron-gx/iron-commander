extends RefCounted
## 飞机族：fighter/attack_plane/bomber/uav/helicopter。
## 约定：+X 机头方向，机腹/起落架最低点 Y≈0（地面停放姿态），Rotor 为直升机旋翼枢轴。
const Kit = preload("res://scripts/models/kit.gd")


static func _cyl(parent: Node3D, name: String, p: Vector3, r: float, h: float, mat: Variant, sides := 12) -> MeshInstance3D:
	return Kit.cylinder(parent, name, p, r, h, mat, -1, sides)


## 机身截面 loft：rings 为 Vector4(x位置, 半径Y, 半径Z, 中心高偏移)。
## loft 原生沿 Y 堆叠，绕 Z 轴 -90° 转成沿 X 的机身。
static func _fuselage(root: Node3D, name: String, rings: Array, mat: Variant) -> MeshInstance3D:
	var typed: Array[Vector4] = []
	for r in rings:
		var v: Vector4 = r
		typed.append(Vector4(v.x, v.y, v.z, -v.w))
	var node := Kit.loft(root, name, typed, mat, 20)
	node.rotation.z = -PI * 0.5
	return node


## 下单翼战斗机（含进气道、垂尾、平尾、座舱盖、翼下挂架）。
static func build_fighter(root: Node3D) -> void:
	# 机身（前细后粗的截面序列）。
	_fuselage(root, "Fuselage", [
		Vector4(28, 2.5, 2.5, 9), Vector4(18, 4.2, 4.0, 8.8), Vector4(4, 4.6, 4.4, 8.5),
		Vector4(-12, 4.4, 4.2, 8.0), Vector4(-24, 3.8, 3.6, 7.5), Vector4(-32, 3.0, 2.6, 7.0)
	], "concrete")
	# 座舱盖（前上凸起玻璃）。
	_fuselage(root, "Canopy", [
		Vector4(18, 2.0, 1.8, 11.5), Vector4(14, 2.6, 2.2, 13.5), Vector4(8, 2.2, 1.8, 13.0)
	], "glass")
	# 两侧进气道（楔形体 + 进气口）。
	for side in [-1, 1]:
		Kit.box(root, "Intake", Vector3(6, 7, side * 5.5), Vector3(10.0, 3.0, 3.5), "armor")
		Kit.box(root, "IntakeLip", Vector3(11.5, 7, side * 5.5), Vector3(1.0, 2.6, 3.2), "dark")
	# 下单翼（后掠，带翼尖挂架）。
	for side in [-1, 1]:
		Kit.wing(root, "MainWing", [
			Vector3(14, 8, side * 4.0), Vector3(-6, 8, side * 4.5), Vector3(-16, 8, side * 19.0), Vector3(-4, 8, side * 19.0)
		], "concrete")
		# 翼下挂架与格斗弹。
		Kit.box(root, "Pylon", Vector3(-4, 7, side * 12), Vector3(4.0, 1.2, 1.6), "metal")
		Kit.rod(root, "Missile", Vector3(-3, 6.2, side * 12), Vector3(10, 6.2, side * 12), 0.55, "white")
	# 水平尾翼。
	for side in [-1, 1]:
		Kit.wing(root, "Tailplane", [
			Vector3(-24, 8, side * 2), Vector3(-32, 8, side * 2), Vector3(-33, 8, side * 9), Vector3(-27, 8, side * 9)
		], "concrete")
	# 双垂尾（外倾）。
	for side in [-1, 1]:
		var fin := Kit.profile(root, "TailFin", [Vector2(-33, 8), Vector2(-25, 8), Vector2(-27, 20), Vector2(-31, 20)], 0.8, "concrete")
		fin.position.z = side * 3.5
		fin.rotation.y = side * deg_to_rad(10.0)
	# 发动机尾喷口。
	for side in [-1, 1]:
		_cyl(root, "Nozzle", Vector3(-32, 8, side * 2.5), 1.8, 4.0, "metal", 12).rotation.z = PI * 0.5
	# 机头空速管。
	Kit.rod(root, "Pitot", Vector3(30, 9.5, 0), Vector3(38, 9.5, 0), 0.15, "metal")
	# 起落架（放下姿态）。
	_landing_gear(root, 8.0)


## 攻击机（下单翼 + 翼下多挂架 + 机炮吊舱）。
static func build_attack(root: Node3D) -> void:
	_fuselage(root, "Fuselage", [
		Vector4(26, 2.6, 2.6, 9), Vector4(16, 4.0, 3.8, 8.6), Vector4(0, 4.4, 4.0, 8.2),
		Vector4(-14, 4.0, 3.6, 7.6), Vector4(-28, 3.2, 2.8, 7.0)
	], "armor")
	_fuselage(root, "Canopy", [
		Vector4(16, 2.0, 1.7, 11), Vector4(12, 2.4, 2.0, 13), Vector4(6, 2.0, 1.6, 12.5)
	], "glass")
	# 机身装甲澡盆（钛合金座舱装甲）。
	Kit.box(root, "ArmorTub", Vector3(10, 7.5, 0), Vector3(10.0, 2.5, 5.0), "armor")
	# 平直下单翼 + 翼下挂架 ×3/侧。
	for side in [-1, 1]:
		Kit.wing(root, "MainWing", [
			Vector3(10, 7.5, side * 4), Vector3(-10, 7.5, side * 4.5), Vector3(-14, 7.5, side * 21), Vector3(2, 7.5, side * 21)
		], "armor")
		for i in 3:
			var pz := 9.0 + i * 5.5
			Kit.box(root, "Pylon", Vector3(-2, 6.5, side * pz), Vector3(4.5, 1.2, 1.6), "metal")
			Kit.rod(root, "RocketPod", Vector3(-4, 5.7, side * pz), Vector3(6, 5.7, side * pz), 0.9, "armor")
	# 机腹机炮吊舱。
	Kit.box(root, "GunPod", Vector3(8, 5.5, 0), Vector3(12.0, 2.2, 2.6), "dark")
	Kit.rod(root, "GunBarrel", Vector3(12, 5.5, 0), Vector3(22, 5.5, 0), 0.4, "metal")
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(22, 5.5, 0)
	root.add_child(muzzle)
	# 尾翼。
	for side in [-1, 1]:
		Kit.wing(root, "Tailplane", [
			Vector3(-22, 8, side * 2), Vector3(-30, 8, side * 2), Vector3(-31, 8, side * 8), Vector3(-26, 8, side * 8)
		], "armor")
	var fin := Kit.profile(root, "TailFin", [Vector2(-31, 8), Vector2(-23, 8), Vector2(-25, 19), Vector2(-29, 19)], 0.8, "armor")
	_cyl(root, "Nozzle", Vector3(-29, 8, 0), 1.9, 4.5, "metal", 12).rotation.z = PI * 0.5
	_landing_gear(root, 7.5)


## 轰炸机（大展弦比 + 弹舱 + 多发）。
static func build_bomber(root: Node3D) -> void:
	_fuselage(root, "Fuselage", [
		Vector4(36, 3.0, 3.0, 9), Vector4(20, 5.0, 4.6, 9), Vector4(0, 5.6, 5.0, 8.5),
		Vector4(-20, 5.2, 4.6, 8.0), Vector4(-38, 4.0, 3.4, 7.5), Vector4(-48, 2.6, 2.2, 7.0)
	], "concrete")
	# 机头玻璃（轰炸瞄准舱）。
	_fuselage(root, "NoseGlass", [
		Vector4(34, 2.4, 2.4, 10.5), Vector4(30, 3.0, 2.8, 12.0), Vector4(24, 2.4, 2.2, 11.0)
	], "glass")
	_fuselage(root, "Canopy", [
		Vector4(22, 2.0, 1.8, 12.5), Vector4(16, 2.4, 2.0, 14.0), Vector4(8, 2.0, 1.6, 13.0)
	], "glass")
	# 弹舱门（机腹双开）。
	Kit.box(root, "BombBayDoor", Vector3(4, 5.8, -2), Vector3(16.0, 0.5, 3.5), "armor")
	Kit.box(root, "BombBayDoor", Vector3(4, 5.8, 2), Vector3(16.0, 0.5, 3.5), "armor")
	# 大展弦比平直翼 + 翼下发动机 ×2/侧。
	for side in [-1, 1]:
		Kit.wing(root, "MainWing", [
			Vector3(12, 9, side * 5), Vector3(-16, 9, side * 5.5), Vector3(-22, 9, side * 28), Vector3(4, 9, side * 28)
		], "concrete")
		for i in 2:
			var ez := 11.0 + i * 10.0
			var nac := _cyl(root, "EngineNacelle", Vector3(-2, 6.5, side * ez), 2.6, 16.0, "armor", 14)
			nac.rotation.z = PI * 0.5
			_cyl(root, "IntakeFan", Vector3(6.5, 6.5, side * ez), 2.0, 0.8, "dark", 14).rotation.z = PI * 0.5
			_cyl(root, "Exhaust", Vector3(-10.5, 6.5, side * ez), 1.6, 1.0, "metal", 12).rotation.z = PI * 0.5
	# 尾翼（大垂尾 + 平尾）。
	for side in [-1, 1]:
		Kit.wing(root, "Tailplane", [
			Vector3(-36, 9, side * 2), Vector3(-46, 9, side * 2), Vector3(-47, 9, side * 12), Vector3(-40, 9, side * 12)
		], "concrete")
	Kit.profile(root, "TailFin", [Vector2(-46, 9), Vector2(-34, 9), Vector2(-38, 24), Vector2(-44, 24)], 1.0, "concrete")
	# 尾部自卫炮塔。
	Kit.sphere(root, "TailTurret", Vector3(-48, 9, 0), Vector3(2.2, 2.2, 2.2), "armor")
	_landing_gear(root, 8.0)


## 侦察无人机（大展弦比 + 推进式螺旋桨 + 光电球）。
static func build_uav(root: Node3D) -> void:
	_fuselage(root, "Fuselage", [
		Vector4(20, 1.8, 1.8, 8), Vector4(12, 2.8, 2.6, 8), Vector4(0, 3.0, 2.8, 7.5),
		Vector4(-16, 2.4, 2.2, 7.0), Vector4(-30, 1.6, 1.4, 6.5)
	], "concrete")
	# 光电转塔（机腹球）。
	Kit.sphere(root, "SensorBall", Vector3(14, 4.5, 0), Vector3(2.6, 2.6, 2.6), "glass")
	Kit.box(root, "SensorMount", Vector3(14, 6.8, 0), Vector3(1.2, 1.2, 1.2), "metal")
	# 大展弦比平直翼（上单翼）。
	for side in [-1, 1]:
		Kit.wing(root, "MainWing", [
			Vector3(8, 9.5, side * 2), Vector3(-4, 9.5, side * 2.5), Vector3(-6, 9.5, side * 26), Vector3(4, 9.5, side * 26)
		], "concrete")
		# 翼下小型挂架。
		Kit.box(root, "Pylon", Vector3(-2, 8.5, side * 14), Vector3(3.0, 1.0, 1.2), "metal")
	# V 型尾翼。
	for side in [-1, 1]:
		var fin := Kit.profile(root, "VTail", [Vector2(-30, 7), Vector2(-24, 7), Vector2(-26, 15), Vector2(-29, 15)], 0.7, "concrete")
		fin.position.z = side * 2.5
		fin.rotation.y = side * deg_to_rad(35.0)
	# 尾部推进式螺旋桨（竖置两叶）。
	var prop := Kit.pivot(root, "Prop", Vector3(-31, 7.5, 0))
	Kit.box(prop, "Blade", Vector3(0, 0, 0), Vector3(0.4, 16.0, 1.2), "dark")
	Kit.box(prop, "Spinner", Vector3(0, 0, 0), Vector3(1.0, 1.5, 1.5), "metal")
	_landing_gear(root, 6.5)


## 运输直升机（机身 loft + 主旋翼 + 尾梁/尾桨 + 滑橇）。
static func build_helicopter(root: Node3D) -> void:
	# 机身（前圆后收的截面序列）。
	_fuselage(root, "Fuselage", [
		Vector4(18, 4.0, 3.8, 11), Vector4(8, 5.6, 5.0, 12), Vector4(-6, 5.8, 5.2, 11.5),
		Vector4(-18, 5.0, 4.4, 10.5), Vector4(-28, 3.6, 3.0, 9.5)
	], "armor")
	# 驾驶舱风挡（两片倾角玻璃）。
	for side in [-1, 1]:
		var glass := Kit.box(root, "Windshield", Vector3(19.5, 13.5, side * 3.0), Vector3(0.6, 4.5, 5.0), "glass")
		glass.rotation.z = deg_to_rad(-22.0)
		Kit.box(root, "CockpitDoor", Vector3(14, 10.5, side * 5.4), Vector3(8.0, 6.0, 0.6), "camo")
	# 发动机短舱与排气管（机背两侧）。
	for side in [-1, 1]:
		Kit.box(root, "EnginePod", Vector3(-2, 15.5, side * 3.5), Vector3(12.0, 3.0, 3.0), "armor")
		_cyl(root, "ExhaustPipe", Vector3(-8, 15.5, side * 4.5), 0.9, 3.0, "metal", 10).rotation.x = side * deg_to_rad(80.0)
	# 尾梁 + 尾翼 + 尾桨。
	Kit.rod(root, "TailBoom", Vector3(-20, 10.5, 0), Vector3(-42, 13.0, 0), 2.6, "armor")
	Kit.profile(root, "TailFin", [Vector2(-42, 10), Vector2(-36, 10), Vector2(-38, 20), Vector2(-41, 20)], 0.8, "armor")
	for side in [-1, 1]:
		Kit.wing(root, "Stabilizer", [
			Vector3(-32, 11, side * 1), Vector3(-38, 11, side * 1), Vector3(-39, 11, side * 7), Vector3(-34, 11, side * 7)
		], "armor")
	# 主旋翼（Rotor 枢轴供运行时旋转）。
	var rotor := Kit.pivot(root, "Rotor", Vector3(-1, 17.5, 0))
	_cyl(rotor, "RotorHub", Vector3.ZERO, 1.5, 2.5, "metal", 12)
	for i in 5:
		var blade := Kit.box(rotor, "RotorBlade", Vector3.ZERO, Vector3(46, 0.5, 2.6), "dark")
		blade.rotation.y = TAU * i / 5.0
		blade.position.x = cos(blade.rotation.y) * 0
		# 每片桨叶从轮毂伸出。
		blade.position = Vector3.ZERO
		var arm := Kit.box(rotor, "BladeGrip%d" % i, Vector3.ZERO, Vector3(4.0, 0.8, 1.0), "metal")
		arm.rotation.y = TAU * i / 5.0
	# 尾桨（垂直面）。
	var tail := Kit.pivot(root, "TailRotor", Vector3(-42, 13.5, -2.2))
	for i in 3:
		var blade := Kit.box(tail, "TailBlade", Vector3.ZERO, Vector3(0.3, 7.0, 1.4), "dark")
		blade.rotation.z = TAU * i / 3.0
	# 滑橇起落架。
	for side in [-1, 1]:
		for x in [-8, 8]:
			Kit.rod(root, "GearStrut", Vector3(x, 8.5, side * 4.0), Vector3(x, 1.5, side * 7.0), 0.8, "metal")
		var skid := Kit.rod(root, "Skid", Vector3(-14, 1.2, side * 7.0), Vector3(16, 1.2, side * 7.0), 0.9, "metal")
		Kit.rod(root, "SkidTip", Vector3(16, 1.2, side * 7.0), Vector3(19, 2.2, side * 7.0), 0.9, "metal")
	# 机腹绞车与天线。
	Kit.box(root, "WinchHousing", Vector3(6, 6.5, -3), Vector3(3.0, 2.0, 2.5), "metal")
	Kit.rod(root, "WinchCable", Vector3(6, 6.5, -3), Vector3(6, 2, -3), 0.15, "dark")
	Kit.antenna(root, Vector3(-18, 12, 0), 10.0)


static func _landing_gear(root: Node3D, h: float) -> void:
	# 前三点：前单轮 + 后主双轮。
	Kit.rod(root, "NoseStrut", Vector3(22, h, 0), Vector3(22, 1.5, 0), 0.6, "metal")
	Kit.wheel(root, "NoseWheel", Vector3(22, 1.2, 0), 1.6, 1.4)
	for side in [-1, 1]:
		Kit.rod(root, "MainStrut", Vector3(-4, h, side * 5), Vector3(-4, 1.5, side * 6), 0.7, "metal")
		Kit.wheel(root, "MainWheel", Vector3(-4, 1.3, side * 6), 1.9, 1.6)
		Kit.box(root, "GearBay", Vector3(-4, h + 0.5, side * 5), Vector3(5.0, 1.0, 2.5), "dark")
