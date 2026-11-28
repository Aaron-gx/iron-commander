extends RefCounted
## Persistent squad slots, commander succession and local traffic separation.
var battle: Node3D
var serial:=0
var bins: Dictionary={}
var positions:=PackedVector2Array()
var radii:=PackedFloat32Array()
var traffic_time:=0.0
var neighbor_cache: Dictionary={}
## 原生交通索引重建（GDExtension）开关。**默认开启：已实测为净收益。**
##
## 同一进程内的公平 A/B（tests/verify_native_traffic.gd 打印两侧分解）：
##   traffic   6.95ms → 2.98ms（2.33x）
##   单步合计  28.34ms → 24.79ms（-12.5%）
## 且与 GDScript 参考实现逐单位等价（120 步、2532 单位、位置与血量零差异）。
##
## 这个开关只控制**整段循环**的原生化。逐单位查询（commit_step / _space_free）一律
## 留在 GDScript —— 实测每步约 1000 次跨语言调用反而会把 move_loop 拖慢 15%。
## 这是本项改造最重要的约束：**原生只在"独占整段循环"时划算。**
##
## 关掉它可以让验证脚本回到纯 GDScript 参考路径做逐步比对。
var use_native_traffic := true
var _native: Object = null
var _native_probed := false
## kind → 碰撞半径，负数表示"永不进入网格"。静态数据，只建一次。
var _kind_radius := {}


## kind → 碰撞半径。飞机映射成负数（原实现在重建时 continue 掉它们，从不进 bins）。
func _kind_radius_map() -> Dictionary:
	if not _kind_radius.is_empty(): return _kind_radius
	for kind in battle.SPECS.keys():
		_kind_radius[kind] = 9.0 if kind in battle.Models.INFANTRY else 24.0
	_kind_radius["attack_plane"] = -1.0
	# 直升机在空中：地面分离力不该推它，它也不该挤地面队形（索敌走另一套索引，不受影响）。
	_kind_radius["helicopter"] = -1.0
	return _kind_radius


## 原生内核必须提供的方法清单。
##
## **为什么要逐个核对**：曾经有一份导出产物配着两小时前编的 release DLL，里面没有
## `packed_active`（后来才加的方法），而 GDScript 每步要调它 400 多次。
## 结果既不是崩溃、也不是加载失败，而是**每次调用抛一个运行时错误** ——
## 错误洪流把游戏拖成事实上的卡死，现场表现和"原生内核在 release 优化下有 bug"
## 完全一样，我为此排查了很久，最后发现只是产物陈旧。
##
## 校验一次的成本可以忽略，而它挡住的是这类最难查的故障。
const NATIVE_REQUIRED_METHODS := [
	"configure", "clear", "sync_units", "rebuild_from_squads", "unknown_kind_count",
	"set_position", "packed_positions", "packed_radii", "packed_active", "build_grid",
	"space_free", "grid_cell_count", "active_count", "invalid_input_count", "overflow_count",
]


## 惰性探测原生内核。探测失败只降级、不报错：换一台没编出扩展的机器时，
## 游戏必须照常能玩，最多是慢一些。
func _ensure_native() -> void:
	if _native_probed: return
	_native_probed = true
	if not use_native_traffic: return
	if not ClassDB.class_exists("TrafficIndex"):
		push_warning("原生 TrafficIndex 不在注册表里，分离力回退到 GDScript 实现")
		return
	_native = ClassDB.instantiate("TrafficIndex")
	if _native == null:
		push_warning("原生 TrafficIndex 实例化失败，分离力回退到 GDScript 实现")
		return
	var missing: Array = []
	for method_name in NATIVE_REQUIRED_METHODS:
		if not _native.has_method(method_name): missing.append(method_name)
	if not missing.is_empty():
		# 最典型的成因就是 release DLL 陈旧（比源码旧）。此时**必须整体回退**：
		# 带着缺失的方法继续跑，会退化成"每步几百次报错"，比直接回退难查得多。
		push_warning("原生 TrafficIndex 缺少方法 %s —— 多半是 DLL 陈旧，已整体回退到 GDScript 实现"
			% str(missing))
		_native = null


## 供验证脚本判断当前实际走的是哪条路。
func is_native_traffic_active() -> bool:
	_ensure_native()
	return _native != null
