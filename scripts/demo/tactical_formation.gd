extends RefCounted
## Persistent squad slots, commander succession and local traffic separation.
var battle: Node3D
var serial:=0
var bins: Dictionary={}
var positions:=PackedVector2Array()
var radii:=PackedFloat32Array()
var traffic_time:=0.0
var neighbor_cache: Dictionary={}

func layout(members: Array, destination: Vector3, basis: Basis, capture: bool) -> Dictionary:
	var groups: Dictionary={}
	for id in members:
		var u: Dictionary=battle.squads[id]
		var key: int=u.org if u.org>=0 else -id-1
		if not groups.has(key): groups[key]=[]
		groups[key].append(id)
	var goals: Dictionary={}
	var occupied: Dictionary={}
	var group_index:=0
	var capture_count:=0
	var perimeter_count:=0
	for key in groups:
		var ids: Array=groups[key]
		var columns:=maxi(1,ceili(sqrt(float(groups.size()))))
		var anchor:=Vector3(-float(group_index/columns)*210,0,(group_index%columns-(columns-1)*0.5)*230)
		if battle.formation==1: anchor=Vector3(-group_index*180,0,0)
		elif battle.formation==2: anchor=Vector3(-float((group_index+1)/2)*210,0,(1 if group_index%2==0 else -1)*float((group_index+1)/2)*230)
		for i in ids.size():
			var id: int=ids[i]
			var u: Dictionary=battle.squads[id]
			var infantry: bool=u.kind in battle.Models.INFANTRY
			var offset:=Vector3(-float(i/4)*46,0,(i%4-1.5)*36)
			if battle.formation==1: offset=Vector3(-i*32,0,0)
			elif battle.formation==2: offset=Vector3(-float(i/2)*38,0,(1 if i%2==0 else -1)*float((i+1)/2)*38)
			if not infantry: offset=Vector3(-120,0,0)
			if members.size()==1: offset=Vector3.ZERO
			var goal:=destination+basis*(anchor+offset)
			var inside:=capture and infantry and capture_count<8
			if inside:
				var angle:=TAU*capture_count/8.0
				goal=destination+Vector3(cos(angle),0,sin(angle))*100
				capture_count+=1
			elif capture:
				# Only one assault element enters the circle. The rest secure spaced rings.
				var ring:=0
				var slot:=perimeter_count
				while slot>=16+ring*6:
					slot-=16+ring*6
					ring+=1
				var radius:=260.0+ring*100.0
				var angle:=TAU*slot/float(16+ring*6)
				goal=destination+basis*Vector3(cos(angle)*radius,0,sin(angle)*radius)
				perimeter_count+=1
			goals[id]=open_slot(goal,occupied,36 if infantry else 64,destination if inside else Vector3.INF)
		group_index+=1
	return goals

func open_slot(desired: Vector3, occupied: Dictionary, spacing: float, capture_center:=Vector3.INF, max_radius:=145.0) -> Vector3:
	# Preserve sub-cell positions; navigation cells must not merge multiple assigned slots.
	for attempt in 241:
		var ring:=ceili(float(attempt)/16)
		var angle:=TAU*(attempt%16)/16.0
		var p:=desired+Vector3(cos(angle),0,sin(angle))*ring*36
		if capture_center!=Vector3.INF and battle._flat_distance(p,capture_center)>max_radius: continue
		var cell: Vector2i=battle.cell_at(p)
		if not battle.navigation.is_in_boundsv(cell) or battle.navigation.is_point_solid(cell): continue
		p.y=battle.surface_height(p.x,p.z)
		if battle.physical_cover.blocks(p,spacing*0.25): continue
		var bucket:=Vector2i(floori(p.x/80),floori(p.z/80))
		var clear:=true
		for z in range(-1,2):
			for x in range(-1,2):
				for slot in occupied.get(bucket+Vector2i(x,z),[]):
					if battle._flat_distance(slot.pos,p)<maxf(spacing,slot.spacing): clear=false
		if not clear: continue
		p.y=battle.surface_height(p.x,p.z)
		if not occupied.has(bucket): occupied[bucket]=[]
		occupied[bucket].append({"pos":p,"spacing":spacing})
		return p
	return Vector3.INF

