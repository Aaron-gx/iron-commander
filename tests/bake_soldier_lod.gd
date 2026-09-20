extends Node3D
func _ready() -> void:
	var viewport:=SubViewport.new()
	viewport.size=Vector2i(256,384)
	viewport.transparent_bg=true
	viewport.own_world_3d=true
	viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var environment:=WorldEnvironment.new()
	environment.environment=Environment.new()
	environment.environment.background_mode=Environment.BG_CLEAR_COLOR
	environment.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color=Color.WHITE
	environment.environment.ambient_light_energy=0.8
	viewport.add_child(environment)
	var sun:=DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-45,-40,0)
	sun.light_energy=0.8
	viewport.add_child(sun)
	var person: Node3D=preload("res://scripts/demo/unit_model_catalog.gd").create("rifle")
	viewport.add_child(person)
	person.animation.play("Idle")
	person.animation.advance(0.3)
	person.animation.pause()
	var camera:=Camera3D.new()
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.size=22
	viewport.add_child(camera)
	var atlas:=Image.create(2048,384,false,Image.FORMAT_RGBA8)
	for i in 8:
		var angle:=i*TAU/8
		camera.position=Vector3(cos(angle)*35,9,sin(angle)*35)
		camera.look_at(Vector3(0,9,0))
		for j in 3: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		atlas.blit_rect(viewport.get_texture().get_image(),Rect2i(0,0,256,384),Vector2i(i*256,0))
	atlas.save_png("res://assets/models/preview_soldier/soldier_lod.png")
	print("BAKED 8-direction human impostor")
	viewport.queue_free()
	for i in 3: await get_tree().process_frame
	get_tree().quit()
