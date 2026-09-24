extends Node3D
const Models=preload("res://scripts/demo/unit_model_catalog.gd")
const Ammo=preload("res://scripts/demo/ammunition_catalog.gd")
const FX=preload("res://scripts/demo/battle_effects_3d.gd")
var current_model: Node3D
var camera: Camera3D
var title: Label
var selector: OptionButton
var angle:=0.6
var distance:=135.0
var automatic:=true
var preview_fx: Node3D
var displayed: Array[Node3D]=[]
var keys: Array=Models.CATALOG.keys()
var ammo_mode:=false

func _ready() -> void:
 var world:=WorldEnvironment.new()
 var env:=Environment.new()
 env.background_mode=Environment.BG_COLOR
 env.background_color=Color("242e37")
 env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
 env.ambient_light_color=Color("b4c5d0")
 env.ambient_light_energy=0.65
 world.environment=env
 add_child(world)
 var sun:=DirectionalLight3D.new()
 sun.rotation_degrees=Vector3(-45,-35,0)
 sun.light_energy=1.15
 sun.shadow_enabled=true
 add_child(sun)
 Models.cylinder(self,"Turntable",Vector3(0,-2,0),95,4,"dark")
 camera=Camera3D.new()
 camera.far=5000
 add_child(camera)
 camera.current=true
 preview_fx=FX.new()
 add_child(preview_fx)
 var layer:=CanvasLayer.new()
 add_child(layer)
 var panel:=PanelContainer.new()
 panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
 layer.add_child(panel)
 var box:=VBoxContainer.new()
 panel.add_child(box)
 title=Label.new()
 title.add_theme_font_size_override("font_size",26)
 box.add_child(title)
 var row:=HBoxContainer.new()
 box.add_child(row)
 selector=OptionButton.new()
 for key in keys: selector.add_item(Models.CATALOG[key])
 selector.item_selected.connect(show_model)
 row.add_child(selector)
 _button(row,"上一件",func(): show_model(posmod(selector.selected-1,keys.size())))
 _button(row,"下一件",func(): show_model((selector.selected+1)%keys.size()))
 _button(row,"旋转 / 停止",func(): automatic=not automatic)
 _button(row,"武器开火演示",fire_preview)
 _button(row,"全部模型总览",overview)
 _button(row,"弹药 / 装备",toggle_ammunition)
 _button(row,"返回战场",_back_to_battlefield)
 var help:=Label.new()
 help.text="滚轮缩放 · 左右方向键旋转 · 上方菜单逐项验收 · 原生三维模型（已导出通用三维格式）"
 help.add_theme_font_size_override("font_size",17)
 box.add_child(help)
 show_model(0)

func _button(parent: Control,text: String,action: Callable) -> void:
 var b:=Button.new()
 b.text=text
 b.add_theme_font_size_override("font_size",18)
 b.pressed.connect(action)
 parent.add_child(b)

func show_model(index: int) -> void:
 for node in displayed: node.queue_free()
 displayed.clear()
 if is_instance_valid(current_model): current_model.queue_free()
 var key: String=keys[index]
 current_model=Ammo.create(key) if ammo_mode else Models.create(key)
 add_child(current_model)
 selector.select(index)
 title.text="装备模型验收  %02d / %d  ·  %s" % [index+1,keys.size(),(Ammo.TYPES[key].name if ammo_mode else Models.CATALOG[key])]
 camera.projection=Camera3D.PROJECTION_PERSPECTIVE
 distance=25 if ammo_mode else 32 if key in Models.INFANTRY else 145
 angle=0.6
 automatic=true

