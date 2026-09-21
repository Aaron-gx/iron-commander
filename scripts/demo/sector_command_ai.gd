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
# 关掉后一步都不做，用于对照压测；面板上的"全部由我指挥"走接管标记，不是这里。
var enabled := true
# 只关掉自主决策（统计与花名册照跑），用于"人工下同等命令"的对照压测。
var autonomy := true
var stats := {"budget_hits": 0, "orders": 0, "planned": 0, "backlog_yields": 0, "order_ms_max": 0.0, "plan_ms_max": 0.0, "think_ms_max": 0.0, "stat_ms_max": 0.0, "verbose": false, "sector_orders": {},
	"ms_avg": 0.0, "ms_max": 0.0, "steps": 0}

const ARMY_PERIOD := 8.0
const DIVISION_PERIOD := 5.0
const REGIMENT_PERIOD := 3.5
const STEP_BUDGET_USEC := 900
const MAX_ORDERS_PER_TICK := 2
const ROUTE_BACKLOG_LIMIT := 1600
# 路线队列本身就常年有几百条的稳态（班长整队会不停重算），拿绝对值当门槛会把 AI 永久锁死。
# 所以只在自己会加剧积压时让路：比滑动均值高出一截，或绝对值离谱到失控时才停。
const ROUTE_BACKLOG_SLACK := 200.0
const ROUTE_BACKLOG_RATIO := 1.25
# 排队上限只防失控，不能小到让后面的战区永远轮不到。
const PENDING_CAP := 24
# 一次想完 63 个团会在同一个 tick 里堆出十毫秒级的尖峰，所以按游标切片轮转。
const THINK_SLICE := 20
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
var _backlog_ema := 0.0
var _keys: Array[int] = []
var _think_cursor := 0


func _army(sector: int) -> Dictionary:
	while armies.size() <= sector:
		var index: int = armies.size()
		armies.append({"sector": index, "name": "%s集团军" % battle.SECTOR_NAMES[index], "doctrine": "alert",
			"doctrine_locked": false, "main_objective": -1, "secondary_objective": -1,
			"threat": 0.0, "strength": 0.0, "ratio": 1.0, "committed": 0.0, "center": Vector3.ZERO,
			"contested_since": {}, "reserve_divisions": [], "reserve_committed": false, "reserve_due": 0.0,
			"next_plan": 0.0, "jump": Vector3.ZERO, "posture": "警戒", "order": "", "contested_count": 0, "forward": 1100.0, "recon_regiment": -1})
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
		"next_think": 0.0, "queued": false, "pinned": false, "pinned_now": false, "last_order": "", "last_goal": Vector3.ZERO, "last_focus": -1, "last_order_at": -99.0,
		"refit_until": 0.0, "recon_until": 0.0}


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
	if not enabled: return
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
	_keys.clear()
	for key in regiments: _keys.append(int(key))
	_think_cursor = _think_cursor % maxi(1, _keys.size())
	_reconcile_next = now + RECONCILE_PERIOD
	_stats_next = maxf(_stats_next, now + STATS_PERIOD)
	if stats.verbose:
		print("COMMANDAI | armies=%d divisions=%d regiments=%d" % [armies.size(), divisions.size(), regiments.size()])


# 前出侦察：离主攻目标最近的线团再往前 400 米撒一道屏，主力还在 620~900 米
# 对视时它已经先看见敌人。固守、目标已在交火、或该团被玩家接管时都不派。
func _pick_recon_regiment(a: Dictionary) -> int:
	if str(a.doctrine) == "defend": return -1
	var objective: Dictionary = _objective(int(a.main_objective))
	if objective.is_empty() or bool(objective.get("contested", false)): return -1
	var best := -1
	var best_distance := INF
	for key in regiments:
		var r: Dictionary = regiments[key]
		if int(r.sector) != int(a.sector): continue
		if str(r.role) != "line" or is_player_pinned(r): continue
		if _is_reserve_division(_division(int(r.sector), int(r.company))): continue
		var distance: float = battle._flat_distance(r.center, objective.pos)
		if distance < best_distance:
			best_distance = distance
			best = int(key)
	return best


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
	if not enabled: return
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
		# 玩家时标顺手记在这里：think 阶段每个团都要问一遍"归不归玩家"，
		# 逐成员扫一遍就是 63×48 次字典读，改成这趟车上一次算好。
		if float(u.get("player_until", 0.0)) > battle.elapsed: r.pinned = true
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
		r.pinned_now = bool(r.pinned)
		r.pinned = false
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
		_track_contest(a)
	_window_id += 1


