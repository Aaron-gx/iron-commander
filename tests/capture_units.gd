extends Node
## 逐件装备特写截图（验收用）：从 showcase 取同机位，每个模型一张 PNG。
const Models=preload("res://scripts/demo/unit_model_catalog.gd")
var show: Node3D
var list: Array=[]

func shot(name: String) -> void:
 await get_tree().process_frame
 await RenderingServer.frame_post_draw
 get_viewport().get_texture().get_image().save_png("res://build/shots/unit_"+name+".png")

func _ready() -> void:
 show=load("res://scenes/demo/arsenal_showcase.tscn").instantiate()
 add_child(show)
 show.automatic=false
 # 隐藏顶部 HUD 面板避免挡模型。
 for c in show.get_children():
  if c is CanvasLayer: c.visible=false
 var only: Array=Array(OS.get_cmdline_user_args())
 var ammo := "ammo" in only
 if ammo:
  show.toggle_ammunition()
 var keys: Array=Models.CATALOG.keys()
 if ammo: keys=show.keys
 for i in keys.size():
  var key: String=keys[i]
  if only.size()>0 and not key in only and not ammo: continue
  show.show_model(i)
  show.angle=0.9
  show.distance=(26.0 if ammo else 95.0) if not key in Models.INFANTRY else 40.0
  await get_tree().create_timer(0.35).timeout
  await shot(key)
  print("SHOT ",key)
 print("UNIT CAPTURES COMPLETE")
 get_tree().quit()
