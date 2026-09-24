extends Node
## 自对弈训练器：**一局 = 一次训练**。全程 headless，手动步进，不依赖渲染帧率。
##
## 它做三件事：
##   1. run_match()   —— 跑完一局 AI vs AI，返回胜负与过程指标；
##   2. 参数搜索      —— 以「出厂默认档案」为起点做坐标上升：每个参数各试 ±1 步，
##                       保留真正提高胜率的改动，逐轮逼近（`--mode=probe`）；
##   3. 胜率验证      —— 用固定种子族对**原版参数档案**与**原版脚本化波次**各打一批，
##                       另加角色互换的对称性校验（`--mode=verify`）。
##
## 胜负判定完全在训练器侧统计，一行游戏逻辑都不改：凭什么算赢必须能被审阅，
## 而把它塞进 _update_objectives 里，玩家对局也会跟着变。
##
## 用法（必须用 _console.exe，GUI 版不写 stdout）：
##   Godot_v4.7.2-stable_win64_console.exe --headless --path <项目> \
##     res://tests/ai_training.tscn -- --mode=smoke
##   ... --mode=probe --shard=0/8 --round=1 --history=build/train_history.json
##   ... --mode=verify --matches=20

const Battle = preload("res://scripts/demo/regiment_battle.gd")
const Profile = preload("res://scripts/demo/ai_profile.gd")

## 一局的模拟时长上限（秒）。到时按「旗圈时间 + 剩余战力」判分。
## 360 秒 = 1440 个 0.25 秒 tick：战区 AI 的五阶段流水线一轮约 50 秒，
## 360 秒足够推进 5~6 轮，不会出现「仗还没打完就判平」。
const MATCH_SECONDS := 300.0
const TICK := 0.25
## 每个 tick 补跑多少次异步队列。真机 60fps 下每个 tick 有 15 轮；
## 训练里降到 6 —— 配合 visibility_budget_usec=1000，把单局耗时压进可搜索的范围。
const DRAINS_PER_TICK := 6
## 每多少个 tick 让出一帧给引擎（避免长时间不让帧导致计时/信号异常）。
const YIELD_EVERY := 25
## 夺旗判定：任一方步兵独占指挥旗 165 米圈累计满 30 秒即胜。与游戏内规则同构，
## 但**对双方对称** —— 游戏内的 objectives[2].progress 只记我方推进。
## 现在这两个值改由游戏侧维护（capture_seconds / foe_capture_seconds 各一份），
## 这里保留常量只为在 test_symmetric_scenario 里断言两侧阈值一致。
const FLAG_RADIUS := 165.0
const FLAG_SECONDS := 30.0

## 训练场景。official = 正式关卡（三个军事目标全在敌方一侧，攻方座位占优）；
## symmetric = 中心对称的双向目标布局（双方各自都有进攻目标），用于让指标对参数敏感。
const SCENARIO_OFFICIAL := "official"
const SCENARIO_SYMMETRIC := "symmetric"
## 训练的**主角**是哪一侧。这一轮的目标是「让玩家觉得 AI 强」，而玩家的对手是敌方，
## 所以主角是 enemy：候选档案注入 command_ai_enemy，我方冻结在 config/ai_profile.json。
## 判据随之取反（见 _side_margin）—— 敌方视角下「我方战力差为正」代表敌方吃亏。
const SIDE_ALLY := "ally"
const SIDE_ENEMY := "enemy"
const Symmetric = preload("res://scripts/demo/symmetric_scenario.gd")

## 训练用的种子族。换种子只换单位抖动，地形种子是常量（训练比的是 AI，不是地图）。
##
## 12 个而不是 3 个：实测配对差值的标准差 σ_d ≈ 0.037（build/train_noise.json），
## 要在 2σ 水平上分辨 2% 的改进需要 n ≥ (2·0.037/0.02)² ≈ 14 个种子。
## 12 个种子对应可分辨 ~2.2%，是把「一轮 OAT 能在半小时内跑完」与「结论还是结论」
## 折中之后的取值；用 `--seeds=` 可以临时收紧（快但只能看见大效应）。
const TRAIN_SEEDS := [101, 202, 303, 404, 505, 606, 707, 808, 909, 1010, 1111, 1212]
## 验证用的种子族。数量 = 一局的样本数，越多结论越稳。
const VERIFY_SEEDS := [11, 22, 33, 44, 55, 66, 77, 88, 99, 110,
	121, 132, 143, 154, 165, 176, 187, 198, 209, 220]

## 坐标上升时每个参数的步长（占其合法区间宽度的比例）。
const STEP_RATIO := 0.15
## 参与搜索的参数顺序。刻意只放**战术含义明确**的那些：
## 调不动、说不清为什么的参数不进搜索空间，免得训练出一个解释不了的最优解。
##
## 顺序是优先级：坐标上升里排在前的先被评估，而 10 小时的算力只够评估其中一部分
## （单候选要 12 个种子才能分辨 2% 的改进，见 build/train_noise.json）。
## v11 新增的战术能力旋钮排在最前 —— 它们是这次新加的行为、是否有用完全未知，
## 而既有旋钮上一轮已经搜过一遍（结论是出厂参数已在噪声带内，无可提升空间）。
const PARAM_ORDER := [
	"defense_echelon", "reserve_axis_weight", "retreat_terrain", "sector_sync",
	"strongpoint_cover", "counter_attack_delay", "intel_adapt", "abandon_hold",
	"feint_scale", "counter_attack_ratio", "defense_depth",
	"hurt_limit", "seize_patience", "fire_reach", "assemble_target",
	"crossing_slots", "lane_offset", "scout_radius", "intel_patience",
	"scout_regiments", "staging_from_bridge", "army_period", "doctrine_attack_ratio",
]

const BEST_PATH := "res://config/ai_profile.json"

var _mode := "smoke"
var _shard_index := 0
var _shard_count := 1
var _round := 1
var _matches := 20
var _history_path := "build/train_history.json"
var _match_seconds := MATCH_SECONDS
var _scenario := SCENARIO_OFFICIAL
var _side := SIDE_ALLY
var _param_limit := 0
var _seeds_limit := 0
## 只探测这些参数（逗号分隔）。用于定向复测：链式依赖的参数（如 strongpoint_cover
## 需要 defense_echelon>1）在依赖没打开之前是空操作，混在一轮里只会稀释算力。
var _only_params: Array = []
var _report: Array[String] = []


