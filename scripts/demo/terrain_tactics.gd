extends RefCounted
## 地形战术评估服务。与 tactical_formation / physical_cover / sector_economy 同构：
## battle 由宿主注入，单独成文件才能独立压测。
##
## 职责：把「高地、掩体、树林隐蔽、坡度、射界」折算成一个 0~1 的分数，供**敌我双方**
## 的指挥 AI 共用。目标选择、集结区、炮兵阵位、突击轴线、班排站位都问它。
##
## 为什么必须做成共享服务：地形是双方共有的客观条件。只要两边的 AI 都走同一个评分
## 函数，「某一方偷偷被加强」在结构上就不可能发生 —— 训练出来的胜率差异只来自参数，
## 而不是来自谁的代码多写了一行加成。这也是训练报告能站得住脚的前提。
##
## 与既有系统的对应关系（评分项不是拍脑袋，各自都有已经在跑的数值出口）：
##   高地   → _sight_of() 里已有的「高差 ×2.5 视野」
##   掩体   → physical_cover.blocks() 与 hit_probability() 的 cover_at()
##   隐蔽   → _effective_sight() 里树林 ×0.35 的发现距离压缩
##   坡度   → navigation 的 BLOCK_SLOPE / BLOCK_WATER 原因码
##   射界   → _trace_sight() 的低成本地形遮挡预判
##
## 性能约定（实测调过一轮，第一版把指挥 AI 的平均单步耗时从 1.4ms 顶到 4.8ms，已修回）：
##   · 一次 score() 只做常数次采样，且 height_at 走 4 米格高度缓存；
##   · score() 本身按「8 米格 × 角色 × 8 个威胁方向桶」缓存（带射界检查的调用不缓存）；
##   · best_stance_near 只采 9 个点（中心 + 外圈 8 向）；
##   · 射界检查是最贵的一项，默认关，只有火炮阵位与进攻轴评估才开；
##   · 整表按 0.5 秒节拍整体失效（地形在两次建筑坍塌之间是不变的）。
## 调用点全部落在既有的 STEP_BUDGET_USEC / THINK_SLICE 预算内，不新增任何全量遍历。

## 缓存失效节拍（秒）。与 battle._cache_clock 的 0.5 秒保持同拍，避免两套节拍互相错位。
const CACHE_PERIOD := 0.5
## 取样半径。太小会被单格噪声主导，太大就把整座山当成一个点。
const PROBE_RADIUS := 90.0
## 坡度惩罚上限（占评分权重的比例）。
const SLOPE_MAX := 1.0
## 高差归一化尺度：±30 米即到顶/到底，避免一个山头把评分拉满。
const RELIEF_SCALE := 30.0
## 掩体探测半径（米）。10 米是「一个班能贴上去」的尺度。
const COVER_RADIUS := 10.0
## 评分缓存的位置量化（米）。8 米是「同一个班位」的尺度，再细就会因为浮点抖动而大量未命中。
const SCORE_CELL := 8.0
## 角色在缓存键里的序号。用固定顺序而不是字符串哈希，是为了让键可读、可复现。
const ROLE_ORDER := ["line", "armor", "fire", "scout", "logistics", "default"]

## 各角色的评分权重。差异化的意义在于：炮兵要的是反斜面（掩体权重高、高地权重低），
## 侦察兵要的是视野（高地权重最高），装甲要的是能跑（坡度权重最高）。
const WEIGHTS := {
	"line": {"high": 0.34, "cover": 0.34, "conceal": 0.18, "slope": 0.14, "lane": 0.10},
	"armor": {"high": 0.28, "cover": 0.20, "conceal": 0.06, "slope": 0.34, "lane": 0.22},
	"fire": {"high": 0.10, "cover": 0.46, "conceal": 0.14, "slope": 0.18, "lane": 0.30},
	"scout": {"high": 0.46, "cover": 0.20, "conceal": 0.24, "slope": 0.10, "lane": 0.16},
	"logistics": {"high": 0.14, "cover": 0.46, "conceal": 0.20, "slope": 0.20, "lane": 0.04},
	"default": {"high": 0.30, "cover": 0.34, "conceal": 0.16, "slope": 0.20, "lane": 0.10},
}

