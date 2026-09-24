class_name TankModel3D
extends Node3D
## 可复用的高细节主战坦克模型（写实重建版）。
## 坐标约定：+X 为车头，+Z 为右侧；Turret 负责水平旋转，GunPitch 负责炮管俯仰。
## 兼容契约：Chassis/Tracks/Turret、Turret/GunPitch/MainGun/Muzzle、
## Tracks/Left|RightTread00..55、Left|RightRoadWheel0..6、RigAnimations、
## aim_at/get_muzzle_world_position、俯仰 −8°/+16°、炮口默认世界位 (59,34,0)。

const Kit = preload("res://scripts/models/kit.gd")

var turret: Node3D
var gun_pitch: Node3D
var _allied := true
var _built := false
var _turret_speed := 0.0
var _gun_speed := 0.0
var _materials := {}


static func create(allied := true) -> TankModel3D:
	var tank := TankModel3D.new()
	tank.build(allied)
	return tank


func build(allied := true) -> void:
	if _built:
		return
	_allied = allied
	_built = true
	_make_materials()
	_build_chassis()
	_build_tracks()
	_build_turret()
	_build_sensors_and_details()
	_build_surface_details()
	_build_rig_animations()


func _ready() -> void:
	if has_node("Chassis") and not _built:
		_built = true
		turret = get_node("Turret")
		gun_pitch = get_node("Turret/GunPitch")
	if not _built:
		build(_allied)


func _process(delta: float) -> void:
	if turret == null or gun_pitch == null:
		return
	if absf(_turret_speed) > 0.001:
		turret.rotate_y(_turret_speed * delta)
	if absf(_gun_speed) > 0.001:
		gun_pitch.rotation.z = clampf(gun_pitch.rotation.z + _gun_speed * delta, deg_to_rad(-8.0), deg_to_rad(16.0))


func aim_at(world_target: Vector3, delta := 0.0) -> void:
	if turret == null or gun_pitch == null:
		return
	var local := to_local(world_target)
	var desired_yaw := atan2(-local.z, local.x)
	var yaw_error := wrapf(desired_yaw - turret.rotation.y, -PI, PI)
	var rate := 2.4
	if delta > 0.0:
		turret.rotation.y = move_toward(turret.rotation.y, turret.rotation.y + yaw_error, rate * delta)
	else:
		turret.rotation.y = desired_yaw
	var flat := Vector2(local.x, local.z).length()
	var desired_pitch := atan2(local.y - 34.0, maxf(flat, 0.1))
	gun_pitch.rotation.z = clampf(desired_pitch, deg_to_rad(-8.0), deg_to_rad(16.0))


func set_turret_speed(value: float) -> void:
	_turret_speed = value


func set_gun_speed(value: float) -> void:
	_gun_speed = value


func fire_muzzle_flash() -> void:
	var muzzle := get_node_or_null("Turret/GunPitch/MainGun/Muzzle") as OmniLight3D
	if muzzle == null:
		return
	muzzle.visible = true
	muzzle.light_energy = 9.0
	await get_tree().create_timer(0.08).timeout
	if is_instance_valid(muzzle):
		muzzle.visible = false


func get_muzzle_world_position() -> Vector3:
	var muzzle := get_node_or_null("Turret/GunPitch/MainGun/Muzzle") as Node3D
	return muzzle.global_position if muzzle else global_position + Vector3(28, 20, 0)


func _make_materials() -> void:
	var hull_col := Color("3c5140") if _allied else Color("713c34")
	var hull_lite := Color("65745a") if _allied else Color("965148")
	_materials["hull"] = _mat(hull_col, 0.82)
	_materials["hull_lite"] = _mat(hull_lite, 0.78)
	var camouflage := _make_camouflage_texture()
	_materials["hull"].albedo_color = Color.WHITE
	_materials["hull"].albedo_texture = camouflage
	_materials["hull"].uv1_triplanar = true
	_materials["hull"].uv1_scale = Vector3.ONE * 0.025
	_materials["hull_lite"].albedo_color = Color(0.91, 0.93, 0.86)
	_materials["hull_lite"].albedo_texture = camouflage
	_materials["hull_lite"].uv1_triplanar = true
	_materials["hull_lite"].uv1_scale = Vector3.ONE * 0.025
	_materials["rubber"] = _mat(Color("151916"), 0.96)
	_materials["steel"] = _mat(Color("232b2b"), 0.52, 0.62)
	_materials["track"] = _mat(Color("282f2b"), 0.92, 0.12)
	_materials["glass"] = _mat(Color("336571"), 0.15, 0.7)
	_materials["yellow"] = _mat(Color("d6ab3a"), 0.76)
	_materials["white"] = _mat(Color("d2d9d4"), 0.72)
	_materials["red"] = _mat(Color("b63c32"), 0.78)
	_materials["blue"] = _mat(Color("33576b"), 0.78)


