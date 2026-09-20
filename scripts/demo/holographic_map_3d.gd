extends SubViewportContainer
## A lightweight independent terrain projection, not a second copy of the battle.
var battle: Node3D
var viewport: SubViewport
var pivot: Node3D
var camera: Camera3D
var contacts: MultiMeshInstance3D
var timer:=0.0
var dragging:=false
var objective_nodes: Array[MeshInstance3D]=[]
var recon_ring: MeshInstance3D

func _ready() -> void:
	stretch=true
	mouse_filter=Control.MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events=false
	viewport=SubViewport.new()
	viewport.size=Vector2i(560,440)
	viewport.own_world_3d=true
	viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
	add_child(viewport)
	var world:=WorldEnvironment.new()
	world.environment=Environment.new()
	world.environment.background_mode=Environment.BG_COLOR
	world.environment.background_color=Color("071b22")
	viewport.add_child(world)
	pivot=Node3D.new()
	viewport.add_child(pivot)
	camera=Camera3D.new()
	camera.position=Vector3(0,580,570)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.size=battle.WORLD_X*0.115
	camera.far=2500
	pivot.add_child(camera)
	camera.look_at(Vector3.ZERO)
	camera.current=true
	var lines:=ImmediateMesh.new()
	lines.surface_begin(Mesh.PRIMITIVE_LINES,_material(Color("247a87")))
	var half_x:=int(battle.WORLD_X/200)
	var half_z:=int(battle.WORLD_Z/200)
	for z in range(-half_z,half_z+1,4):
		for x in range(-half_x,half_x+1,4):
			var p:=_point(Vector3(x*100,0,z*100))
			if x<half_x:
				lines.surface_add_vertex(p)
				lines.surface_add_vertex(_point(Vector3((x+4)*100,0,z*100)))
			if z<half_z:
				lines.surface_add_vertex(p)
				lines.surface_add_vertex(_point(Vector3(x*100,0,(z+4)*100)))
	lines.surface_end()
	var ground:=MeshInstance3D.new()
	ground.mesh=lines
	viewport.add_child(ground)
	var roads:=ImmediateMesh.new()
	roads.surface_begin(Mesh.PRIMITIVE_LINES,_material(Color("73cbca")))
	for z in battle.BRIDGES:
		for x in range(-32,32):
			roads.surface_add_vertex(_point(Vector3(x*100,0,z))+Vector3.UP)
			roads.surface_add_vertex(_point(Vector3((x+1)*100,0,z))+Vector3.UP)
	roads.surface_end()
	var road_mesh:=MeshInstance3D.new()
	road_mesh.mesh=roads
	viewport.add_child(road_mesh)
	var outlines:=ImmediateMesh.new()
	outlines.surface_begin(Mesh.PRIMITIVE_LINES,_material(Color("488f99")))
	for b in battle.structures:
		var center:=_point(b.pos)
		var half:=Vector3(b.size.x*0.05,b.height*0.1,b.size.y*0.05)
		var corners: Array[Vector3]=[]
		for y in [0.0,half.y*2]:
			for offset in [Vector3(-half.x,y,-half.z),Vector3(half.x,y,-half.z),Vector3(half.x,y,half.z),Vector3(-half.x,y,half.z)]: corners.append(center+offset)
		for i in 4:
			for edge in [[i,(i+1)%4],[i+4,(i+1)%4+4],[i,i+4]]:
				outlines.surface_add_vertex(corners[edge[0]])
				outlines.surface_add_vertex(corners[edge[1]])
	outlines.surface_end()
	var buildings:=MeshInstance3D.new()
	buildings.mesh=outlines
	viewport.add_child(buildings)
	recon_ring=MeshInstance3D.new()
	var recon_mesh:=TorusMesh.new()
	recon_mesh.inner_radius=109.5
	recon_mesh.outer_radius=110.5
	recon_mesh.rings=64
	recon_mesh.ring_segments=4
	recon_ring.mesh=recon_mesh
	recon_ring.material_override=_material(Color("a8cf6a"))
	viewport.add_child(recon_ring)
	contacts=MultiMeshInstance3D.new()
	contacts.multimesh=MultiMesh.new()
	contacts.multimesh.transform_format=MultiMesh.TRANSFORM_3D
	contacts.multimesh.use_colors=true
	var marker:=PrismMesh.new()
	marker.size=Vector3(3.8,9,3.8)
	marker.material=_material(Color.WHITE,true)
	contacts.multimesh.mesh=marker
	contacts.multimesh.instance_count=battle.squads.size()
	viewport.add_child(contacts)
	call_deferred("_build_objective_markers")
	refresh_contacts()

func _build_objective_markers() -> void:
	for i in battle.objectives.size():
		var o: Dictionary=battle.objectives[i]
		var ring:=MeshInstance3D.new()
		var mesh:=TorusMesh.new()
		mesh.inner_radius=14
		mesh.outer_radius=17
		mesh.rings=24
		mesh.ring_segments=4
		ring.mesh=mesh
		ring.position=_point(o.pos)+Vector3.UP*5
		ring.material_override=_material(Color("ffc775"))
		viewport.add_child(ring)
		objective_nodes.append(ring)
		var label:=Label3D.new()
		label.text=o.name
		label.font_size=28
		label.pixel_size=0.33
		label.position=ring.position+Vector3.UP*30
		label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test=true
		viewport.add_child(label)

func _material(color: Color,vertex:=false) -> StandardMaterial3D:
	var mat:=StandardMaterial3D.new()
	mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color=color
	mat.vertex_color_use_as_albedo=vertex
	return mat

func _point(p: Vector3) -> Vector3:
	return Vector3(p.x*0.1,battle.surface_height(p.x,p.z)*0.18,p.z*0.1)

func refresh_contacts() -> void:
	if contacts.multimesh.instance_count!=battle.squads.size(): contacts.multimesh.instance_count=battle.squads.size()
	recon_ring.visible=battle.recon_until>battle.elapsed and battle.hud!=null and battle.hud.range_visible
	recon_ring.position=_point(battle.recon_center)+Vector3.UP*18
	for id in battle.squads.size():
		var u: Dictionary=battle.squads[id]
		var p:=_point(u.node.position)+Vector3.UP*8 if u.alive and battle.is_visible_to_player(u) else Vector3(0,-5000,0)
		contacts.multimesh.set_instance_transform(id,Transform3D(Basis.IDENTITY,p))
		contacts.multimesh.set_instance_color(id,Color("64f5dc") if u.allied else Color("ff8454"))
	for i in objective_nodes.size():
		objective_nodes[i].material_override.albedo_color=Color("64f5dc") if battle.objectives[i].owner else Color("ffc775")

func _process(dt: float) -> void:
	viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS if is_visible_in_tree() else SubViewport.UPDATE_DISABLED
	if not is_visible_in_tree(): return
	timer+=dt
	if timer>0.3:
		timer=0
		refresh_contacts()
	if not dragging: pivot.rotation.y+=dt*0.035

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_LEFT: dragging=event.pressed
		if event.pressed and event.button_index==MOUSE_BUTTON_WHEEL_UP: camera.size=maxf(350,camera.size-40)
		if event.pressed and event.button_index==MOUSE_BUTTON_WHEEL_DOWN: camera.size=minf(1100,camera.size+40)
	if event is InputEventMouseMotion and dragging: pivot.rotation.y-=event.relative.x*0.008
	accept_event()
