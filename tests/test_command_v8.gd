extends Node
var b: Node3D
var passed:=0
var failed:=0
func check(ok: bool,label: String) -> void:
	print(("PASS " if ok else "FAIL ")+label)
	if ok: passed+=1
	else: failed+=1
func shot(name: String) -> void:
	for i in 5: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/shots/v8_"+name+".png")
func find_kind(kind: String) -> int:
	for id in b.squads.size():
		if b.squads[id].allied and b.squads[id].kind==kind: return id
	return -1
func _ready() -> void:
	var weapon_tests=load("res://tests/test_command_v7.gd").new()
	weapon_tests.shot_test()
	passed+=weapon_tests.passed
	failed+=weapon_tests.failed
	weapon_tests.free()
	b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.set_process(false)
	b.paused=true
	var camera: Camera3D=b.get_node("BattlefieldCamera")
	camera.set_process(false)
	await get_tree().physics_frame
	check(b.allied_initial==1266 and b.enemy_initial==1266,"three times the balanced force: 1266 per side")
	var counts:=[0,0,0]
	var min_z:=INF
	var max_z:=-INF
	for u in b.squads:
		if u.allied:
			counts[u.get("sector",0)]+=1
			min_z=minf(min_z,u.node.position.z)
			max_z=maxf(max_z,u.node.position.z)
	check(counts==[422,422,422] and max_z-min_z>6000,"three sectors cover over 6 km north/south")
	var ally: Dictionary={}
	var enemy: Dictionary={}
	for u in b.squads:
		var tally: Dictionary=ally if u.allied else enemy
		tally[u.kind]=int(tally.get(u.kind,0))+1
	check(ally==enemy,"identical weapons and specialist composition across armies")
	b.selected.assign([422])
	b.select_organization("platoon")
	var local_selection:=true
	for id in b.selected: local_selection=local_selection and b.squads[id].sector==1
	check(local_selection and b.selected.size()>1,"platoon selection stays within its sector")
	var bridges_open:=true
	for z in b.BRIDGES:
		var x: float=b._river_x(z)
		bridges_open=bridges_open and b.clear_walk_segment(Vector3(x-200,20,z),Vector3(x+200,20,z))
	check(bridges_open,"all seven main-river crossings are navigable")
	check(b.find_children("ForestHighlandCanopy*","MultiMeshInstance3D",false,false).size()>0 and b.find_children("ForestUnderstory*","MultiMeshInstance3D",false,false).size()>0,"highland trees and understory are separately rendered")
	check(b.objectives.size()==12,"12 objectives including farms depots factories and airbases")
	check(b.has_node("Tributary-1") and b.has_node("Tributary1"),"two tributaries added")
	var farmer: Dictionary=b.squads[0]
	var farm: Dictionary=b.objectives[3]
	farmer.node.position=farm.pos+Vector3(50,0,0)
	farmer.hp=60
	farmer.resting=true
	farmer.last_hit=-100
	b._rebuild_unit_bins()
	var food: float=b.economy.stock.food
	b.economy.step(2)
	check(b.economy.stock.food>food and farmer.hp>60,"controlled farm generates food and consumes it to heal resting troops")
	var raider: Dictionary=b.squads[b.allied_initial]
	var old_raider: Vector3=raider.node.position
	farmer.node.position=farm.pos+Vector3(500,0,0)
	raider.node.position=farm.pos
	b._rebuild_unit_bins()
	food=b.economy.stock.food
	b.economy.step(1)
	check(farm.contested and b.economy.stock.food==food,"enemy raid stops controlled farm income immediately")
	b.economy.step(65)
	check(farm.side== -1,"enemy can recapture economic site")
	var enemy_food: float=b.economy.enemy_stock.food
	b.economy.step(2)
	check(b.economy.enemy_stock.food>enemy_food,"enemy receives captured-site income")
	raider.node.position=old_raider
	b._rebuild_unit_bins()
	b._sight_cache.clear()
	farmer.target=-1
	farmer.resting=true
	raider.node.position=farmer.node.position+Vector3(60,0,0)
	b._rebuild_unit_bins()
	b._combat_step(0.1,0,1)
	check(farmer.target==b.allied_initial and not farmer.resting,"resting sentry immediately acquires an approaching enemy")
	raider.node.position=old_raider
	b._rebuild_unit_bins()
	b.economy.stock={"food":500.0,"ammo":500.0,"parts":500.0,"fuel":500.0}
	check(b.economy.requisition("apc") and b.squads.back().kind=="apc","controlled base requisitions usable APC from stock")
	var person: Dictionary=b.squads[find_kind("rifle")]
	person.node.position=Vector3(-5300,120,-2700)
	person.heading=Vector3.RIGHT
	b._ground_unit(person,1)
	b._ensure_detail(person)
	check(person.model.has_node("HumanRig") and person.model.find_child("Skeleton3D",true,false)!=null,"authored skinned human replaces procedural figure")
	person.model.visible=true
	camera.position=person.node.position+Vector3(32,17,32)
	camera.look_at(person.node.position+Vector3.UP*10)
	await shot("human_front")
	person.moved=true
	person.model.animate_unit(person,0.1)
	await get_tree().create_timer(0.5).timeout
	check(person.model.animation.current_animation=="Walk","imported walking animation is active")
	camera.position=person.node.position+Vector3(0,15,40)
	camera.look_at(person.node.position+Vector3.UP*10)
	await shot("human_side")
	var id:=find_kind("assault")
	var shooter: Dictionary=b.squads[id]
	shooter.node.position=Vector3(-5600,120,-2700)
	shooter.heading=Vector3.RIGHT
	b._ground_unit(shooter,1)
	var interior_kinds:=0
	for kind in b.SPECS:
		if kind in b.Models.INFANTRY: continue
		var cabin: Node3D=preload("res://scripts/demo/cockpit_builder.gd").create(kind)
		if cabin.has_node("EquipmentDisplay"): interior_kinds+=1
		cabin.free()
	check(interior_kinds==b.SPECS.size()-b.Models.INFANTRY.size(),"every vehicle and gun role has an equipment status display")
	var enemy_id: int=b.enemy_initial
	var target: Dictionary=b.squads[enemy_id]
	target.node.position=shooter.node.position+Vector3(90,0,0)
	target.hp=100
	target.alive=true
	b._rebuild_unit_bins()
	b.possession.enter(id)
	b.possession.set_process(false)
	b.possession.yaw=-PI/2
	b.possession.pitch=0
	b.possession._update_camera(shooter)
	var standing_eye: float=b.possession.camera.position.y
	shooter.stance="crouch"
	b.possession._update_camera(shooter)
	check(b.possession.camera.position.y<standing_eye-6,"crouching lowers the firing view behind low cover")
	shooter.stance="stand"
	b.possession._update_camera(shooter)
	b.paused=false
	b.Weapons.initialize(shooter)
	check(b.possession.aim_hit().target==enemy_id,"crosshair ray selects the actual target")
	check(b.possession.fire(),"first-person shot accepted")
	check(b.fx.projectiles.is_empty(),"first-person firing has no enlarged projectile mesh in sight")
	b.fx.step(0.3)
	b.possession._update_target_readout(0)
	check(target.hp<100 and b.possession.confirmed_damage>0 and b.possession.target_readout.text.contains("命中"),"confirmed damage and remaining target health displayed after impact")
	b.paused=true
	b.possession._process(0)
	await shot("hit_feedback")
	shooter.node.position+=Vector3(900,0,0)
	b.possession.leave()
	check(b._flat_distance(camera.position,shooter.node.position)<400,"leaving possession follows the unit's new location")
	for kind in ["apc","supply","tank","command","attack_plane"]:
		id=find_kind(kind)
		var u: Dictionary=b.squads[id]
		u.node.position=Vector3(-6000,122,-2700)
		u.heading=Vector3.RIGHT
		b._ground_unit(u,1)
		b.possession.enter(id)
		b.possession.set_process(false)
		check(b.possession.interior!=null and b.possession.interior.name=="Interior_"+kind,"3D interior present: "+kind)
		b.paused=false
		if kind=="supply":
			for i in 360: b.possession.move_unit(Vector2(0,1),1.0/60)
			check(b.possession.measured_kph>60,"truck accelerates past 60 km/h")
			check(u.get("fuel",100.0)<100,"vehicle travel consumes fuel")
			for i in 180: b.possession.move_unit(Vector2.ZERO,1.0/60)
			check(b.possession.measured_kph<1,"truck brakes to a stop")
		if kind=="attack_plane":
			u.node.position.y=450
			u.airspeed=240
			u.throttle=0.65
			b.possession.flight_altitude=450
			b.possession.pitch=-0.8
			for i in 180: b.possession.move_unit(Vector2.ZERO,1.0/60)
			check(u.alive and u.node.position.y>400,"looking down does not dive the aircraft")
			b.possession._update_camera(u)
			check(not b.possession.interior.visible,"downward ground sensor removes cockpit obstruction")
			b.possession._process(0)
			b.paused=true
			await shot("aircraft_ground_sensor")
			b.possession.pitch=0
			b.paused=false
		b.possession._update_camera(u)
		b.possession._process(0)
		b.paused=true
		await shot(kind)
		b.possession.leave()
		if kind=="supply": check(not b.possession.readout.text.contains("步枪"),"unarmed logistics vehicle shows service stock instead of rifle ammo")
	var cover:=Node3D.new()
	b.add_child(cover)
	cover.position=Vector3(-5300,120,-2700)
	b.physical_cover.fort(cover,"sandbags")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var from:=cover.position+Vector3(0,6,-30)
	var to:=cover.position+Vector3(0,6,30)
	check(not b.physical_cover.trace(from,to).is_empty(),"Godot physics ray hits constructed sandbags")
	check(b.physical_cover.trace(from+Vector3.UP*20,to+Vector3.UP*20).is_empty(),"shots above low cover pass")
	check(not b.direct_clear(cover.position+Vector3(0,0,-30),cover.position+Vector3(0,0,30),4),"cover blocks direct movement")
	target.node.position=to-Vector3.UP*6
	target.hp=100
	b.resolve_projectile({"kind":"rifle","start":from,"end":to,"damage":34.0,"target":enemy_id,"building":-1,"allied":true})
	check(target.hp==100,"cover absorbs actual projectile damage")
	var house: Dictionary=b.structures[0]
	b.damage_structure(0,1000)
	await get_tree().physics_frame
	var physical: Vector2=house.get("physical_size",house.size)
	var wall: Vector3=house.node.to_global(Vector3(-physical.x*0.43,9,0))
	check(not b.physical_cover.trace(wall-house.node.global_basis.x*12,wall+house.node.global_basis.x*12).is_empty(),"destroyed house retains physical residual wall")
	var engineer: Dictionary=b.squads[find_kind("engineer")]
	engineer.node.position=Vector3(-4600,120,-2700)
	engineer.hold=true
	engineer.moved=false
	engineer.target=enemy_id
	target.node.position=engineer.node.position+Vector3(40,0,0)
	target.alive=true
	b._rebuild_unit_bins()
	b._sight_cache.clear()
	var works: int=b.field_works.size()
	b._combat_step(0.1,find_kind("engineer"),1)
	check(b.field_works.size()==works+1,"holding engineer automatically constructs paid defensive cover near a threat")
	await get_tree().physics_frame
	if b.field_works.size()>works:
		var fort: Dictionary=b.field_works.back()
		check(not b.physical_cover.trace(fort.pos+Vector3(-30,6,0),fort.pos+Vector3(30,6,0)).is_empty(),"automatically built cover participates in physics")
	print("V8 RESULT passed=",passed," failed=",failed)
	b.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if failed==0 else 1)