func division_strength(d: Dictionary) -> float:
	var total := 0.0
	for rk in d.regiments:
		if regiments.has(rk): total += float(regiments[rk].strength)
	return total


# 据点对集团军主指的权重。指挥旗（objectives[2]）是唯一胜利条件，压过一切资源点。
const OBJECTIVE_VALUE := {"food": 2.0, "ammo": 2.5, "parts": 2.5, "fuel": 3.0, "base": 4.0}
const HEADQUARTERS_OBJECTIVE := 2
const DOCTRINE := {
	"defend": {"name": "固守", "commit": 0.45, "reserve": 0.34, "forward": 520.0},
	"alert": {"name": "警戒", "commit": 0.65, "reserve": 0.25, "forward": 1100.0},
	"attack": {"name": "主动进攻", "commit": 0.85, "reserve": 0.10, "forward": 2100.0},
}
const CONTEST_SECONDS := 10.0
const RESERVE_COOLDOWN := 60.0
# 主攻/助攻用同一个据点时，团之间按排号横向错开；再远就超出 165m 的据点吸附圈，
# 拿不到"一个突击班进点、其余外围警戒"的现成阵位。
const LANE_OFFSET := 110.0


func plan_armies(now: float) -> void:
	for sector in 3:
		var a: Dictionary = _army(sector)
		if now < float(a.next_plan): continue
		a.next_plan = now + ARMY_PERIOD
		_plan_army(a, now)


# 前三个军事据点只有 owner 布尔，资源据点才带 side 三态，这里统一成 -1/0/1。
func _objective_side(o: Dictionary) -> int:
	if o.has("side"): return int(o.side)
	return 1 if bool(o.get("owner", false)) else -1


func _objective(index: int) -> Dictionary:
	if index < 0 or index >= battle.objectives.size(): return {}
	return battle.objectives[index]


func _track_contest(a: Dictionary) -> void:
	var since: Dictionary = a.contested_since
	var pressed := 0
	for i in battle.objectives.size():
		var o: Dictionary = battle.objectives[i]
		if int(o.get("sector", -1)) != int(a.sector) or _objective_side(o) != 1:
			since.erase(i)
			continue
		if not bool(o.contested):
			since.erase(i)
			continue
		if not since.has(i): since[i] = battle.elapsed
		if battle.elapsed - float(since[i]) >= CONTEST_SECONDS: pressed += 1
	a.contested_count = pressed


func _autodoctrine(a: Dictionary) -> void:
	var want := str(a.doctrine)
	if not bool(a.doctrine_locked):
		if float(a.ratio) < 0.85 or int(a.contested_count) >= 2: want = "defend"
		elif float(a.ratio) > 1.45 and int(a.contested_count) <= 1: want = "attack"
		else: want = "alert"
		if want != str(a.doctrine):
			a.doctrine = want
			battle.log_event("%s集团军转为%s（敌我战力比 %.2f，告急据点 %d 处）" % [a.name, DOCTRINE[want].name, a.ratio, a.contested_count])
	a.posture = DOCTRINE[want].name
	a.forward = DOCTRINE[want].forward


