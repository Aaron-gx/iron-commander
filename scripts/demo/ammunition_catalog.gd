extends RefCounted
const Models=preload("res://scripts/demo/unit_model_catalog.gd")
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
 if target_kind in ["apc","recon","spg","mlrs","aa"]: return 0.0 if int(spec(kind).penetration)<1 else 0.5 if splash else 1.0
 if not target_kind in ["tank","light_tank","heavy_tank"]: return 1.0
 var penetration: int=spec(kind).penetration
 if penetration<3: return 0.0
 return 0.15 if splash else 1.0
static func create(kind: String) -> Node3D:
 kind=key_for(kind)
 if cache.has(kind): return cache[kind].instantiate()
 var data:=spec(kind)
 var root:=Node3D.new()
 root.name="Ammo_"+kind
 root.set_meta("ammo_kind",kind)
 var r: float=data.diameter
 var l: float=data.length
 if data.shape=="charge":
  Models.box(root,"ExplosiveSatchel",Vector3.ZERO,Vector3(4,2.2,3),"camo")
  for z in [-1,1]: Models.box(root,"Binding",Vector3(0,0,z),Vector3(4.1,2.3,0.25),"dark")
  Models.rod(root,"Detonator",Vector3(0,1,0),Vector3(1,2,0),0.2,"metal")
 else:
  Models.rod(root,"Body",Vector3(-l*0.5,0,0),Vector3(l*0.25,0,0),r,"brass" if data.shape in ["bullet","tracer"] else "armor")
  Models.cylinder(root,"PointedNose",Vector3(l*0.42,0,0),r,l*0.34,"metal",0).rotation.z=-PI/2
  if data.shape in ["dart","mortar","rocket","missile","bomb"]:
   for i in 4:
    var fin:=Models.box(root,"TailFin",Vector3(-l*0.35,0,0),Vector3(l*0.25,0.18,r*4),"metal")
    fin.rotation.x=i*PI/2
  if data.shape=="shell":
   Models.cylinder(root,"DrivingBand",Vector3(-l*0.2,0,0),r*1.06,l*0.08,"brass").rotation.z=PI/2
   Models.cylinder(root,"Fuse",Vector3(l*0.58,0,0),r*0.27,l*0.09,"metal").rotation.z=PI/2
  if data.shape=="dart": Models.cylinder(root,"DiscardingSabot",Vector3(-0.5,0,0),1.4,1.2,"metal").rotation.z=PI/2
  if data.shape=="missile":
   for i in 4:
    var wing:=Models.box(root,"GuidanceWing",Vector3(l*0.05,0,0),Vector3(l*0.22,0.25,r*6),"white")
    wing.rotation.x=i*PI/2
  if data.shape in ["rocket","missile"]: Models.sphere(root,"RocketExhaust",Vector3(-l*0.65,0,0),Vector3(3,0.7,0.7),"fire")
  if data.shape=="tracer": Models.sphere(root,"TracerBase",Vector3(-l*0.55,0,0),Vector3(0.6,r,r),"fire")
 Models._owners(root,root)
 var packed:=PackedScene.new()
 packed.pack(root)
 cache[kind]=packed
 root.free()
 return packed.instantiate()