## open_slot 收集多少个合法候选再用地形评分择优。
## 默认 1 = 关掉班位级的地形微选（取第一个合法点，与改造前完全一致）。
## 为什么不默认打开：本函数按班调用（一道团级命令就是几十次），实测候选数取 2 时
## 指挥 AI 的平均单步耗时从 ~1.4ms 顶到 2.4ms，而收益只是把某个班挪几十米 ——
## 团级落点已经过地形评分（见 sector_command_ai._decide），这一层是锦上添花。
## 想要更细的班位地形利用时把它调到 2~3，代价就是上面那个耗时。
const SLOT_TERRAIN_CANDIDATES := 1
## 拿到第一个合法点之后，最多再尝试多少次去找后续候选点。
## 这是本函数最关键的性能闸门：没有它，为了凑齐候选会把 241 次尝试跑完。
const SLOT_EXTRA_ATTEMPTS := 6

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
	# 收集至多 SLOT_TERRAIN_CANDIDATES 个合法位置，再用地形评分挑最好的一个
	# （默认 1 = 关掉班位级微选，见该常量的说明）。
	var candidates: Array[Vector3]=[]
	var after_first:=0
	for attempt in 241:
		# 找到第一个合法点之后，只再给 SLOT_EXTRA_ATTEMPTS 次机会找后续候选。
		# 不设这个上限，函数会为了凑齐候选把 241 次尝试全跑完（每次都要采高度、
		# 打掩体查询、扫邻近 bin）—— 实测那一处就把指挥 AI 的平均单步耗时顶高了一倍。
		if not candidates.is_empty():
			after_first+=1
			if after_first>SLOT_EXTRA_ATTEMPTS: break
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
		if not candidates.is_empty() and _too_close(candidates,p): continue
		p.y=battle.surface_height(p.x,p.z)
		candidates.append(p)
		if candidates.size()>=SLOT_TERRAIN_CANDIDATES: break
	if candidates.is_empty(): return Vector3.INF
	var chosen: Vector3=candidates[0]
	# 只有步兵（间距小、要贴地利用掩体）才值得付评分成本；车辆间距 64，
	# 站哪都是个大目标，省下这两次评分。上下文不带 target：射界检查对"站哪一格"
	# 没有区分度，却要沿连线逐点采地形，是本函数里最贵的一项。
	if candidates.size()>1 and spacing<48.0 and battle.terrain_tactics!=null:
		var ctx: Dictionary={"threat": desired, "role": "line"}
		var best_score:=-INF
		for candidate in candidates:
			var value: float=battle.terrain_tactics.score(candidate,ctx)
			if value>best_score:
				best_score=value
				chosen=candidate
	var chosen_bucket:=Vector2i(floori(chosen.x/80),floori(chosen.z/80))
	if not occupied.has(chosen_bucket): occupied[chosen_bucket]=[]
	occupied[chosen_bucket].append({"pos":chosen,"spacing":spacing})
	return chosen


## 候选去重：同一个 36 米环上的相邻点地形几乎一致，采两个挨着的点等于白花一次评分。
func _too_close(candidates: Array[Vector3], p: Vector3) -> bool:
	for existing in candidates:
		if existing.distance_squared_to(p)<24.0*24.0: return true
	return false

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

## 只推进内部时钟，不重建空间索引。
## 给"按间隔重建"的调用方用：bins 的格子归属允许短暂过期（单位一个重建周期内的位移
## 远小于一格），但 traffic_time 必须每步前进 —— 否则 separated_step 的"让行"标记
## （traffic_yield_until）会永远不过期，被让行的单位再也不动。
func advance_traffic(delta: float) -> void:
	traffic_time+=delta


