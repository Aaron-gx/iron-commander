extends Node
var b: Node3D
var serial:=0

func _ready() -> void:
	get_window().title="铁血指挥官 · 原生键鼠验收"
	b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.paused=true
	b.selected.assign([0])
	b.squads[0].node.position=Vector3(-2300,b.surface_height(-2300,-430),-430)
	b.ai_next_plan=1000
	b._refresh_selection()
	await get_tree().create_timer(240).timeout
	get_tree().quit()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		capture("key_"+OS.get_keycode_string(event.keycode))
	if event is InputEventMouseButton and event.pressed:
		capture("mouse_"+str(event.button_index))

func capture(label: String) -> void:
	serial+=1
	var id:=serial
	await get_tree().create_timer(0.13).timeout
	print("NATIVE ",label," paused=",b.paused," possessed=",b.possession.active," jump=",b.possession.jump_height," selected=",b.selected.size()," route_planning=",b.route_planning," points=",b.planned_points.size()," paths=",b.pending_routes.size()," unit0=",b.squads[0].node.position)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/shots/v6_native_%02d.png"%id)
