extends RefCounted
const Sculpt=preload("res://scripts/demo/sculpted_meshes.gd")
## Shared, reusable 3D models. +X forward, feet/tires on Y=0.
const CATALOG := {
 "rifle":"步枪兵", "mg":"机枪手", "antitank":"反坦克兵", "mortar":"迫击炮手", "sniper":"狙击手", "engineer":"工兵", "medic":"医疗兵", "radio":"通信兵", "assault":"特种突击兵",
 "light_tank":"轻型坦克", "tank":"中型坦克", "heavy_tank":"重型坦克", "apc":"装甲运兵车", "recon":"侦察车",
 "mortar_gun":"迫击炮", "howitzer":"榴弹炮", "spg":"自行火炮", "mlrs":"火箭炮", "aa":"防空炮",
 "uav":"侦察机", "fighter":"战斗机", "attack_plane":"攻击机", "bomber":"轰炸机", "helicopter":"运输直升机",
 "supply":"补给车", "command":"指挥车", "repair":"野战维修车", "fuel":"油罐车",
 "sandbags":"沙袋掩体", "trench":"壕沟", "bunker":"地堡", "mines":"雷场", "wire":"铁丝网", "hedgehog":"反坦克障碍"
}
const INFANTRY := ["rifle","mg","antitank","mortar","sniper","engineer","medic","radio","assault"]
static var mats := {}
static var mesh_cache := {}
static var packed_cache := {}
static var camouflage: ImageTexture

static func material(key: String) -> StandardMaterial3D:
 if mats.has(key): return mats[key]
 var colors := {"cloth":"62664a","armor":"485640","camo":"8b8760","dark":"242c28","metal":"424c4d","rubber":"1c2220","skin":"b99a76","glass":"477b87","red":"ab4940","blue":"5797b5","white":"d5d5bd","brass":"ac8e40","wood":"67563f","sand":"9b8d66","concrete":"727a70","fire":"ffb74c"}
 var m := StandardMaterial3D.new()
 m.albedo_color = Color(colors.get(key,"62664a"))
 m.roughness = 0.86
 if key in ["cloth","armor","camo"]:
  if camouflage==null:
   var image:=Image.create(128,128,false,Image.FORMAT_RGB8)
   var noise:=FastNoiseLite.new()
   noise.seed=913
   noise.frequency=0.055
   for y in 128:
    for x in 128:
     var v:=noise.get_noise_2d(x,y)
     image.set_pixel(x,y,Color("333e2e") if v< -0.18 else Color("8c8558") if v>0.17 else Color("5b6441"))
   image.generate_mipmaps()
   camouflage=ImageTexture.create_from_image(image)
  m.albedo_color=Color(0.85,0.89,0.79) if key=="cloth" else Color.WHITE
  m.albedo_texture=camouflage
  m.uv1_triplanar=true
  m.uv1_scale=Vector3.ONE*(0.2 if key=="cloth" else 0.04)
 if key == "metal": m.metallic = 0.55
 if key == "glass": m.roughness = 0.23
 if key == "fire":
  m.emission_enabled = true
  m.emission = Color("ffb642")
  m.emission_energy_multiplier = 3
 mats[key] = m
 return m

static func box(parent: Node3D, name: String, p: Vector3, size: Vector3, mat: String) -> MeshInstance3D:
 var key := "box" + str(size)
 if not mesh_cache.has(key):
  var bevel_builder=load("res://scripts/demo/tank_model_3d.gd").new()
  mesh_cache[key]=bevel_builder._beveled_box(size)
  bevel_builder.free()
 return part(parent,name,p,mesh_cache[key],mat)

static func cylinder(parent: Node3D, name: String, p: Vector3, radius: float, height: float, mat: String, top := -1.0) -> MeshInstance3D:
 var key := "cyl%s/%s/%s" % [radius,height,top]
 if not mesh_cache.has(key):
  var mesh := CylinderMesh.new()
  mesh.bottom_radius = radius
  mesh.top_radius = radius if top < 0 else top
  mesh.height = height
  mesh.radial_segments = 12
  mesh_cache[key] = mesh
 return part(parent,name,p,mesh_cache[key],mat)

