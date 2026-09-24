extends RefCounted
## 履带/装甲车辆族：tank/light_tank/heavy_tank 复用 TankRig，
## spg/aa 用通用履带底盘，apc/recon 用轮式装甲车。
## 约定：+X 车头，履带最低点 Y≈0，所有静态件为 leaf MeshInstance3D 供合批。
const Kit = preload("res://scripts/models/kit.gd")


## 通用履带底盘：返回 {tracks: Node3D, hull_top: float}
## half_len=半长, ground_y=履带着地高, top_y=上支高, wheel_r=负重轮半径, n_wheels=负重轮数
static func tracked_chassis(root: Node3D, half_len: float, wheel_r: float, n_wheels: int, track_z: float, hull_top: float, skirt := true) -> Dictionary:
	var tracks := Kit.pivot(root, "Tracks", Vector3.ZERO)
	for side in [-1.0, 1.0]:
		var side_name := "Left" if side < 0 else "Right"
		var path := Kit.track_path(half_len * 0.9, 0.8, wheel_r * 2.0 + 3.4, wheel_r * 1.25, wheel_r * 1.1)
		var links := Kit.layout_track(path, 44, side * track_z)
		for i in 44:
			var tread := Kit.part(tracks, "%sTread%02d" % [side_name, i], links[i][0], Kit.tread_mesh(), "track")
			tread.rotation.z = links[i][1]
		var span := half_len * 1.55
		for i in n_wheels:
			var x := -span * 0.5 + i * span / maxi(1, n_wheels - 1)
			Kit.road_wheel(tracks, "%sRoadWheel%d" % [side_name, i], Vector3(x, wheel_r + 0.6, side * track_z), wheel_r, 6.0)
		Kit.sprocket(tracks, "%sIdler" % side_name, Vector3(half_len * 0.9, wheel_r * 1.35, side * track_z), wheel_r * 1.05, 5.4)
		Kit.sprocket(tracks, "%sSprocket" % side_name, Vector3(-half_len * 0.9, wheel_r * 1.2, side * track_z), wheel_r * 0.95, 6.0)
		if skirt:
			for i in 6:
				var sx := -half_len * 0.72 + i * half_len * 0.29
				Kit.box(tracks, "SideSkirt", Vector3(sx, wheel_r * 2.0 + 4.0, side * (track_z + 2.6)), Vector3(half_len * 0.27, wheel_r * 1.7, 0.9), "camo")
	return {"tracks": tracks, "hull_top": hull_top}


static func build_tank(root: Node3D, kind: String, allied: bool) -> void:
	var source = load("res://scripts/demo/tank_model_3d.gd").create(allied)
	source.name = "TankRig"
	root.add_child(source)
	source.position.y = 1.6
	if kind == "light_tank":
		source.scale = Vector3(0.8, 0.85, 0.8)
	if kind == "heavy_tank":
		source.scale = Vector3(1.15, 1.1, 1.18)
		for side in [-1, 1]:
			for i in 6:
				Kit.box(root, "HeavySkirt", Vector3(-20 + i * 8, 15, side * 29), Vector3(7.5, 11, 2.5), "armor")


