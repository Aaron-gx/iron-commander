extends "res://tests/benchmark_v6.gd"
func _ready() -> void:
	b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.paused=true
	await get_tree().create_timer(2).timeout
	await sample("paused_2532",5)
	b.select_all_sectors()
	var started:=Time.get_ticks_usec()
	# Issue local sector orders so the expanded armies use the expanded map.
	for sector in 3:
		b.selected.clear()
		for id in b.squads.size():
			var u: Dictionary=b.squads[id]
			if u.allied and u.get("sector",0)==sector: b.selected.append(id)
		b.issue_order(Vector3(-550,0,[-100,-3100,3300][sector]),false,-1,-1,true)
	print("V8 order_ms=",(Time.get_ticks_usec()-started)/1000.0)
	b.paused=false
	await sample("three_sector_march",20)
	var camera: Camera3D=b.get_node("BattlefieldCamera")
	camera.position=Vector3(-500,850,1100)
	camera.look_at(Vector3(300,0,430))
	await sample("three_sector_battle",30)
	var file:=FileAccess.open("res://build/v8_benchmark.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(results,"\t"))
	file.close()
	print("V8 END routes=",b.pending_routes.size()," shots=",b.fx.serial," losses=",b.losses+b.kills)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/shots/v8_battle.png")
	b.queue_free()
	for i in 4: await get_tree().process_frame
	get_tree().quit()