var battle: Node3D
var _bucket := -1
var _relief_cache: Dictionary = {}
var _slope_cache: Dictionary = {}
var _cover_cache: Dictionary = {}
var _conceal_cache: Dictionary = {}
var _passable_cache: Dictionary = {}
## 高度采样缓存：4 米格。评分一次要采十来个点，一个战区 60 多个团在同一秒内思考，
## 相邻团的候选点大量重合 —— 这一层把重复采样直接归零。
var _height_cache: Dictionary = {}
## 综合评分缓存：8 米格 × 角色 × 8 个威胁方向桶。
## 理由同上：同一片集结区、同一条突击轴线会被反复评分（63 个团 × 每 3.5 秒一轮），
## 而地形在两次建筑坍塌之间是不变的。带 target（射界检查）的调用不缓存，
## 因为射界随目标变化，缓存它会把「有没有射界」也一起冻住。
var _score_cache: Dictionary = {}


## 整表失效。挂在宿主的地形版本号上，而不是时间节拍上。
## 版本号的唯一来源是 regiment_battle._refresh_cell —— 所有掩体/可通行性变化
## （建筑坍塌、工事构筑与失效、自动掩体）都汇聚到那里。所以缓存可以一直活到下一次
## 地形真的改变，而不是每 0.5 秒被丢掉一次。
## 第一版用时间节拍，实测把指挥 AI 的平均单步耗时从 ~1.4ms 顶到 4.8ms；
## 改成按版本失效之后，绝大部分评分直接命中缓存。
func _tick() -> void:
	if battle == null:
		return
	var revision := int(battle.terrain_revision)
	if revision == _bucket:
		return
	_bucket = revision
	_relief_cache.clear()
	_slope_cache.clear()
	_cover_cache.clear()
	_conceal_cache.clear()
	_passable_cache.clear()
	_height_cache.clear()
	_score_cache.clear()


func height_at(p: Vector3) -> float:
	var key := Vector2i(roundi(p.x * 0.25), roundi(p.z * 0.25))
	if _height_cache.has(key):
		return float(_height_cache[key])
	var value: float = battle.surface_height(p.x, p.z)
	_height_cache[key] = value
	return value


## 水平方向单位向量：从 from 指向 to。退化时给一个固定方向，避免 NaN 扩散到评分里。
func flat_dir(from: Vector3, to: Vector3) -> Vector3:
	var d := Vector3(to.x - from.x, 0.0, to.z - from.z)
	if d.length_squared() < 1.0:
		return Vector3(0.0, 0.0, 1.0)
	return d.normalized()


## 相对朝向的高差优势：正数表示「我比我要面对的方向更高」，也就是站得更高、看得更远。
## 归一化到 0~1，负数（在洼地里）压到 0 —— 低处不该因为「更差」而被扣分到负值区间，
## 否则一个谷地会把整条战线的分数拉到互相不可比。
func elevation_advantage(p: Vector3, facing: Vector3) -> float:
	_tick()
	var key := _key(p, facing)
	if _relief_cache.has(key):
		return _relief_cache[key]
	var front := p + facing * PROBE_RADIUS * 2.0
	var relief := height_at(p) - height_at(front)
	var value := clampf(relief / RELIEF_SCALE, 0.0, 1.0)
	_relief_cache[key] = value
	return value


## 坡度：用中心差分算归一化梯度。1.0 = 陡到走不上去。
func slope_penalty(p: Vector3) -> float:
	_tick()
	var key := Vector2i(roundi(p.x), roundi(p.z))
	if _slope_cache.has(key):
		return _slope_cache[key]
	var dx := (height_at(p + Vector3(PROBE_RADIUS, 0, 0)) - height_at(p - Vector3(PROBE_RADIUS, 0, 0))) / (PROBE_RADIUS * 2.0)
	var dz := (height_at(p + Vector3(0, 0, PROBE_RADIUS)) - height_at(p - Vector3(0, 0, PROBE_RADIUS))) / (PROBE_RADIUS * 2.0)
	var value := clampf(sqrt(dx * dx + dz * dz) / 0.55, 0.0, 1.0)
	_slope_cache[key] = value
	return value


