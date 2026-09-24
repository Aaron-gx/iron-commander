extends Node3D
const Profiles=preload("res://scripts/demo/possession_profiles.gd")
## Direct control shares the RTS unit's health, armor, reload and projectiles.
var battle: Node3D
var active:=false
var unit_id:=-1
var camera: Camera3D
var rts_camera: Camera3D
var yaw:=0.0
var pitch:=0.0
var weapon: Node3D
var readout: Label
var layer: CanvasLayer
var reticle: Label
var last_message:=""
var fire_held:=false
var optics: Control
var aiming:=false
var aim_blend:=0.0
var jump_height:=0.0
var jump_velocity:=0.0
var recoil:=0.0
var pause_button: Button
var profile: Dictionary={}
var target_readout: Label
var target_id:=-1
var target_building:=-1
var target_hold:=0.0
var confirmed_damage:=0.0
var hit_until:=0.0
var flight_yaw:=0.0
var flight_altitude:=0.0
var vehicle_speed:=0.0
var measured_kph:=0.0
var interior: Node3D

func _ready() -> void:
	camera=Camera3D.new()
	camera.near=0.15
	camera.far=14000
	camera.fov=72
	add_child(camera)
	layer=CanvasLayer.new()
	add_child(layer)
	readout=Label.new()
	readout.position=Vector2(26,26)
	readout.add_theme_font_size_override("font_size",20)
	layer.add_child(readout)
	reticle=Label.new()
	reticle.text="+"
	reticle.add_theme_font_size_override("font_size",30)
	layer.add_child(reticle)
	target_readout=Label.new()
	target_readout.add_theme_font_size_override("font_size",22)
	target_readout.add_theme_color_override("font_color",Color("f6dca9"))
	layer.add_child(target_readout)
	optics=Control.new()
	optics.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	optics.mouse_filter=Control.MOUSE_FILTER_IGNORE
	optics.draw.connect(_draw_optics)
	layer.add_child(optics)
	pause_button=Button.new()
	pause_button.position=Vector2(26,130)
	pause_button.pressed.connect(toggle_pause)
	layer.add_child(pause_button)
	layer.move_child(readout,-1)
	layer.move_child(reticle,-1)
	layer.hide()

func enter(id: int) -> bool:
	# 第一人称驾乘需要最高清晰度：暂停全局动态分辨率，固定 1.0 渲染缩放。
	PerformanceManager.set_dynamic_enabled(false)
	if active or battle.ui_modal or battle.outcome!="" or id<0 or id>=battle.squads.size(): return false
	var u: Dictionary=battle.squads[id]
	if not u.alive or not u.allied: return false
	profile=Profiles.get_profile(u.kind)
	unit_id=id
	active=true
	rts_camera=get_viewport().get_camera_3d()
	rts_camera.set_process(false)
	rts_camera.set_process_unhandled_input(false)
	u.possessed=true
	# 原生存储接管了 `possessed` 的读取（武器扫描靠它跳过被接管单位），
	# 直接写字典会让原生侧读到旧值。
	battle.store_refresh(id)
	u.erase("pending_route")
	u.path=PackedVector3Array()
	u.queue.clear()
	u.bombard=false
	u.resting=false
	u.hold=true
	u.target=-1
	u.building=-1
	u.state="玩家接管"
	u.model.visible=false
	u.ring.visible=false
	battle.dragging=false
	battle.support_target_mode=""
	yaw=atan2(-u.heading.x,-u.heading.z)
	pitch=0
	flight_yaw=yaw
	flight_altitude=maxf(u.node.position.y,battle.surface_height(u.node.position.x,u.node.position.z)+240)
	vehicle_speed=0
	measured_kph=0
	target_id=-1
	target_building=-1
	hit_until=0
	confirmed_damage=0
	aiming=false
	aim_blend=0
	jump_height=0
	jump_velocity=0
	recoil=0
	camera.fov=profile.fov
	if weapon: weapon.queue_free()
	if interior: interior.queue_free(); interior=null
	if u.kind not in battle.Models.INFANTRY:
		interior=preload("res://scripts/demo/cockpit_builder.gd").create(u.kind)
		camera.add_child(interior)
	weapon=Node3D.new()
	camera.add_child(weapon)
	if u.kind in battle.Models.INFANTRY and not u.kind in battle.INDIRECT and not u.kind in battle.LOGISTICS:
		weapon.add_child(battle.Models.weapon(u.kind))
		weapon.rotation.y=PI/2
		weapon.scale=Vector3.ONE*0.13
		weapon.position=Vector3(0.55,-0.55,-1.25)
		battle.Models.rod(weapon,"Sleeve",Vector3(-4,-6,3),Vector3(0,-2,1),1.2,"camo")
		battle.Models.sphere(weapon,"Glove",Vector3(0,-1.7,0.8),Vector3(1.3,1,1.1),"dark")
	elif u.kind=="medic":
		battle.Models.box(weapon,"MedicalKit",Vector3(0.6,-0.8,-1.6),Vector3(0.55,0.4,0.28),"camo")
		battle.Models.box(weapon,"CrossH",Vector3(0.6,-0.76,-1.44),Vector3(0.27,0.07,0.02),"white")
		battle.Models.box(weapon,"CrossV",Vector3(0.6,-0.76,-1.43),Vector3(0.07,0.24,0.02),"white")
	for objective in battle.objectives: objective.label.hide()
	camera.make_current()
	battle.hud.hide()
	layer.show()
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE if battle.paused else Input.MOUSE_MODE_CAPTURED
	optics.visible=not u.kind in battle.Models.INFANTRY or u.kind in battle.INDIRECT
	last_message=""
	_update_camera(u)
	var sun:=battle.get_node_or_null("Sun") as DirectionalLight3D
	if sun:
		sun.shadow_enabled=true
		sun.directional_shadow_max_distance=600
	get_viewport().scaling_3d_scale=1.0
	return true

