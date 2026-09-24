extends RefCounted
## 战区指挥层级：集团军→师→团逐级授权。玩家不在的战区由这里对敌作战。
## 与 tactical_formation / sector_economy / physical_cover 同构：battle 由宿主注入，
## 单独成文件才能独立压测，也不再往 regiment_battle 里堆两千行。
##
## 只下探到团（platoon）级：3 集团军 × 6 师 × 4 团 = 63 个命令主体（有的师不满编），
## 班与兵交给既有的 tactics.coordinate 和班长接替。每帧全量遍历 2532 个单位不可接受，
## 所以"什么时候想"由 next_plan/next_think 决定并错峰，"什么时候做"由 pending 队列
## 加微秒预算决定，战力统计则搭 _combat_step 那趟已经在跑的分帧车。

const Symmetric = preload("res://scripts/demo/symmetric_scenario.gd")

var battle: Node3D
## 本实例服务的阵营。true = 我军。
## 参数化之后，同一套代码既能指挥我军也能指挥敌军 —— 「敌方同级别 AI」不是另写一份
## 逻辑，而是同一份逻辑的另一个实例：双方对地形、对五阶段节奏、对过桥许可的偏好完全
## 同构，胜率差异只可能来自参数（ai_profile），不可能来自谁的代码多写了一行加成。
var side := true
## 参数档案：本文件中所有可调旋钮的运行时来源。默认值 = 改造前的硬编码常量，
## 所以不接训练时行为与旧版完全一致。
var profile: RefCounted=preload("res://scripts/demo/ai_profile.gd").new()
## 开局条令。空 = 按战况自动切换（我方默认）。
## 非空 = 三个集团军的条令都锁定在这一档（敌方用 "defend"）。
##
## 为什么敌方要锁成守方：三个军事据点（观察哨 x=530、南桥 x=330、司令部 x=6000）
## 全在河东 —— 那是敌方自己的一侧。敌方的正确角色是**守方**，而那一整套五阶段流水线
## （自己岸边集结 → 领许可过桥 → 装甲破障 → 步兵夺点）是给渡河进攻方写的。
## 让守方去跑进攻流水线，测出来的不是「哪一方的 AI 更强」，而是「AI 会不会用错姿势」——
## 胜率数字会好看，但那是假的。锁定守方条令，双方各打自己的本分行当，比较才有意义。
var doctrine_lock := ""


## 非间瞄支援（航空 / 工事）开关。
## 训练对局里双方都置 false：支援点池是玩家专属资源，而它的收入只由「我军占领据点」
## 产生（regiment_battle._update_objectives），保留它等于给我方一边倒的资源优势，
## 胜率就不可比了。炮兵的区域压制不花支援点，双方一直保留。
var ai_aviation := true


## 战力统计的去重字段名，按阵营分开。
## 两个实例都在扫同一批 squads，共用一个 u.ai_window 会互相把对方的统计判成
## 「本轮已处理」而直接漏算 —— 敌我战力比一歪，条令切换与目标打分全跟着歪。
func stat_key() -> String:
	return "ai_window" if side else "ai_window_enemy"


## 读取可调参数。原来直接引用常量的地方一律改走这里。
func p(key: String) -> float:
	return profile.get_value(key)


func p_int(key: String) -> int:
	return profile.get_int(key)


## 本实例的阵营在目标三态里的取值（1 = 我方控制，-1 = 敌方控制）。
func own_side_value() -> int:
	return 1 if side else -1


func is_mine(u: Dictionary) -> bool:
	return bool(u.allied) == side


## 从河道指向**本方后方**的 x 方向符号：我军 -1（向西），敌军 +1（向东）。
##
## 为什么必须参数化：这套战区计划是给我军写的，里面有三处「河西 = 自己一侧」的隐含假设 ——
## 集结区、集结方阵的纵深展开方向、以及「过河完成」的判据。敌方直接复用时会先过河到
## 我方一侧去「集结」，再打回自己的东岸目标。那不是 AI 弱，那是地址给错了；
## 带着这个 bug 去测「我方胜率 80%」毫无意义。三处统一走这一个符号。
func rear_sign() -> float:
	return -1.0 if side else 1.0


## 地形评分上下文。指挥 AI 的每一次地形评估都显式带上本档案的权重，
## 于是「地形偏好」也进了训练搜索空间，而不是写死在 terrain_tactics 里。
## with_lane=false 时不做射界检查：射界是 score 里最贵的一项（要沿连线逐点采地形），
## 而它只在「我要从这个位置打到那个目标」时才真正有意义（火炮阵位、进攻轴评估）。
## 阵位微调、集结区选择这类调用传 false，把成本降下来又不损失结论。
## [param weights] 可选的地形权重覆盖。默认走档案的 terrain_weights()；
## 防御支撑点要的是「掩体优先于高地」（反斜面比山顶更抗炮），与进攻时的
## 权重取向不同，所以允许调用方传一份局部权重，而不是为它单开一套评分函数。
func terrain_context(threat: Vector3, target: Vector3, role: String, with_lane := false,
		weights: Dictionary = {}) -> Dictionary:
	var ctx := {"threat": threat, "role": role,
		"weights": weights if not weights.is_empty() else profile.terrain_weights()}
	if with_lane: ctx["target"] = target
	return ctx
# AI 正在替玩家下令的窗口：这期间选择集是临时换出去的，HUD 刷新与征调必须让路。
var applying := false
# 关掉后一步都不做，用于对照压测；面板上的"全部由我指挥"走接管标记，不是这里。
var enabled := true
# 只关掉自主决策（统计与花名册照跑），用于"人工下同等命令"的对照压测。
var autonomy := true
var stats := {"budget_hits": 0, "orders": 0, "planned": 0, "backlog_yields": 0, "order_ms_max": 0.0, "plan_ms_max": 0.0, "think_ms_max": 0.0, "stat_ms_max": 0.0, "verbose": false, "sector_orders": {},
	"ms_avg": 0.0, "ms_max": 0.0, "steps": 0}

# ── 可调战术参数已经搬家 ──────────────────────────────────────────
# 军团/师/团的思考周期、侦察半径、集结与过桥节奏、后撤阈值、地形权重这一整类
# 「可调旋钮」全部搬进了 scripts/demo/ai_profile.gd：DEFAULTS 的值就是原先在这里的
# 硬编码常量，所以不接档案时行为与旧版完全一致；运行时一律用 p("名字") / p_int("名字")。
# 搬家的理由：它们正是自对弈训练的搜索空间。写死在这里就只能靠改代码"调参"，
# 那既不叫训练，也没法复现。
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
const OPS_PERIOD := 2.0

