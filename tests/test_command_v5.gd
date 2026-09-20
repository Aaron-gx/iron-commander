extends Node
var b: Node3D
var passed:=0
var failed:=0
func check(ok: bool,label: String) -> void:
	print(("PASS " if ok else "FAIL ")+label)
	if ok: passed+=1
	else: failed+=1

func _ready() -> void:
	b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.paused=true
	b.set_process(false)
	await get_tree().process_frame
	check(b.force_stats(true).alive==421,"421 friendly units retained")
	for company in 5:
		b.select_company(company)
		var vehicles:=0
		for id in b.selected:
			if not b.squads[id].kind in b.Models.INFANTRY: vehicles+=1
		check(vehicles>0,"company %d includes attached vehicles"%(company+1))
	check(b.find_children("AlliedBunker*","",true,false).is_empty(),"seven non-navigable decorative cubes removed")
	check(b.visible_contacts.size()<30,"initial enemy strength is not omniscient")
	var enemy: Dictionary=b.squads[219]
	check(not b.is_visible_to_player(enemy) and not enemy.node.visible,"undiscovered enemy hidden in world")
	b.arm_support("uav")
	check(b.execute_support(enemy.node.position),"UAV launch accepted")
	b._update_intelligence()
	check(b.support_points==85,"UAV costs 15 visible credits")
	check(b.is_visible_to_player(enemy),"UAV reveals enemy within its circle")
	check(b.visible_contacts.size()>0,"intel contains live contacts")
	b._update_hud()
	check(b.hud.credits.text.contains("85"),"support credits displayed permanently")
	check(b.hud.support_menu.get_item_text(2).contains("点"),"support selector displays costs")
	b.hud.toggle_tablet()
	await get_tree().process_frame
	check(b.hud.tablet_text.text.contains("敌军总兵力 未知"),"tablet conceals enemy total")
	check(b.hud.tablet_map is SubViewportContainer,"tablet has independent 3D projection")
	check(b.hud.tablet_map.objective_nodes.size()==3,"hologram objectives initialized after battle startup")
	b.hud.close_tablet()
	await get_tree().create_timer(0.2).timeout
	b.elapsed=46
	b._update_intelligence()
	b._update_soldier_lod()
	check(not b.is_visible_to_player(enemy),"UAV expiry removes unsupported contacts")
	check(b.soldier_lod.multimesh.get_instance_transform(219).origin.y< -4000,"far LOD does not leak unseen enemies")
	b.elapsed=8
	b._enemy_orders()
	for i in 8: b._enemy_orders()
	while not b.pending_routes.is_empty(): b._drain_routes()
	var attackers:=0
	for u in b.squads:
		if not u.allied and not u.path.is_empty() and u.path[-1].x<0: attackers+=1
	check(attackers>=20,"idle player triggers proactive reconnaissance attack")
	b.elapsed=38
	b._enemy_orders()
	check(b.ai_wave==2 and b.ai_intent=="FLANK","second wave plans a flank")
	var c=b.possession
	var tested: Dictionary={}
	for id in b.squads.size():
		var u: Dictionary=b.squads[id]
		if not u.allied or tested.has(u.kind): continue
		tested[u.kind]=true
		check(c.enter(id),"direct control enters "+u.kind)
		check(c.camera.current and u.possessed,"direct control owns camera and unit "+u.kind)
		c.leave()
	check(tested.size()==b.SPECS.size(),"every ground unit type supports possession")
	check(not c.enter(219),"enemy cannot be possessed")
	var rifle: Dictionary=b.squads[0]
	var p:=Vector3(-650,0,-430)
	p.y=b.surface_height(p.x,p.z)
	rifle.node.position=p
	rifle.heading=Vector3.RIGHT
	check(c.enter(0),"rifle re-entry succeeds")
	b.paused=false
	c.move_unit(Vector2(0,1),0.1)
	check(rifle.node.position.distance_to(p)>1,"direct control moves through open road")
	var before: Vector3=rifle.node.position
	b.selected.assign([0])
	b.issue_order(Vector3(-1800,0,0))
	b._move_units(0.1)
	check(rifle.node.position==before,"RTS movement cannot drag possessed unit")
	rifle.cooldown=0
	var count: int=b.fx.projectiles.size()
	check(c.fire() and b.fx.projectiles.size()==count+1,"first person fires real projectile")
	check(not c.fire(),"first person obeys shared reload")
	enemy.node.position=Vector3(-500,b.surface_height(-500,-430),-430)
	b._rebuild_unit_bins()
	c.camera.look_at(enemy.node.position+Vector3.UP*9)
	check(c.aim_hit().target==219,"first person ray selects enemy body")
	rifle.cooldown=0
	var hp: float=enemy.hp
	c.fire()
	b.fx.step(2)
	check(enemy.hp<hp,"aimed bullet applies damage on impact")
	var house: Dictionary=b.structures[0]
	rifle.node.position=house.pos-Vector3(house.size.x*0.5+60,0,0)
	rifle.node.position.y=b.surface_height(rifle.node.position.x,rifle.node.position.z)
	c._update_camera(rifle)
	c.camera.look_at(house.pos+Vector3.UP*20)
	check(c.aim_hit().building==0,"first person fire trace stops at intact building")
	c.yaw=-PI/2
	for i in 30: c.move_unit(Vector2(0,1),0.1)
	check(rifle.node.position.x<house.pos.x-house.size.x*0.5,"first person walking cannot pass through building")
	b.paused=true
	rifle.cooldown=0
	check(not c.fire(),"pause prevents direct-control firing")
	b._hit_unit(rifle,10000,0)
	c._process(0.016)
	check(not c.active and b.get_node("BattlefieldCamera").current and b.hud.visible,"death restores RTS camera and HUD")
	check(Input.mouse_mode==Input.MOUSE_MODE_VISIBLE,"death releases pointer")
	var medic_id:=-1
	for id in b.squads.size():
		if b.squads[id].allied and b.squads[id].kind=="medic": medic_id=id; break
	var medic: Dictionary=b.squads[medic_id]
	var wounded: Dictionary=b.squads[1]
	medic.node.position=p
	wounded.node.position=p+Vector3(45,0,0)
	wounded.node.position.y=b.surface_height(wounded.node.position.x,wounded.node.position.z)
	wounded.hp=40
	wounded.resting=true
	wounded.last_hit=-100
	b._rebuild_unit_bins()
	c.enter(medic_id)
	b.paused=false
	medic.cooldown=0
	c.camera.look_at(wounded.node.position+Vector3.UP*8)
	check(c.fire() and wounded.hp==50,"possessed medic treats an aimed resting survivor")
	medic.cooldown=0
	wounded.resting=false
	check(not c.fire() and wounded.hp==50,"medic cannot heal active combatant")
	wounded.alive=false
	wounded.hp=0
	check(not c.fire() and wounded.hp==0,"possessed medic cannot revive dead soldiers")
	c.leave()
	print("V5 RULES passed=",passed," failed=",failed)
	b.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if failed==0 else 1)
