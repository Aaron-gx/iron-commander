extends Node
func measure(b: Node3D,label: String,action: Callable,repeats:=30) -> void:
	var start:=Time.get_ticks_usec()
	for i in repeats: action.call()
	print("SIM ",label," mean_ms=",(Time.get_ticks_usec()-start)/1000.0/repeats)
func _ready() -> void:
	var b: Node3D=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.paused=true
	b.set_process(false)
	for u in b.squads:
		if u.allied:
			u.path=PackedVector3Array([u.node.position+Vector3(600,0,0)])
			u.waypoint=0
			u.hold=false
	measure(b,"movement",func():b._move_units(1.0/60))
	measure(b,"ground_all",func():
		for u in b.squads:
			if u.allied: b._ground_unit(u,1.0/60))
	measure(b,"surface_all",func():
		for u in b.squads:
			if u.allied: b.surface_height(u.node.position.x,u.node.position.z))
	measure(b,"cover_all",func():
		for u in b.squads:
			if u.allied: b.physical_cover.blocks(u.node.position,4))
	measure(b,"weapons_no_target",func():b._step_weapons(1.0/60))
	measure(b,"lod",func():b._update_soldier_lod())
	measure(b,"transforms",func():b._sync_soldier_transforms())
	measure(b,"intel",func():b._update_intelligence(0,128))
	measure(b,"bins",func():b._rebuild_unit_bins())
	measure(b,"markers",func():b.hud.get_node("UnitMarkers").queue_redraw())
	measure(b,"hud",func():b._update_hud())
	b.queue_free()
	await get_tree().process_frame
	get_tree().quit()
