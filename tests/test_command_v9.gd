extends Node
var b: Node3D
var passed:=0
var failed:=0
func check(ok: bool,label: String) -> void:
	print(("PASS " if ok else "FAIL ")+label)
	if ok: passed+=1
	else: failed+=1
func only_sector(sector: int) -> bool:
	if b.selected.is_empty(): return false
	for id in b.selected:
		if b.squads[id].get("sector",0)!=sector: return false
	return true
func find_button(root: Node, caption: String) -> Button:
	for node in root.find_children("*","Button",true,false):
		if node.text==caption: return node
	return null
func min_spacing(points: Array) -> float:
	var result:=INF
	for i in points.size():
		for j in i: result=minf(result,b._flat_distance(points[i],points[j]))
	return result
func _ready() -> void:
	b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.set_process(false)
	b.paused=true
	var camera: Camera3D=b.get_node("BattlefieldCamera")
	camera.set_process(false)
	await get_tree().physics_frame
	for sector in 3:
		find_button(b.hud,b.SECTOR_NAMES[sector]+"部队").pressed.emit()
		b.hud._company_buttons[0].pressed.emit()
		check(only_sector(sector) and b.selected.size()<100,"bottom company button only selects sector %d"%sector)
		check(b.hud._company_buttons[0].text==b.SECTOR_NAMES[sector]+"1连","button caption identifies sector %d"%sector)
		b.hud.roster_page=1
		b.hud.expanded_companies[0]=true
		b.hud._rebuild_roster()
		find_button(b.hud.roster,"1连 · 1排").pressed.emit()
		check(only_sector(sector) and b.selected.size()==24,"roster platoon isolated in sector %d"%sector)
		b.hud._select_roster_squad(0,0,0)
		check(only_sector(sector) and b.selected.size()==8,"roster squad isolated in sector %d"%sector)
		var members: Array=b.organization_members(0,0,0)
		b.order_members(members,true)
		var resting:=0
		for u in b.squads:
			if u.allied and u.resting: resting+=1
		check(resting==8,"squad rest controls affect only eight soldiers")
		b.order_members(members,false)
	b.select_sector(0)
	b.select_company(0)
	b.issue_order(Vector3(-4600,0,500),false,-1,-1,true)
	var outside_orders:=0
	var points: Array=[]
	for u in b.squads:
		if u.has("formation_goal"):
			if u.get("sector",0)!=0: outside_orders+=1
			points.append(u.formation_goal)
	check(outside_orders==0 and points.size()==b.selected.size(),"company move sends no orders to other sectors")
	check(min_spacing(points)>=35.9,"company infantry and equipment receive distinct spaced slots")
	for style in [1,2]:
		b.formation=style
		var slots: Dictionary=b.tactics.layout(b.selected,Vector3(-4600,0,-2700),Basis.IDENTITY,false)
		check(not slots.values().has(Vector3.INF) and min_spacing(slots.values())>=35.9,"formation style %d retains independent spaced slots"%style)
	b.formation=0
	var firing_target: Dictionary=b.squads[b.allied_initial]
	var enemy_start: Vector3=firing_target.node.position
	firing_target.node.position=Vector3(-4700,b.surface_height(-4700,500),500)
	b.issue_order(firing_target.node.position,false,b.allied_initial,-1,true)
	points.clear()
	var in_range:=true
	for id in b.selected:
		var u: Dictionary=b.squads[id]
		if u.get("formation_order",-1)!=b.tactics.serial: continue
		points.append(u.formation_goal)
		in_range=in_range and b._flat_distance(u.formation_goal,firing_target.node.position)<=b.weapon_range(u)*0.92+0.1
	check(points.size()>50 and min_spacing(points)>=35.9 and in_range,"direct attack assigns separated firing positions inside each weapon's range")
	firing_target.node.position=enemy_start
	b.stop_selected()
	b.select_all_sectors()
	check(b.selected.size()==1266,"explicit full-army button remains global")
	b.select_sector(0)
	var sector_total: int=b.selected.size()
	b.select_company(-1)
	check(b.selected.size()==sector_total and only_sector(0),"sector army button stays inside the active sector")
	b.select_sector(1)
	b.select_company(0)
	b.active_sector=2
	b.select_company(0,true)
	var sectors: Dictionary={}
	for id in b.selected: sectors[b.squads[id].sector]=true
	check(sectors.size()==2,"explicit additive cross-sector selection is preserved")
	var hq: Dictionary=b.objectives[2]
	check(hq.pos.x==6000 and b.get_node("HeadquartersMast").position.x==6000,"HQ objective and physical building moved to eastern rear")
	var garrison:=0
	for u in b.squads:
		if u.get("hq_guard",false) and b._flat_distance(u.node.position,hq.pos)<500: garrison+=1
	check(garrison==25 and b.allied_initial==b.enemy_initial,"existing reserve platoon and command vehicle guard HQ without increasing enemy strength")
	# 征调的单位落在北部机场，却没有 sector 键时会被读成"中部"，北部选择圈不到它。
	# 放在战力平衡检查之后，因为征调本身就会加 allied_initial。
	var base_site: Dictionary={}
	for site in b.objectives:
		if site.get("resource","")=="base" and site.side==1: base_site=site
	if base_site.is_empty():
		check(false,"a friendly military base exists for the requisition case")
	else:
		b.economy.stock={"food":80.0,"ammo":200.0,"parts":200.0,"fuel":200.0}
		var fresh_id: int=b.squads.size()
		b.economy.requisition("tank")
		var fresh_unit: Dictionary=b.squads[fresh_id]
		var fresh_sector: int=b.sector_of_z(fresh_unit.node.position.z)
		check(fresh_unit.get("sector",-1)==fresh_sector,"requisitioned vehicle is tagged with its own theatre")
		b.select_sector(fresh_sector)
		check(b.selected.has(fresh_id),"requisitioned vehicle is selectable in its own theatre")
		b.select_sector(0)
		check(not b.selected.has(fresh_id),"requisitioned vehicle stays out of other theatres")
	b.select_sector(0)
	b._drag_start=Vector2.ZERO
	b._select_screen(Vector2(4000,4000),false)
	check(only_sector(0),"box select stays inside the active sector")
	b.selected.clear()
	b._refresh_selection()
	check(not b.navigation.is_point_solid(b.cell_at(hq.pos)),"HQ capture circle is navigable")
	b.select_sector(0)
	b.issue_order(hq.pos,false,-1,-1,true)
	var inside:=0
	var infantry_inside:=0
	points.clear()
	for id in b.selected:
		var u: Dictionary=b.squads[id]
		if not u.has("formation_goal"): continue
		points.append(u.formation_goal)
		if b._flat_distance(u.formation_goal,hq.pos)<165:
			inside+=1
			if u.kind in b.Models.INFANTRY: infantry_inside+=1
	check(inside==8 and infantry_inside==8,"one infantry assault element captures; remaining force secures perimeter")
	check(points.size()==422 and min_spacing(points)>=35.9,"all 422 sector units have unique terrain-valid capture or security slots")
	var probe: Dictionary=b.squads[0]
	check(b.route(probe,hq.pos),"headquarters can be reached by a real route from the western deployment")
	b.stop_selected()
	b.pending_routes.clear()
	b.selected.assign(b.organization_members(0,0,0))
	var members: Array=b.selected.duplicate()
	var org: Dictionary=b.organizations[b.squads[members[0]].org]
	b.issue_order(Vector3(-4900,0,-2700),false,-1,-1,true)
	var follower: Dictionary=b.squads[members[1]]
	var original_goal: Vector3=follower.formation_goal
	b.elapsed=20
	b._update_leaders()
	check(follower.formation_goal==original_goal,"leader coordination preserves each member's assigned formation slot")
	follower.node.position=follower.formation_goal+Vector3(-400,0,0)
	var front: Dictionary=b.squads[members[2]]
	front.node.position=front.formation_goal+Vector3(-100,0,0)
	b._update_leaders()
	check(front.formation_pace<1,"commander slows forward runners to keep the ordered section together")
	b.issue_order(Vector3(-4600,0,-2700),true,-1,-1,true)
	var queued_goal: Vector3=follower.queue[0].pos
	follower.path=PackedVector3Array()
	follower.waypoint=0
	follower.erase("pending_route")
	b._move_units(0)
	check(follower.formation_goal==queued_goal,"queued waypoint replaces commander slot when activated")
	var old_leader: int=org.leader
	b._hit_unit(b.squads[old_leader],10000,0)
	b._update_leaders()
	check(org.leader!=old_leader and b.squads[org.leader].alive,"squad elects a surviving commander after leader death")
	b.stop_selected()
	b._update_leaders()
	var stopped:=true
	for id in b.selected:
		var u: Dictionary=b.squads[id]
		stopped=stopped and u.hold and not u.has("formation_goal") and not u.has("pending_route")
	check(stopped,"commander does not override a player's halt")
	# Exercise actual movement through a narrow bridge, not just goal generation.
	b.selected.assign(members.slice(1,5))
	var bridge_z: float=b.BRIDGES[0]
	var river_x: float=b._river_x(bridge_z)
	var starts: Array=[]
	for i in b.selected.size():
		var u: Dictionary=b.squads[b.selected[i]]
		u.node.position=Vector3(river_x-215-i*27,20,bridge_z)
		u.hold=false
		u.march=true
		u.target=-1
		u.suppression=0
		u.path=PackedVector3Array([Vector3(river_x+400-i*30,20,bridge_z)])
		u.waypoint=0
		starts.append(u.node.position)
	var closest:=INF
	for frame in 540:
		b._move_units(1.0/30)
		points.clear()
		for id in b.selected: points.append(b.squads[id].node.position)
		closest=minf(closest,min_spacing(points))
	var crossed:=true
	for id in b.selected: crossed=crossed and b.squads[id].node.position.x>river_x+195
	check(closest>=17.9,"moving bridge column never overlaps soldiers")
	check(crossed,"traffic separation still permits the column to cross a bridge")
	# Report aggregation, visibility limits, bounded history and rendered panel.
	b.flush_reports(true)
	check("\n".join(b.battle_reports).contains("队长阵亡") and "\n".join(b.battle_reports).contains("交战汇总"),"commander succession and aggregated casualties appear in reports")
	var unseen: Dictionary=b.squads[b.allied_initial+100]
	b.visible_contacts.erase(unseen.node.get_instance_id())
	b._confirmed_kills=0
	b._hit_unit(unseen,10000,0)
	check(b._confirmed_kills==0,"unseen enemy casualty is not reported as confirmed")
	var farm: Dictionary=b.objectives[3]
	farm.side=0
	farm.control=29.0
	b.squads[members[1]].node.position=farm.pos
	b._rebuild_unit_bins()
	b.economy.step(2)
	check("\n".join(b.battle_reports).contains("据点夺取：西北农庄"),"actual economic capture emits a named report event")
	for i in 125: b.log_event("记录%d"%i)
	check(b.battle_reports.size()==120 and b.battle_reports[0].contains("记录5"),"battle report history is bounded to latest 120 events")
	b.battle_reports.clear()
	b.log_event("中部1连：推进命令已接收 · 按班展开，保持间距")
	b.log_event("班长接替：2号士兵接任，继续保持原定阵位")
	b.log_event("北部侦察：敌方司令部位于东侧纵深，需穿过防御区")
	b.log_event("交战汇总：我军阵亡 1，目视确认敌军损失 2")
	# 战报改成抽屉式（默认关闭），要测"点它不下达战场命令"就得先把它打开。
	b.hud._set_reports_expanded(true)
	b.hud.refresh()
	check(b.hud.report_text.text.contains("交战汇总") and b.hud.report_panel.mouse_filter==Control.MOUSE_FILTER_STOP,"right report panel displays events and intercepts battlefield clicks")
	await get_tree().process_frame
	var old_orders: int=b.route_serial
	for pressed in [true,false]:
		var event:=InputEventMouseButton.new()
		event.button_index=MOUSE_BUTTON_RIGHT
		event.position=b.hud.report_text.get_global_rect().get_center()
		event.pressed=pressed
		get_viewport().push_input(event,true)
	check(b.route_serial==old_orders,"actual right click in report panel does not issue a battlefield order")
	if DisplayServer.get_name()!="headless":
		b.select_sector(0)
		b.select_company(0)
		camera.position=Vector3(-1450,1300,1400)
		camera.look_at(Vector3(-1600,0,0))
		b._update_soldier_lod()
		for i in 5: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://build/shots/v9_command.png")
	print("V9 RESULT passed=",passed," failed=",failed)
	b.queue_free()
	for i in 4: await get_tree().process_frame
	get_tree().quit(0 if failed==0 else 1)
