extends Node
func sample(b: Node3D,label: String) -> void:
	var start:=Time.get_ticks_msec()
	var frames:=0
	while Time.get_ticks_msec()-start<2200:
		await get_tree().process_frame
		frames+=1
	print(label," FPS=",frames*1000.0/(Time.get_ticks_msec()-start)," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," primitives=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
func _ready() -> void:
	var b: Node3D=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.paused=true
	await get_tree().create_timer(2).timeout
	await sample(b,"all")
	b.set_process(false)
	b.hud.hide()
	await sample(b,"no_logic_hud")
	for node in b.get_children():
		if node.name.begins_with("Forest") or node.name.begins_with("BranchCanopy"): node.hide()
	await sample(b,"no_forest")
	for u in b.squads: u.node.hide()
	b.soldier_lod.hide()
	await sample(b,"no_units")
	b.get_node("ContinuousTerrain").hide()
	await sample(b,"no_terrain")
	b.queue_free()
	for i in 4: await get_tree().process_frame
	get_tree().quit()
