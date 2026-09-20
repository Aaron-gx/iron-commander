extends Node
var b: Node3D
var passed:=0
var failed:=0
func check(ok: bool,message: String) -> void:
 if ok: passed+=1
 else: failed+=1
 print(("PASS " if ok else "FAIL ")+message)
func click_button(button: Button) -> void:
 button.pressed.emit()
func _ready() -> void:
 b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
 add_child(b)
 b.paused=true
 b.set_process(false)
 await get_tree().process_frame
 b.task_groups.clear()
 b.groups_revision+=1
 b.selected.assign([0,1,2,3])
 var group: int=b.save_task_group("尖刀组")
 b.selected.clear()
 b.select_task_group(group)
 check(b.selected.size()==4,"saved custom team reselects four individuals")
 b.hud._rebuild_roster()
 check(b.hud._team_buttons.size()==1 and b.hud._team_buttons[0].text.begins_with("尖刀组"),"task roster includes saved team")
 b.hud.roster_page=1
 b.hud.expanded_companies[0]=true
 b.hud._rebuild_roster()
 check(b.hud._formation_status.size()>3,"company tab expands platoons and squads")
 b.hud.roster_page=0
 b.hud._rebuild_roster()
 b.squads[0].alive=false
 b._update_leaders()
 check(b.task_groups[0].leader==1,"fallen leader automatically replaced")
 b.select_task_group(0)
 check(b.selected.size()==3,"dead member excluded from team selection")
 b.squads[0].alive=true
 b.hud._select_roster_squad(0,0,0)
 check(b.selected.size()==8,"roster squad entry selects eight individuals")
 var leader: Dictionary=b.squads[1]
 var follower: Dictionary=b.squads[2]
 b.task_groups[0].active=true
 follower.node.position=leader.node.position+Vector3(-160,0,0)
 follower.path=PackedVector3Array()
 follower.manual_until=0
 b._update_leaders()
 check(follower.state=="跟随队长" and follower.has("pending_route"),"idle separated soldier queues leader-follow route")
 while not b.pending_routes.is_empty(): b._drain_routes()
 check(follower.path.size()>0,"queued leader-follow route becomes executable")
 follower.path=PackedVector3Array()
 follower.manual_until=b.elapsed+4
 b._update_leaders()
 check(follower.path.is_empty(),"leader respects recent manual order")
 var tank: Dictionary=b.squads[72]
 var infantry: Dictionary=b.squads[0]
 check(b.Ammo.armor_factor("rifle","tank")==0 and b.Ammo.armor_factor("mg","tank")==0,"small arms cannot damage heavy armor")
 check(b.Ammo.armor_factor("antitank","tank")>0 and b.Ammo.armor_factor("tank","tank")>0,"AT rocket and AP shell penetrate armor")
 var hp: float=tank.hp
 b.resolve_projectile({"building":-1,"target":72,"kind":"rifle","end":tank.node.position,"damage":9999.0})
 check(tank.hp==hp,"impact path enforces armor immunity")
 b.selected.assign([72])
 tank.node.position=Vector3(-820,b.surface_height(-820,430),430)
 b._ground_unit(tank,1)
 var camera:=get_viewport().get_camera_3d()
 camera.position=tank.node.position+Vector3(110,85,110)
 camera.look_at(tank.node.position+Vector3.UP*9)
 var screen:=camera.unproject_position(tank.node.to_global(Vector3(0,10,0)))
 check(b._pick_unit(screen,true)==72,"tank hull clickable on slope")
 camera.position=tank.node.position+Vector3(-110,80,-110)
 camera.look_at(tank.node.position+Vector3.UP*9)
 screen=camera.unproject_position(tank.node.to_global(Vector3(0,10,0)))
 check(b._pick_unit(screen,true)==72,"tank hull clickable from opposite slope angle")
 var found:=false
 for x in range(-2500,-600,100):
  var a:=Vector3(x,0,600)
  var c:=Vector3(x-60,0,600)
  if b.clear_walk_segment(a,c):
   infantry.node.position=a
   b.route(infantry,c)
   found=infantry.path.size()==1
   break
 check(found,"short unobstructed move uses one direct segment")
 var river_route: bool=b.route(infantry,Vector3(1350,0,0))
 var safe_segments:=true
 var previous: Vector3=infantry.node.position
 for point in infantry.path:
  if not b.clear_walk_segment(previous,point): safe_segments=false
  previous=point
 check(river_route and safe_segments,"every smoothed path segment remains navigable")
 b.selected.assign([0])
 b.set_stance("prone")
 b._ensure_detail(infantry)
 b._animate_stance(infantry,1)
 check(infantry.model.rotation.z< -1,"prone stance visible on model")
 b.set_stance("crouch")
 b._animate_stance(infantry,1)
 check(infantry.model.position.y<0,"crouch lowers body")
 b.hud.toggle_tablet()
 check(b.hud.tablet.visible and b.hud.tablet_text.text.contains("我军兵力") and b.hud.tablet_text.text.contains("敌军总兵力 未知"),"tablet opens with friendly counts and limited enemy intelligence")
 b.hud.toggle_tablet()
 await b.hud.tablet_tween.finished
 check(not b.hud.tablet.visible,"tablet closes without leaving battlefield")
 check(b.hud.get_node("CompactTop").size.y<=60,"top HUD is a compact horizontal bar")
 check(b.hud.get_node("CompactBottom").size.y<=120,"bottom HUD is compact")
 check(b.soundscape.voices.size()==12,"audio voice pool bounded to twelve")
 check(b.soundscape.streams.quiet_instrumental!=null,"instrumental loop loaded")
 b.soundscape.set_music(false)
 check(b.soundscape.music.stream_paused,"music toggle actually pauses music")
 var shapes:={}
 for kind in b.Ammo.TYPES:
  var model: Node3D=b.Ammo.create(kind)
  shapes[kind]=model.get_meta("ammo_kind")
  check(model.get_child_count()>0,"separate ammunition model "+kind)
  model.free()
  var saved: PackedScene=load("res://assets/models/ammunition/"+kind+".tscn")
  var loaded: Node3D=saved.instantiate()
  check(loaded.get_meta("ammo_kind")==kind,"saved ammo roundtrip "+kind)
  loaded.free()
  var document:=GLTFDocument.new()
  var gltf_state:=GLTFState.new()
  check(document.append_from_file("res://assets/models/ammunition/"+kind+".glb",gltf_state)==OK,"Blender GLB roundtrip "+kind)
 check(shapes.size()==15,"fifteen ammunition definitions")
 for i in 210: b.fx.launch("rifle",Vector3.ZERO,Vector3(500,0,0),0,-1,-1,true)
 check(b.fx.projectiles.size()<=192,"projectile count hard cap")
 check(b.fx.pending_impacts.size()==18,"overflow preserves pending gameplay hits")
 for i in 20: b.fx.impact("mortar",Vector3.ZERO)
 check(b.fx.particles.size()<=384,"effect count hard cap")
 b.fx.step(10)
 await get_tree().process_frame
 check(b.fx.projectiles.is_empty() and b.fx.particles.is_empty() and b.fx.pending_impacts.is_empty(),"finished projectile/effect resources released")
 print("COMMAND ACCEPTANCE %d passed / %d failed"%[passed,failed])
 b.queue_free()
 await get_tree().process_frame
 await get_tree().create_timer(0.1).timeout
 get_tree().quit(0 if failed==0 else 1)