## 当前是不是对称场景。所有「口径」都从这一个函数读，避免某个批次忘了带上场景参数，
## 把正式关卡的座位优势混进训练信号里。
func _symmetric() -> bool:
	return _scenario == SCENARIO_SYMMETRIC


## 候选档案的读写落点：训谁就写谁的文件。两侧分开是「专门训练对抗模型」的前提 ——
## 玩家感受到的对手强度要整体上移，而不是被自己这边的自动指挥分掉一半。
func _base_path() -> String:
	return Profile.ENEMY_PATH if _side == SIDE_ENEMY else BEST_PATH


## 一局对局的 bind 方式。候选在哪一侧决定参数顺序：
##   训我方 → run_match(候选, 固定对手)
##   训敌方 → run_match(固定我方, 候选)
## 「固定」的那一侧是刻意的：训敌方时我方冻结在当前档案上，
## 否则「敌方变强了」与「我方变弱了」在指标上分不开。
func _match_for_side(fixed: RefCounted, candidate: RefCounted, seed_value: int) -> Dictionary:
	if _side == SIDE_ENEMY:
		return await run_match(fixed, candidate, seed_value)
	return await run_match(candidate, fixed, seed_value)


## 本侧视角的归一化战力差。`_margin` 量的是**我方**优势，敌方视角取反。
func _side_margin(outcome: Dictionary) -> float:
	return -_margin(outcome) if _side == SIDE_ENEMY else _margin(outcome)


## 分片结果文件名带训练侧后缀：两边各训各的候选，落在同一批文件名上会互相覆盖，
## 审计时就看不出某个数字属于哪一侧。
func _shard_path(shard: int) -> String:
	return "build/train_shard_%s_%d.json" % [_side, shard]


func _ready() -> void:
	_parse_args()
	await _dispatch()
	_write_report()
	get_tree().quit(0)


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="): _mode = arg.substr(7)
		elif arg.begins_with("--shards="):
			# 合并模式只关心分片总数。必须放在 --shard= 之前判断：
			# "--shards=8" 并不以 "--shard=" 开头（第 8 个字符是 s 不是 =），
			# 顺序放错就会静默只汇总 1 个分片 —— 那会让胜率表看起来「只有 2 局」。
			_shard_count = maxi(1, int(arg.substr(9)))
		elif arg.begins_with("--shard="):
			var parts := arg.substr(8).split("/")
			if parts.size() == 2:
				_shard_index = int(parts[0])
				_shard_count = maxi(1, int(parts[1]))
		elif arg.begins_with("--round="): _round = int(arg.substr(8))
		elif arg.begins_with("--matches="): _matches = int(arg.substr(10))
		elif arg.begins_with("--history="): _history_path = arg.substr(10)
		elif arg.begins_with("--seconds="): _match_seconds = float(arg.substr(10))
		elif arg.begins_with("--side="):
			_side = arg.substr(7)
			if _side != SIDE_ALLY and _side != SIDE_ENEMY:
				_say("未知训练侧：%s（回退 ally）" % _side)
				_side = SIDE_ALLY
		elif arg.begins_with("--only="):
			_only_params.assign(arg.substr(7).split(","))
		elif arg.begins_with("--seeds="):
			# 只取 TRAIN_SEEDS 的前 N 个。收紧种子数 = 更快但只能看见大效应，
			# 用于算力不够时的粗筛；判定阈值会随 n 自动变宽（t 检验口径）。
			_seeds_limit = maxi(0, int(arg.substr(8)))
		elif arg.begins_with("--params="):
			# 只评估 PARAM_ORDER 的前 N 个参数。算力不够覆盖全部时用它分批做 OAT，
			# 不必为了换一批参数去改常量（改常量会让历史轮次不可比）。
			_param_limit = maxi(0, int(arg.substr(9)))
		elif arg.begins_with("--scenario="):
			_scenario = arg.substr(11)
			if _scenario != SCENARIO_OFFICIAL and _scenario != SCENARIO_SYMMETRIC:
				_say("未知场景：%s（回退 official）" % _scenario)
				_scenario = SCENARIO_OFFICIAL


func _dispatch() -> void:
	match _mode:
		"smoke": await _smoke()
		"probe": await _probe()
		"verify": await _verify()
		"merge": _merge()
		"verify-merge": _verify_merge()
		"seat": await _seat()
		"seat-merge": _seat_merge()
		"noise": await _noise()
		"noise-merge": _noise_merge()
		"enemy-verify": await _enemy_verify()
		"enemy-verify-merge": _enemy_verify_merge()
		_: _say("未知模式：%s" % _mode)


func _say(line: String) -> void:
	_report.append(line)
	print(line)


# ══════════════════════════════════════════════════════════════════
# 一局
# ══════════════════════════════════════════════════════════════════

