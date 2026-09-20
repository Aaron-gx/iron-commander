extends Node
func shot(name: String) -> void:
 await get_tree().process_frame
 await RenderingServer.frame_post_draw
 get_viewport().get_texture().get_image().save_png("res://build/shots/"+name+".png")
func _ready() -> void:
 var show=load("res://scenes/demo/arsenal_showcase.tscn").instantiate()
 add_child(show)
 show.automatic=false
 await get_tree().create_timer(0.4).timeout
 await shot("detail_soldier")
 show.overview()
 await get_tree().create_timer(0.4).timeout
 await shot("detail_arsenal")
 show.queue_free()
 await get_tree().process_frame
 var b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
 add_child(b)
 b.paused=true
 b.set_performance_mode(false)
 b.set_process_unhandled_input(false)
 var camera:=get_viewport().get_camera_3d()
 b.selected.assign([72])
 b._refresh_selection()
 b.squads[72].node.position=Vector3(-820,b.surface_height(-820,430),430)
 b._ground_unit(b.squads[72],1)
 camera.position=b.squads[72].node.position+Vector3(95,70,100)
 camera.look_at(b.squads[72].node.position)
 await get_tree().create_timer(0.4).timeout
 await shot("detail_tank_slope")
 camera.position=Vector3(-220,170,620)
 camera.look_at(Vector3(100,15,430))
 await get_tree().create_timer(0.4).timeout
 await shot("detail_road")
 var house: Dictionary=b.structures[0]
 camera.position=house.pos+Vector3(-130,160,90)
 camera.look_at(house.pos+Vector3.UP*10)
 b.damage_structure(0,250)
 b.fx.step(0.9)
 await shot("detail_collapse")
 b.fx.step(2)
 b.fx.impact("mortar",house.pos+Vector3(-75,35,35))
 b.fx.step(0.05)
 await shot("detail_explosion")
 print("DETAIL VISUAL CAPTURES COMPLETE")
 get_tree().quit()