func leave() -> void:
	if not active: return
	# 退出驾乘后恢复全局动态分辨率调节。
	PerformanceManager.set_dynamic_enabled(true)
	var u: Dictionary=battle.squads[unit_id]
	u.possessed=false
	battle.store_refresh(unit_id)
	battle._ground_unit(u,1.0)
	u.hold=true
	u.state="警戒" if u.alive else "阵亡"
	active=false
	fire_held=false
	camera.clear_current()
	var focus: Vector3=u.node.global_position
	rts_camera.global_position=focus+Vector3(0,240,320)
	rts_camera._clamp_position()
	rts_camera.look_at(focus+Vector3.UP*8)
	rts_camera.make_current()
	rts_camera.set_process(true)
	rts_camera.set_process_unhandled_input(true)
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	battle.hud.show()
	for objective in battle.objectives: objective.label.show()
	layer.hide()
	if weapon: weapon.queue_free(); weapon=null
	if interior: interior.queue_free(); interior=null
	battle._update_soldier_lod()
	battle._refresh_selection()
	battle.set_performance_mode(battle.performance_mode)

func _exit_tree() -> void:
	if active: Input.mouse_mode=Input.MOUSE_MODE_VISIBLE

func _input(event: InputEvent) -> void:
	if not active: return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_ESCAPE,KEY_TAB,KEY_F]:
			leave()
		elif event.keycode==KEY_SPACE: jump()
		elif event.keycode==KEY_P: toggle_pause()
		elif event.keycode==KEY_R:
			battle.Weapons.reload_weapon(battle.squads[unit_id])
			battle.store_refresh(unit_id)
		elif event.keycode==KEY_C:
			var u: Dictionary=battle.squads[unit_id]
			if u.kind in battle.Models.INFANTRY:
				u.stance="stand" if u.stance=="crouch" else "crouch"
				last_message="蹲伏 · 掩体后隐蔽" if u.stance=="crouch" else "站立 · 越过低掩体射击"
	if active and event is InputEventMouseMotion and not battle.paused:
		yaw-=event.relative.x*0.0025
		pitch=clampf(pitch-event.relative.y*0.0025,-1.2,1.15)
	if active and event is InputEventMouseButton and not battle.paused:
		if event.button_index==MOUSE_BUTTON_LEFT: fire_held=event.pressed
		if event.button_index==MOUSE_BUTTON_RIGHT: aiming=event.pressed
	if battle.paused and event is InputEventMouseButton: return
	get_viewport().set_input_as_handled()

func toggle_pause() -> void:
	battle.paused=not battle.paused
	fire_held=false
	aiming=false
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE if battle.paused else Input.MOUSE_MODE_CAPTURED

func jump() -> bool:
	if not active or battle.paused or jump_height>0 or not battle.squads[unit_id].kind in battle.Models.INFANTRY: return false
	jump_velocity=32.0
	jump_height=0.01
	return true

