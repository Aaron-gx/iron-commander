extends RefCounted
const DATA={
 "tank":["坦克炮手",Vector3(3,21,0),58,12,"tank"],
 "light_tank":["轻坦炮手",Vector3(4,18,0),64,18,"tank"],
 "heavy_tank":["重坦炮手",Vector3(2,24,0),54,10,"tank"],
 "apc":["装甲运输车驾驶席",Vector3(14,22,-5),82,48,"driver"],
 "recon":["侦察车驾驶席",Vector3(10,18,-4),86,32,"driver"],
 "supply":["运输卡车驾驶席",Vector3(15,24,-5),80,55,"driver"],
 "fuel":["油料车驾驶席",Vector3(16,25,-5),78,55,"driver"],
 "repair":["抢修车驾驶席",Vector3(13,24,-5),78,50,"driver"],
 "command":["指挥车观察席",Vector3(9,27,-4),76,28,"driver"],
 "mortar":["轻迫击炮瞄准席",Vector3(-7,14,-3),70,42,"artillery"],
 "mortar_gun":["迫击炮瞄准席",Vector3(-8,15,-5),66,38,"artillery"],
 "howitzer":["榴弹炮瞄准席",Vector3(-9,19,-7),62,22,"artillery"],
 "spg":["自行火炮炮手",Vector3(1,26,-3),58,18,"artillery"],
 "mlrs":["火箭炮火控席",Vector3(12,25,-5),74,30,"artillery"],
 "aa":["高炮瞄准席",Vector3(-3,23,0),76,26,"aa"],
 "attack_plane":["攻击机座舱",Vector3(11,11,0),88,50,"flight"]
}
static func get_profile(kind: String) -> Dictionary:
 var p: Array=DATA.get(kind,["单兵视角",Vector3(0,15.5,0),72,18 if kind=="sniper" else 40,"infantry"])
 return {"name":p[0],"eye":p[1],"fov":p[2],"zoom":p[3],"style":p[4]}
