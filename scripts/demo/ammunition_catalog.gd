extends RefCounted
## 弹药/投射物族（写实重建）：15 种弹药，带弹壳底缘、底火、弹带、火箭尾翼、引信、翼面等细节。
## 约定：+X 为飞行方向。
const Kit = preload("res://scripts/models/kit.gd")
# Caliber-relative gameplay injury, not a medical or penetration simulator. Armor: light=1, heavy=3.
const TYPES={
 "rifle":{"name":"5.56 mm 步枪弹","diameter":0.18,"length":1.7,"damage":34.0,"penetration":0,"blast":0.0,"speed":1500.0,"shape":"bullet"},
 "mg":{"name":"7.62 mm 机枪弹","diameter":0.23,"length":2.2,"damage":42.0,"penetration":0,"blast":0.0,"speed":1600.0,"shape":"tracer"},
 "assault":{"name":"9 mm 冲锋枪弹","diameter":0.16,"length":1.5,"damage":26.0,"penetration":0,"blast":0.0,"speed":1400.0,"shape":"bullet"},
 "sniper":{"name":"7.62 mm 精确步枪弹","diameter":0.25,"length":2.8,"damage":85.0,"penetration":1,"blast":0.0,"speed":1900.0,"shape":"bullet"},
 "tank":{"name":"120 mm 穿甲弹","diameter":0.65,"length":7.0,"damage":240.0,"penetration":4,"blast":8.0,"speed":1050.0,"shape":"dart"},
 "mortar":{"name":"迫击炮榴弹","diameter":1.3,"length":5.2,"damage":47.0,"penetration":1,"blast":45.0,"speed":420.0,"shape":"mortar"},
 "antitank":{"name":"破甲火箭","diameter":1.7,"length":9.0,"damage":230.0,"penetration":4,"blast":22.0,"speed":520.0,"shape":"rocket"},
 "engineer":{"name":"工兵爆破药包","diameter":2.0,"length":4.0,"damage":140.0,"penetration":4,"blast":18.0,"speed":120.0,"shape":"charge"},
 "howitzer":{"name":"榴弹炮高爆弹","diameter":2.0,"length":8.5,"damage":100.0,"penetration":2,"blast":65.0,"speed":500.0,"shape":"shell"},
 "spg":{"name":"自行火炮榴弹","diameter":2.3,"length":10.0,"damage":120.0,"penetration":2,"blast":75.0,"speed":560.0,"shape":"shell"},
 "mlrs":{"name":"火箭炮火箭弹","diameter":1.8,"length":17.0,"damage":100.0,"penetration":2,"blast":80.0,"speed":620.0,"shape":"rocket"},
 "aa":{"name":"防空机关炮弹","diameter":0.45,"length":3.3,"damage":28.0,"penetration":1,"blast":6.0,"speed":1700.0,"shape":"tracer"},
 "helicopter":{"name":"航空火箭弹","diameter":1.4,"length":9.2,"damage":85.0,"penetration":3,"blast":18.0,"speed":700.0,"shape":"rocket"},
 "fighter":{"name":"空空导弹","diameter":1.4,"length":18.0,"damage":160.0,"penetration":3,"blast":35.0,"speed":900.0,"shape":"missile"},
 "attack_plane":{"name":"航空机炮弹","diameter":0.5,"length":3.7,"damage":35.0,"penetration":2,"blast":7.0,"speed":1800.0,"shape":"tracer"},
 "bomber":{"name":"航空炸弹","diameter":3.4,"length":15.0,"damage":240.0,"penetration":3,"blast":110.0,"speed":320.0,"shape":"bomb"}
}
static var cache: Dictionary={}
static func key_for(kind: String) -> String:
 if kind in ["light_tank","heavy_tank"]: return "tank"
 if kind=="mortar_gun": return "mortar"
 if kind in ["apc","recon"]: return "mg"
 return "rifle" if kind in ["medic","radio"] else kind
static func spec(kind: String) -> Dictionary:
 return TYPES.get(key_for(kind),TYPES.rifle)
static func armor_factor(kind: String,target_kind: String,splash:=false) -> float:
 # 对空交战规则（断箭式）：空中目标只有防空炮与航空火力打得着，
 # 步枪/机枪/坦克炮够不着天上的东西 —— 防空单位因此有了不可替代的岗位。
 if is_air(target_kind):
  var air_key := key_for(kind)
  return 1.0 if air_key in ["aa","fighter","attack_plane","helicopter","bomber"] else 0.0
 if target_kind in ["apc","recon","spg","mlrs","aa"]: return 0.0 if int(spec(kind).penetration)<1 else 0.5 if splash else 1.0
 if not target_kind in ["tank","light_tank","heavy_tank"]: return 1.0
 var penetration: int=spec(kind).penetration
 if penetration<3: return 0.0
 return 0.15 if splash else 1.0