func _plan_army(a: Dictionary, now: float) -> void:
	_autodoctrine(a)
	var best := -1
	var second := -1
	var best_score := -INF
	var second_score := -INF
	for i in battle.objectives.size():
		var score := _candidate_score(a, battle.objectives[i], i)
		if score > best_score:
			second_score = best_score
			second = best
			best_score = score
			best = i
		elif score > second_score:
			second_score = score
			second = i
	a.main_objective = best
	a.secondary_objective = second
	var reserve_ready := 0
	for key in divisions:
		var d: Dictionary = divisions[key]
		if int(d.sector) == int(a.sector) and _is_reserve_division(d): reserve_ready += 1
	a.reserve_divisions.assign([])
	for key in divisions:
		var d: Dictionary = divisions[key]
		if int(d.sector) == int(a.sector) and _is_reserve_division(d): a.reserve_divisions.append(int(key))
	if bool(a.reserve_committed):
		if float(a.ratio) > 1.2:
			a.reserve_committed = false
			a.reserve_due = now + RESERVE_COOLDOWN
			battle.log_event("%s集团军：战线稳定，预备队转回整备" % a.name)
	elif reserve_ready > 0 and now >= float(a.reserve_due) and float(a.threat) > float(a.strength) * 1.05 and int(a.contested_count) >= 1:
		a.reserve_committed = true
		battle.log_event("%s集团军：投入预备队 %d 个师（敌方兵力 %.0f，我方 %.0f）" % [a.name, reserve_ready, a.threat, a.strength])
	a.order = "主攻 %s" % _objective(best).get("name", "无")
	a.recon_regiment = _pick_recon_regiment(a)


# 跨战区直接 -INF：否则三个集团军会全往中央的指挥旗挤，北、南各自门口不打仗。
func _candidate_score(a: Dictionary, o: Dictionary, index: int) -> float:
	if int(o.get("sector", -1)) != int(a.sector): return -INF
	if _objective_side(o) == 1: return -INF
	if not o.has("resource") and index != HEADQUARTERS_OBJECTIVE: return -INF
	var value: float = OBJECTIVE_VALUE.get(str(o.get("resource", "")), 2.0)
	if index == HEADQUARTERS_OBJECTIVE: value = 9.0
	var penalty: float = battle._flat_distance(a.center, o.pos) / 2600.0 + float(o.get("enemy_near", 0)) * 0.22
	if bool(o.contested): penalty -= 0.5
	return value - penalty


# company 5 是既有的纵深支援群，固守时再把第 5 补充师当第二梯队。
func _is_reserve_division(d: Dictionary) -> bool:
	if int(d.company) == 5: return true
	var a: Dictionary = _army(int(d.sector))
	return str(a.doctrine) == "defend" and int(d.company) == 4


func plan_divisions(now: float) -> void:
	for key in divisions:
		var d: Dictionary = divisions[key]
		if now < float(d.next_plan): continue
		d.next_plan = now + DIVISION_PERIOD
		var a: Dictionary = _army(int(d.sector))
		if _is_reserve_division(d) and not bool(a.reserve_committed):
			d.way = "预备"
			d.objective = -1
		else:
			d.way = "主攻" if int(d.company) % 2 == 0 else "助攻"
			d.objective = int(a.main_objective) if d.way == "主攻" else int(a.secondary_objective)
			if _objective(d.objective).is_empty():
				d.way = "助攻"
				d.objective = int(a.secondary_objective)
		d.order = "%s · %s" % [a.posture, d.way]


# 团级决策树：顺序即优先级。返回 true 表示与上一条命令不同，需要重新下令。
func think_regiments(now: float) -> void:
	if _keys.is_empty(): return
	var scanned := 0
	while scanned < THINK_SLICE and scanned < _keys.size():
		var key: int = _keys[(_think_cursor + scanned) % _keys.size()]
		scanned += 1
		if not regiments.has(key): continue
		var r: Dictionary = regiments[key]
		# 已排队的跳过而不是中断，否则永远只轮到字典里最前面的几个团，
		# 后面的战区整场仗都等不到一道命令。
		if r.queued: continue
		if pending.size() >= PENDING_CAP: break
		if now < float(r.next_think): continue
		r.next_think = now + REGIMENT_PERIOD
		if bool(r.pinned_now) or bool(r.pinned): continue
		if _decide(r): _enqueue(key)
	_think_cursor = (_think_cursor + scanned) % maxi(1, _keys.size())


