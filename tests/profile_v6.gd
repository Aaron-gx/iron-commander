extends Node
var b: Node3D
func sample(label: String) -> void:
	var cpu:=0.0
	var times: Array[float]=[]
	for i in 110:
		var start:=Time.get_ticks_usec()
		b._process(1.0/60.0)
		cpu+=(Time.get_ticks_usec()-start)/1000.0
		await get_tree().process_frame
		if i>=20: times.append(get_process_delta_time())
	var total:=0.0
	for t in times: total+=t
	times.sort()
	print("PROFILE ",label," fps=",90/total," cpu_ms=",cpu/110," p95_ms=",times[85]*1000," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," primitives=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
func _ready() -> void:
	b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.set_process(false)
	b.paused=true
	await sample("paused")
	b.select_all_sectors()
	var start:=Time.get_ticks_msec()
	b.issue_order(Vector3(700,0,430))
	print("ORDER_MS ",Time.get_ticks_msec()-start)
	b.paused=false
	await sample("all_moving")
	for node in b.get_children():
		if node is MultiMeshInstance3D and node!=b.soldier_lod: node.hide()
	await sample("no_forest")
	b.hud.hide()
	await sample("no_hud")
	b.queue_free()
	await get_tree().process_frame
	get_tree().quit()