# ── 战区作战计划（v10）─────────────────────────────────────────────
# 旧版是"每个团各自按周期决定去冲"：三四个团同时往同一座桥挤，到桥头互相堵住，
# 后面的团一批批上去、一批批被打掉 —— 玩家看到的"堵在桥头 + 添油送死"就是这个。
# 现在把一次进攻拆成五个阶段，由战区统一编排：
#   侦察确认 → 集结待命 → 火力准备 → 装甲破障 → 步兵夺点
# 主力先在自己一侧的集结区等命令，过桥由战区发许可，火力与侦察也由战区统一调。
const PHASES := ["recon", "assemble", "shape", "breach", "seize"]
const PHASE_NAMES := {"recon": "侦察确认", "assemble": "集结待命", "shape": "火力准备",
	"breach": "装甲破障", "seize": "步兵夺点"}
# 侦察半径 scout_radius、情报保鲜基线与阶段超时 intel_patience、集结距离 assemble_radius、
# 集结到位比例 assemble_target、集结超时 assemble_patience、火力准备 shape_seconds、
# 破障 patience breach_patience、夺点超时 seize_patience、炮兵覆盖 fire_reach、
# 过桥席位 crossing_slots、侦察团数 scout_regiments、
# 横向错开 lane_offset、后撤阈值 hurt_limit —— 全部见 ai_profile.gd。
# 这里只保留与"战术偏好"无关的工程常量。
const INTEL_FRESH := 25.0
# 持证人原地不动超过这么久才收回席位，避免一个团把名额占死。
const CROSSING_STALL := 40.0
const CROSSING_DONE_X := 150.0
# 支援点是玩家共用的池子。AI 只花超出这条底线的部分，不会把玩家的按钮点空。
const AI_SUPPORT_RESERVE := 40.0
# ── 战术能力（v11）的工程常量 ─────────────────────────────────────
# 协同等待上限：等不到邻区一起施压也不能无限期囤在集结区，超过就自己上。
const SYNC_PATIENCE := 22.0
# 反冲击窗口：丢点超过这么久还没夺回来就放弃（战线已经推走，再去撞是送人头）。
const COUNTER_WINDOW := 150.0
# 佯动分队前推到距目标这么近的位置：够近才像真的，又不能真的过河。
const FEINT_STANDOFF := 620.0
# 迟滞后撤时，一次撤到距当前位置多远的位置重整。
const WITHDRAW_DISTANCE := 520.0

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
## 各战区可用桥梁的缓存（BRIDGES 是常量，算一次就够）。
var _bridge_cache: Dictionary = {}
var _ops_next := 0.0
## 战术能力的触发计数（诊断用）。训练报告必须能回答「这条能力到底有没有真的跑起来」，
## 而不是只看它的参数有没有被打开 —— 打开了但从不触发的旋钮，在搜索里只会贡献噪声，
## 却会让报告里的"能力已补齐"变成一句空话。
var counters: Dictionary = {}


func _bump(name: String) -> void:
	counters[name] = int(counters.get(name, 0)) + 1


func counter(name: String) -> int:
	return int(counters.get(name, 0))


func _army(sector: int) -> Dictionary:
	while armies.size() <= sector:
		var index: int = armies.size()
		var army: Dictionary = {"sector": index, "name": "%s集团军" % battle.SECTOR_NAMES[index], "doctrine": "alert",
			"doctrine_locked": false, "main_objective": -1, "secondary_objective": -1,
			"threat": 0.0, "strength": 0.0, "ratio": 1.0, "committed": 0.0, "center": Vector3.ZERO,
			"contested_since": {}, "reserve_divisions": [], "reserve_committed": false, "reserve_due": 0.0,
			"next_plan": 0.0, "jump": Vector3.ZERO, "posture": "警戒", "order": "", "contested_count": 0, "forward": 1100.0, "recon_regiment": -1,
			# 作战计划状态
			"phase": "recon", "phase_since": 0.0, "phase_objective": -2, "intel_until": 0.0,
			"bridge": 0.0, "staging": Vector3.ZERO, "recon_regiments": [],
			"crossing_keys": {}, "crossing_stall_at": 0.0,
			"fire_active_until": 0.0, "shape_task_at": 0.0, "air_stage": 0,
			# 反冲击的状态：held_flags 记上一轮"我是否持有"（用来检测刚丢的点），
			# lost_at 记丢失时刻，counter_target 是本轮要反冲击的目标。
			"held_flags": {}, "lost_at": {}, "counter_target": -1}
		if doctrine_lock != "":
			army.doctrine = doctrine_lock
			army.doctrine_locked = true
		armies.append(army)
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
	elif kind == "recon": role = "scout"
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
		if not u.alive or not is_mine(u) or u.kind == "attack_plane": continue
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


# 侦察分队名单：优先真正带侦察车的团（role=scout），不够再拿最靠近目标的线团顶上
# （"武力侦察"）。旧版只派一个团，所以情报永远薄，主力只能靠撞上去才知道对面有谁。
func _pick_recon_regiments(a: Dictionary) -> Array[int]:
	var out: Array[int] = []
	if str(a.doctrine) == "defend": return out
	var objective: Dictionary = _objective(int(a.main_objective))
	if objective.is_empty(): return out
	var candidates: Array = []
	for key in regiments:
		var r: Dictionary = regiments[key]
		if int(r.sector) != int(a.sector) or is_player_pinned(r): continue
		if _is_reserve_division(_division(int(r.sector), int(r.company))): continue
		if str(r.role) == "logistics" or str(r.role) == "fire": continue
		var priority: int = 0 if str(r.role) == "scout" else 1
		candidates.append([priority, battle._flat_distance(r.center, objective.pos), int(key)])
	candidates.sort_custom(func(x: Array, y: Array) -> bool:
		if int(x[0]) != int(y[0]): return int(x[0]) < int(y[0])
		return float(x[1]) < float(y[1]))
	# 侦察强度自适应：兵力占优（准备进攻）时多撒，被打到劣势时收回来守阵地。
	# intel_adapt = 0（默认）时 want 就等于档案里的 scout_regiments，
	# 取整与截断结果与旧版逐字一致 —— 这一条同样是"默认即旧行为"。
	var want: int = p_int("scout_regiments")
	if p("intel_adapt") > 0.0:
		var factor: float = lerpf(1.0, 0.45 + clampf(float(a.ratio), 0.6, 1.8) * 0.5, p("intel_adapt"))
		want = clampi(int(round(float(want) * factor)), 1, 4)
	for i in mini(want, candidates.size()):
		out.append(int(candidates[i][2]))
	return out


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
	# 去重字段按阵营分开（见 stat_key）：两个实例共用同一个字段会互相漏算战力。
	var stamp := stat_key()
	if int(u.get(stamp, -1)) == _window_id: return
	u[stamp] = _window_id
	var key: int = _regiment_key(u)
	if not regiments.has(key): return
	var r: Dictionary = regiments[key]
	if is_mine(u):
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