## 跑完一局。allied / enemy 是两份 ai_profile 实例；enemy_scripted=true 时
## 敌方退回改造前的脚本化波次（原版基线对照）。
##
## 返回：{winner: 1=我方 / -1=敌方 / 0=平, reason, elapsed, losses, kills,
##        enemy_losses, allied_flag, enemy_flag, seconds}
## [param role_swap] 角色对调实验：我方打守方条令、敌方打攻方条令，两边档案不变。
## 用来把「胜率由座位（谁是攻方）决定」与「胜率由 AI 强度决定」分开。
## 若对调后我方（守）依然大胜 → 优势来自阵营座位，不能记在 AI 头上；
## 若对调后我方大败 → 优势来自攻方角色，同样不能记在 AI 头上。
func run_match(allied: RefCounted, enemy: RefCounted, seed_value: int, enemy_scripted := false, role_swap := false) -> Dictionary:
	var b: Node3D = Battle.new()
	# 这些开关必须在 add_child 之前设好：_prepare_build 会读它们。
	b.match_seed = seed_value
	b.skip_visual_build = true
	b.visibility_budget_usec = 1000
	# 训练里双方都关掉非间瞄支援：支援点池是玩家专属资源，且收入只由我军占点产生，
	# 让一侧独享它会把胜率结论直接污染掉。炮兵的区域压制不花钱，双方一直保留。
	b.ai_aviation = false
	b.enemy_baseline_ai = enemy_scripted
	b.headless_simulation = true
	# 对称场景：目标表两侧各一套，双方都是进攻方。判定随之变成对称的
	# 「谁先夺下对方后方司令部」。正式关卡下这个开关恒为 false。
	b.training_symmetric_scenario = _symmetric()
	# 敌方条令。正式关卡里敌方是守方（三个军事目标全在它自己一侧），锁守方条令；
	# 但对称场景**双方都是进攻方**，必须让它跑同一套五阶段渡河流水线 ——
	# 否则"对称"只是地图对称、行为不对称：实测锁守方条令时敌方只有我方 51% 的行动量
	# （下令 357 vs 394 → 实为 207 vs 415 那一档），放开后是 91%（357 vs 394）。
	b.enemy_defensive_doctrine = not _symmetric() and not role_swap
	if role_swap:
		b.command_ai.doctrine_lock = "defend"
	# 两侧都显式注入候选档案：不依赖 config/*.json 的当前内容，
	# 训练结果才能复现（_prepare_build 里的档案接线被这里覆盖）。
	b.use_trained_profiles = false
	b.command_ai.profile = allied
	b.command_ai_enemy.profile = enemy
	add_child(b)
	b.set_process(false)
	await get_tree().process_frame

	var allied_flag := 0.0
	var enemy_flag := 0.0
	var winner := 0
	var reason := "timeout"
	var ratio := 1.0
	var ticks := int(_match_seconds / TICK)
	for tick in ticks:
		b._process(TICK)
		for i in DRAINS_PER_TICK:
			b._drain_visibility()
			b._drain_routes()
		# 圈时间直接读游戏侧维护的两个标量，训练器不再自己数一遍。
		#
		# 为什么改：训练器原先只统计「谁站在 objectives[2] 的圈里」，而 objectives[2]
		# 是**敌方**后方司令部 —— 敌方警卫排开局就压在里面，于是必须发明一条
		# 「开局持有者不能靠旗圈取胜」的特例来堵住它。那条特例是座位不对称的补丁。
		# 现在游戏侧对每一个军事目标都同时维护我方 progress 与敌方 foe_progress，
		# 两边各读自己那一份，特例自然消失，判定也就成了真正对称的
		# 「谁先独占对方后方司令部 30 秒」。
		allied_flag = float(b.capture_seconds)
		enemy_flag = float(b.foe_capture_seconds)
		var verdict := Symmetric.verdict({
			"ally_hq": allied_flag, "enemy_hq": enemy_flag,
			"ally_lost": int(b.losses), "enemy_lost": int(b.kills),
			"ally_initial": int(b.allied_initial), "enemy_initial": int(b.enemy_initial),
			"timeout": tick + 1 >= ticks,
		})
		# 每 tick 都要把 reason/ratio 写下来，而不是只在分出胜负时写：
		# 末帧的判定若是平局（draw_strength），原来会因为 winner==0 而整个被丢掉，
		# 结果 48 局里 15 局的原因被记成初始值 "timeout" —— 一个并不存在的原因。
		winner = int(verdict.winner)
		reason = str(verdict.reason)
		ratio = float(verdict.ratio)
		if winner != 0: break
		if tick % YIELD_EVERY == 0: await get_tree().process_frame

	var result := {
		"winner": winner, "reason": reason, "seed": seed_value,
		"elapsed": float(b.elapsed), "losses": int(b.losses), "kills": int(b.kills),
		"allied_initial": int(b.allied_initial), "enemy_initial": int(b.enemy_initial),
		"allied_flag": allied_flag, "enemy_flag": enemy_flag, "ratio": ratio,
		"orders_allied": int(b.command_ai.stats.orders),
		"orders_enemy": int(b.command_ai_enemy.stats.orders),
		# 各环节的单帧峰值耗时（b.frame_costs）。训练前必须知道钱花在哪，
		# 否则「把训练跑快一点」只能靠猜。
		"costs": (b.frame_costs as Dictionary).duplicate(),
	}
	b.queue_free()
	await get_tree().process_frame
	return result


# ══════════════════════════════════════════════════════════════════
# 模式
# ══════════════════════════════════════════════════════════════════

## 单局计时。用来在定搜索预算之前先量出「一局到底要多久」。
func _smoke() -> void:
	var best := Profile.load_or_default(BEST_PATH)
	var default := Profile.new()
	var started := Time.get_ticks_msec()
	var outcome: Dictionary = await run_match(best, default, TRAIN_SEEDS[0], false)
	var spent := (Time.get_ticks_msec() - started) / 1000.0
	_say("SMOKE 用时 %.1f 秒 结果=%s 原因=%s 我方损失=%d 敌方损失=%d 旗圈(我/敌)=%.1f/%.1f" % [
		spent, ["敌方胜", "平", "我方胜"][outcome.winner + 1], outcome.reason,
		outcome.losses, outcome.kills, outcome.allied_flag, outcome.enemy_flag])
	_say("SMOKE 单局 %.1f 秒 → 20 局约 %.1f 分钟（单进程串行）" % [spent, spent * 20.0 / 60.0])
	_say("SMOKE tick=%d 我方下令=%d 敌方下令=%d" % [
		int(_match_seconds / TICK), outcome.orders_allied, outcome.orders_enemy])
	_say("SMOKE 各环节单帧峰值(ms)：%s" % str(outcome.costs))


