extends Node
var b: Node3D
var failed:=0
func check(ok: bool,label: String) -> void:
	print(("PASS " if ok else "FAIL ")+label)
	if not ok: failed+=1
func shot(label: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/shots/v4_"+label+".png")
func click(point: Vector2,button:=MOUSE_BUTTON_LEFT) -> void:
	for down in [true,false]:
		var event:=InputEventMouseButton.new()
		event.position=point
		event.button_index=button
		event.pressed=down
		get_viewport().push_input(event,true)
		await get_tree().process_frame
func find_button(label: String) -> Button:
	for node in b.hud.find_children("*","Button",true,false):
		if node.text.begins_with(label): return node
	return null
func _ready() -> void:
	b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.paused=true
	await get_tree().create_timer(0.4).timeout
	await click(find_button("全军").get_global_rect().get_center())
	check(b.selected.size()==421,"all army button selects 421 units")
	var rest_button:=find_button("休整")
	# Explicitly use the first roster row, not the global command bar.
	for node in b.hud.roster.find_children("*","Button",true,false):
		if node.text=="休整":
			rest_button=node
			break
	await click(rest_button.get_global_rect().get_center())
	var resting:=0
	for u in b.squads:
		if u.resting: resting+=1
	check(resting==38,"roster rest affects mortar group only despite all army selection")
	await shot("formations")
	await click(find_button("态势平板").get_global_rect().get_center())
	await get_tree().create_timer(0.4).timeout
	var camera:=get_viewport().get_camera_3d()
	var before:=camera.position
	await click(b.hud.tablet.get_global_rect().get_center(),MOUSE_BUTTON_WHEEL_DOWN)
	check(before==camera.position,"tablet scrolling does not move battlefield")
	await shot("tablet")
	await click(find_button("关闭").get_global_rect().get_center())
	await get_tree().create_timer(0.25).timeout
	var target:=Vector3(610,b.surface_height(610,430),430)
	camera.position=target+Vector3(180,800,750)
	camera.look_at(target)
	b.arm_support("bomber")
	var motion:=InputEventMouseMotion.new()
	motion.position=camera.unproject_position(target)
	get_viewport().push_input(motion,true)
	await get_tree().process_frame
	check(b.support_hover!=null,"mouse movement creates bombardment ground preview")
	await shot("bomb_preview")
	var preview: Vector3=b.support_hover
	await click(motion.position)
	check(b.support_flights.size()==1 and b.support_flights[0].target.distance_to(preview)<1,"click confirms precisely the previewed location")
	b._step_support(4.1)
	b.fx.step(0.5)
	await shot("airstrike")
	var range_toggle: CheckButton
	for node in b.hud.get_children():
		if node is CheckButton and node.text=="战术范围": range_toggle=node
	await click(range_toggle.get_global_rect().get_center())
	check(not b.hud.range_visible,"bottom right toggle disables tactical overlays")
	var hq: Vector3=b.objectives[2].pos
	camera.position=hq+Vector3(-160,500,650)
	camera.look_at(hq)
	await get_tree().process_frame
	await click(camera.unproject_position(hq+Vector3.UP*85),MOUSE_BUTTON_RIGHT)
	var capture_orders:=0
	for id in b.selected:
		var unit: Dictionary=b.squads[id]
		if unit.building<0 and not unit.path.is_empty() and b._flat_distance(unit.path[-1],hq)<165: capture_orders+=1
	check(capture_orders==421,"right clicking visible HQ flag issues capture approach to all units")
	b.set_process(false)
	for u in b.squads: u.alive=false
	var first: Dictionary=b.squads[0]
	first.alive=true
	first.node.position=b.objectives[2].pos
	b.kills=b.enemy_initial
	b._update_objectives(29)
	check(b.outcome=="","no result before 30 seconds")
	b._update_objectives(1)
	b._update_hud()
	await get_tree().create_timer(1.4).timeout
	await shot("victory")
	check(b.hud.victory_shown,"victory animation appears after occupation")
	print("V4 INPUT PLAY failures=",failed)
	b.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(0.1).timeout
	get_tree().quit(0 if failed==0 else 1)
