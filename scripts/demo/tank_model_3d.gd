class_name TankModel3D
extends Node3D
## 可复用的高细节主战坦克模型。
## 坐标约定：+X 为车头，+Z 为右侧；turret 负责水平旋转，gun_pitch 负责炮管俯仰。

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
	_profile("LowerHull", [Vector2(-25, 4), Vector2(21, 4), Vector2(26, 12), Vector2(19, 19), Vector2(-24, 18)], 29, _materials["hull"], chassis)
	_profile("UpperHull", [Vector2(-24, 17), Vector2(25, 12), Vector2(14, 23), Vector2(-22, 23)], 30, _materials["hull_lite"], chassis)
	_box("Chassis/RearDeck", Vector3(-18, 21, 0), Vector3(13, 7, 25), _materials["hull"])
	# 引擎格栅与侧面检修板。
	for i in 5:
		_box("Chassis/EngineGrille%d" % i, Vector3(-22.0 + i * 2.2, 25.1, 0), Vector3(1.2, 0.7, 15), _materials["steel"])
	for side in [-1.0, 1.0]:
		for skirt in 6:
			_box("Chassis/SideSkirt%d_%d" % [int(side), skirt], Vector3(-19 + skirt * 7, 14.0, side * 23.5), Vector3(6.5, 7.5, 1.3), _materials["hull"])
		for i in 5:
			_box("Chassis/ReactiveArmor", Vector3(11.5 - i * 6.0, 17.4, side * 17.0), Vector3(5.8, 5.5, 3.2), _materials["hull_lite"])


func _build_tracks() -> void:
	for side in [-1.0, 1.0]:
		var side_name := "Left" if side < 0.0 else "Right"
		# 连续履带由独立履带板构成，轮组不再被一个实心方块覆盖。
		for link in 56:
			var angle := TAU * float(link) / 56.0
			var lx := cos(angle) * 25.0 - 1.0
			var ly := sin(angle) * 7.6 + 6.7
			var tread := _box("Tracks/%sTread%02d" % [side_name, link], Vector3(lx, ly, side * 19.0), Vector3(2.9, 1.3, 7.8), _materials["track"])
			tread.rotation.z = atan2(7.6 * cos(angle), -25.0 * sin(angle))
		for i in 7:
			var x := -20.0 + i * 6.0
			var wheel := _cylinder("Tracks/%sRoadWheel%d" % [side_name, i], Vector3(x, 6.3, side * 19.0), 5.0, 6.8, _materials["rubber"], 24)
			wheel.rotation.x = PI * 0.5
			_cylinder("Tracks/%sHub%d" % [side_name, i], Vector3(x, 6.3, side * 22.6), 3.3, 0.8, _materials["hull_lite"], 16).rotation.x = PI * 0.5
			for bolt in 6:
				var a := TAU * float(bolt) / 6.0
				_cylinder("Tracks/WheelBolt", Vector3(x + cos(a) * 2.2, 6.3 + sin(a) * 2.2, side * 23.1), 0.28, 0.35, _materials["steel"], 6).rotation.x = PI * 0.5


func _build_turret() -> void:
	turret = Node3D.new()
	turret.name = "Turret"
	turret.position = Vector3(-1, 27, 0)
	add_child(turret)
	# 炮塔底座与倾斜装甲面。
	_cylinder("Turret/Ring", Vector3(0, -2, 0), 13.5, 3.0, _materials["steel"], 32)
	_profile("ArmoredBody", [Vector2(-18, 0), Vector2(16, 0), Vector2(14, 9), Vector2(7, 13), Vector2(-14, 13)], 25, _materials["hull"], turret)
	_box("Turret/RearBasket", Vector3(-13, 3, 0), Vector3(9, 9, 18), _materials["steel"])
	# 炮塔顶部爆反模块。
	for side in [-1.0, 1.0]:
		for i in 4:
			_box("Turret/ArmorBlock", Vector3(8.0 - i * 5.0, 14.0, side * 9.5), Vector3(4.0, 3.0, 3.0), _materials["hull_lite"])
	# 独立俯仰轴，炮管所有部件都挂在这个节点下。
	gun_pitch = Node3D.new()
	gun_pitch.name = "GunPitch"
	gun_pitch.position = Vector3(14, 7, 0)
	turret.add_child(gun_pitch)
	_box("Turret/GunPitch/Mantlet", Vector3(0, 0, 0), Vector3(11, 10, 13), _materials["steel"])
	var main_gun := _cylinder("Turret/GunPitch/MainGun", Vector3(20, 0, 0), 2.15, 42.0, _materials["steel"], 16)
	main_gun.rotation.z = PI * 0.5
	var gun_collar := _cylinder("Turret/GunPitch/GunCollar", Vector3(8, 0, 0), 3.0, 3.5, _materials["hull_lite"], 16)
	gun_collar.rotation.z = PI * 0.5
	var muzzle := OmniLight3D.new()
	muzzle.name = "Muzzle"
	# MainGun 本身旋转了 90 度，转成它的局部坐标，炮口位于 +X=46。
	muzzle.position = Vector3(0, -26, 0)
	muzzle.light_color = Color("ff9d46")
	muzzle.omni_range = 12.0
	muzzle.visible = false
	main_gun.add_child(muzzle)
	# 炮口制退器与热护套环。
	for i in 3:
		var sleeve := _cylinder("Turret/GunPitch/BarrelBand%d" % i, Vector3(12.0 + i * 12.0, 0, 0), 2.55, 1.3, _materials["hull_lite"], 16)
		sleeve.rotation.z = PI * 0.5
	_build_hollow_muzzle()
	# 同轴机枪。
	var coax := _cylinder("Turret/GunPitch/CoaxMG", Vector3(17, -4.0, 7.0), 0.65, 16.0, _materials["steel"], 10)
	coax.rotation.z = PI * 0.5