func _process(dt: float) -> void:
	if not active: return
	var u: Dictionary=battle.squads[unit_id]
	if not u.alive or battle.outcome!="":
		leave()
		return
	if not battle.paused:
		var input:=Vector2(float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A)),float(Input.is_physical_key_pressed(KEY_W))-float(Input.is_physical_key_pressed(KEY_S)))
		move_unit(input,dt)
		if jump_height>0:
			jump_velocity-=90.0*dt
			jump_height=maxf(0,jump_height+jump_velocity*dt)
			u.node.position.y+=jump_height
		aim_blend=move_toward(aim_blend,1.0 if aiming else 0.0,dt*5)
		camera.fov=lerpf(float(profile.fov),float(profile.zoom),aim_blend)
		recoil=move_toward(recoil,0.0,dt*0.8)
		if weapon and u.kind in battle.Models.INFANTRY:
			weapon.position=Vector3(0.55,-0.55,-1.25).lerp(Vector3(0,-0.38,-0.92),aim_blend)+Vector3(0,0,recoil)
			weapon.visible=not (u.kind=="sniper" and aim_blend>0.9)
		_update_camera(u)
		if fire_held:
			for shot in 4:
				if not fire(): break
	reticle.position=get_viewport().get_visible_rect().size*0.5-Vector2(8,19)
	optics.visible=not u.kind in battle.Models.INFANTRY or u.kind in battle.INDIRECT or (u.kind=="sniper" and aim_blend>0.01)
	optics.queue_redraw()
	pause_button.text="继续" if battle.paused else "暂停"
	pause_button.tooltip_text="暂停或恢复（P）"
	var status_text: String="已暂停" if battle.paused else "换装 %.1f 秒"%u.reload_remaining if u.reload_remaining>0 else "就绪" if u.cooldown<=0 else "击发间隔 %.2f 秒"%u.cooldown
	readout.text="%s / #%d\n%s %.0f / %.0f    %s  %d / %d\n%s    %s"%[profile.name,unit_id+1,"生命" if u.kind in battle.Models.INFANTRY else "机体" if u.kind=="attack_plane" else "车体",u.hp,u.max_hp,battle.Ammo.spec(u.kind).name,u.ammo,u.reserve,status_text,last_message]
	if u.kind in ["supply","repair","fuel","command"]:
		var stores: Dictionary=battle.economy.stock
		readout.text="%s / #%d\n车体 %.0f / %.0f  ·  燃油 %.0f%%\n粮食 %d · 弹药 %d · 零件 %d\n%s"%[profile.name,unit_id+1,u.hp,u.max_hp,u.get("fuel",100.0),stores.food,stores.ammo,stores.parts,last_message]
	if interior: preload("res://scripts/demo/cockpit_builder.gd").update_instruments(interior,u,measured_kph,battle)
	_update_target_readout(dt)

func confirm_hit(id: int,building: int,damage: float) -> void:
	if not active: return
	target_id=id
	target_building=building
	confirmed_damage=damage
	hit_until=battle.elapsed+0.35
	target_hold=2.0

func _update_target_readout(dt: float) -> void:
	var hit:=aim_hit()
	if hit.target>=0 or hit.building>=0:
		target_id=hit.target
		target_building=hit.building
		target_hold=1.2
	else: target_hold=maxf(0,target_hold-dt)
	var center:=get_viewport().get_visible_rect().size*0.5
	target_readout.position=center+Vector2(35,48)
	target_readout.text=""
	if target_hold>0 and target_id>=0:
		var target: Dictionary=battle.squads[target_id]
		target_readout.text="%s  %.0f / %.0f"%[battle.SPECS[target.kind].name,target.hp,target.max_hp]
		if not target.alive: target_readout.text+="  击毁" if target.kind not in battle.Models.INFANTRY else "  击倒"
	elif target_hold>0 and target_building>=0:
		var target: Dictionary=battle.structures[target_building]
		target_readout.text="建筑  %.0f / %.0f"%[target.hp,target.max_hp]
	if battle.elapsed<hit_until:
		target_readout.text+="\n命中 -%.0f"%confirmed_damage if confirmed_damage>0 else "\n未击穿"
		reticle.modulate=Color("ffd07a")
	else: reticle.modulate=Color.WHITE