## 掩体质量：实体掩体（工事/建筑/残墙）算满分；没有任何实体时，退一步看「反斜面」
## —— 正前方地形比我高，敌人的直射视线就被土坡挡住。
func cover_quality(p: Vector3, facing: Vector3) -> float:
	# 每个对外入口都要先 _tick()：缓存按地形版本失效，而「谁先被调用」是不确定的。
	# 只在 score() 里失效的话，直接调 cover_quality 会读到上一版地形的旧值 ——
	# 这个坑在验收里被当场抓到（加了掩体之后分数不变）。
	_tick()
	var key := _key(p, facing)
	if _cover_cache.has(key):
		return _cover_cache[key]
	var value := 0.0
	if battle.physical_cover != null and battle.physical_cover.blocks(p, COVER_RADIUS):
		value = 1.0
	else:
		var front := p + facing * PROBE_RADIUS
		var rise := height_at(front) - height_at(p)
		value = clampf(rise / (PROBE_RADIUS * 0.35), 0.0, 1.0) * 0.55
	_cover_cache[key] = value
	return value


## 树林隐蔽：与 _effective_sight() 的树林 ×0.35 同源。
func concealment(p: Vector3) -> float:
	_tick()
	# battle 是 Node3D 类型（宿主注入），它上面的方法返回 Variant，
	# 所以这里的局部变量必须显式标注类型，不能用 := 让编译器去推断。
	var cell: Vector2i = battle.cell_at(p)
	if _conceal_cache.has(cell):
		return float(_conceal_cache[cell])
	var value: float = 1.0 if bool(battle.woods.has(cell)) else 0.0
	_conceal_cache[cell] = value
	return value


## 射界：到目标的直线有没有被地形挡。走 _natural_surface 的低成本采样，
## 不打物理射线 —— 评分会被高频调用，物理射线留给真正的开火判定。
func fire_lane(p: Vector3, target: Vector3) -> float:
	_tick()
	var span := Vector2(target.x - p.x, target.z - p.z).length()
	if span < 1.0:
		return 1.0
	# 超过 1.4 公里还去逐点采样射界，代价高而结论无意义（这个距离上谁都打不准）。
	# 上限 6 次采样：射界是二值判断，多采几次不会改变"通/不通"。
	if span > 1400.0:
		return 1.0
	var steps := clampi(int(span / 120.0), 2, 6)
	var eye := p.y + 16.0
	var target_eye := target.y + 16.0
	for i in range(1, steps):
		var t := float(i) / float(steps)
		var x := lerpf(p.x, target.x, t)
		var z := lerpf(p.z, target.z, t)
		var line_y := lerpf(eye, target_eye, t)
		if battle._natural_surface(x, z) > line_y + 3.0:
			return 0.0
	return 1.0


## 可通行：与寻路用同一套判据（A* 网格 + 陡坡原因码），避免 AI 把部队指向走不到的点。
func is_passable(p: Vector3) -> bool:
	_tick()
	var cell: Vector2i = battle.cell_at(p)
	if _passable_cache.has(cell):
		return bool(_passable_cache[cell])
	var value: bool = bool(battle.navigation.is_in_boundsv(cell)) and not bool(battle.navigation.is_point_solid(cell))
	_passable_cache[cell] = value
	return value


func weights_for(role: String) -> Dictionary:
	return WEIGHTS.get(role, WEIGHTS["default"])


