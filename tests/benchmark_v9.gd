extends "res://tests/benchmark_v6.gd"
func _ready() -> void:
	b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.paused=true
	await get_tree().create_timer(2).timeout
	await sample("paused_2532",5)
	var started:=Time.get_ticks_usec()
	for sector in 3:
		b.select_sector(sector)
		b.issue_order(Vector3(-550,0,[-100,-3100,3300][sector]),false,-1,-1,true)
	print("V9 order_ms=",(Time.get_ticks_usec()-started)/1000.0)
	b.paused=false
	await sample("three_sector_march",20)
	var camera: Camera3D=b.get_node("BattlefieldCamera")
	camera.position=Vector3(-500,850,1100)
	camera.look_at(Vector3(300,0,430))
	await sample("three_sector_battle",30)
	var file:=FileAccess.open("res://build/v9_benchmark.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(results,"\t"))
	file.close()
	print("V9 END routes=",b.pending_routes.size()," shots=",b.fx.serial," losses=",b.losses+b.kills)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/shots/v9_battle.png")
	b.queue_free()
	for i in 4: await get_tree().process_frame
	get_tree().quit()