func _build_chassis() -> void:
	var chassis := Node3D.new()
	chassis.name = "Chassis"
	add_child(chassis)
	# 车体：下装甲 + 上装甲折线轮廓，首上明显倾角，车尾收束。
	Kit.profile(chassis, "LowerHull", [Vector2(-23.5, 1.5), Vector2(20.5, 1.5), Vector2(25.5, 9.0), Vector2(20.0, 16.5), Vector2(-22.5, 15.5), Vector2(-25.0, 8.0)], 27.0, _materials["hull"])
	Kit.profile(chassis, "UpperHull", [Vector2(-24.0, 14.5), Vector2(24.5, 10.0), Vector2(15.5, 20.5), Vector2(-21.5, 21.0), Vector2(-25.0, 18.0)], 29.0, _materials["hull_lite"])
	# 首上装甲附加板（ERA 基座面）。
	Kit.profile(chassis, "GlacisPlate", [Vector2(24.2, 10.2), Vector2(16.2, 20.2), Vector2(14.6, 19.2), Vector2(22.6, 9.4)], 26.5, _materials["hull_lite"])
	# 车尾动力舱与格栅。
	Kit.part(chassis, "RearDeck", Vector3(-18.5, 20.2, 0), Kit.beveled_box(Vector3(12, 4.5, 24)), _materials["hull"])
	for i in 6:
		Kit.box(chassis, "EngineGrille%d" % i, Vector3(-21.5 + i * 1.9, 22.6, 0), Vector3(1.0, 0.5, 13.5), "dark")
	for side in [-1.0, 1.0]:
		Kit.box(chassis, "DeckVent", Vector3(-19.0, 22.6, side * 8.5), Vector3(9.0, 0.5, 4.0), "dark")
	# 侧裙板：分段、略外张，带固定螺栓。
	for side in [-1.0, 1.0]:
		for skirt in 6:
			var sx := -18.0 + skirt * 7.0
			var panel := Kit.box(chassis, "SideSkirt%d_%d" % [int(side), skirt], Vector3(sx, 13.6, side * 21.8), Vector3(6.6, 7.0, 1.1), "camo")
			panel.rotation.x = side * deg_to_rad(-4.0)
			for b in 2:
				Kit.cylinder(chassis, "SkirtBolt", Vector3(sx - 2.0 + b * 4.0, 16.6, side * 22.2), 0.3, 0.5, "metal", -1, 6).rotation.x = PI * 0.5
		# 车体侧面爆反/储物箱。
		for i in 4:
			Kit.box(chassis, "HullStowage", Vector3(8.0 - i * 6.4, 18.6, side * 15.4), Vector3(5.6, 4.2, 2.6), "armor")


func _build_tracks() -> void:
	# 履带走线：前诱导轮(大) → 接地段 → 后主动轮(高置) → 上支段。
	for side in [-1.0, 1.0]:
		var side_name := "Left" if side < 0.0 else "Right"
		var path := Kit.track_path(22.5, 1.1, 10.6, 6.4, 5.6)
		var links := Kit.layout_track(path, 56, side * 19.0)
		for link in 56:
			var tread := Kit.part(chassis_tracks(), "%sTread%02d" % [side_name, link], links[link][0], Kit.tread_mesh(), _materials["track"])
			tread.rotation.z = links[link][1]
		# 负重轮 7 组（橡胶缘 + 轮毂 + 螺栓）。
		for i in 7:
			var x := -16.5 + i * 5.5
			var wheel := Kit.road_wheel(chassis_tracks(), "%sRoadWheel%d" % [side_name, i], Vector3(x, 6.1, side * 19.0), 4.9, 6.9, _materials["rubber"], _materials["hull_lite"])
		# 托带轮 3 组。
		for i in 3:
			var x := -11.0 + i * 11.0
			Kit.road_wheel(chassis_tracks(), "%sReturnRoller%d" % [side_name, i], Vector3(x, 10.8, side * 19.0), 2.0, 5.5, _materials["rubber"], _materials["steel"])
		# 前诱导轮 + 后主动轮齿盘。
		Kit.sprocket(chassis_tracks(), "%sIdler" % side_name, Vector3(22.5, 7.5, side * 19.0), 5.0, 6.2, _materials["steel"])
		Kit.sprocket(chassis_tracks(), "%sSprocket" % side_name, Vector3(-22.5, 6.7, side * 19.0), 4.4, 6.8, _materials["steel"])