## 坐标上升的一轮探测：以当前最优档案为起点，逐个参数各试 ±1 步，评估后写分片结果。
## 分片方式：候选列表是确定性的，按 index % shard_count 分给各进程，互不重叠。
func _probe() -> void:
	var best: RefCounted = Profile.load_or_default(_base_path())
	# 固定的一侧：训我方时对手就是「起点档案」本身（同档案镜像，双方对等）；
	# 训敌方时我方冻结在 config/ai_profile.json —— 玩家面对的那一侧必须不变。
	var fixed: RefCounted = Profile.load_or_default(BEST_PATH) if _side == SIDE_ENEMY else best
	var candidates := _candidate_list(best)
	# 分片维度是**种子**，不是候选：每个分片把手上的种子跑一遍、覆盖全部候选，
	# 汇总时再把同一候选在 6 个分片上的 deltas 拼成 n=12 算 t。
	#
	# 反过来（按候选分片、每片跑全部种子）看着更省，实际是错的：那样每个候选只有
	# 本片那 2 个种子，n=2 的 t 检验会满地假阳性（实测 t 能冲到 ±6.4，纯粹因为 n 太小）。
	# 代价是每片都要跑一遍全部候选，所以候选数必须靠 --params / --only 控制。
	var selected: Array = []
	for index in candidates.size():
		selected.append(index)
	var all_seeds := TRAIN_SEEDS if _seeds_limit <= 0 else TRAIN_SEEDS.slice(0, mini(_seeds_limit, TRAIN_SEEDS.size()))
	var seeds: Array = []
	for index in all_seeds.size():
		if index % _shard_count == _shard_index: seeds.append(all_seeds[index])
	_say("PROBE round=%d shard=%d/%d 侧=%s 场景=%s 候选 %d 个，每候选 %d 局（种子 %s）" % [
		_round, _shard_index, _shard_count, _side, _scenario, selected.size(), seeds.size(), str(seeds)])
	# 先跑一遍基准（起始档案 vs 自己）—— 所有候选都与它**成对**比较。
	# 这一步只做一次，被本片全部候选摊薄；而配对差值的意义在于：
	# 地图本身带来的常量偏移（镜像局实测偏我方 +0.05）会在相减时抵消掉。
	var base_margins: Array = []
	var base_lines: Array[String] = []
	for seed_value in seeds:
		var outcome: Dictionary = await _match_for_side(fixed, best, int(seed_value))
		var m := _side_margin(outcome)
		base_margins.append(m)
		base_lines.append("%d%+.3f" % [int(seed_value), m])
	_say("PROBE 基准 %d 局：%s" % [base_margins.size(), " ".join(base_lines)])
	var results: Array = []
	var champion := {"index": -1, "name": "baseline", "delta": -9.0, "t": 0.0}
	for index in selected:
		var entry: Dictionary = candidates[index]
		var deltas: Array = []
		var wins := 0
		var draws := 0
		var lines: Array[String] = []
		for k in seeds.size():
			var seed_value: int = int(seeds[k])
			var outcome: Dictionary = await _match_for_side(fixed, entry.profile, seed_value)
			if int(outcome.winner) * (1 if _side == SIDE_ALLY else -1) == 1: wins += 1
			elif outcome.winner == 0: draws += 1
			var d: float = _side_margin(outcome) - float(base_margins[k])
			deltas.append(d)
			# 逐局标记按本侧视角写：训敌方时「我负」指的是敌方负。
			var tag: String = ["负", "平", "胜"][int(outcome.winner) + 1] if _side == SIDE_ALLY \
				else ["胜", "平", "负"][int(outcome.winner) + 1]
			lines.append("%s%+.3f" % [tag, d])
		# 判据是**配对差值的均值 + 显著性**，不是单局适应度。
		# 实测噪声地板 σ_d ≈ 0.037（见 build/train_noise.json），n=12 时只有
		# |Δ| > 0.021 才谈得上"真的更好"；t = Δ/(σ/√n) 就是这个门槛的可执行形式。
		var mean_delta := _mean(deltas)
		var sd := _stddev(deltas)
		var se := sd / sqrt(maxf(1.0, float(deltas.size())))
		var t := mean_delta / maxf(1e-6, se)
		var rate := float(wins) / maxf(1.0, float(seeds.size()))
		results.append({"index": index, "name": entry.name, "param": entry.param, "value": entry.value,
			"wins": wins, "draws": draws, "matches": seeds.size(), "win_rate": rate,
			"mean_delta": mean_delta, "sd_delta": sd, "se": se, "t": t, "deltas": deltas, "lines": lines})
		_say("  %-28s Δ%+.4f σ%.4f t%+.2f 胜率 %.2f  %s" % [
			entry.name, mean_delta, sd, t, rate, " ".join(lines)])
		if mean_delta > float(champion.get("delta", -9.0)):
			champion = {"index": index, "name": entry.name, "param": entry.param,
				"value": entry.value, "delta": mean_delta, "sd_delta": sd, "t": t, "win_rate": rate}
	_write_json(_shard_path(_shard_index), {
		"round": _round, "side": _side, "scenario": _scenario,
		"shard": _shard_index, "shards": _shard_count,
		"seeds": seeds, "base_margins": base_margins,
		"champion": champion, "results": results,
	})
	_say("PROBE 分片完成：本片最优 %s（Δ %+.4f，t %+.2f）" % [
		str(champion.get("name")), float(champion.get("delta", -9.0)), float(champion.get("t", 0.0))])


## 胜率验证。三种口径都要报，避免「挑一个好看的数」：
##   A. 优化档案 vs **出厂默认档案**（双方都跑同一套指挥 AI，只比参数）—— 主口径；
##   B. 优化档案 vs **原版脚本化波次**（改造前的敌方 AI）；
##   C. 角色互换：A↔B 两批对局的胜率之和应当 ≈ 1 —— 证明实现没有偏袒某一侧。
func _verify() -> void:
	var best := Profile.load_or_default(BEST_PATH)
	var default := Profile.new()
	var all_seeds := VERIFY_SEEDS.slice(0, mini(_matches, VERIFY_SEEDS.size()))
	# 按种子分片：一局约 110 秒，48 局串行要一个半小时，必须并行。
	# 每个分片跑全部口径，但只跑自己那一份种子，最后由 --mode=verify-merge 汇总。
	var seeds: Array = []
	for index in all_seeds.size():
		if index % _shard_count == _shard_index: seeds.append(all_seeds[index])
	_say("VERIFY shard=%d/%d 本片 %d 局（种子 %s）" % [_shard_index, _shard_count, seeds.size(), str(seeds)])
	var a: Dictionary = await _batch(best, default, seeds, false, "A 对出厂默认档案")
	var b_line: Dictionary = await _batch(best, default, seeds, true, "B 对原版脚本化波次")
	var c: Dictionary = await _batch(default, best, seeds, false, "C 角色互换（默认打优化）")
	var mirrored: Dictionary = await _batch(best, best, seeds, false, "D 同档案镜像（信息口径）")
	_write_json("build/verify_shard_%d.json" % _shard_index, {
		"shard": _shard_index, "seeds": seeds,
		"vs_default": a, "vs_scripted": b_line, "swapped": c, "mirror": mirrored,
	})