## 自行火炮：履带底盘 + 大型战斗室 + 长身管火炮 + 制退器。
static func build_spg(root: Node3D) -> void:
	tracked_chassis(root, 26.0, 5.2, 6, 19.0, 18.0)
	# 车体上部战斗室轮廓。
	Kit.profile(root, "SPGHull", [Vector2(-24, 12), Vector2(22, 12), Vector2(24, 20), Vector2(14, 26), Vector2(-22, 26)], 30.0, "armor")
	Kit.profile(root, "SPGGlacis", [Vector2(23, 13), Vector2(15, 25), Vector2(13, 24), Vector2(21, 12)], 26.0, "camo")
	for i in 5:
		Kit.box(root, "DeckGrille", Vector3(-20 + i * 1.8, 26.4, 0), Vector3(1.0, 0.5, 14.0), "dark")
	# 大型炮塔式战斗室（后置）。
	var turret := Kit.pivot(root, "ArtilleryTurret", Vector3(-6, 28, 0))
	Kit.profile(turret, "SPGTurretBody", [Vector2(-15, 0), Vector2(12, 0), Vector2(14, 9), Vector2(9, 15), Vector2(-11, 15), Vector2(-14, 8)], 24.0, "armor")
	for side in [-1, 1]:
		Kit.box(turret, "TurretCheekERA", Vector3(6, 7, side * 9.5), Vector3(7.0, 5.0, 2.6), "camo")
	_cyl(turret, "TurretRing", Vector3(0, -1.5, 0), 11.0, 2.5, "metal", 24)
	# 身管 + 炮盾 + 制退器 + 抽烟装置。
	var pitch := Kit.pivot(turret, "GunPitch", Vector3(10, 6, 0))
	Kit.part(pitch, "Mantlet", Vector3(0, 0, 0), Kit.beveled_box(Vector3(8.5, 8.0, 10.0)), "metal")
	var barrel := _cyl(pitch, "HowitzerBarrel", Vector3(16, 0.5, 0), 1.9, 40.0, "metal", 14)
	barrel.rotation.z = PI * 0.5
	_cyl(pitch, "FumeExtractor", Vector3(24, 0.5, 0), 2.7, 5.0, "metal", 12).rotation.z = PI * 0.5
	# 制退器摆在身管末端（身管中心 x=16、长 40，末端 x=36）。
	for side in [-1.0, 1.0]:
		Kit.box(pitch, "BrakeWall", Vector3(37, 0.5 + side * 1.9, 0), Vector3(4.6, 0.7, 4.6), "metal")
		Kit.box(pitch, "BrakeSide", Vector3(37, 0.5, side * 1.9), Vector3(4.6, 3.4, 0.7), "metal")
	Kit.box(pitch, "BoreShadow", Vector3(35.2, 0.5, 0), Vector3(0.4, 3.0, 3.0), "dark")
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(36, 0.5, 0)
	pitch.add_child(muzzle)
	# 舱盖、潜望镜、弹药舱门、行军固定器。
	_cyl(turret, "LoaderHatch", Vector3(-4, 14.8, -5), 3.6, 1.6, "metal", 14)
	Kit.box(turret, "Periscope", Vector3(2, 15.8, -4), Vector3(4.0, 1.4, 2.0), "glass")
	Kit.box(turret, "AmmoDoor", Vector3(-12, 7, 0), Vector3(1.0, 8.0, 10.0), "metal")
	Kit.rod(root, "TravelLock", Vector3(20, 20, 0), Vector3(30, 14, 0), 0.7, "metal")
	# 尾部驻锄（收拢状态）。
	for side in [-1, 1]:
		var spade := Kit.box(root, "Spade", Vector3(-26, 4, side * 12), Vector3(3.0, 9.0, 2.0), "metal")
		spade.rotation.z = deg_to_rad(12.0)


## 自行高炮：履带底盘 + 搜索/跟踪雷达 + 四门高炮。
static func build_aa(root: Node3D) -> void:
	tracked_chassis(root, 22.0, 4.8, 6, 17.5, 16.0)
	Kit.profile(root, "AAHull", [Vector2(-21, 11), Vector2(19, 11), Vector2(21, 19), Vector2(12, 23), Vector2(-19, 23)], 26.0, "armor")
	Kit.profile(root, "AAGlacis", [Vector2(20, 12), Vector2(13, 22), Vector2(11.5, 21), Vector2(18.5, 11)], 22.0, "camo")
	# 驾驶舱风挡与舱盖。
	Kit.box(root, "DriverVisor", Vector3(16, 21, -6), Vector3(4.0, 3.0, 1.0), "glass")
	_cyl(root, "DriverHatch", Vector3(10, 23.5, -5), 3.0, 1.2, "metal", 12)
	# 炮塔（Turret 枢轴供潜在旋转）。
	var turret := Kit.pivot(root, "Turret", Vector3(-3, 25, 0))
	Kit.profile(turret, "AATurretBody", [Vector2(-10, 0), Vector2(9, 0), Vector2(10, 7), Vector2(5, 12), Vector2(-8, 12), Vector2(-10, 6)], 19.0, "armor")
	_cyl(turret, "TurretRing", Vector3(0, -1.2, 0), 9.0, 2.0, "metal", 20)
	# 后部搜索雷达（碟形天线，竖立）。
	var radar := Kit.pivot(turret, "SearchRadar", Vector3(-7.5, 10.5, 0))
	Kit.part(radar, "RadarDish", Vector3(0, 2.5, 0), _dish_mesh(5.5, 2.2), "camo")
	radar.rotation.x = deg_to_rad(-18.0)
	Kit.rod(radar, "RadarMast", Vector3(0, -1.0, 0), Vector3(0, 2.0, 0), 0.5, "metal")
	# 前部跟踪雷达（平板）。
	var track := Kit.pivot(turret, "TrackRadar", Vector3(7.5, 9.0, 0))
	Kit.box(track, "TrackPanel", Vector3(0, 1.8, 0), Vector3(0.8, 3.6, 6.0), "dark")
	track.rotation.z = deg_to_rad(12.0)
	# 四门 35mm 机炮（两侧各二，炮架接炮塔侧面，身管从炮盾穿出）。
	for side in [-1, 1]:
		var mount := Kit.pivot(turret, "GunMount%d" % int(side), Vector3(4, 6.0, side * 8.0))
		Kit.box(mount, "GunCradle", Vector3(0, 0, -side * 2.0), Vector3(5.0, 3.5, 6.0), "armor")
		Kit.box(mount, "GunMantlet", Vector3(4.0, 1.0, 0), Vector3(3.0, 4.5, 5.0), "metal")
		for dz in [-1.4, 1.4]:
			var base := Vector3(5.0, 1.0, dz)
			var dir := Vector3(cos(deg_to_rad(25.0)), sin(deg_to_rad(25.0)), 0)
			var center := base + dir * 9.0
			var barrel := _cyl(mount, "AABarrel", center, 0.8, 18.0, "metal", 10)
			barrel.rotation.z = PI * 0.5 - deg_to_rad(25.0)
			var tip := base + dir * 18.5
			var brake := _cyl(mount, "MuzzleBrake", tip, 1.1, 1.6, "metal", 8)
			brake.rotation.z = PI * 0.5 - deg_to_rad(25.0)
	# 炮口标记。
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(30, 12, 0)
	turret.add_child(muzzle)


