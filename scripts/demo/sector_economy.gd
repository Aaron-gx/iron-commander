extends Node
var battle: Node3D
var stock:={"food":80.0,"ammo":120.0,"parts":60.0,"fuel":80.0}
var enemy_stock:={"food":80.0,"ammo":120.0,"parts":60.0,"fuel":80.0}
var service_tick:=0.0
const SITES=[
 {"name":"西北农庄","p":Vector2(-3600,-3700),"resource":"food","side":1},
 {"name":"东北农庄","p":Vector2(3600,-3700),"resource":"food","side":-1},
 {"name":"西部弹药库","p":Vector2(-4300,400),"resource":"ammo","side":1},
 {"name":"东部弹药库","p":Vector2(4300,400),"resource":"ammo","side":-1},
 {"name":"南岭工场","p":Vector2(-2600,3200),"resource":"parts","side":0},
 {"name":"东南工场","p":Vector2(2600,3200),"resource":"parts","side":0},
 {"name":"西部军用机场","p":Vector2(-4400,-2470),"resource":"base","side":1},
 {"name":"东部军用机场","p":Vector2(4400,-2470),"resource":"base","side":-1},
 {"name":"中央油料站","p":Vector2(-650,2200),"resource":"fuel","side":0}
]
const COSTS={"apc":{"ammo":35,"parts":60,"fuel":30},"tank":{"ammo":60,"parts":100,"fuel":50},"attack_plane":{"ammo":90,"parts":160,"fuel":100},"supply":{"parts":35,"fuel":20}}
const LABELS={"food":"粮食：驻地休整恢复","ammo":"弹药：就近补充备用弹","parts":"零件：维修与装备制造","fuel":"燃料：恢复车辆储备","base":"军事基地：征调装甲车、坦克、飞机"}

func sites() -> Array:
	return SITES

func step(dt: float) -> void:
	service_tick+=dt
	var service:=service_tick>=1
	if service: service_tick=0
	for objective in battle.objectives:
		if not objective.has("resource"): continue
		var previous_side: int=objective.side
		var was_contested: bool=objective.contested
		var allied_count:=0
		var enemy_count:=0
		var nearby: Array=battle._near_units(objective.pos,180)
		for id in nearby:
			var u: Dictionary=battle.squads[id]
			if not u.alive or u.kind not in battle.Models.INFANTRY or battle._flat_distance(u.node.position,objective.pos)>165: continue
			if u.allied: allied_count+=1
			else: enemy_count+=1
		var both_present:=allied_count>0 and enemy_count>0
		objective.allied_near=allied_count
		objective.enemy_near=enemy_count
		objective.contested=both_present or (objective.side==1 and enemy_count>0) or (objective.side== -1 and allied_count>0)
		if not both_present:
			if allied_count>0: objective.control=minf(30,objective.control+dt)
			elif enemy_count>0: objective.control=maxf(-30,objective.control-dt)
		if objective.control>=30: objective.side=1
		elif objective.control<= -30: objective.side=-1
		elif (objective.side==1 and objective.control<=0) or (objective.side== -1 and objective.control>=0): objective.side=0
		objective.owner=objective.side==1
		if previous_side!=objective.side and (previous_side==1 or objective.side==1):
			battle.log_event(("据点夺取：" if objective.side==1 else "据点失守：")+objective.name+" · "+LABELS[objective.resource])
		if objective.contested and not was_contested and (previous_side==1 or allied_count>0): battle.log_event("据点遭遇交战："+objective.name)
		objective.progress=maxf(0,objective.control)
		objective.flag.material_override=battle.materials.blue if objective.side==1 else battle.materials.red if objective.side== -1 else battle.materials.concrete
		objective.label.text="%s\n%s\n%s"%[objective.name,"争夺中" if objective.contested else "我军控制" if objective.side==1 else "敌军控制" if objective.side== -1 else "中立",LABELS[objective.resource]]
		if objective.side==0 or objective.contested: continue
		var stores: Dictionary=stock if objective.side==1 else enemy_stock
		var resource: String=objective.resource
		if resource!="base": stores[resource]=minf(999,stores[resource]+dt*(2 if resource=="ammo" else 1))
		if not service: continue
		for id in nearby:
			var u: Dictionary=battle.squads[id]
			if not u.alive or u.allied!=(objective.side==1) or battle._flat_distance(u.node.position,objective.pos)>180: continue
			if resource in ["ammo","base"] and stores.ammo>=1 and u.reserve<battle.Weapons.profile(u.kind).reserve:
				u.reserve=mini(int(battle.Weapons.profile(u.kind).reserve),int(u.reserve)+30)
				stores.ammo-=1
			if resource in ["food","parts","base"] and u.resting and battle.elapsed-u.last_hit>=5 and u.hp<u.max_hp:
				var key: String="food" if u.kind in battle.Models.INFANTRY else "parts"
				if stores[key]>=1:
					stores[key]-=1
					u.hp=minf(u.max_hp,u.hp+5)
					u.heal_flash=0.5
			if resource in ["fuel","base"] and stores.fuel>=1 and u.get("fuel",100.0)<100:
				u.fuel=minf(100,u.fuel+10)
				stores.fuel-=1

func requisition(kind: String) -> bool:
	if not COSTS.has(kind): return false
	var base: Dictionary={}
	for objective in battle.objectives:
		if objective.get("resource","")=="base" and objective.side==1 and not objective.contested: base=objective; break
	if base.is_empty(): battle.notice="需要控制军事基地"; return false
	for key in COSTS[kind]:
		if stock[key]<COSTS[kind][key]: battle.notice="库存不足"; return false
	if battle.squads.size()>=2700: battle.notice="战区单位已达上限"; return false
	for key in COSTS[kind]: stock[key]-=COSTS[kind][key]
	var p: Vector3=base.pos+Vector3(-180,0,-230)
	if kind!="attack_plane": p=battle._capture_destination(base.pos,base.pos+Vector3(-180,0,130))
	battle._spawn_individual(p,true,kind,5,3,-1,0)
	# 征调的新单位以前没有 sector 键，get("sector",0) 一律读成"中部"，可它实际落在
	# 北部机场（z≈-2470）——于是北部选择集永远圈不到自己刚买的车。
	battle.squads.back().sector=battle.sector_of_z(p.z)
	battle.allied_initial+=1
	battle.soldier_lod.multimesh.instance_count=battle.squads.size()
	battle._rebuild_unit_bins()
	battle._update_soldier_lod()
	battle.selected.assign([battle.squads.size()-1])
	battle._refresh_selection()
	battle.notice="已征调 "+battle.SPECS[kind].name
	return true
