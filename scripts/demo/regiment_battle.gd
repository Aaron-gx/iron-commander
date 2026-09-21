extends "res://scripts/demo/grand_battlefield_3d.gd"
## Each soldier is independent; saved teams coordinate shared orders.

const Ammo = preload("res://scripts/demo/ammunition_catalog.gd")
const Weapons = preload("res://scripts/demo/weapon_profiles.gd")
const Flight = preload("res://scripts/demo/aircraft_controller.gd")
const Soundscape = preload("res://scripts/demo/battle_soundscape.gd")
const Models = preload("res://scripts/demo/unit_model_catalog.gd")
const BattleFX = preload("res://scripts/demo/battle_effects_3d.gd")
const Overlay = preload("res://scripts/demo/regiment_overlay.gd")
const CELL := 40.0
const HEADQUARTERS := Vector2(6000, 0)
const SECTOR_NAMES := ["中部", "北部", "南部"]
# 导航格为什么走不进去。寻路失败只报"不可达"时玩家只能猜，把这些原因一路带到界面上
# 才能区分"河没桥""桥头被房子堵了""那是个陡坡"。
const BLOCK_NONE := 0
const BLOCK_EDGE := 1
const BLOCK_WATER := 2
const BLOCK_TRIBUTARY := 3
const BLOCK_BUILDING := 4
const BLOCK_COVER := 5
const BLOCK_SLOPE := 6
const BLOCK_TERRAIN := 7
const BLOCK_TEXT := {
	BLOCK_EDGE: "越界", BLOCK_WATER: "主河无桥", BLOCK_TRIBUTARY: "支流阻挡",
	BLOCK_BUILDING: "建筑阻挡", BLOCK_COVER: "工事或雷区阻挡", BLOCK_SLOPE: "陡坡不可攀",
	BLOCK_TERRAIN: "地形阻挡",
}
const ROUTE_MAX_POINTS := 32
const ROUTE_STALL_SECONDS := 5.0
const ROUTE_SNAP_NOTICE_METERS := 250.0
# 玩家一碰某团就把整团从战区 AI 手里接过来，20 秒不再下令则交还。按团而不是按人，
# 只钉住选中那几个兵会让 tactics.coordinate 把同团其余人重新拉走，裂成两半。
const COMMAND_TAKEOVER_SECONDS := 20.0
const SPECS := {
	"attack_plane":{"name":"攻击机","hp":240.0,"speed":420.0,"range":1400.0,"reload":0.067,"damage":35.0},
	"sniper": {"name":"狙击手","hp":100.0,"speed":58.0,"range":680.0,"reload":3.5,"damage":0.0},
	"light_tank": {"name":"轻型坦克","hp":300.0,"speed":85.0,"range":520.0,"reload":3,"damage":0.0},
	"heavy_tank": {"name":"重型坦克","hp":650.0,"speed":46.0,"range":660.0,"reload":4.5,"damage":0.0},
	"apc": {"name":"装甲输送车","hp":330.0,"speed":82.0,"range":460.0,"reload":1,"damage":0.0},
	"recon": {"name":"侦察车","hp":230.0,"speed":95.0,"range":520.0,"reload":1.2,"damage":0.0},
	"mortar_gun": {"name":"迫击炮组","hp":160.0,"speed":32.0,"range":1050.0,"reload":5,"damage":0.0},
	"howitzer": {"name":"牵引榴弹炮","hp":220.0,"speed":24.0,"range":1550.0,"reload":7,"damage":0.0},
	"spg": {"name":"自行火炮","hp":380.0,"speed":48.0,"range":1650.0,"reload":8,"damage":0.0},
	"mlrs": {"name":"火箭炮","hp":280.0,"speed":50.0,"range":1900.0,"reload":12,"damage":0.0},
	"aa": {"name":"防空炮","hp":240.0,"speed":45.0,"range":820.0,"reload":1.1,"damage":0.0},
	"supply": {"name":"补给车","hp":250.0,"speed":65.0,"range":0.0,"reload":3,"damage":0.0},
	"command": {"name":"指挥车","hp":260.0,"speed":65.0,"range":0.0,"reload":3,"damage":0.0},
	"repair": {"name":"维修车","hp":260.0,"speed":60.0,"range":0.0,"reload":3,"damage":0.0},
	"fuel": {"name":"油罐车","hp":210.0,"speed":60.0,"range":0.0,"reload":3,"damage":0.0},

	"rifle": {"name": "步兵", "hp": 180.0, "speed": 62.0, "range": 310.0, "damage": 9.0, "reload": 1.6},
	"assault": {"name": "突击", "hp": 210.0, "speed": 76.0, "range": 210.0, "damage": 14.0, "reload": 1.4},
	"mg": {"name": "机枪", "hp": 180.0, "speed": 46.0, "range": 440.0, "damage": 9.0, "reload": 0.9},
	"mortar": {"name": "迫击炮", "hp": 130.0, "speed": 42.0, "range": 920.0, "damage": 47.0, "reload": 5.0},
	"tank": {"name": "装甲", "hp": 420.0, "speed": 72.0, "range": 560.0, "damage": 52.0, "reload": 3.5},
	"antitank": {"name":"反坦克兵","hp":100.0,"speed":59.0,"range":420.0,"damage":75.0,"reload":6.0},
	"medic": {"name":"医疗兵","hp":100.0,"speed":64.0,"range":260.0,"damage":5.0,"reload":2.0},
	"radio": {"name":"通信兵","hp":100.0,"speed":64.0,"range":290.0,"damage":6.0,"reload":1.8},
	"engineer": {"name": "工兵", "hp": 170.0, "speed": 65.0, "range": 55.0, "damage": 22.0, "reload": 1.8},
}

var squads: Array[Dictionary] = []
var task_groups: Array[Dictionary] = []
var groups_revision:=0
var soundscape: Node
var _leader_timer:=0.0
var detail_count:=0
var last_order_failed:=0
var structures: Array[Dictionary] = []
var objectives: Array[Dictionary] = []
var selected: Array[int] = []
var active_sector:=0
var battle_reports: Array[String]=[]
var reports_revision:=0
var _reported_losses:=0
var _confirmed_kills:=0
var _report_time:=0.0
var tactics=preload("res://scripts/demo/tactical_formation.gd").new()
var command_ai=preload("res://scripts/demo/sector_command_ai.gd").new()
var navigation := AStarGrid2D.new()
var woods := {}
var formation := 0
var order_mode := "attack"
var ui_modal:=false
var support_points:=100.0
var support_cooldowns: Dictionary={}
var support_flights: Array[Dictionary]=[]
var support_target_mode:=""
var recon_until:=0.0
var recon_center:=Vector3.ZERO
var field_works: Array[Dictionary]=[]
var healing_total:=0.0
var _spot_cache: Dictionary={}
var _sight_cache: Dictionary={}
var mission_stage:=0
var support_markers: Array[Dictionary]=[]
var support_hover: Variant=null
var last_order_report:={"accepted":0,"failed":0}
const INDIRECT=["mortar","mortar_gun","howitzer","spg","mlrs"]
const LOGISTICS=["medic","supply","repair","fuel","command"]
# 观察半径。以前是硬编码在三个地方重复的同一条三元式，除侦察/通信/指挥 1100 之外
# 所有步兵与坦克一律 620 米——地图 15200×11600，视野只有宽度的 4%，所以部队总是
# 贴到脸上才发现敌人。现在按兵种给表，并允许高差加成。
const MAX_SIGHT := 1800.0
const SIGHT := {
	"recon": 1800.0, "command": 1400.0, "radio": 1400.0, "sniper": 1300.0, "aa": 1200.0,
	"mg": 1000.0, "light_tank": 1000.0, "rifle": 900.0, "assault": 900.0, "antitank": 900.0,
	"engineer": 900.0, "mortar": 900.0, "apc": 850.0, "heavy_tank": 900.0, "tank": 800.0,
	"medic": 700.0, "spg": 650.0, "mlrs": 600.0, "supply": 600.0, "fuel": 600.0, "repair": 600.0,
	"mortar_gun": 500.0, "howitzer": 500.0,
}
# 间接火力不该兼职观察所：炮兵视野一律压到这一档。
const INDIRECT_SIGHT := 500.0
var paused := false
var outcome := ""
var elapsed := 0.0
var capture_seconds := 0.0
var enemy_initial := 0
var allied_initial := 0
var organizations: Array[Dictionary] = []
var fx: Node3D
var road_samples: Array[Vector3] = []
var _unit_bins := {}
var _allied_bins: Dictionary={}
var _enemy_bins: Dictionary={}
var _fx_clock := 0.0
var soldier_lod: MultiMeshInstance3D
var _lod_tick := 0.0
var _hud_tick := 0.0
var _height_vertices := {}
var losses := 0
var kills := 0
var notice := "河谷攻坚作战"
var _tick := 0.0
var _drag_start := Vector2.ZERO
var dragging := false
var drag_end := Vector2.ZERO
var hud: Control
var reserves_sent := false
var _effects: Array[Dictionary] = []
var _shared_tank: PackedScene
var _shared_enemy_tank: PackedScene
var possession: Node3D
var visible_contacts: Dictionary={}
var ai_next_plan:=8.0
var ai_wave:=0
var ai_pending: Array[Dictionary]=[]
var ai_intent:="RECON / 整备侦察"
var pending_routes: Array[Dictionary]=[]
var route_serial:=0
var route_planning:=false
var planned_points: Array[Vector3]=[]
var planned_members: Array[int]=[]
var _combat_cursor:=0
var _stall_cursor:=0
var _intel_cursor:=0
var _cache_clock:=0.0
var _structure_bins: Dictionary={}
var _path_cache: Dictionary={}
var _selection_lookup: Dictionary={}
var performance_mode:=true
var route_preview:=PackedVector3Array()
# 逐段记录而不是合并成一个 bool：任何一段失败都会把整条计划永久锁死，
# 玩家只能取消重来，哪怕只有第 3 个路标点歪了。
var route_segment_ok: Array[bool]=[]
var route_segment_reason: Array[String]=[]
var route_segment_paths: Array[PackedVector3Array]=[]
var route_segment_starts: Array[Vector3]=[]
var _cell_block := PackedByteArray()
var _block_stride := 1
var frame_costs: Dictionary={}
var _detail_templates: Dictionary={}
var _defer_visibility:=false
var _visibility_jobs: Array[Dictionary]=[]
var _visibility_pending: Dictionary={}
var _live_visibility: Dictionary={}
var visibility_max_latency:=0.0
var visibility_expired_jobs:=0
var physical_cover: Node3D
var economy: Node
var _road_height_cache: Dictionary={}
var _terrain_grid:=PackedFloat32Array()


func _ready() -> void:
	tactics.battle=self
	physical_cover=preload("res://scripts/demo/physical_cover.gd").new()
	physical_cover.battle=self
	add_child(physical_cover)
	economy=preload("res://scripts/demo/sector_economy.gd").new()
	economy.battle=self
	add_child(economy)
	command_ai.battle=self
	get_viewport().scaling_3d_scale=0.75
	fx = BattleFX.new()
	fx.battle = self
	add_child(fx)
	soundscape=Soundscape.new()
	add_child(soundscape)
	super._ready()
	_index_structures()
	_build_navigation()
	_build_objectives()
	_reorganize_allies()
	command_ai.reconcile()
	tactics.coordinate()
	_build_soldier_lod()
	possession=preload("res://scripts/demo/unit_possession_3d.gd").new()
	possession.battle=self
	add_child(possession)
	_rebuild_unit_bins()
	_update_intelligence()
	set_performance_mode(true)
	_update_soldier_lod()
	select_company(0)
	log_event("战区链路就绪：连、排、班命令与框选仅作用于当前战区，三军全选才跨区；不在场的战区由司令部代理指挥。")
	_update_hud()


func _index_structures() -> void:
	_structure_bins.clear()
	for b in structures:
		var cell:=Vector2i(floori(b.pos.x/250),floori(b.pos.z/250))
		if not _structure_bins.has(cell): _structure_bins[cell]=[]
		_structure_bins[cell].append(b)


func _near_structures(p: Vector3,radius: float) -> Array:
	var result: Array=[]
	var cell:=Vector2i(floori(p.x/250),floori(p.z/250))
	var extent:=ceili((radius+100)/250)
	for z in range(-extent,extent+1):
		for x in range(-extent,extent+1): result.append_array(_structure_bins.get(cell+Vector2i(x,z),[]))
	return result


func _forest_layer(label: String, mesh: Mesh, transforms: Array[Transform3D], offset: Vector3) -> void:
	super._forest_layer(label,mesh,transforms,offset)


func _build_air_war() -> void:
	pass


func _build_bases_and_forts() -> void:
	for side in [-1,1]:
		var center:=Vector3(side*5300,120,-2700)
		_box("Runway%d"%side,center+Vector3.UP*0.5,Vector3(2100,1,150),materials.road)
		for i in range(-10,11):
			_box("RunwayCenterline%d_%d"%[side,i],center+Vector3(i*90,1.1,0),Vector3(40,0.2,3),materials.snow)
		for i in 3:
			_make_building(center+Vector3(-600+i*420,0,360),Vector2(180,180),125,2)
		_make_building(center+Vector3(850,0,340),Vector2(70,70),150,0)
		_make_flag(center+Vector3(900,70,230),Color("287bb0") if side<0 else Color("ac4940"))


func _build_battle_damage() -> void:
	pass


func _build_distant_mountains() -> void:
	var rock_material:=StandardMaterial3D.new()
	rock_material.albedo_texture=load("res://assets/textures/battlefield/rock_ground_diff.jpg")
	rock_material.normal_enabled=true
	rock_material.normal_texture=load("res://assets/textures/battlefield/rock_ground_nor_gl.jpg")
	rock_material.roughness=0.94
	rock_material.uv1_scale=Vector3.ONE*2
	for i in 160:
		var x:=rng.randf_range(-6500,6500)
		var z:=rng.randf_range(-4800,4800)
		if absf(x-_river_x(z))<240 or _near_main_road(x,z,60) or _tributary_water(x,z): continue
		var p:=Vector3(x,surface_height(x,z),z)
		var rock:=MeshInstance3D.new()
		var mesh:=SphereMesh.new()
		mesh.radial_segments=7
		mesh.rings=4
		mesh.radius=1
		mesh.height=2
		rock.mesh=mesh
		rock.scale=Vector3(rng.randf_range(8,22),rng.randf_range(5,13),rng.randf_range(8,20))
		rock.rotation=Vector3(rng.randf()*0.3,rng.randf()*TAU,rng.randf()*0.3)
		rock.position=p
		rock.material_override=rock_material
		rock.name="Outcrop%d"%i
		add_child(rock)