## 轮式装甲车底盘（8x8）：返回 axles 数组供上层布置。
static func wheeled_chassis(root: Node3D, length: float, width: float, axles: int, wheel_r: float) -> void:
	for side in [-1, 1]:
		for i in axles:
			var x := -length * 0.36 + i * length * 0.72 / maxi(1, axles - 1)
			Kit.wheel(root, "Wheel", Vector3(x, wheel_r, side * width), wheel_r, 4.2)
		# 车轮拱罩。
		for i in axles:
			var x := -length * 0.36 + i * length * 0.72 / maxi(1, axles - 1)
			Kit.box(root, "WheelArch", Vector3(x, wheel_r * 1.9, side * width), Vector3(wheel_r * 2.2, 1.0, 3.0), "armor")


## 装甲运兵车（8x8 轮式）。
static func build_apc(root: Node3D) -> void:
	wheeled_chassis(root, 46.0, 11.5, 4, 5.2)
	# 车体外廓：首上倾角 + 侧装甲折线。
	Kit.profile(root, "APCHull", [Vector2(-22, 6), Vector2(19, 6), Vector2(23, 13), Vector2(18, 21), Vector2(-20, 21), Vector2(-22, 12)], 24.0, "armor")
	Kit.profile(root, "APCGlacis", [Vector2(22, 7), Vector2(15, 20), Vector2(13.5, 19), Vector2(20.5, 6)], 20.0, "camo")
	# 侧面附加装甲板。
	for side in [-1, 1]:
		for i in 4:
			Kit.box(root, "AddonArmor", Vector3(-14 + i * 8.5, 14.5, side * 12.4), Vector3(7.5, 6.5, 0.8), "camo")
	# 驾驶舱风挡 + 潜望镜。
	Kit.box(root, "Windshield", Vector3(16.5, 18.5, -5.5), Vector3(0.7, 4.0, 6.0), "glass")
	Kit.box(root, "Windshield2", Vector3(16.5, 18.5, 5.5), Vector3(0.7, 4.0, 6.0), "glass")
	_cyl(root, "DriverHatch", Vector3(13, 21.5, -5.5), 2.8, 1.0, "metal", 12)
	# 载员舱顶舱盖（两扇对开）。
	for z in [-4, 4]:
		Kit.box(root, "TroopHatch", Vector3(-4, 21.5, z), Vector3(7.0, 0.8, 5.0), "camo")
	# 小型武器站（Turret 枢轴，底座落在车顶）。
	var turret := Kit.pivot(root, "Turret", Vector3(2, 21.0, 0))
	Kit.part(turret, "RCWSBody", Vector3(0, 1.0, 0), Kit.beveled_box(Vector3(6.5, 2.5, 5.0)), "armor")
	var gun := _cyl(turret, "Autocannon", Vector3(6.0, 1.2, 0), 0.65, 14.0, "metal", 10)
	gun.rotation.z = PI * 0.5
	Kit.box(turret, "AmmoFeed", Vector3(1.5, 2.5, 0), Vector3(3.5, 1.5, 2.0), "metal")
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(13.5, 1.2, 0)
	turret.add_child(muzzle)
	# 尾部跳板式舱门与蹬车梯。
	Kit.box(root, "RearRamp", Vector3(-21.8, 9, 0), Vector3(1.5, 8.0, 12.0), "armor")
	# 排气管、牵引钩、烟幕。
	for side in [-1, 1]:
		_cyl(root, "Exhaust", Vector3(-18, 17, side * 12.8), 0.8, 5.0, "metal", 8).rotation.x = side * deg_to_rad(70.0)
		Kit.box(root, "TowEye", Vector3(22.5, 7, side * 7), Vector3(1.5, 1.5, 1.5), "metal")
	Kit.smoke_cluster(root, Vector3(14, 19.5, -9), -1, "metal")
	Kit.smoke_cluster(root, Vector3(14, 19.5, 9), 1, "metal")