# 据点对集团军主指的权重。敌方后方司令部是唯一胜利条件，压过一切资源点。
const OBJECTIVE_VALUE := {"food": 2.0, "ammo": 2.5, "parts": 2.5, "fuel": 3.0, "base": 4.0}
# 军事目标的价值不再按索引查表 —— 原来的 HEADQUARTERS_OBJECTIVE=2 与
# STAGE_VALUE={0:3.2, 1:3.0} 是「索引即身份」的写法，训练用的对称场景会在目标表末尾
# 追加一组镜像目标（索引 12/13/14），索引一漂这两张表就全错。
# 现在改由 symmetric_scenario.gd 的 ROLE_VALUE 按角色（watch/bridge/hq）查，
# 与索引解耦；正式关卡三个目标的角色映射与旧表逐项等价。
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
		a.next_plan = now + p("army_period")
		_plan_army(a, now)


# 前三个军事据点只有 owner 布尔，资源据点才带 side 三态，这里统一成 -1/0/1。
func _objective_side(o: Dictionary) -> int:
	if o.has("side"): return int(o.side)
	return 1 if bool(o.get("owner", false)) else -1


## 「这个据点是否已经在我手上」。两侧各读自己那一份进度，判据完全同构：
##   · 资源据点：由 sector_economy 维护绝对三态 side，直接比；
##   · 军事据点：owner 是我方占满 30 秒，foe_owner 是敌方占满 30 秒
##     （见 regiment_battle._update_objectives，两份额度同门槛、同衰减）。
func _objective_held_by_me(o: Dictionary) -> bool:
	# 资源据点由 sector_economy 维护绝对三态 side，直接比。
	if o.has("resource"): return int(o.get("side", 0)) == own_side_value()
	# 军事据点（0/1/2）：owner 是我方进度满，foe_owner 是敌方进度满（同口径、同门槛）。
	# 两边各读自己那一份，于是「跳板」「已夺取」这些判据对双方都是真判据。
	return bool(o.get("foe_owner", false)) if not side else bool(o.get("owner", false))


func _objective(index: int) -> Dictionary:
	if index < 0 or index >= battle.objectives.size(): return {}
	return battle.objectives[index]


func _track_contest(a: Dictionary) -> void:
	var since: Dictionary = a.contested_since
	var pressed := 0
	for i in battle.objectives.size():
		var o: Dictionary = battle.objectives[i]
		if int(o.get("sector", -1)) != int(a.sector) or not _objective_held_by_me(o):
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
		if float(a.ratio) < p("doctrine_defend_ratio") or int(a.contested_count) >= 2: want = "defend"
		elif float(a.ratio) > p("doctrine_attack_ratio") and int(a.contested_count) <= 1: want = "attack"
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
		var score := _candidate_score(a, battle.objectives[i])
		if score > best_score:
			second_score = best_score
			second = best
			best_score = score
			best = i
		elif score > second_score:
			second_score = score
			second = i
	# 先跟踪"刚丢掉的据点"，再定主攻方向 —— 反冲击要能覆盖打分选出来的结果。
	_update_counter_target(a, now)
	if float(p("reserve_axis_weight")) > 0.0 and int(a.counter_target) >= 0 \
			and float(a.strength) > float(a.threat) * float(p("counter_attack_ratio")):
		# 反冲击：把主攻方向改到刚丢的据点上。
		# 这条刻意压过普通打分：打分只看距离、敌情与地形，读不出"这是我三分钟前
		# 还在手里的地方"；而跳板链上的据点一丢，后面整条进攻轴都要从头再来。
		# reserve_axis_weight = 0（默认）时整条逻辑不参与，旧行为不变。
		best = int(a.counter_target)
		_bump("counter_attack")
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
	# 先重算计划（可能重开一轮侦察），再写面板文案，否则显示的还是上一阶段的名称。
	_plan_plan(a, now, _objective(best))
	a.recon_regiments = _pick_recon_regiments(a)
	a.recon_regiment = int(a.recon_regiments[0]) if not (a.recon_regiments as Array).is_empty() else -1
	a.order = "主攻 %s · %s" % [_objective(best).get("name", "无"), PHASE_NAMES[str(a.phase)]]


## 跟踪"刚丢掉的据点"，产出本轮的反冲击候选。
##
## 为什么要单独记：`_candidate_score` 只看距离、敌情与地形，读不出「这是我三分钟前
## 还在手里的地方」。而跳板链上的据点一丢，后面整条进攻轴都要从头再来 ——
## 必须能识别出"刚丢的"并优先夺回。
## reserve_axis_weight = 0（默认）时 counter_target 恒为 −1，整条逻辑不参与。
##
## 开销：每次集团军规划（每 8 秒一次）遍历一遍 objectives（正式关卡 12 项），
## 不做任何距离采样 —— 这条不能进每帧路径。
func _update_counter_target(a: Dictionary, now: float) -> void:
	var held: Dictionary = a.held_flags
	var lost: Dictionary = a.lost_at
	a.counter_target = -1
	var best_age := INF
	for i in battle.objectives.size():
		var o: Dictionary = battle.objectives[i]
		if int(o.get("sector", -1)) != int(a.sector): continue
		if _objective_held_by_me(o):
			lost.erase(i)
			held[i] = true
			continue
		if bool(held.get(i, false)):
			# 上一轮还在手上、这一轮没了 = 刚被夺走，记下时刻。
			held[i] = false
			lost[i] = now
		if not lost.has(i): continue
		var age: float = now - float(lost[i])
		# 还没到等待时间（要留出集结与炮兵准备），或已经太久（战线推走，再去撞是送人头）。
		if age < float(p("counter_attack_delay")) or age > COUNTER_WINDOW: continue
		if age < best_age:
			best_age = age
			a.counter_target = i


