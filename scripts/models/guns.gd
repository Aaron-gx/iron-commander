extends RefCounted
## 牵引火炮族：howitzer（榴弹炮）、mortar_gun（迫击炮）。
## 约定：+X 为射向，轮子触地 Y≈0，炮闩/驻锄/防盾细节写实化。
const Kit = preload("res://scripts/models/kit.gd")


static func _cyl(parent: Node3D, name: String, p: Vector3, r: float, h: float, mat: Variant, sides := 12) -> MeshInstance3D:
	return Kit.cylinder(parent, name, p, r, h, mat, -1, sides)


## 榴弹炮：开脚式大架、防盾、复进机、身管、制退器、驻锄。
static func build_howitzer(root: Node3D) -> void:
	# 开脚大架（左右八字）。
	for side in [-1, 1]:
		var leg := Kit.pivot(root, "Trail%d" % int(side), Vector3(-2, 3, side * 4))
		leg.rotation.y = -side * deg_to_rad(24.0)
		Kit.box(leg, "TrailBeam", Vector3(-14, 1.5, 0), Vector3(28, 3.0, 3.5), "armor")
		Kit.box(leg, "Spade", Vector3(-28, 0.8, 0), Vector3(3.0, 1.6, 4.0), "metal")
		Kit.rod(leg, "TrailHandle", Vector3(-26, 3, 0), Vector3(-30, 3, 0), 0.35, "metal")
	# 连接架 + 大架固定器。
	Kit.box(root, "TrailJoint", Vector3(-1, 5, 0), Vector3(6.0, 5.0, 10.0), "metal")
	# 炮轮（带轮毂与胎纹）。
	for side in [-1, 1]:
		Kit.wheel(root, "Wheel", Vector3(-2, 6, side * 11), 5.8, 4.0)
		Kit.box(root, "WheelShroud", Vector3(-2, 12.5, side * 11), Vector3(13, 1.0, 5.0), "armor")
	# 上架 + 摇架（耳轴）。
	Kit.box(root, "UpperCarriage", Vector3(0, 14, 0), Vector3(10, 6.0, 8.0), "armor")
	for side in [-1, 1]:
		_cyl(root, "Trunnion", Vector3(0, 16, side * 5.0), 1.8, 2.0, "metal", 10).rotation.x = PI * 0.5
	# 防盾（上下两片 + 中央炮闩开口）。
	Kit.profile(root, "ShieldUpper", [Vector2(-4, 12), Vector2(4.5, 12), Vector2(4.0, 26), Vector2(-3.5, 26)], 1.2, "armor").rotation.y = PI * 0.5
	Kit.box(root, "ShieldLower", Vector3(2.5, 9, 0), Vector3(1.2, 7.0, 22.0), "armor")
	for side in [-1, 1]:
		Kit.box(root, "ShieldSide", Vector3(1.5, 19, side * 8), Vector3(4.0, 10.0, 1.2), "armor")
	# 复进机与驻退机（身管下方双筒）。
	_cyl(root, "RecoilCyl", Vector3(8, 15.5, -1.6), 1.6, 22.0, "metal", 10).rotation.z = PI * 0.5 - deg_to_rad(14.0)
	_cyl(root, "Recuperator", Vector3(8, 15.5, 1.6), 1.6, 22.0, "metal", 10).rotation.z = PI * 0.5 - deg_to_rad(14.0)
	# 身管（带台阶）+ 炮口制退器 + 炮闩。
	var breech := Kit.pivot(root, "Breech", Vector3(1, 18, 0))
	Kit.part(breech, "BreechBlock", Vector3(0, 0, 0), Kit.beveled_box(Vector3(4.5, 5.0, 4.0)), "metal")
	Kit.box(breech, "BreechHandle", Vector3(-1.5, 1.0, 2.4), Vector3(1.0, 1.5, 0.5), "metal")
	var barrel := _cyl(root, "HowitzerBarrel", Vector3(14, 18.8, 0), 1.8, 34.0, "metal", 14)
	barrel.rotation.z = PI * 0.5 - deg_to_rad(14.0)
	_cyl(root, "BarrelSleeve", Vector3(7, 17.4, 0), 2.4, 8.0, "metal", 12).rotation.z = PI * 0.5 - deg_to_rad(14.0)
	for side in [-1.0, 1.0]:
		var port := Kit.box(root, "BrakeWall", Vector3(29.5, 23.6, side * 1.7), Vector3(4.0, 0.7, 4.0), "metal")
		port.rotation.z = deg_to_rad(14.0)
		Kit.box(root, "BrakeSide", Vector3(29.5, 25.2, side * 0.0), Vector3(4.0, 0.7, 4.0), "metal").rotation.z = deg_to_rad(14.0)
	Kit.box(root, "BoreShadow", Vector3(28.6, 23.3, 0), Vector3(0.4, 2.8, 2.8), "dark")
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(30, 24, 0)
	root.add_child(muzzle)
	# 瞄准具与方向机手轮。
	Kit.box(root, "SightMount", Vector3(-3, 19, -6), Vector3(2.0, 2.0, 2.0), "metal")
	_cyl(root, "SightScope", Vector3(-3, 20.5, -6), 0.8, 4.0, "glass", 8).rotation.z = PI * 0.5
	_cyl(root, "TraverseWheel", Vector3(-4, 14, -6.5), 2.0, 0.6, "metal", 10).rotation.x = PI * 0.5
	_cyl(root, "ElevationWheel", Vector3(-4, 16, 6.5), 2.0, 0.6, "metal", 10).rotation.x = PI * 0.5
	# 弹药箱。
	Kit.box(root, "AmmoCrate", Vector3(-10, 2.5, 12), Vector3(8.0, 5.0, 5.0), "wood")
	Kit.box(root, "AmmoLid", Vector3(-10, 5.2, 12), Vector3(8.4, 0.5, 5.4), "wood")