## 侦察车（4x4 轻型装甲）。
static func build_recon(root: Node3D) -> void:
	wheeled_chassis(root, 34.0, 10.5, 2, 5.4)
	Kit.profile(root, "ReconHull", [Vector2(-16, 6), Vector2(14, 6), Vector2(17, 12), Vector2(13, 18), Vector2(-14, 18), Vector2(-16, 11)], 20.0, "armor")
	Kit.profile(root, "ReconGlacis", [Vector2(16.5, 7), Vector2(11, 17), Vector2(9.5, 16), Vector2(15, 6)], 16.0, "camo")
	Kit.box(root, "Windshield", Vector3(12.5, 15.5, -4), Vector3(0.7, 3.5, 5.0), "glass")
	_cyl(root, "Hatch", Vector3(7, 18.8, -4), 2.6, 0.9, "metal", 12)
	# 双人炮塔：机关炮 + 并列机枪 + 反坦克导弹导轨。
	var turret := Kit.pivot(root, "Turret", Vector3(-1, 19.5, 0))
	Kit.profile(turret, "ReconTurret", [Vector2(-6, 0), Vector2(5.5, 0), Vector2(6, 5), Vector2(3.5, 8), Vector2(-4.5, 8)], 10.0, "armor")
	_cyl(turret, "TurretRing", Vector3(0, -0.8, 0), 5.5, 1.5, "metal", 16)
	var gun := _cyl(turret, "Autocannon", Vector3(7.0, 4.0, 0), 0.6, 16.0, "metal", 10)
	gun.rotation.z = PI * 0.5
	_cyl(turret, "CoaxMG", Vector3(6.0, 4.0, 2.2), 0.4, 10.0, "metal", 8).rotation.z = PI * 0.5
	# 反坦克导弹发射箱。
	for side in [-1, 1]:
		Kit.box(turret, "ATGMRail", Vector3(-1, 7.0, side * 4.2), Vector3(8.0, 1.2, 1.8), "dark")
		Kit.box(turret, "ATGMCap", Vector3(3.2, 7.0, side * 4.2), Vector3(0.6, 1.6, 2.0), "metal")
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(15.0, 4.0, 0)
	turret.add_child(muzzle)
	# 侦察桅杆/光电头。
	Kit.box(root, "SensorMast", Vector3(-8, 21.5, 4), Vector3(1.2, 6.0, 1.2), "metal")
	Kit.box(root, "SensorHead", Vector3(-8, 25.0, 4), Vector3(3.0, 2.0, 2.5), "glass")
	Kit.antenna(root, Vector3(-10, 19, -4), 14.0)
	for side in [-1, 1]:
		Kit.box(root, "TowEye", Vector3(17, 7, side * 5.5), Vector3(1.4, 1.4, 1.4), "metal")


static func _cyl(parent: Node3D, name: String, p: Vector3, r: float, h: float, mat: Variant, sides := 12) -> MeshInstance3D:
	return Kit.cylinder(parent, name, p, r, h, mat, -1, sides)


static func _cyl_mesh(r: float, h: float, sides := 12) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = r
	mesh.top_radius = r
	mesh.height = h
	mesh.radial_segments = sides
	return mesh


## ============ 轮式卡车族（supply/command/repair/fuel/mlrs） ============