## 汇总验证分片并按三种口径给结论。缺分片要显式警告 —— 半数分片没跑完就宣布达标
## 是最不该出现的事。
func _verify_merge() -> void:
	var totals := {
		"vs_default": {"wins": 0, "draws": 0, "matches": 0},
		"vs_scripted": {"wins": 0, "draws": 0, "matches": 0},
		"swapped": {"wins": 0, "draws": 0, "matches": 0},
		"mirror": {"wins": 0, "draws": 0, "matches": 0},
	}
	var reasons := {}
	var missing := 0
	var seeds_all: Array = []
	for shard in _shard_count:
		var data := _read_json("build/verify_shard_%d.json" % shard)
		if data.is_empty():
			missing += 1
			continue
		seeds_all.append_array(data.get("seeds", []))
		for key in totals:
			var record: Dictionary = data.get(key, {})
			totals[key].wins = int(totals[key].wins) + int(record.get("wins", 0))
			totals[key].draws = int(totals[key].draws) + int(record.get("draws", 0))
			totals[key].matches = int(totals[key].matches) + int(record.get("matches", 0))
			var rs: Dictionary = record.get("reasons", {})
			for reason in rs: reasons[reason] = int(reasons.get(reason, 0)) + int(rs[reason])
	if missing > 0: _say("VERIFY 警告：%d/%d 个分片缺失" % [missing, _shard_count])
	for key in totals:
		var t: Dictionary = totals[key]
		t["win_rate"] = float(t.wins) / maxf(1.0, float(t.matches))
		_say("VERIFY %-14s %d/%d 胜（%.3f）平 %d" % [key, t.wins, t.matches, t.win_rate, t.draws])
	var symmetry: float = float(totals.vs_default.win_rate) + float(totals.swapped.win_rate)
	_say("VERIFY 对称性：A(%.3f) + C(%.3f) = %.3f（期望 ≈ 1.00，容差 0.20）" % [
		totals.vs_default.win_rate, totals.swapped.win_rate, symmetry])
	_say("VERIFY 镜像同档案胜率 %.3f（地图本身西攻东守，偏离 0.50 属预期，仅作参考）" % totals.mirror.win_rate)
	_say("VERIFY 胜负原因分布：%s" % str(reasons))
	var pass_default: bool = float(totals.vs_default.win_rate) >= 0.80
	var pass_symmetry: bool = absf(symmetry - 1.0) <= 0.20
	_say("VERIFY 结论：对阵出厂默认档案胜率 %.3f → %s；对称性 → %s" % [
		totals.vs_default.win_rate, "达标(≥0.80)" if pass_default else "未达标",
		"通过" if pass_symmetry else "未通过"])
	_write_json("build/train_verify.json", {
		"seeds": seeds_all, "shards": _shard_count, "missing_shards": missing,
		"totals": totals, "reasons": reasons, "symmetry_sum": symmetry,
		"pass_80_vs_default": pass_default, "pass_symmetry": pass_symmetry,
	})


func _batch(allied: RefCounted, enemy: RefCounted, seeds: Array, scripted: bool, label: String) -> Dictionary:
	var wins := 0
	var draws := 0
	var loss_total := 0.0
	var kill_total := 0.0
	var reasons := {}
	var lines: Array[String] = []
	for seed_value in seeds:
		var outcome: Dictionary = await run_match(allied, enemy, int(seed_value), scripted)
		if outcome.winner == 1: wins += 1
		elif outcome.winner == 0: draws += 1
		loss_total += float(outcome.losses)
		kill_total += float(outcome.kills)
		reasons[outcome.reason] = int(reasons.get(outcome.reason, 0)) + 1
		lines.append("%s%d%s" % [["负", "平", "胜"][outcome.winner + 1], outcome.losses, "·" + str(outcome.reason).substr(0, 4)])
	var total := maxf(1.0, float(seeds.size()))
	# 顺带记录我方损失：训练对抗模型时，玩家最直接的体感就是"我这局掉了多少人"。
	var record := {"label": label, "matches": seeds.size(), "wins": wins, "draws": draws,
		"win_rate": float(wins) / total, "draw_rate": float(draws) / total,
		"avg_losses": loss_total / total, "avg_kills": kill_total / total, "reasons": reasons}
	_say("%s：%d/%d 胜（%.2f），平 %d，原因分布 %s" % [label, wins, seeds.size(), record.win_rate, draws, str(reasons)])
	_say("   逐局（胜负+我方损失+原因前四字）：%s" % " ".join(lines))
	return record


## 候选列表：当前最优档案 + 逐个参数 ±1 步。顺序确定，因此分片结果可复现。
func _candidate_list(best: RefCounted) -> Array:
	var out: Array = []
	var order: Array = PARAM_ORDER if _param_limit <= 0 else PARAM_ORDER.slice(0, mini(_param_limit, PARAM_ORDER.size()))
	if not _only_params.is_empty():
		var filtered: Array = []
		for key in order:
			if _only_params.has(str(key)): filtered.append(key)
		order = filtered
	for key in order:
		var span: Vector2 = Profile.LIMITS[key]
		var step := (span.y - span.x) * STEP_RATIO
		for sign in [1.0, -1.0]:
			var profile: RefCounted = best.duplicate_profile()
			profile.set_value(key, best.get_value(key) + sign * step)
			var shown: float = profile.get_value(key)
			# 越界被 clamp 回原值时跳过：那个候选与当前档案完全等价，评估它是浪费一局。
			if is_equal_approx(shown, best.get_value(key)): continue
			out.append({"name": "%s%+.3f" % [key, sign * step], "param": key, "value": shown, "profile": profile})
	return out


## 连续适应度：正 = 我方占优。用「我方歼敌 − 我方损失」除以初始兵力归一化。
## 同一局里免费得到，不额外跑模拟。
func _margin(outcome: Dictionary) -> float:
	var denom := maxf(1.0, float(outcome.allied_initial))
	return clampf((float(outcome.kills) - float(outcome.losses)) / denom, -1.0, 1.0)


