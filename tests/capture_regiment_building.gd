extends Node
func _ready() -> void:
	var b = load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.paused = true
	b.set_process_unhandled_input(false)
	b.selected.clear()
	b._refresh_selection()
	var house: Dictionary = b.structures[0]
	var camera := get_viewport().get_camera_3d()
	camera.position = house.pos + Vector3(-240, 160, 230)
	camera.look_at(house.pos + Vector3.UP * 20)
	b.notice = "房屋完整状态 · 砖墙与屋顶可破坏"
	await get_tree().create_timer(1).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/shots/regiment_building_intact.png")
	b.damage_structure(0, 250)
	await get_tree().create_timer(1.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://build/shots/regiment_building_destroyed.png")
	print("BUILDING CAPTURES SAVED")
	get_tree().quit()