func _build_ground_forces() -> void:
	# Three squads per platoon, three platoons per company, eight independent soldiers per squad.
	for side in 1:
		var allied := side == 0
		for company in (3 if allied else 5):
			for platoon in 3:
				for squad_index in 3:
					var org_id := organizations.size()
					organizations.append({"company":company,"platoon":platoon,"squad":squad_index,"allied":allied,"members":[]})
					var base := Vector3(-1250-company%2*100-platoon*130,0,-650+company*520+squad_index*110)
					if not allied: base = Vector3(520+company%2*620+platoon*140,0,-900+company/2*670+squad_index*110)
					if not allied and company==4: base = Vector3(1850+platoon*130,0,-300+squad_index*150)
					for soldier in 8:
						var kind := "rifle"
						if soldier==5: kind="mg"
						if soldier==6: kind=["engineer","mortar","assault"][platoon]
						if soldier==7: kind=["antitank","medic","radio"][squad_index]
						var p := base+Vector3(-(soldier/4)*22,0,(soldier%4-1.5)*16)
						_spawn_individual(p,allied,kind,company,platoon,org_id,soldier)
			_spawn_individual(Vector3(-950,0,-550+company*520) if allied else Vector3(1000+company%2*450,0,-700+company/2*650),allied,"tank",company,3,-1,0)
	# Reinforcement infantry: 400 people total, plus attached equipment.
	for company in [3,4]:
		for platoon in 3:
			for squad_index in 3:
				var org_id:=organizations.size()
				organizations.append({"company":company,"platoon":platoon,"squad":squad_index,"allied":true,"members":[]})
				for soldier in 8:
					var kind: String=["rifle","rifle","rifle","sniper","mg","antitank","medic","mortar"][soldier]
					_spawn_individual(Vector3(-1900-platoon*115-(soldier/4)*22,0,-650+(company-3)*900+squad_index*105+(soldier%4)*17),true,kind,company,platoon,org_id,soldier)
	for squad_index in 5:
		var org_id:=organizations.size()
		organizations.append({"company":5,"platoon":0,"squad":squad_index,"allied":true,"members":[]})
		for soldier in 8:
			_spawn_individual(Vector3(-2400-(soldier/4)*22,0,-450+squad_index*160+(soldier%4)*17),true,["mortar","medic","engineer","radio","sniper"][squad_index],5,0,org_id,soldier)
	var equipment: Array=["light_tank","heavy_tank","apc","recon","mortar_gun","mortar_gun","mortar_gun","mortar_gun","mortar_gun","mortar_gun","howitzer","spg","mlrs","aa","supply","command","repair","fuel"]
	var attachments: Array=[3,4,1,0,0,1,2,3,4,4,2,3,4,2,0,1,3,4]
	for i in equipment.size():
		_spawn_individual(Vector3(-1050-(i%4)*100,0,1050+(i/4)*95),true,equipment[i],attachments[i],3,-1,0)
	_spawn_individual(Vector3(-6000,120,-2700),true,"attack_plane",5,3,-1,0)
	var original_count:=squads.size()
	var original_positions: Array[Vector3]=[]
	for id in original_count: original_positions.append(squads[id].home)
	# Three independent sectors on each bank; aircraft remain at the airfield.
	for sector in 3:
		var org_map: Dictionary={}
		for id in original_count:
			var template: Dictionary=squads[id]
			if sector>0:
				var org_id: int=template.org
				if org_id>=0 and not org_map.has(org_id):
					org_map[org_id]=organizations.size()
					var organization: Dictionary=organizations[org_id].duplicate(true)
					organization.members=[]
					organizations.append(organization)
				_spawn_individual(template.home,true,template.kind,template.company,template.platoon,int(org_map.get(org_id,-1)),template.soldier)
			var u: Dictionary=template if sector==0 else squads.back()
			u.sector=sector
			if u.kind=="attack_plane":
				u.node.position=Vector3(-6000+sector*180,122,-2700)
			else:
				var base: Vector3=original_positions[id]
				var p:=Vector3(base.x-(650 if sector!=0 else 0),0,base.z*0.75+[-100.0,-3200.0,2500.0][sector])
				p.x=clampf(p.x,-6500,-650)
				u.node.position=Vector3(p.x,surface_height(p.x,p.z),p.z)
			u.home=u.node.position
	# Mirror the complete roster, including specialists, armor, logistics and aircraft.
	var allied_count:=squads.size()
	var mirror_orgs: Dictionary={}
	for id in allied_count:
		var u: Dictionary=squads[id]
		var org_id: int=u.org
		if org_id>=0 and not mirror_orgs.has(org_id):
			mirror_orgs[org_id]=organizations.size()
			organizations.append({"company":u.company,"platoon":u.platoon,"squad":organizations[org_id].squad,"allied":false,"members":[]})
		var p: Vector3=u.node.position
		p.x=-p.x
		_spawn_individual(p,false,u.kind,u.company,u.platoon,int(mirror_orgs.get(org_id,-1)),u.soldier)
		squads.back().sector=u.get("sector",0)
	# Relocate existing headquarters staff and a reserve platoon, without adding troops.
	for unit in squads:
		if unit.allied or unit.get("sector",0)!=0: continue
		if unit.kind=="command" or (unit.company==4 and unit.platoon==2 and unit.org>=0):
			var offset:=Vector3(130,0,190) if unit.kind=="command" else Vector3(-180+(unit.soldier/4)*55,0,(organizations[unit.org].squad-1)*190+(unit.soldier%4-1.5)*36)
			unit.node.position=Vector3(HEADQUARTERS.x,0,HEADQUARTERS.y)+offset
			unit.node.position.y=surface_height(unit.node.position.x,unit.node.position.z)
			unit.home=unit.node.position
			unit.hq_guard=true
	allied_initial=0
	enemy_initial=0
	for unit in squads:
		if unit.allied: allied_initial+=1
		else: enemy_initial+=1


func _spawn_individual(p: Vector3, allied: bool, kind: String, company: int, platoon: int, org_id: int, soldier: int) -> void:
	var root_node: Node3D=CharacterBody3D.new() if kind=="attack_plane" else Node3D.new()
	root_node.name = "Unit_%04d_%s" % [squads.size(),kind]
	add_child(root_node)
	root_node.position = Vector3(p.x,surface_height(p.x,p.z),p.z)
	var model := Models.create(kind,allied) if not kind in Models.INFANTRY else Node3D.new()
	root_node.add_child(model)
	if kind in ["tank","light_tank","heavy_tank"]:
		model.scale=Vector3(0.78,0.5,0.56)
		for part_name in ["TankRig/Chassis","TankRig/Tracks","TankRig/Turret"]:
			var part: Node3D=model.get_node_or_null(part_name)
			if part: _merge_static_parts(part)
	elif not kind in Models.INFANTRY:
		_merge_static_parts(model)
	var ring := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius=25 if kind=="tank" else 5.5
	mesh.outer_radius=27 if kind=="tank" else 6.3
	mesh.rings=16
	mesh.ring_segments=4
	ring.mesh=mesh
	ring.material_override=Models.material("blue" if allied else "red")
	ring.position.y=1
	ring.visible=false
	root_node.add_child(ring)
	var spec: Dictionary = SPECS[kind]
	var hp: float=spec.hp if not kind in Models.INFANTRY else 100.0
	var id := squads.size()
	squads.append({"node":root_node,"model":model,"detailed_ready":not kind in Models.INFANTRY,"ring":ring,"allied":allied,"kind":kind,"company":company,"platoon":platoon,"org":org_id,"soldier":soldier,
		"hp":hp,"max_hp":hp,"suppression":0.0,"cooldown":rng.randf_range(0,2),"path":PackedVector3Array(),"waypoint":0,"queue":[],"target":-1,"building":-1,"home":root_node.position,
		"hold":false,"march":true,"focus":false,"alive":true,"heading":Vector3.RIGHT if allied else Vector3.LEFT,"state":"待命","stance":"auto","walk_phase":rng.randf()*TAU,"moved":false,"resting":false,"last_hit":-100.0,"heal_flash":0.0,"bombard":false,"fire_position":Vector3.ZERO})
	if org_id>=0: organizations[org_id].members.append(id)
	Weapons.initialize(squads[id])
	if kind=="attack_plane":
		squads[id].airspeed=0.0
		squads[id].throttle=0.0
		squads[id].flight_pitch=0.0
		squads[id].bank=0.0


func _spawn_squad(p: Vector3, allied: bool, kind: String, company: int) -> void:
	_spawn_individual(p,allied,kind,company,0,-1,0)


func _set_model_owners(node: Node, owner_node: Node) -> void:
	for child in node.get_children():
		child.owner = owner_node
		_set_model_owners(child, owner_node)


func _make_building(base: Vector3, footprint: Vector2, height: float, style: int) -> void:
	var root := Node3D.new()
	root.name = "DestructibleHouse%02d" % structures.size()
	root.position = base
	add_child(root)
	var intact := Node3D.new()
	intact.name = "Intact"
	root.add_child(intact)
	var h := clampf(height * 0.50, 28.0, 78.0)
	var facade: Material=materials["concrete"] if style%3==0 else materials["concrete_dark"] if style%3==1 else materials["bark"]
	_box("Foundation", Vector3(0, 3, 0), Vector3(footprint.x + 5, 6, footprint.y + 5), materials["concrete_dark"], intact)
	_box("Masonry", Vector3(0, h * 0.5, 0), Vector3(footprint.x, h, footprint.y), facade, intact)
	for side in [-1, 1]:
		if style<3:
			var roof := _box("RoofSlope", Vector3(side * footprint.x * 0.25, h + footprint.x * 0.12, 0), Vector3(footprint.x * 0.60, 4, footprint.y + 10), materials["red"] if style == 1 else materials["army_dark"], intact)
			roof.rotation.z = -side * 0.43
		for row in maxi(1, int(h / 23.0)):
			for col in 3:
				_box("Window", Vector3((col - 1) * footprint.x * 0.27, 14 + row * 22, side * (footprint.y * 0.5 + 0.6)), Vector3(8, 11, 1.4), materials["glass"], intact)
		for col in 2:
			_box("SideWindow", Vector3(side * (footprint.x * 0.5 + 0.6), 15, (col - 0.5) * footprint.y * 0.45), Vector3(1.4, 11, 8), materials["glass"], intact)
	_box("Door", Vector3(0, 9, footprint.y * 0.5 + 0.8), Vector3(10, 18, 2), materials["bark"], intact)
	if style<3: _box("Chimney", Vector3(footprint.x * 0.25, h + 13, -footprint.y * 0.24), Vector3(9, 24, 9), materials["concrete_dark"], intact)
	if style==3:
		_box("FlatRoof",Vector3(0,h+2,0),Vector3(footprint.x+5,4,footprint.y+5),materials.concrete_dark,intact)
		for side in [-1,1]: _box("Parapet",Vector3(side*footprint.x*0.49,h+6,0),Vector3(3,8,footprint.y),facade,intact)
	elif style==4:
		for bay in 3:
			var roof:=_box("WorkshopSawRoof",Vector3((bay-1)*footprint.x/3,h+5,0),Vector3(footprint.x*0.36,3,footprint.y+4),materials.steel,intact)
			roof.rotation.z=0.25
		_box("LoadingDoor",Vector3(0,14,footprint.y*0.5+1.5),Vector3(footprint.x*0.6,28,2),materials.steel,intact)
	elif style==5:
		var roof:=_box("LeanToRoof",Vector3(0,h+5,0),Vector3(footprint.x+10,4,footprint.y+8),materials.bark,intact)
		roof.rotation.z=0.14
	if style==1:
		_box("PorchAwning",Vector3(0,21,footprint.y*0.5+10),Vector3(footprint.x*0.65,3,22),materials.bark,intact)
		for side in [-1,1]: _box("PorchPost",Vector3(side*footprint.x*0.27,10,footprint.y*0.5+18),Vector3(2,20,2),materials.bark,intact)
	elif style==2:
		_box("BarnDoor",Vector3(0,13,footprint.y*0.5+1.2),Vector3(footprint.x*0.52,26,2),materials.bark,intact)
		for side in [-1,1]: _box("WallButtress",Vector3(side*footprint.x*0.5,h*0.5,0),Vector3(7,h,7),materials.concrete_dark,intact)
	for side in [-1,1]:
		for col in 3:
			var wx: float=(col-1)*footprint.x*0.27
			_box("WindowSill",Vector3(wx,8,side*(footprint.y*0.5+1.2)),Vector3(11,1.8,3),materials["concrete_dark"],intact)
		_box("Eaves",Vector3(0,h-1,side*(footprint.y*0.5+1.5)),Vector3(footprint.x+6,2.0,3),materials["bark"],intact)
		for tile in (range(-3,4) if style<3 else []):
			_box("RoofSeam",Vector3(side*footprint.x*0.25,h+footprint.x*0.12+2,tile*footprint.y/7),Vector3(footprint.x*0.58,0.5,0.7),materials["concrete_dark"],intact).rotation.z=-side*0.43
	var rubble := Node3D.new()
	rubble.name = "Rubble"
	root.add_child(rubble)
	rubble.visible = false
	for i in 12:
		var fragment := _box("BrokenMasonry", Vector3(rng.randf_range(-footprint.x * 0.48, footprint.x * 0.48), rng.randf_range(2, 7), rng.randf_range(-footprint.y * 0.48, footprint.y * 0.48)), Vector3(rng.randf_range(9, 22), rng.randf_range(4, 14), rng.randf_range(9, 22)), materials["concrete_dark"], rubble)
		fragment.rotation = Vector3(rng.randf() * 0.5, rng.randf() * PI, rng.randf() * 0.4)
	_box("BrokenWall", Vector3(-footprint.x * 0.43, 9, 0), Vector3(6, 18, footprint.y * 0.8), materials["concrete"], rubble)
	_merge_static_parts(intact)
	_merge_static_parts(rubble)
	structures.append({"node": root, "intact": intact, "rubble": rubble, "hp": 240.0,
		"max_hp": 240.0, "pos": base, "size": footprint, "height": h, "destroyed": false,"collapsing":false})
	physical_cover.add_box(root,Vector3(0,h*0.5,0),Vector3(footprint.x,h,footprint.y),structures.size()-1)


func _build_city() -> void:
	for center in [Vector2(780,680),Vector2(1500,-850),Vector2(-1850,-1050),Vector2(-1950,1000),Vector2(3600,1500),Vector2(-3600,1500),Vector2(4400,-1100),Vector2(-4400,-1100),Vector2(2700,3100),Vector2(-2700,3100)]:
		for i in 10:
			var t:=float(i)/9
			var lane:=Vector2(-440+t*880,sin(t*PI*1.5)*150)
			var p: Vector2=center+lane+Vector2(rng.randf_range(-18,18),(-1 if i%2==0 else 1)*rng.randf_range(90,160))
			if _near_main_road(p.x,p.y,90): continue
			var footprint:=Vector2(rng.randf_range(45,75),rng.randf_range(40,65))
			var style:=i%6
			var height:=rng.randf_range(22,34) if style in [2,5] else rng.randf_range(35,65) if style in [0,1] else rng.randf_range(55,90)
			_make_building(Vector3(p.x,_terrain_height(p.x,p.y),p.y),footprint,height,style)
			var b: Dictionary=structures.back()
			var angle:=atan(cos(t*PI*1.5)*150*PI*1.5/880)+rng.randf_range(-0.13,0.13)
			b.node.rotation.y=-angle
			b.physical_size=footprint
			b.size=Vector2(absf(cos(angle))*footprint.x+absf(sin(angle))*footprint.y,absf(sin(angle))*footprint.x+absf(cos(angle))*footprint.y)
		for i in 60:
			var t:=float(i)/59
			var p: Vector2=center+Vector2(-500+t*1000,sin(t*PI*1.5)*150)
			var road:=_box("VillageLane",Vector3(p.x,surface_height(p.x,p.y)+0.4,p.y),Vector3(20,0.6,22),materials.road_edge)
			road.rotation.y=-atan(cos(t*PI*1.5)*150*PI*1.5/1000)
	_make_command_tower(Vector3.ZERO)
	_build_site_architecture()

func _build_site_architecture() -> void:
	for site in economy.sites():
		if site.resource=="base": continue
		var p: Vector2=site.p+Vector2(240,-90)
		var base:=Vector3(p.x,surface_height(p.x,p.y),p.y)
		match site.resource:
			"food":
				_make_building(base,Vector2(105,72),42,2)
				var silo:=_cylinder("FarmSilo",base+Vector3(100,28,0),20,56,materials.steel)
				physical_cover.add_box(silo,Vector3.ZERO,Vector3(32,56,32))
				for row in 12:
					var x: float=p.x-120+row*16
					_box("PlantedField",Vector3(x,surface_height(x,p.y+160)+0.8,p.y+160),Vector3(8,1.6,130),materials.army_dark)
			"ammo":
				_make_building(base,Vector2(112,80),38,3)
				for i in 4:
					var crate:=_box("DepotCargo",base+Vector3(85,8,-45+i*24),Vector3(22,16,18),materials.bark)
					physical_cover.add_box(crate,Vector3.ZERO,Vector3(22,16,18))
			"parts": _make_building(base,Vector2(135,88),58,4)
			"fuel":
				_make_building(base,Vector2(65,48),28,5)
				for i in 3:
					var tank:=_cylinder("OilStorageTank",base+Vector3(110,25,i*65-65),25,50,materials.steel)
					physical_cover.add_box(tank,Vector3.ZERO,Vector3(42,50,42))


func _make_command_tower(_base: Vector3) -> void:
	var base := Vector3(HEADQUARTERS.x, surface_height(HEADQUARTERS.x, HEADQUARTERS.y), HEADQUARTERS.y)
	_make_building(base + Vector3(0, 0, -120), Vector2(110, 80), 145, 1)
	_cylinder("HeadquartersMast", base + Vector3(0, 90, -120), 2, 100, materials["steel"])


func _build_objectives() -> void:
	var sites: Array=[{"name": "北岭观察哨", "p": Vector2(530, -1100)}, {"name": "南桥据点", "p": Vector2(330, 430)}, {"name": "敌方后方司令部", "p": HEADQUARTERS}]
	sites.append_array(economy.sites())
	for item in sites:
		var p: Vector2 = item.p
		var at := Vector3(p.x, surface_height(p.x, p.y), p.y)
		_cylinder("ObjectivePole", at + Vector3.UP * 46, 2, 92, materials["steel"])
		var flag := _box("ObjectiveFlag", at + Vector3(18, 82, 0), Vector3(36, 24, 2), materials["red"])
		var label := Label3D.new()
		label.text = item.name
		label.position = at + Vector3.UP * 118
		label.font_size = 42
		label.pixel_size = 0.6
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		add_child(label)
		objectives.append({"name": item.name, "pos": at, "progress": 0.0, "owner": false, "flag": flag,"label":label,"contested":false,"rewarded":false,"sector":sector_of_z(at.z)})
		if item.has("resource"):
			objectives.back().merge({"resource":item.resource,"side":item.side,"control":item.side*30.0,"owner":item.side==1},true)


func _build_terrain() -> void:
	super._build_terrain()
	_terrain_grid.resize((TERRAIN_COLS+1)*(TERRAIN_ROWS+1))
	for z in TERRAIN_ROWS+1:
		for x in TERRAIN_COLS+1:
			_terrain_grid[z*(TERRAIN_COLS+1)+x]=_height_vertex(float(x)*WORLD_X/TERRAIN_COLS-WORLD_X*0.5,float(z)*WORLD_Z/TERRAIN_ROWS-WORLD_Z*0.5)