## 汇总各分片结果：取适应度最高的候选应用回 config/ai_profile.json，并追加一代历史。
## 放在 Godot 里而不是 PowerShell 里做，是为了让「怎么合并」和「怎么评估」用同一份
## 参数区间与 clamp 规则 —— 合并逻辑与搜索逻辑读的是同一个 ai_profile.gd。
func _merge() -> void:
	var base: RefCounted = Profile.load_or_default(_base_path())
	var results: Array = []
	var missing := 0
	for shard in _shard_count:
		var data := _read_json(_shard_path(shard))
		if data.is_empty():
			missing += 1
			continue
		results.append_array(data.get("results", []))
	if missing > 0:
		_say("MERGE 警告：%d/%d 个分片结果缺失，本轮结论不完整" % [missing, _shard_count])
	# 分片结果必须按参数**合并**再判：同一个候选在 6 个分片上各跑 2 个种子，
	# 要把 deltas 拼成 n=12 才能算 t。直接拿分片的 t（n=2）判定满屏假阳性 ——
	# 实测有个候选只在 2 个种子上取到 σ=0.0056，t 冲到 −6.4，纯粹是 n 太小。
	var pooled: Dictionary = {}
	var order: Array = []
	for entry in results:
		var key := str(entry.get("name", ""))
		if not pooled.has(key):
			pooled[key] = {"name": key, "param": str(entry.get("param", "")),
				"value": float(entry.get("value", 0.0)), "deltas": [], "wins": 0, "matches": 0}
			order.append(key)
		var group: Dictionary = pooled[key]
		(group.deltas as Array).append_array(entry.get("deltas", []))
		group.wins = int(group.wins) + int(entry.get("wins", 0))
		group.matches = int(group.matches) + int(entry.get("matches", 0))
	var merged: Array = []
	for key in order:
		var g: Dictionary = pooled[key]
		var n := (g.deltas as Array).size()
		g.mean_delta = _mean(g.deltas)
		g.sd_delta = _stddev(g.deltas)
		g.n = n
		g.se = float(g.sd_delta) / sqrt(maxf(1.0, float(n)))
		g.t = float(g.mean_delta) / maxf(1e-6, float(g.se))
		g.win_rate = float(g.wins) / maxf(1.0, float(g.matches))
		merged.append(g)
	merged.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.mean_delta) > float(b.mean_delta))
	_say("MERGE 合并后的候选（Δ / σ / t / n）：")
	for g in merged:
		_say("  MERGE %-28s Δ%+.4f σ%.4f t%+.2f n=%d 胜率%.2f" % [
			str(g.name), float(g.mean_delta), float(g.sd_delta), float(g.t), int(g.n), float(g.win_rate)])
	# 冠军判据：配对差值的均值 > 0 **且** 通过显著性检验（t > 2）。
	# 只看均值不看显著性，在 σ_d≈0.037 的噪声里等于随机挑一个"看起来更好"的候选 ——
	# 上一轮 24 个候选的适应度全落在 ±0.03 带宽内，就是这么发生的。
	var significant: Array = []
	for g in merged:
		if float(g.t) > 2.0 and float(g.mean_delta) > 0.0:
			significant.append(g)
	var applied := "无候选通过显著性检验（t>2 且 Δ>0），档案保持不变"
	var champion := {}
	if not significant.is_empty():
		champion = significant[0]
		base.set_value(str(champion.param), float(champion.value))
		applied = "%s → %.4f（Δ %+.4f，t %+.2f）" % [champion.param, float(champion.value),
			float(champion.mean_delta), float(champion.t)]
	# 存档结果必须上报。`save()` 失败时是静默返回 false 的，而日志照样会打印
	# 「已写入 ...」—— 实测就这么丢过一次敌方档案：合并说写了，文件却不存在，
	# 之后所有轮次都在错误的起点上跑。档案是训练的唯一产物，丢了必须立刻可见。
	if not base.save(_base_path()):
		_say("MERGE 存档失败：%s（后续轮次会从出厂默认起跑，本轮结果不能当作起点）" % _base_path())
	_say("MERGE round=%d 侧=%s 场景=%s 汇总候选 %d 个（合并后 %d 个），通过显著性检验 %d 个" % [
		_round, _side, _scenario, results.size(), merged.size(), significant.size()])
	_say("MERGE 已写入 %s：%s" % [_base_path(), applied])
	if not significant.is_empty():
		for entry in significant.slice(0, mini(5, significant.size())):
			_say("  MERGE 显著候选 %-28s Δ%+.4f t%+.2f" % [
				str(entry.name), float(entry.mean_delta), float(entry.t)])
	var history := _read_json(_history_path)
	if not history.has("rounds"): history["rounds"] = []
	history.rounds.append({"round": _round, "scenario": _scenario, "candidates": results.size(),
		"significant": significant.size(), "champion": champion, "applied": applied})
	_write_json(_history_path, history)


## 座位 / 角色分离实验。同一份档案、同等兵力，只换「谁打攻方条令」。
## 这是回答「80% 胜率到底证明了什么」的关键对照 —— 没有它，攻方座位的天然优势
## 会被误读成「我方 AI 比敌方 AI 强」。
func _seat() -> void:
	var best := Profile.load_or_default(BEST_PATH)
	var default := Profile.new()
	var all_seeds := VERIFY_SEEDS.slice(0, mini(_matches, VERIFY_SEEDS.size()))
	var seeds: Array = []
	for index in all_seeds.size():
		if index % _shard_count == _shard_index: seeds.append(all_seeds[index])
	_say("SEAT shard=%d/%d 本片 %d 局（种子 %s）" % [_shard_index, _shard_count, seeds.size(), str(seeds)])
	var ally_attacks: Dictionary = await _batch(best, default, seeds, false, "E 我方攻 / 敌方守")
	var ally_defends: Dictionary = await _batch_swap(best, default, seeds, "F 我方守 / 敌方攻")
	_write_json("build/seat_shard_%d.json" % _shard_index, {
		"shard": _shard_index, "seeds": seeds,
		"ally_attacks": ally_attacks, "ally_defends": ally_defends})


func _batch_swap(allied: RefCounted, enemy: RefCounted, seeds: Array, label: String) -> Dictionary:
	var wins := 0
	var draws := 0
	var reasons := {}
	var lines: Array[String] = []
	for seed_value in seeds:
		var outcome: Dictionary = await run_match(allied, enemy, int(seed_value), false, true)
		if outcome.winner == 1: wins += 1
		elif outcome.winner == 0: draws += 1
		reasons[outcome.reason] = int(reasons.get(outcome.reason, 0)) + 1
		lines.append("%s%d%s" % [["负", "平", "胜"][outcome.winner + 1], outcome.losses, "·" + str(outcome.reason).substr(0, 4)])
	var record := {"label": label, "matches": seeds.size(), "wins": wins, "draws": draws,
		"win_rate": float(wins) / maxf(1.0, float(seeds.size())), "reasons": reasons}
	_say("%s：%d/%d 胜（%.2f）平 %d，原因 %s" % [label, wins, seeds.size(), record.win_rate, draws, str(reasons)])
	_say("   逐局：%s" % " ".join(lines))
	return record


