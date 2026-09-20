extends RefCounted
const M=preload("res://scripts/demo/unit_model_catalog.gd")
static func display(root: Node3D,name: String,p: Vector3,title: String) -> void:
	M.box(root,name+"Rim",p,Vector3(0.64,0.42,0.065),"metal")
	M.box(root,name+"Glass",p+Vector3(0,0,0.04),Vector3(0.57,0.35,0.025),"dark")
	var label:=Label3D.new()
	label.name=name
	label.text=title
	label.font_size=28
	label.pixel_size=0.0011
	label.modulate=Color("b8c6ae")
	label.position=p+Vector3(0,0,0.056)
	root.add_child(label)

static func update_instruments(root: Node3D,u: Dictionary,kph: float,battle: Node3D) -> void:
	var screen:=root.get_node_or_null("EquipmentDisplay") as Label3D
	if screen:
		var titles: Dictionary={"supply":"CARGO / SUPPLY","repair":"RECOVERY / WINCH","fuel":"PUMP / PRESSURE","command":"C2 / NETWORK","apc":"TROOP / GUN","recon":"RECON / GUN","aa":"AIR SEARCH","mlrs":"SALVO SELECT","spg":"GUN LAYING"}
		screen.text="%s\nHP %03d / %03d\n%s"%[titles.get(u.kind,"WEAPON STATUS"),u.hp,u.max_hp,"FUEL %03d%%"%u.get("fuel",100) if u.kind in ["supply","repair","fuel","command"] else "AMMO %03d / %03d"%[u.ammo,u.reserve]]
	var flight:=root.get_node_or_null("FlightDisplay") as Label3D
	if flight: flight.text="FLIGHT\nIAS %03d  AGL %04d\nTHR %03d%% / ALT HOLD"%[u.get("airspeed",0)*0.36,u.node.position.y-battle.surface_height(u.node.position.x,u.node.position.z),u.get("throttle",0)*100]
	var needle:=root.get_node_or_null("SpeedNeedle") as Node3D
	if needle: needle.rotation.z=lerpf(2.3,-2.3,clampf(kph/120,0,1))

