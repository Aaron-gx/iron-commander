extends Node3D
const Models=preload("res://scripts/demo/unit_model_catalog.gd")

func slab(label: String,p: Vector3,size: Vector3,color: Color,metal:=false) -> MeshInstance3D:
	var mesh:=MeshInstance3D.new()
	mesh.name=label
	mesh.position=p
	mesh.mesh=rounded_body(size,minf(2.8,minf(size.x,size.y)*0.16))
	add_child(mesh)
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=color
	mat.metallic=0.6 if metal else 0.0
	mat.roughness=0.42 if metal else 0.83
	mesh.material_override=mat
	return mesh

func rounded_body(size: Vector3,radius: float) -> ArrayMesh:
	var ring: Array[Vector2]=[]
	for corner in 4:
		var center:=Vector2((size.x/2-radius)*(1 if corner in [0,3] else -1),(size.y/2-radius)*(1 if corner<2 else -1))
		for step in 9:
			var angle: float=(corner*90+float(step)*90/8)*PI/180
			ring.append(center+Vector2(cos(angle),sin(angle))*radius)
	var tool:=SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in ring.size():
		var a:=ring[i]
		var b:=ring[(i+1)%ring.size()]
		for side in [-1,1]:
			tool.set_normal(Vector3(0,0,side))
			for point in [Vector2.ZERO,a,b] if side>0 else [Vector2.ZERO,b,a]: tool.add_vertex(Vector3(point.x,point.y,side*size.z/2))
		var normal:=Vector3(a.x+b.x,a.y+b.y,0).normalized()
		tool.set_normal(normal)
		for point in [Vector3(a.x,a.y,-size.z/2),Vector3(b.x,b.y,-size.z/2),Vector3(b.x,b.y,size.z/2),Vector3(a.x,a.y,-size.z/2),Vector3(b.x,b.y,size.z/2),Vector3(a.x,a.y,size.z/2)]: tool.add_vertex(point)
	return tool.commit()

func _ready() -> void:
	get_viewport().transparent_bg=true
	var environment:=WorldEnvironment.new()
	environment.environment=Environment.new()
	environment.environment.background_mode=Environment.BG_CLEAR_COLOR
	environment.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color=Color.WHITE
	environment.environment.ambient_light_energy=0.75
	add_child(environment)
	var light:=DirectionalLight3D.new()
	light.rotation_degrees=Vector3(-25,-30,0)
	light.light_energy=1.2
	add_child(light)
	slab("RubberShockShell",Vector3.ZERO,Vector3(115,73,2.8),Color("303632"))
	slab("BrushedMetalBezel",Vector3(0,0,1.1),Vector3(112,70,1.2),Color("747d78"),true)
	slab("ScreenGasket",Vector3(0,0,1.9),Vector3(104,63,0.6),Color("0b1419"))
	slab("GlassDisplay",Vector3(0,0,2.3),Vector3(100,59,0.2),Color("172c32"))
	for x in [-53,53]:
		for y in [-32,32]:
			slab("CornerBumper",Vector3(x,y,1.6),Vector3(8,9,2),Color("252d2a"))
			var screw:=Models.cylinder(self,"HexBolt",Vector3(x,y,2.8),0.65,0.2,"metal")
			screw.rotation.x=PI/2
			slab("ScrewSlot",Vector3(x,y,2.95),Vector3(0.8,0.13,0.06),Color("141817"))
	for y in range(-4,5): slab("GripRib",Vector3(-55,y*3,2),Vector3(1.2,1.2,0.8),Color("111b19"))
	for y in [-8,0,8]: slab("HardwareKey",Vector3(54,y,2.6),Vector3(2.8,4.8,0.7),Color("313c38"))
	var lens:=Models.cylinder(self,"CameraLens",Vector3(0,33,2.6),0.85,0.4,"glass")
	lens.rotation.x=PI/2
	for x in [-5,5]: slab("Speaker",Vector3(x,33,2.7),Vector3(5,0.6,0.2),Color("101716"))
	slab("StatusLED",Vector3(15,33,2.7),Vector3(1.2,0.7,0.2),Color("87cba2"))
	var camera:=Camera3D.new()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect=Camera3D.KEEP_WIDTH
	camera.size=120
	camera.position=Vector3(0,0,150)
	add_child(camera)
	camera.look_at(Vector3.ZERO,Vector3.UP)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://assets/ui")
	get_viewport().get_texture().get_image().save_png("res://assets/ui/rugged_tablet_render.png")
	print("TABLET ASSET RENDERED")
	get_tree().quit()