func _draw_optics() -> void:
	if not active: return
	var size:=get_viewport().get_visible_rect().size
	var center:=size*0.5
	var color:=Color(0.5,1,0.74,0.85)
	if profile.style=="driver":
		var dial:=Vector2(size.x*0.5,size.y*0.94)
		optics.draw_string(ThemeDB.fallback_font,dial+Vector2(-48,-12),"%03d km/h"%int(measured_kph),HORIZONTAL_ALIGNMENT_LEFT,-1,20,Color.WHITE)
		return
	if profile.style=="flight":
		var u: Dictionary=battle.squads[unit_id]
		var horizon:=center+Vector2(0,(float(u.flight_pitch)-pitch)*size.y)
		optics.draw_line(horizon+Vector2(-200,0).rotated(-u.bank),horizon+Vector2(200,0).rotated(-u.bank),color,2,true)
		optics.draw_string(ThemeDB.fallback_font,Vector2(35,size.y-38),"IAS %03d   AGL %04d   THR %03d%%"%[u.airspeed*0.36,u.node.position.y-battle.surface_height(u.node.position.x,u.node.position.z),u.throttle*100],HORIZONTAL_ALIGNMENT_LEFT,-1,24,color)
		return
	if profile.style=="tank":
		optics.draw_rect(Rect2(0,0,size.x*0.14,size.y),Color(0.015,0.02,0.015,0.96))
		optics.draw_rect(Rect2(size.x*0.86,0,size.x*0.14,size.y),Color(0.015,0.02,0.015,0.96))
	elif profile.style=="artillery":
		optics.draw_rect(Rect2(0,size.y*0.88,size.x,size.y*0.12),Color("2e342c"))
		optics.draw_string(ThemeDB.fallback_font,Vector2(size.x-340,size.y-70),"ELEV %+.1f   AZ %03d"%[rad_to_deg(pitch),posmod(int(rad_to_deg(yaw)),360)],HORIZONTAL_ALIGNMENT_LEFT,-1,20,color)
	elif profile.style=="aa":
		for radius in [55,110,165]: optics.draw_arc(center,radius,0,TAU,64,color,1,true)
	if battle.squads[unit_id].kind=="sniper":
		var radius:=size.y*0.38
		optics.draw_arc(center,radius+size.length()*0.5,0,TAU,128,Color(0.01,0.015,0.01,aim_blend),size.length(),true)
		optics.draw_arc(center,radius,0,TAU,96,Color(0.02,0.03,0.02,aim_blend),4,true)
		optics.draw_line(center-Vector2(radius,0),center+Vector2(radius,0),Color(0,0,0,aim_blend),1.5)
		optics.draw_line(center-Vector2(0,radius),center+Vector2(0,radius),Color(0,0,0,aim_blend),1.5)
	optics.draw_rect(Rect2(0,0,size.x,12),Color(0.02,0.04,0.035,0.9))
	optics.draw_rect(Rect2(0,size.y-55,size.x,55),Color(0.02,0.04,0.035,0.9))
	for i in range(-5,6):
		var x:=center.x+i*28
		optics.draw_line(Vector2(x,center.y+50),Vector2(x,center.y+50+(12 if i%2==0 else 6)),color,1)
	optics.draw_line(center+Vector2(-140,50),center+Vector2(140,50),color,1)
	optics.draw_arc(center,120,0,TAU,64,Color(0.4,1,0.7,0.3),1,true)
	optics.draw_string(ThemeDB.fallback_font,Vector2(26,size.y-22),"瞄准镜 / 方位 %03d / 仰角 %+.1f / %s"%[posmod(int(rad_to_deg(yaw)),360),rad_to_deg(pitch),battle.SPECS[battle.squads[unit_id].kind].name],HORIZONTAL_ALIGNMENT_LEFT,-1,18,color)

