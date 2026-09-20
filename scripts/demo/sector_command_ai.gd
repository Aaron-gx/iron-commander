extends RefCounted
## 战区指挥层级：集团军→师→团逐级授权。玩家不在的战区由这里对敌作战。
## 与 tactical_formation / sector_economy / physical_cover 同构：battle 由宿主注入，
## 单独成文件才能独立压测，也不再往 regiment_battle 里堆两千行。
##
## 只下探到团（platoon）级：3 集团军 × 6 师 × 4 团 = 63 个命令主体（有的师不满编），
## 班与兵交给既有的 tactics.coordinate 和班长接替。每帧全量遍历 2532 个单位不可接受，
## 所以"什么时候想"由 next_plan/next_think 决定并错峰，"什么时候做"由 pending 队列
## 加微秒预算决定，战力统计则搭 _combat_step 那趟已经在跑的分帧车。

var battle: Node3D
# AI 正在替玩家下令的窗口：这期间选择集是临时换出去的，HUD 刷新与征调必须让路。
var applying := false
var stats := {"budget_hits": 0, "orders": 0, "planned": 0, "verbose": false,
	"ms_avg": 0.0, "ms_max": 0.0, "steps": 0}

const ARMY_PERIOD := 8.0
const DIVISION_PERIOD := 5.0
const REGIMENT_PERIOD := 3.5
const STEP_BUDGET_USEC := 900
const MAX_ORDERS_PER_TICK := 2
const ROUTE_BACKLOG_LIMIT := 120
const RECONCILE_PERIOD := 6.0
# 重扫按时间而不是按个数切：机器慢就多切几片，保证任何机器上都不会出现一次长停顿。
const RECONCILE_SLICE_USEC := 600
const STATS_PERIOD := 2.0
const RESERVE_REFIT_SECONDS := 25.0

var armies: Array[Dictionary] = []
var divisions: Dictionary = {}
var regiments: Dictionary = {}
# 待下达的团键。命令一律走玩家的 issue_order 管线，这里只产出目标。
var pending: Array[int] = []
var _reconcile_next := 0.0
var _stats_next := 0.0
var _role_cache: Dictionary = {}
var _rolls: Dictionary = {}
var _reconcile_cursor := -1
var _window_id := 0


func _army(sector: int) -> Dictionary:
	while armies.size() <= sector:
		var index: int = armies.size()
		armies.append({"sector": index, "name": "%s集团军" % battle.SECTOR_NAMES[index], "doctrine": "alert",
			"doctrine_locked": false, "main_objective": -1, "secondary_objective": -1,
			"threat": 0.0, "strength": 0.0, "ratio": 1.0, "committed": 0.0, "center": Vector3.ZERO,
			"contested_since": {}, "reserve_divisions": [], "reserve_committed": false, "reserve_due": 0.0,
			"next_plan": 0.0, "jump": Vector3.ZERO, "posture": "警戒", "order": ""})
	return armies[sector]


func army(sector: int) -> Dictionary:
	return _army(sector)


func _division(sector: int, company: int) -> Dictionary:
	var key: int = sector * 10 + company
	if not divisions.has(key):
		divisions[key] = {"key": key, "sector": sector, "company": company,
			"name": "%s%d师" % [battle.SECTOR_NAMES[sector], company + 1],
			"way": "", "objective": -1, "regiments": [], "strength": 0.0,
			"next_plan": 0.0, "order": ""}
	return divisions[key]


func _regiment_key(u: Dictionary) -> int:
	return int(u.get("sector", 0)) * 1000 + int(u.company) * 10 + int(u.platoon)


func regiment(key: int) -> Dictionary:
	return regiments[key]


func _new_regiment(key: int) -> Dictionary:
	return {"key": key, "sector": int(key / 1000), "company": int(key / 10) % 100, "platoon": key % 10,
		"name": "", "members": [], "role": "line", "roles": {}, "has_logistics": false,
		"rally": Vector3.ZERO, "center": Vector3.ZERO,
		"strength": 0.0, "loss_ratio": 1.0, "suppression": 0.0, "full_hp": 0.0,
		"hp_sum": 0.0, "n": 0, "sup_sum": 0.0, "enemy_hp_sum": 0.0, "enemy_n": 0,
		"objective": -1, "goal": Vector3.ZERO, "way": "", "decision": "", "focus": -1,
		"next_think": 0.0, "queued": false, "last_order": "", "last_goal": Vector3.ZERO, "last_focus": -1, "last_order_at": -99.0,
		"refit_until": 0.0}