static func sphere(parent: Node3D,name: String,p: Vector3,size: Vector3,mat: String) -> MeshInstance3D:
 var key := "sphere"
 if not mesh_cache.has(key):
  var mesh := SphereMesh.new()
  mesh.radius = 1
  mesh.height = 2
  mesh.radial_segments = 20
  mesh.rings = 10
  mesh_cache[key] = mesh
 var node := part(parent,name,p,mesh_cache[key],mat)
 node.scale = size
 return node

static func part(parent: Node3D,name: String,p: Vector3,mesh: Mesh,mat: String) -> MeshInstance3D:
 var node := MeshInstance3D.new()
 node.name = name
 node.mesh = mesh
 node.position = p
 node.material_override = material(mat)
 parent.add_child(node)
 return node

static func pivot(parent: Node3D,name: String,p: Vector3) -> Node3D:
 var node := Node3D.new()
 node.name = name
 node.position = p
 parent.add_child(node)
 return node

static func rod(parent: Node3D,name: String,a: Vector3,b: Vector3,radius: float,mat: String) -> Node3D:
 var node := cylinder(parent,name,(a+b)*0.5,radius,a.distance_to(b),mat)
 node.quaternion = Quaternion(Vector3.UP,(b-a).normalized())
 return node

static func create(kind: String, allied := true) -> Node3D:
 if kind in INFANTRY:
  var person:=Node3D.new()
  person.name=kind
  person.set_meta("catalog_kind",kind)
  _soldier(person,kind,allied)
  return person
 var key := kind + str(allied)
 if packed_cache.has(key): return packed_cache[key].instantiate()
 var root := Node3D.new()
 root.name = kind
 root.set_meta("catalog_kind",kind)
 if kind in INFANTRY: _soldier(root,kind,allied)
 elif kind in ["light_tank","tank","heavy_tank"]: _tank(root,kind,allied)
 elif kind in ["uav","fighter","attack_plane","bomber","helicopter"]: _aircraft(root,kind)
 elif kind in ["sandbags","trench","bunker","mines","wire","hedgehog"]: _fort(root,kind)
 elif kind == "mortar_gun": _mortar(root)
 elif kind == "howitzer": _howitzer(root)
 else: _vehicle(root,kind,allied)
 _owners(root,root)
 var packed := PackedScene.new()
 packed.pack(root)
 packed_cache[key] = packed
 root.free()
 return packed.instantiate()

static func _owners(node: Node,root: Node) -> void:
 for child in node.get_children():
  child.owner = root
  _owners(child,root)