func move_unit(input: Vector2,dt: float) -> void:
	var u: Dictionary=battle.squads[unit_id]
	if u.kind=="attack_plane":
		flight_yaw-=input.x*dt*0.65
		var climb:=float(Input.is_physical_key_pressed(KEY_E))-float(Input.is_physical_key_pressed(KEY_Q))
		flight_altitude+=climb*dt*100
		var ground: float=battle.surface_height(u.node.position.x,u.node.position.z)
		flight_altitude=maxf(flight_altitude,ground+140)
		for distance in [300.0,600.0,1000.0]:
			var ahead: Vector3=u.node.position+u.heading*distance
			flight_altitude=maxf(flight_altitude,battle.surface_height(ahead.x,ahead.z)+140)
		var desired_pitch:=clampf((flight_altitude-u.node.position.y)*0.004,-0.25,0.45)
		battle.Flight.step(battle,u,dt,flight_yaw,desired_pitch,input.y)
		last_message=("地面瞄准镜｜" if pitch< -0.25 else "驾驶舱｜")+"鼠标瞄准 A/D转向 W/S油门 E/Q升降｜保高度"
		return
	var forward:=Vector3(-sin(yaw),0,-cos(yaw))
	var right:=Vector3(cos(yaw),0,-sin(yaw))
	var direction: Vector3=(forward*input.y+right*input.x).limit_length()
	if not u.kind in battle.Models.INFANTRY:
		var top_speed: float={"apc":90,"recon":110,"supply":95,"fuel":85,"repair":80,"command":90,"tank":65,"light_tank":75,"heavy_tank":50}.get(u.kind,55)/0.36
		if battle.woods.has(battle.cell_at(u.node.position)): top_speed*=0.55
		if u.get("fuel",100.0)<=0: top_speed*=0.2
		var wanted:=input.y*top_speed if input.y>=0 else input.y*top_speed*0.28
		var acceleration:=90.0 if is_zero_approx(input.y) or signf(wanted)!=signf(vehicle_speed) else 45.0
		vehicle_speed=move_toward(vehicle_speed,wanted,acceleration*dt)
		u.heading=u.heading.rotated(Vector3.UP,-input.x*dt*0.9*clampf(absf(vehicle_speed)/50,0.15,1))
		direction=u.heading
	var start: Vector3=u.node.position
	var step: Vector3=direction*(float(battle.SPECS[u.kind].speed) if u.kind in battle.Models.INFANTRY else vehicle_speed)*minf(dt,0.1)
	if u.kind in battle.Models.INFANTRY and u.stance=="crouch": step*=0.6
	var radius:=4.0 if u.kind in battle.Models.INFANTRY else 23.0
	u.moved=false
	for axis in [Vector3(step.x,0,0),Vector3(0,0,step.z)]:
		var dest: Vector3=u.node.position+axis
		var clear: bool=battle.direct_clear(u.node.position,dest,radius)
		if clear: u.node.position=dest
	u.moved=start.distance_to(u.node.position)>0.01
	# 玩家接管的单位不经过主移动循环，而表现层同步现在只遍历"本步动过谁"的表，
	# 所以必须显式登记，否则这个单位的 impostor 不会跟随。
	# 登记走 _mark_view_moved 而不是自己 push id：id 的取法（traffic_index）
	# 收在一处，调用点各自去找下标容易漏。
	if u.moved: battle._mark_view_moved(u)
	measured_kph=battle._flat_distance(start,u.node.position)/maxf(dt,0.001)*0.36
	if u.kind not in battle.Models.INFANTRY: u.fuel=maxf(0,float(u.get("fuel",100.0))-battle._flat_distance(start,u.node.position)*0.0005)
	if not u.moved and dt>0: vehicle_speed=0
	if u.kind in battle.Models.INFANTRY and direction.length()>0.01: u.heading=direction.normalized()
	battle._ground_unit(u,dt)
	u.state="玩家接管"

func _update_camera(u: Dictionary) -> void:
	camera.position=u.node.to_global(profile.eye)
	if u.kind in battle.Models.INFANTRY and u.stance=="crouch": camera.position.y-=7
	camera.rotation=Vector3(pitch,yaw,0)
	if u.kind=="attack_plane": camera.rotation.z=-u.bank
	if interior and u.kind=="attack_plane":
		# Free look moves the view inside the cockpit; the aircraft does not follow the mouse.
		interior.global_basis=Basis.from_euler(Vector3(float(u.get("flight_pitch",0)),flight_yaw,-float(u.get("bank",0))))
		# Downward aim switches to the nose sensor so the panel cannot cover the target.
		interior.visible=pitch>= -0.25
	u.model.visible=false