func _natural_surface(x: float,z: float) -> float:
	# Match the actual terrain triangles, not a separate noise sample between vertices.
	var dx:=WORLD_X/float(TERRAIN_COLS)
	var dz:=WORLD_Z/float(TERRAIN_ROWS)
	var gx: float=(x+WORLD_X*0.5)/dx
	var gz: float=(z+WORLD_Z*0.5)/dz
	var x0: float=floorf(gx)*dx-WORLD_X*0.5
	var z0: float=floorf(gz)*dz-WORLD_Z*0.5
	var tx:=gx-floorf(gx)
	var tz:=gz-floorf(gz)
	if not _terrain_grid.is_empty() and gx>=0 and gx<TERRAIN_COLS and gz>=0 and gz<TERRAIN_ROWS:
		var index:=int(gz)*(TERRAIN_COLS+1)+int(gx)
		var first:=_terrain_grid[index]
		var last:=_terrain_grid[index+TERRAIN_COLS+2]
		if tx>=tz: return first*(1-tx)+_terrain_grid[index+1]*(tx-tz)+last*tz
		return first*(1-tz)+_terrain_grid[index+TERRAIN_COLS+1]*(tz-tx)+last*tx
	var h00:=_height_vertex(x0,z0)
	var h11:=_height_vertex(x0+dx,z0+dz)
	if tx>=tz: return h00*(1-tx)+_height_vertex(x0+dx,z0)*(tx-tz)+h11*tz
	return h00*(1-tz)+_height_vertex(x0,z0+dz)*(tz-tx)+h11*tx


func _road_surface(x: float,z: float,along_x: bool,center: float) -> float:
	var key:=Vector4i(roundi(x) if along_x else 0,0 if along_x else roundi(z),int(along_x),roundi(center))
	if not _road_height_cache.has(key):
		if _road_height_cache.size()>80000: _road_height_cache.clear()
		_road_height_cache[key]=_road_surface_uncached(x,z,along_x,center)
	return _road_height_cache[key]

func _road_surface_uncached(x: float,z: float,along_x: bool,center: float) -> float:
	var h := -INF
	for offset in [-25.0,-24.0,-18.0,0.0,18.0,24.0,25.0]:
		h=maxf(h,_natural_surface(x,center+offset) if along_x else _natural_surface(center+offset,z))
	if along_x:
		var d := absf(x-_river_x(center))
		if d<=RIVER_DECK_HALF_X: return 20.1
		# Match the deck with a continuous approach instead of a height step.
		if d<600:
			var bank_x:=_river_x(center)+signf(x-_river_x(center))*600
			var bank:=-INF
			for offset in [-25.0,-24.0,-18.0,0.0,18.0,24.0,25.0]:
				bank=maxf(bank,_natural_surface(bank_x,center+offset))
			return lerpf(20.1,bank+3,(d-RIVER_DECK_HALF_X)/405)
	return h+3.0


func _terrain_height(x: float,z: float) -> float:
	var height:=super._terrain_height(x,z)
	for peak in [Vector4(-1300,850,220,600),Vector4(1700,1800,310,750),Vector4(-2800,-1700,260,650),Vector4(3100,700,340,850)]:
		height+=peak.z*exp(-Vector2(x-peak.x,z-peak.y).length_squared()/(peak.w*peak.w))
	if absf(x)>900 and absf(x)<6500:
		height=_channel_height(x,z,absf(z-_tributary_z(x)),TRIBUTARY_HALF_WIDTH,
				TRIBUTARY_SURFACE_Y,TRIBUTARY_BED_Y,height)
	var base_distance:=maxf(absf(absf(x)-5300)/1250,absf(z+2700)/650)
	if base_distance<1.3: return lerpf(120,height,smoothstep(1.0,1.3,base_distance))
	# Grade the terrain with the approach road so outer-bank cliffs cannot bury it.
	for bridge_z in BRIDGES:
		if absf(z-bridge_z)>70: continue
		var river_x:=_river_x(bridge_z)
		var distance:=absf(x-river_x)
		if distance>RIVER_DECK_HALF_X and distance<600:
			var bank:=super._terrain_height(river_x+signf(x-river_x)*600,bridge_z)
			var ramp:=lerpf(17.1,bank,(distance-RIVER_DECK_HALF_X)/405)
			return lerpf(ramp,height,smoothstep(RIVER_DECK_HALF_Z,70.0,absf(z-bridge_z)))
	return height


func surface_height(x: float,z: float) -> float:
	if _tributary_bridge(x,z): return 40.0
	for bz in BRIDGES:
		if absf(z-bz)<=RIVER_DECK_HALF_Z and absf(x)<=2880: return _road_surface(x,z,true,bz)
	for rx in [390.0,610.0,830.0,1030.0,1450.0]:
		if absf(x-rx)<=20 and absf(z)<=1600: return _road_surface(x,z,false,rx)
	return _natural_surface(x,z)


func cell_at(p: Vector3) -> Vector2i:
	return Vector2i(roundi((p.x + WORLD_X * 0.5) / CELL), roundi((p.z + WORLD_Z * 0.5) / CELL))


func _build_navigation() -> void:
	navigation.region = Rect2i(0, 0, int(WORLD_X / CELL) + 1, int(WORLD_Z / CELL) + 1)
	navigation.cell_size = Vector2(CELL, CELL)
	navigation.offset = Vector2(-WORLD_X * 0.5, -WORLD_Z * 0.5)
	navigation.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	navigation.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	navigation.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	navigation.update()
	_block_stride = navigation.region.size.x
	_cell_block.resize(navigation.region.size.x * navigation.region.size.y)
	for p in forest_positions:
		woods[cell_at(p)] = true
	for z in navigation.region.size.y:
		for x in navigation.region.size.x:
			_refresh_cell(Vector2i(x, z))
	for u in squads:
		if u.kind=="attack_plane": continue
		var c := _nearest_open(cell_at(u.node.position))
		var p: Vector2 = navigation.get_point_position(c)
		if navigation.is_point_solid(cell_at(u.node.position)):
			u.node.position = Vector3(p.x, surface_height(p.x, p.y), p.y)
		_ground_unit(u, 1.0)
		u.home = u.node.position


func _refresh_cell(c: Vector2i) -> void:
	if not navigation.is_in_boundsv(c): return
	var p: Vector2 = navigation.get_point_position(c)
	var code := _water_block_code(p.x, p.y)
	# 桥面格不再受工事与建筑影响。桥是固定可通行的设施，但引道旁的房子与箱型障碍
	# 会把桥头格重新判成实心，玩家明明对准桥却过不去。
	var deck := _on_bridge_deck(p.x, p.y)
	if code == BLOCK_NONE and not deck:
		if physical_cover != null and physical_cover.blocks(Vector3(p.x, surface_height(p.x, p.y), p.y), 8):
			code = BLOCK_COVER
		for b in _near_structures(Vector3(p.x, 0, p.y), 80):
			if not b.destroyed and absf(p.x - b.pos.x) < b.size.x * 0.5 + 24 and absf(p.y - b.pos.z) < b.size.y * 0.5 + 24:
				code = BLOCK_BUILDING
				break
	var h := _terrain_height(p.x, p.y)
	var grade := maxf(absf(h - _terrain_height(p.x + CELL, p.y)), absf(h - _terrain_height(p.x, p.y + CELL))) / CELL
	if code == BLOCK_NONE and grade > 1.5: code = BLOCK_SLOPE
	navigation.set_point_solid(c, code != BLOCK_NONE)
	navigation.set_point_weight_scale(c, 1.0 + grade * 2.0 + (0.8 if woods.has(c) else 0.0))
	_cell_block[c.y * _block_stride + c.x] = code


# 通行判定仍然只有 river_block 一处真相，这里只负责解释"为什么过不去"。
func _water_block_code(x: float, z: float) -> int:
	if not river_block(x, z): return BLOCK_NONE
	return BLOCK_TRIBUTARY if _tributary_water(x, z) else BLOCK_WATER


func _on_bridge_deck(x: float, z: float) -> bool:
	if absf(x - _river_x(z)) > RIVER_DECK_HALF_X: return false
	for bz in BRIDGES:
		if absf(z - bz) <= RIVER_DECK_HALF_Z: return true
	return false


func _block_code_at(c: Vector2i) -> int:
	if not navigation.is_in_boundsv(c): return BLOCK_EDGE
	return _cell_block[c.y * _block_stride + c.x]


# 搜索半径从 15 格提到 40 格，并按切比雪夫环由内向外扩张，取的是真正的最近可走点。
# 旧版在开阔地被连片建筑挡死时直接返回 (-1,-1)，route() 静默 return false，玩家毫不知情。
const OPEN_SEARCH_RADIUS := 40


func _nearest_open(c: Vector2i) -> Vector2i:
	var found: Vector2i = _nearest_open_snap(c)["cell"]
	return found


func _nearest_open_snap(c: Vector2i) -> Dictionary:
	c.x = clampi(c.x, 0, navigation.region.size.x - 1)
	c.y = clampi(c.y, 0, navigation.region.size.y - 1)
	if not navigation.is_point_solid(c): return {"cell": c, "snap": 0.0}
	for radius in range(1, OPEN_SEARCH_RADIUS + 1):
		var best := Vector2i(-1, -1)
		var best_distance := INF
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				if maxi(absi(x), absi(y)) != radius: continue
				var test := c + Vector2i(x, y)
				if not navigation.is_in_boundsv(test) or navigation.is_point_solid(test): continue
				var distance := float(Vector2(x, y).length())
				if distance < best_distance:
					best_distance = distance
					best = test
		if best.x >= 0: return {"cell": best, "snap": best_distance * CELL}
	return {"cell": Vector2i(-1, -1), "snap": INF}


func route(u: Dictionary,destination: Vector3) -> bool:
	if u.kind=="attack_plane":
		u.path=PackedVector3Array([destination])
		u.waypoint=0
		return true
	u.erase("pending_route")
	u.route_reason=""
	var start_info:=_nearest_open_snap(cell_at(u.node.position))
	var end_info:=_nearest_open_snap(cell_at(destination))
	var start: Vector2i=start_info["cell"]
	var end: Vector2i=end_info["cell"]
	if start.x<0:
		u.route_reason="出发点被围死"
		return false
	if end.x<0:
		u.route_reason="目标位于连续实心区内"
		return false
	# 点在主河里就不做吸附：吸附会把部队悄悄送到对岸甚至下游的桥上，玩家完全看不出为什么。
	# 只允许吸附半格内的浅沿，真正落到河心的点必须明确拒绝并说清"只有桥能过"。
	var dest_water:=_water_block_code(destination.x,destination.z)
	if dest_water!=BLOCK_NONE and float(end_info["snap"])>CELL:
		u.route_reason=str(BLOCK_TEXT[dest_water])
		return false
	if float(end_info["snap"])>ROUTE_SNAP_NOTICE_METERS:
		notice="目标点不可通行，已修正到 %dm 外的可走点"%int(end_info["snap"])
	var endpoint:=Vector3(destination.x,surface_height(destination.x,destination.z),destination.z)
	if end!=cell_at(destination):
		var open: Vector2=navigation.get_point_position(end)
		endpoint=Vector3(open.x,surface_height(open.x,open.y),open.y)
	var path:=PackedVector3Array()
	if clear_walk_segment(u.node.position,endpoint):
		path.append(endpoint)
	else:
		var cache_key:=Vector4i(start.x,start.y,end.x,end.y)
		var points: PackedVector2Array
		if _path_cache.has(cache_key): points=_path_cache[cache_key]
		else:
			points=navigation.get_point_path(start,end)
			if _path_cache.size()>2048: _path_cache.clear()
			_path_cache[cache_key]=points
		if points.is_empty():
			u.route_reason=_destination_reason(destination)
			return false
		var raw:=PackedVector3Array()
		for p in points: raw.append(Vector3(p.x,surface_height(p.x,p.y),p.y))
		raw.append(endpoint)
		var current: Vector3=u.node.position
		var index:=0
		while index<raw.size():
			var furthest:=index
			# Exponential look-ahead avoids repeatedly tracing every prefix of a long route.
			var stride:=1
			var blocked_at:=raw.size()
			while furthest<raw.size()-1:
				var next:=mini(raw.size()-1,index+stride)
				if clear_walk_segment(current,raw[next]):
					furthest=next
					stride*=2
				else:
					blocked_at=next
					break
			var low:=furthest+1
			var high:=blocked_at-1
			while low<=high:
				var mid: int=(low+high)/2
				if clear_walk_segment(current,raw[mid]): furthest=mid; low=mid+1
				else: high=mid-1
			path.append(raw[furthest])
			current=raw[furthest]
			index=furthest+1
	u.path=path
	u.waypoint=0
	return true


# 失败原因直接进状态串，玩家不必去点日志就知道是谁走不过去、为什么走不过去。
func _route_state(u: Dictionary, ok: bool) -> String:
	if ok: return "移动"
	var reason: String = u.get("route_reason", "")
	return "无可达路线" if reason == "" else "无可达路线·" + reason


func clear_walk_segment(a: Vector3,b: Vector3) -> bool:
	var steps:=maxi(1,ceili(Vector2(a.x-b.x,a.z-b.z).length()/8.0))
	for i in range(1,steps+1):
		if _point_block_code(a.lerp(b,float(i)/steps))!=BLOCK_NONE: return false
	return true


# 只给诊断用：返回首个失败点的距离与原因。寻路本身走 clear_walk_segment，
# 这条路径分配字典无所谓，玩家看到"为什么过不去"才是目的。
func walk_segment_probe(a: Vector3,b: Vector3) -> Dictionary:
	var length:=Vector2(a.x-b.x,a.z-b.z).length()
	var steps:=maxi(1,ceili(length/8.0))
	for i in range(1,steps+1):
		var code:=_point_block_code(a.lerp(b,float(i)/steps))
		if code!=BLOCK_NONE:
			return {"ok":false,"reason":BLOCK_TEXT.get(code,"地形阻挡"),"blocked_at":length*float(i)/steps}
	return {"ok":true,"reason":"","blocked_at":0.0}


func _point_block_code(p: Vector3) -> int:
	var code:=_water_block_code(p.x,p.z)
	if code!=BLOCK_NONE: return code
	var c:=cell_at(p)
	if not navigation.is_in_boundsv(c): return BLOCK_EDGE
	if not navigation.is_point_solid(c): return BLOCK_NONE
	code=_block_code_at(c)
	return BLOCK_TERRAIN if code==BLOCK_NONE else code


func direct_clear(a: Vector3,b: Vector3,radius: float) -> bool:
	# Physical bridge deck clearance must not use the 40 m navigation cell margin.
	var steps:=maxi(1,ceili(_flat_distance(a,b)/6))
	var houses:=_near_structures((a+b)*0.5,_flat_distance(a,b)*0.5+radius)
	for i in range(1,steps+1):
		var p:=a.lerp(b,float(i)/steps)
		if physical_cover.blocks(p,radius): return false
		if absf(p.x)>WORLD_X/2-radius or absf(p.z)>WORLD_Z/2-radius: return false
		if absf(p.x-_river_x(p.z))<_river_width(p.z) or _tributary_water(p.x,p.z):
			var bridge:=false
			for z in BRIDGES:
				if absf(p.z-z)+radius<=RIVER_DECK_HALF_Z: bridge=true
			if not bridge: return false
		for house in houses:
			var local: Vector3=house.node.to_local(p)
			var physical: Vector2=house.get("physical_size",house.size)
			if not house.destroyed and absf(local.x)<physical.x/2+radius and absf(local.z)<physical.y/2+radius: return false
		if absf(surface_height(p.x,p.z)-surface_height(a.x,a.z))>maxf(6,_flat_distance(a,p)*1.5): return false
	return true


func _request_route(u: Dictionary,goal: Vector3) -> void:
	route_serial+=1
	u.pending_route=route_serial
	u.path=PackedVector3Array()
	u.waypoint=0
	u.route_requested_at=elapsed
	u.state="路线准备中"
	pending_routes.append({"unit":u,"goal":goal,"token":route_serial})


# 异步路线队列有反压，请求可能被丢弃或过期，单位会永远停在"路线准备中"假死。
# 这里做超时兜底，扫描本身用游标摊薄，不每帧全量遍历 2500 个单位。
func _sweep_stalled_routes() -> void:
	if squads.is_empty(): return
	var count:=mini(640,squads.size())
	for i in range(count):
		var u: Dictionary=squads[(_stall_cursor+i)%squads.size()]
		if not u.alive or u.state!="路线准备中": continue
		if u.has("pending_route"): continue
		if elapsed-float(u.get("route_requested_at",0.0))>ROUTE_STALL_SECONDS: u.state="待命"
	_stall_cursor=(_stall_cursor+count)%squads.size()


func _drain_routes() -> void:
	var start:=Time.get_ticks_usec()
	var completed:=0
	while not pending_routes.is_empty() and completed<32 and Time.get_ticks_usec()-start<1800:
		var request: Dictionary=pending_routes.pop_front()
		var u: Dictionary=request.unit
		if not u.alive or u.get("pending_route",-1)!=request.token: continue
		var ok:=route(u,request.goal)
		u.state=_route_state(u,ok)
		completed+=1
		if Time.get_ticks_usec()-start>1800: break