## 综合评分。ctx 约定：
##   {"threat": Vector3, "target": Vector3, "role": String, "weights": Dictionary}
## threat 是「要防的方向」，target 是「要打的目标」，两者都可以缺省。
## 返回 -1.0 表示这个点根本不能用（不可通行），调用方必须当作硬否决而不是低分。
func score(p: Vector3, ctx: Dictionary) -> float:
	_tick()
	var cache_key := Vector4i.ZERO
	var cachable: bool = not ctx.has("target")
	if cachable:
		# 只在「没有射界检查」时才缓存：射界是随目标变化的，冻住它会让 AI 看不见新出现的射界。
		var toward: Vector3 = ctx.get("threat", p + Vector3(0.0, 0.0, 800.0))
		var heading := flat_dir(p, toward)
		cache_key = Vector4i(roundi(p.x / SCORE_CELL), roundi(p.z / SCORE_CELL),
			ROLE_ORDER.find(str(ctx.get("role", "line"))),
			posmod(roundi(atan2(heading.z, heading.x) / (TAU / 8.0)), 8))
		if _score_cache.has(cache_key):
			return float(_score_cache[cache_key])
	if not is_passable(p):
		return -1.0
	var threat: Vector3 = ctx.get("threat", p + Vector3(0.0, 0.0, 800.0))
	var facing := flat_dir(p, threat)
	var w: Dictionary = ctx.get("weights", weights_for(str(ctx.get("role", "line"))))
	var total := 0.0
	var norm := 0.0
	total += float(w.get("high", 0.0)) * elevation_advantage(p, facing)
	total += float(w.get("cover", 0.0)) * cover_quality(p, facing)
	total += float(w.get("conceal", 0.0)) * concealment(p)
	norm += float(w.get("high", 0.0)) + float(w.get("cover", 0.0)) + float(w.get("conceal", 0.0))
	total -= float(w.get("slope", 0.0)) * slope_penalty(p) * SLOPE_MAX
	norm += float(w.get("slope", 0.0))
	var target: Variant = ctx.get("target", null)
	var lane_weight := float(w.get("lane", 0.0))
	if lane_weight > 0.0 and target is Vector3:
		total += lane_weight * fire_lane(p, Vector3(target))
		norm += lane_weight
	if norm <= 0.0:
		return 0.0
	var result := clampf(total / norm, -1.0, 1.0)
	if cachable:
		_score_cache[cache_key] = result
	return result


## 在 center 周围找最优点位的阵位。取样是「中心 + 内圈 8 + 外圈 8」，
## 17 个点足够覆盖一个排的展开面，又不会把评分成本推到毫秒级。
## 全部候选都不可通行时原样返回 center —— 宁可站在原地，也不要把部队指到墙里。
func best_stance_near(center: Vector3, radius: float, ctx: Dictionary) -> Vector3:
	_tick()
	var best := center
	var best_score := -INF
	# 中心 + 外圈 8 个方向 = 9 个采样点。加一圈内环收益很低（战场地形是百来米尺度的），
	# 却要多付一倍的评分成本 —— 这个函数每个团每 3.5 秒要跑一次。
	var rings: Array = [0.0, radius]
	for ring in rings:
		var count := 1 if ring <= 0.0 else 8
		for i in count:
			var angle := TAU * float(i) / float(count)
			var candidate := center + Vector3(cos(angle) * ring, 0.0, sin(angle) * ring)
			if not is_passable(candidate):
				continue
			candidate.y = height_at(candidate)
			var value := score(candidate, ctx)
			if value > best_score:
				best_score = value
				best = candidate
	if best_score == -INF:
		return center
	return best


## 沿一条轴线挑选地形更好的落点：在 intended 两侧各试若干偏移，取评分最高的一个。
## 用于「助攻团按排号横向错开」——错开是防挤成一根面条，但错开之后不该正好停在开阔地。
func best_on_lane(intended: Vector3, axis: Vector3, spread: float, ctx: Dictionary) -> Vector3:
	_tick()
	var best := intended
	var best_score := -INF
	# 5 个采样点收缩到 3 个：横向偏移本来就是 110 米级的粗调，中间那三个位置
	# 已经能区分「开阔地」与「贴掩体」，多采两点只是多付两次评分。
	for step in [-1, 0, 1]:
		var candidate := intended + axis * float(step) * spread
		if not is_passable(candidate):
			continue
		candidate.y = height_at(candidate)
		var value := score(candidate, ctx)
		if value > best_score:
			best_score = value
			best = candidate
	return best


func _key(p: Vector3, facing: Vector3) -> Vector4i:
	return Vector4i(roundi(p.x), roundi(p.z), roundi(facing.x * 10.0), roundi(facing.z * 10.0))