## 卡车底盘：大梁 + 板簧 + 传动轴 + 三轴轮。
static func truck_frame(root: Node3D, length: float, width: float, axles: int, wheel_r: float) -> void:
	for side in [-1, 1]:
		for i in axles:
			var x := -length * 0.34 + i * length * 0.68 / maxi(1, axles - 1)
			Kit.wheel(root, "Wheel", Vector3(x, wheel_r, side * width), wheel_r, 4.4)
	Kit.box(root, "FrameRail", Vector3(0, wheel_r + 1.5, -3.5), Vector3(length * 0.9, 1.6, 1.0), "dark")
	Kit.box(root, "FrameRail", Vector3(0, wheel_r + 1.5, 3.5), Vector3(length * 0.9, 1.6, 1.0), "dark")
	for i in 4:
		Kit.box(root, "CrossMember", Vector3(-length * 0.3 + i * length * 0.2, wheel_r + 1.5, 0), Vector3(0.8, 1.4, 8.0), "dark")
	Kit.rod(root, "DriveShaft", Vector3(-length * 0.05, wheel_r + 0.8, 0), Vector3(-length * 0.35, wheel_r + 0.8, 0), 0.6, "metal")


## 军用卡车驾驶室（含风挡、车门、翼子板、保险杠、后视镜）。
static func truck_cab(root: Node3D, x: float, armored := false) -> void:
	var w := 24.0
	# 发动机罩与翼子板。
	Kit.profile(root, "HoodProfile", [Vector2(x + 7, 7), Vector2(x + 14, 7), Vector2(x + 13, 14), Vector2(x + 8, 15)], w - 2, "armor")
	for side in [-1, 1]:
		Kit.box(root, "FenderPanel", Vector3(x + 10.5, 7.5, side * (w * 0.5)), Vector3(8.0, 2.0, 2.0), "armor")
	# 驾驶室主体：轮廓折线（风挡倾角）。
	Kit.profile(root, "CabProfile", [Vector2(x - 4, 7), Vector2(x + 8, 7), Vector2(x + 8.5, 14), Vector2(x + 5.5, 24), Vector2(x - 4, 24)], w, "armor")
	# 风挡玻璃（两扇倾角窗）。
	for side in [-1, 1]:
		var glass := Kit.box(root, "Windshield", Vector3(x + 7.2, 19.5, side * 5.5), Vector3(0.6, 5.0, 9.0), "glass")
		glass.rotation.z = deg_to_rad(-14.0)
	# 车门 + 把手 + 蹬车踏板。
	for side in [-1, 1]:
		Kit.box(root, "Door", Vector3(x + 1.5, 14.5, side * (w * 0.5 + 0.3)), Vector3(11.0, 14.0, 0.8), "camo")
		Kit.box(root, "DoorHandle", Vector3(x - 1.5, 17.5, side * (w * 0.5 + 0.9)), Vector3(2.0, 0.6, 0.4), "metal")
		Kit.box(root, "Step", Vector3(x + 2.0, 5.5, side * (w * 0.5 + 0.5)), Vector3(7.0, 1.2, 2.0), "dark")
		Kit.box(root, "Mirror", Vector3(x + 8.0, 21.0, side * (w * 0.5 + 1.5)), Vector3(0.5, 2.5, 1.2), "metal")
	# 前保险杠 + 牵引钩 + 大灯。
	Kit.box(root, "Bumper", Vector3(x + 14.5, 6.5, 0), Vector3(2.0, 2.5, w), "dark")
	for side in [-1, 1]:
		Kit.headlight_cluster(root, side, Vector3(x + 13.8, 9.0, side * 8.0))
		Kit.box(root, "TowHook", Vector3(x + 15.0, 5.0, side * 6.0), Vector3(1.5, 1.5, 1.5), "metal")
	# 车顶舱盖 + 备胎（驾驶室后）。
	_cyl(root, "CabHatch", Vector3(x + 2.0, 25.0, -5), 2.2, 0.8, "metal", 10)
	if armored:
		for side in [-1, 1]:
			for i in 3:
				Kit.box(root, "CabArmor", Vector3(x + 1.5 - i * 3.5, 15.5, side * (w * 0.5 + 0.8)), Vector3(3.0, 6.0, 0.6), "camo")