func begin_route_plan() -> void:
	if selected.is_empty(): return
	dragging=false
	support_target_mode=""
	route_planning=true
	planned_points.clear()
	route_preview.clear()
	_reset_route_segments()
	planned_members.assign(selected)
	notice="路线规划中 · 左键加路标，右键确认，退格撤销，Esc 取消"


func _reset_route_segments() -> void:
	route_segment_ok.clear()
	route_segment_reason.clear()
	route_segment_paths.clear()
	route_segment_starts.clear()


func add_route_point(point: Vector3) -> void:
	if planned_points.size()>=ROUTE_MAX_POINTS:
		notice="路标已达 %d 个上限"%ROUTE_MAX_POINTS
		return
	var start: Vector3=squads[planned_members[0]].node.position if planned_points.is_empty() else planned_points[-1]
	# probe 只是承载 path 的壳，route() 会读 kind 并写 path，缺键在 Dictionary 上会直接报错。
	var probe: Dictionary={"node":Node3D.new(),"kind":"rifle"}
	probe.node.position=start
	var valid:=route(probe,point)
	var reason: String=probe.get("route_reason","")
	var blocked_at:=-1.0
	if not valid:
		if reason=="":
			var segment: Dictionary=walk_segment_probe(start,point)
			reason=str(segment.get("reason","路线断开"))
			blocked_at=float(segment.get("blocked_at",0.0))
	probe.node.free()
	route_segment_starts.append(start)
	route_segment_ok.append(valid)
	route_segment_reason.append("" if valid else reason)
	route_segment_paths.append(probe.path if valid else PackedVector3Array())
	planned_points.append(point)
	_rebuild_route_preview()
	if valid:
		notice="已规划 %d 个路标"%planned_points.size()
	elif blocked_at>=0.0:
		notice="第 %d 段不可达：%s（在 %dm 处）· 退格撤销该路标"%[planned_points.size(),reason,int(blocked_at)]
	else:
		notice="第 %d 段不可达：%s · 退格撤销该路标"%[planned_points.size(),reason]
	_warn_broken_segment()
	hud.queue_redraw()


# 加下一个路标会把上一个的提示冲掉，只要计划里还有断点就把它一直挂在提示上，
# 否则玩家会以为已经规划成功。
func _warn_broken_segment() -> void:
	var bad: int=route_segment_ok.find(false)
	if bad>=0 and not notice.contains("不可达"):
		notice += " · 但第 %d 段不可达：%s"%[bad+1,route_segment_reason[bad]]


func undo_route_point() -> void:
	if planned_points.is_empty(): return
	planned_points.remove_at(planned_points.size()-1)
	route_segment_ok.pop_back()
	route_segment_reason.pop_back()
	route_segment_paths.pop_back()
	route_segment_starts.pop_back()
	_rebuild_route_preview()
	notice="已撤销 1 个路标，剩余 %d 个"%planned_points.size()
	if not planned_points.is_empty():
		var bad: int=route_segment_ok.find(false)
		if bad>=0: notice="第 %d 段仍不可达：%s"%[bad+1,route_segment_reason[bad]]
	hud.queue_redraw()


func _rebuild_route_preview() -> void:
	route_preview.clear()
	for i in route_segment_paths.size():
		var path: PackedVector3Array=route_segment_paths[i]
		if path.is_empty(): continue
		if route_preview.is_empty(): route_preview.append(route_segment_starts[i])
		route_preview.append_array(path)


func commit_route_plan() -> void:
	if not route_planning or planned_points.is_empty(): return
	var bad: int=route_segment_ok.find(false)
	if bad>=0:
		# 中间段走不过去，后面的路标就全是空中楼阁；指出是哪一段、为什么，而不是禁止一切编辑。
		notice="第 %d 段不可达：%s · 撤销该路标或改点后才能确认"%[bad+1,route_segment_reason[bad]]
		return
	var previous:=selected.duplicate()
	selected.assign(planned_members)
	for i in planned_points.size(): issue_order(planned_points[i],i>0,-1,-1,true)
	selected.assign(previous)
	route_planning=false
	notice="已下达 %d 个顺序路标"%planned_points.size()
	planned_points.clear()
	route_preview.clear()
	_reset_route_segments()


func cancel_route_plan() -> void:
	route_planning=false
	planned_points.clear()
	route_preview.clear()
	_reset_route_segments()
	notice="已取消路线规划"


func formation_offset(i: int, count: int) -> Vector3:
	if count>48:
		var columns:=ceili(sqrt(float(count)))
		return Vector3((i/columns-float(ceili(float(count)/columns)-1)*0.5)*12,0,(i%columns-float(columns-1)*0.5)*12)
	match formation:
		1: return Vector3(-float(i)*15,0,0)
		2: return Vector3(-float(i/2)*16,0,(1 if i%2==0 else -1)*float((i+1)/2)*16)
	return Vector3(-float(i/12)*22,0,(float(i%12)-float(mini(count,12)-1)*0.5)*17)


func issue_order(destination: Vector3, append := false, target := -1, building := -1, deferred:=false, ai_source := "", quiet := false) -> void:
	if outcome != "" or selected.is_empty(): return
	# 司令部代打的命令走同一条管线，只是不抢指挥权；ai_source 同时给战报表明命令来源。
	if ai_source == "": mark_player_control(selected)
	var objective_id:=objective_at(destination)
	if objective_id>=0 and target<0:
		destination=objectives[objective_id].pos
		building=-1
	for group in task_groups:
		if selected.has(group.leader):
			group.active=true
			group.rally=destination
	var center := Vector3.ZERO
	for id in selected: center += squads[id].node.position
	center /= selected.size()
	var direction := destination - center
	var basis := Basis(Vector3.UP, atan2(-direction.z, direction.x))
	var assigned: Dictionary=tactics.layout(selected,destination,basis,objective_id>=0 and target<0)
	tactics.serial+=1
	var success := 0
	var failures:=0
	var route_reasons: Dictionary={}
	var firing_slots: Dictionary={}
	for i in selected.size():
		var u: Dictionary = squads[selected[i]]
		if not u.alive or u.get("possessed",false): continue
		if target>=0 and Ammo.armor_factor(u.kind,squads[target].kind)<=0:
			u.state="目标装甲无法击穿"
			continue
		u.manual_until=elapsed+4.0
		u.stance="auto"
		u.force_move=order_mode=="move"
		u.defend_pause=0.0
		u.resting=false
		u.bombard=false
		var goal: Vector3=assigned[selected[i]]
		if goal==Vector3.INF:
			failures+=1
			_tally_reason(route_reasons,"阵位排不下")
			continue
		if target>=0 or building>=0:
			var away: Vector3=goal-destination-direction.normalized()*maxf(200,weapon_range(u)*0.82)
			away.y=0
			goal=u.node.position if _flat_distance(u.node.position,destination)<=weapon_range(u)*0.92 else destination+away.normalized()*weapon_range(u)*0.82
			goal=tactics.open_slot(goal,firing_slots,36 if u.kind in Models.INFANTRY else 64,destination,weapon_range(u)*0.92)
			if goal==Vector3.INF:
				failures+=1
				_tally_reason(route_reasons,"射击位置已满")
				continue
		if append:
			u.queue.append({"pos": goal, "target": target, "building": building, "mode":order_mode,"formation_order":tactics.serial})
			success += 1
		else:
			u.formation_goal=goal
			u.formation_order=tactics.serial
			u.formation_pace=1.0
			u.queue.clear()
			u.target = target
			u.focus = target >= 0
			u.building = building
			u.hold = false
			u.march = target < 0 and building < 0
			u.state = "集火" if target>=0 else "爆破" if building>=0 else "移动" if u.march else "遇敌展开"
			if deferred or selected.size()>16:
				_request_route(u,goal)
				success+=1
			elif route(u, goal): success += 1
			else:
				failures+=1
				u.path=PackedVector3Array()
				u.state=_route_state(u,false)
				_tally_reason(route_reasons,u.get("route_reason",""))
	last_order_report={"accepted":success,"failed":failures}
	notice = ("追加行军节点" if append else ("集中攻击" if target >= 0 else "建筑爆破" if building >= 0 else "推进并还击")) + " · 接收 %d / 失败 %d" % [success,failures]
	var top:=_top_reason(route_reasons)
	if top!="": notice += " · 多为 "+top
	if deferred or selected.size()>16: notice += " · 路线异步计算中，失败的单位会显示原因"
	if not quiet: log_event((ai_source+" · " if ai_source!="" else "")+selection_scope()+"："+notice+(" · 突击班占点，其余外围警戒" if objective_id>=0 else " · 按班分配阵位"))
	_update_hud()


# A* 彻底走不通时，原因要看目标点自己为什么是实心，而不是直线方向上最先撞上什么：
# 后者在"绕行要过两座桥"的场景里会把玩家指向一条毫不相干的河。
func _destination_reason(at: Vector3) -> String:
	var code:=_water_block_code(at.x,at.z)
	if code==BLOCK_NONE: code=_block_code_at(cell_at(at))
	return str(BLOCK_TEXT.get(code,"无连通道路")) if code!=BLOCK_NONE else "无连通道路"


func _tally_reason(tally: Dictionary, reason: String) -> void:
	if reason == "": return
	tally[reason] = int(tally.get(reason, 0)) + 1


func _top_reason(tally: Dictionary) -> String:
	var best := ""
	var best_count := 0
	for reason in tally:
		if int(tally[reason]) > best_count:
			best_count = int(tally[reason])
			best = reason
	return best


func _process(delta: float) -> void:
	if hud == null: return
	var stamp:=Time.get_ticks_usec()
	_lod_tick+=delta
	if _lod_tick>0.1:
		_lod_tick=0
		_update_soldier_lod()
	stamp=_record_cost("lod",stamp)
	if not paused and outcome=="":
		fx.step(delta)
		_step_support(delta)
		_leader_timer+=delta
		if _leader_timer>1.5:
			_leader_timer=0
			_update_leaders()
	stamp=_record_cost("effects",stamp)
	for i in range(_effects.size() - 1, -1, -1):
		_effects[i].ttl -= delta
		if _effects[i].ttl <= 0:
			_effects[i].node.queue_free()
			_effects.remove_at(i)
	if not paused and outcome == "":
		_defer_visibility=true
		elapsed += delta
		_drain_routes()
		stamp=_record_cost("routes",stamp)
		_move_units(delta)
		stamp=_record_cost("movement_paths",stamp)
		_cache_clock+=delta
		if _cache_clock>=0.35:
			_cache_clock=0
			_spot_cache.clear()
			_sight_cache.clear()
		_drain_visibility()
		# Scan the whole force within one second, independently of rendering speed.
		var combat_count:=clampi(ceili(squads.size()*delta),40,256)
		_combat_step(delta,_combat_cursor,combat_count)
		_combat_cursor=(_combat_cursor+combat_count)%squads.size()
		_step_weapons(delta)
		stamp=_record_cost("combat",stamp)
		var intel_count:=clampi(ceili(squads.size()*delta/0.4),32,128)
		_update_intelligence(_intel_cursor,intel_count)
		_intel_cursor=(_intel_cursor+intel_count)%squads.size()
		stamp=_record_cost("intelligence",stamp)
		_tick += delta
		if _tick >= 0.25:
			var dt := minf(_tick, 0.4)
			_tick = 0.0
			_rebuild_unit_bins()
			_update_objectives(dt)
			_enemy_orders()
			_sweep_stalled_routes()
			var ai_stamp:=Time.get_ticks_usec()
			command_ai.step(dt)
			_record_cost("command_ai",ai_stamp)
			# 重设基准，指挥 AI 的耗时不再混进 objectives_ai。
			stamp=Time.get_ticks_usec()
		flush_reports()
	stamp=_record_cost("objectives_ai",stamp)
	if not paused: _sync_soldier_transforms()
	_hud_tick+=delta
	if _hud_tick>=0.2:
		_hud_tick=0
		_update_hud()
		hud.queue_redraw()
	_record_cost("hud",stamp)
	_defer_visibility=false

func _record_cost(label: String,start: int) -> int:
	var now:=Time.get_ticks_usec()
	frame_costs[label]=maxf(float(frame_costs.get(label,0)),(now-start)/1000.0)
	return now


func _move_units(delta: float) -> void:
	tactics.rebuild_traffic(delta)
	for u: Dictionary in squads:
		if not u.alive or u.get("possessed",false): continue
		var kind: String=u.kind
		if kind=="attack_plane":
			Flight.autopilot(self,u,delta)
			continue
		u.moved=false
		var node: Node3D=u.node
		var model: Node3D=u.model
		var waypoint: int=u.waypoint
		var path: PackedVector3Array=u.path
		var detailed: bool=u.detailed_ready and model.visible
		var defense: float=maxf(0,float(u.get("defend_pause",0))-delta)
		u.defend_pause=defense
		if waypoint>=path.size() and u.queue.is_empty() and not detailed:
			if u.state in ["移动","遇敌展开","推进并还击"]: u.state="已到达"
			if u.get("ai_retreat",false): u.resting=true; u.hold=true; u.state="撤退休整"
			continue
		if not u.has("pending_route") and waypoint>=path.size() and not u.queue.is_empty():
			var next: Dictionary=u.queue.pop_front()
			u.formation_goal=next.pos
			u.formation_order=next.get("formation_order",0)
			u.target=next.target
			u.focus=next.target>=0
			u.building=next.building
			u.march=next.target<0 and next.building<0
			u.force_move=next.mode=="move"
			u.hold=false
			u.state="移动" if u.march else "遇敌展开"
			_request_route(u,next.pos)
			continue
		var infantry: bool=kind in Models.INFANTRY
		var p: Vector3=node.position
		if not u.hold and defense<=0 and waypoint<path.size() and (u.march or not _can_engage(u)) and not (u.bombard and _flat_distance(p,u.fire_position)<=weapon_range(u)):
			var diff: Vector3=path[waypoint]-p
			diff.y=0
			var distance:=diff.length()
			if distance<3:
				u.waypoint=waypoint+1
			else:
				var speed: float=SPECS[kind].speed
				speed*=float(u.get("formation_pace",1.0))
				if not infantry and u.get("fuel",100.0)<=0: speed*=0.2
				var stance: String=u.stance
				if stance=="prone": speed*=0.3
				elif stance=="crouch": speed*=0.6
				if woods.has(cell_at(p)): speed*=0.8 if infantry else 0.55
				for work in field_works:
					if work.kind in ["wire","hedgehog"] and _flat_distance(p,work.pos)<45: speed*=0.25
				var heading:=diff/distance
				var travel:=minf(speed*(1.0-float(u.suppression)*0.45)*delta,minf(distance,16))
				var next:=p+heading*travel
				next=tactics.separated_step(u,next,heading,travel)
				travel=_flat_distance(p,next)
				if travel<0.01: continue
				if physical_cover.blocks(next,4 if infantry else 18):
					if not u.has("pending_route"): _request_route(u,path[-1])
					continue
				if not infantry: u.fuel=maxf(0,float(u.get("fuel",100.0))-travel*0.0005)
				tactics.commit_step(u,next)
				u.heading=heading
				u.moved=true
				if infantry:
					next.y=surface_height(next.x,next.z)
					node.position=next
					node.rotation.y=lerp_angle(node.rotation.y,atan2(-heading.z,heading.x),minf(1,delta*8))
				else:
					node.position=next
					_ground_unit(u,delta)
		if kind in ["tank","light_tank","heavy_tank"]:
			var gun: Node3D=model.get_node("TankRig/Turret/GunPitch")
			gun.position.x=move_toward(gun.position.x,14,delta*12)
		if infantry and detailed: model.animate_unit(u,delta)
		if u.waypoint>=u.path.size():
			if u.state in ["移动","遇敌展开","推进并还击"]: u.state="已到达"
			if u.get("ai_retreat",false): u.resting=true; u.hold=true; u.state="撤退休整"

func _ground_unit(u: Dictionary,delta: float) -> void:
	if u.kind=="attack_plane": return
	var node: Node3D=u.node
	var forward: Vector3=u.heading
	forward.y=0
	forward=forward.normalized()
	if forward.length_squared()<0.1: forward=Vector3.RIGHT
	if not u.kind in ["tank","light_tank","heavy_tank"]:
		node.position.y=surface_height(node.position.x,node.position.z)
		node.rotation.y=lerp_angle(node.rotation.y,atan2(-forward.z,forward.x),minf(1,delta*8))
		return
	var side:=Vector3(-forward.z,0,forward.x)
	var hf:=0.0
	var hb:=0.0
	var hl:=0.0
	var hr:=0.0
	for lateral in [-10.6,10.6]:
		var f: Vector3=node.position+forward*18+side*lateral
		var b: Vector3=node.position-forward*18+side*lateral
		hf+=surface_height(f.x,f.z)*0.5
		hb+=surface_height(b.x,b.z)*0.5
	for longitudinal in [-18.0,18.0]:
		var l: Vector3=node.position+forward*longitudinal-side*10.6
		var r: Vector3=node.position+forward*longitudinal+side*10.6
		hl+=surface_height(l.x,l.z)*0.5
		hr+=surface_height(r.x,r.z)*0.5
	var x_axis: Vector3=(forward+Vector3.UP*(hf-hb)/36).normalized()
	var z_axis: Vector3=(side+Vector3.UP*(hr-hl)/21.2).normalized()
	var y_axis:=z_axis.cross(x_axis).normalized()
	z_axis=x_axis.cross(y_axis).normalized()
	node.basis=Basis(x_axis,y_axis,z_axis)
	node.position.y=(hf+hb+hl+hr)*0.25+0.3