func _build_sensors_and_details() -> void:
	# 车长舱盖、装填手舱盖、热成像仪、激光测距仪。
	_cylinder("Turret/CommanderHatch", Vector3(-6, 15, -5), 5.0, 2.0, _materials["steel"], 16)
	_cylinder("Turret/LoaderHatch", Vector3(-6, 15, 5), 4.4, 2.0, _materials["steel"], 16)
	_box("Turret/OpticsHousing", Vector3(5, 17, -4), Vector3(8, 4, 6), _materials["steel"])
	_box("Turret/RangeFinder", Vector3(5, 20, -4), Vector3(4, 2, 8), _materials["glass"])
	for side in [-1.0, 1.0]:
		var antenna := _cylinder("Turret/Antenna", Vector3(-12, 27, side * 7.5), 0.26, 26.0, _materials["steel"], 8)
		antenna.rotation.z = deg_to_rad(-4.0 if side < 0.0 else 5.0)
		_box("Turret/SmokeLauncher", Vector3(5, 12, side * 11.0), Vector3(7, 5, 4), _materials["steel"])
		for i in 3:
			var tube := _cylinder("Turret/SmokeTube", Vector3(3.0 + i * 3.0, 13.0, side * 13.5), 1.15, 4.0, _materials["steel"], 10)
			tube.rotation.z = deg_to_rad(-25.0)
	# 战术识别面板。
	_box("Chassis/AlliedMark", Vector3(24.2, 19, 0), Vector3(0.8, 5.0, 9.0), _materials["blue"] if _allied else _materials["red"])


