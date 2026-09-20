extends Control
## Camera-projected markers are updated after movement, independently of the roster.
var battle: Node3D
var bar_modes: Dictionary={}
var draw_frames:=0
var batch=preload("res://scripts/demo/marker_batch.gd").new()

func _ready() -> void:
 mouse_filter=Control.MOUSE_FILTER_IGNORE
 set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 process_priority=100

func _process(_dt: float) -> void:
 if is_visible_in_tree(): queue_redraw()

func _draw() -> void:
 if battle==null: return
 draw_frames+=1
 var camera:=get_viewport().get_camera_3d()
 if camera==null: return
 var screen_size:=get_viewport_rect().size
 batch.begin(battle.squads.size()*2)
 for id in battle.squads.size():
  var u: Dictionary=battle.squads[id]
  if not u.alive or not battle.is_visible_to_player(u) or u.get("possessed",false): continue
  var world: Vector3=u.node.position+Vector3.UP*(22 if u.kind in battle.Models.INFANTRY else 42)
  if camera.is_position_behind(world): continue
  var p:=camera.unproject_position(world)
  if not Rect2(Vector2(0,50),screen_size-Vector2(0,162)).has_point(p): continue
  var distance:=camera.global_position.distance_to(world)
  var show_bar: bool=bar_modes.get(id,distance<1000)
  # Hysteresis prevents dot/bar flickering near the distance boundary.
  if distance<900: show_bar=true
  elif distance>1150: show_bar=false
  bar_modes[id]=show_bar
  var color:=Color("65d7e6") if u.allied else Color("f68c77")
  if not show_bar:
   batch.rect(p,Vector2(4,4),color)
   continue
  batch.rect(p-Vector2(0,2.5),Vector2(38,5),Color(0.06,0.07,0.06,0.9))
  var width:=36*clampf(u.hp/u.max_hp,0,1)
  batch.rect(p+Vector2(-18+width*0.5,-2.5),Vector2(width,3),color)
  if u.heal_flash>0: draw_string(ThemeDB.fallback_font,p+Vector2(-8,-15),"+",HORIZONTAL_ALIGNMENT_LEFT,-1,24,Color("75ff9b"))
  if battle.selected.size()<=12 and battle._selection_lookup.has(id):
   draw_string(ThemeDB.fallback_font,p+Vector2(-20,-10),"%d %s"%[u.company+1,battle.SPECS[u.kind].name],HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color.WHITE)
 batch.draw_to(self)
