extends RefCounted
## 写实重建共享建模件：材质、倒角盒、轮廓板、履带链节、轮组等。
## 坐标约定：+X 车头方向，轮胎/履带最低点落在 Y=0。
const Sculpt = preload("res://scripts/demo/sculpted_meshes.gd")

static var mats := {}
static var mesh_cache := {}
static var camouflage: ImageTexture
static var camo_dark: ImageTexture

static func material(key: String) -> StandardMaterial3D:
	if mats.has(key): return mats[key]
	var colors := {"cloth":"62664a","armor":"485640","camo":"8b8760","dark":"242c28","metal":"424c4d","rubber":"1c2220","skin":"b99a76","glass":"477b87","red":"ab4940","blue":"5797b5","white":"d5d5bd","brass":"ac8e40","wood":"67563f","sand":"7d7050","sand_dark":"6a5f45","concrete":"727a70","fire":"ffb74c","yellow":"d6ab3a","track":"282f2b","armor_dark":"2f3a30","canvas":"5b5f4a"}
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(colors.get(key, "62664a"))
	m.roughness = 0.86
	if key in ["cloth","armor","camo","canvas"]:
		if camouflage == null: _make_camo()
		m.albedo_color = Color(0.85,0.89,0.79) if key=="cloth" else Color(0.82,0.84,0.76) if key=="canvas" else Color.WHITE
		m.albedo_texture = camouflage
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * (0.2 if key=="cloth" else 0.04)
	if key in ["metal","track"]:
		if camo_dark == null: _make_camo()
		m.metallic = 0.55 if key=="metal" else 0.18
	if key == "glass": m.roughness = 0.18; m.metallic = 0.55
	if key == "fire":
		m.emission_enabled = true
		m.emission = Color("ffb642")
		m.emission_energy_multiplier = 3
	mats[key] = m
	return m


