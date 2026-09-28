extends "res://tests/benchmark_v6.gd"
## V10 基准：与 v8/v9 同三场景（paused / three_sector_march / three_sector_battle），
## 用于量化本轮改造（GDExtension 修复 + SLEEP 1/16 + 渲染插值）后的实机帧率。
##
## 背景：v8 基准运行时 bin/ 下的 GDExtension 是**空 DLL**（SConstruct 的 Glob 指向
## 不存在的 src/），原生交通索引与武器内核从未生效 —— v8 的 CPU_WORST_MS 基线
## 实际上是"纯 GDScript"数字。v10 是扩展修复后的第一个可比基准。
func _ready() -> void:
	b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.paused=true
	await get_tree().create_timer(2).timeout
	print("V10 diag: use_native_move=",b.use_native_move," sim_lod_enabled=",b.sim_lod_enabled,
		" render_interpolation=",b.render_interpolation,
		" native_traffic=",b.tactics.is_native_traffic_active())
	await sample("paused_2532",5)
	var started:=Time.get_ticks_usec()
	for sector in 3:
		b.select_sector(sector)
		b.issue_order(Vector3(-550,0,[-100,-3100,3300][sector]),false,-1,-1,true)
	print("V10 order_ms=",(Time.get_ticks_usec()-started)/1000.0)
	b.paused=false
	await sample("three_sector_march",20)
	var camera: Camera3D=b.get_node("BattlefieldCamera")
	camera.position=Vector3(-500,850,1100)
	camera.look_at(Vector3(300,0,430))
	await sample("three_sector_battle",30)
	print("V10 tier_counts=",b._sim_tier_counts)
	var file:=FileAccess.open("res://build/v10_benchmark.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(results,"\t"))
	file.close()
	print("V10 END routes=",b.pending_routes.size()," shots=",b.fx.serial," losses=",b.losses+b.kills)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/shots/v10_battle.png")
	b.queue_free()
	for i in 4: await get_tree().process_frame
	get_tree().quit()