# 跨战区直接 -INF：否则三个集团军会全往中央的指挥旗挤，北、南各自门口不打仗。
func _candidate_score(a: Dictionary, o: Dictionary) -> float:
	if int(o.get("sector", -1)) != int(a.sector): return -INF
	if _objective_held_by_me(o): return -INF
	# 观察哨/桥头堡/司令部都没有资源字段。旧版只放行司令部，
	# 于是中部战区手上唯一的候选是 4.3 公里外的东部弹药库 —— 只能一头撞进敌纵深。
	# 现在把两个桥头堡也算进候选：进攻顺序自然变成"先过河站稳、再往纵深推"。
	var role := str(o.get("role", ""))
	# 归属在自己一侧的军事目标是自家后方，不该去打。
	# 正式关卡三个目标全在敌方一侧（home_side=-1），所以这一条对旧行为是空操作；
	# 但对称训练场景双方各有一组同构目标 —— 少了这一条，全军会掉头去打自己的司令部。
	if bool(battle.training_symmetric_scenario) and role != "resource" and role != "" \
			and int(o.get("home_side", 0)) == own_side_value():
		return -INF
	var value: float = OBJECTIVE_VALUE.get(str(o.get("resource", "")), 2.0)
	if role != "" and role != "resource":
		value = Symmetric.objective_value(role, value)
	# 司令部是唯一胜利条件，但它远在敌方纵深（x=6000）。开局就把它当主攻目标，
	# 结果是整个战区徒步冲 6 公里敌区、在没有任何跳板的情况下被打光 ——
	# 这正是"没有站点思维"的根源。现在只有先在本带拿下离它 2200 米内的据点，
	# 它才进入候选，于是进攻自然变成"一站一站往前推"。
	if role == "hq":
		if not _foothold_near(a, o.pos, 2200.0): return -INF
	# 目标周围的敌军密度：enemy_near / allied_near 都是站在「我方 = allied」的角度命名的，
	# 敌方实例必须用另一半，否则会拿自己的兵力当作「敌情」来给自己加分。
	var foe_near: float = float(o.get("enemy_near", 0)) if side else float(o.get("allied_near", 0))
	var penalty: float = battle._flat_distance(a.center, o.pos) / 2000.0 + foe_near * 0.22
	if bool(o.contested): penalty -= 0.5
	# 进攻轴的地形成本：目标周围有没有可依托的高地与掩体。地形差的据点即便近、即便守军少，
	# 也不该被优先挑中 —— 那正是「一头撞进开阔地被火力覆盖」的来源。
	var axis_ctx := terrain_context(a.center, o.pos, "line", true)
	var stance: Vector3 = battle.terrain_tactics.best_stance_near(o.pos, 420.0, axis_ctx)
	var terrain: float = battle.terrain_tactics.score(stance, axis_ctx)
	if terrain >= 0.0: value += terrain * 1.2
	return value - penalty


# 这一带有没有已经站稳的据点。用来把"先拿下近的、再打远的"写进选目标规则里。
func _foothold_near(a: Dictionary, pos: Vector3, radius: float) -> bool:
	for i in battle.objectives.size():
		var o: Dictionary = battle.objectives[i]
		if int(o.get("sector", -1)) != int(a.sector): continue
		if not _objective_held_by_me(o): continue
		if battle._flat_distance(o.pos, pos) < radius: return true
	return false


# company 5 是既有的纵深支援群，固守时再把第 5 补充师当第二梯队。
func _is_reserve_division(d: Dictionary) -> bool:
	if int(d.company) == 5: return true
	var a: Dictionary = _army(int(d.sector))
	return str(a.doctrine) == "defend" and int(d.company) == 4


func plan_divisions(now: float) -> void:
	for key in divisions:
		var d: Dictionary = divisions[key]
		if now < float(d.next_plan): continue
		d.next_plan = now + p("division_period")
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
		r.next_think = now + p("regiment_period")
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
	# 但破障与夺点阶段阈值要放宽：全线一起"休整"等于把攻势自己解散 ——
	# 实测 6 分钟里有 40% 的团长期卡在休整状态，桥头永远凑不齐兵力。
	# 后撤阈值进了档案（hurt_limit）。破障与夺点阶段额外收紧到 0.30：
	# 全线一起"休整"等于把攻势自己解散，实测 6 分钟里有 40% 的团长期卡在休整。
	var hurt_limit: float = p("hurt_limit")
	if str(a.phase) == "breach" or str(a.phase) == "seize": hurt_limit = minf(hurt_limit, 0.30)
	if _delay_withdraw(a, r, objective, hurt_limit):
		_bump("delay_withdraw")
		# 迟滞有序放弃：打残的守备团退到**下一道**梯次线重整，而不是原地耗死、
		# 也不是一路跑回后方把整片阵地让出来。需要同时满足"在固守 + 有纵深 + 开启了
		# abandon_hold"，任一条不成立就落到下面的常规后撤 —— 默认全是关的，旧行为。
		decision = "rest"
		goal = _defense_goal(r, a, objective, 1)
	elif (float(r.loss_ratio) < hurt_limit or float(r.suppression) > 0.55) or (str(r.decision) == "rest" and now < float(r.refit_until)):
		decision = "rest"
		# 退却落点：retreat_terrain = 0（默认）时就是回后方集结区，旧行为。
		goal = _rest_goal(r, objective.pos if not objective.is_empty() else r.center)
	elif _defense_line(a, r, objective):
		# 纵深梯次布防：前沿 / 支撑点 / 预备队三线各自落在自己那份地形最优的支撑点上。
		# defense_echelon = 1（默认）时 _defense_line 恒为假，落到下面那条原地据守 —— 旧行为。
		decision = "hold"
		goal = _defense_goal(r, a, objective)
		_bump("echelon_hold")
	elif str(d.get("way", "")) == "预备" or (str(a.doctrine) == "defend" and str(r.role) == "line"
			and not objective.is_empty() and battle._flat_distance(r.center, objective.pos) < float(a.forward)):
		decision = "hold"
		goal = r.center if str(d.get("way", "")) != "预备" else r.rally
	elif str(r.role) == "logistics":
		decision = "support"
		goal = r.rally
	elif str(r.role) == "fire":
		# 战区火力任务进行中就不打扰它：那条任务已经在把它送进射程阵位并压制目标，
		# 这里再插一道机动命令只会把它的火力任务顶掉。
		if now < float(a.fire_active_until): return false
		# 侦察与集结阶段炮兵也待在集结区。否则它会按 _fire_position 朝目标挪到 900 米
		# 内，那等于让火炮单独冲在最前面。
		if str(a.phase) == "recon" or str(a.phase) == "assemble":
			var staged: Dictionary = _stage_step(r, a)
			decision = str(staged.decision)
			goal = staged.goal
		else:
			decision = "fire"
			goal = _fire_position(r, objective)
	else:
		# 先问战区作战计划：侦察 / 集结 / 破障 / 夺点都从这里出。
		var plan: Dictionary = _plan_step(r, d, objective, now)
		if not plan.is_empty():
			decision = str(plan.decision)
			goal = plan.goal
		elif int(a.recon_regiment) == int(r.key) or (a.recon_regiments as Array).has(int(r.key)):
			decision = "recon"
			goal = _recon_goal(r, objective)
		elif str(d.get("way", "")) == "主攻" or bool(objective.get("contested", false)):
			decision = "assault"
			goal = objective.pos if not objective.is_empty() else r.goal
		else:
			decision = "march"
			goal = _lane_goal(r, d, objective, a)
	# 地形兜底：所有机动落点都过一次地形评分。突击/推进抢高地与掩体、警戒与集结
	# 避开开阔地；休整与后勤不动（回家和保障位不该被挪走）。这是「地形纳入决策」的
	# 最后一道闸门 —— 不管上面哪条分支决定了 goal，都要经过它。
	var raw_goal: Vector3 = goal
	var threat: Vector3 = objective.pos if not objective.is_empty() else r.center
	var previous_raw: Vector3 = r.get("raw_goal", Vector3.INF)
	var previous_threat: Vector3 = r.get("raw_threat", Vector3.INF)
	if str(r.decision) == decision and previous_raw.distance_squared_to(raw_goal) < 1.0 and previous_threat.distance_squared_to(threat) < 1.0:
		# 决策、未经地形调整的原始落点、以及威胁方向三者都没变。地形评分是纯函数
		# （同样的输入必得同样的输出，地形没变时缓存也一致），所以上一次存下的 goal 依然有效，
		# 不必每 3.5 秒再把 9 个采样点重算一遍。这是把平均单步耗时压回预算内的关键一步。
		return false
	if decision in ["assault", "march", "hold", "recon", "stage"]:
		goal = battle.terrain_tactics.best_stance_near(goal, 240.0,
			terrain_context(threat, goal, str(r.role)))
	r.raw_goal = raw_goal
	r.raw_threat = threat
	if str(r.decision) == decision and r.goal.distance_squared_to(goal) < 150.0 * 150.0:
		return false
	if decision == "rest": r.refit_until = now + RESERVE_REFIT_SECONDS
	r.decision = decision
	r.goal = goal
	r.way = str(d.get("way", ""))
	r.objective = int(d.get("objective", -1))
	return true


