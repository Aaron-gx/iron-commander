extends Node3D
## One shape description feeds physics rays, movement clearance and navigation.
var battle: Node3D
var pieces: Array[Dictionary]=[]
var bins: Dictionary={}

func add_box(owner_node: Node3D,local_center: Vector3,size: Vector3,building:=-1) -> StaticBody3D:
	var body:=StaticBody3D.new()
	body.collision_layer=8
	body.collision_mask=0
	body.set_meta("cover_building",building)
	var shape:=CollisionShape3D.new()
	var box:=BoxShape3D.new()
	box.size=size
	shape.shape=box
	body.add_child(shape)
	owner_node.add_child(body)
	body.position=local_center
	var item:={"body":body,"size":size,"owner":owner_node}
	pieces.append(item)
	var center:=Vector2i(floori(body.global_position.x/200),floori(body.global_position.z/200))
	for z in range(-1,2):
		for x in range(-1,2):
			var key:=center+Vector2i(x,z)
			if not bins.has(key): bins[key]=[]
			bins[key].append(item)
	return body

func remove_owner(owner_node: Node3D) -> void:
	for i in range(pieces.size()-1,-1,-1):
		if pieces[i].owner==owner_node:
			pieces[i].body.collision_layer=0
			pieces[i].body.queue_free()
			pieces.remove_at(i)

func trace(start: Vector3,end: Vector3) -> Dictionary:
	var query:=PhysicsRayQueryParameters3D.create(start,end,8)
	query.hit_from_inside=true
	return get_world_3d().direct_space_state.intersect_ray(query)

func blocks(p: Vector3,radius: float) -> bool:
	var key:=Vector2i(floori(p.x/200),floori(p.z/200))
	for item in bins.get(key,[]):
		if not is_instance_valid(item.body) or item.body.collision_layer==0: continue
		if item.body.global_position.distance_squared_to(p)>pow(item.size.length()+radius+24,2): continue
		var local: Vector3=item.body.to_local(p)
		var half: Vector3=item.size*0.5
		if absf(local.x)<half.x+radius and absf(local.z)<half.z+radius and local.y<half.y+18 and local.y> -half.y-18: return true
	return false

func rubble(house: Dictionary) -> void:
	remove_owner(house.node)
	var size: Vector2=house.get("physical_size",house.size)
	add_box(house.node,Vector3(-size.x*0.43,9,0),Vector3(6,18,size.y*0.8))
	add_box(house.node,Vector3(0,3,0),Vector3(size.x*0.55,6,size.y*0.55))

func fort(model: Node3D,kind: String) -> void:
	match kind:
		"sandbags": add_box(model,Vector3(0,6,0),Vector3(40,12,7))
		"bunker":
			add_box(model,Vector3(0,21,0),Vector3(48,5,38))
			for side in [-1,1]:
				add_box(model,Vector3(side*21,9,0),Vector3(6,18,36))
				add_box(model,Vector3(side*15,9,15),Vector3(12,18,6))
			add_box(model,Vector3(0,5,-15),Vector3(36,10,6))
			add_box(model,Vector3(0,17,-15),Vector3(36,5,6))
		"trench":
			for side in [-1,1]: add_box(model,Vector3(0,5,side*18),Vector3(62,10,12))
		"hedgehog": add_box(model,Vector3(0,8,0),Vector3(22,16,22))