static func weapon(kind: String) -> Node3D:
 var root := Node3D.new()
 root.name = "Weapon"
 if kind == "antitank":
  rod(root,"LauncherTube",Vector3(-4,0,0),Vector3(8,0,0),0.95,"armor")
  cylinder(root,"Warhead",Vector3(9,0,0),1.4,3,"camo",0.15).rotation.z = -PI/2
  box(root,"Sight",Vector3(1,1.3,0),Vector3(2,0.8,0.6),"dark")
 elif kind == "engineer":
  rod(root,"DetectorStem",Vector3.ZERO,Vector3(6,-6,0),0.2,"metal")
  cylinder(root,"DetectorCoil",Vector3(7,-6,0),2.5,0.4,"dark")
  box(root,"ChargeSatchel",Vector3(-2,-1,2),Vector3(3,3,2),"camo")
 else:
  var length := 15.0 if kind == "sniper" else 12.0 if kind == "mg" else 7.5 if kind=="assault" else 10.0
  part(root,"ProfiledStock",Vector3.ZERO,Sculpt.extrude(PackedVector2Array([Vector2(-5,-1),Vector2(-5,0.8),Vector2(-3,0.8),Vector2(-1.8,0.45),Vector2(-1.8,-0.25),Vector2(-3.6,-0.45),Vector2(-4,-1)]),0.8),"dark")
  part(root,"MachinedReceiver",Vector3.ZERO,Sculpt.extrude(PackedVector2Array([Vector2(-2,-0.55),Vector2(-2,0.5),Vector2(-1.6,0.75),Vector2(1.8,0.75),Vector2(2.3,0.35),Vector2(2,-0.55)]),0.85),"metal")
  box(root,"Handguard",Vector3(3.0,0.08,0),Vector3(2.4,0.95,0.85),"dark")
  for i in 9: box(root,"RailTooth",Vector3(-1.4+i*0.55,0.85,0),Vector3(0.22,0.18,0.95),"metal")
  for i in 5:
   for side in [-1,1]: box(root,"CoolingSlot",Vector3(2.2+i*0.4,0.12,side*0.44),Vector3(0.24,0.28,0.02),"rubber")
  box(root,"EjectionPort",Vector3(0.2,0.2,0.44),Vector3(1.3,0.35,0.03),"rubber")
  rod(root,"ChargingHandle",Vector3(-0.8,0.35,0),Vector3(-0.8,0.35,0.85),0.12,"metal")
  rod(root,"Barrel",Vector3(2,0.1,0),Vector3(length-4,0.1,0),0.24 if kind != "mg" else 0.38,"metal")
  part(root,"Magazine",Vector3.ZERO,Sculpt.extrude(PackedVector2Array([Vector2(0.2,-0.4),Vector2(1.25,-0.4),Vector2(1.35,-1.4),Vector2(1.8,-2.4),Vector2(0.8,-2.6),Vector2(0.35,-1.5)]),0.6),"dark")
  for side in [-1,1]:
   rod(root,"TriggerGuard",Vector3(-1.4,-0.6,side*0.3),Vector3(-1.2,-1.35,side*0.3),0.09,"metal")
   rod(root,"TriggerGuardBase",Vector3(-1.2,-1.35,side*0.3),Vector3(0,-1.35,side*0.3),0.09,"metal")
  rod(root,"Trigger",Vector3(-0.7,-0.5,0),Vector3(-0.45,-1.1,0),0.1,"metal")
  box(root,"PistolGrip",Vector3(-1,-1,0),Vector3(0.6,1.7,0.7),"dark").rotation.z = 0.25
  box(root,"FrontSight",Vector3(length-4,0.65,0),Vector3(0.5,1,0.5),"dark")
  var brake:=cylinder(root,"MuzzleBrake",Vector3(length-3.65,0.1,0),0.35,0.7,"metal")
  brake.rotation.z=-PI/2
  var bore:=cylinder(root,"BarrelBore",Vector3(length-3.28,0.1,0),0.2,0.02,"rubber")
  bore.rotation.z=-PI/2
  if kind=="sniper":
   rod(root,"Scope",Vector3(-1,1.3,0),Vector3(3,1.3,0),0.5,"dark")
   sphere(root,"ScopeLens",Vector3(3,1.3,0),Vector3(0.1,0.35,0.35),"glass")
  if kind=="assault":
   for side in [-1,1]: box(root,"ReflexSightFrame",Vector3(0.5,1.25,side*0.45),Vector3(0.3,0.8,0.12),"metal")
   box(root,"ReflexSightTop",Vector3(0.5,1.68,0),Vector3(0.3,0.12,1.0),"metal")
  if kind == "mg":
   box(root,"AmmoBox",Vector3(0,-1.4,1.4),Vector3(2.5,3,2),"armor")
   for side in [-1,1]: rod(root,"Bipod",Vector3(5,0,0),Vector3(6,-4,side*2),0.2,"metal")
 var muzzle := Marker3D.new()
 muzzle.name = "Muzzle"
 muzzle.position = Vector3(10 if kind == "antitank" else 11 if kind == "sniper" else 8 if kind == "mg" else 5,0,0)
 root.add_child(muzzle)
 return root

static func _soldier(root: Node3D,kind: String,allied: bool) -> void:
 _preview_soldier(root,kind,allied)