func _can_engage(u: Dictionary) -> bool:
	if u.kind in LOGISTICS: return false
	if u.building>=0:
		var house: Dictionary=structures[u.building]
		return not house.destroyed and Ammo.spec(u.kind).blast>0 and _flat_distance(u.node.position,house.pos)<=weapon_range(u)
	if u.target<0 or not squads[u.target].alive: return false
	return _can_fire_at(u,squads[u.target])


func _flat_distance(a: Vector3,b: Vector3) -> float:
	return Vector2(a.x-b.x,a.z-b.z).length()


func weapon_range(u: Dictionary) -> float:
	return float(SPECS[u.kind].range)


func _can_fire_at(u: Dictionary,target: Dictionary) -> bool:
	if u.kind in LOGISTICS or Ammo.armor_factor(u.kind,target.kind)<=0: return false
	var distance:=_flat_distance(u.node.position,target.node.position)
	if distance>weapon_range(u): return false
	if u.kind in INDIRECT:
		return distance>=70 and _spotted(target,u.allied)
	return line_of_sight(u.node.position,target.node.position)


func cover_at(p: Vector3) -> float:
	var protection := 0.30 if woods.has(cell_at(p)) else 0.0
	for b in _near_structures(p,160):
		var d := Vector2(p.x - b.pos.x, p.z - b.pos.z).length()
		if d < maxf(b.size.x, b.size.y) * 0.5 + 65:
			protection = maxf(protection, 0.20 if b.destroyed else 0.52)
	for work in field_works:
		if work.kind in ["sandbags","trench","bunker"] and _flat_distance(p,work.pos)<65: protection=maxf(protection,0.65 if work.kind=="bunker" else 0.45)
	return protection


func line_of_sight(a: Vector3,b: Vector3) -> bool:
	var key:=hash([a.snapped(Vector3.ONE*8),b.snapped(Vector3.ONE*8)])
	if _sight_cache.has(key): return _sight_cache[key]
	var clear:=_trace_sight(a,b)
	_sight_cache[key]=clear
	return clear


func _trace_sight(a: Vector3,b: Vector3) -> bool:
	var start:=a+Vector3.UP*16
	var end:=b+Vector3.UP*16
	if not physical_cover.trace(start,end).is_empty(): return false
	var steps:=maxi(2,int(a.distance_to(b)/40.0))
	for i in range(1,steps):
		var p:=start.lerp(end,float(i)/steps)
		if _natural_surface(p.x,p.z)>p.y+3: return false
	# Buildings and surviving walls already participate in the physics ray above.
	return true


func structure_hit(house: Dictionary,start: Vector3,end: Vector3) -> Variant:
	var physical: Vector2=house.get("physical_size",house.size)
	var bounds:=AABB(Vector3(-physical.x*0.5,0,-physical.y*0.5),Vector3(physical.x,house.height+8,physical.y))
	var hit: Variant=bounds.intersects_segment(house.node.to_local(start),house.node.to_local(end))
	return house.node.to_global(hit) if hit!=null else null


func damage_multiplier(attacker: Dictionary, defender: Dictionary) -> float:
	var result: float=Ammo.armor_factor(attacker.kind,defender.kind)
	if attacker.kind == "engineer" and defender.kind == "tank": result *= 1.8
	if attacker.kind == "mortar" and defender.kind != "tank": result *= 1.2
	var incoming: Vector3 = (attacker.node.position - defender.node.position).normalized()
	if defender.kind in ["tank","light_tank","heavy_tank"] and incoming.dot(defender.heading)< -0.35: result*=1.5
	return result


func hit_probability(attacker: Dictionary,defender: Dictionary) -> float:
	var fraction:=clampf(_flat_distance(attacker.node.position,defender.node.position)/maxf(1,weapon_range(attacker)),0,1)
	var chance:=lerpf(0.92,0.3,fraction)*(1-cover_at(defender.node.position))
	if defender.get("stance","auto")=="prone": chance*=0.55
	elif defender.get("stance","auto")=="crouch": chance*=0.8
	if attacker.moved: chance*=0.6
	chance*=1-float(attacker.suppression)*0.65
	return clampf(chance,0.04,0.98)


# 观察方的基础视野。against 传目标坐标时加高差：站在高处该比谷地里看得远，
# 但最多也只是 MAX_SIGHT，别让一个山头把半张地图看穿。
func _sight_of(o: Dictionary, against := Vector3.INF) -> float:
	var sight: float = SIGHT.get(str(o.kind), 900.0)
	if str(o.kind) in INDIRECT: sight = minf(sight, INDIRECT_SIGHT)
	if is_finite(against.x):   # Vector3.INF 是正无穷，不能拿它当"没传目标"的哨兵值
		sight += (surface_height(o.node.position.x, o.node.position.z) - surface_height(against.x, against.z)) * 2.5
	return clampf(sight, 240.0, MAX_SIGHT)


# 目标藏得越好，有效视野越短：树林、卧倒蹲伏都压缩发现距离。工事与建筑本来就挡视线。
func _effective_sight(observer: Dictionary, target: Dictionary) -> float:
	var sight := _sight_of(observer, target.node.position)
	var hiding := 0.35 if woods.has(cell_at(target.node.position)) else 0.0
	match str(target.stance):
		"prone": hiding = maxf(hiding, 0.40)
		"crouch": hiding = maxf(hiding, 0.22)
	return sight * (1.0 - hiding)


func _spotted(target: Dictionary,allied: bool) -> bool:
	# UAV coverage is live and never cached, including movement and expiry.
	if allied and recon_until>elapsed and _flat_distance(target.node.position,recon_center)<=MAX_SIGHT: return true
	var key:=hash([target.node.get_instance_id(),allied])
	if _defer_visibility:
		var entry: Dictionary=_live_visibility.get(key,{"seen":false,"time":-100.0})
		if elapsed-entry.time>(0.35 if entry.seen else 1.0) and not _visibility_pending.has(key):
			_visibility_pending[key]=true
			_visibility_jobs.append({"key":key,"target":target,"side":allied,"candidates":_near_units(target.node.position,MAX_SIGHT,1 if allied else 0),"cursor":0,"started":elapsed,"sorted":false})
		return entry.seen and elapsed-entry.time<=1.0
	if _spot_cache.has(key): return _spot_cache[key]
	var result:=_check_spotted(target,allied)
	_spot_cache[key]=result
	_live_visibility[key]={"seen":result,"time":elapsed}
	return result

func _drain_visibility() -> void:
	var deadline:=Time.get_ticks_usec()+2500
	while not _visibility_jobs.is_empty() and Time.get_ticks_usec()<deadline:
		var job: Dictionary=_visibility_jobs.pop_front()
		var target: Dictionary=job.target
		# Obsolete work must not reveal an old position after the target moved away.
		if elapsed-job.started>0.8:
			_live_visibility[job.key]={"seen":false,"time":elapsed}
			_visibility_pending.erase(job.key)
			visibility_expired_jobs+=1
			continue
		if not job.sorted:
			var distances: Dictionary={}
			var nearby: Array=[]
			for id in job.candidates:
				var observer: Dictionary=squads[id]
				if not observer.alive: continue
				var sight:=_sight_of(observer)
				var distance:=Vector2(observer.node.position.x-target.node.position.x,observer.node.position.z-target.node.position.z).length_squared()
				if distance>sight*sight: continue
				nearby.append(id)
				# 侦察/指挥/通信/狙击排最前：它们一次就能看穿，命中即早退，比按距离排队省。
				distances[id]=distance-(4.0e6 if observer.kind in ["recon","command","radio","sniper"] else 0.0)
			nearby.sort_custom(func(a: int,b: int):return distances[a]<distances[b])
			# 视野半径从 1100 提到 1800 会让候选量翻倍还多，这里把每个 job 的观察者
			# 截断到最近 24 个，代价才不至于跟着涨。
			if nearby.size()>16: nearby.resize(16)
			job.candidates=nearby
			job.sorted=true
		var seen: bool=target.alive and job.side and objectives[0].owner and _flat_distance(target.node.position,objectives[0].pos)<900
		var checked:=0
		while target.alive and not seen and job.cursor<job.candidates.size() and checked<8:
			var observer: Dictionary=squads[job.candidates[job.cursor]]
			job.cursor+=1
			checked+=1
			seen=observer.alive and _flat_distance(observer.node.position,target.node.position)<=_effective_sight(observer,target) and line_of_sight(observer.node.position,target.node.position)
			if Time.get_ticks_usec()>=deadline: break
		if seen or not target.alive or job.cursor>=job.candidates.size():
			_live_visibility[job.key]={"seen":seen,"time":elapsed}
			_visibility_pending.erase(job.key)
			visibility_max_latency=maxf(visibility_max_latency,elapsed-job.started)
		else: _visibility_jobs.append(job)


func _check_spotted(target: Dictionary,allied: bool) -> bool:
	if allied and objectives.size()>0 and objectives[0].owner and _flat_distance(target.node.position,objectives[0].pos)<900: return true
	for id in _near_units(target.node.position,MAX_SIGHT,1 if allied else 0):
		var observer: Dictionary=squads[id]
		if observer.alive and observer.allied==allied and _flat_distance(observer.node.position,target.node.position)<=_effective_sight(observer,target) and line_of_sight(observer.node.position,target.node.position): return true
	return false


func _combat_step(dt: float, start:=0, count:=-1) -> void:
	if count<0:
		_spot_cache.clear()
		_sight_cache.clear()
	for index in range(start,start+(squads.size() if count<0 else count)):
		var u: Dictionary=squads[index%squads.size()]
		if not u.alive: continue
		if count>=0:
			dt=maxf(0,elapsed-float(u.get("combat_time",elapsed-0.25)))
			u.combat_time=elapsed
		u.heal_flash=maxf(0,u.heal_flash-dt)
		u.suppression=maxf(0,u.suppression-dt*0.1)
		# 指挥 AI 的战力统计搭这趟已经在跑的分帧车，不另开一次全量遍历。
		command_ai.accumulate(u)
		if u.allied: _wounded_drift(u)
		if u.get("possessed",false): continue
		if u.kind in LOGISTICS:
			_service_unit(u)
			continue
		if u.bombard: continue
		if u.building>=0:
			var house: Dictionary=structures[u.building]
			if house.destroyed: u.building=-1
			elif _can_engage(u): continue
		var best: int=u.target
		if best<0 or not squads[best].alive or not _can_engage(u):
			var ordered_target:=best if u.focus and best>=0 and squads[best].alive else -1
			best=-1
			var nearest:=minf(220,weapon_range(u)) if ordered_target>=0 or u.resting else weapon_range(u)
			for id in _near_units(u.node.position,nearest,0 if u.allied else 1):
				var enemy: Dictionary=squads[id]
				if not enemy.alive or enemy.allied==u.allied: continue
				var distance:=_flat_distance(u.node.position,enemy.node.position)
				if distance<nearest and _can_fire_at(u,enemy):
					best=id
					nearest=distance
			if best<0 and ordered_target>=0:
				u.state="等待射界 · 近敌警戒"
				continue
			if best>=0 and ordered_target>=0: u.ordered_target=ordered_target
		u.target=best
		if best<0: continue
		u.resting=false
		if u.kind=="engineer" and u.hold and not u.moved and elapsed>=float(u.get("build_after",0)):
			_auto_build_cover(u)
		if u.has("ordered_target") and squads[u.ordered_target].alive and _can_fire_at(u,squads[u.ordered_target]):
			u.target=u.ordered_target
			u.erase("ordered_target")
		if u.kind in INDIRECT and u.moved:
			if u.cooldown<=0 and not u.get("force_move",false):
				u.defend_pause=maxf(float(u.get("defend_pause",0)),1.2)
				u.state="展开火炮 · 保留行军目标"
			continue
		if not u.moved: u.state="远程火力支援" if u.kind in INDIRECT else "警戒交火" if u.hold else "集火" if u.focus else "交战"


func _step_weapons(dt: float) -> void:
	for u in squads:
		if not u.alive: continue
		if u.cooldown>0 or u.reload_remaining>0 or u.target>=0 or u.building>=0 or u.bombard or u.get("possessed",false): Weapons.tick(u,dt)
		if u.get("possessed",false) or u.kind in LOGISTICS or u.resting: continue
		if u.kind in INDIRECT and u.moved: continue
		if u.cooldown>0 or u.reload_remaining>0: continue
		var end:=Vector3.ZERO
		var target_id: int=u.target
		var building_id: int=u.building
		if not u.bombard and building_id<0 and target_id<0: continue
		var damage: float=Ammo.spec(u.kind).damage
		if u.bombard:
			if _flat_distance(u.node.position,u.fire_position)>weapon_range(u): continue
			end=u.fire_position+Vector3.UP*2
			target_id=-1
			building_id=-1
		elif building_id>=0 and _can_engage(u):
			end=structures[building_id].pos+Vector3.UP*18
			target_id=-1
		elif target_id>=0 and squads[target_id].alive and _can_fire_at(u,squads[target_id]):
			var target: Dictionary=squads[target_id]
			end=target.node.position+Vector3.UP*9
			damage*=damage_multiplier(u,target)
			building_id=-1
		else: continue
		# Catch up cyclic timing at low FPS, while bounding work after a long stall.
		for shot in 4:
			if not Weapons.consume(u,true): break
			var hit_id:=target_id
			var aim:=end
			if target_id>=0 and rng.randf()>hit_probability(u,squads[target_id]):
				hit_id=-1
				aim+=Vector3(rng.randf_range(25,55),0,rng.randf_range(-45,45))
			_launch(u,aim,damage,hit_id,building_id)


# 重伤的部队在交战中自行往后退 150 米找掩体，途中照常开火（_step_weapons 不看这个标记）。
# 只代理 AI 指挥中的部队：玩家亲手带的兵不许自己跑，否则微操会被系统抢走。
func _wounded_drift(u: Dictionary) -> void:
	if u.resting or u.kind in LOGISTICS or u.get("possessed", false): return
	if float(u.hp) > float(u.max_hp) * 0.55: return
	if elapsed - float(u.last_hit) < 3.0: return
	if float(u.get("player_until", 0.0)) > elapsed: return
	if bool(u.get("wounded_fallen", false)) and not u.moved: return
	if elapsed - float(u.get("wound_drift_at", -99.0)) < 6.0: return
	if u.state == "移动" or u.state == "路线准备中" or u.has("pending_route"): return
	var back: Vector3 = u.home - u.node.position
	back.y = 0.0
	if back.length_squared() < 1.0: back = Vector3(0.0, 0.0, -1.0)
	u.wound_drift_at = elapsed
	u.wounded_fallen = true
	u.hold = false
	u.march = true
	u.queue.clear()
	_request_route(u, u.node.position + back.normalized() * 150.0)


# 救治只看"脱离伤害多久 + 是不是还在赶路"，不再要求玩家必须先点休整：交战中就该能救人。
# 休整只是把安静阈值从 3 秒放宽到 5 秒（更稳、优先被治）。阵亡仍然不可复活。
func _out_of_damage(friend: Dictionary, at_rest: bool) -> bool:
	return elapsed - float(friend.last_hit) >= (5.0 if at_rest else 3.0)


func treatable(friend: Dictionary, at_rest: bool) -> bool:
	if not friend.alive or friend.hp <= 0.0 or friend.hp >= friend.max_hp: return false
	if not _out_of_damage(friend, at_rest): return false
	if friend.moved and not friend.get("wounded_fallen", false): return false
	return true


func _service_unit(u: Dictionary) -> void:
	if u.cooldown>0: return
	var radius:=150.0 if u.kind=="medic" else 200.0
	# 半径内挑伤得最重的，而不是离得最近的第一个。
	var best: Dictionary={}
	var best_score:=INF
	for id in _near_units(u.node.position,radius):
		var friend: Dictionary=squads[id]
		if not friend.alive or friend.allied!=u.allied: continue
		if _flat_distance(u.node.position,friend.node.position)>radius: continue
		if u.kind=="medic":
			if not friend.kind in Models.INFANTRY or not treatable(friend,bool(friend.resting)): continue
		elif u.kind=="repair":
			if friend.kind in Models.INFANTRY or not treatable(friend,bool(friend.resting)): continue
		elif u.kind in ["supply","fuel","command"]:
			if not friend.resting and not _out_of_damage(friend,false): continue
		else:
			return
		var score: float=float(friend.suppression) if u.kind in ["supply","fuel","command"] else float(friend.hp)/maxf(1.0,float(friend.max_hp))
		if score<best_score:
			best_score=score
			best=friend
	if best.is_empty(): return
	if u.kind=="medic":
		best.hp=minf(float(best.max_hp),float(best.hp)+10)
		best.heal_flash=1.4
		best.state="接受治疗"
		u.state="救护伤员"
		u.cooldown=1.5
		healing_total+=10
		return
	if u.kind=="repair":
		best.hp=minf(float(best.max_hp),float(best.hp)+18)
		best.heal_flash=1.4
		u.state="维修装备"
		u.cooldown=2
		return
	best.suppression=maxf(0,float(best.suppression)-0.12)
	if u.kind=="supply": best.reserve=mini(int(Weapons.profile(best.kind).reserve),int(best.reserve)+30)
	u.state="补给与恢复"
	u.cooldown=1.5


