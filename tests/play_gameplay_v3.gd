extends Node
var b: Node3D
var failures:=0
func verify(ok: bool,message: String) -> void:
 print(("PASS " if ok else "FAIL ")+message)
 if not ok: failures+=1
func mouse(p: Vector2,button: int,shift:=false) -> void:
 for down in [true,false]:
  var event:=InputEventMouseButton.new()
  event.position=p
  event.button_index=button
  event.pressed=down
  event.shift_pressed=shift
  get_viewport().push_input(event,true)
  await get_tree().process_frame
func button(text: String) -> Button:
 for node in b.hud.find_children("*","Button",true,false):
  if node.text.begins_with(text): return node
 return null
func press(text: String) -> void:
 var target:=button(text)
 verify(target!=null,"button exists: "+text)
 if target!=null: await mouse(target.get_global_rect().get_center(),MOUSE_BUTTON_LEFT)
func shot(name: String) -> void:
 await RenderingServer.frame_post_draw
 get_viewport().get_texture().get_image().save_png("res://build/shots/"+name+".png")
func _ready() -> void:
 b=load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
 add_child(b)
 b.paused=true
 await get_tree().create_timer(0.6).timeout
 var camera:=get_viewport().get_camera_3d()
 var center: Vector3=b.squads[0].node.position
 camera.position=center+Vector3(130,160,180)
 camera.look_at(center)
 await get_tree().process_frame
 b.selected.clear()
 for id in 4:
  await mouse(camera.unproject_position(b.squads[id].node.position+Vector3.UP*8),MOUSE_BUTTON_LEFT,id>0)
 verify(b.selected.size()==4,"mouse Shift selects four soldiers")
 b.hud.team_name.text="尖刀分队"
 await press("＋ 保存")
 verify(b.task_groups.size()==1,"mouse saves custom team")
 b.selected.clear()
 await press("尖刀分队")
 verify(b.selected.size()==4,"roster mouse click recalls whole team")
 await shot("command_team")
 var destination: Vector3=center+Vector3(-80,0,0)
 destination.y=b.surface_height(destination.x,destination.z)
 await mouse(camera.unproject_position(destination),MOUSE_BUTTON_RIGHT)
 verify(b.squads[0].path.size()>0,"right mouse issues movement")
 await press("警戒")
 verify(b.squads[0].hold and b.hud.guard_button.text.contains("✓"),"guard command visibly active")
 await press("态势平板")
 verify(b.hud.tablet.visible,"mouse opens tablet")
 await get_tree().create_timer(0.3).timeout
 await shot("command_tablet")
 await press("关闭")
 await get_tree().create_timer(0.25).timeout
 b.select_kind("artillery")
 b.save_task_group("远程炮兵群")
 b.select_kind("medic")
 b.save_task_group("医疗分队")
 b.hud._rebuild_roster()
 await get_tree().process_frame
 b.hud.multi_select.button_pressed=true
 b.selected.clear()
 await press("远程炮兵群")
 await press("医疗分队")
 verify(b.selected.size()>20,"artillery and medical groups selected together")
 await get_tree().process_frame
 b.hud.queue_redraw()
 await get_tree().process_frame
 await shot("gameplay_artillery")
 b.arm_support("bomber")
 b.execute_support(Vector3(500,0,-430))
 b.select_company(0)
 b.issue_order(Vector3(550,0,-430))
 b.paused=false
 await get_tree().create_timer(3).timeout
 b.set_process(false)
 var initial_memory:=Performance.get_monitor(Performance.MEMORY_STATIC)
 for i in 300:
  b._move_units(0.2)
  b._rebuild_unit_bins()
  b._combat_step(0.2)
  b.fx.step(0.2)
  b._step_support(0.2)
  b._update_objectives(0.2)
  b.elapsed+=0.2
  b._enemy_orders()
  if i%8==0: b._update_leaders()
  if i%20==0:
   b._update_hud()
   b.hud.queue_redraw()
   await get_tree().process_frame
 var memory_output: Array=[]
 OS.execute("powershell.exe",["-NoProfile","-Command","Get-Process -Id %d | Select-Object WorkingSet64,PrivateMemorySize64,PeakWorkingSet64 | ConvertTo-Json"%OS.get_process_id()],memory_output)
 print("PROCESS MEMORY ",memory_output)
 print("PLAYTEST simulated_seconds=60 kills=",b.kills," losses=",b.losses," shots=",b.fx.serial," static_start_mb=",initial_memory/1048576," static_end_mb=",Performance.get_monitor(Performance.MEMORY_STATIC)/1048576)
 verify(b.fx.serial>0,"live combat produced projectiles")
 verify(b.fx.projectiles.size()<=192 and b.fx.particles.size()<=384,"live combat effect pools bounded")
 await shot("command_combat")
 b.queue_free()
 await get_tree().process_frame
 var show=load("res://scenes/demo/arsenal_showcase.tscn").instantiate()
 add_child(show)
 show.toggle_ammunition()
 for i in show.keys.size():
  show.show_model(i)
  show.fire_preview()
  show.preview_fx.step(4)
  await get_tree().process_frame
 show.overview()
 await shot("command_ammunition")
 print("INPUT PLAYTEST failures=",failures)
 get_tree().quit(0 if failures==0 else 1)
