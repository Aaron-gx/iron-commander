extends Node
const Models=preload("res://scripts/demo/unit_model_catalog.gd")
var passed:=0
var failed:=0
func check(ok: bool,message: String) -> void:
 if ok: passed+=1
 else: failed+=1
 print(("PASS " if ok else "FAIL ")+message)
func _ready() -> void:
 var b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
 add_child(b)
 b.set_process(false)
 b.paused=true
 check(b.squads.size()==786,"786 independent soldiers and equipment")
 check(b.organizations.size()==95,"95 squads including reinforcement and specialist units")
 check(b.organizations[0].members.size()==8,"8 independently addressable soldiers per squad")
 check(b.selected.size()==76,"company selects 72 soldiers plus tank, recon, mortar and supply vehicles")
 b.selected.assign([0])
 b.select_organization("platoon")
 check(b.selected.size()==24,"platoon contains three squads")
 b.selected.assign([0])
 b.select_organization("squad")
 check(b.selected.size()==8,"squad expansion selects eight")
 var first: Dictionary=b.squads[0]
 var second: Dictionary=b.squads[1]
 var second_hp: float=second.hp
 b._hit_unit(first,10,0)
 check(first.hp==90 and second.hp==second_hp,"individual damage does not share health")
 b._ensure_detail(first)
 check(first.model.has_node("Torso/Head/MergedDetails") and first.model.has_node("Torso/Weapon/MergedDetails") and first.model.get_node("Torso/Head/MergedDetails").mesh.get_surface_count()>0 and first.model.get_node("Torso/Weapon/MergedDetails").mesh.get_surface_count()>0,"batched helmet and weapon retain actual mesh geometry")
 var tank: Dictionary=b.squads[72]
 tank.node.position=Vector3(-1250,b.surface_height(-1250,210),210)
 tank.heading=Vector3.RIGHT
 b._ground_unit(tank,1)
 check(absf(tank.node.basis.x.y)>0.01,"tank pitches with terrain slope")
 var max_error:=0.0
 for x in [-18.0,18.0]:
  for z in [-10.6,10.6]:
   var contact: Vector3=tank.node.position+tank.node.basis*Vector3(x,0,z)
   max_error=maxf(max_error,absf(contact.y-b.surface_height(contact.x,contact.z)))
 check(max_error<8,"tank four-point contact error below 8 units")
 b.selected.assign([72])
 var enemy_id:=219
 var enemy: Dictionary=b.squads[enemy_id]
 enemy.node.position=tank.node.position+Vector3(90,0,0)
 enemy.node.position.y=b.surface_height(enemy.node.position.x,enemy.node.position.z)
 tank.target=enemy_id
 tank.focus=true
 tank.march=false
 b.set_order_mode("move")
 var start: Vector3=tank.node.position
 b.issue_order(start+Vector3(-150,0,0))
 b._move_units(0.2)
 b._move_units(0.2)
 check(tank.node.position.distance_to(start)>1 and tank.march,"right-click move overrides engagement")
 b.stop_selected()
 start=tank.node.position
 b._move_units(0.5)
 b.hud.refresh()
 check(tank.node.position.distance_to(start)<0.01 and b.hud.guard_button.text.contains("✓"),"guard stops movement and visibly acknowledges")
 b.set_order_mode("attack")
 check(tank.march and not tank.hold and b.hud.mode_button.selected==1,"advance mode retains movement while allowing return fire")
 b.selected.assign([0])
 b.issue_order(Vector3(-600,0,100))
 b.issue_order(Vector3(-500,0,200),true)
 check(first.queue.size()==1 and first.queue[0].has("mode"),"waypoint keeps command mode")
 var path_ok: bool=b.route(first,Vector3(1350,0,0))
 var water_violation:=false
 for p in first.path:
  if absf(p.x-b._river_x(p.z))<175:
   var on_bridge:=false
   for bridge in b.BRIDGES:
    if absf(p.z-bridge)<=31: on_bridge=true
   if not on_bridge: water_violation=true
 check(path_ok and not water_violation,"river crossing still follows bridges")
 var road_under:=0
 for p in b.road_samples:
  if absf(p.x-b._river_x(p.z))>205 and p.y<b._natural_surface(p.x,p.z): road_under+=1
 check(road_under==0,"road edge samples above underlying terrain")
 check(b.find_children("RoadFoundation*","MeshInstance3D",false,false).size()==10,"all ten roads have foundation side meshes")
 var house: Dictionary=b.structures[0]
 b.damage_structure(0,250)
 check(house.destroyed and house.intact.visible and house.collapsing,"collapse begins with visible intact building")
 b.fx.step(0.8)
 check(house.intact.position.y<0 and house.intact.visible,"collapse animates sinking and tilt")
 b.fx.step(1.5)
 check(not house.intact.visible and house.rubble.visible and not house.collapsing,"collapse completes into rubble")
 check(not b.navigation.is_point_solid(b.cell_at(house.pos)),"collapsed house opens navigation")
 b._rebuild_unit_bins()
 var hp: float=enemy.hp
 b.fx.launch("tank",enemy.node.position+Vector3(-200,12,0),enemy.node.position+Vector3.UP*9,25,enemy_id,-1,true)
 check(enemy.hp==hp and b.fx.projectiles.size()>0,"damage waits for visible shell flight")
 b.fx.step(0.05)
 check(enemy.hp==hp,"shell in flight has not damaged target")
 b.fx.step(2)
 check(enemy.hp<hp and b.fx.impacts>0 and b.fx.particles.size()>0,"impact resolves damage and explosion particles")
 b.fx.launch("mortar",Vector3.ZERO,Vector3(500,0,0),0,-1,-1,true)
 b.fx.step(0.4)
 check(b.fx.projectiles.back().node.position.y>50,"mortar follows visible ballistic arc")
 b.fx.launch("antitank",Vector3.ZERO,Vector3(500,0,0),0,-1,-1,true)
 check(b.fx.projectiles.back().node.has_node("RocketExhaust"),"rocket has warhead, fins and exhaust")
 for kind in Models.CATALOG:
  var model:=Models.create(kind)
  check(model.get_child_count()>0,"reference model "+kind)
  model.free()
 for u in b.squads: u.alive=false
 first.alive=true
 first.node.position=b.objectives[2].pos
 b._update_objectives(30)
 check(b.outcome.begins_with("作战胜利"),"individual soldier captures command flag")
 b.outcome=""
 b.objectives[2].progress=0
 first.node.position=Vector3(-1000,0,0)
 b.kills=ceili(b.enemy_initial*0.8)
 b._update_objectives(0)
 check(b.outcome.is_empty(),"80 percent attrition does not bypass HQ occupation")
 print("DETAIL ACCEPTANCE: %d passed / %d failed" % [passed,failed])
 b.queue_free()
 await get_tree().process_frame
 await get_tree().create_timer(0.1).timeout
 get_tree().quit(0 if failed==0 else 1)
