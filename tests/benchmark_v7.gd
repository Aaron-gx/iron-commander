extends "res://tests/benchmark_v6.gd"

func _ready() -> void:
	b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.paused=true
	await get_tree().create_timer(3).timeout
	print("V7 BENCHMARK device=",RenderingServer.get_video_adapter_name()," units=",b.squads.size()," viewport=",get_viewport().get_visible_rect().size)
	await sample("paused",8)
	b.select_all_sectors()
	var start:=Time.get_ticks_usec()
	b.issue_order(Vector3(700,0,430),false,-1,-1,true)
	print("V7 order_ms=",(Time.get_ticks_usec()-start)/1000.0)
	b.paused=false
	await sample("all_army_march",25)
	var camera: Camera3D=b.get_node("BattlefieldCamera")
	camera.position=Vector3(-500,1000,1400)
	camera.look_at(Vector3(300,0,430))
	await sample("full_battle",45)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/shots/v7_full_battle.png")
	var file:=FileAccess.open("res://build/v7_benchmark.json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"results":results},"\t"))
	file.close()
	var valid: bool=b.fx.serial>20 and b.losses+b.kills>0 and b.pending_routes.size()<30
	print("V7 BENCHMARK combat_valid=",valid)
	b.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if valid else 1)