func chassis_tracks() -> Node3D:
	var node := get_node_or_null("Tracks") as Node3D
	if node == null:
		node = Node3D.new()
		node.name = "Tracks"
		add_child(node)
	return node


func _build_turret() -> void:
	turret = Node3D.new()
	turret.name = "Turret"
	turret.position = Vector3(-1, 27, 0)
	add_child(turret)
	# 炮塔座圈。
	_cylinder("Turret/Ring", Vector3(0, -2, 0), 13.0, 3.0, _materials["steel"], 32)
	# 铸造-焊接复合炮塔：loft 环列形成前倾的楔形轮廓。
	Kit.loft(turret, "CastTurret", [
		Vector4(-2.0, 15.0, 12.0, -1.5),
		Vector4(2.0, 14.0, 11.2, -0.5),
		Vector4(6.0, 12.0, 9.6, 0.5),
		Vector4(9.5, 9.0, 7.0, 1.0),
		Vector4(12.0, 5.5, 4.4, 0.8),
	], _materials["hull"], 22)
	# 炮塔正面楔形装甲块 + 侧后部储物篮。
	Kit.profile(turret, "TurretCheek", [Vector2(4, 1), Vector2(13.5, 2.5), Vector2(12.0, 9.0), Vector2(6.5, 11.5), Vector2(1.0, 7.5)], 15.0, _materials["hull_lite"])
	Kit.part(turret, "RearBasket", Vector3(-13.5, 3.5, 0), Kit.beveled_box(Vector3(8.5, 8.5, 17)), _materials["steel"])
	for i in 7:
		Kit.box(turret, "BasketSlat", Vector3(-18.0, 3.5, -8.0 + i * 2.7), Vector3(0.6, 8.0, 0.6), "steel")
	# 炮塔顶部/侧面爆反模块。
	for side in [-1.0, 1.0]:
		for i in 4:
			var era := Kit.box(turret, "ERA%d" % i, Vector3(6.5 - i * 4.6, 13.2, side * 8.8), Vector3(3.8, 2.4, 2.6), "hull_lite")
			era.rotation.y = side * deg_to_rad(6.0)
	# 独立俯仰轴：炮管所有部件挂在 GunPitch 下（rest x=14）。
	gun_pitch = Node3D.new()
	gun_pitch.name = "GunPitch"
	gun_pitch.position = Vector3(14, 7, 0)
	turret.add_child(gun_pitch)
	# 炮盾。
	Kit.part(gun_pitch, "Mantlet", Vector3(0, 0, 0), Kit.beveled_box(Vector3(10, 9.5, 12)), _materials["steel"])
	Kit.profile(gun_pitch, "MantletFace", [Vector2(-4.5,-4.0),Vector2(4.5,-4.0),Vector2(5.2,3.5),Vector2(-5.2,3.5)], 11.0, _materials["hull"])
	# 主炮：身管 + 热护套环 + 抽烟装置 + 炮口制退器。
	var main_gun := _cylinder("Turret/GunPitch/MainGun", Vector3(20, 0, 0), 2.1, 42.0, _materials["steel"], 16)
	main_gun.rotation.z = PI * 0.5
	for i in 4:
		var sleeve := _cylinder("Turret/GunPitch/ThermalSleeve%d" % i, Vector3(9.5 + i * 9.0, 0, 0), 2.45, 2.0, _materials["hull_lite"], 14)
		sleeve.rotation.z = PI * 0.5
	var evac := _cylinder("Turret/GunPitch/FumeExtractor", Vector3(27, 0, 0), 3.0, 6.0, _materials["steel"], 14)
	evac.rotation.z = PI * 0.5
	var muzzle := OmniLight3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0, -26, 0)
	muzzle.light_color = Color("ff9d46")
	muzzle.omni_range = 12.0
	muzzle.visible = false
	main_gun.add_child(muzzle)
	_build_hollow_muzzle()
	# 同轴机枪。
	var coax := _cylinder("Turret/GunPitch/CoaxMG", Vector3(15, -4.2, 7.0), 0.6, 14.0, _materials["steel"], 10)
	coax.rotation.z = PI * 0.5