func aim_hit() -> Dictionary:
	var u: Dictionary=battle.squads[unit_id]
	var reach: float=200.0 if u.kind in battle.LOGISTICS else battle.weapon_range(u)
	var start:=camera.global_position
	var end: Vector3=start-camera.global_basis.z*reach
	var result:={"pos":end,"target":-1,"building":-1}
	var nearest: float=reach
	var cover: Dictionary=battle.physical_cover.trace(start,end)
	if not cover.is_empty():
		nearest=start.distance_to(cover.position)
		result={"pos":cover.position,"target":-1,"building":int(cover.collider.get_meta("cover_building",-1))}
	# Clip against terrain and structure bounds before selecting a unit.
	for i in range(1,ceili(reach/6)+1):
		var point:=start.lerp(end,minf(1,float(i)*6/reach))
		if point.y<=battle.surface_height(point.x,point.z):
			if start.distance_to(point)<nearest:
				nearest=start.distance_to(point)
				result={"pos":point,"target":-1,"building":-1}
			break
	for id in battle.structures.size():
		var b: Dictionary=battle.structures[id]
		if b.destroyed: continue
		var hit: Variant=battle.structure_hit(b,start,end)
		if hit!=null and start.distance_to(hit)<nearest:
			nearest=start.distance_to(hit)
			result={"pos":hit,"target":-1,"building":id}
	for id in battle._near_units(start,reach):
		var other: Dictionary=battle.squads[id]
		if id==unit_id or not other.alive: continue
		var height:=11.0 if other.get("stance","")=="crouch" else 18.0
		var bounds:=AABB(Vector3(-4,0,-4),Vector3(10,height,8)) if other.kind in battle.Models.INFANTRY else AABB(Vector3(-26,0,-17),Vector3(52,32,34))
		var hit: Variant=bounds.intersects_segment(other.node.to_local(start),other.node.to_local(end))
		if hit!=null:
			var point: Vector3=other.node.to_global(hit)
			if start.distance_to(point)<nearest:
				nearest=start.distance_to(point)
				result={"pos":point,"target":id,"building":-1}
	if u.kind in battle.INDIRECT and result.target<0 and result.building<0:
		result.pos.y=battle.surface_height(result.pos.x,result.pos.z)+2
	return result

func fire() -> bool:
	if not active or battle.paused: return false
	var u: Dictionary=battle.squads[unit_id]
	if u.cooldown>0 or u.reload_remaining>0: return false
	var hit:=aim_hit()
	if u.kind=="attack_plane":
		var aim: Vector3=(hit.pos-u.node.position).normalized()
		if aim.dot(u.heading)<0.25:
			last_message="目标超出前向火力扇区，请A/D转向"
			return false
	if u.kind in battle.LOGISTICS:
		last_message="无可服务目标"
		if hit.target<0: return false
		var friend: Dictionary=battle.squads[hit.target]
		# 交战中也能救：脱离伤害 3 秒即可，正在休整的伤员放宽到 5 秒。
		if not friend.allied or not battle._out_of_damage(friend,bool(friend.resting)): return false
		if u.kind=="medic" and friend.kind in battle.Models.INFANTRY and friend.hp<friend.max_hp and camera.position.distance_to(hit.pos)<=150:
			friend.hp=minf(friend.max_hp,friend.hp+10)
			friend.heal_flash=1.4
			battle.healing_total+=10
		elif u.kind=="repair" and not friend.kind in battle.Models.INFANTRY and friend.hp<friend.max_hp:
			friend.hp=minf(friend.max_hp,friend.hp+18)
			friend.heal_flash=1.4
		elif u.kind in ["fuel","supply","command"]: friend.suppression=maxf(0,friend.suppression-0.2)
		else: return false
		u.cooldown=1.5
		battle.store_refresh(unit_id)
		last_message="已执行支援"
		return true
	if u.kind in battle.INDIRECT and battle._flat_distance(u.node.position,hit.pos)<70:
		last_message="最小射程 70 米"
		return false
	if not battle.Weapons.consume(u): return false
	# `consume` 写在字典里的 ammo/cooldown 要同步回原生存储。
	battle.store_refresh(unit_id)
	var damage: float=battle.Ammo.spec(u.kind).damage
	if hit.target>=0: damage*=battle.damage_multiplier(u,battle.squads[hit.target])
	var muzzle: Vector3=camera.global_position+camera.global_basis*Vector3(0.55,-0.45,-2.5)
	battle.fx.launch(u.kind,muzzle,hit.pos,damage,hit.target,hit.building,true,0.0,unit_id)
	last_message="射击 / %.0f 米"%camera.position.distance_to(hit.pos)
	if weapon and u.kind in battle.Models.INFANTRY:
		recoil=0.12
	return true