## 补给卡车：驾驶室 + 篷布货厢。
static func build_supply(root: Node3D, allied: bool) -> void:
	truck_frame(root, 60.0, 12.0, 3, 5.4)
	truck_cab(root, 16.0)
	# 货厢底梁 + 栏板。
	Kit.box(root, "CargoFloor", Vector3(-14, 11.5, 0), Vector3(42, 1.5, 24), "armor")
	for side in [-1, 1]:
		Kit.box(root, "CargoSide", Vector3(-14, 14.5, side * 11.5), Vector3(42, 5.0, 1.0), "armor")
	Kit.box(root, "CargoTailgate", Vector3(-34.5, 14.5, 0), Vector3(1.5, 5.0, 24), "armor")
	# 篷布（分段拱形布纹）。
	for i in 5:
		var rib := _cyl(root, "CanvasRib", Vector3(-32 + i * 9, 22, 0), 0.5, 24.0, "metal", 8)
		rib.rotation.x = PI * 0.5
	# 篷布拱顶（沿货厢长的拱形蒙皮 + 侧帘）。
	var cover := MeshInstance3D.new()
	cover.name = "CanvasTop"
	cover.mesh = _canvas_mesh(42.0, 11.8, 15.0, 10.0)
	cover.position = Vector3(-14, 15.0, 0)
	var cover_mat := Kit.material("canvas").duplicate() as StandardMaterial3D
	cover_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cover.material_override = cover_mat
	root.add_child(cover)
	Kit.box(root, "CanvasFront", Vector3(6.8, 19, 0), Vector3(0.8, 9.0, 22.0), "canvas")
	Kit.box(root, "CanvasBack", Vector3(-34.8, 19, 0), Vector3(0.8, 9.0, 22.0), "canvas")
	# 篷布捆扎带。
	for i in 4:
		Kit.box(root, "CanvasStrap", Vector3(-30 + i * 9, 20.5, 0), Vector3(0.5, 6.0, 24.5), "dark")
	_team_mark(root, Vector3(2, 17, -12.6), allied)


## 油罐车：驾驶室 + 圆柱罐体 + 加油臂。
static func build_fuel(root: Node3D, allied: bool) -> void:
	truck_frame(root, 60.0, 12.0, 3, 5.4)
	truck_cab(root, 16.0)
	# 罐体（横放圆柱 + 端盖 + 加强箍）。
	var tank := _cyl(root, "FuelTanker", Vector3(-14, 18, 0), 10.5, 38.0, "camo", 18)
	tank.rotation.z = PI * 0.5
	for x in [-30, -14, 2]:
		_cyl(root, "TankBand", Vector3(x, 18, 0), 10.7, 1.0, "dark", 18).rotation.z = PI * 0.5
	for side in [-1, 1]:
		_cyl(root, "TankCap", Vector3(-14 + side * 19.0, 18, 0), 9.0, 1.0, "camo", 18).rotation.z = PI * 0.5
	# 顶部人孔盖与加油臂。
	_cyl(root, "Manhole", Vector3(-14, 28.8, 0), 2.0, 1.0, "metal", 10)
	Kit.box(root, "HoseReel", Vector3(-14, 10.5, 11.8), Vector3(6.0, 5.0, 2.0), "dark")
	_cyl(root, "HoseDrum", Vector3(-14, 10.5, 12.8), 1.8, 1.5, "metal", 10).rotation.x = PI * 0.5
	# 尾部加油立管与阀门箱。
	Kit.box(root, "ValveBox", Vector3(-32, 13, 0), Vector3(3.0, 6.0, 8.0), "metal")
	Kit.rod(root, "FuelPipe", Vector3(-30, 16, 0), Vector3(-30, 24, 0), 0.5, "metal")
	_team_mark(root, Vector3(2, 17, -12.6), allied)