## 是否走"纵深梯次布防"。三个条件：条令是固守、本团是线列、目标有效。
## 另外 defense_echelon <= 1 时一律返回假 —— 默认值必须与旧行为逐字一致，
## 否则「训练没跑过」也会把正式关卡的防守摆位改掉。
func _defense_line(a: Dictionary, r: Dictionary, objective: Dictionary) -> bool:
	if p("defense_echelon") <= 1.0: return false
	if str(a.doctrine) != "defend" or str(r.role) != "line": return false
	if objective.is_empty(): return false
	# 判定半径比旧版的 a.forward 放宽 60%：后排梯次本来就离目标更远，
	# 用同一个半径会让第二、三层永远"没到位"而不断重新下令。
	return battle._flat_distance(r.center, objective.pos) < float(a.forward) * 1.6


## 是否该"迟滞有序放弃"，也就是退到下一道梯次线。三条硬前置：
## 在固守、有纵深可退、开了 abandon_hold；再加上"这一团确实被打残了"。
## 阈值随 abandon_hold 放宽：这个值调大 = 更早脱离接触 = 用空间换时间。
func _delay_withdraw(a: Dictionary, r: Dictionary, objective: Dictionary, hurt_limit: float) -> bool:
	if p("abandon_hold") <= 0.0: return false
	if str(a.doctrine) != "defend" or str(r.role) != "line": return false
	if objective.is_empty() or p("defense_echelon") <= 1.0: return false
	return float(r.loss_ratio) < hurt_limit * (1.0 + p("abandon_hold") * 0.8)


## 梯次阵位：第 `company % echelon` 层，锚点在"目标沿威胁轴向后 depth × 层号"处，
## 再过地形评分挑支撑点。权重刻意让掩体压过高地（反斜面比山顶更抗炮），
## 由 strongpoint_cover 调。
func _defense_goal(r: Dictionary, a: Dictionary, objective: Dictionary, extra := 0) -> Vector3:
	if objective.is_empty(): return r.rally
	var echelons := maxi(1, p_int("defense_echelon"))
	var index := int(r.company) % echelons + extra
	var threat: Vector3 = objective.pos - a.center
	threat.y = 0.0
	if threat.length_squared() < 1.0: threat = Vector3(1, 0, 0)
	var anchor: Vector3 = objective.pos + threat.normalized() * (float(index) * p("defense_depth"))
	var cover: float = clampf(p("strongpoint_cover"), 0.0, 1.0)
	var weights := {"high": maxf(0.05, 0.55 - cover * 0.45), "cover": 0.20 + cover * 0.60,
		"conceal": 0.20, "slope": 0.08, "lane": 0.04}
	return battle.terrain_tactics.best_stance_near(anchor, 220.0,
		terrain_context(objective.pos, anchor, "line", true, weights))


## 休整/后撤的落点。默认回后方集结区（旧行为）。
##
## retreat_terrain > 0 时改成"先就地退到附近的地形优势位重整"：
## 被压制的团直线往回跑，整条退路都暴露在对面射界里，跑一路挨一路；
## 退进反斜面或树林里重整，才是战术退却而不是溃退。
## 已经靠近后方时仍然直接回去 —— 那里才有补给与卫生队。
func _rest_goal(r: Dictionary, threat: Vector3) -> Vector3:
	if p("retreat_terrain") <= 0.0: return r.rally
	if battle._flat_distance(r.center, r.rally) < WITHDRAW_DISTANCE: return r.rally
	var away: Vector3 = r.center - threat
	away.y = 0.0
	if away.length_squared() < 1.0: away = Vector3(1, 0, 0)
	var anchor: Vector3 = r.center + away.normalized() * WITHDRAW_DISTANCE
	var conceal: float = clampf(p("retreat_terrain"), 0.0, 1.0)
	var weights := {"high": 0.10, "cover": 0.30, "conceal": 0.15 + conceal * 0.45,
		"slope": 0.10, "lane": 0.05}
	return battle.terrain_tactics.best_stance_near(anchor, 280.0,
		terrain_context(threat, anchor, "line", true, weights))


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
	var base: Vector3 = objective.pos + back.normalized() * 900.0
	# 火炮阵位要的是「打得到目标、但敌人看不见我」——反斜面、洼地、树线，
	# 而不是居高临下。terrain_tactics 的 fire 角色权重正是这么配的（掩体 0.46 > 高地 0.10）。
	var ctx := terrain_context(objective.pos, objective.pos, "fire", true)
	return battle.terrain_tactics.best_stance_near(base, 300.0, ctx)