func coordinate() -> void:
	for org in battle.organizations:
		var alive: Array=[]
		for id in org.members:
			if battle.squads[id].alive: alive.append(id)
		if alive.is_empty(): continue
		var old: int=org.get("leader",alive[0])
		if not alive.has(old) and org.allied:
			var successor: Dictionary=battle.squads[alive[0]]
			battle.log_event("%s%d连%d排%d班：队长阵亡，#%d接任"%[battle.SECTOR_NAMES[successor.get("sector",0)],org.company+1,org.platoon+1,org.squad+1,alive[0]+1])
		org.leader=old if alive.has(old) else alive[0]
		var leader: Dictionary=battle.squads[org.leader]
		var remaining: Dictionary={}
		for id in alive:
			var u: Dictionary=battle.squads[id]
			u.formation_pace=1.0
			if not _coordinated(u): continue
			var token: int=u.formation_order
			remaining[token]=maxf(remaining.get(token,0),battle._flat_distance(u.node.position,u.formation_goal))
		for id in alive:
			var u: Dictionary=battle.squads[id]
			if not _coordinated(u): continue
			var distance: float=battle._flat_distance(u.node.position,u.formation_goal)
			# Leaders and fast runners slow to keep their own ordered section together.
			if distance>60 and remaining[u.formation_order]-distance>140: u.formation_pace=0.6
			if u.target<0 and not u.march and leader.get("formation_order",-1)==u.formation_order and leader.target>=0 and battle.squads[leader.target].alive:
				if battle.Ammo.armor_factor(u.kind,battle.squads[leader.target].kind)>0: u.target=leader.target
			if u.waypoint>=u.path.size() and not u.has("pending_route") and distance>65 and not battle._can_engage(u):
				battle._request_route(u,u.formation_goal)
				u.state="班长整队 · 返回分配阵位"

func _coordinated(u: Dictionary) -> bool:
	# 状态串现在带失败原因后缀（"无可达路线·主河无桥"），精确相等会漏判，
	# 于是走不通的单位被班长反复拉回阵位、不停重算路线。
	return u.has("formation_goal") and not u.hold and not u.resting and not u.bombard and not u.get("possessed",false) and u.queue.is_empty() and not u.state.begins_with("无可达路线")

func rebuild_traffic(delta: float) -> void:
	traffic_time+=delta
	bins.clear()
	neighbor_cache.clear()
	positions.resize(battle.squads.size())
	radii.resize(battle.squads.size())
	for id in battle.squads.size():
		var u: Dictionary=battle.squads[id]
		if not u.alive or u.kind=="attack_plane": continue
		var point: Vector3=u.node.position
		u.traffic_index=id
		positions[id]=Vector2(point.x,point.z)
		radii[id]=9.0 if u.kind in battle.Models.INFANTRY else 24.0
		var cell:=Vector2i(floori(point.x/64),floori(point.z/64))
		if not bins.has(cell): bins[cell]=[]
		bins[cell].append(id)

func commit_step(u: Dictionary,point: Vector3) -> void:
	positions[u.traffic_index]=Vector2(point.x,point.z)

func separated_step(u: Dictionary, next: Vector3, heading: Vector3, travel: float) -> Vector3:
	var p: Vector3=u.node.position
	if traffic_time<float(u.get("traffic_yield_until",0)): return p
	var id: int=u.traffic_index
	var reach: float=radii[id]+24+travel
	var first:=Vector2i(floori((p.x-reach)/64),floori((p.z-reach)/64))
	var last:=Vector2i(floori((p.x+reach)/64),floori((p.z+reach)/64))
	var key:=Vector4i(first.x,first.y,last.x,last.y)
	var nearby: Array
	if neighbor_cache.has(key): nearby=neighbor_cache[key]
	else:
		nearby=[]
		for z in range(first.y,last.y+1):
			for x in range(first.x,last.x+1): nearby.append_array(bins.get(Vector2i(x,z),[]))
		neighbor_cache[key]=nearby
	if _space_free(id,Vector2(p.x,p.z),Vector2(next.x,next.z),nearby): return next
	# Yield at bottlenecks; side steps are checked against terrain and physical cover.
	var side:=Vector3(-heading.z,0,heading.x)
	for sign_value in [1.0,-1.0]:
		var candidate: Vector3=p+(heading*0.25+side*sign_value)*travel
		if _space_free(id,Vector2(p.x,p.z),Vector2(candidate.x,candidate.z),nearby) and battle.clear_walk_segment(p,candidate) and not battle.physical_cover.blocks(candidate,4 if radii[id]<10 else 18): return candidate
	u.traffic_yield_until=traffic_time+0.12
	return p

func _space_free(id: int,p: Vector2,next: Vector2,nearby: Array) -> bool:
	var radius:=radii[id]
	for other: int in nearby:
		if other==id: continue
		var clearance:=radius+radii[other]
		var after:=next.distance_squared_to(positions[other])
		if after>=clearance*clearance: continue
		var before:=p.distance_squared_to(positions[other])
		if after<clearance*clearance and after<before-0.01: return false
	return true