func fire_preview() -> void:
 var kind: String=keys[selector.selected]
 if kind in ["light_tank","heavy_tank"]: kind="tank"
 if kind=="mortar_gun": kind="mortar"
 if kind not in ["rifle","mg","antitank","mortar","sniper","assault","engineer","tank","howitzer","spg","mlrs","aa","fighter","attack_plane","bomber"]:
  title.text="%s · 无主动武器，展示专用装备模型" % Models.CATALOG[keys[selector.selected]]
  return
 var start:=Vector3(10,12,0)
 if current_model.has_node("TankRig"):
  var tank=current_model.get_node("TankRig")
  tank.aim_at(Vector3(120,0,0))
  start=tank.get_muzzle_world_position()
 elif current_model.has_node("Torso/Weapon/Muzzle"):
  start=current_model.get_node("Torso/Weapon/Muzzle").global_position
 preview_fx.launch(kind,start,Vector3(85,0,0),0,-1,-1,true)
 distance=maxf(distance,150)

func overview() -> void:
 if is_instance_valid(current_model): current_model.queue_free()
 for node in displayed: node.queue_free()
 displayed.clear()
 automatic=false
 for i in keys.size():
  var model:=Ammo.create(keys[i]) if ammo_mode else Models.create(keys[i])
  add_child(model)
  var base:=Vector3((i%7-3)*140,0,(i/7-2)*130)
  model.position=base
  if ammo_mode: model.scale=Vector3.ONE*(65.0/float(Ammo.TYPES[keys[i]].length))
  elif keys[i] in Models.INFANTRY: model.scale=Vector3.ONE*2.6
  displayed.append(model)
  var label:=Label3D.new()
  label.text=Ammo.TYPES[keys[i]].name if ammo_mode else Models.CATALOG[keys[i]]
  label.position=base+Vector3(0,0,45)
  label.font_size=38
  label.pixel_size=0.35
  label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
  add_child(label)
  displayed.append(label)
 camera.projection=Camera3D.PROJECTION_ORTHOGONAL
 camera.size=1080
 camera.position=Vector3(200,1000,900)
 camera.look_at(Vector3.ZERO)
 title.text=("弹药库 · %d 类独立模型 · 展示大小已统一（非实物比例）" if ammo_mode else "参考图装备库 · %d 类独立模型 · 步兵 / 装甲 / 火炮 / 空军 / 支援 / 工事") % keys.size()

func _process(delta: float) -> void:
 preview_fx.step(delta)
 if not displayed.is_empty(): return
 if automatic: angle+=delta*0.25
 if Input.is_key_pressed(KEY_LEFT): angle-=delta
 if Input.is_key_pressed(KEY_RIGHT): angle+=delta
 camera.position=Vector3(cos(angle)*distance,distance*0.45,sin(angle)*distance)
 camera.look_at(Vector3.ZERO if ammo_mode else Vector3(0,10,0))
 if is_instance_valid(current_model):
  var rotor: Node3D=current_model.get_node_or_null("Rotor")
  if rotor: rotor.rotate_y(delta*18)

func _unhandled_input(event: InputEvent) -> void:
 if event is InputEventMouseButton and event.pressed:
  if event.button_index==MOUSE_BUTTON_WHEEL_UP: distance=maxf(25,distance-8)
  if event.button_index==MOUSE_BUTTON_WHEEL_DOWN: distance=minf(500,distance+8)
 if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
  _back_to_battlefield()

# 回战场同样要走分帧构建：直接 change_scene_to_file 会在这里再来一次十几秒的冻结。
func _back_to_battlefield() -> void:
 var loading:=get_node_or_null("/root/Loading")
 if loading!=null:
  await loading.goto_scene("res://scenes/demo/grand_battlefield_3d.tscn")
 else:
  get_tree().change_scene_to_file("res://scenes/demo/grand_battlefield_3d.tscn")


func toggle_ammunition() -> void:
 ammo_mode=not ammo_mode
 keys=Ammo.TYPES.keys() if ammo_mode else Models.CATALOG.keys()
 selector.clear()
 for key in keys: selector.add_item(Ammo.TYPES[key].name if ammo_mode else Models.CATALOG[key])
 show_model(0)