func _box(path: String, pos: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var node := MeshInstance3D.new()
	node.name = path.get_file()
	node.mesh = _beveled_box(size) if size.length() > 4.0 else mesh
	node.position = pos
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var parent_path := path.get_base_dir()
	var parent: Node = self
	if parent_path != ".":
		var existing := get_node_or_null(parent_path)
		if existing == null:
			var parts := parent_path.split("/")
			for part in parts:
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
	# 装甲、工具箱、炮盾等采用几何倒角，近景能读出边缘高光。
	var h := size * 0.5
	var bevel := minf(minf(size.x, size.y), size.z) * 0.10
	bevel = minf(bevel, 0.65)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		for sign_axis in [-1.0, 1.0]:
			var poly: Array[Vector3] = []
			# Face interiors stop at the bevel, rather than overlapping its edge quads.
			for pair in [Vector2(-h[u]+bevel,-h[v]+bevel),Vector2(h[u]-bevel,-h[v]+bevel),Vector2(h[u]-bevel,h[v]-bevel),Vector2(-h[u]+bevel,h[v]-bevel)]:
				var p := Vector3.ZERO
				p[axis] = h[axis] * sign_axis
				p[u] = pair.x
				p[v] = pair.y
				poly.append(p)
			_emit_box_face(st, poly)
		# 每个轴方向四条斜面棱。
		for su in [-1.0, 1.0]:
			for sv in [-1.0, 1.0]:
				var poly: Array[Vector3] = []
				for item in [Vector2(-h[axis] + bevel, 0), Vector2(h[axis] - bevel, 0), Vector2(h[axis] - bevel, 1), Vector2(-h[axis] + bevel, 1)]:
					var p := Vector3.ZERO
					p[axis] = item.x
					p[u] = su * (h[u] - bevel * item.y)
					p[v] = sv * (h[v] - bevel * (1.0 - item.y))
					poly.append(p)
				_emit_box_face(st, poly)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_emit_box_face(st, [Vector3(sx * h.x, sy * (h.y - bevel), sz * (h.z - bevel)), Vector3(sx * (h.x - bevel), sy * h.y, sz * (h.z - bevel)), Vector3(sx * (h.x - bevel), sy * (h.y - bevel), sz * h.z)])
	st.generate_normals()
	return st.commit()


func _emit_box_face(st: SurfaceTool, vertices: Array[Vector3]) -> void:
	var poly := vertices.duplicate()
	var center := Vector3.ZERO
	for p in poly: center += p
	center /= poly.size()
	# Godot 使用顺时针正面。
	if (poly[1] - poly[0]).cross(poly[2] - poly[0]).dot(center) > 0:
		poly.reverse()
	for i in range(1, poly.size() - 1):
		for p in [poly[0], poly[i], poly[i + 1]]:
			st.set_uv(Vector2(p.x, p.z) * 0.025)
			st.add_vertex(p)


func _build_hollow_muzzle() -> void:
	# 四壁制退器，开口是真的空腔，而不是炮管末端的一块实心方盒。
	for side in [-1.0, 1.0]:
		_box("Turret/GunPitch/BrakeWall", Vector3(44, side * 2.3, 0), Vector3(5.4, 0.8, 5.2), _materials["steel"])
		_box("Turret/GunPitch/BrakeSide", Vector3(44, 0, side * 2.3), Vector3(5.4, 3.8, 0.8), _materials["steel"])
	_box("Turret/GunPitch/BoreShadow", Vector3(41.5, 0, 0), Vector3(0.5, 3.7, 3.7), _materials["rubber"])


func _build_surface_details() -> void:
	# 前灯、驾驶员潜望镜、拖车钩、备用履带、燃料箱与车载工具。
	for side in [-1.0, 1.0]:
		_box("Chassis/HeadlampGuard", Vector3(23, 17, side * 13), Vector3(3.2, 3.2, 4), _materials["steel"])
		_box("Chassis/Headlamp", Vector3(24.8, 17, side * 13), Vector3(0.3, 1.9, 2.5), _materials["white"])
		_box("Chassis/TowHook", Vector3(25, 6, side * 10), Vector3(3, 2.5, 3), _materials["steel"])
		_box("Chassis/RearToolbox", Vector3(-20, 25, side * 10), Vector3(8, 4, 6), _materials["hull"])
		for i in 9:
			_cylinder("Chassis/SkirtBolt", Vector3(-20 + i * 4.6, 18.5, side * 24.0), 0.32, 0.3, _materials["steel"], 8).rotation.x = PI * 0.5
	_box("Chassis/DriverPeriscope", Vector3(13, 24, -5), Vector3(5, 1.5, 2), _materials["glass"])
	for i in 5:
		_box("Chassis/SpareTread", Vector3(20.2, 15.6, -9 + i * 4.0), Vector3(1.2, 4.0, 3.6), _materials["steel"])
	# 独立的车长机枪。
	_cylinder("Turret/MGMount", Vector3(-4, 20, -5), 1.3, 8, _materials["steel"], 12)
	_box("Turret/MGReceiver", Vector3(0, 24, -5), Vector3(9, 2.5, 2.4), _materials["steel"])
	_cylinder("Turret/MGBarrel", Vector3(10, 24, -5), 0.6, 14, _materials["steel"], 12).rotation.z = PI * 0.5
	_box("Turret/MGAmmoBox", Vector3(-1, 23, -8), Vector3(4, 4, 3), _materials["hull_lite"])
	for i in 7:
		_box("Turret/BasketSlat", Vector3(-19, 3, -9 + i * 3), Vector3(0.7, 8, 0.7), _materials["steel"])
	# 黄色战术标识，不把整车涂成蓝/红玩具。
	_box("Turret/TacticalPanel", Vector3(-2, 7, -12.8), Vector3(5, 5, 0.2), _materials["yellow"])
	_box("Turret/TacticalCenter", Vector3(-2, 7, -13), Vector3(2.6, 2.6, 0.2), _materials["hull"])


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
	# GLB 中可直接播放的演示动画，不把炮控枢轴焊死到车体。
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


func _profile(mesh_name: String, points: Array, width: float, material: Material, parent: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var polygon := PackedVector2Array(points)
	var tris := Geometry2D.triangulate_polygon(polygon)
	for side in [-1.0, 1.0]:
		for i in range(0, tris.size(), 3):
			var indices := [tris[i], tris[i + 1], tris[i + 2]]
			if side < 0: indices.reverse()
			for idx in indices:
				var p: Vector2 = polygon[idx]
				st.set_uv(p * 0.03)
				st.add_vertex(Vector3(p.x, p.y, width * 0.5 * side))
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		for p in [Vector3(a.x, a.y, -width / 2), Vector3(a.x, a.y, width / 2), Vector3(b.x, b.y, width / 2), Vector3(a.x, a.y, -width / 2), Vector3(b.x, b.y, width / 2), Vector3(b.x, b.y, -width / 2)]:
			st.set_uv(Vector2(p.x, p.z) * 0.03)
			st.add_vertex(p)
	st.generate_normals()
	var node := MeshInstance3D.new()
	node.name = mesh_name
	node.mesh = st.commit()
	node.material_override = material
	# 自建闭合装甲表面，双面避免各面三角绕序差异。
	var double_sided := material.duplicate() as StandardMaterial3D
	double_sided.cull_mode = BaseMaterial3D.CULL_DISABLED
	node.material_override = double_sided
	parent.add_child(node)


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


func _mat(color: Color, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	return mat


func _emissive(color: Color, emission: Color, energy: float) -> StandardMaterial3D:
	var mat := _mat(color, 0.42, 0.12)
	mat.emission_enabled = true
	mat.emission = emission
	mat.emission_energy_multiplier = energy
	return mat