static func create(kind: String) -> Node3D:
	var root:=Node3D.new()
	root.name="Interior_"+kind
	var tank: bool=kind in ["tank","light_tank","heavy_tank"]
	var flight:=kind=="attack_plane"
	var armored: bool=kind in ["apc","recon","command","spg"]
	var emplacement: bool=kind in ["howitzer","mortar_gun","aa"]
	M.box(root,"Dashboard",Vector3(0,-1.05,-1.9),Vector3(2.2 if flight else 3.2,0.45,0.75),"dark")
	if tank:
		var aperture: float={"light_tank":1.46,"tank":1.3,"heavy_tank":1.13}[kind]
		for side in [-1,1]: M.box(root,"PeriscopeHousing",Vector3(side*aperture,0,-2),Vector3(0.48,2.4,0.7),"armor")
		M.box(root,"OpticalBrow",Vector3(0,1.08,-2),Vector3(2.6,0.4,0.7),"dark")
	elif emplacement:
		M.box(root,"GunShield",Vector3(0,-0.95,-2.3),Vector3(3.2,0.6,0.12),"armor")
		M.rod(root,"OpticalMount",Vector3(-1,-1,-1.9),Vector3(-1,0.1,-1.9),0.06,"metal")
		var sight:=TorusMesh.new()
		sight.inner_radius=0.13
		sight.outer_radius=0.16
		M.part(root,"ArtillerySight",Vector3(-1,0.1,-1.9),sight,"metal").rotation.x=PI/2
	elif flight:
		for side in [-1,1]:
			M.rod(root,"CanopyBow",Vector3(side*1.5,-1,-2.1),Vector3(side*1.7,1.8,-2.8),0.05,"metal")
			M.box(root,"SideConsole",Vector3(side*1.25,-1,-1.2),Vector3(0.35,0.45,1.8),"dark")
		M.rod(root,"ControlStick",Vector3(0,-1.4,-1.25),Vector3(0,-0.65,-1.4),0.055,"metal")
		M.box(root,"StickGrip",Vector3(0,-0.6,-1.4),Vector3(0.13,0.23,0.15),"rubber")
		display(root,"FlightDisplay",Vector3(-0.55,-0.78,-1.5),"FLIGHT")
		M.rod(root,"ThrottleLever",Vector3(-1.2,-0.8,-1.3),Vector3(-1.2,-0.55,-1.6),0.035,"rubber")
	else:
		for side in [-1,1]: M.rod(root,"WindshieldPillar",Vector3(side*1.8,-1,-2),Vector3(side*1.65,1.3,-2.3),0.07 if armored else 0.045,"armor" if armored else "metal")
		if armored: M.box(root,"ArmoredDivider",Vector3(-0.9,0.3,-2.6),Vector3(0.12,1.8,0.15),"armor")
	if not flight:
		var wheel:=TorusMesh.new()
		wheel.inner_radius=0.22 if tank or emplacement else 0.32
		wheel.outer_radius=wheel.inner_radius+0.04
		M.part(root,"TraverseWheel" if tank or emplacement else "SteeringWheel",Vector3(-0.35,-0.68,-1.3),wheel,"rubber").rotation.x=PI/2-0.3
		for angle in [0.0,2.1,4.2]: M.rod(root,"Spoke",Vector3(-0.35,-0.68,-1.3),Vector3(-0.35+cos(angle)*0.3,-0.68+sin(angle)*0.3,-1.3),0.025,"metal")
	for i in (0 if flight else 3):
		var x: float=-0.9+i*0.28
		M.cylinder(root,"Gauge%d"%i,Vector3(x,-0.68,-1.55),0.1,0.03,"metal").rotation.x=PI/2
		M.cylinder(root,"GaugeFace%d"%i,Vector3(x,-0.68,-1.53),0.09,0.012,"dark").rotation.x=PI/2
		for tick in 9:
			var angle:=lerpf(-PI*0.75,PI*0.75,tick/8.0)-PI/2
			var axis:=Vector3(cos(angle),sin(angle),0)
			M.rod(root,"Tick",Vector3(x,-0.68,-1.521)+axis*0.066,Vector3(x,-0.68,-1.521)+axis*0.081,0.002,"white")
		var needle:=Node3D.new()
		needle.name="SpeedNeedle" if i==0 else "Needle%d"%i
		needle.position=Vector3(x,-0.68,-1.515)
		root.add_child(needle)
		M.rod(needle,"Pointer",Vector3.ZERO,Vector3(0,0.07,0),0.003,"white")
	for i in 8: M.box(root,"Switch%d"%i,Vector3(0.15+(i%4)*0.12,-0.77-(i/4)*0.09,-1.49),Vector3(0.045,0.035,0.04),"red" if i==0 else "white")
	var label:=Label3D.new()
	label.text=M.CATALOG.get(kind,kind)+"\n"+{"fuel":"FUEL / 压力监控","repair":"RECOVERY / 绞盘","supply":"CARGO / 载重","command":"C2 / 通信","apc":"TROOP / 舱门","recon":"RECON / 侦察"}.get(kind,"FIRE CONTROL")
	label.font_size=28
	label.pixel_size=0.0014
	label.position=Vector3(0.6,-1.07,-1.49)
	root.add_child(label)
	if kind in ["command","mlrs","aa","spg"]:
		M.box(root,"TacticalTerminal",Vector3(0.85,-0.55,-1.7),Vector3(0.65,0.5,0.15),"dark")
		M.box(root,"RadarScreen",Vector3(0.85,-0.55,-1.61),Vector3(0.55,0.39,0.02),"dark")
		for i in 4: M.rod(root,"RadarGrid",Vector3(0.61,-0.7+i*0.09,-1.59),Vector3(1.09,-0.7+i*0.09,-1.59),0.003,"camo")
	display(root,"EquipmentDisplay",Vector3(0.55,-0.78,-1.48),"")
	match kind:
		"apc":
			M.rod(root,"HatchHandle",Vector3(1.1,0.4,-1.9),Vector3(1.3,0.4,-1.9),0.025,"metal")
			for i in 4: M.box(root,"TroopStatusLight",Vector3(1.15+i*0.08,-0.75,-1.6),Vector3(0.045,0.06,0.02),"camo")
		"fuel":
			M.cylinder(root,"PressureGauge",Vector3(1.25,-0.65,-1.55),0.15,0.06,"metal").rotation.x=PI/2
			M.box(root,"PumpCutoff",Vector3(1.25,-0.9,-1.5),Vector3(0.12,0.12,0.06),"red")
		"repair":
			for x in [1.13,1.32]: M.rod(root,"WinchLever",Vector3(x,-1,-1.6),Vector3(x,-0.6,-1.6),0.03,"metal")
		"command": display(root,"RadioDisplay",Vector3(1.3,-0.35,-1.9),"C2 LINK / ONLINE\nNORTH / CENTER / SOUTH")
		"recon": display(root,"ObservationDisplay",Vector3(1.3,-0.4,-1.9),"OBSERVATION\nSCOUT / RANGE")
		"supply": display(root,"CargoDisplay",Vector3(1.3,-0.75,-1.9),"CARGO MANIFEST\nFOOD / AMMO / PARTS")
		"mlrs":
			for i in 12: M.box(root,"TubeStatus%d"%i,Vector3(1.05+(i%4)*0.12,-0.6-(i/4)*0.11,-1.6),Vector3(0.065,0.055,0.025),"camo")
		"spg": M.rod(root,"BreechControl",Vector3(1.2,-1,-1.6),Vector3(1.2,-0.5,-1.6),0.055,"metal")
		"heavy_tank": M.box(root,"ReinforcedMantlet",Vector3(0,-0.44,-2),Vector3(2.4,0.16,0.3),"armor")
		"light_tank": M.box(root,"WideFieldSelector",Vector3(1.1,-0.6,-1.5),Vector3(0.12,0.2,0.09),"white")
	return root