func rest_selected(report := true, ai_source := "") -> void:
	stop_selected(false)
	mark_player_control(selected)
	for id in selected:
		var u: Dictionary=squads[id]
		u.resting=true
		u.state="休整 · 等待医疗" if u.hp<u.max_hp else "休整"
	notice="休整：150米内医疗兵救治伤员；交战脱离伤害3秒即可，休整放宽到5秒；阵亡不可复活"
	if report: log_event((ai_source+" · " if ai_source!="" else "")+selection_scope()+"：%d个单位停止推进，原地休整"%selected.size())
	_update_hud()


func _rebuild_unit_bins() -> void:
	_unit_bins.clear()
	_allied_bins.clear()
	_enemy_bins.clear()
	for id in squads.size():
		var u: Dictionary=squads[id]
		if not u.alive: continue
		var cell:=Vector2i(floori(u.node.position.x/250),floori(u.node.position.z/250))
		if not _unit_bins.has(cell): _unit_bins[cell]=[]
		_unit_bins[cell].append(id)
		var side: Dictionary=_allied_bins if u.allied else _enemy_bins
		if not side.has(cell): side[cell]=[]
		side[cell].append(id)


func _near_units(p: Vector3,radius: float,side: int=-1) -> Array:
	var result: Array=[]
	var bins: Dictionary=_unit_bins if side<0 else _allied_bins if side==1 else _enemy_bins
	for z in range(floori((p.z-radius)/250),floori((p.z+radius)/250)+1):
		for x in range(floori((p.x-radius)/250),floori((p.x+radius)/250)+1):
			var key:=Vector2i(x,z)
			if bins.has(key): result.append_array(bins[key])
	return result


func _launch(u: Dictionary,end: Vector3,damage: float,target: int,building: int) -> void:
	var start: Vector3=u.node.position+Vector3.UP*10
	if u.kind in ["tank","light_tank","heavy_tank"]:
		var tank: Node3D=u.model.get_node("TankRig")
		tank.aim_at(end)
		start=tank.get_muzzle_world_position()
		var gun: Node3D=tank.get_node("Turret/GunPitch")
		gun.position.x=11
	else:
		var aim: Vector3=end-u.node.position
		aim.y=0
		if aim.length_squared()>0.1 and not u.moved:
			u.heading=aim.normalized()
			u.node.rotation.y=atan2(-aim.z,aim.x)
		var muzzle: Node3D=u.model.get_node_or_null("Torso/Weapon/Muzzle")
		if muzzle: start=muzzle.global_position
		if u.kind=="mortar": start=u.model.to_global(Vector3(10.6,10.4,3))
	fx.launch(u.kind,start,end,damage,target,building,u.allied)


func resolve_projectile(p: Dictionary) -> void:
	if p.kind not in ["mortar","howitzer","spg","bomber"]:
		var obstruction: Dictionary=physical_cover.trace(p.start,p.end)
		if not obstruction.is_empty():
			var building_id: int=obstruction.collider.get_meta("cover_building",-1)
			if building_id!=p.building or p.building<0:
				if building_id>=0: damage_structure(building_id,p.damage)
				fx.impact(p.kind,obstruction.position)
				return
	if p.building>=0:
		var previous: float=structures[p.building].hp
		damage_structure(p.building,p.damage)
		if p.get("source",-1)>=0 and possession.active and possession.unit_id==p.source: possession.confirm_hit(-1,p.building,previous-structures[p.building].hp)
		return
	var radius: float=Ammo.spec(p.kind).blast
	if p.target>=0 and squads[p.target].alive:
		var target: Dictionary=squads[p.target]
		if target.node.position.distance_to(p.end)<maxf(22,radius):
			var previous: float=target.hp
			if Ammo.armor_factor(p.kind,target.kind)>0: _hit_unit(target,p.damage,0.40 if p.kind=="mg" else 0.16)
			if p.get("source",-1)>=0 and possession.active and possession.unit_id==p.source: possession.confirm_hit(p.target,-1,previous-target.hp)
	if radius>0:
		for id in _near_units(p.end,radius):
			var u: Dictionary=squads[id]
			if id!=p.target and u.alive and u.node.position.distance_to(p.end)<radius and physical_cover.trace(p.end+Vector3.UP*2,u.node.position+Vector3.UP*9).is_empty():
				_hit_unit(u,p.damage*0.4*Ammo.armor_factor(p.kind,u.kind,true),0.2 if u.kind in Models.INFANTRY else 0.0)
		for id in structures.size():
			if structures[id].pos.distance_to(p.end)<radius: damage_structure(id,p.damage*0.3)


func _hit_unit(u: Dictionary, damage: float, suppression: float) -> void:
	if not u.alive or damage<=0: return
	u.hp = maxf(0, u.hp - damage)
	u.suppression = minf(1, u.suppression + suppression)
	u.last_hit=elapsed
	u.resting=false
	if u.march and not u.get("force_move",false) and u.kind not in LOGISTICS and elapsed>=float(u.get("next_defense",0)):
		u.defend_pause=1.2
		u.next_defense=elapsed+4
		u.state="受袭还击 · 保留行军目标"
	if u.hp <= 0:
		u.alive = false
		if u.get("possessed",false) and possession!=null: possession.leave()
		u.node.visible = false
		selected.erase(squads.find(u))
		if u.allied: losses += 1
		else:
			kills += 1
			if is_visible_to_player(u): _confirmed_kills+=1
		if not u.kind in Models.INFANTRY:
			fx.impact("tank",u.node.position)
			var debris := _box("UnitWreck",u.node.position+Vector3.UP*3,Vector3(28,6,16),materials["concrete_dark"])
			debris.rotation.y=u.node.rotation.y
		else:
			u.node.visible=true
			u.ring.visible=false
			u.model.rotation.z=PI*0.5
			u.model.position.y=1


func damage_structure(id: int, damage: float) -> void:
	var b: Dictionary = structures[id]
	if b.destroyed: return
	b.hp = maxf(0, b.hp - damage)
	if b.hp <= 0:
		b.destroyed = true
		physical_cover.rubble(b)
		_path_cache.clear()
		fx.collapse(b)
		var c := cell_at(b.pos)
		for y in range(-3, 4):
			for x in range(-3, 4): _refresh_cell(c + Vector2i(x, y))
		notice = "建筑坍塌 · 残墙可作掩体"
		if _spotted_point(b.pos): log_event(notice)
	elif b.hp < b.max_hp * 0.5:
		b.intact.rotation.z=0.035 # Merged building geometry has no individual wall nodes.


func _shot(u: Dictionary,end: Vector3) -> void:
	_launch(u,end,0,-1,-1)


func _enemy_orders() -> void:
	if elapsed>=ai_next_plan:
		ai_next_plan=elapsed+28
		var company:=ai_wave%4
		var bridge: float=[-430.0,430.0,-1450.0,1450.0][ai_wave%4]
		ai_intent="PROBE" if ai_wave==0 else "FLANK" if ai_wave%2 else "ASSAULT"
		for id in squads.size():
			var u: Dictionary=squads[id]
			if not u.alive or u.allied or u.get("hq_guard",false): continue
			if u.hp<u.max_hp*0.28:
				ai_pending.append({"id":id,"pos":u.home,"retreat":true})
			elif u.company==company and (ai_wave>0 or u.platoon==0):
				var goal:=Vector3(-1350,0,bridge)
				if u.get("sector",0)!=0:
					var candidates: Array=[]
					for site in objectives:
						if site.has("resource") and site.get("side",0)!= -1: candidates.append(site)
					if not candidates.is_empty():
						candidates.sort_custom(func(a: Dictionary,b: Dictionary):return u.node.position.distance_squared_to(a.pos)<u.node.position.distance_squared_to(b.pos))
						goal=candidates[0].pos
				if u.kind in INDIRECT and u.get("sector",0)==0: goal=Vector3(-250,0,bridge)
				if u.target>=0 and squads[u.target].alive:
					var enemy_pos: Vector3=squads[u.target].node.position
					goal=enemy_pos+(u.node.position-enemy_pos).normalized()*weapon_range(u)*0.75
				var slot:=Vector3((u.platoon*3+maxi(0,u.org)%3)*180,0,0)+Vector3(float(u.soldier/4)*46,0,(u.soldier%4-1.5)*36)
				ai_pending.append({"id":id,"pos":goal+slot,"retreat":false})
			elif u.company==4 and objectives[1].owner:
				ai_pending.append({"id":id,"pos":objectives[1].pos+Vector3(u.platoon*190,0,(u.soldier-3.5)*36),"retreat":false})
		ai_wave+=1
	# Spread route searches across simulation ticks instead of stalling a frame.
	for i in mini(6,ai_pending.size()):
		var order: Dictionary=ai_pending.pop_front()
		var unit: Dictionary=squads[order.id]
		if not unit.alive: continue
		unit.hold=false
		unit.march=order.retreat
		unit.resting=false
		unit.ai_retreat=order.retreat
		unit.erase("formation_goal")
		_request_route(unit,order.pos)
		unit.state="撤退重整" if order.retreat else "主动迂回进攻"


func is_visible_to_player(u: Dictionary) -> bool:
	return u.allied or visible_contacts.has(u.node.get_instance_id())


func _update_intelligence(start:=0,count:=-1) -> void:
	if count<0:
		visible_contacts.clear()
		_spot_cache.clear()
	for index in range(start,start+(squads.size() if count<0 else count)):
		var u: Dictionary=squads[index%squads.size()]
		if not u.allied:
			if u.alive and _spotted(u,true): visible_contacts[u.node.get_instance_id()]=true
			else: visible_contacts.erase(u.node.get_instance_id())
		if not u.allied: u.node.visible=u.alive and is_visible_to_player(u)


func _update_objectives(dt: float) -> void:
	economy.step(dt)
	for i in 3:
		var o: Dictionary=objectives[i]
		var was_owner: bool=o.owner
		var was_contested: bool=o.contested
		var friends:=0
		var enemies:=0
		for id in _near_units(o.pos,165):
			var u: Dictionary=squads[id]
			if not u.alive or _flat_distance(u.node.position,o.pos)>165: continue
			if u.allied and u.kind in Models.INFANTRY: friends+=1
			elif not u.allied: enemies+=1
			o.allied_near=friends
			o.enemy_near=enemies
		o.contested=friends>0 and enemies>0
		if friends>0 and enemies==0: o.progress=minf(30,o.progress+dt)
		elif i==2: o.progress=0.0
		elif enemies>0 and friends==0: o.progress=maxf(0,o.progress-dt*0.8)
		o.owner=o.progress>=30
		if o.owner!=was_owner: log_event(("已占领：" if o.owner else "失去控制：")+o.name)
		if o.contested and not was_contested: log_event("交战争夺："+o.name)
		o.flag.material_override=materials["blue"] if o.owner else materials["red"]
		var benefit: String=["观察哨：全域炮兵观察 + 支援点","南桥：前进休整站 + 持续支援点","指挥旗：控制30秒获胜"][i]
		o.label.text="%s  %d/30秒
%s
%s"%[o.name,int(o.progress),"争夺中：先清除守军" if o.contested else "已占领" if o.owner else "步兵进入165米占领圈",benefit]
		if o.owner and not o.rewarded:
			o.rewarded=true
			support_points=minf(200,support_points+35)
			notice="已占领"+o.name+" · "+benefit+" · 获得35支援点"
		if o.owner and i<2: support_points=minf(200,support_points+dt*0.5)
		if i==1 and o.owner and not o.contested:
			for u in squads:
				if u.alive and u.allied and treatable(u,bool(u.resting)) and _flat_distance(u.node.position,o.pos)<220:
					u.hp=minf(u.max_hp,u.hp+dt*2)
					u.heal_flash=0.4
					u.state="南桥休整补给"
		if i==2: capture_seconds=o.progress
	mission_stage=2 if objectives[1].owner else 1 if objectives[0].owner else 0
	if losses>=allied_initial: outcome="作战失败 · 进攻部队已失去战斗力"
	elif capture_seconds>=30: outcome="作战胜利 · 指挥旗已夺取"
	if outcome!="":
		notice=outcome
		flush_reports(true)
		log_event(outcome)


func select_company(company: int,append:=false) -> void:
	if not append: selected.clear()
	for id in squads.size():
		var u: Dictionary = squads[id]
		if not u.alive or not u.allied or u.get("sector",0)!=active_sector: continue
		if company >= 0 and u.company != company: continue
		if not selected.has(id): selected.append(id)
	_refresh_selection()


# "全军"以前写成 company<0 短路，把三个战区一起圈进来，玩家想指挥中部却把
# 北、南的空档全抢走。三军全选是另一个显式动作。
func select_all_sectors(append:=false) -> void:
	if not append: selected.clear()
	for id in squads.size():
		var u: Dictionary = squads[id]
		if u.alive and u.allied and not selected.has(id): selected.append(id)
	_refresh_selection()


# 编制时 sector 是生成循环的下标，征调与据点这些后来才落地的对象只能按坐标归带。
func sector_of_z(z: float) -> int:
	if z <= -1650.0: return 1
	if z >= 1200.0: return 2
	return 0


func select_sector(sector: int) -> void:
	active_sector=clampi(sector,0,2)
	groups_revision+=1
	selected.clear()
	for id in squads.size():
		var u: Dictionary=squads[id]
		if u.alive and u.allied and u.get("sector",0)==active_sector: selected.append(id)
	_refresh_selection()


func selection_scope() -> String:
	if selected.is_empty(): return "未选部队"
	var sectors: Dictionary={}
	for id in selected: sectors[squads[id].get("sector",0)]=true
	return SECTOR_NAMES[sectors.keys()[0]] if sectors.size()==1 else "跨战区编组"


func log_event(message: String) -> void:
	battle_reports.append("%02d:%02d  %s"%[int(elapsed)/60,int(elapsed)%60,message])
	if battle_reports.size()>120: battle_reports.pop_front()
	reports_revision+=1


func flush_reports(force:=false) -> void:
	if not force and elapsed-_report_time<5: return
	_report_time=elapsed
	if losses>_reported_losses or _confirmed_kills>0:
		log_event("交战汇总：我军阵亡 %d，目视确认敌军损失 %d"%[losses-_reported_losses,_confirmed_kills])
	_reported_losses=losses
	_confirmed_kills=0


func _spotted_point(point: Vector3) -> bool:
	for id in _near_units(point,MAX_SIGHT,1):
		if squads[id].alive and squads[id].allied and _flat_distance(squads[id].node.position,point)<=_sight_of(squads[id],point): return true
	return false


# 选中本身不等于接管：编制流程会在开局按兵种自动圈人，若"选到即钉住"就会在玩家什么都没
# 做的情况下把三个战区的 AI 一起停掉 20 秒。只有真下令（issue/stop/rest/retreat/stance/
# support/路线确认）才算玩家要亲手带这支部队。
func _refresh_selection() -> void:
	if not selected.is_empty():
		var sector: int=squads[selected[0]].get("sector",0)
		var one_sector:=true
		for id in selected:
			if squads[id].get("sector",0)!=sector: one_sector=false; break
		if one_sector and active_sector!=sector:
			active_sector=sector
			groups_revision+=1
	_selection_lookup.clear()
	for id in selected: _selection_lookup[id]=true
	for id in squads.size(): squads[id].ring.visible = squads[id].alive and _selection_lookup.has(id) and selected.size()<=48
	_update_hud()


func mark_player_control(ids: Array) -> void:
	if command_ai != null and command_ai.applying: return
	var until := elapsed + COMMAND_TAKEOVER_SECONDS
	for id in ids:
		if squads[id].allied: squads[id].player_until = until


func stop_selected(report:=true, ai_source := "") -> void:
	mark_player_control(selected)
	for group in task_groups:
		if selected.has(group.leader): group.active=false
	for id in selected:
		var u: Dictionary = squads[id]
		u.erase("formation_goal")
		u.formation_pace=1.0
		u.erase("pending_route")
		u.resting=false
		u.bombard=false
		u.path = PackedVector3Array()
		u.queue.clear()
		u.hold = true
		u.target = -1
		u.state = "警戒"
		u.focus = false
		u.building = -1
	notice = "原地警戒"
	if report and not selected.is_empty(): log_event((ai_source+" · " if ai_source!="" else "")+selection_scope()+"：%d个单位原地警戒"%selected.size())
	_update_hud()


func retreat_selected() -> void:
	mark_player_control(selected)
	for group in task_groups:
		if selected.has(group.leader): group.active=false
	for id in selected:
		var u: Dictionary = squads[id]
		u.erase("formation_goal")
		u.formation_pace=1.0
		u.queue.clear()
		u.target = -1
		u.building = -1
		u.hold = false
		u.march = true
		u.focus = false
		u.state = "撤回"
		_request_route(u, u.home)
	notice = "撤回集结地"
	log_event(selection_scope()+"：%d个单位撤回各自集结地"%selected.size())


