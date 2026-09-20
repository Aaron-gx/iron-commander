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
	var counts: Dictionary={}
	for u in b.squads:
		if u.allied: counts[u.kind]=int(counts.get(u.kind,0))+1
	print("ALLIED DISTRIBUTION ",counts)
	check(b.force_stats(true).infantry==400,"400 infantry retained")
	check(counts.mortar==38 and counts.mortar_gun==6,"38 mortar specialists and six heavy mortar pieces")
	check(counts.sniper==23,"marksmen distributed across platoons and specialist section")
	b.select_all_sectors()
	var ids: Array=b.selected.duplicate()
	var starts: Dictionary={}
	for id in ids: starts[id]=b.squads[id].node.position
	b.issue_order(Vector3(-600,0,430))
	while not b.pending_routes.is_empty(): b._drain_routes()
	print("ALL ARMY REPORT ",b.last_order_report)
	check(b.last_order_report.failed==0 and b.last_order_report.accepted==421,"all 421 allied people and equipment receive paths")
	for i in 10: b._move_units(0.2)
	var stationary: Array=[]
	for id in ids:
		if b.squads[id].node.position.distance_to(starts[id])<1: stationary.append([id,b.squads[id].kind,b.squads[id].state])
	print("STATIONARY ",stationary)
	check(stationary.is_empty(),"every selected unit including logistics starts moving")
	b.issue_order(b.objectives[2].pos)
	while not b.pending_routes.is_empty(): b._drain_routes()
	check(b.last_order_report.failed==0,"HQ order reaches navigation for whole army")
	var inside:=0
	for id in ids:
		var u: Dictionary=b.squads[id]
		if not u.path.is_empty() and b._flat_distance(u.path[-1],b.objectives[2].pos)<165 and u.building<0: inside+=1
	check(inside==ids.size(),"HQ formation endpoints stay inside capture area")
	for step in 420:
		b._move_units(1.0)
		if step%40==0: await get_tree().process_frame
	var arrived:=0
	for id in ids:
		if b._flat_distance(b.squads[id].node.position,b.objectives[2].pos)<165: arrived+=1
	check(arrived==ids.size(),"all units physically finish HQ approach without combat")
	var first: Dictionary=b.squads[0]
	b.selected.assign([0])
	b.issue_order(first.node.position+Vector3(250,0,0))
	var destination: Vector3=first.path[-1]
	b._hit_unit(first,1,0.8)
	check(first.defend_pause>0 and first.path[-1]==destination,"damage starts reaction without discarding destination")
	b._ensure_detail(first)
	first.moved=false
	b._animate_stance(first,1)
	check(first.model.rotation.z< -1,"suppressed infantry automatically goes prone")
	b._move_units(1.3)
	check(first.moved,"advance resumes after short defensive pause")
	first.node.position=Vector3(-1000,b.surface_height(-1000,430),430)
	var hostile: Dictionary=b.squads[219]
	hostile.node.position=Vector3(-940,b.surface_height(-940,430),430)
	first.cooldown=0
	first.target=219
	first.focus=false
	b._rebuild_unit_bins()
	b._hit_unit(first,1,0.1)
	var shots: int=b.fx.serial
	b._move_units(0.2)
	b._combat_step(0.25)
	check(b.fx.serial>shots and first.cooldown>0,"advancing infantry returns actual fire after damage")
	var members: Array=b.organization_members(0,0)
	var other: Dictionary=b.squads[24]
	b.order_members(members,true)
	check(first.resting and not other.resting,"platoon rest affects only its own members")
	check(b.members_status(members).contains("休整24"),"formation exposes resting count")
	b.order_members(members,false)
	check(not first.resting and first.hold,"formation resume restores guard")
	var point:=Vector3(-500,b.surface_height(-500,430),430)
	for kind in ["fighter","attack_plane","bomber"]:
		var impacts: Array=b.support_impacts(kind,point)
		var mean:=Vector3.ZERO
		for impact in impacts: mean+=impact
		mean/=impacts.size()
		check(absf(mean.x-point.x)<0.01 and absf(mean.z-point.z)<0.01,kind+" impact pattern centered on cursor")
	b.arm_support("bomber")
	check(b.execute_support(point),"bomber order accepted")
	b._step_support(4.1)
	var predicted: Array=b.support_impacts("bomber",point)
	var actual: Array=[]
	for projectile in b.fx.projectiles:
		if projectile.kind=="bomber": actual.append(projectile.end)
	check(actual==predicted,"preview and actual bomb endpoints are identical")
	check(b.support_markers.size()>0,"confirmed airstrike keeps visible target marker")
	for u in b.squads: u.alive=false
	first.alive=true
	first.node.position=Vector3(-2000,0,0)
	b.kills=b.enemy_initial
	b._update_objectives(60)
	check(b.outcome.is_empty(),"eliminating enemy alone no longer wins")
	first.node.position=b.objectives[2].pos
	b._update_objectives(29)
	check(b.outcome.is_empty(),"29 seconds not victory")
	first.node.position=Vector3(-2000,0,0)
	b._update_objectives(1)
	check(b.capture_seconds==0,"leaving HQ breaks continuous occupation")
	first.node.position=b.objectives[2].pos
	b._update_objectives(30)
	b._update_hud()
	await get_tree().create_timer(0.8).timeout
	check(b.outcome.begins_with("作战胜利") and b.hud.victory_shown,"30 second HQ capture opens animated result")
	check(b.hud.victory_layer.modulate.a>0.99 and b.ui_modal,"result fully visible and blocks gameplay")
	print("COMMAND V4 ",passed," passed / ",failed," failed")
	b.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(0.1).timeout
	get_tree().quit(0 if failed==0 else 1)