# 兵种决定团级角色：火力与后勤不该跟着步兵一起冲锋。查询结果缓存：reconcile 每次
# 都要给上千个单位判角色，不该反复线性扫 INFANTRY。
func _role_of(kind: String) -> String:
	if _role_cache.has(kind): return _role_cache[kind]
	var role := "line"
	if kind in battle.INDIRECT: role = "fire"
	elif kind in battle.LOGISTICS: role = "logistics"
	elif not kind in battle.Models.INFANTRY: role = "armor"
	_role_cache[kind] = role
	return role


# 全量重扫只找我军：编制、位置、角色都取自这里，新征调的单位因此自动落进对应的团。
# 敌方兵力不在这扫，由 accumulate 从战斗分帧循环里喂进来。重扫本身切片摊到几个
# 0.25s 的 tick 上，否则一次整表扫描就是一个 20ms 的可见卡顿。
func reconcile() -> void:
	_reconcile_begin()
	while _reconcile_cursor >= 0:
		_reconcile_slice(true)


func _reconcile_begin() -> void:
	if battle == null: return
	_rolls.clear()
	_reconcile_cursor = 0


func _reconcile_slice(urgent := false) -> void:
	var start := Time.get_ticks_usec()
	var total: int = battle.squads.size()
	while _reconcile_cursor < total:
		var id: int = _reconcile_cursor
		var u: Dictionary = battle.squads[id]
		_reconcile_cursor += 1
		if not u.alive or not u.allied or u.kind == "attack_plane": continue
		var key: int = _regiment_key(u)
		if not _rolls.has(key):
			_rolls[key] = {"members": [], "pos": Vector3.ZERO, "home": Vector3.ZERO, "hp": 0.0, "roles": {}}
		var roll: Dictionary = _rolls[key]
		roll.members.append(id)
		roll.pos += u.node.position
		roll.home += u.home
		roll.hp += u.max_hp
		var role: String = _role_of(str(u.kind))
		roll.roles[role] = int(roll.roles.get(role, 0)) + 1
		if not urgent and Time.get_ticks_usec() - start > RECONCILE_SLICE_USEC: return
	_finish_reconcile()


func _finish_reconcile() -> void:
	_reconcile_cursor = -1
	var rolls: Dictionary = _rolls
	for key in rolls:
		var roll: Dictionary = rolls[key]
		var r: Dictionary = regiments[key] if regiments.has(key) else _new_regiment(int(key))
		regiments[key] = r
		var heads: int = maxi(1, roll.members.size())
		r.members.assign(roll.members)
		r.center = roll.pos / float(heads)
		r.rally = roll.home / float(heads)
		if float(r.full_hp) <= 0.0: r.full_hp = roll.hp
		var best_role := "line"
		var best_count := -1
		for role in roll.roles:
			if int(roll.roles[role]) > best_count:
				best_count = int(roll.roles[role])
				best_role = role
		r.role = best_role
		r.name = "%s%s%d团" % [battle.SECTOR_NAMES[r.sector], int(r.company) + 1, int(r.platoon) + 1]
		r.roles.assign(roll.roles)
		r.has_logistics = roll.roles.has("logistics")
		r.queued = false
	for key in regiments.keys():
		if not rolls.has(key): regiments.erase(key)
	_rebuild_divisions()
	var now: float = battle.elapsed
	# 冷启动必须错峰，否则第一帧就把 3 军 + 18 师 + 63 团的计划一次性跑完。
	for key in regiments:
		var r: Dictionary = regiments[key]
		if float(r.next_think) <= 0.0: r.next_think = now + float(int(key) % 24) * 0.15
	for sector in 3:
		var a: Dictionary = _army(sector)
		if float(a.next_plan) <= 0.0: a.next_plan = now + sector * 2.4
	for key in divisions:
		var d: Dictionary = divisions[key]
		if float(d.next_plan) <= 0.0: d.next_plan = now + float(int(key) % 9) * 0.5
	for i in range(pending.size() - 1, -1, -1):
		if not regiments.has(pending[i]): pending.remove_at(i)
	_reconcile_next = now + RECONCILE_PERIOD
	_stats_next = maxf(_stats_next, now + STATS_PERIOD)
	if stats.verbose:
		print("COMMANDAI | armies=%d divisions=%d regiments=%d" % [armies.size(), divisions.size(), regiments.size()])