func pick_ground(screen: Vector2) -> Variant:
	var camera := get_viewport().get_camera_3d()
	var origin := camera.project_ray_origin(screen)
	var direction := camera.project_ray_normal(screen)
	var previous := origin
	for i in range(1, 1601):
		var p := origin + direction * float(i) * 10.0
		if absf(p.x) <= WORLD_X * 0.5 and absf(p.z) <= WORLD_Z * 0.5 and p.y <= surface_height(p.x, p.z):
			for step in 10:
				var mid := (previous + p) * 0.5
				if mid.y > surface_height(mid.x, mid.z): previous = mid
				else: p = mid
			return Vector3(p.x, surface_height(p.x, p.z), p.z)
		previous = p
	return null


func _unhandled_input(event: InputEvent) -> void:
	if possession!=null and possession.active: return
	if ui_modal: return
	if route_planning:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index==MOUSE_BUTTON_LEFT:
				var point: Variant=pick_ground(event.position)
				if point!=null: add_route_point(point)
			elif event.button_index==MOUSE_BUTTON_RIGHT: commit_route_plan()
			get_viewport().set_input_as_handled()
			return
		if event is InputEventKey and event.pressed:
			if event.keycode==KEY_ESCAPE: cancel_route_plan()
			elif event.keycode==KEY_ENTER: commit_route_plan()
			elif event.keycode==KEY_BACKSPACE: undo_route_point()
			elif event.keycode==KEY_P: paused=not paused
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseMotion and support_target_mode!="":
		support_hover=pick_ground(event.position)
		hud.queue_redraw()
	if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE and support_target_mode!="":
		support_target_mode=""
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT and support_target_mode!="":
		var point=pick_ground(event.position)
		if point!=null: execute_support(point)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and dragging:
		drag_end = event.position
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				dragging = true
				_drag_start = event.position
				drag_end = event.position
			elif dragging:
				dragging = false
				_select_screen(event.position, event.shift_pressed)
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			var hit = pick_ground(event.position)
			if hit == null: return
			var target := _pick_unit(event.position, false)
			var objective_id:=_pick_objective(event.position)
			if objective_id>=0 and target<0:
				issue_order(objectives[objective_id].pos,event.shift_pressed,-1,-1,true)
				return
			var building := _pick_structure(event.position)
			if target < 0 and building < 0:
				for id in structures.size():
					var b: Dictionary = structures[id]
					if not b.destroyed and absf(hit.x - b.pos.x) < b.size.x * 0.5 + 20 and absf(hit.z - b.pos.z) < b.size.y * 0.5 + 20: building = id
			issue_order(squads[target].node.position if target >= 0 else structures[building].pos if building >= 0 else hit, event.shift_pressed, target, building,true)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_F:
				if selected.size()==1: possession.enter(selected[0])
			KEY_1: select_company(0)
			KEY_2: select_company(1)
			KEY_3: select_company(2)
			KEY_P: paused = not paused
			KEY_H: stop_selected()
			KEY_R: retreat_selected()
			KEY_A:
				if event.ctrl_pressed:
					# Ctrl+A 只圈本战区，Shift+Ctrl+A 才三军全选。
					if event.shift_pressed: select_all_sectors()
					else: select_company(-1)


func _pick_unit(screen: Vector2,allied: bool) -> int:
	var camera:=get_viewport().get_camera_3d()
	var origin:=camera.project_ray_origin(screen)
	var end:=origin+camera.project_ray_normal(screen)*14000
	var best:=-1
	var distance:=INF
	for id in squads.size():
		var u: Dictionary=squads[id]
		if not u.alive or not is_visible_to_player(u) or u.allied!=allied or camera.is_position_behind(u.node.position): continue
		var bounds:=AABB(Vector3(-40,-2,-28),Vector3(100,50,56)) if not u.kind in Models.INFANTRY else AABB(Vector3(-4,0,-4),Vector3(10,18,8))
		var local_hit=bounds.intersects_segment(u.node.to_local(origin),u.node.to_local(end))
		if local_hit!=null:
			var d: float=origin.distance_to(u.node.to_global(local_hit))
			if d<distance:
				best=id
				distance=d
	if best>=0: return best
	var pixels:=18.0
	for id in squads.size():
		var u: Dictionary=squads[id]
		if not u.alive or not is_visible_to_player(u) or u.allied!=allied or camera.is_position_behind(u.node.position): continue
		var p:=camera.unproject_position(u.node.position+Vector3.UP*(12 if u.kind=="tank" else 8))
		if p.distance_to(screen)<pixels:
			best=id
			pixels=p.distance_to(screen)
	return best


func _select_screen(screen: Vector2, append: bool) -> void:
	if not append: selected.clear()
	var camera := get_viewport().get_camera_3d()
	if screen.distance_to(_drag_start) < 8:
		var id := _pick_unit(screen, true)
		if id >= 0:
			if append and selected.has(id): selected.erase(id)
			else: selected.append(id)
	else:
		var rect := Rect2(_drag_start, screen - _drag_start).abs()
		# 框选默认限制在当前战区，否则拉一个大框就把另外两个战区一并抓走。按住 Alt 才放开。
		var across := Input.is_key_pressed(KEY_ALT)
		for id in squads.size():
			var u: Dictionary = squads[id]
			if u.allied and u.alive and not selected.has(id) and (across or u.get("sector",0)==active_sector) and not camera.is_position_behind(u.node.position) and rect.has_point(camera.unproject_position(u.node.position)):
				selected.append(id)
	_refresh_selection()


func _build_camera() -> void:
	var camera := CameraController.new()
	camera.map_half_size=Vector2(WORLD_X,WORLD_Z)*0.5
	camera.name = "BattlefieldCamera"
	camera.position = Vector3(-1800, 1200, 1850)
	add_child(camera)
	camera.look_at(Vector3(100, 40, -40))


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "RegimentHUD"
	add_child(layer)
	hud = Overlay.new()
	hud.battle = self
	layer.add_child(hud)


func _update_hud() -> void:
	# AI 一个 tick 能下达多条命令，每条都会走到这里；overlay.refresh() 内部有四次全量
	# 遍历，不拦住就等于把 200ms 节流打成每秒八次扫全表。
	if command_ai != null and command_ai.applying: return
	if hud != null: hud.refresh()


func _create_materials() -> void:
	super._create_materials()
	materials["glass"] = _mat(Color("344a50"), 0.36, 0.18)
	for entry in [["concrete", "brick_wall_001"], ["concrete_dark", "cracked_concrete_wall"], ["road", "asphalt_02"], ["bark", "brown_planks_03"]]:
		var mat: StandardMaterial3D = materials[entry[0]]
		var slug: String = entry[1]
		var prefix := "res://assets/textures/battlefield/%s" % slug
		mat.albedo_color = Color(0.62, 0.62, 0.57)
		mat.albedo_texture = load(prefix + "_diff.jpg")
		mat.normal_enabled = true
		mat.normal_texture = load(prefix + "_nor_gl.jpg")
		mat.normal_scale = 0.35
		mat.roughness_texture = load(prefix + "_rough.jpg")
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_scale = Vector3.ONE * 0.05


func _build_road_network() -> void:
	for bz in BRIDGES: _solid_road(true,bz,-2880,2880,48)
	for rx in [390.0,610.0,830.0,1030.0,1450.0]: _solid_road(false,rx,-1600,1600,36)
	for side in [-1,1]:
		for x in [1600.0,3200.0,4800.0,6200.0]:
			var at:=Vector3(x*side,38,_tributary_z(x*side))
			_box("TributaryBridge",at,Vector3(52,4,220),materials.concrete)

func _solid_road(along_x: bool,center: float,start: float,end: float,width: float) -> void:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var walls:=SurfaceTool.new()
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count:=int((end-start)/8)
	for i in count:
		var t0:=start+i*8
		var t1:=t0+8
		var points: Array[Vector3]=[]
		for pair in [Vector2(t0,-width/2),Vector2(t1,-width/2),Vector2(t1,width/2),Vector2(t0,width/2)]:
			var p:=Vector3(pair.x,0,center+pair.y) if along_x else Vector3(center+pair.y,0,pair.x)
			p.y=_road_surface(p.x,p.z,along_x,center)+0.15
			points.append(p)
			road_samples.append(p)
		_emit_road_quad(st,points[0],points[1],points[2],points[3])
		for edge in [[0,1],[2,3]]:
			var a:=points[edge[0]]
			var b:=points[edge[1]]
			var below_a:=Vector3(a.x,minf(a.y-4,_natural_surface(a.x,a.z)-1),a.z)
			var below_b:=Vector3(b.x,minf(b.y-4,_natural_surface(b.x,b.z)-1),b.z)
			_emit_road_quad(walls,a,b,below_b,below_a)
	for entry in [[st,"RoadDeck",materials["road"]],[walls,"RoadFoundation",materials["concrete_dark"]]]:
		entry[0].generate_normals()
		var node:=MeshInstance3D.new()
		node.name=entry[1]+("X" if along_x else "Z")+str(int(center))
		node.mesh=entry[0].commit()
		var mat: StandardMaterial3D=entry[2].duplicate()
		mat.cull_mode=BaseMaterial3D.CULL_DISABLED
		node.material_override=mat
		add_child(node)


func _emit_road_quad(st: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3) -> void:
	for p in [a,b,c,a,c,d]:
		st.set_uv(Vector2(p.x,p.z)*0.05)
		st.add_vertex(p)


func _pick_structure(screen: Vector2) -> int:
	var camera := get_viewport().get_camera_3d()
	var origin := camera.project_ray_origin(screen)
	var end := origin + camera.project_ray_normal(screen) * 14000
	var best := -1
	var distance := INF
	for id in structures.size():
		var b: Dictionary = structures[id]
		if b.destroyed: continue
		var hit: Variant=structure_hit(b,origin,end)
		if hit != null and origin.distance_to(hit) < distance:
			best = id
			distance = origin.distance_to(hit)
	return best


func set_order_mode(mode: String) -> void:
	order_mode=mode
	for id in selected:
		var u: Dictionary=squads[id]
		u.march=not u.focus and u.building<0
		u.force_move=mode=="move"
		if u.force_move: u.defend_pause=0.0
		u.hold=false
		u.state="移动" if u.march else "遇敌展开"
	notice="已应用：强制移动，沿途还击" if mode=="move" else "已应用：推进并还击，受袭短暂停步后继续"
	_update_hud()


func select_organization(level: String) -> void:
	if selected.is_empty(): return
	var first: Dictionary=squads[selected[0]]
	selected.clear()
	for id in squads.size():
		var u: Dictionary=squads[id]
		if not u.alive or not u.allied or u.company!=first.company or u.get("sector",0)!=first.get("sector",0): continue
		if level=="platoon" and u.platoon!=first.platoon: continue
		if level=="squad" and (u.org<0 or u.org!=first.org): continue
		selected.append(id)
	_refresh_selection()


func _build_soldier_lod() -> void:
	var mesh:=QuadMesh.new()
	mesh.size=Vector2(22.0*2.0/3.0,22)
	var mat:=ShaderMaterial.new()
	mat.shader=load("res://shaders/soldier_impostor.gdshader")
	mat.set_shader_parameter("atlas",load("res://assets/models/preview_soldier/soldier_lod.png"))
	mesh.material=mat
	var mm:=MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.mesh=mesh
	mm.instance_count=squads.size()
	soldier_lod=MultiMeshInstance3D.new()
	soldier_lod.multimesh=mm
	soldier_lod.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(soldier_lod)


func _update_soldier_lod() -> void:
	if soldier_lod==null: return
	var camera:=get_viewport().get_camera_3d()
	detail_count=0
	var distances: Dictionary={}
	var priority: Array=[]
	for id in squads.size():
		var u: Dictionary=squads[id]
		var distance:=camera.position.distance_squared_to(u.node.position)
		if not u.kind in Models.INFANTRY or distance<360000 or u.detailed_ready:
			priority.append(id)
			distances[id]=distance
		else:
			var transform: Transform3D=u.node.transform
			if not u.alive or not is_visible_to_player(u) or u.get("possessed",false): transform.origin=Vector3(0,-5000,0)
			soldier_lod.multimesh.set_instance_transform(id,transform)
	priority.sort_custom(func(a: int,b: int):return distances[a]<distances[b])
	var created:=0
	for id in priority:
		var u: Dictionary=squads[id]
		var detailed: bool=not u.kind in Models.INFANTRY or (u.alive and is_visible_to_player(u) and detail_count<(24 if performance_mode else 48) and camera.position.distance_to(u.node.position)<(600 if u.detailed_ready else 520))
		if detailed and u.kind in Models.INFANTRY: detail_count+=1
		if detailed and not u.detailed_ready:
			if created<2:
				_ensure_detail(u)
				created+=1
			else: detailed=false
		elif not detailed and u.detailed_ready and u.kind in Models.INFANTRY:
			u.model.queue_free()
			u.model=Node3D.new()
			u.node.add_child(u.model)
			u.detailed_ready=false
		u.model.visible=detailed and not u.get("possessed",false)
		var transform: Transform3D=u.node.transform
		if detailed or not u.alive or not is_visible_to_player(u) or u.get("possessed",false): transform=Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*0.0001),Vector3(0,-5000,0))
		soldier_lod.multimesh.set_instance_transform(id,transform)


func _sync_soldier_transforms() -> void:
	if soldier_lod==null: return
	for id in squads.size():
		var u: Dictionary=squads[id]
		if u.kind not in Models.INFANTRY or u.detailed_ready or not u.moved: continue
		var transform: Transform3D=u.node.transform
		if not u.alive or not is_visible_to_player(u) or u.get("possessed",false): transform.origin=Vector3(0,-5000,0)
		soldier_lod.multimesh.set_instance_transform(id,transform)


func _height_vertex(x: float,z: float) -> float:
	var key:=Vector2i(roundi(x*10),roundi(z*10))
	if not _height_vertices.has(key): _height_vertices[key]=_terrain_height(x,z)
	return _height_vertices[key]


func set_performance_mode(enabled: bool) -> void:
	performance_mode=enabled
	get_viewport().scaling_3d_scale=0.75 if enabled else 1.0
	for child in get_children():
		if child is MultiMeshInstance3D and child!=soldier_lod:
			child.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if enabled else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var sun:=get_node_or_null("Sun") as DirectionalLight3D
	if sun:
		sun.shadow_enabled=not enabled
		sun.directional_shadow_max_distance=1600 if enabled else 3500


func _ensure_detail(u: Dictionary) -> void:
	if u.detailed_ready: return
	u.model.queue_free()
	u.model=_detail_model(u.kind,u.allied)
	u.node.add_child(u.model)
	u.detailed_ready=true

func _detail_model(kind: String,allied: bool) -> Node3D:
	var key:=kind+str(allied)
	if _detail_templates.has(key): return _detail_templates[key].instantiate()
	var model:=Models.create(kind,allied)
	if model.has_node("HumanRig"): return model
	for limb in model.get_children():
		if limb is Node3D:
			for part in limb.get_children():
				if part is Node3D and not part is MeshInstance3D: _merge_static_parts(part)
			_merge_static_parts(limb)
	_set_model_owners(model,model)
	var packed:=PackedScene.new()
	packed.pack(model)
	_detail_templates[key]=packed
	return model


func save_task_group(label: String) -> int:
	var members: Array[int]=[]
	for id in selected:
		if squads[id].alive and squads[id].allied: members.append(id)
	if members.is_empty():
		notice="先 Shift 点选或框选需要编组的士兵"
		return -1
	if task_groups.size()>=12:
		notice="最多保存 12 个自定义分队，可解散后重建"
		return -1
	var group:={"name":label.strip_edges().left(16),"members":members,"leader":members[0],"autonomy":true,"rally":squads[members[0]].node.position,"active":false}
	if group.name.is_empty(): group.name="分队 %d" % (task_groups.size()+1)
	# Saved formations may overlap: a support platoon can also belong to a larger group.
	task_groups.append(group)
	groups_revision+=1
	notice="已建立 %s · %d 人 · 队长 #%d" % [group.name,members.size(),members[0]+1]
	return task_groups.size()-1


func select_task_group(index: int,append:=false) -> void:
	if index<0 or index>=task_groups.size(): return
	_select_members(task_groups[index].members,append)
	notice="已选择 "+task_groups[index].name


func _select_members(members: Array,append:=false) -> void:
	var all_selected:=true
	for id in members:
		if squads[id].alive and not selected.has(id): all_selected=false
	if not append: selected.clear()
	for id in members:
		if not squads[id].alive or not squads[id].allied: continue
		if append and all_selected: selected.erase(id)
		elif not selected.has(id): selected.append(id)
	_refresh_selection()


func select_kind(kind: String,append:=false) -> void:
	var members: Array=[]
	for id in squads.size():
		if squads[id].alive and squads[id].allied and (squads[id].kind==kind or kind=="artillery" and squads[id].kind in INDIRECT): members.append(id)
	_select_members(members,append)
	notice="兵种筛选："+("炮兵群" if kind=="artillery" else SPECS[kind].name)+" · 可保存为任务编组"