## 空域单位（固定翼/直升机）：命中判定按这个口径过滤对空交战资格。
const AIR_KINDS := ["attack_plane","helicopter"]


static func is_air(kind: String) -> bool:
 return kind in AIR_KINDS
static func create(kind: String) -> Node3D:
 kind=key_for(kind)
 if cache.has(kind): return cache[kind].instantiate()
 var data:=spec(kind)
 var root:=Node3D.new()
 root.name="Ammo_"+kind
 root.set_meta("ammo_kind",kind)
 var r: float=data.diameter
 var l: float=data.length
 match data.shape:
  "charge": _satchel(root)
  "bullet","tracer": _cartridge(root,r,l,data.shape=="tracer")
  "dart": _apfsds(root,r,l)
  "shell": _shell(root,r,l)
  "mortar": _mortar_bomb(root,r,l)
  "rocket","missile": _rocket(root,r,l,data.shape=="missile")
  "bomb": _bomb(root,r,l)
 Kit.owners(root,root)
 var packed:=PackedScene.new()
 packed.pack(root)
 cache[kind]=packed
 root.free()
 return packed.instantiate()


## 子弹/曳光弹：弹壳 + 底缘 + 底火 + 弹头 + 曳光尾。
static func _cartridge(root: Node3D, r: float, l: float, tracer: bool) -> void:
 var case_len: float=l*0.62
 var case_r: float=r*0.72
 # 弹壳（黄铜，略带锥度）。
 Kit.rod(root,"Case",Vector3(-l*0.5,0,0),Vector3(-l*0.5+case_len,0,0),case_r,"brass")
 # 底缘（凸缘环）。
 Kit.cylinder(root,"Rim",Vector3(-l*0.5+0.06,0,0),case_r*1.18,0.14,"brass",-1,10).rotation.z=PI/2
 # 底火。
 Kit.cylinder(root,"Primer",Vector3(-l*0.5-0.02,0,0),case_r*0.4,0.06,"metal",-1,8).rotation.z=PI/2
 # 弹头（前伸，收口弹尖）。
 Kit.rod(root,"Bullet",Vector3(-l*0.5+case_len,0,0),Vector3(l*0.32,0,0),r,"metal")
 Kit.cylinder(root,"Tip",Vector3(l*0.40,0,0),r,l*0.16,"metal",0.0,10).rotation.z=-PI/2
 if tracer: Kit.sphere(root,"TracerBase",Vector3(-l*0.56,0,0),Vector3(0.6,r*1.4,r*1.4),"fire")


## 尾翼稳定脱壳穿甲弹：弹托 + 弹芯 + 尾翼 + 风帽。
static func _apfsds(root: Node3D, r: float, l: float) -> void:
 # 弹托（三瓣碟形，前段粗后段收）。
 Kit.cylinder(root,"Sabot",Vector3(-l*0.12,0,0),r*1.55,l*0.42,"metal",-1,12).rotation.z=PI/2
 Kit.cylinder(root,"SabotRear",Vector3(-l*0.34,0,0),r*1.1,l*0.14,"metal",-1,10).rotation.z=PI/2
 # 弹芯（细长穿甲体）。
 Kit.rod(root,"Penetrator",Vector3(-l*0.2,0,0),Vector3(l*0.42,0,0),r*0.55,"metal")
 Kit.cylinder(root,"Windshield",Vector3(l*0.50,0,0),r*0.55,l*0.16,"metal",0.0,10).rotation.z=-PI/2
 # 六片尾翼。
 for i in 6:
  var fin:=Kit.box(root,"TailFin",Vector3(-l*0.28,0,0),Vector3(l*0.22,0.10,r*3.4),"metal")
  fin.rotation.x=i*TAU/6.0


## 榴弹（高爆）：弹体 + 引信 + 弹带 + 船尾。
static func _shell(root: Node3D, r: float, l: float) -> void:
 Kit.rod(root,"Body",Vector3(-l*0.45,0,0),Vector3(l*0.28,0,0),r,"armor")
 # 卵状弹尖引信。
 Kit.cylinder(root,"Ogive",Vector3(l*0.36,0,0),r,l*0.20,"armor",r*0.35,12).rotation.z=-PI/2
 Kit.cylinder(root,"Fuze",Vector3(l*0.48,0,0),r*0.28,l*0.10,"metal",-1,8).rotation.z=-PI/2
 # 弹带（铜环，嵌线槽）。
 Kit.cylinder(root,"DrivingBand",Vector3(-l*0.28,0,0),r*1.07,l*0.07,"brass",-1,14).rotation.z=PI/2
 for i in 3:
  Kit.cylinder(root,"BandGroove",Vector3(-l*0.28+ (i-1)*0.02,0,0),r*1.08,l*0.02,"dark",-1,14).rotation.z=PI/2
 # 船尾收束。
 Kit.cylinder(root,"BoatTail",Vector3(-l*0.47,0,0),r*0.85,l*0.08,"armor",-1,12).rotation.z=PI/2