# 助攻团按排号横向错开，避免整条战线挤成一根面条。
func _lane_goal(r: Dictionary, d: Dictionary, objective: Dictionary, a: Dictionary) -> Vector3:
	if objective.is_empty(): return r.rally
	var axis: Vector3 = objective.pos - a.center
	axis.y = 0.0
	if axis.length_squared() < 1.0: return objective.pos
	axis = axis.normalized()
	var lane := float(int(r.platoon) - 1)
	# 局部量改名 lateral：成员 side 现在表示阵营，不能再被「横向单位向量」占用同一个名字。
	var lateral := Vector3(-axis.z, 0.0, axis.x)
	var depth := 0.0 if str(d.get("way", "")) == "主攻" else 320.0
	var intended: Vector3 = objective.pos + lateral * lane * p("lane_offset") - axis * depth
	# 横向错开是为了不挤成一根面条，但错开之后不该正好停在开阔地：
	# 在相邻的横向格位上挑地形评分最高的一个落点。
	return battle.terrain_tactics.best_on_lane(intended, lateral, maxf(40.0, p("lane_offset") * 0.5),
		terrain_context(a.center, objective.pos, str(r.role)))


# ══════════════════ 战区作战计划 ══════════════════
# 这一段是 v10 新增的"战役层"：把"哪个团去哪"交给下面的团级决策，
# 这里只管一件事 —— 整场进攻的节奏。玩家抱怨的"堵在桥头 + 一个团一个团送死"
# 全部来自"没有节奏"：每个团只看自己，不看别人在不在集结、火力准没准备好。


# 本战区的可用桥梁。三个战区各走自己的桥，中间战区有 4 座可以分流。
func _sector_bridges(sector: int) -> Array:
	if _bridge_cache.is_empty():
		_bridge_cache = {}
		for bz in battle.BRIDGES:
			var key: int = int(battle.sector_of_z(float(bz)))
			if not _bridge_cache.has(key): _bridge_cache[key] = []
			_bridge_cache[key].append(float(bz))
	if _bridge_cache.has(sector) and not (_bridge_cache[sector] as Array).is_empty():
		return _bridge_cache[sector]
	var all: Array = []
	for bz in battle.BRIDGES: all.append(float(bz))
	return all


# 选桥只按 z 取最贴近目标的那座：同一战区的主攻/助攻因此自然落在不同的桥上，
# 而不是全战区挤同一座。
func _pick_bridge(a: Dictionary, objective: Dictionary) -> float:
	var bridges: Array = _sector_bridges(int(a.sector))
	var best: float = float(bridges[0])
	var best_distance := INF
	for bz in bridges:
		var distance: float = absf(float(bz) - objective.pos.z)
		if distance < best_distance:
			best_distance = distance
			best = float(bz)
	return best


# 集结区：自己一侧、离桥头退 STAGING_FROM_BRIDGE 的地方。
# 这是治拥堵的核心 —— 主力停在桥头之外，桥面只留给拿到许可的那一个团。
# 「自己一侧」由 rear_sign() 决定：写死减号会让敌方跑到我方岸边集结。
func _staging_point(a: Dictionary, objective: Dictionary) -> Vector3:
	var bz: float = float(a.bridge)
	var x: float = battle._river_x(bz) + rear_sign() * p("staging_from_bridge")
	var anchor := Vector3(x, battle.surface_height(x, bz), bz)
	# 集结区的地形优化放在这里算一次（每个战区每次换目标才走到），而不是塞进
	# _stage_step 里逐团算：方阵铺开一公里多，逐团评分要 63×9 次采样，而收益只是把
	# 整片方阵挪几十米。实测逐团算那一处就把指挥 AI 的平均单步耗时顶高了 1ms 以上。
	var threat: Vector3 = objective.pos if not objective.is_empty() else anchor
	return battle.terrain_tactics.best_stance_near(anchor, 260.0, terrain_context(threat, anchor, "line"))


# 集结不是叠罗汉：每个团一个独立阵位，排沿河岸错开、连往纵深错开。
# 间距必须给到几百米：一个战区 500 余个单位，挤在几百米的方框里会触发局部避让互锁，
# 实测平均推进速度从标称 62 掉到 8（八分之一），比堵在桥头还糟。
func _staging_goal(r: Dictionary, a: Dictionary) -> Vector3:
	var base: Vector3 = a.staging
	var lane := float(int(r.platoon) - 1)
	var depth := float(int(r.company))
	# 纵深方向同样要按阵营取：我军向西铺开，敌军向东铺开。
	return base + Vector3(rear_sign() * depth * 380.0, 0.0, lane * 330.0)


# 集结阶段：已经站在自己阵位附近就原地待命，不要再往一个新点挤一次。
# 否则"集结"这个动作本身就会造出一场自己堵自己的交通堵塞。
func _stage_step(r: Dictionary, a: Dictionary) -> Dictionary:
	var cell := _staging_goal(r, a)
	if battle._flat_distance(r.center, cell) < p("assemble_radius"):
		return {"decision": "hold", "goal": r.center}
	return {"decision": "stage", "goal": cell}


func _any_regiment_near(a: Dictionary, pos: Vector3, radius: float) -> bool:
	for key in regiments:
		var r: Dictionary = regiments[key]
		if int(r.sector) != int(a.sector): continue
		if battle._flat_distance(r.center, pos) < radius: return true
	return false


# 主攻师的到位比例。没到线就不许进攻 —— 这条就是"不许添油"的硬约束。
func _assembled_ratio(a: Dictionary) -> float:
	var total := 0
	var ready := 0
	for key in regiments:
		var r: Dictionary = regiments[key]
		if int(r.sector) != int(a.sector): continue
		if str(_division(int(r.sector), int(r.company)).get("way", "")) != "主攻": continue
		total += 1
		# 拿每个团自己的阵位判到位，而不是拿集结区中心 —— 方阵铺开一公里多，
		# 用中心点判会让两翼的团永远"没到位"。
		if battle._flat_distance(r.center, _staging_goal(r, a)) < p("assemble_radius"): ready += 1
	return float(ready) / maxf(1.0, float(total))


func _is_scout(r: Dictionary) -> bool:
	if str(r.role) == "scout": return true
	var scouts: Array = _army(int(r.sector)).recon_regiments
	return scouts.has(int(r.key))


