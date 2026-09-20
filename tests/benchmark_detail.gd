extends Node
var b: Node3D
var frames:=0
var total:=0.0
var worst:=0.0
func _ready() -> void:
 b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
 add_child(b)
 b.select_company(0)
 b.issue_order(Vector3(400,0,-430))
func _process(delta: float) -> void:
 frames+=1
 if frames>20:
  total+=delta
  worst=maxf(worst,delta)
 if frames>=140:
  print("RENDER BENCH fps=",120.0/total," worst_frame_ms=",worst*1000," units=",b.squads.size())
  get_tree().quit()