static func _preview_soldier(root: Node3D,kind: String,allied: bool) -> void:
 root.set_script(load("res://scripts/demo/imported_soldier.gd"))
 var visual: Node3D=load("res://assets/models/preview_soldier/Soldier.glb").instantiate()
 visual.name="HumanRig"
 visual.scale=Vector3.ONE*9.5
 visual.rotation.y=-PI/2
 root.add_child(visual)
 var torso:=pivot(root,"Torso",Vector3(0,8.1,0))
 var gun:=weapon(kind)
 torso.add_child(gun)
 gun.position=Vector3(4,3.9,1.4)
 gun.scale=Vector3.ONE*0.8
 # Team armband remains a separate removable identification item.
 box(torso,"Identification",Vector3(0,3.5,-2.7),Vector3(1.2,0.65,0.2),"blue" if allied else "red")
 if kind=="mortar":
  var mortar:=Node3D.new()
  mortar.name="Mortar"
  root.add_child(mortar)
  _mortar(mortar)
  mortar.scale=Vector3.ONE*0.4
  mortar.position=Vector3(8,0,0)

static func _legacy_soldier(root: Node3D,kind: String,allied: bool) -> void:
 var torso := pivot(root,"Torso",Vector3(0,8.1,0))
 part(torso,"TailoredJacket",Vector3.ZERO,Sculpt.loft([Vector4(-0.8,0.1,0.1,0),Vector4(-0.5,1.35,1.8,0),Vector4(0.4,1.5,1.85,0),Vector4(2,1.65,2.1,0),Vector4(3.6,1.5,2.25,0),Vector4(4.6,1.15,1.9,0),Vector4(5.0,0.5,0.8,0),Vector4(5.1,0.1,0.1,0)],20,0.055),"cloth")
 box(torso,"Vest",Vector3(1.1,2.4,0),Vector3(1.2,4.0,4.0),"armor")
 for y in [1.5,2.5,3.5]:
  for z in [-1.2,0,1.2]: box(torso,"MolleWebbing",Vector3(1.78,y,z),Vector3(0.15,0.2,0.95),"camo")
 box(torso,"Backpack",Vector3(-1.9,2.2,0),Vector3(2.0,4.6,3.6),"camo")
 for z in [-1.3,0,1.3]: box(torso,"AmmoPouch",Vector3(2,1,z),Vector3(1.0,1.7,1),"camo")
 box(torso,"Belt",Vector3(0,-0.2,0),Vector3(3.5,0.7,4.8),"dark")
 var head := pivot(torso,"Head",Vector3(0,6,0))
 part(head,"SculptedFace",Vector3.ZERO,Sculpt.loft([Vector4(-1.45,0.12,0.18,0.25),Vector4(-1.15,0.65,0.75,0.2),Vector4(-0.65,0.85,0.95,0.15),Vector4(0,1.0,1.12,0),Vector4(0.6,1.05,1.12,0),Vector4(1.2,0.86,0.95,-0.1),Vector4(1.55,0.05,0.05,-0.1)],24),"skin")
 sphere(head,"Helmet",Vector3(-0.1,0.9,0),Vector3(1.40,0.95,1.50),"armor")
 for side in [-1,1]:
  box(head,"HelmetRail",Vector3(0,0.85,side*1.75),Vector3(1.7,0.4,0.35),"dark")
  sphere(head,"EarProtection",Vector3(-0.1,-0.1,side*1.55),Vector3(0.65,0.9,0.35),"dark")
 box(head,"HelmetMount",Vector3(1.5,1.4,0),Vector3(0.45,0.65,0.65),"metal")
 sphere(head,"Nose",Vector3(1.38,0,0),Vector3(0.35,0.4,0.3),"skin")
 for eye_side in [-1,1]:
  sphere(head,"Eye",Vector3(1.06,0.27,eye_side*0.48),Vector3(0.12,0.10,0.16),"dark")
  rod(head,"Brow",Vector3(1.03,0.47,eye_side*0.3),Vector3(1.03,0.47,eye_side*0.68),0.08,"dark")
 sphere(head,"Jaw",Vector3(0.16,-0.78,0),Vector3(0.84,0.62,0.95),"skin")
 rod(head,"Lips",Vector3(1.13,-0.53,-0.28),Vector3(1.13,-0.53,0.28),0.065,"skin")
 box(head,"ChinStrap",Vector3(0.4,-0.9,0),Vector3(0.4,0.5,2.8),"dark")
 for side in [-1,1]:
  var leg := pivot(root,"LegL" if side<0 else "LegR",Vector3(0,7.5,side*1.15))
  part(leg,"TrouserThigh",Vector3.ZERO,Sculpt.loft([Vector4(-3.5,0.64,0.68,0.15),Vector4(-2.8,0.78,0.8,0),Vector4(-1.5,0.93,0.98,0),Vector4(-0.2,0.95,1.04,0),Vector4(0.5,0.4,0.5,0)],16,0.08),"cloth")
  var knee:=pivot(leg,"Knee",Vector3(0,-3.4,0))
  part(knee,"TrouserCalf",Vector3.ZERO,Sculpt.loft([Vector4(-3,0.45,0.56,0),Vector4(-2.4,0.58,0.65,-0.05),Vector4(-1.3,0.7,0.79,-0.08),Vector4(0.2,0.64,0.7,0.15)],16,0.08),"cloth")
  box(knee,"Kneepad",Vector3(0.65,0,0),Vector3(0.6,1.3,1.3),"armor")
  box(knee,"Boot",Vector3(0.5,-3.3,0),Vector3(2.3,1.15,1.55),"dark")
  var arm:=pivot(torso,"ArmL" if side<0 else "ArmR",Vector3(0,3.8,side*2.3))
  rod(arm,"UpperArm",Vector3.ZERO,Vector3(1.5,-3.3,side*0.5),0.65,"cloth")
  rod(arm,"Forearm",Vector3(1.5,-3.3,side*0.5),Vector3(4,-2.2,-side*1.5),0.55,"cloth")
  sphere(arm,"Glove",Vector3(4,-2.2,-side*1.5),Vector3(0.55,0.55,0.55),"dark")
 box(torso,"TeamPatch",Vector3(0,3.7,-2.8),Vector3(1.4,1.2,0.2),"blue" if allied else "red")
 var gun := weapon(kind)
 torso.add_child(gun)
 gun.position = Vector3(3,1.9,0)
 if kind == "mortar":
  var support := pivot(root,"Mortar",Vector3(7,0,3))
  _mortar(support)
  support.scale = Vector3.ONE * 0.40
 if kind == "medic":
  box(torso,"MedicalPack",Vector3(-3,2.5,0),Vector3(0.5,3.8,3.4),"white")
  box(torso,"CrossV",Vector3(-3.3,2.5,0),Vector3(0.2,2.6,0.7),"red")
  box(torso,"CrossH",Vector3(-3.35,2.5,0),Vector3(0.2,0.7,2.6),"red")
 if kind == "radio":
  rod(torso,"RadioAntenna",Vector3(-2,3,1),Vector3(-2,14,1),0.12,"metal")
  box(torso,"Radio",Vector3(-2.8,3.1,0),Vector3(1,4,3.4),"armor")
 if kind == "sniper":
  for i in 18:
   var leaf := box(torso,"Ghillie",Vector3(-1+sin(i*2.4)*2,1+i%5,cos(i*1.7)*2.8),Vector3(0.4,2.8,1.4),"camo")
   leaf.rotation.x = i*0.6
 if kind == "assault": box(head,"NightOptics",Vector3(1.8,1.3,0),Vector3(1.1,0.8,2.3),"metal")

