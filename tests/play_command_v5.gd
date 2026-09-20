extends Node
var b: Node3D
var failed:=0
func check(ok: bool,label: String) -> void:
	print(("PASS " if ok else "FAIL ")+label)
	if not ok: failed+=1
func shot(label: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/shots/v5_"+label+".png")
func click(point: Vector2,button:=MOUSE_BUTTON_LEFT) -> void:
	for down in [true,false]:
		var event:=InputEventMouseButton.new()
		event.position=point
		event.button_index=button
		event.pressed=down
		get_viewport().push_input(event,true)
		await get_tree().process_frame
func key(code: Key,down:=true) -> void:
	var event:=InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=down
	Input.parse_input_event(event)
	await get_tree().process_frame
func button(label: String) -> Button:
	for node in b.hud.find_children("*","Button",true,false):
		if node.text.begins_with(label) and node.is_visible_in_tree(): return node
	return null
func _ready() -> void:
	b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.paused=true
	await get_tree().create_timer(0.4).timeout
	await click(button("连队编制").get_global_rect().get_center())
	check(b.hud.roster_page==1,"formation tab switches through real UI")
	await click(button("1连 ·").get_global_rect().get_center())
	var recon_selected:=false
	for id in b.selected:
		if b.squads[id].kind=="recon": recon_selected=true
	check(recon_selected,"company UI includes its reconnaissance vehicle")
	await shot("companies")
	b.arm_support("uav")
	b.execute_support(Vector3(800,0,430))
	b._update_intelligence()
	await click(button("态势平板").get_global_rect().get_center())
	await get_tree().create_timer(0.35).timeout
	var camera:=get_viewport().get_camera_3d()
	var before:=camera.position
	var holo=b.hud.tablet_map
	var zoom: float=holo.camera.size
	await click(holo.get_global_rect().get_center(),MOUSE_BUTTON_WHEEL_UP)
	check(camera.position==before,"hologram zoom does not move battlefield camera")
	check(holo.camera.size<zoom,"hologram wheel zoom is functional")
	await shot("tablet_720")
	var a: Image=holo.viewport.get_texture().get_image()
	var colors: Dictionary={}
	var lit:=0
	for y in range(0,a.get_height(),8):
		for x in range(0,a.get_width(),8):
			colors[a.get_pixel(x,y).to_html()]=true
			if a.get_pixel(x,y).g>0.3: lit+=1
	print("HOLOGRAM unique colors=",colors.size()," lit samples=",lit)
	check(colors.size()>=4 and lit>40,"hologram viewport contains terrain and markers")
	var rotation: float=holo.pivot.rotation.y
	await get_tree().create_timer(0.3).timeout
	check(holo.pivot.rotation.y!=rotation,"3D projection rotates over time")
	get_window().size=Vector2i(1920,1080)
	await get_tree().create_timer(0.3).timeout
	await shot("tablet_1080")
	check(b.hud.tablet.get_global_rect().end.x<=b.hud.size.x,"tablet fits wide viewport")
	await click(button("关闭").get_global_rect().get_center())
	await get_tree().create_timer(0.25).timeout
	check(holo.viewport.render_target_update_mode==SubViewport.UPDATE_DISABLED,"hidden hologram stops rendering")
	get_window().size=Vector2i(1280,720)
	b.selected.assign([0])
	b._refresh_selection()
	var unit: Dictionary=b.squads[0]
	unit.node.position=Vector3(-650,b.surface_height(-650,-430),-430)
	unit.heading=Vector3.RIGHT
	await click(button("接管").get_global_rect().get_center())
	check(b.possession.active,"direct control button enters unit")
	b.paused=false
	var initial: Vector3=unit.node.position
	await key(KEY_W)
	await get_tree().create_timer(0.4).timeout
	await key(KEY_W,false)
	check(unit.node.position.distance_to(initial)>3,"W key moves possessed soldier")
	unit.cooldown=0
	await click(get_viewport().get_visible_rect().size*0.5)
	check(unit.cooldown>0,"mouse click fires weapon with reload")
	await shot("rifle")
	await key(KEY_ESCAPE)
	await key(KEY_ESCAPE,false)
	check(not b.possession.active and b.hud.visible,"Escape returns to tactical view without leaving battle")
	b.paused=true
	b.selected.assign([72])
	b.squads[72].node.position=Vector3(-550,b.surface_height(-550,-430),-430)
	b._refresh_selection()
	await key(KEY_F)
	await key(KEY_F,false)
	check(b.possession.active,"F enters tank")
	await shot("tank")
	b._hit_unit(b.squads[72],10000,0)
	await get_tree().process_frame
	check(not b.possession.active and b.get_node("BattlefieldCamera").current,"tank death returns to global camera")
	print("V5 INPUT PLAY failures=",failed," peak_static_MiB=",Performance.get_monitor(Performance.MEMORY_STATIC_MAX)/1048576.0)
	b.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if failed==0 else 1)