func _seat_merge() -> void:
	var totals := {"ally_attacks": {"wins": 0, "draws": 0, "matches": 0},
		"ally_defends": {"wins": 0, "draws": 0, "matches": 0}}
	var missing := 0
	for shard in _shard_count:
		var data := _read_json("build/seat_shard_%d.json" % shard)
		if data.is_empty():
			missing += 1
			continue
		for key in totals:
			var r: Dictionary = data.get(key, {})
			totals[key].wins = int(totals[key].wins) + int(r.get("wins", 0))
			totals[key].draws = int(totals[key].draws) + int(r.get("draws", 0))
			totals[key].matches = int(totals[key].matches) + int(r.get("matches", 0))
	if missing > 0: _say("SEAT 警告：%d/%d 个分片缺失" % [missing, _shard_count])
	for key in totals:
		var t: Dictionary = totals[key]
		t["win_rate"] = float(t.wins) / maxf(1.0, float(t.matches))
		_say("SEAT %-14s %d/%d 胜（%.3f）" % [key, t.wins, t.matches, t.win_rate])
	_say("SEAT 结论：我方当攻方 %.3f，我方当守方 %.3f" % [
		totals.ally_attacks.win_rate, totals.ally_defends.win_rate])
	_say("SEAT 判读：两者都接近 1.0 → 胜率由**阵营座位**决定，与 AI 参数无关；")
	_say("SEAT 判读：攻方高、守方低 → 胜率由**角色**决定，同样与 AI 参数无关；")
	_say("SEAT 判读：只有两档档案互换时结果随之翻转，才是「参数真的更强」的证据。")
	_write_json("build/train_seat.json", {"shards": _shard_count, "missing_shards": missing, "totals": totals})


# ══════════════════════════════════════════════════════════════════
# 对抗模型验收（玩家视角）
# ══════════════════════════════════════════════════════════════════

## 回答一个具体问题：**玩家这一侧的体验变了多少**。
##
## 口径：玩家侧固定为**出厂默认**档案，只换对手 ——
##   E1 对手 = 训练后的敌方档案（config/ai_profile_enemy.json）
##   E2 对手 = 出厂默认（基线）
## 三个可观测量：玩家胜率（越低 = 对手越强）、玩家平均损失（越高 = 对手越能打）、平局率。
##
## 为什么玩家侧要固定成出厂默认：它是「什么都没训过」的参照物。
## 如果玩家侧也换成我们训练过的档案，测出来的就是「两边都变强了多少」，
## 而玩家体感只取决于**对手**那一边。
func _enemy_verify() -> void:
	var ally: RefCounted = Profile.new()
	var trained: RefCounted = Profile.load_or_default(Profile.ENEMY_PATH)
	var baseline: RefCounted = Profile.new()
	var all_seeds := VERIFY_SEEDS.slice(0, mini(_matches, VERIFY_SEEDS.size()))
	var seeds: Array = []
	for index in all_seeds.size():
		if index % _shard_count == _shard_index: seeds.append(all_seeds[index])
	_say("ENEMYVERIFY shard=%d/%d 场景=%s 本片 %d 局（种子 %s）" % [
		_shard_index, _shard_count, _scenario, seeds.size(), str(seeds)])
	var trained_run: Dictionary = await _batch(ally, trained, seeds, false, "E1 对手=训练后敌方")
	var baseline_run: Dictionary = await _batch(ally, baseline, seeds, false, "E2 对手=出厂默认")
	_write_json("build/enemy_verify_shard_%d.json" % _shard_index, {
		"shard": _shard_index, "scenario": _scenario, "seeds": seeds,
		"trained": trained_run, "baseline": baseline_run})


func _enemy_verify_merge() -> void:
	var keys := ["trained", "baseline"]
	var totals := {}
	for key in keys:
		totals[key] = {"wins": 0, "draws": 0, "matches": 0, "losses": 0.0, "kills": 0.0}
	var missing := 0
	for shard in _shard_count:
		var data := _read_json("build/enemy_verify_shard_%d.json" % shard)
		if data.is_empty():
			missing += 1
			continue
		for key in keys:
			var r: Dictionary = data.get(key, {})
			totals[key].wins = int(totals[key].wins) + int(r.get("wins", 0))
			totals[key].draws = int(totals[key].draws) + int(r.get("draws", 0))
			totals[key].matches = int(totals[key].matches) + int(r.get("matches", 0))
			totals[key].losses = float(totals[key].losses) + float(r.get("avg_losses", 0.0)) * float(r.get("matches", 0))
			totals[key].kills = float(totals[key].kills) + float(r.get("avg_kills", 0.0)) * float(r.get("matches", 0))
	if missing > 0: _say("ENEMYVERIFY 警告：%d/%d 个分片缺失" % [missing, _shard_count])
	for key in keys:
		var t: Dictionary = totals[key]
		var n := maxf(1.0, float(t.matches))
		t["win_rate"] = float(t.wins) / n
		t["draw_rate"] = float(t.draws) / n
		t["avg_losses"] = float(t.losses) / n
		t["avg_kills"] = float(t.kills) / n
	var base: Dictionary = totals.baseline
	# 变量名不能用 trait —— 那是 GDScript 的保留字，编译器会直接报
	# 「Expected variable name after var」。
	var after: Dictionary = totals.trained
	_say("ENEMYVERIFY 玩家侧固定为出厂默认，只换对手（场景 %s）" % _scenario)
	_say("ENEMYVERIFY E2 对手=出厂默认：玩家胜率 %.3f，平 %.3f，玩家平均损失 %.0f，歼敌 %.0f" % [
		base.win_rate, base.draw_rate, base.avg_losses, base.avg_kills])
	_say("ENEMYVERIFY E1 对手=训练后：  玩家胜率 %.3f，平 %.3f，玩家平均损失 %.0f，歼敌 %.0f" % [
		after.win_rate, after.draw_rate, after.avg_losses, after.avg_kills])
	_say("ENEMYVERIFY 变化：玩家胜率 %+.3f，玩家平均损失 %+.0f（%+.1f%%），敌方歼敌 %+.0f（%+.1f%%）" % [
		float(after.win_rate) - float(base.win_rate),
		float(after.avg_losses) - float(base.avg_losses),
		(float(after.avg_losses) / maxf(1.0, float(base.avg_losses)) - 1.0) * 100.0,
		float(after.avg_kills) - float(base.avg_kills),
		(float(after.avg_kills) / maxf(1.0, float(base.avg_kills)) - 1.0) * 100.0])
	_write_json("build/train_enemy_verify.json", {
		"scenario": _scenario, "shards": _shard_count, "missing": missing,
		"trained": after, "baseline": base})


