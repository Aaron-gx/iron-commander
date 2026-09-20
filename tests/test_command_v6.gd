extends "res://tests/play_command_v5.gd"
var passed:=0

func check(ok: bool,label: String) -> void:
	super.check(ok,label)
	if ok: passed+=1

func shot(label: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var picture:=get_viewport().get_texture().get_image()
	picture.save_png("res://build/shots/v6_"+label+".png")
	var colors: Dictionary={}
	for y in range(0,picture.get_height(),16):
		for x in range(0,picture.get_width(),16): colors[picture.get_pixel(x,y).to_html()]=true
	check(colors.size()>30,"nonblank rendered image "+label)

func _ready() -> void:
	b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.paused=true
	await get_tree().create_timer(0.5).timeout
	await key(KEY_SPACE)
	await key(KEY_SPACE,false)
	check(b.paused,"space no longer changes tactical pause")
	await click(b.hud.pause_button.get_global_rect().get_center())
	check(not b.paused,"pause button resumes tactical battle")
	await key(KEY_P)
	await key(KEY_P,false)
	check(b.paused,"P pauses tactical battle")
	await click(button("全军").get_global_rect().get_center())
	check(b.selected.size()==421,"all army selected by mouse")
	await click(button("规划路线").get_global_rect().get_center())
	var before: Vector3=b.squads[0].node.position
	await click(b.hud.minimap.position+b.hud.minimap.size*Vector2(0.36,0.58))
	await click(b.hud.minimap.position+b.hud.minimap.size*Vector2(0.60,0.58))
	check(b.planned_points.size()==2 and b.route_preview.size()>=3,"continuous minimap marking creates traversable preview")
	check(b.squads[0].node.position==before and b.pending_routes.is_empty(),"preview does not execute orders")
	await shot("route_preview")
	await click(button("取消路线").get_global_rect().get_center())
	check(not b.route_planning and b.route_preview.is_empty() and b.pending_routes.is_empty(),"cancel discards plan without moving units")
	b.begin_route_plan()
	b.add_route_point(Vector3(-600,0,430))
	b.add_route_point(Vector3(700,0,430))
	b._update_hud()
	await click(button("确认路线").get_global_rect().get_center())
	check(not b.route_planning and b.pending_routes.size()==421,"confirm queues whole army without synchronous path stall")
	check(b.squads[0].queue.size()==1,"second waypoint retained for sequential execution")
	var started:=Time.get_ticks_msec()
	var worst:=0.0
	while not b.pending_routes.is_empty():
		var t:=Time.get_ticks_usec()
		b._drain_routes()
		worst=maxf(worst,(Time.get_ticks_usec()-t)/1000.0)
		await get_tree().process_frame
	print("V6 ROUTES 421 drain_wall_ms=",Time.get_ticks_msec()-started," worst_batch_ms=",worst)
	var missing:=0
	for id in b.selected:
		if b.squads[id].path.is_empty(): missing+=1
	check(missing==0,"all 421 units obtain a path")
	b.stop_selected()
	b.begin_route_plan()
	await key(KEY_ESCAPE)
	await key(KEY_ESCAPE,false)
	check(is_instance_valid(b) and not b.route_planning,"Escape cancels route without exiting battle")
	# Direct-control keyboard and mouse inputs are dispatched through the viewport.
	b.selected.assign([0])
	b._refresh_selection()
	await click(button("接管").get_global_rect().get_center())
	var c=b.possession
	check(c.active,"mouse enters infantry possession")
	await click(c.pause_button.get_global_rect().get_center())
	check(not b.paused,"possession resume button works with released pointer")
	await key(KEY_SPACE)
	await key(KEY_SPACE,false)
	await get_tree().create_timer(0.12).timeout
	check(c.jump_height>1 and not b.paused,"space produces airborne infantry without pausing")
	check(not c.jump(),"double jump is rejected")
	await shot("jump")
	await get_tree().create_timer(0.8).timeout
	check(c.jump_height==0,"infantry lands on terrain")
	await key(KEY_P)
	await key(KEY_P,false)
	check(b.paused and Input.mouse_mode==Input.MOUSE_MODE_VISIBLE,"possession pause releases mouse")
	await key(KEY_F)
	await key(KEY_F,false)
	check(not c.active and b.hud.visible,"F restores tactical controls")
	var sniper:=-1
	var tank:=-1
	for id in b.squads.size():
		if not b.squads[id].allied: continue
		if b.squads[id].kind=="sniper": sniper=id
		if b.squads[id].kind=="tank": tank=id
	b.selected.assign([sniper])
	b.squads[sniper].node.position=Vector3(-650,b.surface_height(-650,-430),-430)
	b.squads[sniper].heading=Vector3.RIGHT
	b._refresh_selection()
	await key(KEY_F)
	await key(KEY_F,false)
	c.toggle_pause()
	var down:=InputEventMouseButton.new()
	down.button_index=MOUSE_BUTTON_RIGHT
	down.pressed=true
	get_viewport().push_input(down,true)
	await get_tree().create_timer(0.08).timeout
	check(c.camera.fov>18 and c.camera.fov<72,"sniper FOV interpolates during scope animation")
	await get_tree().create_timer(0.3).timeout
	check(is_equal_approx(c.camera.fov,18) and c.optics.visible and not c.weapon.visible,"sniper scope fully opens without weapon obstruction")
	await shot("sniper_scope")
	down.pressed=false
	get_viewport().push_input(down,true)
	await get_tree().create_timer(0.3).timeout
	check(is_equal_approx(c.camera.fov,72) and c.weapon.visible,"scope release restores normal weapon and FOV")
	c.leave()
	b.paused=true
	b.set_process(false)
	# Traverse all five physical bridge decks, not only navigation endpoints.
	var u: Dictionary=b.squads[tank]
	for z in b.BRIDGES:
		u.node.position=Vector3(-400,b.surface_height(-400,z),z)
		u.heading=Vector3.RIGHT
		c.enter(tank)
		check(not c.jump(),"vehicle jump rejected on bridge %.0f"%z)
		for step in 115: c.move_unit(Vector2(0,1),0.1)
		check(u.node.position.x>300,"tank physically crosses bridge %.0f; x=%.1f"%[z,u.node.position.x])
		check(absf(u.node.position.y-b.surface_height(u.node.position.x,z))<6,"tank remains on deck %.0f"%z)
		c.leave()
	check(not b.direct_clear(Vector3(0,0,800),Vector3(10,0,800),23),"off-bridge river remains blocked")
	var roles: Dictionary={}
	c.set_process(false)
	for id in b.squads.size():
		var role: Dictionary=b.squads[id]
		if not role.allied or roles.has(role.kind): continue
		roles[role.kind]=true
		var saved_position: Vector3=role.node.position
		role.node.position=Vector3(-1800,b.surface_height(-1800,-430),-430)
		role.heading=Vector3.RIGHT
		var origin: Vector3=role.node.position
		check(c.enter(id),"enter role "+role.kind)
		c.move_unit(Vector2(0,1),0.1)
		check(role.node.position.distance_to(origin)>0.5,"physical movement role "+role.kind)
		c._update_camera(role)
		if role.kind in b.INDIRECT: c.camera.look_at(c.camera.position+Vector3(0,400,400))
		role.cooldown=0
		b.paused=false
		if not role.kind in b.LOGISTICS:
			check(c.fire(),"real weapon fires for role "+role.kind)
		b.paused=true
		c.leave()
		role.node.position=saved_position
	check(roles.size()==23,"all 23 ground roles tested for possession and movement")
	c.set_process(true)
	var enemy: Dictionary=b.squads[219]
	var center:=Vector3(2500,0,2100)
	enemy.node.position=center
	b.recon_center=center
	b.recon_until=b.elapsed+5
	b._rebuild_unit_bins()
	b._update_intelligence()
	check(b.is_visible_to_player(enemy),"UAV detects a live enemy inside coverage")
	enemy.node.position=Vector3(900,0,2400)
	b._rebuild_unit_bins()
	b._update_intelligence()
	check(not b.is_visible_to_player(enemy) and not enemy.node.visible,"moving enemy outside coverage disappears")
	enemy.node.position=center
	b._rebuild_unit_bins()
	b._update_intelligence()
	check(b.is_visible_to_player(enemy),"enemy re-entering coverage is detected again")
	b.elapsed=b.recon_until+0.1
	b._update_intelligence()
	b._update_soldier_lod()
	check(not b.is_visible_to_player(enemy) and not enemy.node.visible,"UAV expiry hides unsupported world contact")
	check(b.soldier_lod.multimesh.get_instance_transform(219).origin.y< -4000,"UAV expiry also hides distant instance")
	b.recon_until=b.elapsed+0.8
	b.paused=false
	b.set_process(true)
	await get_tree().create_timer(0.6).timeout
	check(b.is_visible_to_player(enemy),"live process updates UAV contacts without manual refresh")
	await get_tree().create_timer(0.9).timeout
	check(not b.is_visible_to_player(enemy),"live process removes contact after UAV expires")
	b.paused=true
	b.set_process(false)
	b.hud.toggle_tablet()
	await get_tree().create_timer(0.4).timeout
	check(b.hud.tablet_text.text.contains("敌军总兵力 未知"),"tablet uses Chinese and conceals unknown total")
	await shot("tablet_720")
	get_window().size=Vector2i(1920,1080)
	await get_tree().create_timer(0.3).timeout
	await shot("tablet_1080")
	b.hud.close_tablet()
	await get_tree().create_timer(0.25).timeout
	get_window().size=Vector2i(1280,720)
	await get_tree().process_frame
	for node in b.hud.find_children("*","Button",true,false):
		if node.is_visible_in_tree(): check(b.hud.get_global_rect().encloses(node.get_global_rect()),"button within viewport: "+node.text)
	print("V6 ACCEPTANCE passed=",passed," failed=",failed)
	b.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if failed==0 else 1)