## 迫击炮：座钣、炮身、两脚架、缓冲机、瞄准镜。
static func build_mortar(root: Node3D) -> void:
	# 圆形座钣（带加强筋）。
	var plate := _cyl(root, "Baseplate", Vector3(0, 1.0, 0), 7.5, 1.6, "armor", 20)
	for i in 8:
		var a := TAU * i / 8.0
		Kit.box(root, "PlateRib", Vector3(cos(a) * 5.0, 2.0, sin(a) * 5.0), Vector3(3.0, 0.8, 1.2), "metal").rotation.y = -a
	# 炮身管（带驻退筒与尾栓）。
	var tube := _cyl(root, "MortarTube", Vector3(3.5, 12, 0), 1.4, 22.0, "metal", 12)
	tube.rotation.z = PI * 0.5 - deg_to_rad(48.0)
	_cyl(root, "BreechCap", Vector3(-4.0, 4.2, 0), 2.0, 3.0, "metal", 10)
	_cyl(root, "BufferSleeve", Vector3(0.8, 8.5, 0), 2.0, 6.0, "armor", 10).rotation.z = PI * 0.5 - deg_to_rad(48.0)
	# 两脚架（八字腿 + 横梁 + 高低机）。
	for side in [-1, 1]:
		Kit.rod(root, "BipodLeg", Vector3(2.5, 16, side * 1.0), Vector3(8.0, 0.8, side * 6.5), 0.65, "metal")
		Kit.box(root, "BipodFoot", Vector3(8.0, 0.6, side * 6.5), Vector3(2.0, 0.8, 2.0), "metal")
	Kit.rod(root, "BipodCrossbar", Vector3(2.5, 16, -1.0), Vector3(2.5, 16, 1.0), 0.5, "metal")
	Kit.rod(root, "ElevScrew", Vector3(2.5, 15.5, 0), Vector3(4.5, 10.5, 0), 0.5, "metal")
	_cyl(root, "ElevWheel", Vector3(4.5, 10.5, 1.2), 1.4, 0.5, "metal", 10).rotation.x = PI * 0.5
	# 瞄准镜座与弹药。
	Kit.box(root, "SightBase", Vector3(1.5, 17.5, -1.5), Vector3(1.5, 1.5, 1.0), "metal")
	_cyl(root, "SightTube", Vector3(1.0, 18.5, -1.5), 0.5, 2.5, "glass", 8).rotation.z = PI * 0.5
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(10.5, 19, 0)
	root.add_child(muzzle)
	Kit.box(root, "AmmoCrate", Vector3(-9, 2.5, 9), Vector3(7.0, 5.0, 5.0), "wood")
	Kit.box(root, "ShellTube", Vector3(-8, 5.8, 9), Vector3(2.0, 5.0, 2.0), "brass")