func dissolve_group(index: int) -> void:
	if index>=0 and index<task_groups.size():
		task_groups.remove_at(index)
		groups_revision+=1


func _update_leaders() -> void:
	tactics.coordinate()
	for group in task_groups:
		group.coordinating=0
		var alive: Array=[]
		for id in group.members:
			if squads[id].alive: alive.append(id)
		if alive.is_empty(): continue
		if not alive.has(group.leader):
			group.leader=alive[0]
			groups_revision+=1
		if not group.autonomy or not group.active: continue
		var leader: Dictionary=squads[group.leader]
		for i in alive.size():
			var id: int=alive[i]
			if id==group.leader: continue
			var u: Dictionary=squads[id]
			# Explicit per-unit slots supersede the legacy rally-to-leader behavior.
			if u.has("formation_goal"): continue
			if u.get("possessed",false) or leader.get("possessed",false): continue
			if u.get("manual_until",0.0)>elapsed or u.hold or u.resting or u.bombard or (u.kind in INDIRECT and _can_engage(u)): continue
			if leader.target>=0 and squads[leader.target].alive and Ammo.armor_factor(u.kind,squads[leader.target].kind)>0 and not u.march:
				u.target=leader.target
				u.state="队长协同交战"
				group.coordinating+=1
			if not u.has("pending_route") and u.waypoint>=u.path.size() and u.node.position.distance_to(leader.node.position)>55:
				u.hold=false
				u.march=true
				var forward: Vector3=leader.heading.normalized()
				var side:=Vector3(-forward.z,0,forward.x)
				_request_route(u,leader.node.position-forward*(80+float(i/4)*55)+side*((i%4-1.5)*40))
				u.state="跟随队长"
				group.coordinating+=1


func set_stance(value: String) -> void:
	mark_player_control(selected)
	for id in selected:
		if squads[id].kind in Models.INFANTRY: squads[id].stance=value
	notice="已应用姿态："+{"auto":"自动","stand":"站立","crouch":"蹲伏","prone":"卧倒"}.get(value,value)


func _animate_stance(u: Dictionary,delta: float) -> void:
	var stance: String=u.stance
	if stance=="auto": stance="stand" if u.moved else "crouch" if u.kind in ["mortar","medic","engineer"] and (u.target>=0 or u.state=="救护伤员") else "prone" if u.suppression>0.65 or u.kind in ["sniper","mg"] and u.target>=0 else "crouch" if u.target>=0 else "stand"
	var torso: Node3D=u.model.get_node("Torso")
	u.model.rotation.z=lerp_angle(u.model.rotation.z,-1.48 if stance=="prone" else 0,minf(1,delta*8))
	u.model.position.y=lerpf(u.model.position.y,2.0 if stance=="prone" else -2.5 if stance=="crouch" else 0,minf(1,delta*8))
	torso.rotation.z=lerp_angle(torso.rotation.z,-0.25 if stance=="crouch" else 0,minf(1,delta*8))
	for leg_name in ["LegL","LegR"]:
		var leg: Node3D=u.model.get_node(leg_name)
		var knee: Node3D=leg.get_node("Knee")
		var step: float=sin(u.walk_phase+(PI if leg_name=="LegR" else 0.0)) if u.moved else 0.0
		leg.rotation.z=0.9+step*0.2 if stance=="crouch" else step*0.12 if stance=="prone" else step*0.55
		knee.rotation.z=-1.7 if stance=="crouch" else -0.15 if stance=="prone" else -maxf(0,step)*0.65
	for arm_name in ["ArmL","ArmR"]:
		var arm: Node3D=torso.get_node_or_null(arm_name)
		if arm:
			var working: bool=u.state in ["救护伤员","区域火力支援","远程火力支援"] and not u.moved
			arm.rotation.z=sin(elapsed*5)*0.3-0.2 if working else sin(u.walk_phase)*0.09 if u.moved else 0.0
	var mortar_model: Node3D=u.model.get_node_or_null("Mortar")
	if mortar_model:
		mortar_model.visible=not u.moved
		mortar_model.global_transform=Transform3D(u.node.global_basis.scaled(Vector3.ONE*0.4),u.node.to_global(Vector3(7,0,3)))
	if stance=="prone":
		torso.get_node("Weapon").rotation.z=1.35
	else:
		torso.get_node("Weapon").rotation.z=0


func force_stats(allied: bool) -> Dictionary:
	var stats:={"alive":0,"infantry":0,"vehicles":0,"wounded":0,"fighting":0,"moving":0,"suppressed":0,"lost":0,"health":0.0}
	for u in squads:
		if u.allied!=allied: continue
		if not u.alive:
			stats.lost+=1
			continue
		stats.alive+=1
		stats.vehicles+=1 if not u.kind in Models.INFANTRY else 0
		stats.infantry+=1 if u.kind in Models.INFANTRY else 0
		stats.wounded+=1 if u.hp<u.max_hp else 0
		stats.fighting+=1 if u.target>=0 else 0
		stats.moving+=1 if u.waypoint<u.path.size() else 0
		stats.suppressed+=1 if u.suppression>0.5 else 0
		stats.health+=u.hp/u.max_hp
	return stats


func _merge_static_parts(parent: Node3D) -> void:
	var batches: Dictionary={}
	var parts: Array[Node]=parent.get_children()
	for part in parts:
		if not part is MeshInstance3D or part.mesh==null or part.get_child_count()>0: continue
		var material: Material=part.material_override
		if not batches.has(material):
			var tool:=SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			batches[material]=tool
		for surface in part.mesh.get_surface_count():
			batches[material].append_from(part.mesh,surface,part.transform)
	for material in batches:
		var combined:=MeshInstance3D.new()
		combined.name="MergedDetails"
		combined.mesh=batches[material].commit()
		combined.material_override=material
		parent.add_child(combined)
	for part in parts:
		if part is MeshInstance3D and part.get_child_count()==0: part.free()


const SUPPORT={
 "bombard":{"name":"选中炮兵区域压制","cost":0,"cooldown":0},
 "uav":{"name":"无人机侦察","cost":15,"cooldown":35},
 "fighter":{"name":"战斗机精确打击","cost":30,"cooldown":45},
 "attack_plane":{"name":"攻击机扫射","cost":25,"cooldown":40},
 "bomber":{"name":"轰炸机投弹","cost":45,"cooldown":65},
 "helicopter":{"name":"直升机医疗投送","cost":20,"cooldown":40},
 "sandbags":{"name":"构筑沙袋","cost":8,"cooldown":5},
 "trench":{"name":"开挖战壕","cost":12,"cooldown":8},
 "bunker":{"name":"构筑地堡","cost":20,"cooldown":12},
 "mines":{"name":"布设雷场","cost":12,"cooldown":8},
 "wire":{"name":"布设铁丝网","cost":8,"cooldown":5},
 "hedgehog":{"name":"反坦克障碍","cost":10,"cooldown":6}
}
func arm_support(kind: String) -> void:
	if not SUPPORT.has(kind): return
	support_target_mode=kind
	support_hover=null
	notice=SUPPORT[kind].name+"：左键地面指定位置，Esc取消"
	_update_hud()


func execute_support(point: Vector3) -> bool:
	var kind:=support_target_mode
	if not SUPPORT.has(kind): return false
	if kind=="bombard": mark_player_control(selected)
	point.y=surface_height(point.x,point.z)
	if kind=="bombard":
		var count:=0
		for id in selected:
			var u: Dictionary=squads[id]
			if not u.alive or not u.kind in INDIRECT: continue
			u.bombard=true
			u.resting=false
			u.fire_position=point
			u.target=-1
			u.focus=false
			u.building=-1
			u.march=false
			u.hold=false
			u.queue.clear()
			u.manual_until=elapsed+10
			var away: Vector3=(u.node.position-point).normalized()
			if _flat_distance(u.node.position,point)>weapon_range(u): _request_route(u,point+away*weapon_range(u)*0.85)
			else:
				u.erase("pending_route")
				u.path=PackedVector3Array()
			u.state="区域火力支援"
			count+=1
		notice="%d个炮兵单位执行区域压制；警戒可停止"%count
		support_target_mode=""
		support_markers.append({"kind":kind,"target":point,"expires":elapsed+10})
		return count>0
	var spec: Dictionary=SUPPORT[kind]
	if support_points<spec.cost or elapsed<float(support_cooldowns.get(kind,0)):
		notice="支援点不足或尚在冷却"
		return false
	if kind in ["sandbags","trench","bunker","mines","wire","hedgehog"]:
		var nearby:=false
		for u in squads:
			if u.alive and u.allied and u.kind=="engineer" and _flat_distance(u.node.position,point)<240: nearby=true
		if not nearby or not clear_walk_segment(point,point):
			notice="需要240米内存活工兵，且位置必须可通行"
			return false
		if field_works.size()>=24:
			notice="场上工事已达24处上限"
			return false
		var model:=Models.create(kind)
		add_child(model)
		model.position=point
		field_works.append({"kind":kind,"node":model,"pos":point,"ttl":600.0,"used":false})
		physical_cover.fort(model,kind)
		_refresh_cover_navigation(point)
	else:
		if support_flights.size()>=3:
			notice="空中支援航线繁忙"
			return false
		var model:=Models.create(kind)
		add_child(model)
		model.position=point+Vector3(-1000,300,0)
		support_flights.append({"node":model,"kind":kind,"target":point,"age":0.0,"fired":false})
		if kind=="uav":
			recon_until=elapsed+45
			recon_center=point
	support_points-=spec.cost
	support_cooldowns[kind]=elapsed+spec.cooldown
	support_target_mode=""
	support_markers.append({"kind":kind,"target":point,"expires":elapsed+12})
	notice=spec.name+"已执行"
	return true


func _step_support(dt: float) -> void:
	for index in range(support_markers.size()-1,-1,-1):
		if support_markers[index].expires<elapsed: support_markers.remove_at(index)
	for i in range(support_flights.size()-1,-1,-1):
		var flight: Dictionary=support_flights[i]
		flight.age+=dt
		flight.node.position=flight.target+Vector3(-1000+flight.age*240,300+sin(flight.age)*12,0)
		var rotor: Node3D=flight.node.get_node_or_null("Rotor")
		if rotor: rotor.rotate_y(dt*18)
		if flight.age>=4 and not flight.fired:
			flight.fired=true
			if flight.kind=="helicopter":
				var cache:=Models.create("supply")
				add_child(cache)
				cache.position=flight.target
				field_works.append({"kind":"medical_cache","node":cache,"pos":flight.target,"ttl":75.0,"used":false})
			elif flight.kind!="uav":
				var impacts:=support_impacts(flight.kind,flight.target)
				for shot in impacts.size():
					var impact: Vector3=impacts[shot]
					fx.launch(flight.kind,flight.node.position,impact,float(Ammo.spec(flight.kind).damage),-1,-1,true,shot*0.12)
		if flight.age>9:
			flight.node.queue_free()
			support_flights.remove_at(i)
	for i in range(field_works.size()-1,-1,-1):
		var work: Dictionary=field_works[i]
		work.ttl-=dt
		if work.kind=="medical_cache":
			for u in squads:
				if u.allied and treatable(u,bool(u.resting)) and _flat_distance(u.node.position,work.pos)<180:
					u.hp=minf(u.max_hp,u.hp+dt*4)
					u.heal_flash=0.3
		elif work.kind=="mines" and not work.used:
			for id in _near_units(work.pos,55):
				var u: Dictionary=squads[id]
				if u.alive and not u.allied and _flat_distance(u.node.position,work.pos)<55:
					work.used=true
					work.ttl=0
					fx.impact("engineer",work.pos)
					_hit_unit(u,180,0.6)
					break
		if work.ttl<=0:
			physical_cover.remove_owner(work.node)
			work.node.queue_free()
			field_works.remove_at(i)
			_refresh_cover_navigation(work.pos)

func _refresh_cover_navigation(point: Vector3) -> void:
	_path_cache.clear()
	_sight_cache.clear()
	var center:=cell_at(point)
	for z in range(-3,4):
		for x in range(-3,4): _refresh_cell(center+Vector2i(x,z))

func _auto_build_cover(u: Dictionary) -> void:
	u.build_after=elapsed+60
	if field_works.size()>=48: return
	var stock: Dictionary=economy.stock if u.allied else economy.enemy_stock
	if stock.parts<8: return
	var toward: Vector3=(squads[u.target].node.position-u.node.position).normalized()
	var point: Vector3=u.node.position+toward*18
	point.y=surface_height(point.x,point.z)
	for work in field_works:
		if _flat_distance(work.pos,point)<75: return
	if physical_cover.blocks(point,25): return
	var model:=Models.create("sandbags")
	add_child(model)
	model.position=point
	model.rotation.y=atan2(toward.x,toward.z)
	physical_cover.fort(model,"sandbags")
	field_works.append({"kind":"sandbags","node":model,"pos":point,"ttl":600.0,"used":false})
	stock.parts-=8
	_refresh_cover_navigation(point)
	u.state="构筑防御掩体"


func support_impacts(kind: String,point: Vector3) -> Array[Vector3]:
	var impacts: Array[Vector3]=[]
	var count:=6 if kind=="attack_plane" else 3 if kind=="bomber" else 1
	for i in count:
		var impact:=point+Vector3((float(i)-float(count-1)*0.5)*24,0,0)
		impact.y=surface_height(impact.x,impact.z)+2
		impacts.append(impact)
	return impacts


func support_radius(kind: String) -> float:
	if kind=="helicopter": return 180
	if kind=="uav": return int(MAX_SIGHT)
	if kind in ["sandbags","trench","bunker"]: return 65
	if kind in ["wire","hedgehog"]: return 45
	if kind=="mines": return 55
	if kind=="bombard":
		var radius:=0.0
		for id in selected:
			if squads[id].kind in INDIRECT: radius=maxf(radius,float(Ammo.spec(squads[id].kind).blast))
		return radius
	return float(Ammo.spec(kind).blast)


func objective_at(point: Vector3) -> int:
	for i in objectives.size():
		if _flat_distance(point,objectives[i].pos)<165: return i
	return -1


func _capture_destination(center: Vector3,desired: Vector3) -> Vector3:
	var cell:=cell_at(center)
	var best:=center
	var distance:=INF
	for z in range(-4,5):
		for x in range(-4,5):
			var candidate:=cell+Vector2i(x,z)
			if not navigation.is_in_boundsv(candidate) or navigation.is_point_solid(candidate): continue
			var p: Vector2=navigation.get_point_position(candidate)
			var world:=Vector3(p.x,surface_height(p.x,p.y),p.y)
			if _flat_distance(world,center)>145: continue
			var cost:=_flat_distance(world,desired)
			if cost<distance:
				distance=cost
				best=world
	return best


func _pick_objective(screen: Vector2) -> int:
	var camera:=get_viewport().get_camera_3d()
	for i in objectives.size():
		var top: Vector3=objectives[i].pos+Vector3.UP*85
		if not camera.is_position_behind(top) and camera.unproject_position(top).distance_to(screen)<35: return i
	var ground=pick_ground(screen)
	return objective_at(ground) if ground!=null else -1


func _reorganize_allies() -> void:
	# Modern combined-arms inspired, reduced game formation, not a national TO&E.
	for org in organizations:
		if org.company>=5: continue
		var roles: Array=["rifle","rifle","rifle","rifle","mg","assault","antitank","rifle"] if org.squad<2 else ["sniper","radio","mg","medic","antitank","engineer","mortar","mortar"]
		for i in org.members.size():
			var unit: Dictionary=squads[org.members[i]]
			unit.kind=roles[i]
			Weapons.initialize(unit)
	for kind in ["mortar","mortar_gun","sniper","medic"]:
		select_kind(kind)
		save_task_group({"mortar":"迫击炮支援分队","mortar_gun":"重迫击炮排","sniper":"精确射手分队","medic":"医疗救护分队"}[kind])
		task_groups[-1].autonomy=false
	selected.clear()


func organization_members(company: int,platoon: int,squad_index: int=-1) -> Array:
	var members: Array=[]
	for id in squads.size():
		var unit: Dictionary=squads[id]
		if unit.alive and unit.allied and unit.company==company and unit.platoon==platoon and unit.get("sector",0)==active_sector:
			if squad_index<0 or unit.org>=0 and organizations[unit.org].squad==squad_index: members.append(id)
	return members


func order_members(members: Array,rest: bool) -> void:
	var previous:=selected.duplicate()
	selected.assign(members)
	if rest: rest_selected()
	else: stop_selected()
	selected.assign(previous)
	_refresh_selection()


func members_status(members: Array) -> String:
	var alive:=0
	var resting:=0
	var healing:=0
	var moving:=0
	var wounded:=0
	for id in members:
		var unit: Dictionary=squads[id]
		if not unit.alive: continue
		alive+=1
		resting+=1 if unit.resting else 0
		healing+=1 if unit.heal_flash>0 else 0
		moving+=1 if unit.waypoint<unit.path.size() and not unit.hold else 0
		wounded+=1 if unit.hp<unit.max_hp else 0
	return "%d人 · 休整%d 治疗%d 行军%d 伤员%d"%[alive,resting,healing,moving,wounded]