func rebuild_traffic(delta: float) -> void:
	traffic_time+=delta
	_ensure_native()
	neighbor_cache.clear()
	# 显式标注类型：battle 的静态类型是 Node3D，`battle.squads` 推不出类型，
	# 用 `:=` 会在**解析期**直接失败 —— 而且失败的是整个脚本，连带让依赖它的
	# regiment_battle.gd 一起编译不过，现场表现是"场景压根建不起来"。
	var count: int = battle.squads.size()
	positions.resize(count)
	radii.resize(count)
	if _native != null:
		# 原生**直接遍历 squads 自己读字段**，GDScript 这里只剩三件事：
		# 一次调用 + 两次批量取回。实测这一段的收益是 2.08x（7.13ms → 3.42ms）。
		#
		# 这是被实测逼出来的形态：早先让 GDScript 每步把 2500 个单位打包成数组交给
		# 原生，光那一趟解释器开销就有 ~5ms，把内核收益全部吃掉（加速只有 1.01x）。
		# 结论是**原生必须独占整段循环**，而不是在热循环里被逐单位回调。
		_native.call("rebuild_from_squads",battle.squads,_kind_radius_map())
		# 批量取回：Packed 数组赋值是引用转移，不是拷贝，回程几乎不花钱。
		# 后续逐单位查询（commit_step / _space_free）因此可以继续留在 GDScript，
		# 避免每步上千次跨语言调用 —— 那正是把 move_loop 拖慢 15% 的原因。
		positions=_native.call("packed_positions")
		radii=_native.call("packed_radii")
		# 必须把格子索引一并建出来 —— 原生只维护它自己的 grid_，而 separated_step 的
		# 邻居列表来自这里的 bins。早先这里直接 return，后果是：
		#   bins 永远为空 → nearby 永远为空 → _space_free 恒返回 true
		#   → **单位分离/避让整套逻辑完全失效**。
		# 稀疏战场上"无分离"与"有分离"恰好同解（64 米格里平均只有 0.06 个单位），
		# 所以基准和等价测试都看不出来；一旦单位挤到同一格里就会与参考路径分叉。
		#
		# 现在用扁平数组建表：predicate 用原生算好的 active_（它已经包含了
		# 存活 / 兵种已映射 / 非飞机），因此不需要再读 2500 次 Dictionary 的 alive。
		# 阵亡单位即使 radius 仍为正也绝不会混进来 —— 幽灵邻居会无谓地挡住活着的单位。
		var active: PackedByteArray=_native.call("packed_active")
		bins.clear()
		for id in count:
			if active[id]==0: continue
			var point: Vector2=positions[id]
			var cell:=Vector2i(floori(point.x/64.0),floori(point.y/64.0))
			if bins.has(cell): bins[cell].append(id)
			else: bins[cell]=[id]
		return
	bins.clear()
	for id in count:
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
	# 逐单位即时提交是**行为契约**的一部分：后面的单位必须看得见前面单位的新位置。
	# 所以这里只能是"每个单位一次写"，不能攒成批。
	#
	# 这里**刻意不调用原生**：实测每步约 1000 次跨语言调用的开销，大于这行 GDScript
	# 赋值的全部工作量，净效果是把 move_loop 拖慢 15%。原生只在"独占整段循环"时
	# 才划算（见 rebuild_traffic）。
	positions[u.traffic_index]=Vector2(point.x,point.z)

func separated_step(u: Dictionary, next: Vector3, heading: Vector3, travel: float) -> Vector3:
	var p: Vector3=u.node.position
	if traffic_time<float(u.get("traffic_yield_until",0)): return p
	var id: int=u.traffic_index
	# 逐单位查询一律留在 GDScript。
	#
	# 扩展里的 TrafficIndex.space_free() 仍然可用（并且被等价验证覆盖），但**不在热
	# 循环里调用**：实测每步约 1000 次跨语言调用的开销，超过它替代掉的邻居扫描本身，
	# 净效果是把 move_loop 拖慢 15%（10.27ms → 11.86ms）。原生的正确用法是
	# "独占整段循环"，见 rebuild_traffic。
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

## 诊断计数器：_space_free 的调用次数与内层迭代总数。
##
## 为什么必须测这个：邻居列表是按 **64 米整格拼接**出来的 reach 盒，所以它包含大量
## 实际上够不着、只是落在同一格里的单位。每步迭代数 = 调用数 × 平均候选数，
## 而候选数可能是几十到几百 —— 这是目前唯一有可能"一个数量级"地压过其它项的猜测。
## 但在测出来之前它只是猜测，前三次凭猜的假设都是错的。
var sf_calls:=0
var sf_iters:=0


func _space_free(id: int,p: Vector2,next: Vector2,nearby: Array) -> bool:
	sf_calls+=1
	var radius:=radii[id]
	for other: int in nearby:
		sf_iters+=1
		if other==id: continue
		var clearance:=radius+radii[other]
		var after:=next.distance_squared_to(positions[other])
		if after>=clearance*clearance: continue
		var before:=p.distance_squared_to(positions[other])
		if after<clearance*clearance and after<before-0.01: return false
	return true