static func _make_camo() -> void:
	var image := Image.create(128,128,false,Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.seed = 913
	noise.frequency = 0.055
	for y in 128:
		for x in 128:
			var v := noise.get_noise_2d(x,y)
			image.set_pixel(x,y,Color("333e2e") if v < -0.18 else Color("8c8558") if v > 0.17 else Color("5b6441"))
	image.generate_mipmaps()
	camouflage = ImageTexture.create_from_image(image)
	var dark := Image.create(64,64,false,Image.FORMAT_RGB8)
	var wear := FastNoiseLite.new()
	wear.seed = 41
	wear.frequency = 0.35
	for y in 64:
		for x in 64:
			var v := wear.get_noise_2d(x,y) * 0.5 + 0.5
			dark.set_pixel(x,y,Color(0.10+v*0.10,0.11+v*0.10,0.10+v*0.08))
	dark.generate_mipmaps()
	camo_dark = ImageTexture.create_from_image(dark)


static func box(parent: Node3D, name: String, p: Vector3, size: Vector3, mat: Variant) -> MeshInstance3D:
	var key := "box" + str(size)
	if not mesh_cache.has(key): mesh_cache[key] = beveled_box(size)
	return part(parent, name, p, mesh_cache[key], mat)


static func raw_box(parent: Node3D, name: String, p: Vector3, size: Vector3, mat: Variant) -> MeshInstance3D:
	var key := "rbox" + str(size)
	if not mesh_cache.has(key):
		var mesh := BoxMesh.new()
		mesh.size = size
		mesh_cache[key] = mesh
	return part(parent, name, p, mesh_cache[key], mat)


static func cylinder(parent: Node3D, name: String, p: Vector3, radius: float, height: float, mat: Variant, top := -1.0, sides := 12) -> MeshInstance3D:
	var key := "cyl%s/%s/%s/%s" % [radius, height, top, sides]
	if not mesh_cache.has(key):
		var mesh := CylinderMesh.new()
		mesh.bottom_radius = radius
		mesh.top_radius = radius if top < 0 else top
		mesh.height = height
		mesh.radial_segments = sides
		mesh_cache[key] = mesh
	return part(parent, name, p, mesh_cache[key], mat)


static func sphere(parent: Node3D, name: String, p: Vector3, size: Vector3, mat: Variant) -> MeshInstance3D:
	var key := "sphere"
	if not mesh_cache.has(key):
		var mesh := SphereMesh.new()
		mesh.radius = 1
		mesh.height = 2
		mesh.radial_segments = 20
		mesh.rings = 10
		mesh_cache[key] = mesh
	var node := part(parent, name, p, mesh_cache[key], mat)
	node.scale = size
	return node


static func part(parent: Node3D, name: String, p: Vector3, mesh: Mesh, mat: Variant) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = name
	node.mesh = mesh
	node.position = p
	node.material_override = material(mat) if mat is String else mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(node)
	return node


## 带逐面材质的部件：surface_mats 为 {surface_index: 材质key}。
## 与 _merge_static_parts 的按面材质合批配合，让复合件也能正确合批。
static func part_faces(parent: Node3D, name: String, p: Vector3, mesh: Mesh, surface_mats: Dictionary, fallback := "metal") -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = name
	node.mesh = mesh
	node.position = p
	for i in mesh.get_surface_count():
		node.set_surface_override_material(i, material(surface_mats.get(i, fallback)))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(node)
	return node


static func pivot(parent: Node3D, name: String, p: Vector3) -> Node3D:
	var node := Node3D.new()
	node.name = name
	node.position = p
	parent.add_child(node)
	return node


static func rod(parent: Node3D, name: String, a: Vector3, b: Vector3, radius: float, mat: Variant) -> Node3D:
	var node := cylinder(parent, name, (a+b)*0.5, radius, a.distance_to(b), mat)
	node.quaternion = Quaternion(Vector3.UP, (b-a).normalized())
	return node


## 沿 Z 轴挤出的侧面轮廓板（装甲车体/炮塔/炮盾等）。mat 可为材质 key 或 Material。
static func profile(parent: Node3D, name: String, points: Array, width: float, mat: Variant) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var polygon := PackedVector2Array(points)
	var tris := Geometry2D.triangulate_polygon(polygon)
	for side in [-1.0, 1.0]:
		for i in range(0, tris.size(), 3):
			var indices := [tris[i], tris[i+1], tris[i+2]]
			if side < 0: indices.reverse()
			for idx in indices:
				var v: Vector2 = polygon[idx]
				st.set_uv(v * 0.03)
				st.add_vertex(Vector3(v.x, v.y, width * 0.5 * side))
	for i in polygon.size():
		var a: Vector2 = polygon[i]
		var b: Vector2 = polygon[(i+1) % polygon.size()]
		for p in [Vector3(a.x,a.y,-width/2), Vector3(a.x,a.y,width/2), Vector3(b.x,b.y,width/2), Vector3(a.x,a.y,-width/2), Vector3(b.x,b.y,width/2), Vector3(b.x,b.y,-width/2)]:
			st.set_uv(Vector2(p.x, p.z) * 0.03)
			st.add_vertex(p)
	st.generate_normals()
	var node := MeshInstance3D.new()
	node.name = name
	node.mesh = st.commit()
	var base_mat: Material = material(mat) if mat is String else mat
	var double_sided := base_mat.duplicate() as StandardMaterial3D
	double_sided.cull_mode = BaseMaterial3D.CULL_DISABLED
	node.material_override = double_sided
	parent.add_child(node)
	return node


## 环列 loft（铸造炮塔/整流罩/机身截面等）。rings 元素为 Vector4(y, rx, rz, x_offset)。
static func loft(parent: Node3D, name: String, rings: Array, mat: Variant, segments := 20) -> MeshInstance3D:
	var typed: Array[Vector4] = []
	typed.assign(rings)
	var mesh := Sculpt.loft(typed, segments, 0.0)
	var node := MeshInstance3D.new()
	node.name = name
	node.mesh = mesh
	var base_mat: Material = material(mat) if mat is String else mat
	var double_sided := base_mat.duplicate() as StandardMaterial3D
	double_sided.cull_mode = BaseMaterial3D.CULL_DISABLED
	node.material_override = double_sided
	parent.add_child(node)
	return node


## 几何倒角盒（供合批静态件使用）。
static func beveled_box(size: Vector3) -> ArrayMesh:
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
			for pair in [Vector2(-h[u]+bevel,-h[v]+bevel),Vector2(h[u]-bevel,-h[v]+bevel),Vector2(h[u]-bevel,h[v]-bevel),Vector2(-h[u]+bevel,h[v]-bevel)]:
				var p := Vector3.ZERO
				p[axis] = h[axis] * sign_axis
				p[u] = pair.x
				p[v] = pair.y
				poly.append(p)
			_emit_face(st, poly)
		for su in [-1.0, 1.0]:
			for sv in [-1.0, 1.0]:
				var poly: Array[Vector3] = []
				for item in [Vector2(-h[axis]+bevel,0), Vector2(h[axis]-bevel,0), Vector2(h[axis]-bevel,1), Vector2(-h[axis]+bevel,1)]:
					var p := Vector3.ZERO
					p[axis] = item.x
					p[u] = su * (h[u] - bevel * item.y)
					p[v] = sv * (h[v] - bevel * (1.0 - item.y))
					poly.append(p)
				_emit_face(st, poly)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_emit_face(st, [Vector3(sx*h.x, sy*(h.y-bevel), sz*(h.z-bevel)), Vector3(sx*(h.x-bevel), sy*h.y, sz*(h.z-bevel)), Vector3(sx*(h.x-bevel), sy*(h.y-bevel), sz*h.z)])
	st.generate_normals()
	return st.commit()


static func _emit_face(st: SurfaceTool, vertices: Array) -> void:
	var poly := vertices.duplicate()
	var center := Vector3.ZERO
	for p in poly: center += p
	center /= poly.size()
	if (poly[1] - poly[0]).cross(poly[2] - poly[0]).dot(center) > 0:
		poly.reverse()
	for i in range(1, poly.size() - 1):
		for p in [poly[0], poly[i], poly[i + 1]]:
			st.set_uv(Vector2(p.x, p.z) * 0.025)
			st.add_vertex(p)


## 履带链节（含诱导齿），整条履带共用同一份网格。
static func tread_mesh() -> ArrayMesh:
	if mesh_cache.has("tread_link"): return mesh_cache["tread_link"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := beveled_box(Vector3(2.6, 1.15, 8.2))
	var horn := beveled_box(Vector3(1.1, 1.7, 1.4))
	st.append_from(base, 0, Transform3D.IDENTITY)
	st.append_from(horn, 0, Transform3D(Basis(), Vector3(0, 0.6, 0)))
	var mesh := st.commit()
	mesh_cache["tread_link"] = mesh
	return mesh


## 轮胎（橡胶圈 + 轮圈 + 轮毂 + 螺栓），单网格多 surface。
## 轮圈/轮毂沿轴向略宽于轮胎，侧面能读出同心圆层次。
## surface 0=胎面, 1..N=金属件。
static func wheel_mesh(radius: float, width: float, hub := 0.55) -> ArrayMesh:
	var key := "wheel%s/%s/%s" % [radius, width, hub]
	if mesh_cache.has(key): return mesh_cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tire := CylinderMesh.new()
	tire.bottom_radius = radius
	tire.top_radius = radius
	tire.height = width * 0.82
	tire.radial_segments = 18
	var rim := CylinderMesh.new()
	rim.bottom_radius = radius * 0.60
	rim.top_radius = radius * 0.60
	rim.height = width * 0.95
	rim.radial_segments = 12
	var hubc := CylinderMesh.new()
	hubc.bottom_radius = radius * hub * 0.5
	hubc.top_radius = radius * hub * 0.5
	hubc.height = width * 1.10
	hubc.radial_segments = 10
	var m := Transform3D.IDENTITY
	st.append_from(tire, 0, m)
	st.append_from(rim, 0, m)
	st.append_from(hubc, 0, m)
	for i in 6:
		var a := TAU * i / 6.0
		var bolt := CylinderMesh.new()
		bolt.bottom_radius = radius * 0.09
		bolt.top_radius = radius * 0.09
		bolt.height = width * 1.45
		bolt.radial_segments = 6
		st.append_from(bolt, 0, Transform3D(Basis(), Vector3(cos(a)*radius*0.40, sin(a)*radius*0.40, 0)))
	var mesh := st.commit()
	mesh_cache[key] = mesh
	return mesh


## 沿 Z 轴放轮（车侧）：胎面橡胶 + 金属轮件自动分面材质。mat 可为 key 或 Material。
static func wheel(parent: Node3D, name: String, p: Vector3, radius: float, width: float, mat: Variant = "") -> MeshInstance3D:
	var mesh := wheel_mesh(radius, width)
	var mats := {0: material("rubber") if not (mat is Material) else mat}
	var metal_mat: Material = mat if mat is Material else material("metal")
	for i in range(1, mesh.get_surface_count()): mats[i] = metal_mat
	var node := part_faces_mat(parent, name, p, mesh, mats)
	node.rotation.x = PI * 0.5
	return node


## 负重轮（坦克）：橡胶缘 + 轮毂 + 螺栓，分面材质。
static func road_wheel(parent: Node3D, name: String, p: Vector3, radius: float, width: float, rubber_mat: Variant = "rubber", metal_mat: Variant = "metal") -> MeshInstance3D:
	var mesh := wheel_mesh(radius, width, 0.7)
	var mats := {0: rubber_mat if rubber_mat is Material else material(rubber_mat)}
	var m: Material = metal_mat if metal_mat is Material else material(metal_mat)
	for i in range(1, mesh.get_surface_count()): mats[i] = m
	var node := part_faces_mat(parent, name, p, mesh, mats)
	node.rotation.x = PI * 0.5
	return node


## part_faces 的 Material 版本。
static func part_faces_mat(parent: Node3D, name: String, p: Vector3, mesh: Mesh, surface_mats: Dictionary) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = name
	node.mesh = mesh
	node.position = p
	for i in mesh.get_surface_count():
		if surface_mats.has(i): node.set_surface_override_material(i, surface_mats[i])
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(node)
	return node


## 主动轮/诱导轮：全金属齿盘。mat 可为 key 或 Material。
static func sprocket(parent: Node3D, name: String, p: Vector3, radius: float, width: float, mat: Variant = "metal") -> MeshInstance3D:
	var key := "sprocket%s/%s" % [radius, width]
	if not mesh_cache.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var disc := CylinderMesh.new()
		disc.bottom_radius = radius
		disc.top_radius = radius
		disc.height = width
		disc.radial_segments = 14
		st.append_from(disc, 0, Transform3D.IDENTITY)
		for i in 14:
			var a := TAU * i / 14.0
			var tooth := beveled_box(Vector3(1.1, 1.6, width * 0.9))
			var rot := Transform3D(Basis(Vector3.FORWARD, -a), Vector3(cos(a) * radius, sin(a) * radius, 0))
			st.append_from(tooth, 0, rot)
		mesh_cache[key] = st.commit()
	var node := part(parent, name, p, mesh_cache[key], mat)
	node.rotation.x = PI * 0.5
	return node


## 车辆顶灯/雾灯成组。
static func headlight_cluster(parent: Node3D, side: float, p: Vector3) -> void:
	box(parent, "HeadlampGuard", p + Vector3(0, 0, side * 0.4), Vector3(3.0, 3.0, 3.6), "dark")
	box(parent, "Headlamp", p + Vector3(1.5, 0, side * 0.4), Vector3(0.4, 2.0, 2.6), "white")
	box(parent, "IRLight", p + Vector3(1.0, 0, -side * 2.6), Vector3(1.6, 1.6, 1.6), "glass")


## 烟幕发射器 4 联组（朝前上方），挂到给定枢轴。mat 可为 key 或 Material。
static func smoke_cluster(parent: Node3D, base: Vector3, side: float, mat: Variant = "metal") -> void:
	box(parent, "SmokeMount", base + Vector3(0, 0, side * 1.6), Vector3(2.2, 2.4, 4.6), mat)
	for i in 4:
		var tube := cylinder(parent, "SmokeTube", base + Vector3(0.4, 0.4 + (i / 2) * 1.3, side * (0.4 + (i % 2) * 1.4)), 0.85, 3.6, mat, -1, 8)
		tube.rotation.z = deg_to_rad(-62.0)
		tube.rotation.y = side * deg_to_rad(18.0)


## 车顶天线。
static func antenna(parent: Node3D, p: Vector3, h := 18.0) -> void:
	var mast := cylinder(parent, "AntennaWhip", p + Vector3(0, h * 0.5, 0), 0.18, h, "dark", -1, 6)
	mast.rotation.z = deg_to_rad(-3.0)
	cylinder(parent, "AntennaBase", p + Vector3(0, 0.7, 0), 0.7, 1.4, "metal", -1, 8)


## 工具箱与油桶等车载杂物。
static func stowage(parent: Node3D, p: Vector3, size: Vector3, mat := "armor") -> MeshInstance3D:
	var box_node := box(parent, "StowageBin", p, size, mat)
	for sx in [-1.0, 1.0]:
		box(parent, "BinLatch", p + Vector3(sx * (size.x * 0.30), size.y * 0.52, 0), Vector3(0.6, 0.3, 1.0), "metal")
	return box_node


static func fuel_drum(parent: Node3D, p: Vector3, r := 2.6, h := 6.5) -> void:
	cylinder(parent, "FuelDrum", p, r, h, "camo", -1, 14).rotation.z = PI * 0.5
	for dx in [-h * 0.35, h * 0.35]:
		cylinder(parent, "DrumBand", p + Vector3(dx, 0, 0), r * 1.03, 0.5, "dark", -1, 14).rotation.z = PI * 0.5


## 履带行走路径：前诱导轮圆弧 + 接地平段 + 后主动轮圆弧 + 上支段。
static func track_path(half_len: float, bottom_y: float, top_y: float, front_r: float, rear_r: float) -> Array:
	var pts: Array[Vector2] = []
	var n := 72
	var front_c := Vector2(half_len, bottom_y + front_r)
	var rear_c := Vector2(-half_len, bottom_y + rear_r)
	# 底部接地段
	for i in 14:
		var t := float(i) / 13.0
		pts.append(Vector2(lerpf(half_len * 0.86, -half_len * 0.86, t), bottom_y))
	# 后主动轮上弧
	for i in range(1, 10):
		var a := lerpf(-PI * 0.5, PI * 0.55, float(i) / 9.0)
		pts.append(rear_c + Vector2(cos(a), sin(a)) * rear_r)
	# 上支段（带回弹下垂感的直线）
	for i in range(1, 12):
		var t := float(i) / 11.0
		pts.append(Vector2(lerpf(-half_len * 0.88, half_len * 0.88, t), top_y))
	# 前诱导轮弧
	for i in range(1, 10):
		var a := lerpf(PI * 0.45, -PI * 0.5, float(i) / 9.0)
		pts.append(front_c + Vector2(cos(a), sin(a)) * front_r)
	return pts


## 沿路径均布链节，返回 [position(Vector3), angle_z] 列表。
static func layout_track(pts: Array, count: int, z: float) -> Array:
	var seg_lens: Array[float] = []
	var total := 0.0
	for i in pts.size():
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % pts.size()]
		var l := a.distance_to(b)
		seg_lens.append(l)
		total += l
	var out := []
	var target_step := total / count
	var seg := 0
	var acc := 0.0
	for i in count:
		var want := i * target_step
		while seg < pts.size() and acc + seg_lens[seg] < want:
			acc += seg_lens[seg]
			seg += 1
		seg = mini(seg, pts.size() - 1)
		var a: Vector2 = pts[seg]
		var b: Vector2 = pts[(seg + 1) % pts.size()]
		var t := 0.0 if seg_lens[seg] < 0.001 else (want - acc) / seg_lens[seg]
		var pos: Vector2 = a.lerp(b, clampf(t, 0.0, 1.0))
		var ang := atan2((b - a).y, (b - a).x)
		out.append([Vector3(pos.x, pos.y, z), ang])
	return out


## 四棱台机翼/尾翼（双面板）。
static func wing(parent: Node3D, name: String, points: Array, mat: String) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for offset in [-0.65, 0.65]:
		for id in [0, 1, 2, 0, 2, 3]:
			st.set_uv(Vector2(points[id].x, points[id].z) * 0.04)
			st.add_vertex(points[id] + Vector3.UP * offset)
	for i in 4:
		var a: Vector3 = points[i]
		var b: Vector3 = points[(i + 1) % 4]
		for p in [a - Vector3.UP * 0.65, a + Vector3.UP * 0.65, b + Vector3.UP * 0.65, a - Vector3.UP * 0.65, b + Vector3.UP * 0.65, b - Vector3.UP * 0.65]:
			st.set_uv(Vector2(p.x, p.z) * 0.04)
			st.add_vertex(p)
	st.generate_normals()
	var node := MeshInstance3D.new()
	node.name = name
	node.mesh = st.commit()
	var double_sided := material(mat).duplicate() as StandardMaterial3D
	double_sided.cull_mode = BaseMaterial3D.CULL_DISABLED
	node.material_override = double_sided
	parent.add_child(node)
	return node


static func owners(node: Node, root: Node) -> void:
	for child in node.get_children():
		child.owner = root
		owners(child, root)