## 野战维修车：驾驶室 + 工具舱 + 随车吊。
static func build_repair(root: Node3D, allied: bool) -> void:
	truck_frame(root, 60.0, 12.0, 3, 5.4)
	truck_cab(root, 16.0)
	# 后部工具舱（带百叶与抽屉分割）。
	Kit.box(root, "WorkshopBody", Vector3(-14, 17, 0), Vector3(40, 12, 24), "armor")
	for side in [-1, 1]:
		for i in 4:
			Kit.box(root, "DrawerFace", Vector3(-28 + i * 9, 15.5, side * 12.3), Vector3(7.5, 5.0, 0.6), "camo")
		Kit.box(root, "Louver", Vector3(-14, 21.5, side * 12.3), Vector3(30.0, 2.5, 0.5), "dark")
	Kit.box(root, "WorkshopRoof", Vector3(-14, 23.5, 0), Vector3(40, 1.5, 24), "armor")
	# 随车吊：立柱 + 伸缩臂 + 吊钩。
	_cyl(root, "CranePedestal", Vector3(-2, 24, 8), 2.5, 6.0, "metal", 12)
	var boom := Kit.pivot(root, "CraneBoom", Vector3(-2, 27, 8))
	boom.rotation.z = deg_to_rad(28.0)
	Kit.rod(boom, "BoomArm", Vector3.ZERO, Vector3(-22, 0, 0), 1.6, "camo")
	Kit.rod(boom, "BoomInner", Vector3(-18, 0, 0), Vector3(-30, 0, 0), 1.1, "metal")
	Kit.rod(boom, "Cable", Vector3(-30, 0, 0), Vector3(-30, -16, 0), 0.25, "dark")
	Kit.box(boom, "Hook", Vector3(-30, -17.5, 0), Vector3(1.8, 2.5, 1.2), "metal")
	# 支腿（展开姿态）。
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			Kit.rod(root, "Outrigger", Vector3(-2 + sx * 18, 12, sz * 11), Vector3(-2 + sx * 20, 2, sz * 14), 1.0, "metal")
			Kit.box(root, "OutriggerPad", Vector3(-2 + sx * 20, 1.2, sz * 14), Vector3(3.5, 0.8, 3.5), "dark")
	# 备用轮胎（车架侧挂）。
	Kit.wheel(root, "SpareTire", Vector3(6, 12, -13.5), 5.0, 3.8)
	_team_mark(root, Vector3(2, 17, -12.6), allied)


## 指挥车：装甲驾驶室 + 方舱 + 天线阵。
static func build_command(root: Node3D, allied: bool) -> void:
	truck_frame(root, 60.0, 12.0, 3, 5.4)
	truck_cab(root, 16.0, true)
	# 后部指挥方舱（带窗与设备门）。
	Kit.box(root, "ShelterBody", Vector3(-14, 17, 0), Vector3(42, 13, 25), "armor")
	Kit.box(root, "ShelterRoof", Vector3(-14, 24.5, 0), Vector3(42, 2.0, 25), "armor")
	for side in [-1, 1]:
		for i in 3:
			Kit.box(root, "ShelterWindow", Vector3(-26 + i * 10, 19, side * 12.8), Vector3(5.0, 3.0, 0.5), "glass")
		Kit.box(root, "ShelterDoor", Vector3(-4, 15, side * 12.8), Vector3(4.0, 8.0, 0.5), "camo")
	# 车顶天线阵 + 卫星天线。
	Kit.antenna(root, Vector3(-28, 26, -8), 22.0)
	Kit.antenna(root, Vector3(-28, 26, 8), 22.0)
	Kit.antenna(root, Vector3(-8, 26, -8), 16.0)
	var dish := Kit.pivot(root, "SatDish", Vector3(-14, 26.5, 6))
	dish.rotation.x = deg_to_rad(-30.0)
	Kit.part(dish, "DishFace", Vector3(0, 1.8, 0), _dish_mesh(4.5, 1.8), "camo")
	Kit.rod(dish, "DishFeed", Vector3(0, 0, 0), Vector3(0, 3.5, 0), 0.3, "metal")
	# 前部周视设备。
	Kit.box(root, "MastBase", Vector3(4, 26, 0), Vector3(3.0, 4.0, 3.0), "metal")
	Kit.box(root, "EOHead", Vector3(4, 29.5, 0), Vector3(2.5, 2.0, 2.5), "glass")
	_team_mark(root, Vector3(2, 17, -12.9), allied)


