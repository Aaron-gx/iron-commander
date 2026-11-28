extends RefCounted
## Nominal cyclic rates; hit points remain a gameplay abstraction.
## capacity, reserve rounds, reload seconds, rounds/minute, AI burst size.
const DATA = {
 "rifle":[30,180,2.6,650,3], "assault":[30,210,2.3,800,5],
 "mg":[100,300,6.0,750,8], "sniper":[10,50,3.5,45,1],
 "radio":[30,120,2.6,650,3], "medic":[30,90,2.6,650,3],
 "antitank":[1,5,5.5,600,1], "engineer":[1,6,4.0,600,1],
 "tank":[1,39,6.0,600,1], "light_tank":[1,44,4.5,600,1],
 "heavy_tank":[1,31,8.0,600,1], "apc":[100,500,7.0,600,8],
 "recon":[100,400,6.0,700,6], "aa":[80,480,8.0,600,10],
 "mortar":[1,24,4.0,600,1], "mortar_gun":[1,36,4.5,600,1],
 "howitzer":[1,30,9.0,600,1], "spg":[1,40,7.5,600,1],
 "mlrs":[12,24,35.0,120,12], "attack_plane":[120,360,12.0,900,12],
 "helicopter":[24,144,4.5,240,6]
}

static func profile(kind: String) -> Dictionary:
 var p: Array=DATA.get(kind,[0,0,0.0,60,1])
 return {"capacity":p[0],"reserve":p[1],"reload":p[2],"interval":60.0/p[3],"burst":p[4]}

static func initialize(u: Dictionary) -> void:
 var p:=profile(u.kind)
 u.ammo=int(p.capacity)
 u.reserve=int(p.reserve)
 u.reload_remaining=0.0
 u.cooldown=0.0
 u.burst_left=int(p.burst)
 u.shots_fired=0

static func reload_weapon(u: Dictionary) -> bool:
 var p:=profile(u.kind)
 if u.reload_remaining>0 or u.reserve<=0 or u.ammo>=p.capacity: return false
 u.reload_remaining=float(p.reload)
 return true

static func tick(u: Dictionary, dt: float) -> void:
 # Retain at most one frame of firing debt, never a backlog from idle time.
 u.cooldown=maxf(-dt,float(u.cooldown)-dt)
 if u.reload_remaining>0:
  u.reload_remaining=maxf(0,float(u.reload_remaining)-dt)
  if u.reload_remaining<=0:
   var amount:=mini(int(profile(u.kind).capacity)-int(u.ammo),int(u.reserve))
   u.ammo+=amount
   u.reserve-=amount

static func consume(u: Dictionary, automatic_ai:=false) -> bool:
 if u.cooldown>0 or u.reload_remaining>0: return false
 if u.ammo<=0:
  reload_weapon(u)
  return false
 var p:=profile(u.kind)
 u.ammo-=1
 u.shots_fired+=1
 u.cooldown+=float(p.interval)
 if automatic_ai and int(p.capacity)>1:
  u.burst_left-=1
  if u.burst_left<=0:
   u.burst_left=int(p.burst)
   u.cooldown=maxf(u.cooldown,0.28 if u.kind!="mg" else 0.45)
 if u.ammo==0: reload_weapon(u)
 return true