## 迫击炮弹：水滴形弹体 + 尾翼 + 尾管 + 引信。
static func _mortar_bomb(root: Node3D, r: float, l: float) -> void:
 # 弹体（前大后小的水滴 loft）。
 Kit.loft(root,"Body",[
  Vector4(-l*0.30, r*0.55, r*0.55, 0),
  Vector4(-l*0.10, r*0.95, r*0.95, 0),
  Vector4(l*0.15,  r*1.00, r*1.00, 0),
  Vector4(l*0.38,  r*0.62, r*0.62, 0),
 ],"armor",14).rotation.z=-PI*0.5
 Kit.cylinder(root,"Fuze",Vector3(l*0.45,0,0),r*0.3,l*0.10,"metal",-1,8).rotation.z=-PI/2
 # 尾管与尾翼。
 Kit.rod(root,"TailTube",Vector3(-l*0.48,0,0),Vector3(-l*0.20,0,0),r*0.3,"metal")
 for i in 6:
  var fin:=Kit.box(root,"TailFin",Vector3(-l*0.34,0,0),Vector3(l*0.18,0.10,r*2.6),"metal")
  fin.rotation.x=i*TAU/6.0
 # 尾端稳定环。
 Kit.cylinder(root,"TailRing",Vector3(-l*0.46,0,0),r*0.65,l*0.06,"metal",-1,12).rotation.z=PI/2


## 火箭/导弹：弹体 + 战斗部 + 尾翼 + 喷焰；导弹加制导翼。
static func _rocket(root: Node3D, r: float, l: float, guided: bool) -> void:
 Kit.rod(root,"Body",Vector3(-l*0.45,0,0),Vector3(l*0.30,0,0),r,"armor")
 # 战斗部（卵状或截锥）。
 Kit.cylinder(root,"Warhead",Vector3(l*0.38,0,0),r,l*0.18,"camo",r*0.45,12).rotation.z=-PI/2
 # 喷管与喷焰（节点名 RocketExhaust 为测试契约）。
 Kit.cylinder(root,"Nozzle",Vector3(-l*0.47,0,0),r*0.55,l*0.08,"metal",-1,10).rotation.z=PI/2
 Kit.sphere(root,"RocketExhaust",Vector3(-l*0.58,0,0),Vector3(r*1.6,r*0.8,r*0.8),"fire")
 # 四片尾翼。
 for i in 4:
  var fin:=Kit.box(root,"TailFin",Vector3(-l*0.36,0,0),Vector3(l*0.20,0.12,r*3.6),"metal")
  fin.rotation.x=i*PI/2
 if guided:
  # 前部制导小翼 + 导引头玻璃罩。
  for i in 4:
   var wing:=Kit.box(root,"GuideWing",Vector3(l*0.10,0,0),Vector3(l*0.18,0.14,r*4.5),"white")
   wing.rotation.x=i*PI/2
  Kit.sphere(root,"Seeker",Vector3(l*0.50,0,0),Vector3(r*0.9,r*0.9,r*0.9),"glass")


## 航空炸弹：弹体 + 头部引信 + 尾部安定翼/尾翼环。
static func _bomb(root: Node3D, r: float, l: float) -> void:
 Kit.rod(root,"Body",Vector3(-l*0.42,0,0),Vector3(l*0.32,0,0),r,"armor")
 Kit.cylinder(root,"NoseFuze",Vector3(l*0.40,0,0),r*0.6,l*0.14,"metal",0.0,10).rotation.z=-PI/2
 # 尾翼（四片 + 安定环）。
 for i in 4:
  var fin:=Kit.box(root,"TailFin",Vector3(-l*0.36,0,0),Vector3(l*0.20,0.14,r*3.0),"metal")
  fin.rotation.x=i*PI/2
 Kit.cylinder(root,"TailRing",Vector3(-l*0.42,0,0),r*1.5,l*0.10,"metal",-1,14).rotation.z=PI/2
 # 弹带挂耳。
 Kit.box(root,"Lug",Vector3(-l*0.05,r*0.9,0),Vector3(0.5,1.0,0.4),"metal")


## 爆破药包：帆布袋 + 捆扎带 + 导火索。
static func _satchel(root: Node3D) -> void:
 Kit.box(root,"ExplosiveSatchel",Vector3.ZERO,Vector3(4,2.2,3),"camo")
 for z in [-1,1]: Kit.box(root,"Binding",Vector3(0,0,z),Vector3(4.1,2.3,0.25),"dark")
 Kit.rod(root,"Detonator",Vector3(0,1,0),Vector3(1,2,0),0.2,"metal")
 Kit.sphere(root,"FuzeCap",Vector3(1,2,0),Vector3(0.4,0.4,0.4),"brass")