func _decide(r: Dictionary) -> bool:
	var now: float = battle.elapsed
	var a: Dictionary = _army(int(r.sector))
	var dkey: int = int(r.sector) * 10 + int(r.company)
	var d: Dictionary = divisions[dkey] if divisions.has(dkey) else {}
	var objective: Dictionary = _objective(int(d.get("objective", -1)))
	var decision := "march"
	var goal: Vector3 = r.rally
	# 玩家手动派出的侦察组 30 秒内不被周期决策改回去，否则刚推出去就被拉回队列。
	if now < float(r.recon_until) and str(r.role) == "line":
		r.decision = "recon"
		r.goal = _recon_goal(r, _objective(int(r.objective)))
		return str(r.last_order) != "recon" or r.goal.distance_squared_to(r.last_goal) > 1.0
	# 友方比敌军更惜命（敌方阈值 0.28）：被打残的团自行后撤休整，到期再尝试机动。
	if (float(r.loss_ratio) < 0.45 or float(r.suppression) > 0.55) or (str(r.decision) == "rest" and now < float(r.refit_until)):
		decision = "rest"
		goal = r.rally
	elif str(d.get("way", "")) == "预备" or (str(a.doctrine) == "defend" and str(r.role) == "line"
			and not objective.is_empty() and battle._flat_distance(r.center, objective.pos) < float(a.forward)):
		decision = "hold"
		goal = r.center if str(d.get("way", "")) != "预备" else r.rally
	elif str(r.role) == "logistics":
		decision = "support"
		goal = r.rally
	elif str(r.role) == "fire":
		decision = "fire"
		goal = _fire_position(r, objective)
	elif int(a.recon_regiment) == int(r.key):
		decision = "recon"
		goal = _recon_goal(r, objective)
	elif str(d.get("way", "")) == "主攻" or bool(objective.get("contested", false)):
		decision = "assault"
		goal = objective.pos if not objective.is_empty() else r.goal
	else:
		decision = "march"
		goal = _lane_goal(r, d, objective, a)
	if str(r.decision) == decision and r.goal.distance_squared_to(goal) < 150.0 * 150.0:
		return false
	if decision == "rest": r.refit_until = now + RESERVE_REFIT_SECONDS
	r.decision = decision
	r.goal = goal
	r.way = str(d.get("way", ""))
	r.objective = int(d.get("objective", -1))
	return true


# 侦察位置：主攻轴线上再向前 400 米。
func _recon_goal(r: Dictionary, objective: Dictionary) -> Vector3:
	if objective.is_empty(): return r.center
	var axis: Vector3 = objective.pos - _army(int(r.sector)).center
	axis.y = 0.0
	if axis.length_squared() < 1.0: return objective.pos
	return objective.pos + axis.normalized() * 400.0


# 火力团不跟步兵一起冲锋：退到目标约 0.78 倍射程的自家一侧，停车展开就能打。
func _fire_position(r: Dictionary, objective: Dictionary) -> Vector3:
	if objective.is_empty(): return r.rally
	var back: Vector3 = (r.center - objective.pos)
	if back.length_squared() < 1.0: back = Vector3(0, 0, 1)
	return objective.pos + back.normalized() * 900.0


# 助攻团按排号横向错开，避免整条战线挤成一根面条。
func _lane_goal(r: Dictionary, d: Dictionary, objective: Dictionary, a: Dictionary) -> Vector3:
	if objective.is_empty(): return r.rally
	var axis: Vector3 = objective.pos - a.center
	axis.y = 0.0
	if axis.length_squared() < 1.0: return objective.pos
	axis = axis.normalized()
	var lane := float(int(r.platoon) - 1)
	var side := Vector3(-axis.z, 0.0, axis.x)
	var depth := 0.0 if str(d.get("way", "")) == "主攻" else 320.0
	return objective.pos + side * lane * LANE_OFFSET - axis * depth