func _build_sensors_and_details() -> void:
	# 车长周视镜 + 舱盖、装填手舱盖、炮长瞄准镜、热像仪、横风传感器。
	_cylinder("Turret/CommanderCupola", Vector3(-6, 14.5, -5), 4.6, 2.4, _materials["steel"], 16)
	_cylinder("Turret/CommanderHatch", Vector3(-6, 16.2, -5), 4.0, 0.8, _materials["hull"], 16)
	for i in 5:
		var a := TAU * i / 5.0
		_box("Turret/CupolaPeri%d" % i, Vector3(-6 + cos(a) * 3.6, 15.0, -5 + sin(a) * 3.6), Vector3(1.0, 1.2, 0.7), _materials["glass"])
	_cylinder("Turret/LoaderHatch", Vector3(-6, 15.0, 5), 4.2, 1.8, _materials["steel"], 16)
	_box("Turret/GunnerSight", Vector3(4.5, 16.5, -4.5), Vector3(7.0, 3.5, 5.0), _materials["steel"])
	_box("Turret/SightWindow", Vector3(7.6, 17.0, -4.5), Vector3(0.8, 2.2, 3.6), _materials["glass"])
	_box("Turret/ThermalSleeve", Vector3(4.0, 19.0, -4.5), Vector3(4.5, 2.0, 4.0), _materials["glass"])
	# 炮塔两侧烟幕发射器（朝前上），后部横风传感杆。
	for side in [-1.0, 1.0]:
		Kit.smoke_cluster(turret, Vector3(5.5, 11.5, side * 10.5), side, "metal")
		var antenna := _cylinder("Turret/Antenna", Vector3(-12, 24, side * 7.0), 0.24, 22.0, _materials["steel"], 8)
		antenna.rotation.z = deg_to_rad(-4.0 if side < 0.0 else 5.0)
	# 车长机枪（独立可动件挂在枢轴下）。
	_cylinder("Turret/MGMount", Vector3(-4.5, 18.5, -5), 1.2, 6.0, _materials["steel"], 12)
	_box("Turret/MGReceiver", Vector3(-0.5, 21.5, -5), Vector3(8.0, 2.4, 2.2), _materials["steel"])
	_cylinder("Turret/MGBarrel", Vector3(9.0, 21.5, -5), 0.55, 13.0, _materials["steel"], 12).rotation.z = PI * 0.5
	_box("Turret/MGAmmoBox", Vector3(-1.5, 20.5, -7.5), Vector3(3.5, 3.5, 2.8), _materials["hull_lite"])
	# 战术识别面板（保持侧向可读性，不整车涂色）。
	_box("Turret/TacticalPanel", Vector3(-2, 6.5, -12.9), Vector3(5, 5, 0.2), _materials["yellow"])
	_box("Turret/TacticalCenter", Vector3(-2, 6.5, -13.05), Vector3(2.6, 2.6, 0.2), _materials["hull"])