# 过桥许可。CROSSING_INTERVAL 是泄流阀的间隔，CROSSING_HOLD 是单个团的持证上限：
# 一个团卡在桥上不能把整座桥永久锁死，超时就收回许可给下一个。
func _grant_crossing(a: Dictionary, r: Dictionary, now: float, goal: Vector3) -> bool:
	# 团与目标在河的同一侧 = 根本不需要过桥，直接放行。
	#
	# 这一条是整套节流能不能给敌方复用的关键。过桥许可治的是桥面 390×66 的窄走廊，
	# 而敌方三个军事据点全在河东（观察哨 x=530、南桥 x=330、司令部 x=6000），
	# 它压根不需要过河。若把它也套进「同时只放 crossing_slots 个团」的节流，
	# 结果就是敌方永远只有 3 个团在动、其余全堵在集结区 —— 那不是 AI 弱，
	# 是把「治拥堵的闸门」装在了没有拥堵的方向上。
	if not _needs_crossing(r, goal): return true
	var rk := int(r.key)
	var active: Dictionary = a.crossing_keys
	# 已经抵达对岸：把席位还回去，后面的人立刻可以补上。
	# 我方是「到河东岸」（x 大于阈值），敌方反过来是「到河西岸」。
	if float(r.center.x) * -rear_sign() > CROSSING_DONE_X:
		active.erase(rk)
		return true
	if active.has(rk):
		# 席位黏在持证人身上，直到他过河或阵亡。按时间收回会让他走到桥头又折返，
		# 几个团轮流拿到许可、轮流折返 —— 实测谁也过不去。
		if battle._flat_distance(r.center, active[rk]) < 25.0:
			if now - float(a.crossing_stall_at) > CROSSING_STALL:
				active.erase(rk)
			return true
		active[rk] = r.center
		a.crossing_stall_at = now
		return true
	if active.size() >= p_int("crossing_slots"): return false
	active[rk] = r.center
	a.crossing_stall_at = now
	return true


## 佯动分队的抽法：按团键做确定性取模，不用随机 —— 同一局必须可复现。
func _is_feint(r: Dictionary) -> bool:
	var scale: float = p("feint_scale")
	if scale <= 0.0: return false
	var period := maxi(2, int(round(1.0 / clampf(scale, 0.05, 1.0))))
	return int(r.key) % period == 0


## 佯动阵位：目标外侧 FEINT_STANDOFF 米、仍在本方这一侧的位置。
## 太远不像威胁，太近就等于真的进攻了 —— 佯动的全部价值在于"像真的但不用真打"。
func _feint_goal(a: Dictionary, objective: Dictionary) -> Vector3:
	if objective.is_empty(): return a.staging
	var axis: Vector3 = objective.pos - a.center
	axis.y = 0.0
	if axis.length_squared() < 1.0: axis = Vector3(1, 0, 0)
	var anchor: Vector3 = objective.pos - axis.normalized() * FEINT_STANDOFF
	return battle.terrain_tactics.best_stance_near(anchor, 260.0,
		terrain_context(objective.pos, anchor, "line", true))


## 三战区时间协同。sector_sync = 0（默认）时恒为真 —— 各打各的，旧行为。
##
## 大于 0 时要求"另一个战区也在施压"才放行夺点：守方的预备队是有限的，
## 同时施压让它没法把一个战区刚打残的部队调去堵另一个 —— 这就是多轴协同的全部意义。
## 两条兜底：① 邻区已经在破障/夺点时立即放行；② 等超过 SYNC_PATIENCE 就自己上，
## 否则一个战区会被另一个永远拖住。轮转用 elapsed 分槽，确定性、可复现。
func _sync_ready(a: Dictionary, now: float) -> bool:
	var strength: float = p("sector_sync")
	if strength <= 0.0: return true
	for sector in 3:
		if sector == int(a.sector): continue
		var other: Dictionary = _army(sector)
		if str(other.phase) == "breach" or str(other.phase) == "seize": return true
	if now - float(a.phase_since) > SYNC_PATIENCE * (1.0 + strength): return true
	if int(a.sector) == floori(now / SYNC_PATIENCE) % 3: return true
	_bump("sync_hold")
	return false


## 这个团要抵达 goal，是否必须越过主河。
## 判据是「团与目标分别在河的哪一侧」—— 纯几何，与阵营无关，任何方向都成立。
func _needs_crossing(r: Dictionary, goal: Vector3) -> bool:
	var river: float = float(battle._river_x(goal.z))
	return (float(r.center.x) - river) * (float(goal.x) - river) < 0.0


# 团级任务由战区阶段决定：什么阶段派谁干什么，全在这里。
# 返回空字典表示"这一团不归计划管"（固守条令、预备队），交回原来的老逻辑。
func _plan_step(r: Dictionary, d: Dictionary, objective: Dictionary, now: float) -> Dictionary:
	var a: Dictionary = _army(int(r.sector))
	if objective.is_empty(): return {}
	if str(a.doctrine) == "defend": return {}
	if str(d.get("way", "")) == "预备": return {}
	var phase := str(a.phase)
	var main_attack: bool = str(d.get("way", "")) == "主攻"
	if phase == "recon":
		# 只看不打：侦察分队前出，主力在集结区等情报。
		if _is_scout(r):
			return {"decision": "recon", "goal": _recon_goal(r, objective)}
		return _stage_step(r, a)
	if phase == "assemble":
		# 集结期间谁都别上桥，炮兵由 _task_fire_support 统一调度。
		return _stage_step(r, a)
	if phase == "shape":
		# 火力准备。佯动分队在这里前出到"看起来就要过桥"的位置牵制守方预备队，
		# 只前推、不真的领许可过河 —— feint_scale = 0（默认）时整条逻辑不参与，旧行为。
		if not main_attack and _is_feint(r):
			_bump("feint")
			return {"decision": "march", "goal": _feint_goal(a, objective)}
		return _stage_step(r, a)
	if phase == "breach":
		# 破障：只放主攻师的装甲/机械化过桥，步兵继续在集结区等通路打开。
		if main_attack and str(r.role) == "armor" and _grant_crossing(a, r, now, objective.pos):
			return {"decision": "assault", "goal": objective.pos}
		return _stage_step(r, a)
	if phase == "seize":
		# 夺点：步兵按许可一个一个过桥，不再整师一起挤桥头。
		# 过桥许可之前先问一次战区协同：sector_sync = 0（默认）时恒为真，旧行为。
		if main_attack or bool(objective.get("contested", false)):
			if _sync_ready(a, now) and _grant_crossing(a, r, now, objective.pos):
				return {"decision": "assault", "goal": objective.pos}
		return _stage_step(r, a)
	return {}


func _set_phase(a: Dictionary, phase: String, now: float, why: String) -> void:
	a.phase = phase
	a.phase_since = now
	# 换阶段就重新发席位：上一轮的发令对象已经不成立了。
	(a.crossing_keys as Dictionary).clear()
	a.crossing_stall_at = now
	if why != "":
		battle.log_event("%s集团军：%s（%s）" % [a.name, PHASE_NAMES[phase], why])


# 计划初始化：目标一换就重开一轮，并把桥位、集结区重新算过。
func _plan_plan(a: Dictionary, now: float, objective: Dictionary) -> void:
	if objective.is_empty():
		a.phase = "recon"
		return
	if int(a.phase_objective) != int(a.main_objective):
		a.phase_objective = int(a.main_objective)
		a.bridge = _pick_bridge(a, objective)
		a.staging = _staging_point(a, objective)
		a.intel_until = 0.0
		(a.crossing_keys as Dictionary).clear()
		a.air_stage = 0
		_set_phase(a, "recon", now, "受命夺取%s" % str(objective.get("name", "目标")))


