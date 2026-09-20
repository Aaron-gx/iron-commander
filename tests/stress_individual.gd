extends Node
func _ready() -> void:
 var b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
 add_child(b)
 b.set_process(false)
 b.select_company(0)
 b.issue_order(Vector3(550,0,-430))
 var start:=Time.get_ticks_msec()
 for i in 300:
  b._move_units(0.2)
  b._rebuild_unit_bins()
  b._combat_step(0.2)
  b.fx.step(0.2)
  b._update_objectives(0.2)
  b.elapsed+=0.2
  b._enemy_orders()
  if i%25==0: await get_tree().process_frame
 print("PERF 60 simulated seconds runtime_ms=",Time.get_ticks_msec()-start," kills=",b.kills," losses=",b.losses," projectile_serial=",b.fx.serial)
 get_tree().quit()