# 空的整建制裁撤后师也跟着消失，否则面板会列出早就不存在的师。
func _rebuild_divisions() -> void:
	for key in divisions.keys():
		divisions[key].regiments.assign([])
	for key in regiments:
		var r: Dictionary = regiments[key]
		_division(r.sector, r.company).regiments.append(int(key))
	for key in divisions.keys():
		if (divisions[key] as Dictionary).regiments.is_empty(): divisions.erase(key)
	for key in divisions:
		var d: Dictionary = divisions[key]
		d.strength = 0.0
		for rk in d.regiments: d.strength += float(regiments[rk].strength)


# 战力统计挂在既有的分帧战斗循环里，绝不新开一次全量遍历。
func accumulate(u: Dictionary) -> void:
	# 分帧扫描的一轮和统计窗口不严格对齐，不去重就会把同一单位累加两次。
	if int(u.get("ai_window", -1)) == _window_id: return
	u.ai_window = _window_id
	var key: int = _regiment_key(u)
	if not regiments.has(key): return
	var r: Dictionary = regiments[key]
	if u.allied:
		r.hp_sum += u.hp
		r.n += 1
		r.sup_sum += u.suppression
	else:
		r.enemy_hp_sum += u.hp
		r.enemy_n += 1


# 一个统计窗口（约 1 秒，等于战斗分帧跑完一轮）结束时把累加值折成战力，然后清零等下轮。
func finalize_stats() -> void:
	var now: float = battle.elapsed
	if now < _stats_next: return
	_stats_next = now + STATS_PERIOD
	for sector in 3:
		var a: Dictionary = _army(sector)
		a.strength = 0.0
		a.threat = 0.0
		a.center = Vector3.ZERO
	var heads := 0
	for key in regiments:
		var r: Dictionary = regiments[key]
		if int(r.n) > 0:
			r.strength = float(r.hp_sum)
			r.loss_ratio = clampf(float(r.hp_sum) / maxf(1.0, float(r.full_hp)), 0.0, 1.0)
			r.suppression = float(r.sup_sum) / maxf(1.0, float(r.n))
		var a: Dictionary = _army(r.sector)
		a.strength += float(r.strength)
		a.threat += float(r.enemy_hp_sum)
		# 镜头焦点只按还活着的我方团求心，否则会被敌军位置拽走。
		if float(r.strength) > 0.0:
			a.center += r.center
			heads += 1
		r.hp_sum = 0.0
		r.sup_sum = 0.0
		r.n = 0
		r.enemy_hp_sum = 0.0
		r.enemy_n = 0
	# 师的战力不在这里逐窗口重算，由 plan_division 用到的时候现取。
	for sector in 3:
		var a: Dictionary = _army(sector)
		a.ratio = float(a.strength) / maxf(1.0, float(a.threat))
		if heads > 0: a.jump = a.center / float(heads)
	_window_id += 1


func division_strength(d: Dictionary) -> float:
	var total := 0.0
	for rk in d.regiments:
		if regiments.has(rk): total += float(regiments[rk].strength)
	return total


func step(dt: float) -> void:
	if battle == null or battle.paused or str(battle.outcome) != "": return
	var start := Time.get_ticks_usec()
	var now: float = battle.elapsed
	if now >= _reconcile_next: _reconcile_begin()
	if _reconcile_cursor >= 0: _reconcile_slice()
	finalize_stats()
	# "什么时候想"在上层排，"什么时候做"在这里按预算放行；路线队列积压就先让路。
	var issued := 0
	while issued < MAX_ORDERS_PER_TICK and not pending.is_empty():
		if Time.get_ticks_usec() - start > STEP_BUDGET_USEC:
			stats.budget_hits = int(stats.budget_hits) + 1
			break
		if battle.pending_routes.size() > ROUTE_BACKLOG_LIMIT: break
		order_regiment(int(pending.pop_front()))
		issued += 1
	_record_time(start)


