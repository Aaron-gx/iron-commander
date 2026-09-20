extends Node


func _ready() -> void:
	var packed: PackedScene = load("res://scenes/demo/grand_battlefield_3d.tscn")
	var demo: Node = packed.instantiate()
	add_child(demo)
	demo.set_process_unhandled_input(false)
	demo.select_company(0)
	demo.paused = true
	for i in 45:
		await get_tree().process_frame
	await get_tree().create_timer(1.2).timeout
	for i in 10:
		await get_tree().process_frame
	var image := get_viewport().get_texture().get_image()
	var out := ProjectSettings.globalize_path("res://build/shots/grand_battlefield_3d.png")
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	var err := image.save_png(out)
	print("[CAPTURE_3D] %s (err=%d)" % [out, err])
	get_tree().quit(0 if err == OK else 1)
