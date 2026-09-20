extends Node
func _ready() -> void:
	var b: Node3D=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.set_process(false)
	var start:=Time.get_ticks_msec()
	var crossed:=0
	for i in 600:
		b.elapsed+=0.2
		b._drain_routes()
		b._move_units(0.2)
		b._rebuild_unit_bins()
		b._combat_step(0.2)
		b.fx.step(0.2)
		b._step_support(0.2)
		b._update_objectives(0.2)
		b._enemy_orders()
		if i%4==0: b._update_intelligence()
		if i%20==0:
			b._update_hud()
			b._update_soldier_lod()
			await get_tree().process_frame
	for u in b.squads:
		if not u.allied and u.node.position.x< -400: crossed+=1
	var output: Array=[]
	OS.execute("powershell.exe",["-NoProfile","-Command","Get-Process -Id %d | Select-Object WorkingSet64,PrivateMemorySize64,PeakWorkingSet64 | ConvertTo-Json"%OS.get_process_id()],output)
	print("V5 MEMORY ",output)
	print("V5 IDLE DEFENSE sim=120s runtime_ms=",Time.get_ticks_msec()-start," enemy_crossed=",crossed," shots=",b.fx.serial," losses=",b.losses," kills=",b.kills," waves=",b.ai_wave)
	var valid: bool=crossed>0 and b.fx.serial>20 and b.losses>0 and b.fx.projectiles.size()<=192 and b.fx.particles.size()<=384 and b.outcome==""
	print("V5 IDLE DEFENSE ","PASS" if valid else "FAIL")
	b.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if valid else 1)