const DECISION_NAMES := {
	"": "待机", "march": "向目标推进", "assault": "突击夺点", "hold": "原地警戒",
	"rest": "后撤休整", "fire": "火力任务", "support": "保障位置", "recon": "前出侦察",
}


func decision_name(decision: String) -> String:
	return str(DECISION_NAMES.get(decision, decision))


# 面板指定的条令会被锁住，自动切换从此让位给玩家。
func set_doctrine(sector: int, key: String) -> void:
	if not DOCTRINE.has(key): return
	var a: Dictionary = _army(sector)
	a.doctrine = key
	a.doctrine_locked = true
	a.posture = DOCTRINE[key].name
	a.next_plan = battle.elapsed
	battle.log_event("%s集团军：玩家指定%s" % [a.name, DOCTRINE[key].name])


func unlock_doctrine(sector: int) -> void:
	var a: Dictionary = _army(sector)
	a.doctrine_locked = false
	a.next_plan = battle.elapsed


# 态势面板的数据源：只走 3 个军和它们底下的团，绝不遍历 squads。
func sector_summary(sector: int) -> Dictionary:
	var a := _army(sector)
	var units := 0
	var regiment_count := 0
	var pinned := 0
	var seconds := 0.0
	var orders: Array[String] = []
	var now: float = battle.elapsed
	for key in regiments:
		var r: Dictionary = regiments[key]
		if int(r.sector) != sector: continue
		regiment_count += 1
		units += (r.members as Array).size()
		if is_player_pinned(r):
			pinned += 1
			for id in r.members:
				var left: float = float(battle.squads[id].get("player_until", 0.0)) - now
				if left > seconds: seconds = left
		elif orders.size() < 2 and str(r.last_order) != "":
			orders.append("%s %s" % [r.name, decision_name(str(r.decision))])
	return {"units": units, "regiments": regiment_count, "pinned": pinned, "seconds": seconds, "orders": orders,
		"posture": str(a.posture), "order": str(a.order), "ratio": float(a.ratio),
		"locked": bool(a.doctrine_locked), "reserve": bool(a.reserve_committed),
		"strength": float(a.strength), "threat": float(a.threat)}


# 玩家侧显式命令：把选中部队沿本战区主攻方向再向前出 400 米侦察。
func recon_forward(ids: Array) -> int:
	var touched := 0
	var seen: Dictionary = {}
	for id in ids:
		var u: Dictionary = battle.squads[id]
		if not u.allied: continue
		var key: int = _regiment_key(u)
		if seen.has(key) or not regiments.has(key): continue
		seen[key] = true
		var r: Dictionary = regiments[key]
		var objective: Dictionary = _objective(int(_army(int(u.get("sector", 0))).main_objective))
		if objective.is_empty(): continue
		r.objective = int(_army(int(u.get("sector", 0))).main_objective)
		r.decision = "recon"
		r.goal = _recon_goal(r, objective)
		r.recon_until = battle.elapsed + 30.0
		_enqueue(key, true)
		touched += 1
	return touched


