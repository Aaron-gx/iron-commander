extends Node
var b: Node3D
func _ready() -> void:
 b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
 add_child(b)
 await get_tree().create_timer(2).timeout
 print("PROFILE drawcalls=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," primitives=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)," process_ms=",Performance.get_monitor(Performance.TIME_PROCESS)*1000," nodes=",Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
 b.paused=true
 await get_tree().create_timer(2).timeout
 print("PAUSED fps=",Engine.get_frames_per_second())
 b.hud.hide()
 b.set_process(false)
 await get_tree().create_timer(2).timeout
 print("STATIC fps=",Engine.get_frames_per_second())
 get_tree().quit()
