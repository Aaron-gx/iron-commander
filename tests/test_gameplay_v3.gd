extends Node
var b: Node3D
var passed:=0
var failed:=0
func check(ok: bool,label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if ok: passed+=1
 else: failed+=1
func first(kind: String,allied:=true) -> int:
 for id in b.squads.size():
  if b.squads[id].kind==kind and b.squads[id].allied==allied: return id
 return -1
func _ready() -> void:
 b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
 add_child(b)
 b.paused=true
 b.set_process(false)
 await get_tree().process_frame
 check(b.force_stats(true).infantry==400,"400 independent allied infantry")
 check(b.force_stats(false).alive==365,"enemy count retained")
 b.select_all_sectors()
 check(b.selected.size()==421,"select all includes 400 people and 21 equipment")
 b.select_kind("artillery")
 check(b.selected.size()>20,"artillery filter combines remote fire units")
 var artillery: int=b.save_task_group("炮兵团")
 b.select_kind("medic")
 var medics: int=b.save_task_group("医疗队")
 b.select_task_group(artillery)
 var n: int=b.selected.size()
 b.select_task_group(medics,true)
 check(b.selected.size()>n,"multiple saved groups select together")
 b.select_task_group(medics,true)
 check(b.selected.size()==n,"additive click removes selected group")
 var medic: Dictionary=b.squads[first("medic")]
 var injured: Dictionary=b.squads[first("rifle")]
 var dead: Dictionary=b.squads[1]
 injured.node.position=medic.node.position+Vector3(20,0,0)
 injured.hp=40
 injured.resting=true
 injured.last_hit=-100
 dead.node.position=medic.node.position
 dead.hp=0
 dead.alive=false
 medic.cooldown=0
 b._rebuild_unit_bins()
 b._service_unit(medic)
 check(injured.hp==50,"resting living soldier receives medical treatment")
 check(dead.hp==0 and not dead.alive,"dead soldier never revived")
 # 救治不再要求先点休整：脱离伤害 3 秒、不在位移中就该被救；刚中弹的还在交火，先不救。
 injured.resting=false
 injured.last_hit=b.elapsed
 medic.cooldown=0
 b._service_unit(medic)
 check(injured.hp==50,"still under fire seconds ago is not healed yet")
 injured.last_hit=-100
 medic.cooldown=0
 b._service_unit(medic)
 check(injured.hp==60,"wounded soldier is healed in combat without resting")
 injured.hp=40
 injured.node.position=medic.node.position+Vector3(300,0,0)
 medic.cooldown=0
 b._rebuild_unit_bins()
 b._service_unit(medic)
 check(injured.hp==40,"healing enforces real distance rather than grid bucket")
 var mortar_id:=first("mortar")
 var mortar: Dictionary=b.squads[mortar_id]
 var target_id:=first("rifle",false)
 var target: Dictionary=b.squads[target_id]
 mortar.node.position=Vector3(-1000,b.surface_height(-1000,430),430)
 target.node.position=Vector3(-400,b.surface_height(-400,430),430)
 target.hp=100
 target.alive=true
 mortar.cooldown=0
 mortar.target=target_id
 mortar.focus=true
 mortar.moved=false
 b.selected.assign([mortar_id])
 var start: Vector3=mortar.node.position
 b.issue_order(target.node.position,false,target_id)
 b._move_units(0.25)
 check(mortar.node.position.distance_to(start)<0.1,"mortar attack order stops at range")
 b._rebuild_unit_bins()
 var serial: int=b.fx.serial
 b._combat_step(0.25)
 check(b.fx.serial>serial and mortar.cooldown>0,"friendly mortar fires at distant target")
 check(b._can_engage(mortar),"mortar range uses horizontal battlefield distance")
 b.arm_support("bombard")
 check(b.execute_support(target.node.position) and mortar.bombard,"area suppression enabled without chasing target")
 b.stop_selected()
 check(not mortar.bombard,"guard cancels area suppression")
 mortar.focus=false
 mortar.target=-1
 mortar.cooldown=0
 mortar.moved=false
 b.recon_until=b.elapsed+20
 b._combat_step(0.25)
 check(mortar.target>=0 and mortar.cooldown>0,"unselected friendly mortar automatically acquires observed target")
 var house: Dictionary=b.structures[0]
 b.damage_structure(0,130)
 check(house.hp==110,"half damaged merged building remains valid")
 for u in b.squads:
  u.node.position=Vector3(-2800,0,-2200)
 injured.alive=true
 injured.node.position=b.objectives[1].pos
 injured.resting=true
 injured.hp=50
 injured.last_hit=-100
 var points: float=b.support_points
 b._update_objectives(30)
 check(b.objectives[1].owner and b.objectives[1].label.text.contains("已占领"),"south bridge capture displays completion")
 check(b.support_points>points and injured.hp>50,"south bridge grants supplies and healing")
 b.arm_support("uav")
 check(b.execute_support(Vector3(-500,0,430)) and b.recon_until>b.elapsed,"UAV provides recon")
 b.support_points=200
 b.arm_support("bomber")
 check(b.execute_support(Vector3(-500,0,430)),"bomber mission accepted")
 serial=b.fx.serial
 b._step_support(4.1)
 check(b.fx.serial>=serial+3,"aircraft releases real projectile models")
 b._step_support(6)
 check(b.support_flights.is_empty(),"completed aircraft cleaned up")
 var engineer: Dictionary=b.squads[first("engineer")]
 engineer.node.position=Vector3(-1000,b.surface_height(-1000,600),600)
 b.arm_support("sandbags")
 check(b.execute_support(engineer.node.position),"engineer builds functional fortification")
 check(b.cover_at(engineer.node.position)>=0.45,"constructed sandbags add cover")
 for kind in ["fighter","attack_plane","helicopter"]:
  b.support_points=200
  b.arm_support(kind)
  check(b.execute_support(Vector3(-500,0,430)),"support mission "+kind)
  b._step_support(4.1)
  b._step_support(6)
 for kind in ["trench","bunker","mines","wire","hedgehog"]:
  b.support_points=200
  b.arm_support(kind)
  check(b.execute_support(engineer.node.position),"functional engineer work "+kind)
 b.hud.toggle_tablet()
 await get_tree().create_timer(0.3).timeout
 var camera:=get_viewport().get_camera_3d()
 var before:=camera.position
 var wheel:=InputEventMouseButton.new()
 wheel.position=b.hud.tablet.get_global_rect().get_center()
 wheel.button_index=MOUSE_BUTTON_WHEEL_DOWN
 wheel.pressed=true
 get_viewport().push_input(wheel,true)
 camera._process(0.1)
 check(camera.position==before and b.ui_modal,"tablet wheel and camera movement isolated")
 b.hud.close_tablet()
 await get_tree().create_timer(0.2).timeout
 check(not b.ui_modal and not b.hud.tablet.visible,"tablet exit animation restores controls")
 print("GAMEPLAY V3 ",passed," passed / ",failed," failed")
 b.queue_free()
 await get_tree().process_frame
 await get_tree().create_timer(0.1).timeout
 get_tree().quit(0 if failed==0 else 1)
