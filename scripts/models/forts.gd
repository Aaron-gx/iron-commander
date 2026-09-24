extends RefCounted
## 野战工事族：sandbags/trench/bunker/mines/wire/hedgehog。
## 重要：保持 physical_cover.gd 的碰撞体尺寸包络（见各方块注释）。
const Kit = preload("res://scripts/models/kit.gd")


static func _cyl(parent: Node3D, name: String, p: Vector3, r: float, h: float, mat: Variant, sides := 12) -> MeshInstance3D:
	return Kit.cylinder(parent, name, p, r, h, mat, -1, sides)


## 沙袋掩体：三层错落沙袋墙（碰撞 40×12×7）。袋体扁长、错缝码放、竖袋压顶。
static func build_sandbags(root: Node3D) -> void:
	for row in 3:
		var count := 7 - row
		for i in count:
			var x := -18.0 + i * 5.6 + (2.8 if row % 2 else 0.0)
			var upright := (i + row) % 4 == 0
			var sx := 2.2 if upright else 4.4
			var sz := 4.0 if upright else 2.8
			var bag := Kit.sphere(root, "Sandbag", Vector3(x, row * 2.7 + 1.6, 0), Vector3(sx, 1.7, sz), "sand" if (i + row) % 3 else "sand_dark")
			bag.rotation.y = sin(i * 1.3 + row) * 0.18
	# 后侧补一道矮墙（不挡射界）。
	for i in 5:
		var x := -14 + i * 6.5
		Kit.sphere(root, "SandbagRear", Vector3(x, 9.2, -4.5), Vector3(4.2, 1.6, 2.6), "sand_dark" if i % 2 else "sand")
	# 墙后小弹药箱与散袋。
	Kit.box(root, "AmmoCrate", Vector3(6, 2.5, -8), Vector3(5.0, 4.0, 4.0), "wood")
	Kit.sphere(root, "LooseBag", Vector3(-20, 1.2, -6), Vector3(3.8, 1.4, 2.6), "sand_dark")


## 战壕：两侧土堤 + 内衬木板 + 底板（碰撞 62×10×12 ×2 岸）。
static func build_trench(root: Node3D) -> void:
	for side in [-1, 1]:
		# 土堤（梯形断面轮廓，斜面更真实）。
		Kit.profile(root, "EarthBank", [Vector2(-31, 0), Vector2(31, 0), Vector2(31, 9), Vector2(26, 10), Vector2(-28, 10), Vector2(-31, 6)], 11.0, "sand").position.z = side * 18
		# 内侧木挡板（密排立木）。
		for i in 17:
			var x := -29 + i * 3.4
			Kit.box(root, "TimberWall", Vector3(x, 4.5, side * 10.5), Vector3(3.0, 9.0, 1.4), "wood")
		# 堤顶覆土碎块。
		for i in 6:
			Kit.sphere(root, "DirtMound", Vector3(-26 + i * 10.5, 10.2, side * 17), Vector3(3.5, 1.6, 3.5), "sand")
	# 底板铺板。
	for i in 13:
		Kit.box(root, "Duckboard", Vector3(-30 + i * 5.0, 0.7, 0), Vector3(4.0, 1.2, 20.0), "wood")


## 地堡：混凝土碉堡（碰撞：墙 6×18×36 x±21、顶 48×5×38、入口 12×18×6、胸墙 36×10×6、过梁 36×5×6）。
static func build_bunker(root: Node3D) -> void:
	# 主体：左右承重墙 + 大顶盖（保持碰撞包络）。
	for side in [-1, 1]:
		Kit.box(root, "SideWall", Vector3(side * 21, 9, 0), Vector3(6, 18, 36), "concrete")
		# 墙面接缝与扶壁。
		for i in 3:
			Kit.box(root, "WallSeam", Vector3(side * 21, 9, -12 + i * 12), Vector3(6.4, 18.2, 0.6), "dark")
		Kit.box(root, "Buttress", Vector3(side * 24.5, 7, -14), Vector3(2.0, 14, 4.0), "concrete")
		Kit.box(root, "Buttress", Vector3(side * 24.5, 7, 14), Vector3(2.0, 14, 4.0), "concrete")
	Kit.box(root, "Roof", Vector3(0, 21, 0), Vector3(48, 5, 38), "concrete")
	# 顶盖檐口与通风管、检修口。
	Kit.box(root, "RoofLip", Vector3(0, 23.5, 0), Vector3(50, 1.0, 40), "concrete")
	_cyl(root, "VentPipe", Vector3(-12, 26, 8), 1.5, 5.0, "metal", 10)
	_cyl(root, "VentCap", Vector3(-12, 28.8, 8), 2.2, 0.8, "metal", 10)
	Kit.box(root, "AccessHatch", Vector3(8, 24.2, -6), Vector3(6.0, 0.8, 6.0), "metal")
	# 前侧射击胸墙 + 射孔过梁 + 黑洞射孔。
	Kit.box(root, "FiringParapet", Vector3(0, 5, -15), Vector3(36, 10, 6), "concrete")
	Kit.box(root, "SlitLintel", Vector3(0, 17, -15), Vector3(36, 5, 6), "concrete")
	# 射孔暗腔（内嵌黑面，形成真实射孔感）。
	Kit.box(root, "EmbrasureVoid", Vector3(0, 11.5, -15.5), Vector3(28, 4.5, 1.0), "dark")
	Kit.box(root, "EmbrasureSill", Vector3(0, 8.8, -15), Vector3(30, 1.2, 5.0), "concrete")
	# 后方入口通道（两侧门垛 + 门洞）。
	for side in [-1, 1]:
		Kit.box(root, "Entrance", Vector3(side * 15, 9, 15), Vector3(12, 18, 6), "concrete")
	Kit.box(root, "EntranceVoid", Vector3(0, 8, 16.5), Vector3(16, 14, 1.0), "dark")
	# 顶部覆土迷彩。
	for i in 5:
		Kit.sphere(root, "CamoMound", Vector3(-18 + i * 9, 24.5, -4 + (i % 3) * 5), Vector3(4.0, 1.6, 4.0), "camo")


