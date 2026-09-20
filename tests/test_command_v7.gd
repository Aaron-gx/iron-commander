extends Node
const Weapons=preload("res://scripts/demo/weapon_profiles.gd")
var failed:=0
var passed:=0
var b: Node3D

func check(ok: bool,label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if ok: passed+=1
 else: failed+=1

func shot_test() -> void:
 for fps in [20,30,60,144]:
  for kind in ["rifle","assault","mg"]:
   var u:={"kind":kind}
   Weapons.initialize(u)
   for i in fps:
    Weapons.tick(u,1.0/fps)
    for j in 4:
     if not Weapons.consume(u): break
   var expected:=1.0/float(Weapons.profile(kind).interval)
   check(absf(u.shots_fired-expected)<1.6,"%s cyclic rate at %d FPS: %d shots/s"%[kind,fps,u.shots_fired])
 var u:={"kind":"assault"}
 Weapons.initialize(u)
 for i in 300:
  Weapons.tick(u,0.01)
  Weapons.consume(u)
 check(u.ammo==0 and u.shots_fired==30 and u.reload_remaining>0,"SMG fires full 30-round magazine then reloads")
 Weapons.tick(u,3)
 check(u.ammo==30 and u.reserve==180,"reload transfers exactly one magazine from reserve")
 u.ammo=0
 u.reserve=0
 u.reload_remaining=0.0
 check(not Weapons.consume(u),"empty reserve cannot create ammunition")

func screenshot(label: String) -> void:
 for i in 4: await get_tree().process_frame
 await RenderingServer.frame_post_draw
 var image:=get_viewport().get_texture().get_image()
 image.save_png("res://build/shots/v7_"+label+".png")
 var colors: Dictionary={}
 for y in range(0,image.get_height(),16):
  for x in range(0,image.get_width(),16): colors[image.get_pixel(x,y).to_html()]=true
 check(colors.size()>100,"render is nonblank: "+label)

func _ready() -> void:
 shot_test()
 b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
 add_child(b)
 b.paused=true
 b.set_process(false)
 b.get_node("BattlefieldCamera").set_process(false)
 check(b.squads.size()==844 and b.allied_initial==422 and b.enemy_initial==422,"equal forces: 422 per side")
 var friend: Dictionary={}
 var enemy: Dictionary={}
 for u in b.squads:
  var tally: Dictionary=friend if u.allied else enemy
  tally[u.kind]=int(tally.get(u.kind,0))+1
 check(friend==enemy,"identical equipment and specialist composition")
 check(absf(b.WORLD_X*b.WORLD_Z/(6800.0*5200)-5)<0.02,"map area is approximately 5x")
 check(b.find_children("Runway*","MeshInstance3D",false,false).size()>=44,"both airfields have runways and markings")
 var rotated:=0
 for house in b.structures:
  if absf(house.node.rotation.y)>0.05: rotated+=1
 check(rotated>40,"villages follow curved roads with non-grid orientations")
 check(b.hud.has_node("UnitMarkers"),"health markers use independent per-frame layer")
 await screenshot("strategic")
 var unit: Dictionary=b.squads[0]
 var hostile: Dictionary=b.squads[b.allied_initial]
 unit.node.position=Vector3(-5300,120,-2700)
 hostile.node.position=Vector3(-5200,120,-2700)
 b._rebuild_unit_bins()
 b._sight_cache.clear()
 unit.resting=true
 unit.target=-1
 b._combat_step(0.01,0,1)
 check(unit.target==b.allied_initial and not unit.resting,"resting soldier detects and returns fire on nearby enemy")
 Weapons.initialize(unit)
 var initial: int=unit.shots_fired
 for i in 60: b._step_weapons(1.0/60)
 check(unit.shots_fired-initial>=6,"AI automatic fire is independent of target-acquisition slices")
 unit.focus=true
 unit.target=b.allied_initial+72
 b.squads[unit.target].node.position=Vector3(4000,120,-2700)
 b._combat_step(0.01,0,1)
 check(unit.target==b.allied_initial,"unreachable focus target does not block local defense")
 check(b.Ammo.armor_factor("rifle","heavy_tank")==0 and b.Ammo.armor_factor("antitank","heavy_tank")>0,"small arms cannot penetrate heavy armor")
 b.paused=false
 for kind in ["assault","tank","apc","supply","mortar_gun","aa","attack_plane"]:
  var id:=-1
  for i in b.allied_initial:
   if b.squads[i].kind==kind: id=i; break
  check(id>=0 and b.possession.enter(id),"possess "+kind)
  var u: Dictionary=b.squads[id]
  b.possession.set_process(false)
  if kind=="assault":
   Weapons.initialize(u)
   for i in 60:
    Weapons.tick(u,1.0/60)
    b.possession.fire()
   check(u.shots_fired>=13,"held SMG trigger fires continuously in possession")
   for i in 120: b.fx.step(0.05)
  if kind=="attack_plane":
   var start: Vector3=u.node.position
   for i in 600: b.Flight.step(b,u,1.0/60,-PI/2,0.25,1)
   check(u.alive and u.airspeed>200 and u.node.position.y>b.surface_height(u.node.position.x,u.node.position.z)+30,"aircraft accelerates, takes off and gains altitude")
   check(u.node.position.distance_to(start)>500,"aircraft responds to flight control")
  b.possession._update_camera(u)
  b.possession._process(0)
  b.paused=true
  for i in 16: b._update_soldier_lod()
  await screenshot(kind)
  check(b.possession.readout.text.contains(str(u.ammo)),"live ammunition readout "+kind)
  b.possession.leave()
  b.paused=false
 b.paused=true
 b.select_all_sectors()
 var camera: Camera3D=b.get_node("BattlefieldCamera")
 camera.position=Vector3(-1600,620,1600)
 camera.look_at(Vector3(-1400,250,300))
 b._update_soldier_lod()
 var frames: int=b.hud.get_node("UnitMarkers").draw_frames
 for i in 12:
  for u in b.squads:
   if u.allied and u.kind in b.Models.INFANTRY: u.node.position.x+=1
  b._sync_soldier_transforms()
  await get_tree().process_frame
 check(b.hud.get_node("UnitMarkers").draw_frames-frames>=10,"markers redraw on every moving frame, not at 5 Hz")
 await screenshot("march_markers")
 print("V7 RESULT passed=",passed," failed=",failed)
 b.queue_free()
 await get_tree().process_frame
 get_tree().quit(0 if failed==0 else 1)