static func _tank(root: Node3D,kind: String,allied: bool) -> void:
 var source = load("res://scripts/demo/tank_model_3d.gd").create(allied)
 source.name = "TankRig"
 root.add_child(source)
 source.position.y = 1.6
 if kind == "light_tank": source.scale = Vector3(0.8,0.85,0.8)
 if kind == "heavy_tank":
  source.scale = Vector3(1.15,1.1,1.18)
  for side in [-1,1]:
   for i in 6: box(root,"HeavySkirt",Vector3(-20+i*8,15,side*29),Vector3(7.5,11,2.5),"armor")

static func _wheels(root: Node3D,axles: int,width: float,length: float) -> void:
 for side in [-1,1]:
  for i in axles:
   var x := -length*0.35 + i*length*0.70/maxi(1,axles-1)
   cylinder(root,"Wheel",Vector3(x,5.5,side*width),5.5,3.8,"rubber").rotation.x = PI/2
   cylinder(root,"WheelHub",Vector3(x,5.5,side*(width+2)),2.8,0.5,"metal").rotation.x = PI/2

static func _vehicle(root: Node3D,kind: String,allied: bool) -> void:
 var truck := kind in ["supply","repair","fuel","mlrs"]
 var length := 62.0 if truck else 48.0
 _wheels(root,3 if truck else 4 if kind=="apc" else 2,13,length)
 box(root,"Chassis",Vector3(0,9,0),Vector3(length,5,25),"dark")
 if truck:
  box(root,"FrontGrille",Vector3(36,13,0),Vector3(0.5,6,15),"dark")
  for i in 7: box(root,"GrilleSlat",Vector3(36.4,13,(i-3)*2),Vector3(0.3,6,0.5),"metal")
  box(root,"Cab",Vector3(20,19,0),Vector3(17,21,25),"armor")
  box(root,"Windscreen",Vector3(28.6,23,0),Vector3(0.6,8,20),"glass")
  box(root,"Hood",Vector3(31,13,0),Vector3(9,8,23),"armor")
  for side in [-1,1]: box(root,"Door",Vector3(19,19,side*12.8),Vector3(13,15,0.5),"camo")
 else:
  box(root,"ArmoredHull",Vector3(0,16,0),Vector3(48,17,25),"armor")
  for i in 7: box(root,"EngineGrille",Vector3(-16+i*2,25,0),Vector3(1,0.7,16),"dark")
  cylinder(root,"Hatch",Vector3(-5,25,0),5,1.2,"metal")
  for side in [-1,1]:
   for i in 5: box(root,"HullBolt",Vector3(-20+i*9,20,side*13.5),Vector3(0.8,0.8,0.4),"metal")
  box(root,"FrontGlacis",Vector3(23,17,0),Vector3(5,15,25),"camo").rotation.z = 0.3
  for side in [-1,1]:
   box(root,"Window",Vector3(14,24,side*12.8),Vector3(8,5,0.5),"glass")
   for i in 4: box(root,"SidePanel",Vector3(-17+i*10,16,side*13.2),Vector3(8,7,0.6),"camo")
 for side in [-1,1]: box(root,"Headlight",Vector3(length*0.5+1,12,side*8),Vector3(1,3,4),"white")
 box(root,"TeamMark",Vector3(8,15,-14),Vector3(5,5,0.3),"blue" if allied else "red")
 match kind:
  "supply":
   box(root,"CargoBed",Vector3(-12,14,0),Vector3(40,4,26),"armor")
   box(root,"Canvas",Vector3(-12,25,0),Vector3(39,20,25),"cloth")
   for i in 5: box(root,"CanvasStrap",Vector3(-28+i*8,25,0),Vector3(0.6,21,26),"camo")
  "fuel": cylinder(root,"FuelTank",Vector3(-12,23,0),12,38,"camo").rotation.z = PI/2
  "repair":
   rod(root,"Crane",Vector3(-15,20,0),Vector3(-5,49,0),2,"camo")
   rod(root,"CraneArm",Vector3(-5,49,0),Vector3(-35,49,0),1.7,"camo")
   rod(root,"Cable",Vector3(-35,49,0),Vector3(-35,29,0),0.3,"metal")
   box(root,"ToolChest",Vector3(-8,17,0),Vector3(30,10,24),"armor")
  "command":
   box(root,"CommandCabin",Vector3(-8,29,0),Vector3(25,12,22),"armor")
   for z in [-8,8]: rod(root,"Antenna",Vector3(-16,32,z),Vector3(-16,65,z),0.35,"metal")
   sphere(root,"SatelliteDish",Vector3(2,38,0),Vector3(6,1.5,6),"camo").rotation.z = 0.5
  "mlrs":
   var rack := pivot(root,"RocketRack",Vector3(-15,25,0))
   rack.rotation.z = 0.40
   for y in 3:
    for z in 5: rod(rack,"RocketTube",Vector3(-15,y*4,(z-2)*4),Vector3(15,y*4,(z-2)*4),1.7,"armor")
  "aa":
   var turret := pivot(root,"Turret",Vector3(-5,28,0))
   box(turret,"GunHousing",Vector3.ZERO,Vector3(18,10,20),"armor")
   for z in [-7,-3,3,7]: rod(turret,"AABarrel",Vector3(4,0,z),Vector3(30,32,z),0.9,"metal")
  "spg":
   box(root,"ArtilleryTurret",Vector3(-7,31,0),Vector3(28,22,26),"armor")
   rod(root,"HowitzerBarrel",Vector3(2,36,0),Vector3(58,55,0),2,"metal")
   for side in [-1,1]: box(root,"TrackSkirt",Vector3(0,9,side*15),Vector3(50,13,3),"armor")
  _:
   cylinder(root,"Turret",Vector3(-3,28,0),8,6,"armor")
   rod(root,"Autocannon",Vector3(0,31,0),Vector3(22,31,0),0.7,"metal")

