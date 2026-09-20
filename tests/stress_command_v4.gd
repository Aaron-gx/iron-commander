extends Node
func _ready() -> void:
	var b: Node3D=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.set_process(false)
	b.select_all_sectors()
	b.issue_order(Vector3(550,0,430))
	b.arm_support("bomber")
	b.execute_support(Vector3(550,0,430))
	var start:=Time.get_ticks_msec()
	var memory_start:=Performance.get_monitor(Performance.MEMORY_STATIC)/1048576
	for i in 300:
		b.elapsed+=0.2
		b._move_units(0.2)
		b._rebuild_unit_bins()
		b._combat_step(0.2)
		b.fx.step(0.2)
		b._step_support(0.2)
		b._update_objectives(0.2)
		b._enemy_orders()
		if i%20==0:
			b._update_hud()
			await get_tree().process_frame
	var memory_output: Array=[]
	OS.execute("powershell.exe",["-NoProfile","-Command","Get-Process -Id %d | Select-Object WorkingSet64,PrivateMemorySize64,PeakWorkingSet64 | ConvertTo-Json"%OS.get_process_id()],memory_output)
	print("V4 MEMORY ",memory_output)
	print("V4 COMBAT 60seconds runtime_ms=",Time.get_ticks_msec()-start," shots=",b.fx.serial," losses=",b.losses," kills=",b.kills," static_start_mb=",memory_start," static_end_mb=",Performance.get_monitor(Performance.MEMORY_STATIC)/1048576)
	var valid: bool=b.fx.serial>0 and b.fx.projectiles.size()<=192 and b.fx.particles.size()<=384 and b.outcome==""
	print("V4 COMBAT ","PASS" if valid else "FAIL")
	b.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(0.1).timeout
	get_tree().quit(0 if valid else 1)