## 火箭炮：装甲卡车 + 定向管发射箱。
static func build_mlrs(root: Node3D, allied: bool) -> void:
	truck_frame(root, 62.0, 12.0, 3, 5.4)
	truck_cab(root, 18.0, true)
	# 发射平台基座。
	Kit.box(root, "LauncherBase", Vector3(-16, 13, 0), Vector3(40, 3.0, 24), "dark")
	for side in [-1, 1]:
		Kit.rod(root, "Outrigger", Vector3(-30, 12, side * 10), Vector3(-34, 3, side * 13), 1.0, "metal")
		Kit.box(root, "OutriggerPad", Vector3(-34, 1.5, side * 13), Vector3(3.5, 0.8, 3.5), "dark")
	# 发射架（俯仰枢轴 RocketRack）。
	var rack := Kit.pivot(root, "RocketRack", Vector3(-16, 16.5, 0))
	rack.rotation.z = deg_to_rad(30.0)
	Kit.box(rack, "RackFrame", Vector3(0, 3.5, 0), Vector3(36, 2.0, 20), "armor")
	# 2×6 定向管（两排十二管）+ 前后端盖（盖在管口 X 轴两端）。
	for row in 2:
		for col in 6:
			var tx := 0.0
			var ty := 5.5 + row * 4.2
			var tz := -12.5 + col * 5.0
			var tube := _cyl(rack, "RocketTube", Vector3(tx, ty, tz), 1.9, 34.0, "camo", 12)
			tube.rotation.z = PI * 0.5
			for cap_x in [-17.5, 17.5]:
				_cyl(rack, "TubeCap", Vector3(cap_x, ty, tz), 2.05, 0.6, "dark", 12).rotation.z = PI * 0.5
	# 管间连接筋。
	for col in 5:
		Kit.box(rack, "TubeBrace", Vector3(0, 8.0, -10.0 + col * 5.0), Vector3(1.0, 10.0, 0.8), "metal")
	# 火控舱与行军固定器。
	Kit.box(root, "FireControl", Vector3(4, 17.5, 0), Vector3(6.0, 4.5, 8.0), "armor")
	Kit.rod(root, "TravelBrace", Vector3(-2, 16, 0), Vector3(-14, 26, 0), 0.6, "metal")
	_team_mark(root, Vector3(4, 17, -12.9), allied)


## 货厢篷布拱顶网格：沿 X 的长度，YZ 拱形截面，带下垂侧帘。
static func _canvas_mesh(length: float, half_w: float, base_y: float, rise: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nx := 10
	var na := 12
	for ix in nx:
		var x0 := -length * 0.5 + length * ix / nx
		var x1 := -length * 0.5 + length * (ix + 1) / nx
		for ia in na:
			var t0 := PI * ia / na
			var t1 := PI * (ia + 1) / na
			var p00 := Vector3(x0, base_y + sin(t0) * rise, cos(t0) * half_w)
			var p01 := Vector3(x0, base_y + sin(t1) * rise, cos(t1) * half_w)
			var p10 := Vector3(x1, base_y + sin(t0) * rise, cos(t0) * half_w)
			var p11 := Vector3(x1, base_y + sin(t1) * rise, cos(t1) * half_w)
			for p in [p00, p10, p11, p00, p11, p01]:
				st.set_uv(Vector2(p.x, p.z) * 0.05)
				st.add_vertex(p)
	# 两侧下垂帘。
	for side in [-1, 1]:
		for ix in nx:
			var x0 := -length * 0.5 + length * ix / nx
			var x1 := -length * 0.5 + length * (ix + 1) / nx
			var top0 := Vector3(x0, base_y + sin(0 if side < 0 else PI) * rise, side * half_w)
			var top1 := Vector3(x1, base_y + sin(0 if side < 0 else PI) * rise, side * half_w)
			var bot0 := top0 - Vector3(0, 5.0, 0)
			var bot1 := top1 - Vector3(0, 5.0, 0)
			for p in [top0, bot0, bot1, top0, bot1, top1]:
				st.set_uv(Vector2(p.x, p.y) * 0.05)
				st.add_vertex(p)
	st.generate_normals()
	return st.commit()


static func _team_mark(root: Node3D, p: Vector3, allied: bool) -> void:
	Kit.box(root, "TeamMark", p, Vector3(4.5, 4.5, 0.3), "blue" if allied else "red")


## 抛物面雷达碟（旋转曲面网格）。
static func _dish_mesh(radius: float, depth: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 6
	var segs := 18
	for ri in rings:
		var r0 := radius * ri / rings
		var r1 := radius * (ri + 1) / rings
		var d0 := depth * (r0 / radius) * (r0 / radius)
		var d1 := depth * (r1 / radius) * (r1 / radius)
		for si in segs:
			var a0 := TAU * si / segs
			var a1 := TAU * (si + 1) / segs
			var p00 := Vector3(d0, cos(a0) * r0, sin(a0) * r0)
			var p01 := Vector3(d0, cos(a1) * r0, sin(a1) * r0)
			var p10 := Vector3(d1, cos(a0) * r1, sin(a0) * r1)
			var p11 := Vector3(d1, cos(a1) * r1, sin(a1) * r1)
			for p in [p00, p10, p11, p00, p11, p01]:
				st.set_uv(Vector2(p.y, p.z) * 0.05)
				st.add_vertex(p)
	st.generate_normals()
	return st.commit()