func step(dt: float) -> void:
	if not enabled or battle == null or battle.paused or str(battle.outcome) != "": return
	var start := Time.get_ticks_usec()
	var now: float = battle.elapsed
	if now >= _reconcile_next: _reconcile_begin()
	if _reconcile_cursor >= 0: _reconcile_slice()
	var phase := Time.get_ticks_usec()
	finalize_stats()
	stats.stat_ms_max = maxf(float(stats.stat_ms_max), float(Time.get_ticks_usec() - phase) / 1000.0)
	phase = Time.get_ticks_usec()
	if autonomy:
		plan_armies(now)
		plan_divisions(now)
	stats.plan_ms_max = maxf(float(stats.plan_ms_max), float(Time.get_ticks_usec() - phase) / 1000.0)
	phase = Time.get_ticks_usec()
	if autonomy: think_regiments(now)
	stats.think_ms_max = maxf(float(stats.think_ms_max), float(Time.get_ticks_usec() - phase) / 1000.0)
	# "什么时候想"在上层排，"什么时候做"在这里按预算放行；路线队列积压就先让路。
	# 预算只约束下令，不能把前面重扫与统计的时间也算进去，否则永远轮不到发令。
	_backlog_ema += (float(battle.pending_routes.size()) - _backlog_ema) * 0.1
	var drain_start := Time.get_ticks_usec()
	var issued := 0
	while issued < MAX_ORDERS_PER_TICK and not pending.is_empty():
		if Time.get_ticks_usec() - drain_start > STEP_BUDGET_USEC:
			stats.budget_hits = int(stats.budget_hits) + 1
			break
		var backlog: int = battle.pending_routes.size()
		if backlog > ROUTE_BACKLOG_LIMIT or float(backlog) > _backlog_ema * ROUTE_BACKLOG_RATIO + ROUTE_BACKLOG_SLACK:
			# 玩家一道命令就能塞进几百条，偶尔让路是正常的；把它算成预算撞墙就分不清
			# 是 AI 自己慢还是系统在排队。
			stats.backlog_yields = int(stats.backlog_yields) + 1
			break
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


func combat_members(r: Dictionary, keep_headquarters := true) -> Array[int]:
	var out: Array[int] = []
	for id in r.members:
		var u: Dictionary = battle.squads[id]
		if not u.alive or u.get("possessed", false): continue
		# 指挥车不跟着往前压，否则玩家会看见自家司令部开进敌方射程。
		if not keep_headquarters and str(u.kind) == "command": continue
		out.append(int(id))
	return out


func _enqueue(key: int, force := false) -> void:
	if not regiments.has(key): return
	var r: Dictionary = regiments[key]
	# queued 会被每次重扫清掉，所以还要看队列里是不是已经有它，否则重扫会排重复命令。
	if r.queued or pending.has(key): return
	# 交还指挥权要看见一条新战报，所以把上一条命令抹掉；周期重想则只在真变化时报。
	if force:
		r.last_order = ""
		r.last_goal = Vector3.ZERO
	r.queued = true
	r.next_think = battle.elapsed
	pending.append(key)
	stats.planned = int(stats.planned) + 1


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
		_enqueue(key, true)
		touched += 1
	return touched


func release_all() -> int:
	for u in battle.squads:
		if u.allied: u.player_until = 0.0
	for key in regiments: _enqueue(int(key), true)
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
	var order_start := Time.get_ticks_usec()
	if not regiments.has(key): return
	var r: Dictionary = regiments[key]
	r.queued = false
	if is_player_pinned(r): return
	if str(r.decision) == "": r.decision = "hold"
	var members: Array[int] = combat_members(r, str(r.decision) == "hold" or str(r.decision) == "rest")
	if members.is_empty(): return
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
	# 只把自己点亮过的选中圈还原回去。不整次跑 _refresh_selection()：那里面有一趟
	# 2532 个单位的 ring.visible 全表写入，AI 每秒下 4 条命令的话纯属白给。
	for id in members:
		var u: Dictionary = battle.squads[id]
		u.ring.visible = u.alive and battle._selection_lookup.has(id)
	r.last_order = str(r.decision)
	r.last_goal = r.goal
	r.last_focus = int(r.focus)
	r.last_order_at = battle.elapsed
	stats.orders = int(stats.orders) + 1
	stats.order_ms_max = maxf(float(stats.order_ms_max), float(Time.get_ticks_usec() - order_start) / 1000.0)
	var tally: Dictionary = stats.sector_orders
	tally[int(r.sector)] = int(tally.get(int(r.sector), 0)) + 1


func _record_time(start: int) -> void:
	var spent := float(Time.get_ticks_usec() - start) / 1000.0
	stats.steps = int(stats.steps) + 1
	stats.ms_avg = float(stats.ms_avg) + (spent - float(stats.ms_avg)) / float(stats.steps)
	stats.ms_max = maxf(float(stats.ms_max), spent)