static func _mortar(root: Node3D) -> void:
 cylinder(root,"Baseplate",Vector3(0,1,0),8,2,"armor")
 rod(root,"MortarTube",Vector3(0,2,0),Vector3(9,26,0),1.5,"metal")
 for side in [-1,1]: rod(root,"Bipod",Vector3(6,16,0),Vector3(11,0,side*7),0.7,"armor")
 box(root,"AmmoCrate",Vector3(-10,3,9),Vector3(9,6,6),"wood")

static func _howitzer(root: Node3D) -> void:
 for side in [-1,1]:
  cylinder(root,"Wheel",Vector3(0,8,side*13),8,4,"rubber").rotation.x=PI/2
  rod(root,"SplitTrail",Vector3(0,5,side*8),Vector3(-32,1,side*19),1.6,"armor")
 box(root,"GunShield",Vector3(3,20,0),Vector3(3,24,30),"armor")
 rod(root,"Barrel",Vector3(-4,21,0),Vector3(45,35,0),2.1,"metal")
 rod(root,"RecoilCylinder",Vector3(0,17,0),Vector3(22,23,0),2.8,"armor")

static func _aircraft(root: Node3D,kind: String) -> void:
 if kind == "helicopter":
  sphere(root,"Fuselage",Vector3(0,15,0),Vector3(23,10,10),"armor")
  sphere(root,"Cockpit",Vector3(16,16,0),Vector3(9,7,8.5),"glass")
  rod(root,"TailBoom",Vector3(-18,16,0),Vector3(-52,21,0),3,"armor")
  var rotor := pivot(root,"Rotor",Vector3(-2,29,0))
  box(rotor,"RotorA",Vector3.ZERO,Vector3(90,1,3),"dark")
  box(rotor,"RotorB",Vector3.ZERO,Vector3(3,1,90),"dark")
  box(root,"TailRotor",Vector3(-52,22,-3),Vector3(2,18,1),"dark")
  for side in [-1,1]:
   rod(root,"Gear",Vector3(3,9,side*8),Vector3(3,2,side*12),1,"metal")
   rod(root,"Skid",Vector3(-18,1,side*12),Vector3(19,1,side*12),1,"metal")
 else:
  var big := 1.55 if kind=="bomber" else 1.0
  var wing_span:=54.0 if kind=="bomber" else 47.0 if kind=="uav" else 35.0 if kind=="attack_plane" else 27.0
  sphere(root,"Fuselage",Vector3(0,9,0),Vector3(34*big,4.5,5),"concrete")
  sphere(root,"Cockpit",Vector3(18,13,0),Vector3(9,3.5,3.7),"glass")
  for side in [-1,1]:
   var tip_x: float=-20.0 if kind=="fighter" else -15.0 if kind=="bomber" else -6.0
   polygon_wing(root,"SweptWing",[Vector3(12,9,side*3),Vector3(-17,9,side*3),Vector3(tip_x-5,9,side*wing_span),Vector3(tip_x+5,9,side*wing_span)],"concrete")
   box(root,"Tailplane",Vector3(-28*big,12,side*10),Vector3(12,1,21),"concrete").rotation.y = side*0.3
   if kind in ["attack_plane","bomber"]:
    for i in 2: rod(root,"Engine",Vector3(-12,6,side*(12+i*16)),Vector3(1,6,side*(12+i*16)),3.3,"metal")
   if kind in ["fighter","attack_plane"]: rod(root,"Missile",Vector3(-4,5,side*22),Vector3(13,5,side*22),0.9,"white")
  box(root,"TailFin",Vector3(-29*big,19,0),Vector3(12,17,1.5),"concrete").rotation.z = 0.2
  if kind=="uav":
   box(root,"Propeller",Vector3(-36,9,0),Vector3(1,23,1),"dark")
   sphere(root,"CameraPod",Vector3(15,4,0),Vector3(3,3,3),"glass")