# 玩家碰过的整团在 20 秒内归玩家，AI 不抢；接管粒度到团，不然同团一半人跟玩家、
# 一半人被 tactics.coordinate 拉走。
func is_player_pinned(r: Dictionary) -> bool:
	var now: float = battle.elapsed
	for id in r.members:
		var u: Dictionary = battle.squads[id]
		if not u.alive: continue
		if u.get("possessed", false): return true
		if float(u.get("player_until", 0.0)) > now: return true
	return false


func combat_members(r: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for id in r.members:
		var u: Dictionary = battle.squads[id]
		if not u.alive or u.get("possessed", false): continue
		out.append(int(id))
	return out


func _enqueue(key: int) -> void:
	if not regiments.has(key): return
	var r: Dictionary = regiments[key]
	# queued 会被每次重扫清掉，所以还要看队列里是不是已经有它，否则重扫会排重复命令。
	if r.queued or pending.has(key): return
	r.queued = true
	r.next_think = battle.elapsed
	pending.append(key)


# 玩家交还指挥权：立刻让这些团重新思考，体感上"一交就动"。
func release(members: Array) -> int:
	var touched := 0
	var seen: Dictionary = {}
	for id in members:
		var u: Dictionary = battle.squads[id]
		if not u.allied: continue
		u.player_until = 0.0
		var key: int = _regiment_key(u)
		if seen.has(key): continue
		seen[key] = true
		_enqueue(key)
		touched += 1
	return touched


func release_all() -> int:
	for u in battle.squads:
		if u.allied: u.player_until = 0.0
	for key in regiments: _enqueue(int(key))
	return regiments.size()


# 反向操作：玩家要把全部部队收归亲手指挥。
func take_over_all() -> int:
	pending.clear()
	var until: float = battle.elapsed + 999999.0
	var touched := 0
	for u in battle.squads:
		if not u.alive or not u.allied: continue
		u.player_until = until
		touched += 1
	return touched


# 命令一律走玩家那条 issue_order 管线：班阵位展开、据点吸附、rally 同步全是复用的，
# AI 只给团级锚点。deferred 恒真，任何规模都进异步路线队列而不是阻塞当帧。
func order_regiment(key: int) -> void:
	if not regiments.has(key): return
	var r: Dictionary = regiments[key]
	r.queued = false
	if is_player_pinned(r): return
	var members: Array[int] = combat_members(r)
	if members.is_empty(): return
	if str(r.decision) == "": r.decision = "hold"
	for id in members: battle.squads[id].erase("ai_retreat")
	# 重复同一道命令只压掉战报：几十个团按周期重想，全写日志会把战报刷满。
	var repeat: bool = str(r.last_order) == str(r.decision) and int(r.focus) == int(r.last_focus) and r.goal.distance_squared_to(r.last_goal) < 1.0
	var previous: Array[int] = battle.selected.duplicate()
	battle.selected.assign(members)
	applying = true
	battle.order_mode = "move" if str(r.decision) == "march" else "attack"
	match str(r.decision):
		"rest":
			battle.rest_selected(not repeat, "司令部")
		"hold":
			battle.stop_selected(not repeat, "司令部")
		_:
			battle.issue_order(r.goal, false, int(r.focus), -1, true, "司令部", repeat)
	applying = false
	battle.selected.assign(previous)
	battle._refresh_selection(false)
	r.last_order = str(r.decision)
	r.last_goal = r.goal
	r.last_focus = int(r.focus)
	r.last_order_at = battle.elapsed
	stats.orders = int(stats.orders) + 1


func _record_time(start: int) -> void:
	var spent := float(Time.get_ticks_usec() - start) / 1000.0
	stats.steps = int(stats.steps) + 1
	stats.ms_avg = float(stats.ms_avg) + (spent - float(stats.ms_avg)) / float(stats.steps)
	stats.ms_max = maxf(float(stats.ms_max), spent)
