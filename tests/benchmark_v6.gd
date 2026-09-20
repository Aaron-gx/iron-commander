extends Node
var b: Node3D
var results: Array=[]

func sample(label: String,seconds: float) -> void:
	b.frame_costs.clear()
	var frames: Array[float]=[]
	var start:=Time.get_ticks_usec()
	var previous:=start
	var static_peak:=0.0
	while Time.get_ticks_usec()-start<seconds*1000000:
		await get_tree().process_frame
		var now:=Time.get_ticks_usec()
		frames.append((now-previous)/1000.0)
		previous=now
		static_peak=maxf(static_peak,Performance.get_monitor(Performance.MEMORY_STATIC))
	var duration:=float(previous-start)/1000000
	frames.sort()
	var slow_sum:=0.0
	var slow_count:=maxi(1,ceili(frames.size()*0.01))
	for i in range(frames.size()-slow_count,frames.size()): slow_sum+=frames[i]
	var row:={"scenario":label,"wall_seconds":duration,"frames":frames.size(),"avg_fps":frames.size()/duration,"one_percent_low_fps":1000.0/(slow_sum/slow_count),"p95_ms":frames[int(frames.size()*0.95)],"p99_ms":frames[int(frames.size()*0.99)],"max_ms":frames[-1],"static_peak_mib":static_peak/1048576,"shots":b.fx.serial,"losses":b.losses,"kills":b.kills,"pending_paths":b.pending_routes.size()}
	results.append(row)
	print("BENCHMARK ",JSON.stringify(row))
	print("BENCHMARK CPU_WORST_MS ",label," ",JSON.stringify(b.frame_costs))
	print("BENCHMARK visibility_jobs=",b._visibility_jobs.size()," max_completed_latency_s=",b.visibility_max_latency," expired_jobs=",b.visibility_expired_jobs)

func _ready() -> void:
	b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.paused=true
	await get_tree().create_timer(3).timeout
	print("BENCHMARK device=",RenderingServer.get_video_adapter_name()," window=",get_window().size," viewport=",get_viewport().get_visible_rect().size," render_scale=",get_viewport().scaling_3d_scale," units=",b.squads.size())
	await sample("paused",10)
	b.select_all_sectors()
	var start:=Time.get_ticks_usec()
	b.issue_order(Vector3(700,0,430),false,-1,-1,true)
	print("BENCHMARK order_ms=",(Time.get_ticks_usec()-start)/1000.0," selected=",b.selected.size())
	b.paused=false
	await sample("all_army_march",25)
	# Continue the same full-army battle, including AI waves, projectiles and losses.
	var camera: Camera3D=b.get_node("BattlefieldCamera")
	camera.position=Vector3(-500,1000,1400)
	camera.look_at(Vector3(300,0,430))
	await sample("full_battle",35)
	var memory: Array=[]
	OS.execute("powershell.exe",["-NoProfile","-Command","Get-Process -Id %d | Select-Object WorkingSet64,PrivateMemorySize64,PeakWorkingSet64 | ConvertTo-Json -Compress"%OS.get_process_id()],memory)
	print("BENCHMARK OS_MEMORY ",memory)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/shots/v6_full_battle.png")
	var file:=FileAccess.open("res://build/v6_benchmark.json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"results":results,"os_memory":memory},"\t"))
	file.close()
	var valid: bool=b.fx.serial>20 and b.losses+b.kills>0 and b.pending_routes.size()<30
	print("BENCHMARK combat_valid=",valid)
	b.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if valid else 1)