## 雷场：3×3 地雷阵 + 警示牌（保持 ~34×34 散布）。
static func build_mines(root: Node3D) -> void:
	for i in 9:
		var gx := (i % 3 - 1) * 16.0
		var gz := (i / 3 - 1) * 16.0
		# 反坦克雷：圆盘雷体 + 引信 + 覆土环。
		_cyl(root, "MineBody", Vector3(gx, 0.9, gz), 3.2, 1.8, "armor", 14)
		_cyl(root, "MineFuse", Vector3(gx, 2.0, gz), 0.8, 0.8, "metal", 8)
		Kit.sphere(root, "DirtRing", Vector3(gx, 0.5, gz), Vector3(4.5, 1.0, 4.5), "sand")
	# 警示牌（立柱 + 骷髅警示板 + 骷髅图案）。
	Kit.rod(root, "Signpost", Vector3(24, 0, 0), Vector3(24, 16, 0), 0.6, "wood")
	Kit.box(root, "WarningSign", Vector3(24, 13.5, 0), Vector3(0.6, 8.0, 11.0), "red")
	Kit.box(root, "SignBorder", Vector3(24.2, 13.5, 0), Vector3(0.2, 8.6, 11.6), "white")
	# 骷髅示意（白圆 + 下颌方 + 双眼洞）。
	Kit.sphere(root, "Skull", Vector3(24.6, 15, 0), Vector3(2.2, 2.2, 0.5), "white")
	Kit.box(root, "Jaw", Vector3(24.6, 12.6, 0), Vector3(0.5, 1.5, 2.0), "white")
	for side in [-1, 1]:
		Kit.box(root, "EyeHole", Vector3(24.8, 15.3, side * 0.8), Vector3(0.2, 0.8, 0.7), "dark")


## 铁丝网：木桩 + 螺旋带刺铁丝 + 斜拉线（保持 ~64 长）。
static func build_wire(root: Node3D) -> void:
	# 三列桩（前后错开）。
	for x in [-26, 0, 26]:
		Kit.rod(root, "Stake", Vector3(x, 0, 0), Vector3(x, 17, 0), 0.65, "metal")
		Kit.rod(root, "StakeBrace", Vector3(x, 0, 0), Vector3(x + 4, 12, 0), 0.4, "metal")
	# 主螺旋铁丝（两股交错，螺旋起伏）。
	for strand in 2:
		for i in 80:
			var a := Vector3(-32 + i * 0.8, 8 + sin(i * 0.65 + strand * PI) * 6.5, cos(i * 0.65 + strand * PI) * 6.5)
			var b := Vector3(-32 + (i + 1) * 0.8, 8 + sin((i + 1) * 0.65 + strand * PI) * 6.5, cos((i + 1) * 0.65 + strand * PI) * 6.5)
			Kit.rod(root, "WireCoil", a, b, 0.14, "metal")
	# 桩间水平拉线。
	for y in [4.0, 9.0, 14.0]:
		for i in 2:
			Kit.rod(root, "WireLine", Vector3(-26 + i * 26, y, 0), Vector3(-26 + (i + 1) * 26, y, 0), 0.12, "metal")
	# 顶部警示条（红白相间小段）。
	for i in 4:
		Kit.box(root, "Tag", Vector3(-20 + i * 12, 14.5, 0), Vector3(3.0, 1.6, 0.15), "red" if i % 2 else "white")


## 反坦克刺猬：三根交叉钢梁 + 中央焊点（碰撞 ~22×16×22）。
static func build_hedgehog(root: Node3D) -> void:
	# 三根 H 型钢互穿。
	for axis in [Vector3(1, 1, 0), Vector3(-1, 1, 0), Vector3(0, 0.4, 1)]:
		var beam := Kit.box(root, "SteelBeam", Vector3(0, 11, 0), Vector3(2.6, 34, 2.6), "metal")
		beam.quaternion = Quaternion(Vector3.UP, axis.normalized())
		# 梁端斜切感（端部小楔块）。
		var tip := Kit.box(root, "BeamTip", Vector3(0, 0, 0), Vector3(2.4, 2.4, 2.4), "metal")
		tip.quaternion = beam.quaternion
		tip.position = beam.quaternion * Vector3(0, 16.5, 0)
	# 中央焊点与底部混凝土残块。
	Kit.sphere(root, "WeldNode", Vector3(0, 11, 0), Vector3(3.2, 3.2, 3.2), "dark")
	Kit.box(root, "Debris", Vector3(0, 0.8, 0), Vector3(6.0, 1.6, 6.0), "concrete")