func _box(path: String, pos: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var node := MeshInstance3D.new()
	node.name = path.get_file()
	node.mesh = Kit.beveled_box(size) if size.length() > 4.0 else mesh
	node.position = pos
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var parent_path := path.get_base_dir()
	var parent: Node = self
	if parent_path != ".":
		var existing := get_node_or_null(parent_path)
		if existing == null:
			for part in parent_path.split("/"):
				var child := parent.get_node_or_null(part)
				if child == null:
					child = Node3D.new()
					child.name = part
					parent.add_child(child)
				parent = child
		else:
			parent = existing
	parent.add_child(node)
	return node


func _beveled_box(size: Vector3) -> ArrayMesh:
	# unit_model_catalog.box() 等外部调用仍依赖此入口。
	return Kit.beveled_box(size)


func _build_hollow_muzzle() -> void:
	# 四壁制退器，开口是真腔。
	for side in [-1.0, 1.0]:
		_box("Turret/GunPitch/BrakeWall", Vector3(44, side * 2.3, 0), Vector3(5.4, 0.8, 5.2), _materials["steel"])
		_box("Turret/GunPitch/BrakeSide", Vector3(44, 0, side * 2.3), Vector3(5.4, 3.8, 0.8), _materials["steel"])
	_box("Turret/GunPitch/BoreShadow", Vector3(41.5, 0, 0), Vector3(0.5, 3.7, 3.7), _materials["rubber"])
	# 制退器侧向排气窗。
	for side in [-1.0, 1.0]:
		_box("Turret/GunPitch/BrakePort", Vector3(44, 0, side * 2.35), Vector3(2.2, 2.2, 0.3), _materials["rubber"])


func _build_surface_details() -> void:
	# 前灯组 + 护架、驾驶员潜望镜、拖车钩、备用履带板、翼子板、油箱、工具。
	for side in [-1.0, 1.0]:
		Kit.headlight_cluster(chassis(), side, Vector3(23.0, 15.5, side * 12.0))
		_box("Chassis/TowHook", Vector3(24.5, 5.0, side * 9.5), Vector3(2.6, 2.2, 2.6), _materials["steel"])
		Kit.fuel_drum(chassis(), Vector3(-23.5, 19.5, side * 9.0), 2.4, 6.0)
		Kit.stowage(chassis(), Vector3(-8.0, 22.2, side * 11.0), Vector3(6.0, 3.0, 4.0), "armor")
		# 翼子板。
		Kit.box(chassis(), "Fender", Vector3(0, 11.6, side * 22.6), Vector3(50, 1.0, 3.0), "armor")
	_box("Chassis/DriverPeriscope", Vector3(12.5, 20.8, -4.5), Vector3(4.5, 1.2, 2.0), _materials["glass"])
	for i in 5:
		Kit.box(chassis(), "SpareTread", Vector3(19.5, 14.8, -8.0 + i * 3.6), Vector3(1.0, 3.6, 3.2), "track")
	# 车尾自救木 + 灭火瓶。
	_cylinder("Chassis/LogBeam", Vector3(-24.5, 12.0, 0), 1.8, 20.0, _mat(Color("67563f"), 0.9), 10).rotation.x = PI * 0.5
	for side in [-1.0, 1.0]:
		_cylinder("Chassis/FireBottle", Vector3(-19.0, 21.8, side * 6.0), 1.2, 5.0, _materials["red"], 10)


func chassis() -> Node3D:
	return get_node("Chassis") as Node3D


func _cylinder(path: String, pos: Vector3, radius: float, height: float, material: Material, sides := 12) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = sides
	var node := MeshInstance3D.new()
	node.name = path.get_file()
	node.mesh = mesh
	node.position = pos
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var parent_path := path.get_base_dir()
	var parent: Node = self
	if parent_path != ".":
		var existing := get_node_or_null(parent_path)
		if existing == null:
			for part in parent_path.split("/"):
				var child := parent.get_node_or_null(part)
				if child == null:
					child = Node3D.new()
					child.name = part
					parent.add_child(child)
				parent = child
		else:
			parent = existing
	parent.add_child(node)
	return node


func _make_camouflage_texture() -> ImageTexture:
	var texture_image := Image.create(256, 256, false, Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.seed = 5518
	noise.frequency = 0.012
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	var fine := FastNoiseLite.new()
	fine.seed = 33
	fine.frequency = 0.8
	for y in 256:
		for x in 256:
			var n := noise.get_noise_2d(x, y)
			var c := Color("5e6741")
			if n < -0.18: c = Color("303c2b")
			elif n > 0.22: c = Color("9a8b59")
			var wear := fine.get_noise_2d(x, y) * 0.014
			c += Color(wear, wear, wear, 0)
			texture_image.set_pixel(x, y, c)
	texture_image.generate_mipmaps()
	return ImageTexture.create_from_image(texture_image)


func _build_rig_animations() -> void:
	var player := AnimationPlayer.new()
	player.name = "RigAnimations"
	add_child(player)
	var library := AnimationLibrary.new()
	var yaw := Animation.new()
	yaw.length = 8.0
	var yaw_track := yaw.add_track(Animation.TYPE_ROTATION_3D)
	yaw.track_set_path(yaw_track, NodePath("Turret"))
	for key in 5:
		yaw.rotation_track_insert_key(yaw_track, float(key) * 2, Quaternion(Vector3.UP, float(key) * PI * 0.5))
	library.add_animation("turret_360", yaw)
	var pitch := Animation.new()
	pitch.length = 4.0
	var pitch_track := pitch.add_track(Animation.TYPE_ROTATION_3D)
	pitch.track_set_path(pitch_track, NodePath("Turret/GunPitch"))
	pitch.rotation_track_insert_key(pitch_track, 0, Quaternion(Vector3.BACK, deg_to_rad(-8.0)))
	pitch.rotation_track_insert_key(pitch_track, 2, Quaternion(Vector3.BACK, deg_to_rad(16.0)))
	pitch.rotation_track_insert_key(pitch_track, 4, Quaternion(Vector3.BACK, deg_to_rad(-8.0)))
	library.add_animation("gun_elevation", pitch)
	player.add_animation_library("", library)


func _mat(color: Color, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	return mat