# ══════════════════════════════════════════════════════════════════
# 噪声地板
# ══════════════════════════════════════════════════════════════════

## 测噪声用的种子族。与验证种子族分开 —— 噪声测定本身也是「用掉」种子，
## 不能和最终验收共用同一批（否则验收就不再是留出的）。
const NOISE_SEEDS := [7, 19, 31, 43, 57, 71, 83, 97, 113, 127, 139, 151]
## 零假设探针：只挪这一个参数一步。改动幅度很小，真实期望效应远小于噪声，
## 于是「探针 − 基准」的配对差值的离散程度就是 σ_d 的估计（偏保守，宁可高估）。
const NOISE_PROBE := "hurt_limit"


## 噪声地板测定。
##
## 要回答的问题只有一个：**多大的改进才算真改进**。
##
## 搜索里比较两个候选只能在**同一批种子**上成对比较（d_s = margin(候选,s) − margin(基准,s)），
## 因为单局适应度的种子间方差大得能把任何真实改进淹没。所以这里真正要测的不是
## 单局方差 σ_m，而是**配对差值**的方差 σ_d —— 它通常远小于 σ_m，
## 拿 σ_m 当阈值会把大量真实改进判成噪声。
func _noise() -> void:
	var base: RefCounted = Profile.load_or_default(BEST_PATH)
	var probe: RefCounted = base.duplicate_profile()
	var span: Vector2 = Profile.LIMITS[NOISE_PROBE]
	probe.set_value(NOISE_PROBE, base.get_value(NOISE_PROBE) + (span.y - span.x) * STEP_RATIO)
	var seeds: Array = []
	for index in NOISE_SEEDS.size():
		if index % _shard_count == _shard_index: seeds.append(NOISE_SEEDS[index])
	_say("NOISE shard=%d/%d 场景=%s 本片 %d 局 × 2 组（基准 / %s+1步）" % [
		_shard_index, _shard_count, _scenario, seeds.size(), NOISE_PROBE])
	var samples: Array = []
	for seed_value in seeds:
		var a: Dictionary = await run_match(base, base, int(seed_value))
		var c: Dictionary = await run_match(probe, base, int(seed_value))
		var ma := _margin(a)
		var mc := _margin(c)
		samples.append({"seed": int(seed_value), "base": ma, "probe": mc, "delta": mc - ma,
			"winner_base": int(a.winner), "winner_probe": int(c.winner),
			"reason_base": str(a.reason), "reason_probe": str(c.reason)})
		_say("   NOISE seed=%d 基准 %+.3f(%s) 探针 %+.3f(%s) 配对差 %+.3f" % [
			int(seed_value), ma, str(a.reason).substr(0, 4), mc, str(c.reason).substr(0, 4), mc - ma])
	_write_json("build/noise_shard_%d.json" % _shard_index, {
		"shard": _shard_index, "scenario": _scenario, "probe": NOISE_PROBE, "samples": samples})


func _noise_merge() -> void:
	var samples: Array = []
	var missing := 0
	for shard in _shard_count:
		var data := _read_json("build/noise_shard_%d.json" % shard)
		if data.is_empty():
			missing += 1
			continue
		samples.append_array(data.get("samples", []))
	if samples.is_empty():
		_say("NOISE 无样本，无法测噪声地板")
		return
	var base_values: Array = []
	var deltas: Array = []
	for s in samples:
		base_values.append(float(s.base))
		deltas.append(float(s.delta))
	var sd_m := _stddev(base_values)
	var sd_d := _stddev(deltas)
	var mean_d := _mean(deltas)
	var n := float(samples.size())
	# 配对口径的判定阈值：均值超过 2 倍标准误（2σ_d/√n）才算真改进。
	var threshold := 2.0 * sd_d / sqrt(maxf(1.0, n))
	_say("NOISE 汇总：shard 缺失 %d，配对样本 %d 对" % [missing, samples.size()])
	_say("NOISE 单局适应度：均值 %+.4f，标准差 σ_m = %.4f" % [_mean(base_values), sd_m])
	_say("NOISE 配对差值：均值 %+.4f，标准差 σ_d = %.4f" % [mean_d, sd_d])
	_say("NOISE 配对口径判定阈值：|mean(d)| > %.4f 才算真改进（2σ_d/√n，n=%d）" % [threshold, int(n)])
	_say("NOISE 单局口径参考阈值：|Δfitness| > %.4f（2σ_m，用于看「单点比较有多不可靠」）" % (2.0 * sd_m))
	_write_json("build/train_noise.json", {
		"scenario": _scenario, "shards": _shard_count, "missing": missing,
		"samples": samples.size(), "sd_margin": sd_m, "sd_delta": sd_d,
		"mean_delta": mean_d, "threshold_paired": threshold})


func _mean(values: Array) -> float:
	if values.is_empty(): return 0.0
	var total := 0.0
	for v in values: total += float(v)
	return total / float(values.size())


func _stddev(values: Array) -> float:
	var n := values.size()
	if n < 2: return 0.0
	var avg := _mean(values)
	var acc := 0.0
	for v in values:
		var d := float(v) - avg
		acc += d * d
	# 样本标准差（n−1）：我们测的是「从这些样本估计总体离散度」，不是描述这批样本自身。
	return sqrt(acc / float(n - 1))


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return {}
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	return parsed if parsed is Dictionary else {}


func _write_json(path: String, data: Dictionary) -> void:
	var directory := path.get_base_dir()
	if directory != "" and not DirAccess.dir_exists_absolute(directory):
		DirAccess.make_dir_recursive_absolute(directory)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_say("写入失败：%s" % path)
		return
	file.store_string(JSON.stringify(data, "  "))
	file.close()
	_say("已写入 %s" % path)


func _write_report() -> void:
	_write_json("build/train_last_run.json", {"mode": _mode, "shard": _shard_index,
		"round": _round, "lines": _report})
