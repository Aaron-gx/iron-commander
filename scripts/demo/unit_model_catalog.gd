extends RefCounted
const Sculpt=preload("res://scripts/demo/sculpted_meshes.gd")
const Kit=preload("res://scripts/models/kit.gd")
const Vehicles=preload("res://scripts/models/vehicles.gd")
const Guns=preload("res://scripts/models/guns.gd")
const Aircraft=preload("res://scripts/models/aircraft.gd")
const Forts=preload("res://scripts/models/forts.gd")
const Weapons=preload("res://scripts/models/weapons.gd")
## Shared, reusable 3D models. +X forward, feet/tires on Y=0.
## 写实重建版：装备族分派到 scripts/models/*.gd，材质统一走 Kit.material。
const CATALOG := {
 "rifle":"步枪兵", "mg":"机枪手", "antitank":"反坦克兵", "mortar":"迫击炮手", "sniper":"狙击手", "engineer":"工兵", "medic":"医疗兵", "radio":"通信兵", "assault":"特种突击兵",
 "light_tank":"轻型坦克", "tank":"中型坦克", "heavy_tank":"重型坦克", "apc":"装甲运兵车", "recon":"侦察车",
 "mortar_gun":"迫击炮", "howitzer":"榴弹炮", "spg":"自行火炮", "mlrs":"火箭炮", "aa":"防空炮",
 "uav":"侦察机", "fighter":"战斗机", "attack_plane":"攻击机", "bomber":"轰炸机", "helicopter":"运输直升机",
 "supply":"补给车", "command":"指挥车", "repair":"野战维修车", "fuel":"油罐车",
 "sandbags":"沙袋掩体", "trench":"壕沟", "bunker":"地堡", "mines":"雷场", "wire":"铁丝网", "hedgehog":"反坦克障碍"
}
const INFANTRY := ["rifle","mg","antitank","mortar","sniper","engineer","medic","radio","assault"]
static var packed_cache := {}

## 材质/网格助手统一走 Kit（避免两套调色板与两套缓存）。
static func material(key: String) -> StandardMaterial3D:
 return Kit.material(key)

static func box(parent: Node3D, name: String, p: Vector3, size: Vector3, mat: String) -> MeshInstance3D:
 return Kit.box(parent,name,p,size,mat)

static func cylinder(parent: Node3D, name: String, p: Vector3, radius: float, height: float, mat: String, top := -1.0) -> MeshInstance3D:
 return Kit.cylinder(parent,name,p,radius,height,mat,top)

static func sphere(parent: Node3D,name: String,p: Vector3,size: Vector3,mat: String) -> MeshInstance3D:
 return Kit.sphere(parent,name,p,size,mat)

static func part(parent: Node3D,name: String,p: Vector3,mesh: Mesh,mat: String) -> MeshInstance3D:
 return Kit.part(parent,name,p,mesh,mat)

static func pivot(parent: Node3D,name: String,p: Vector3) -> Node3D:
 return Kit.pivot(parent,name,p)

static func rod(parent: Node3D,name: String,a: Vector3,b: Vector3,radius: float,mat: String) -> Node3D:
 return Kit.rod(parent,name,a,b,radius,mat)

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
 elif kind in ["light_tank","tank","heavy_tank"]: Vehicles.build_tank(root,kind,allied)
 elif kind == "apc": Vehicles.build_apc(root)
 elif kind == "recon": Vehicles.build_recon(root)
 elif kind == "spg": Vehicles.build_spg(root)
 elif kind == "aa": Vehicles.build_aa(root)
 elif kind in ["supply","command","repair","fuel","mlrs"]: _logistics(root,kind,allied)
 elif kind in ["uav","fighter","attack_plane","bomber","helicopter"]: _aircraft(root,kind)
 elif kind in ["sandbags","trench","bunker","mines","wire","hedgehog"]: _fort(root,kind)
 elif kind == "mortar_gun": Guns.build_mortar(root)
 elif kind == "howitzer": Guns.build_howitzer(root)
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
 return Weapons.build(kind)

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

static func _mortar(root: Node3D) -> void:
 Guns.build_mortar(root)

static func _logistics(root: Node3D,kind: String,allied: bool) -> void:
 match kind:
  "supply": Vehicles.build_supply(root,allied)
  "fuel": Vehicles.build_fuel(root,allied)
  "repair": Vehicles.build_repair(root,allied)
  "command": Vehicles.build_command(root,allied)
  "mlrs": Vehicles.build_mlrs(root,allied)

static func _vehicle(root: Node3D,kind: String,allied: bool) -> void:
 # 兜底：未被专门族接管的种类，沿用通用装甲车。
 Vehicles.build_apc(root)

static func _aircraft(root: Node3D,kind: String) -> void:
 match kind:
  "fighter": Aircraft.build_fighter(root)
  "attack_plane": Aircraft.build_attack(root)
  "bomber": Aircraft.build_bomber(root)
  "uav": Aircraft.build_uav(root)
  "helicopter": Aircraft.build_helicopter(root)

static func _fort(root: Node3D,kind: String) -> void:
 match kind:
  "sandbags": Forts.build_sandbags(root)
  "trench": Forts.build_trench(root)
  "bunker": Forts.build_bunker(root)
  "mines": Forts.build_mines(root)
  "wire": Forts.build_wire(root)
  "hedgehog": Forts.build_hedgehog(root)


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