# 阶段推进。每一段都有"该干什么"和"最多等多久"，所以 AI 不会因为某个条件
# 永远不满足而整场僵住。
func _advance_phase(a: Dictionary, now: float, objective: Dictionary) -> void:
	if str(a.doctrine) == "defend":
		a.phase_since = now
		return
	var span := now - float(a.phase_since)
	match str(a.phase):
		"recon":
			if now < float(a.intel_until):
				_set_phase(a, "assemble", now, "侦察确认敌情，主力向集结区收拢")
			elif span >= p("intel_patience"):
				_set_phase(a, "assemble", now, "侦察超时，按现有情报行动")
		"assemble":
			var ratio := _assembled_ratio(a)
			if ratio >= p("assemble_target"):
				_set_phase(a, "shape", now, "集结到位 %.0f%%，转入火力准备" % (ratio * 100.0))
			elif span >= p("assemble_patience"):
				_set_phase(a, "shape", now, "集结超时，以现有兵力进攻")
		"shape":
			if span >= p("shape_seconds"):
				_set_phase(a, "breach", now, "火力延伸，装甲开辟通路")
		"breach":
			if span >= p("breach_patience") or bool(objective.get("contested", false)):
				_set_phase(a, "seize", now, "通路打开，步兵夺点")
		"seize":
			if _objective_held_by_me(objective):
				_set_phase(a, "recon", now, "目标已夺取，转入下一轮侦察")
			elif span >= p("seize_patience"):
				_set_phase(a, "shape", now, "夺点受阻，重新火力准备")


# 火力准备：战区级统一呼叫。炮兵用"区域压制"直接打目标任务区，
# 支援点够就再叠一架攻击机 / 轰炸机 —— 这就是玩家要的"先清点再上人"。
func _task_fire_support(a: Dictionary, objective: Dictionary, now: float) -> void:
	if str(a.phase) != "shape": return
	if now < float(a.shape_task_at): return
	var target: Vector3 = objective.pos
	# 1. 本方炮兵：把火力团整团交给区域压制，它会自己进射程阵位。
	#    但目标超出本战区炮兵射程时不做这一步 —— 区域压制会让炮团自己往目标挪到
	#    射程边缘，那等于把火炮推进敌人怀里（实测这是伤亡的主要来源之一）。
	var crew: Array = []
	if battle._flat_distance(a.staging, target) <= p("fire_reach"):
		for key in regiments:
			var r: Dictionary = regiments[key]
			if int(r.sector) != int(a.sector) or str(r.role) != "fire": continue
			if is_player_pinned(r): continue
			for id in r.members: crew.append(id)
	if not crew.is_empty():
		a.shape_task_at = now + 6.0
		a.fire_active_until = now + p("shape_seconds") + 8.0
		battle.execute_support(target, "bombard", crew, "司令部")
		return
	# 2. 没有可用炮兵就上航空。支援点是玩家共用的，AI 只花超出底线的那部分。
	#    ai_aviation=false（训练对局会置）时整段跳过：支援点的收入只由「我军占点」产生，
	#    让某一侧独享这一池子会直接污染胜率结论。炮兵的区域压制不花钱，双方一直保留。
	if not ai_aviation: return
	for kind in ["attack_plane", "bomber"]:
		var spec: Dictionary = battle.SUPPORT[kind]
		if float(spec.cost) + AI_SUPPORT_RESERVE > float(battle.support_points): continue
		if now < float(battle.support_cooldowns.get(kind, 0.0)): continue
		if battle.execute_support(target, kind, [], "司令部"):
			a.shape_task_at = now + 14.0
			battle.log_event("%s集团军：呼叫%s压制%s" % [a.name, str(spec.name), str(objective.get("name", "目标"))])
			return


# 战役层的心跳：2 秒一次，比 8 秒的集团军计划密、比 3.5 秒的团级决策稳。
func _run_ops(now: float) -> void:
	if not enabled or battle == null: return
	for sector in 3:
		var a: Dictionary = _army(sector)
		var objective: Dictionary = _objective(int(a.main_objective))
		if objective.is_empty(): continue
		# 情报有效期：本战区任一团的中心够靠近目标，就算"这一带已经看过了"。
		# 用几何而不是"发现敌人"当判据，是因为集结区必在 SCOUT_RADIUS 之外，
		# 所以只有真派出去的侦察才能把它刷新 —— 主力自己蹲着不算。
		if _any_regiment_near(a, objective.pos, p("scout_radius")):
			a.intel_until = now + INTEL_FRESH
		_advance_phase(a, now, objective)
		_task_fire_support(a, objective, now)


const DECISION_NAMES := {
	"": "待机", "march": "向目标推进", "assault": "突击夺点", "hold": "原地警戒",
	"rest": "后撤休整", "fire": "火力任务", "support": "保障位置", "recon": "前出侦察",
	"stage": "集结待命",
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
		"strength": float(a.strength), "threat": float(a.threat),
		"phase": str(PHASE_NAMES.get(str(a.phase), str(a.phase))),
		"intel": battle.elapsed < float(a.intel_until),
		"staging": a.staging, "assembled": _assembled_ratio(a)}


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
	# 战役层心跳：情报有效期、阶段推进、战区火力呼叫。
	if now >= _ops_next:
		_ops_next = now + OPS_PERIOD
		_run_ops(now)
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
# 注意：release / release_all / take_over_all / recon_forward 是**玩家控件**，
# 它们写的是 player_until —— 只有我军才有这个字段的语义。这里必须继续写死 allied，
# 绝不能换成 is_mine()：否则敌方实例一被调用就会去改我军的指挥权归属。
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
	var previous_mode: String = battle.order_mode
	battle.selected.assign(members)
	applying = true
	# 集结待命也是"移动"：按攻击模式推进的话，部队会一路打过去，又变回添油。
	battle.order_mode = "move" if str(r.decision) in ["march", "stage"] else "attack"
	match str(r.decision):
		"rest":
			battle.rest_selected(not repeat, "司令部")
		"hold":
			battle.stop_selected(not repeat, "司令部")
		_:
			battle.issue_order(r.goal, false, int(r.focus), -1, true, "司令部", repeat)
	applying = false
	battle.selected.assign(previous)
	# order_mode 也要还原：现在有两个 AI 实例（敌我各一）轮流借用这条管线，
	# 不还原就会把上一方的模式泄漏给下一方，以及泄漏给玩家之后的手动下令。
	battle.order_mode = previous_mode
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