static func _fort(root: Node3D,kind: String) -> void:
 match kind:
  "sandbags":
   for row in 3:
    for i in 6:
     sphere(root,"Sandbag",Vector3(-17+i*6.4+(1.0 if row%2 else 0),row*3.4+2,0),Vector3(3.5,2,3.5),"sand")
  "trench":
   for side in [-1,1]:
    box(root,"EarthBank",Vector3(0,5,side*18),Vector3(62,10,12),"sand")
    for i in 18: box(root,"TimberWall",Vector3(-29+i*3.4,5,side*11),Vector3(3,10,2),"wood")
   for i in 12: box(root,"Duckboard",Vector3(-28+i*5,0.8,0),Vector3(4,1.6,20),"wood")
  "bunker":
   box(root,"Roof",Vector3(0,21,0),Vector3(48,5,38),"concrete")
   for side in [-1,1]: box(root,"SideWall",Vector3(side*21,9,0),Vector3(6,18,36),"concrete")
   for side in [-1,1]: box(root,"Entrance",Vector3(side*15,9,15),Vector3(12,18,6),"concrete")
   box(root,"FiringParapet",Vector3(0,5,-15),Vector3(36,10,6),"concrete")
   box(root,"SlitLintel",Vector3(0,17,-15),Vector3(36,5,6),"concrete")
  "mines":
   for i in 9: cylinder(root,"Mine",Vector3((i%3-1)*17,1,(i/3-1)*17),3,2,"armor")
   rod(root,"Signpost",Vector3(23,0,0),Vector3(23,17,0),0.7,"wood")
   box(root,"WarningSign",Vector3(23,15,0),Vector3(1,10,12),"red")
  "wire":
   for x in [-25,0,25]: rod(root,"Stake",Vector3(x,0,0),Vector3(x,18,0),0.7,"metal")
   for i in 70:
    var a := Vector3(-32+i,8+sin(i*0.65)*7,cos(i*0.65)*7)
    var b := Vector3(-31+i,8+sin((i+1)*0.65)*7,cos((i+1)*0.65)*7)
    rod(root,"BarbedWire",a,b,0.18,"metal")
  "hedgehog":
   for axis in [Vector3(1,1,0),Vector3(-1,1,0),Vector3(0,0,1)]:
    var beam := box(root,"SteelBeam",Vector3(0,12,0),Vector3(3,38,3),"metal")
    beam.quaternion = Quaternion(Vector3.UP,axis.normalized())


static func polygon_wing(parent: Node3D,name: String,points: Array,mat: String) -> void:
 var st:=SurfaceTool.new()
 st.begin(Mesh.PRIMITIVE_TRIANGLES)
 for offset in [-0.65,0.65]:
  for id in [0,1,2,0,2,3]:
   st.set_uv(Vector2(points[id].x,points[id].z)*0.04)
   st.add_vertex(points[id]+Vector3.UP*offset)
 for i in 4:
  var a: Vector3=points[i]
  var b: Vector3=points[(i+1)%4]
  for p in [a-Vector3.UP*0.65,a+Vector3.UP*0.65,b+Vector3.UP*0.65,a-Vector3.UP*0.65,b+Vector3.UP*0.65,b-Vector3.UP*0.65]:
   st.set_uv(Vector2(p.x,p.z)*0.04)
   st.add_vertex(p)
 st.generate_normals()
 var node:=part(parent,name,Vector3.ZERO,st.commit(),mat)
 var double_sided:=material(mat).duplicate() as StandardMaterial3D
 double_sided.cull_mode=BaseMaterial3D.CULL_DISABLED
 node.material_override=double_sided
