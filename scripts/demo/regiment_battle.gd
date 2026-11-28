extends "res://scripts/demo/grand_battlefield_3d.gd"
## Each soldier is independent; saved teams coordinate shared orders.

const Ammo = preload("res://scripts/demo/ammunition_catalog.gd")
const Weapons = preload("res://scripts/demo/weapon_profiles.gd")
const Flight = preload("res://scripts/demo/aircraft_controller.gd")
const Soundscape = preload("res://scripts/demo/battle_soundscape.gd")
const Models = preload("res://scripts/demo/unit_model_catalog.gd")
const BattleFX = preload("res://scripts/demo/battle_effects_3d.gd")
const Overlay = preload("res://scripts/demo/regiment_overlay.gd")
const Symmetric = preload("res://scripts/demo/symmetric_scenario.gd")
const AiProfile = preload("res://scripts/demo/ai_profile.gd")
const Deployment = preload("res://scripts/demo/deployment_economy.gd")
const AirWing = preload("res://scripts/demo/air_wing.gd")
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
	"helicopter":{"name":"武装直升机","hp":260.0,"speed":150.0,"range":900.0,"reload":0.4,"damage":0.0},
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
## 固定翼出击机群（断箭式）：待命/出击/返航/整备状态机。我方攻击机一律登记。
var air_wing=AirWing.new()
var command_ai=preload("res://scripts/demo/sector_command_ai.gd").new()
## 敌方指挥 AI：与我方**同一个脚本、同一套逻辑**的另一个实例（side=false）。
## 这是「双方公平」的结构性保证 —— 敌人不再是一套独立的脚本化波次，而是同一套
## 五阶段战区计划 + 同一套地形评分，胜负只反映参数强弱。
var command_ai_enemy=preload("res://scripts/demo/sector_command_ai.gd").new()
## 敌方退回改造前的脚本化波次进攻（_enemy_orders）。默认 false = 用指挥 AI。
## 训练里把它置 true 就是「原版基线」对照组，用来度量我方 AI 的净胜率。
var enemy_baseline_ai := false
## 是否允许 AI 使用非间瞄支援（航空/工事）。训练对局置 false，
## 理由见 sector_command_ai.ai_aviation：支援点池是玩家专属且收入只由我军占点产生。
var ai_aviation := true
## 敌方是否走守方条令。默认 true —— 本场景三个军事据点全在河东（敌方一侧），
## 敌方是守方。训练器做「座位/角色分离实验」时会把它置 false 并给我方加守方锁，
## 用来判断胜率到底由座位决定还是由 AI 强度决定。
var enemy_defensive_doctrine := true
## 是否加载训练产出的 AI 档案（config/ai_profile.json 与 ai_profile_enemy.json）。
## 正式玩法恒为 true —— 训练成果必须真的进游戏才会影响玩家体验。
## 验收套件把它置 false：回归必须与可变的训练产物解耦，否则一次训练就能让结果漂移，
## 失败也说不清是代码坏了还是档案变了。
var use_trained_profiles := true
## 启动时实际接上的档案摘要（路径、文件是否存在、相对出厂默认改了哪些键）。
## 见 log_profile_wiring()：这条链沉默失效过两轮，必须留下可查的痕迹。
var profile_wiring: Dictionary = {}
## 地形战术评估服务。敌我双方 AI 共用的地形评分唯一真相源：只要两边都走它，
## 「地形优势」就是双方共有的客观条件，训练出来的胜率差异只可能来自参数。
var terrain_tactics=preload("res://scripts/demo/terrain_tactics.gd").new()
var navigation := AStarGrid2D.new()
var woods := {}
var formation := 0
var order_mode := "attack"
var ui_modal:=false
var support_cooldowns: Dictionary={}
var support_flights: Array[Dictionary]=[]
## 烟幕（断箭式遮蔽）：垂直圆柱体切断视线，敌我对称 —— 自己躲进去也别想看清外面。
## 由支援能力「烟雾掩护」布设，到期自动消散；视线缓存在布设/消散时显式失效。
var smoke_screens: Array[Dictionary]=[]
var support_target_mode:=""
var recon_until:=0.0
var recon_center:=Vector3.ZERO
var field_works: Array[Dictionary]=[]
## 部署点经济（断箭式单一军事货币）：我方 deployment / 敌方镜像 enemy_deployment。
## support_points 保留为兼容视图 —— 旧代码与 HUD 都读它，真实余额在模块里。
var deployment: Deployment = null
var enemy_deployment: Deployment = null
var _ai_buy_timer:=0.0
## 敌方镜像经济是否真的购兵进场。默认开（正式玩法）；旧验收把它关掉 ——
## 与 use_trained_profiles 同一解耦理由：验收测的是指挥 AI 的机制，
## 敌方增援会改变战场态势与 AI 负载，让「条令切换」「AI 耗时」这类
## 断言跟着经济节奏漂移，失败就说不清是代码坏了还是兵多了。
var ai_economy_buys := true
## 断箭式遭遇战模式：GameManager.pending_skirmish 消费而来。
## 开启后跳过完整剧本大军（2532 单位镜像），改为「敌军紧凑守备 + 玩家卡组购兵」。
var skirmish := false
## 卡组余量：kind → 剩余可购份数。购兵时递减，归零后从购买菜单消失。
var skirmish_deck: Dictionary = {}
## 遭遇战难度对敌方经济的覆盖参数（_consume_pending_skirmish 写入）。
var enemy_deployment_override: Dictionary = {}
## 遭遇战胜负规则（断箭式）：占区产胜利点，先到阈值者胜；另有歼灭与战力枯竭判定。
## 阈值 1000 点 ÷ 每占区 1 点/秒 —— 全占 9 区约 2 分钟收官，只占 3 区要 5 分钟以上，
## 与「占领越多经济与分数双丰收」的断箭节奏一致。
const VICTORY_THRESHOLD := 1000.0
const VICTORY_RATE_PER_SECTOR := 1.0
var victory_points := 0.0
var victory_points_foe := 0.0
var _skirmish_reported := false
var support_points: float:
	get: return deployment.points if deployment != null else 100.0
	set(value):
		if deployment != null: deployment.points = value
var healing_total:=0.0
var _spot_cache: Dictionary={}
var _sight_cache: Dictionary={}
var mission_stage:=0
var support_markers: Array[Dictionary]=[]
var support_hover: Variant=null
var last_order_report:={"accepted":0,"failed":0}
const INDIRECT=["mortar","mortar_gun","howitzer","spg","mlrs"]
const LOGISTICS=["medic","supply","repair","fuel","command"]
## 热路径判定用的常量数组。必须写成 const 而不是就地写 `in ["a","b"]` 字面量：
## 字面量数组在每个单位、每一步都要新建一次（2500 单位 × 30 步/秒 = 每秒七万多次分配），
## 是移动与武器两个全量循环里最容易被忽略的固定开销。
const TANK_KINDS := ["tank","light_tank","heavy_tank"]
## 空域单位（固定翼/直升机）：直线航路、不吃地形遮挡、交通分离不进网格。
## 注意 native/perf_kernels.cpp 里"flight 分类"硬编码了 attack_plane ——
## 直升机由 helicopter_count 门控走脚本移动路径（见 _move_units），
## 改 C++ 分类前不要把直升机交给原生内核。
const AIR_DOMAIN := ["attack_plane","helicopter"]
## 在场直升机数：原生移动内核不认识直升机，>0 时整趟移动回退脚本实现。
## 卡组上限 3 架，回退代价可忽略；购入/阵亡时增减（_spawn_individual / _hit_unit）。
var helicopter_count := 0
const ARRIVED_STATES := ["移动","遇敌展开","推进并还击"]
const TRENCH_KINDS := ["wire","hedgehog"]
const FORT_KINDS := ["sandbags","trench","bunker"]
# 观察半径。以前是硬编码在三个地方重复的同一条三元式，除侦察/通信/指挥 1100 之外
# 所有步兵与坦克一律 620 米——地图 15200×11600，视野只有宽度的 4%，所以部队总是
# 贴到脸上才发现敌人。现在按兵种给表，并允许高差加成。
const MAX_SIGHT := 1800.0
# 近在眼前的敌人不需要任何射线判定就该看得见。这条既符合直觉，也顺手省掉最贵的射线，
# 更重要的是它不依赖异步队列 —— 玩家最容易察觉的"就在眼前却看不见"从这里消失。
const CLOSE_SIGHT := 280.0
# 已判定可见的目标在保鲜期内一直可见。敌我混战时闪来闪去比看不见更糟。
const VISIBILITY_FRESH := 2.5
# 单次异步任务的最长存活时间。旧版是 0.8 秒：积压时任务成批过期判"没看见"，
# 实测 25909 次过期、600 米内 75% 的敌人不可见。
const VISIBILITY_JOB_TTL := 2.0
# 队列超过这个长度就不再排新任务，直接同步判定（过载退化）。
const VISIBILITY_QUEUE_LIMIT := 48
# 每帧最多新建多少个任务，避免一帧把队列塞爆然后集体过期。
const VISIBILITY_NEW_PER_FRAME := 24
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
## 敌方独占**我方**后方司令部圈的累计秒数。正式关卡恒为 0（我方一侧没有军事目标），
## 对称训练场景里它是「我方是否已经失守」的唯一判据，与 capture_seconds 逐条同构。
var foe_capture_seconds := 0.0
## 训练专用：启用中心对称的双向目标布局（双方各自都有进攻目标与后方司令部）。
## 正式关卡恒为 false —— 打开它只影响目标表与胜负判定，不改变任何单位的行为规则。
## 存在的理由见 scripts/demo/symmetric_scenario.gd 顶部：正式关卡的三个军事目标
## 全在敌方一侧，胜负被阵营座位饱和，参数搜索拿不到梯度。
var training_symmetric_scenario := false
## 军事目标的索引缓存（按角色 × 归属）。判定与面板文案一律按这个查，不再写死 0/1/2：
## 对称场景会在末尾追加一组我方一侧的镜像目标，索引会漂。
var obj_watch := -1
var obj_bridge := -1
var obj_enemy_hq := -1
var obj_ally_hq := -1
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
## 当前处于 impostor 表现的步兵数（诊断用，配合 detail_count 一眼看出降级比例）。
var detail_impostor_count:=0
## 已建好高模、当前被隐藏等待复用的单位 id（FIFO 回收池）。
var _detail_idle: Array[int]=[]
## 本趟 LOD 还能新点亮多少个高模 / 本趟已新建多少个模型节点。每趟开头重置。
var _detail_budget:=0
var _detail_created:=0
## 每趟 LOD 复用的"单位 id → 到相机水平距离"数组。预分配 + Packed 类型，
## 用来替代每趟新建 2532 条的 Dictionary（那正是排序变慢的根源）。
var _lod_distance := PackedFloat32Array()
## 结构性兜底检查被触发的次数。正常恒为 0；一旦有人把「决定状态」与「写入表现」
## 重新拆成两处，这里会立刻计数，而不是静默变成画面上的凭空消失。
var lod_invariant_fixes:=0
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
# 默认关闭性能模式。原先默认 true 会让开局第一帧就把细节配额压到 24、细节距离收到
# 520 米、并关掉全部 MultiMesh 阴影 —— 而 _wire_quality() 随后又按 HIGH 档重新应用，
# 于是玩家看到的是「开局闪一下低配画面」。默认值与实际落地的档位保持一致。
var performance_mode:=false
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
## 各阶段的累计耗时（毫秒）。与 frame_costs 的峰值互为补充，见 _record_cost。
var frame_cost_sums: Dictionary={}
var _detail_templates: Dictionary={}
var _defer_visibility:=false
## 本帧已新建的可见性任务数。用来限制一帧灌进队列的任务量，避免集体过期。
var _visibility_new:=0
var _visibility_jobs: Array[Dictionary]=[]
var _visibility_pending: Dictionary={}
var _live_visibility: Dictionary={}
var visibility_max_latency:=0.0
var visibility_expired_jobs:=0
var physical_cover: Node3D
var economy: Node
var _road_height_cache: Dictionary={}
var _terrain_grid:=PackedFloat32Array()
## 地形 / 通行性版本号。任何一次掩体或可通行性变化都会 ++（唯一汇聚点是 _refresh_cell），
## terrain_tactics 据此失效它的高度与评分缓存。
## 为什么不用时间节拍：地形在整场仗里几乎不变，按 0.5 秒失效等于每两帧就把整套评分缓存
## 丢一次，白算几百次地形采样；而按版本失效可以让缓存一直活到下一次建筑坍塌。
var terrain_revision := 0
## 单次异步可见性排空的时间预算（微秒）。真机 60fps 下每帧一次、每次 5ms 是合理的；
## 但 headless 训练要在一局里手工补跑成百上千次，5ms 的预算会把单局耗时顶到不可训练。
## 训练器把它降到 1ms —— 队列会滞后一些，但 VISIBILITY_FRESH=2.5 秒的保鲜期足以兜住。
var visibility_budget_usec := 5000
## headless 仿真模式（训练用）：跳过**纯显示**的开销，玩法逻辑一律照跑。
## 目前只跳过 HUD：regiment_overlay.refresh() 每次是四趟全表遍历（约 35ms），
## 而它只产出文字与按钮状态，不改变任何单位状态。加这个开关是因为
## 「一局训练」要跑 1200 个 tick，35ms×1200 = 42 秒纯属白烧。
## 注意：粒子/弹道（fx.step）**不能**跳过 —— 炮弹的飞行与命中结算在那里。
var headless_simulation := false
## 模拟/渲染解耦总开关。默认开 —— 本场景的重逻辑每帧全量跑一趟就是帧率的全部瓶颈。
## headless 训练与手工步进的验收会走回退路径，见 _sim_decoupled()。
var sim_fixed_tick := true
## 固定模拟频率（Hz）。30Hz 下最快的步兵单步位移约 2 个世界单位，
## 远小于士兵 11 单位的体高，肉眼不可辨；再往下压就该配合渲染插值了。
const SIM_HZ := 30.0
const SIM_DT := 1.0 / 30.0
## 单个渲染帧**最多推进一个模拟步**，绝不补步。
## 这是硬约束：补步会让低帧率下的每帧模拟量反超改造前（实测 6fps 时 3 步/帧比原来的
## 1 步/帧更慢）。解耦只允许"少做"，永远不允许"多做"。
## 于是模拟频率 = min(渲染帧率, SIM_HZ)：帧率健康时省下模拟开销，帧率不足时与改造前
## 逐帧等价（只是用累积的真实时间步进），游戏节奏不会被拖慢。
## 单步 dt 上限：断点/切窗口造成长时间卡顿后，不允许把单位一次性瞬移过去。
const SIM_MAX_DT := 0.1
## 模拟步计数（分级模拟按它取模决定这一趟跑哪些单位）与时间累加器。
var _sim_step_index := 0
var _sim_accum := 0.0
## 按镜头距离分级的模拟（sim LOD）。
## 远处的部队不需要每 1/30 秒都算一遍分离、贴地与索敌 —— 玩家在屏幕上分辨不出，
## 但这是把"每帧 CPU 随单位数线性增长"按住的主要手段。被跳过的单位会在下一趟
## 用 divisor 倍的 dt 一次性补回位移，因此**平均速度不变**，只是分批发车。
enum SimTier { FULL, HALF, QUARTER, SLEEP }
## SLEEP 取 1/16：休眠档单位在 30Hz 下约 0.53 秒才发一次车，反应延迟仍在
## "远处/屏外单位 0.2~1 秒可接受"的取舍之内（用户已拍板），而每步被跳过的
## 全量扫描再减一半。位移由 divisor 倍 dt 补回，平均速度与到达时间不变。
const SIM_TIER_DIVISOR := {SimTier.FULL: 1, SimTier.HALF: 2, SimTier.QUARTER: 4, SimTier.SLEEP: 16}
## 分级距离（世界单位）。
##
## 取值依据是"屏幕上还能不能看出刷新频率"，而不是"还能不能看见"。用世界单位换算：
## 1080p / fov 62° 下约 900 像素每弧度，一个 11 单位高的士兵在 d 米处约 9900/d 像素高。
##   450 米 → 约 22 像素。1/2 频下单步位移（约 0.5 米）只有 1 像素，肉眼完全无法分辨；
##   1100 米 → 约 9 像素，1/2 频；
##   2600 米 → 约 4 像素，1/4 频；
##   更远：1/16 频（默认视距下大多已被剔除，根本不渲染）。
##
## 上一版取 900/2000/4500，实测 tier 分布是 full=1266 / half=0 / quarter=645 / sleep=621 ——
## 半频档空置，等于把一大片"只有 10~20 像素高"的单位全按全频在算。每步 1505 个移动单位里
## 1266 个是全频，而 move_loop 正是整个模拟步最大的一项（11.4ms/步）。
## 收紧到 450/1100/2600 后，这些单位仍然可见、仍然在移动、平均速度不变（跳过的步会用
## divisor 倍的 dt 一次性补回位移），只是位置分批刷新。省下来的是每单位的分离力、
## 贴地与索敌 —— 玩家在 20 像素高的目标上分辨不出，却是 CPU 的主要去处。
const SIM_FULL_RANGE := 450.0
const SIM_HALF_RANGE := 1100.0
const SIM_QUARTER_RANGE := 2600.0
## 分级模拟总开关。与解耦绑死：headless 训练与手工步进验收必须回到逐帧全量。
var sim_lod_enabled := true
## 上一趟分级统计（诊断用，推给 PerformanceManager 显示）。
var _sim_tier_counts := {"full": 0, "half": 0, "quarter": 0, "sleep": 0}
## LOD 主趟的档位缓冲：主趟内逐单位只写这里，收尾一次批量进原生存储。
var _pending_tiers := PackedInt32Array()
## 本趟实际归类过的单位数（0 = 本趟没有档位更新，flush 直接跳过）。
var _tier_updates := 0
## 分离力空间索引的重建间隔（模拟步数）。单位一步位移远小于一格（64 米），
## 让格子归属短暂过期是安全的；代价换来的是这一项从"每步 12ms"变成"每 4 步 12ms"。
const TRAFFIC_REBUILD_INTERVAL := 4
## HUD 刷新间隔（秒）。overlay.refresh() 内部是四趟全表遍历，是单帧尖峰的主要来源之一。
## 实测单次约 13.3ms：按 0.3 秒一次算，平均每帧就要吃掉 2.2ms，占 60 帧预算的 13%。
## 放宽到 1.0 秒 —— HUD 是纯文字面板（兵力/压制/目标名），一秒的刷新延迟读起来毫无差别，
## 每秒总量从 44ms 降到 13ms。结算态（outcome 变化）仍会绕过节流立即刷新，
## 避免玩家等一个"胜利"字样。
const HUD_INTERVAL := 1.0
## 单兵 LOD 主趟的间隔（秒）。实测单趟约 16ms（放宽间隔前），是仅次于模拟步的第二大项。
## 这一趟决定"谁显高模、谁当 impostor"，而名额分配自带迟滞（DETAIL_ENTER=560 与
## DETAIL_EXIT=720 之间有 160 米缓冲带，已在显高模的单位要退到 720 米才降级），
## 所以响应延迟并不会造成闪烁。
##
## 但也不能无限放宽：镜头猛地拉近时，高模要靠这一趟才能点亮，0.3 秒已经是
## "快速拉近能察觉"的边界 —— 再长就会被玩家感觉到"兵是慢慢变出来的"。
## 0.2 → 0.3 把每秒总量从 80ms 压到 53ms，换取的是不越过这条手感边界。
const LOD_INTERVAL := 0.3
var _hud_outcome_seen := ""
## 战略缩放图标化的开关与阈值。
## 镜头升到 STRATEGIC_CAMERA_HEIGHT 以上（玩家明显在"看全局"）时，距离超过
## STRATEGIC_DISTANCE 的单位一律改用图标表现：此时它们在屏幕上只剩几个像素，
## 继续画 3D 网格既贵又认不出。两个阈值都可在运行时调整，方便实机按手感微调。
var strategic_zoom_enabled := true
const STRATEGIC_CAMERA_HEIGHT := 1500.0
const STRATEGIC_DISTANCE := 1100.0
## 战略图标层。首次 LOD 趟按单位总数建好（固定实例槽），之后只写实例。
const StrategicIconsScript = preload("res://scripts/demo/strategic_icons.gd")
var _strategic_icons: Node3D = null
## 本趟是否进入战略视图（镜头足够高）。
var _strategic_mode := false
## 当前以图标表现的单位数（诊断用）。
var _strategic_count := 0


## 构建前先挂自己的子系统。基类的播种放在 super 里，所以 super 必须最后调用。
## 原先这套顺序写在 _ready 里、super._ready() 夹在中间；改成阶段表之后，
## 整条流水线仍然完全同序，只是每一段之间多了一次让帧的机会。
func _prepare_build() -> void:
	tactics.battle=self
	air_wing.battle=self
	physical_cover=preload("res://scripts/demo/physical_cover.gd").new()
	physical_cover.battle=self
	add_child(physical_cover)
	economy=preload("res://scripts/demo/sector_economy.gd").new()
	economy.battle=self
	add_child(economy)
	# 玩家侧部署点经济用出厂参数；敌方镜像的参数走敌方档案（见下方 profile 接线后）。
	deployment=Deployment.new()
	# 断箭式遭遇战：消费组卡器留下的配置（只有 3D 栈读它；2.5D 战斗不碰）。
	_consume_pending_skirmish()
	command_ai.battle=self
	# 敌方实例从一开始就配好阵营与支援开关：它是同一份逻辑的另一侧，不是另一份代码。
	command_ai_enemy.battle=self
	command_ai_enemy.side=false
	command_ai_enemy.ai_aviation=ai_aviation
	# 敌方是本场景的守方（三个军事据点全在河东，是它自己的一侧），锁定守方条令。
	command_ai_enemy.doctrine_lock="defend" if enemy_defensive_doctrine else ""
	# 档案接线。在此之前 profile 一直是「出厂默认」——config/*.json 只有训练器在读，
	# 训练产物从未真正进过游戏，那条链是断的。现在两侧各读自己的文件：
	#   我方 config/ai_profile.json、敌方 config/ai_profile_enemy.json。
	# 分开是为了「专门训练对抗模型」：只把资源投在玩家面对的那一侧，
	# 玩家感受到的对手强度才会整体上移，而不是被自己这边的自动指挥分掉一半。
	# 文件缺失或损坏时 load_or_default 安静回退到出厂默认，所以没训过/训坏了都不影响可玩性。
	if use_trained_profiles:
		command_ai.profile = AiProfile.load_or_default(AiProfile.DEFAULT_PATH)
		command_ai_enemy.profile = AiProfile.load_or_default(AiProfile.ENEMY_PATH)
	log_profile_wiring()
	# 敌方镜像经济：初始点与收入速率来自敌方档案 —— PvE 难度分档就是改这几个值。
	# buy_period / buy_threshold 在 _ai_requisition_step 里按次读取，这里只传经济速率类参数。
	var foe_profile: RefCounted = command_ai_enemy.profile
	enemy_deployment = Deployment.new(
		float(enemy_deployment_override.get("initial", foe_profile.get_value("eco_initial"))),
		Deployment.DEFAULT_DECK_VALUE,
		float(enemy_deployment_override.get("rate", foe_profile.get_value("eco_base_rate"))),
		foe_profile.get_value("eco_sector_rate"))


## 把「训练产物到底生效了什么」打到日志里。
##
## 为什么单独写一段而不是顺手 print：这条链曾经沉默失效过两轮 —— 档案一直是出厂默认、
## config/*.json 只有训练器在读，训练对玩家零影响，而当时所有验收都是绿的
## （它们测的是机制，而且刚刚被刻意与训练产物解耦）。之后我们给测试加了
## use_trained_profiles=false 来解耦，那是对的，但等于把唯一的见证人也请走了：
## 现在必须有人**专门**守着「接上了没有」，而最省事的守法人是启动日志 + 一套断言。
func log_profile_wiring() -> void:
	profile_wiring = {
		"ally_path": AiProfile.DEFAULT_PATH,
		"ally_exists": FileAccess.file_exists(AiProfile.DEFAULT_PATH),
		"ally_diff": command_ai.profile.diff_from_defaults(),
		"enemy_path": AiProfile.ENEMY_PATH,
		"enemy_exists": FileAccess.file_exists(AiProfile.ENEMY_PATH),
		"enemy_diff": command_ai_enemy.profile.diff_from_defaults(),
		"loaded": use_trained_profiles,
	}
	print("[AI档案] 加载开关=%s" % ("开（正式玩法）" if use_trained_profiles else "关（验收与训练器自行注入）"))
	print("[AI档案] 我方 %s（%s）→ %s" % [
		AiProfile.DEFAULT_PATH, "文件存在" if profile_wiring.ally_exists else "文件缺失",
		command_ai.profile.describe_diff()])
	print("[AI档案] 敌方 %s（%s）→ %s" % [
		AiProfile.ENEMY_PATH, "文件存在" if profile_wiring.enemy_exists else "文件缺失",
		command_ai_enemy.profile.describe_diff()])
	terrain_tactics.battle=self
	fx = BattleFX.new()
	fx.battle = self
	add_child(fx)
	soundscape=Soundscape.new()
	add_child(soundscape)
	super._prepare_build()


## 在基类的 15 段之后追加团级战斗层自己的阶段。
## 第三列是仅供进度条使用的耗时权重（导航网格实测约 2.9 秒，多数阶段不到 0.4 秒）。
func _build_stages() -> Array:
	return super._build_stages() + [
		["结构索引", Callable(self, "_index_structures"), 0.05],
		["导航网格", Callable(self, "_build_navigation"), 2.9],
		["据点", Callable(self, "_build_objectives"), 0.05],
		["编制重组", Callable(self, "_reorganize_allies"), 0.35],
		["战区对账", Callable(self, "_reconcile_command"), 0.3],
		["队形协调", Callable(self, "_coordinate_once"), 0.3],
		["单兵LOD", Callable(self, "_build_soldier_lod"), 0.1],
		["接管系统", Callable(self, "_setup_possession"), 0.05],
		["单位索引", Callable(self, "_rebuild_unit_bins"), 0.1],
		["情报", Callable(self, "_update_intelligence"), 0.2],
		["画质接线", Callable(self, "_wire_quality"), 0.05],
		["选择与HUD", Callable(self, "_finalize_view"), 0.3],
	]


func _reconcile_command() -> void:
	command_ai.reconcile()
	# 敌方走同一套重扫：它自己维护敌方的军团/师/团名册与战力统计。
	# 两个实例各自按 6 秒周期 + 600 微秒切片，不会在同一个 tick 里叠成长停顿。
	command_ai_enemy.reconcile()


func _coordinate_once() -> void:
	tactics.coordinate()


func _setup_possession() -> void:
	possession=preload("res://scripts/demo/unit_possession_3d.gd").new()
	possession.battle=self
	add_child(possession)


## 渲染缩放/画质交给 PerformanceManager 统一管理；此处只同步单位侧的阴影/细节档位。
## 先接线再应用，避免错过管理器在构建期间已经发出的广播。
func _wire_quality() -> void:
	PerformanceManager.quality_changed.connect(apply_quality_level)
	PerformanceManager.view_distance_changed.connect(_on_view_distance_changed)
	apply_quality_level(PerformanceManager.get_quality())


func _finalize_view() -> void:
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
	await super._forest_layer(label,mesh,transforms,offset)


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
	if skip_visual_build: return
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
	# 断箭式遭遇战：跳过完整剧本大军，改为「敌军紧凑守备 + 玩家卡组购兵」。
	# 我方一个单位都不预置 —— 初始 1200 部署点就是玩家的全部启动资本。
	if skirmish:
		_build_skirmish_forces()
		return
	# 2500 余个独立单位，每个都要建节点、模型与选择环。整段按公司 / 班 / 区分批让帧。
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
			await _slice(float(company + 1), 5.0, "地面部队")
	# Reinforcement infantry: 400 people total, plus attached equipment.
	for company in [3,4]:
		for platoon in 3:
			for squad_index in 3:
				var org_id:=organizations.size()
				organizations.append({"company":company,"platoon":platoon,"squad":squad_index,"allied":true,"members":[]})
				for soldier in 8:
					var kind: String=["rifle","rifle","rifle","sniper","mg","antitank","medic","mortar"][soldier]
					_spawn_individual(Vector3(-1900-platoon*115-(soldier/4)*22,0,-650+(company-3)*900+squad_index*105+(soldier%4)*17),true,kind,company,platoon,org_id,soldier)
				await _slice(0.0, 0.0, "地面部队")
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
		await _slice(float(sector + 1), 3.0, "地面部队")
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
		if id % 60 == 0:
			await _slice(0.0, 0.0, "地面部队")
	# Relocate existing headquarters staff and a reserve platoon, without adding troops.
	# 只搬既有编制、不新增兵力，所以 allied_initial == enemy_initial 这条断言继续成立。
	for unit in squads:
		if unit.get("sector",0)!=0: continue
		if not (unit.kind=="command" or (unit.company==4 and unit.platoon==2 and unit.org>=0)): continue
		if unit.allied:
			# 正式关卡不搬动我方任何单位（保持与改造前逐项一致）；
			# 对称场景才给我方也布一份同构的后方司令部警卫，落点与偏移都取中心对称。
			if not training_symmetric_scenario: continue
			unit.node.position=Vector3(-HEADQUARTERS.x,0,-HEADQUARTERS.y)+_hq_guard_offset(unit,true)
		else:
			unit.node.position=Vector3(HEADQUARTERS.x,0,HEADQUARTERS.y)+_hq_guard_offset(unit,false)
		unit.node.position.y=surface_height(unit.node.position.x,unit.node.position.z)
		unit.home=unit.node.position
		unit.hq_guard=true
	allied_initial=0
	enemy_initial=0
	for unit in squads:
		if unit.allied: allied_initial+=1
		else: enemy_initial+=1


# 后方司令部警卫阵列的站位偏移。mirrored=true 时整体取反（中心对称），
# 于是我方一侧的司令部门前也有一支同构的警卫排，而不是空着一个广场。
func _hq_guard_offset(unit: Dictionary, mirrored: bool) -> Vector3:
	var offset := Vector3(130,0,190) if unit.kind=="command" else Vector3(
		-180+(unit.soldier/4)*55, 0,
		(organizations[unit.org].squad-1)*190+(unit.soldier%4-1.5)*36)
	return -offset if mirrored else offset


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
	elif not kind in Models.INFANTRY and kind != "helicopter":
		_merge_static_parts(model)
	if kind == "helicopter":
		# 旋翼（Rotor 枢轴）要运行时旋转，不能并进静态网格；同时计数供原生内核门控。
		helicopter_count += 1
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
		"hold":false,"march":true,"focus":false,"alive":true,"heading":Vector3.RIGHT if allied else Vector3.LEFT,"state":"待命","stance":"auto","walk_phase":rng.randf()*TAU,"moved":false,"resting":false,"last_hit":-100.0,"heal_flash":0.0,"bombard":false,"fire_position":Vector3.ZERO,"detail_model_on":false,"detail_pooled":false})
	if org_id>=0: organizations[org_id].members.append(id)
	Weapons.initialize(squads[id])
	if kind=="attack_plane":
		squads[id].airspeed=0.0
		squads[id].throttle=0.0
		squads[id].flight_pitch=0.0
		squads[id].bank=0.0
		# 我方固定翼一律进出击机群（剧本开局机 + 遭遇战购入机同口径）。
		if allied: air_wing.register(id)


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
	# 十个聚居地，每镇 10 栋可摧毁建筑（每栋 30 余个构件）+ 60 段村道。逐栋让帧。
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
			await _slice(0.0, 0.0, "城区")
		for i in 60:
			var t:=float(i)/59
			var p: Vector2=center+Vector2(-500+t*1000,sin(t*PI*1.5)*150)
			var road:=_box("VillageLane",Vector3(p.x,surface_height(p.x,p.y)+0.4,p.y),Vector3(20,0.6,22),materials.road_edge)
			road.rotation.y=-atan(cos(t*PI*1.5)*150*PI*1.5/1000)
		await _slice(0.0, 0.0, "城区")
	_make_command_tower(Vector3(HEADQUARTERS.x, 0.0, HEADQUARTERS.y))
	if training_symmetric_scenario:
		# 我方一侧的镜像司令部：位置取中心对称，建筑朝向一并取反。
		# 放在这里（而不是 _build_objectives 里）是为了让它与本尊进同一批结构索引 ——
		# 结构索引在据点阶段之前就跑完了，晚建的房子不会进 structures[]。
		_make_command_tower(Vector3(-HEADQUARTERS.x, 0.0, -HEADQUARTERS.y), true)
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


# 司令部建筑与旗杆。以前 _base 参数被忽略、内部直接写死 HEADQUARTERS，于是
# 「再造一座对称的司令部」无从下手。现在按传入坐标建，调用点显式传 HEADQUARTERS，
# 正式关卡的落点与改造前逐项一致；对称场景再传一次取反坐标即可。
# mirrored 只翻转建筑/旗杆相对司令部的朝向（中心对称要求 z 偏移取反）。
func _make_command_tower(base: Vector3, mirrored := false) -> void:
	var at := Vector3(base.x, surface_height(base.x, base.z), base.z)
	var front := 120.0 if mirrored else -120.0
	_make_building(at + Vector3(0, 0, front), Vector2(110, 80), 145, 1)
	_cylinder("HeadquartersMast", at + Vector3(0, 90, front), 2, 100, materials["steel"])


func _build_objectives() -> void:
	var sites: Array=[{"name": "北岭观察哨", "p": Vector2(530, -1100)}, {"name": "南桥据点", "p": Vector2(330, 430)}, {"name": "敌方后方司令部", "p": HEADQUARTERS}]
	sites.append_array(economy.sites())
	# 镜像目标追加在**经济据点之后**，于是资源据点的索引保持 3..11 不动 ——
	# economy.step()、经济面板、脚本化敌方波次都按索引范围读它们，挪动风险远大于收益。
	if training_symmetric_scenario:
		sites.append_array(Symmetric.mirror_entries())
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
		else:
			# 军事目标补上「角色」与「归属」两个显式字段：
			#   role       watch / bridge / hq —— 决定价值、面板文案与判定分支
			#   home_side  −1 在敌方一侧（我方要打下来的） / +1 在我方一侧（敌方要打下来的）
			# 正式关卡三个目标的取值与旧版按索引写死的行为逐项等价（见 test_symmetric_scenario）。
			var role := "watch"
			var home_side := -1
			if item.has("role"):
				role = str(item.role)
				home_side = int(item.home_side)
			else:
				role = str(Symmetric.BASE_ROLES[objectives.size() - 1])
			objectives.back().merge({"role": role, "home_side": home_side, "pair": int(item.get("pair", -1))}, true)
	_index_objectives()



# 军事目标的索引缓存。军事目标 = 不带 resource 字段的那些（资源据点由 economy.step 维护）。
# 判定、面板文案、视野加成、脚本化波次都按这个查，不再出现 objectives[0]/[1]/[2] 这类硬编码。
func _index_objectives() -> void:
	obj_watch = -1
	obj_bridge = -1
	obj_enemy_hq = -1
	obj_ally_hq = -1
	for i in objectives.size():
		var o: Dictionary = objectives[i]
		if o.has("resource"): continue
		var role := str(o.get("role", ""))
		var home := int(o.get("home_side", -1))
		# home_side<0 是敌方一侧的目标，那才是「我要打的那一个」；
		# 对称场景里同角色会各有一份，靠 home_side 区分，不会互相覆盖。
		if home > 0:
			if role == "hq": obj_ally_hq = i
			continue
		match role:
			"watch": obj_watch = i
			"bridge": obj_bridge = i
			"hq": obj_enemy_hq = i


## 军事目标的角色/归属查询（判定与文案都走它，避免再写死索引）。
func objective_role(i: int) -> String:
	if i < 0 or i >= objectives.size(): return ""
	return str(objectives[i].get("role", ""))


func objective_home(i: int) -> int:
	if i < 0 or i >= objectives.size(): return -1
	return int(objectives[i].get("home_side", -1))


func _build_terrain() -> void:
	await super._build_terrain()
	_terrain_grid.resize((TERRAIN_COLS+1)*(TERRAIN_ROWS+1))
	for z in TERRAIN_ROWS+1:
		for x in TERRAIN_COLS+1:
			_terrain_grid[z*(TERRAIN_COLS+1)+x]=_height_vertex(float(x)*WORLD_X/TERRAIN_COLS-WORLD_X*0.5,float(z)*WORLD_Z/TERRAIN_ROWS-WORLD_Z*0.5)
		# 再算一遍 18 万格高度（surface_height 要靠它做三角面插值），逐行让帧。
		# 这是地形段的第二遍：占该段权重的后一半（基类那一遍报了前一半）。
		await _slice(float(TERRAIN_ROWS + 1 + z + 1), float(TERRAIN_ROWS + 1) * 2.0, "地形网格")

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


## 侧向支路的 x 中心线。写成常量而不是就地数组字面量：后者每次调用都要
## 新建并装箱一个 Array，而这是每步被调用上千次的热路径。
const SIDE_ROADS := [390.0,610.0,830.0,1030.0,1450.0]
## 桥面判定关于 z 的**必要条件**上界 = max(|BRIDGES|) + RIVER_DECK_HALF_Z = 3500.0 + 33.0。
## 侧向支路关于 x 的**必要条件**上界 = max(SIDE_ROADS) + 20.0 = 1450.0 + 20.0。
##
## 这两个数字必须与 BRIDGES / RIVER_DECK_HALF_Z / SIDE_ROADS 同步，
## 因此 tests/verify_surface_height_fastpath.gd 会断言该必要条件仍然成立 ——
## 常量一旦漂移，预筛就会变成"漏判"，而漏判会让单位掉进河里而不是报错。
## 用字面量而不是引用父类常量，是为了避免 const 初始化期跨类求值的坑；
## 代价是必须靠上面那条断言守住一致性。
##
## 这个数字我第一版写成了 3433.0（把 max|bz| 误看成 3400，实际 BRIDGES 首项是 -3500），
## 于是 z ∈ (3433, 3533] 这条带上桥面判定被整段跳过、单位会沉进河里。
## 是穷举比对把 858/297606 个不一致点全部指了出来 —— 这种漏判不崩溃、不报错，
## 只在特定坐标上发生，靠试玩几乎不可能稳定复现。
const BRIDGE_DECK_Z_MAX := 3533.0
const SIDE_ROAD_X_MAX := 1470.0


## 诊断计数器：统计每步真实调用/迭代次数。
##
## 存在的理由：我把 surface_height 的单次成本测到了 2.50× 加速（微基准 A/B），
## 但整帧 move_loop 毫无变化 —— 说明我按"2000 次/步"推算出的 4ms/步收益，
## 前提就是错的。**单次成本再快，乘数为零也是零**。所以必须先看清乘数。
##
## 计数本身每次约 20ns（成员整型自增），相对被计的工作可忽略。
var _terrain_calls:=0
var _trench_loop_units:=0
var _trench_loop_iters:=0
## move_loop 的内部分段累计耗时（微秒，累计值；除以 _sim_step_index 得每步）。
##
## 为什么用普通浮点累加而不是 _record_cost：后者每次都要读写一次 Dictionary，
## 而这里每步有 1266 个全频单位 × 5 个计时点 —— 那个开销自身就会把测量结果扭曲掉。
## 累计值不每步清零，基准脚本拿总数除步数即可。
var _mv_guard_us:=0.0
var _mv_speed_us:=0.0
var _mv_sep_us:=0.0
var _mv_clear_us:=0.0
var _mv_write_us:=0.0
## 武器阶段的两段拆分：原生扫描 vs GDScript 开火循环。
## 同 `_mv_*`：累计微秒，除以 _sim_step_index 得每步值。
var _wp_scan_us:=0.0
var _wp_fire_us:=0.0
var _wp_candidates:=0
## 被武器分频跳过的单位数累计（见 use_weapon_tier_gating）。
var _wp_gated:=0
## `_combat_step` 累计覆盖的单位数，用来换算"每个单位多少钱"。
var _combat_units:=0


func surface_height(x: float,z: float) -> float:
	_terrain_calls+=1
	if _tributary_bridge(x,z): return 40.0
	# 两次必要条件预筛，替掉原本 12 次循环迭代（7 座桥 + 5 条支路）。
	# 桥面循环只在 |z-bz| <= 33 时返回，蕴含 |z| <= 3433，超出即可整段跳过；
	# 支路循环只在 |x-rx| <= 20 时返回，蕴含 |x| <= 1470。
	# 两个循环都是无副作用的 AND 链，提前判必要条件不改变任何输入下的返回值 ——
	# 实测这一步把 surface_height 从 3.5µs/次降到 1µs 级（见 bench_geometry_calls.gd）。
	var ax:=absf(x)
	var az:=absf(z)
	if az<=BRIDGE_DECK_Z_MAX and ax<=2880.0:
		for bz in BRIDGES:
			if absf(z-bz)<=RIVER_DECK_HALF_Z and ax<=2880.0: return _road_surface(x,z,true,bz)
	if ax<=SIDE_ROAD_X_MAX and az<=1600.0:
		for rx in SIDE_ROADS:
			if absf(x-rx)<=20: return _road_surface(x,z,false,rx)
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
	# 381×291 ≈ 11 万格，每格都要查掩体、建筑、水面和两点坡度，是进场第二贵的一段。
	for z in navigation.region.size.y:
		for x in navigation.region.size.x:
			_refresh_cell(Vector2i(x, z))
		await _slice(float(z + 1), float(navigation.region.size.y), "导航网格")
	for u in squads:
		if u.kind in AIR_DOMAIN: continue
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
	var weight := 1.0 + grade * 2.0 + (0.8 if woods.has(c) else 0.0)
	# 桥面是窄走廊：让路径偏好桥心线，别一头扎到栏杆边上。偏到桥边不只是难看，
	# 接地采样会落到桥外取到河道高度，坦克会侧倾下沉（见 _ground_unit）。
	if deck:
		for bz in BRIDGES:
			if absf(p.y - bz) <= RIVER_DECK_HALF_Z:
				weight += absf(p.y - bz) / RIVER_DECK_HALF_Z * 3.0
				break
	navigation.set_point_weight_scale(c, weight)
	_cell_block[c.y * _block_stride + c.x] = code
	# 地形战术评分缓存的失效信号。_refresh_cell 是所有「掩体 / 可通行性」变化的
	# 唯一汇聚点（建筑坍塌、工事构筑与失效、自动掩体都最终走到这里），
	# 所以在这一处 ++ 就覆盖了全部变化源 —— terrain_tactics 因此可以放心地长期缓存。
	terrain_revision += 1


# 通行判定仍然只有 river_block 一处真相，这里只负责解释"为什么过不去"。
func _water_block_code(x: float, z: float) -> int:
	if not river_block(x, z): return BLOCK_NONE
	return BLOCK_TRIBUTARY if _tributary_water(x, z) else BLOCK_WATER


func _on_bridge_deck(x: float, z: float) -> bool:
	if absf(x - _river_x(z)) > RIVER_DECK_HALF_X: return false
	for bz in BRIDGES:
		if absf(z - bz) <= RIVER_DECK_HALF_Z: return true
	return false


# 单位所在桥面的中心 z；不在桥面返回 INF。
# 桥面是刚性平台，接地采样一旦落到桥外就会取到河道高度 —— 坦克会一边下沉一边侧倾，
# 看起来就像"贴着桥边要掉下去"。判定在桥面上之后统一按桥心线取高度。
func _deck_center_z(x: float, z: float) -> float:
	if not _on_bridge_deck(x, z): return INF
	for bz in BRIDGES:
		if absf(z - bz) <= RIVER_DECK_HALF_Z: return float(bz)
	return INF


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
	if u.kind in AIR_DOMAIN:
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
	# 战斗逻辑不因为 HUD 缺席而停摆。曾经 HUD 脚本的一处编译错误会让这里直接 return，
	# 现场表现是"进游戏后画面完全静止"，而日志里只有一行毫不相干的编译错误 ——
	# 排查成本极高。现在 HUD 的问题只影响 HUD 自己。
	var frame_stamp:=Time.get_ticks_usec()
	var stamp:=frame_stamp
	_lod_tick+=delta
	if _lod_tick>LOD_INTERVAL:
		_lod_tick=0
		_update_soldier_lod(true)
	elif _lod_cursor>0:
		# 上一趟还没扫完：继续分片，不等到下一个 LOD_INTERVAL。
		_update_soldier_lod(true)
	stamp=_record_cost("lod",stamp)
	# 弹道与粒子推进留在渲染帧：炮弹是高速可见物，跟着 30Hz 的模拟步走会出现肉眼可见的台阶。
	if not paused and outcome=="":
		fx.step(delta)
	stamp=_record_cost("effects",stamp)
	for i in range(_effects.size() - 1, -1, -1):
		_effects[i].ttl -= delta
		if _effects[i].ttl <= 0:
			_effects[i].node.queue_free()
			_effects.remove_at(i)
	if not paused and outcome == "":
		if _sim_decoupled():
			# 模拟/渲染解耦：重逻辑按固定频率推进，渲染帧只负责表现与相机。
			# 最多一步/帧，且用累积的真实时间步进 —— 见 SIM_MAX_DT 处的说明。
			_sim_accum += delta
			if _sim_accum >= SIM_DT:
				var step_dt:=minf(_sim_accum, SIM_MAX_DT)
				_sim_accum = 0.0
				stamp=_sim_tick(step_dt,stamp)
		else:
			stamp=_sim_tick(delta,stamp)
	stamp=_record_cost("objectives_ai",stamp)
	# 渲染插值：模拟 30Hz、渲染 120Hz 时，不插值的画面每 4 帧跳一次位置 ——
	# 这正是"卡顿感"的最后一个来源。见 _interp_active 处的完整说明。
	if not paused and outcome == "":
		_apply_render_interpolation(delta)
		stamp=_record_cost("interp",stamp)
	if not paused: _sync_soldier_transforms()
	# 表现层同步的耗时此前没有单独计时，于是"整帧减去各已知阶段"总差出十来毫秒，
	# 只能靠猜。这一项就是那笔差额的主要来源，先让它有个名字。
	stamp=_record_cost("view_sync",stamp)
	if hud != null:
		_hud_tick+=delta
		if _hud_tick>=HUD_INTERVAL or outcome!=_hud_outcome_seen:
			_hud_tick=0
			_hud_outcome_seen=outcome
			_update_hud()
			hud.queue_redraw()
	_record_cost("hud",stamp)
	# 整帧 `_process` 的总耗时。
	#
	# 此前只能把各分项加起来与整帧时间对比，于是"差额"究竟是**进程内未计时的工作**
	# 还是**引擎侧开销**永远分不清 —— 而这两者的优化手段完全不同（前者是代码问题，
	# 后者要么是渲染/物理配置，要么是场景节点数量）。加上这一项之后两者可以分开：
	#   frame_total − Σ(各分项)  = 战斗脚本里尚未计时的部分
	#   整帧时间 − frame_total   = 引擎侧（渲染提交、场景树、物理等）
	_record_cost("frame_total",frame_stamp)


## 是否走"固定步长 + 渲染解耦"路径。
## headless 训练（tests/ai_training.gd）按 `b._process(0.25)` 手工步进，且要求逐帧全量
## 确定性；一旦插进累加器，一次 0.25 秒的调用会被拆成若干 1/30 秒子步，训练结果直接漂移。
## 因此 headless 一律回退到改造前的逐帧全量路径。
func _sim_decoupled() -> bool:
	return sim_fixed_tick and not headless_simulation


## 分级模拟是否生效。与解耦绑死：手工步进的 headless 训练必须拿到逐帧全量行为，
## 否则训练结果会随"这条规则"漂移，而不是随 AI 参数漂移。
func _sim_lod_active() -> bool:
	return sim_lod_enabled and _sim_decoupled()


## 交战中的单位一律全频。把它们降频会让命中判定、压制衰减与补给出现肉眼可见的滞后，
## 而这类单位数量很少，全频的代价可以忽略。
func _sim_tier_pinned(u: Dictionary) -> bool:
	var target: int = int(u.get("target", -1))
	if target >= 0 and squads[target].alive: return true
	if int(u.get("building", -1)) >= 0: return true
	return elapsed - float(u.get("last_hit", -99.0)) < 3.0


## 给一个单位定模拟档位。距离由调用方（LOD 主趟）算好传进来，避免重复算。
## 玩家选中/亲自接管的单位永远全频 —— 玩家手指底下的东西不允许有延迟。
##
## 原生存储的档位**不在这里逐单位写入**：那是一趟 2532 次跨语言调用（约 3ms），
## 正是"逐单位回调反而更贵"的铁律反例。本函数只写进 _pending_tiers 缓冲，
## LOD 主趟收尾时由 _flush_sim_tiers 一次批量送进内核（store_set_tier_all）。
func _update_sim_tier(id: int, u: Dictionary, flat: float) -> void:
	if not _sim_lod_active():
		_sim_tier_counts["full"] += 1
		return
	var tier: int = SimTier.FULL
	if not (u.get("possessed", false) or _selection_lookup.has(id) or _sim_tier_pinned(u)):
		if flat > SIM_QUARTER_RANGE:
			tier = SimTier.SLEEP
		elif flat > SIM_HALF_RANGE:
			tier = SimTier.QUARTER
		elif flat > SIM_FULL_RANGE:
			tier = SimTier.HALF
	u.sim_tier = tier
	if _pending_tiers.size() > id: _pending_tiers[id] = tier
	_tier_updates += 1
	match tier:
		SimTier.HALF:
			_sim_tier_counts["half"] += 1
		SimTier.QUARTER:
			_sim_tier_counts["quarter"] += 1
		SimTier.SLEEP:
			_sim_tier_counts["sleep"] += 1
		_:
			_sim_tier_counts["full"] += 1


## 把当前模拟频率与档位分布推给诊断覆盖层。每 0.1 秒一次，不构成开销。
func _push_sim_stats() -> void:
	if PerformanceManager == null: return
	var decoupled := _sim_decoupled()
	PerformanceManager.set_sim_stats({
		"mode": "固定" if decoupled else "逐帧",
		"hz": SIM_HZ if decoupled else 0.0,
		"full": _sim_tier_counts["full"],
		"half": _sim_tier_counts["half"],
		"quarter": _sim_tier_counts["quarter"],
		"sleep": _sim_tier_counts["sleep"],
		"icons": _strategic_count,
	})


## 推进一个模拟步。dt 在解耦路径下恒为 SIM_DT，在回退路径下就是真实 delta。
##
## 这里装着整场仗的全部确定性逻辑：支援/班长 → 路线 → 移动 → 可见性 → 战斗 → 武器 → 情报 → 目标。
## 顺序与改造前的逐帧版本严格一致 —— 任何调序都会改变既有对局的胜负走向。
## 扫描量按 dt 表达，因此"每秒钟扫多少单位"与帧率无关，解耦前后是同一个工作量。
func _sim_tick(dt: float, stamp: int) -> int:
	_defer_visibility=true
	_visibility_new=0
	_step_support(dt)
	air_wing.step(dt)
	_leader_timer+=dt
	if _leader_timer>1.5:
		_leader_timer=0
		_update_leaders()
	stamp=_record_cost("support",stamp)
	elapsed += dt
	_drain_routes()
	stamp=_record_cost("routes",stamp)
	if _interp_active(): _interp_begin_step()
	_move_units(dt)
	if _interp_active(): _interp_end_step()
	stamp=_record_cost("movement_paths",stamp)
	_cache_clock+=dt
	if _cache_clock>=0.5:
		_cache_clock=0
		_spot_cache.clear()
		_sight_cache.clear()
	_drain_visibility()
	# 拆开"可见性排空"与"逐单位战斗推进"。
	#
	# 前者是射线 + 作业队列（决定敌人何时被发现，**不该**被分频）；后者是逐单位
	# 计时器衰减（与武器计时同理，可以按档位分批）。不拆开就只能得到"combat 很慢"。
	stamp=_record_cost("vis_drain",stamp)
	# Scan the whole force within one second, independently of rendering speed.
	var combat_count:=clampi(ceili(squads.size()*dt),40,256)
	_combat_units+=combat_count
	_combat_step(dt,_combat_cursor,combat_count)
	_combat_cursor=(_combat_cursor+combat_count)%squads.size()
	stamp=_record_cost("combat",stamp)
	_step_weapons(dt)
	# ^ 上面这段的拆解顺序：`vis_drain`（可见性排空）→ `combat`（逐单位战斗推进）。
	# 二者优化手段完全不同，不拆开只能得到"combat 很慢"这种没信息量的结论。
	stamp=_record_cost("weapons",stamp)
	var intel_count:=clampi(ceili(squads.size()*dt/0.4),32,128)
	_update_intelligence(_intel_cursor,intel_count)
	_intel_cursor=(_intel_cursor+intel_count)%squads.size()
	stamp=_record_cost("intelligence",stamp)
	_tick += dt
	if _tick >= 0.25:
		var slow_dt := minf(_tick, 0.4)
		_tick = 0.0
		_rebuild_unit_bins()
		_update_objectives(slow_dt)
		# 敌方 AI 模式：默认走与我方同级的战区指挥 AI（双方同构，只比参数）；
		# enemy_baseline_ai=true 时退回改造前的脚本化波次，作为训练里的原版基线对照组。
		if enemy_baseline_ai: _enemy_orders()
		_sweep_stalled_routes()
		# 这一段（重建空间索引 / 目标推进 / 停摆路线兜底）此前**没有计时**：
		# 它的耗时夹在 intelligence 的 stamp 与后面那次 `stamp=Time.get_ticks_usec()`
		# 之间，而后者把 stamp 覆盖掉了，于是这段开销在账上凭空消失。
		# 实测"暂停模拟 7.22ms、跑模拟 23.1ms"、但各阶段相加只能解释 17.1ms ——
		# 差的正是这一段的量级，所以必须让它有名字。
		stamp=_record_cost("slow_tick",stamp)
		var ai_stamp:=Time.get_ticks_usec()
		command_ai.step(slow_dt)
		# 两个实例必须顺序执行、绝不交错：order_regiment 会临时借用 battle.selected
		# 与 battle.order_mode 这条玩家管线，交错执行会让两边互相破坏对方的选择集。
		if not enemy_baseline_ai: command_ai_enemy.step(slow_dt)
		_record_cost("command_ai",ai_stamp)
		# 重设基准，指挥 AI 的耗时不再混进 objectives_ai。
		stamp=Time.get_ticks_usec()
	flush_reports()
	_sim_step_index += 1
	# 早期版本把它留到 _process 末尾才复位；现在在模拟步收尾就复位，
	# 使渲染帧的 LOD/HUD 走 _spot_cache 缓存（两条路径返回值相同，只是更省）。
	_defer_visibility=false
	return stamp

func _record_cost(label: String,start: int) -> int:
	var now:=Time.get_ticks_usec()
	var cost:=(now-start)/1000.0
	# 峰值说明"最坏的一帧有多坏"，累计和说明"平均每帧花多少"。两者缺一不可：
	# 只看峰值会把每 0.2 秒才跑一次的 HUD 当成头号瓶颈，它的均值其实很小。
	frame_costs[label]=maxf(float(frame_costs.get(label,0)),cost)
	frame_cost_sums[label]=float(frame_cost_sums.get(label,0.0))+cost
	return now


## 工事过滤缓存（说明见 _work_filters）。
var _trench_works: Array[Dictionary]=[]
var _fort_works: Array[Dictionary]=[]
var _field_works_dirty:=true


## field_works 的每个写入点都必须调它。缓存过期时铁丝网减速与工事掩护会**静默失效** ——
## 不报错、不崩溃，玩家只会发现"铁丝网不管用了"，这类退化最难查。
func _field_works_changed() -> void:
	_field_works_dirty=true


## 按用途把 field_works 拆成两个真候选列表。
##
## 动机：move_loop 的每个非轻量移动单位都要遍历**全部** field_works（上限 24~48 个），
## 只为判断"脚下 45 米内有没有铁丝网/拒马"；cover_at 又要用同样的方式判断
## "65 米内有没有工事"。1500 个移动单位 × 30 个工事 ≈ 每步 45000 次迭代，
## 每次都是一遍 Dictionary 取值加一次 `in TRENCH_KINDS` 的数组线性搜索。
##
## 过滤**不改变判定结果**：非铁丝网工事永远不可能满足 `kind in TRENCH_KINDS`，
## 所以枚举真候选与枚举全部工事得到的匹配集合完全相同，且相对顺序不变 ——
## 因此命中多次时 `speed*=0.25` 的相乘次数也相同。
## 这只是把"每单位 × 全部工事"降成"每单位 × 真候选"。
##
## 重建只在 field_works 变更后进行；干净时本函数只花一次布尔判断。
func _work_filters() -> void:
	if not _field_works_dirty: return
	_field_works_dirty=false
	_trench_works.clear()
	_fort_works.clear()
	for work in field_works:
		var kind: String=work.kind
		if kind in TRENCH_KINDS: _trench_works.append(work)
		if kind in FORT_KINDS: _fort_works.append(work)


func _move_units(delta: float) -> void:
	# 工事过滤缓存每步只重建一次（脏了才重建），供本函数与 cover_at 共用。
	_work_filters()
	# 拆两段计时：rebuild_traffic 是"全量重建空间索引"，move_loop 是"逐单位几何推进"。
	# 两者的优化手段完全不同（前者是分配与字典 churn，后者是每单位的采样与查询），
	# 不拆开就只能得到"移动很慢"这种没有信息量的结论。
	var traffic_stamp:=Time.get_ticks_usec()
	# 空间索引按固定间隔重建。回退路径（headless 训练 / 手工步进验收）保持逐步重建，
	# 否则那些既有的行为基线会随这次优化一起漂移。
	if not _sim_decoupled() or _sim_step_index % TRAFFIC_REBUILD_INTERVAL == 0:
		tactics.rebuild_traffic(delta)
	else:
		tactics.advance_traffic(delta)
	_record_cost("traffic",traffic_stamp)
	var loop_stamp:=Time.get_ticks_usec()
	# 每趟只判一次开关，别放进 2500 次循环里。
	var lod_active:=_sim_lod_active()
	# 原生移动扫描内核独占整段循环（tier 门控 / 守卫扫描 / 到站 / 队列 / 轻量档积分
	# 全部在 C++ 里），只有全频单位逐单位回到 GDScript。探测失败自动整体回退，
	# 游戏照常能玩，最多是慢一些 —— 理由同武器内核。
	# 直升机例外：内核的 flight 分类只认 attack_plane（perf_kernels.cpp 硬编码），
	# 有直升机在场时走脚本实现（卡组上限 3 架，代价可忽略）。
	if use_native_move and _move_kernel_ready() and helicopter_count == 0:
		_move_units_native(delta,lod_active)
	else:
		_move_units_script(delta,lod_active)
	_record_cost("move_loop",loop_stamp)


## 参考实现：改造前的逐单位 GDScript 循环，原样保留。
##
## 两个存在理由：一是没编出扩展的机器上的回退路径；二是等价验证
## （tests/verify_move_kernel.gd）的参考侧 —— 两侧在 headless 全量路径下
## 必须逐位一致，这段代码就是"一致"的定义。
func _move_units_script(delta: float,lod_active: bool) -> void:
	# 本步真正移动过的单位 id，供 _sync_soldier_transforms 增量遍历。
	#
	# 原实现每渲染帧扫全部 2532 个单位，只为找出"移动中的 impostor 步兵"（实测 1.59ms/帧）。
	# 位置只在模拟步里变，所以只需要一张"本步动过谁"的表。
	#
	# 改用下标循环的理由：单位字典**没有 id 字段**，id 就是数组下标
	# （见 squads.append 处的 `var id := squads.size()`），而表现层同步必须拿到 id。
	# 原先的 `for u: Dictionary in squads` 拿不到，这正是这张表一直没做出来的原因。
	_moved_ids.clear()
	for id in squads.size():
		var u: Dictionary=squads[id]
		if not u.alive or u.get("possessed",false): continue
		# 分级模拟：远处的单位只在自己那一趟"发车"，dt 按 divisor 放大补回位移，
		# 所以平均速度、到达时间都与全频一致，差别只在位置刷新的批次。
		var divisor: int = 1
		if lod_active:
			divisor = int(SIM_TIER_DIVISOR.get(int(u.get("sim_tier",0)), 1))
		if divisor > 1 and _sim_step_index % divisor != 0:
			continue
		var udt := delta * float(divisor)
		var kind: String=u.kind
		if kind=="attack_plane":
			Flight.autopilot(self,u,udt)
			continue
		if kind=="helicopter":
			Flight.helicopter(self,u,udt)
			continue
		u.moved=false
		# node 延后到真正用到它的地方再取：它只在移动块里被读写，
		# 而"已到达/驻扎"的单位（约占全频单位的一半）走完前导就 continue 了。
		var waypoint: int=u.waypoint
		var path: PackedVector3Array=u.path
		# 不再无条件把 u.model 取出来。`detailed_ready` 对步兵恒为假
		# （squads.append 里写的是 `not kind in Models.INFANTRY`），所以
		# `detailed_ready and u.model.visible` 对全部步兵短路、根本不读 model；
		# 原来那行 `var model:=u.model` 却是每个单位都读一次。车辆/飞机/工事
		# （detailed_ready 恒真）的读取次数不变。model 改到真正用到的地方再取。
		var detailed: bool=u.detailed_ready and u.model.visible
		var defense: float=maxf(0,float(u.get("defend_pause",0))-udt)
		u.defend_pause=defense
		if waypoint>=path.size() and u.queue.is_empty() and not detailed:
			if u.state in ARRIVED_STATES: u.state="已到达"
			if u.get("ai_retreat",false): u.resting=true; u.hold=true; u.state="撤退休整"
			continue
		# 把两次 Dictionary 读取（queue / pending_route）挪到廉价的本地下标比较之后：
		# 仍在路上的单位（waypoint<path.size()）两次都短路，不再查这两个键。
		# 原来 `u.has("pending_route")` 排在最前，等于给每个在途单位白付一次哈希。
		if waypoint>=path.size() and not u.queue.is_empty() and not u.has("pending_route"):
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
		var node: Node3D=u.node
		var p: Vector3=node.position
		# 分段计时：move_loop 是最大单项，而它的内部构成我每次凭估算都错，
		# 所以先让耗时归位再决定动哪里。
		var mv_t:=Time.get_ticks_usec()
		# 显式 bool 标注：右值里混着 Variant（u.hold / _can_engage 的返回），
		# 用 `:=` 会因无法推断类型而在**解析期**整体失败 —— 现场表现是场景压根建不起来。
		var guard_ok: bool=not u.hold and defense<=0 and waypoint<path.size() and (u.march or not _can_engage(u)) and not (u.bombard and _flat_distance(p,u.fire_position)<=weapon_range(u))
		_mv_guard_us+=float(Time.get_ticks_usec()-mv_t)
		if guard_ok:
			var diff: Vector3=path[waypoint]-p
			diff.y=0
			var distance:=diff.length()
			if distance<3:
				u.waypoint=waypoint+1
			else:
				# 远景轻量推进：非全频档的单位只做直线积分，跳过分离力求解、多点贴地与
				# 通行性查询 —— 这是每个单位最贵的三项。它们在屏幕上只有几个像素，
				# 姿态与拥堵玩家无从分辨；一旦贴近镜头就会自动回到全频、恢复完整解算。
				var lite:=lod_active and divisor>1
				mv_t=Time.get_ticks_usec()
				var speed: float=SPECS[kind].speed
				speed*=float(u.get("formation_pace",1.0))
				if not lite:
					if not infantry and u.get("fuel",100.0)<=0: speed*=0.2
					var stance: String=u.stance
					if stance=="prone": speed*=0.3
					elif stance=="crouch": speed*=0.6
					if woods.has(cell_at(p)): speed*=0.8 if infantry else 0.55
					# 只遍历真候选（见 _work_filters）：非铁丝网工事不可能满足
					# `kind in TRENCH_KINDS`，所以匹配集合与相对顺序都不变。
					# 先用轴向差做必要条件预筛，命中率极低时就省掉 _flat_distance 的调用与开方。
					_trench_loop_units+=1
					for work in _trench_works:
						_trench_loop_iters+=1
						var wpos: Vector3=work.pos
						if absf(p.x-wpos.x)>=45.0: continue
						if absf(p.z-wpos.z)>=45.0: continue
						if _flat_distance(p,wpos)<45: speed*=0.25
				_mv_speed_us+=float(Time.get_ticks_usec()-mv_t)
				var heading:=diff/distance
				var travel:=minf(speed*(1.0-float(u.suppression)*0.45)*udt,minf(distance,16))
				var next:=p+heading*travel
				if not lite:
					mv_t=Time.get_ticks_usec()
					next=tactics.separated_step(u,next,heading,travel)
					_mv_sep_us+=float(Time.get_ticks_usec()-mv_t)
				travel=_flat_distance(p,next)
				if travel<0.01: continue
				if not lite:
					mv_t=Time.get_ticks_usec()
					var blocked: bool=physical_cover.blocks(next,4 if infantry else 18)
					_mv_clear_us+=float(Time.get_ticks_usec()-mv_t)
					if blocked:
						if not u.has("pending_route"): _request_route(u,path[-1])
						continue
				if not infantry: u.fuel=maxf(0,float(u.get("fuel",100.0))-travel*0.0005)
				mv_t=Time.get_ticks_usec()
				tactics.commit_step(u,next)
				u.heading=heading
				u.moved=true
				_view_dirty=true
				_moved_ids.append(id)
				if infantry:
					next.y=surface_height(next.x,next.z)
					# 插值开启时节点位置由渲染帧摆，模拟步只写权威目标。
					if _interp_active(): _move_targets[id]=next
					else: node.position=next
					node.rotation.y=lerp_angle(node.rotation.y,atan2(-heading.z,heading.x),minf(1,udt*8))
				else:
					node.position=next
					if lite:
						# 单点贴地足够：远景看不出俯仰与侧倾。
						node.position.y=surface_height(node.position.x,node.position.z)
					else:
						_ground_unit(u,udt)
				_mv_write_us+=float(Time.get_ticks_usec()-mv_t)
		if kind in TANK_KINDS:
			var gun: Node3D=u.model.get_node("TankRig/Turret/GunPitch")
			gun.position.x=move_toward(gun.position.x,14,udt*12)
		if infantry and detailed: u.model.animate_unit(u,udt)
		if u.waypoint>=u.path.size():
			if u.state in ARRIVED_STATES: u.state="已到达"
			if u.get("ai_retreat",false): u.resting=true; u.hold=true; u.state="撤退休整"


## 原生路径：move_scan 独占整段循环，这里只做四类收尾。
##
## 顺序刻意安排为 飞机 → 队列 → 轻量档提交 → 全频段：轻量档的 commit_step 必须先于
## 全频段的 separated_step，后者依赖 positions 里的最新位置。与参考实现相比，这是
## **有意的批次差异**：轻量档（分离力跳过档）的提交从"逐单位交错"变成"整批先行"，
## 只影响同一模拟步内全频单位看到的邻居位置新鲜度，且仅当分级模拟开启时存在。
## LOD 关闭时没有轻量档，原生与参考路径逐位一致（verify_move_kernel.gd 的验收项）。
func _move_units_native(delta: float,lod_active: bool) -> void:
	# 每步重建速度表：SPECS 可能被升级系统改动，几十个键的重建代价可忽略。
	# 字符串常量（含中文状态串）从 GDScript 传入，C++ 源码保持 ASCII。
	var speeds: Dictionary={}
	for kind in SPECS:
		speeds[kind]=float(SPECS[kind].speed)
	var res: Dictionary=_weapon_kernel.call("move_scan",squads,delta,_sim_step_index,
		_tier_divisors_packed(),lod_active,speeds,_infantry_kinds(),_tank_kinds(),_move_strings)
	_moved_ids.clear()
	# 1) 飞机：autopilot 需要整支车队的状态与场景树，留在 GDScript。
	for id in res.flight:
		var u: Dictionary=squads[id]
		Flight.autopilot(self,u,delta*float(int(SIM_TIER_DIVISOR.get(int(u.get("sim_tier",0)),1))))
	# 2) 队列弹出：会改数组并请求寻路，与参考实现逐行相同。
	for id in res.queue:
		var u: Dictionary=squads[id]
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
	# 3) 轻量档：贴地 + 写节点。位置与朝向由内核积分，这里只补 y 与表现。
	var lite: PackedInt32Array=res.lite
	var lite_xz: PackedFloat32Array=res.lite_xz
	var lite_h: PackedFloat32Array=res.lite_h
	var lite_udt: PackedFloat64Array=res.lite_udt
	var lite_inf: PackedByteArray=res.lite_inf
	var lite_tank: PackedByteArray=res.lite_tank
	for i in lite.size():
		var id: int=lite[i]
		var u: Dictionary=squads[id]
		var next:=Vector3(lite_xz[i*2],0.0,lite_xz[i*2+1])
		tactics.commit_step(u,next)
		next.y=surface_height(next.x,next.z)
		var node: Node3D=u.node
		if lite_inf[i]==1:
			var udt: float=float(lite_udt[i])
			var heading:=Vector3(lite_h[i*2],0.0,lite_h[i*2+1])
			node.rotation.y=lerp_angle(node.rotation.y,atan2(-heading.z,heading.x),minf(1,udt*8))
			# 插值开启时节点位置由渲染帧摆，模拟步只写权威目标。
			if _interp_active(): _move_targets[id]=next
			else: node.position=next
		elif not _interp_active():
			node.position=next
		if lite_tank[i]==1:
			var gun: Node3D=u.model.get_node("TankRig/Turret/GunPitch")
			gun.position.x=move_toward(gun.position.x,14,float(lite_udt[i])*12)
		_moved_ids.append(id)
		_view_dirty=true
	# 3b) 轻量档到站未移动的坦克：参考实现里它们会落到炮塔回位代码，内核只登记不写节点。
	for i in int(res.lite_stop.size()):
		var u: Dictionary=squads[int(res.lite_stop[i])]
		var gun: Node3D=u.model.get_node("TankRig/Turret/GunPitch")
		gun.position.x=move_toward(gun.position.x,14,float(res.lite_stop_udt[i])*12)
	# 4) 全频段：逐单位回 GDScript（guard 里的 _can_engage/LOS 无法批量）。
	var full: PackedInt32Array=res.full
	var full_udt: PackedFloat64Array=res.full_udt
	for i in full.size():
		_move_full_unit(full[i],squads[full[i]],float(full_udt[i]))


## 全频单位在 GDScript 里的那一半：guard 表达式（_can_engage / LOS 缓存）、
## 分离力、掩体阻挡与四点贴地。u.moved 与 defend_pause 已由内核写好，
## 所以这里不再重写 moved=false —— 与参考实现的可观察字典状态保持一致。
func _move_full_unit(id: int,u: Dictionary,udt: float) -> void:
	var kind: String=u.kind
	var infantry: bool=kind in Models.INFANTRY
	var mv_t:=Time.get_ticks_usec()
	# 显式 bool 标注：右值里混着 Variant（u.hold / _can_engage 的返回），
	# 用 `:=` 会因无法推断类型而在**解析期**整体失败 —— 现场表现是场景压根建不起来。
	var guard_ok: bool=not u.hold and float(u.get("defend_pause",0))<=0 and u.waypoint<u.path.size() and (u.march or not _can_engage(u)) and not (u.bombard and _flat_distance(u.node.position,u.fire_position)<=weapon_range(u))
	_mv_guard_us+=float(Time.get_ticks_usec()-mv_t)
	if guard_ok:
		var node: Node3D=u.node
		var p: Vector3=node.position
		var diff: Vector3=u.path[u.waypoint]-p
		diff.y=0
		var distance:=diff.length()
		if distance<3:
			u.waypoint=u.waypoint+1
		else:
			mv_t=Time.get_ticks_usec()
			var speed: float=SPECS[kind].speed
			speed*=float(u.get("formation_pace",1.0))
			if not infantry and u.get("fuel",100.0)<=0: speed*=0.2
			var stance: String=u.stance
			if stance=="prone": speed*=0.3
			elif stance=="crouch": speed*=0.6
			if woods.has(cell_at(p)): speed*=0.8 if infantry else 0.55
			# 只遍历真候选（见 _work_filters）：非铁丝网工事不可能满足
			# `kind in TRENCH_KINDS`，所以匹配集合与相对顺序都不变。
			_trench_loop_units+=1
			for work in _trench_works:
				_trench_loop_iters+=1
				var wpos: Vector3=work.pos
				if absf(p.x-wpos.x)>=45.0: continue
				if absf(p.z-wpos.z)>=45.0: continue
				if _flat_distance(p,wpos)<45: speed*=0.25
			_mv_speed_us+=float(Time.get_ticks_usec()-mv_t)
			var heading:=diff/distance
			var travel:=minf(speed*(1.0-float(u.suppression)*0.45)*udt,minf(distance,16))
			var next:=p+heading*travel
			mv_t=Time.get_ticks_usec()
			next=tactics.separated_step(u,next,heading,travel)
			_mv_sep_us+=float(Time.get_ticks_usec()-mv_t)
			travel=_flat_distance(p,next)
			if travel<0.01: return
			mv_t=Time.get_ticks_usec()
			var blocked: bool=physical_cover.blocks(next,4 if infantry else 18)
			_mv_clear_us+=float(Time.get_ticks_usec()-mv_t)
			if blocked:
				if not u.has("pending_route"): _request_route(u,u.path[-1])
				return
			if not infantry: u.fuel=maxf(0,float(u.get("fuel",100.0))-travel*0.0005)
			mv_t=Time.get_ticks_usec()
			tactics.commit_step(u,next)
			u.heading=heading
			u.moved=true
			_view_dirty=true
			_moved_ids.append(id)
			if infantry:
				next.y=surface_height(next.x,next.z)
				# 插值开启时节点位置由渲染帧摆，模拟步只写权威目标。
				if _interp_active(): _move_targets[id]=next
				else: node.position=next
				node.rotation.y=lerp_angle(node.rotation.y,atan2(-heading.z,heading.x),minf(1,udt*8))
			else:
				node.position=next
				_ground_unit(u,udt)
			_mv_write_us+=float(Time.get_ticks_usec()-mv_t)
	if kind in TANK_KINDS:
		var gun: Node3D=u.model.get_node("TankRig/Turret/GunPitch")
		gun.position.x=move_toward(gun.position.x,14,udt*12)
	# 步兵的 detailed_ready 恒为假（squads.append 处写死），这行在参考实现里
	# 从不生效；保留同一短路顺序只为不改变语义。
	if infantry and u.detailed_ready and u.model.visible: u.model.animate_unit(u,udt)
	if u.waypoint>=u.path.size():
		if u.state in ARRIVED_STATES: u.state="已到达"
		if u.get("ai_retreat",false): u.resting=true; u.hold=true; u.state="撤退休整"

func _ground_unit(u: Dictionary,delta: float) -> void:
	if u.kind in AIR_DOMAIN: return
	var node: Node3D=u.node
	var forward: Vector3=u.heading
	forward.y=0
	forward=forward.normalized()
	if forward.length_squared()<0.1: forward=Vector3.RIGHT
	# 桥面上不做四点拟合：桥是刚性平台，采样点落到桥外只会得到河道高度，
	# 于是坦克在桥边又下沉又侧倾。桥面上一律水平、按桥心线取高度。
	var deck:=_deck_center_z(node.position.x,node.position.z)
	if is_finite(deck):
		node.position.y=surface_height(node.position.x,deck)+0.3
		node.basis=Basis(Vector3.UP,atan2(-forward.z,forward.x))
		return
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
	# 只遍历真候选（见 _work_filters）：非工事类 field_works 不可能满足
	# `kind in FORT_KINDS`，匹配集合不变；且这里取的是 maxf，与顺序无关。
	_work_filters()
	for work in _fort_works:
		var wpos: Vector3=work.pos
		if absf(p.x-wpos.x)>=65.0: continue
		if absf(p.z-wpos.z)>=65.0: continue
		if _flat_distance(p,wpos)<65: protection=maxf(protection,0.65 if work.kind=="bunker" else 0.45)
	return protection


func line_of_sight(a: Vector3,b: Vector3) -> bool:
	var key:=hash([a.snapped(Vector3.ONE*12),b.snapped(Vector3.ONE*12)])
	if _sight_cache.has(key): return _sight_cache[key]
	var clear:=_trace_sight(a,b)
	if clear and not smoke_screens.is_empty():
		clear=not _smoke_blocks(a,b)
	_sight_cache[key]=clear
	return clear


## 2D 线段-圆相交（烟幕按垂直圆柱处理，高度全程遮挡）。
func _smoke_blocks(a: Vector3,b: Vector3) -> bool:
	var ax:=Vector2(a.x,a.z)
	var bx:=Vector2(b.x,b.z)
	var ab:=bx-ax
	var ab2:=ab.length_squared()
	for s in smoke_screens:
		var c:=Vector2(float(s.pos.x),float(s.pos.z))
		var r2:=float(s.radius)*float(s.radius)
		if ab2<=0.0001:
			if (ax-c).length_squared()<=r2: return true
			continue
		var f:=ax-c
		var bb:=2.0*f.dot(ab)
		var cc:=f.dot(f)-r2
		var disc:=bb*bb-4.0*ab2*cc
		if disc<0.0: continue
		var sq:=sqrt(disc)
		var t1:=(-bb-sq)/(2.0*ab2)
		var t2:=(-bb+sq)/(2.0*ab2)
		if (t1>=0.0 and t1<=1.0) or (t2>=0.0 and t2<=1.0) or (t1<0.0 and t2>1.0):
			return true
	return false


func _trace_sight(a: Vector3,b: Vector3) -> bool:
	var start:=a+Vector3.UP*16
	var end:=b+Vector3.UP*16
	var span:=start.distance_to(end)
	# 低成本地形高度预判：整段连线低于自然地表则直接判遮挡，
	# 挡掉绝大多数被山丘/河槽遮住的视线，避免为它们白付昂贵的物理射线。
	var steps:=maxi(2,int(span/48.0))
	for i in range(1,steps):
		var p:=start.lerp(end,float(i)/steps)
		if _natural_surface(p.x,p.z)>p.y+3: return false
	# 地形预判通过后，用物理射线检测建筑与工事掩体（近距离同样保真）。
	return physical_cover.trace(start,end).is_empty()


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
	# 高地命中加成，与 help_dialog 里早已宣称的「高地 +15%」对齐（此前只有视野加成，
	# 命中率这一侧一直没实现，属于文档与实现不一致）。用攻防高差归一化，±30 米到顶/到底，
	# 所以它是对称的：站高处打低处 +15%，反过来 -15%。
	var relief:=clampf((surface_height(attacker.node.position.x,attacker.node.position.z)
		-surface_height(defender.node.position.x,defender.node.position.z))/30.0,-1.0,1.0)
	chance*=1.0+0.15*relief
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
	if not _defer_visibility:
		if _spot_cache.has(key): return _spot_cache[key]
		var direct:=_check_spotted(target,allied)
		_spot_cache[key]=direct
		_live_visibility[key]={"seen":direct,"time":elapsed}
		return direct
	var entry: Dictionary=_live_visibility.get(key,{"seen":false,"time":-100.0})
	# 已经在保鲜期内确认过的目标直接返回：它在队列里排不排得上都不该变。
	if bool(entry.seen) and elapsed-float(entry.time)<=VISIBILITY_FRESH: return true
	# 过载退化：队列满了或这一帧的新任务已经排够，就当场同步判定。
	# 旧版只会继续往队列里塞，塞进去的任务排到 0.8 秒就被丢弃判"没看见"，
	# 于是目标永远进不了可见集 —— 实测 600 米内 72 个敌人有 54 个看不见。
	var overloaded: bool = _visibility_jobs.size()>=VISIBILITY_QUEUE_LIMIT or _visibility_new>=VISIBILITY_NEW_PER_FRAME
	if overloaded:
		var seen_title:=_check_spotted(target,allied)
		_live_visibility[key]={"seen":seen_title,"time":elapsed}
		return seen_title
	if elapsed-float(entry.time)>(0.35 if bool(entry.seen) else 1.0) and not _visibility_pending.has(key):
		_visibility_pending[key]=true
		_visibility_new+=1
		_visibility_jobs.append({"key":key,"target":target,"side":allied,"candidates":_near_units(target.node.position,MAX_SIGHT,1 if allied else 0),"cursor":0,"started":elapsed,"sorted":false})
	return bool(entry.seen) and elapsed-float(entry.time)<=VISIBILITY_FRESH

func _drain_visibility() -> void:
	var deadline:=Time.get_ticks_usec()+visibility_budget_usec
	while not _visibility_jobs.is_empty() and Time.get_ticks_usec()<deadline:
		var job: Dictionary=_visibility_jobs.pop_front()
		var target: Dictionary=job.target
		# Obsolete work must not reveal an old position after the target moved away.
		# 但过期也不能判"没看见"：旧版在这里写 seen=false，任务一到期就被丢弃，
		# 于是被饿死的目标永久不可见（实测 25909 次过期，600 米内 75% 的敌人看不见）。
		# 现在只解除"在办"标记让它可以重排，上一次的结论原样保留到自然过期。
		if elapsed-job.started>VISIBILITY_JOB_TTL:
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
			# 每个 job 的观察者从 16 截到 8：候选越少任务越可能在一次 drain 内跑完，
			# 也就越不容易积压。近的优先，够用就行。
			if nearby.size()>8: nearby.resize(8)
			job.candidates=nearby
			job.sorted=true
		var seen: bool=target.alive and job.side and obj_watch>=0 and objectives[obj_watch].owner and _flat_distance(target.node.position,objectives[obj_watch].pos)<900
		if not seen and target.alive:
			for id in _near_units(target.node.position, CLOSE_SIGHT, 1 if job.side else 0):
				if squads[id].alive:
					seen=true
					break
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
	if allied and obj_watch>=0 and objectives[obj_watch].owner and _flat_distance(target.node.position,objectives[obj_watch].pos)<900: return true
	var side:=1 if allied else 0
	# 近处免检：这个距离上"看不见"是不可能的，而且这一条不做射线、不排队，
	# 所以无论异步可见性队列多堵，贴脸的敌人都一定看得见。
	for id in _near_units(target.node.position, CLOSE_SIGHT, side):
		var close: Dictionary=squads[id]
		if close.alive and close.allied==allied: return true
	for id in _near_units(target.node.position,MAX_SIGHT,side):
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
		# 敌方实例必须吃同一趟车：它自己的团级战力（hp_sum / loss_ratio）全靠这里累加。
		# 漏掉它，敌方的 loss_ratio 就永远停在假值上 —— 于是它永远不会因为"打残了"
		# 而后撤休整，只会硬拼到死。实测在每一种配置下敌方伤亡都比我方高约 30%，
		# 根因就是这一行：那不是 AI 弱，是它的战力统计根本没接上。
		if not enemy_baseline_ai: command_ai_enemy.accumulate(u)
		if u.allied: _wounded_drift(u)
		if u.get("possessed",false): continue
		if u.kind in LOGISTICS:
			_service_unit(u,index%squads.size())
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
				# 防空优先对空（断箭式）：同等距离先打天上的一半程（0.25×计分），
				# 步枪机枪本来就打不着空中目标（armor_factor 对空规则），无需在此过滤。
				var score:=distance*0.25 if u.kind=="aa" and Ammo.is_air(str(enemy.kind)) else distance
				if score<nearest and _can_fire_at(u,enemy):
					best=id
					nearest=score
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


## 原生武器内核（GDExtension）。开关可关：等价验证脚本靠它比对"原生 / 参考"两条路径。
var use_native_weapons := true
var _weapon_kernel: Object = null
var _weapon_kernel_probed := false
## 原生单位存储（SoA）开关。与武器内核**共用**同一个 PerfKernels 实例：存储就住在那里。
##
## **为什么需要它**：`tests/measure_soa_sync.gd` 实测，原生读 22 个热点字段要 7.86ms/步，
## 而整个模拟步是 26.48ms —— 即"每步把字典同步进原生"的代价本身就吃掉大半收益。
## 所以存储不能做成"影子"，必须是**权威**：所有写入同时写原生与字典（字典退化为
## 给成千上万处既有读取方用的镜像），逐单位的字段访问才真正从字典哈希上消失。
##
## 只迁移**写入点收敛**的字段：`alive`(1 处) / `possessed`(2 处) / `cooldown` /
## `reload_remaining` / `ammo` / `reserve`（Weapons 内部 + 4 个事件点）。
## 其余留在字典里：`resting` 有 12 个写入点；`moved` / `defend_pause` / `sim_tier`
## 在热循环里逐单位写，走原生调用比省下的更贵（这条已被实测证过，−15%）。
var use_native_store := true
## 存储已同步的单位数。与 `squads.size()` 不等时（增援、重开局）自动重建。
var _store_synced_count := -1
## 把移动端已有的**分级模拟**扩展到武器计时：远处单位只在自己那一趟推进冷却与装填。
##
## 依据：解耦之后，武器扫描**每步都要过全部 2532 个单位**，其中 1266 个是 sleep 档 ——
## 它们几乎从不开火，却每一步都被读一遍守卫字段。移动端早就用 `SIM_TIER_DIVISOR` 解决了
## 同一件事（跳过的步用 divisor 倍的 dt 补回，平均速度不变），这里只是把它搬到武器上：
## **平均冷却/装填速率不变，差别只在刷新批次。**
##
## 安全前提是已有的 `_sim_tier_pinned`：有活目标、有建筑目标、或 3 秒内中弹的单位
## **一律钉在全频**，所以真正在交火的单位不会被降频。远处发呆的单位才是受影响的集合。
##
## 与 headless 训练绑死：`_sim_lod_active()` 为假（headless/手工步进）时完全不启用，
## 训练基线不会漂移。
var use_weapon_tier_gating := true
## SimTier 枚举顺序 → divisor 的缓存，供原生按 tier 下标取值。
var _tier_divisors_cache := PackedInt32Array()
## 把分频同样用于**按游标分片**的两趟扫描：`_combat_step` 与 `_update_intelligence`。
##
## 依据（实测，见 CPU_BENCH 的 vis_drain / combat 拆分）：这两趟每步只扫 132 / 128 个单位，
## 却分别要 2.8ms / 1.8ms 每帧 —— 摊到每个单位约 26~37µs，成本几乎全在**视线射线**
## （`_can_engage`、`_spotted`）上，而不是逐单位计时器。
##
## 为什么可以分频：判据与移动端/武器端完全一致 —— `_sim_tier_pinned` 已经把"有活目标 /
## 有建筑目标 / 3 秒内中弹"的单位钉在全频，所以被跳过的只会是**离镜头远且没在交战**的单位。
## 它们晚几趟才做一次索敌判定，玩家在屏幕上无从分辨。
##
## 天然契合之处：`_combat_step` 的 dt 本来就写成 `elapsed - u.combat_time`，
## 所以跳过的趟数会被**自动精确补回**，不需要像移动端那样另做 divisor 倍 dt 补偿。
##
## 与 headless 绑死：`_sim_lod_active()` 为假时不启用，训练基线不漂移。
var use_scan_tier_gating := true
## 被上述分频跳过的单位数累计（诊断 + 验证；回退路径必须恒为 0）。
var _scan_gated:=0


## 该单位这一步是否应跳过"可分批"的扫描工作（交战判定 / 情报可见性）。
##
## 单独一个入口而不是在每处内联，是为了让两趟扫描的分频判据**永远同一套** ——
## 这类规则最怕的就是两处慢慢长歪，而表现只是"某些单位偶尔反应慢一点"，很难发现。
func _tier_skips(u: Dictionary) -> bool:
	if not use_scan_tier_gating or not _sim_lod_active(): return false
	var divisor := int(SIM_TIER_DIVISOR.get(int(u.get("sim_tier",0)), 1))
	if divisor > 1 and _sim_step_index % divisor != 0:
		_scan_gated+=1
		return true
	return false
## 兵种 → 弹匣容量。Weapons.tick 结束装填时只需要这一个值（profile 的其余字段只有
## consume 用得到，而 consume 留在 GDScript）。
var _weapon_capacity := {}
var _logistics_packed := PackedStringArray()
var _indirect_packed := PackedStringArray()
## 兵种 → 是否步兵的哈希查找表。
##
## 原来热循环里写的是 `u.kind not in Models.INFANTRY`，而 Array 的 `in` 是**线性遍历**，
## 每单位都要做一遍约十次字符串比较。`_sync_soldier_transforms` 每渲染帧扫 2532 个单位，
## 光这一句就是两万多次字符串比较 —— 那是整帧里最大的一笔未计时开销。
## 换成字典查找后每次只要一次哈希。
var _infantry_lookup := {}
## 「自上次表现层同步以来有单位移动过」标记。
##
## `_sync_soldier_transforms` 每渲染帧要扫 2532 个单位，只为找出「移动中的 impostor 步兵」。
## 但单位位置只在模拟步里变 —— 解耦之后，渲染帧比模拟步多（60 帧 / 30 步），那些没有模拟步
## 的帧把同样的变换重写一遍纯属白做：写完的 MultiMesh 变换本来就没失效，真值也没变。
##
## 凡是会改 `u.moved` 的地方都必须置位：主移动循环、玩家接管驱动（unit_possession_3d）。
## 初值为 true，保证第一帧一定同步一次。
var _view_dirty := true
## 本模拟步真正移动过的单位 id。
##
## `_sync_soldier_transforms` 原实现每渲染帧扫全部 2532 个单位，只为找出"移动中的
## impostor 步兵"，实测 1.59ms/帧。位置只在模拟步里变，所以只要一张"本步动过谁"的表。
##
## 必须覆盖 `u.moved` 的全部写入点，否则会漏掉表现层同步（单位会卡在 impostor 不更新）：
##   1. 主移动循环（本函数所在场景的 _move_units）—— 会 append 进来；
##   2. unit_possession_3d.gd 的玩家接管驱动 —— 通过 _mark_view_moved() 追加；
##   3. aircraft_controller.gd 的飞机 —— 不需要，飞机不是步兵，会在兵种判定处被挡掉。
var _moved_ids := PackedInt32Array()
## 玩家接管单位的 id，用单值而不是往 _moved_ids 里 push。
##
## 原因是时序：接管驱动写在子节点的 _process 里，运行时机在
## `_sync_soldier_transforms` **之后**、下一次模拟步 **之前**；
## 而模拟步开头会对 _moved_ids 做 clear()。混进同一张表的条目会在被消费之前
## 就被清掉，表现为"被接管的单位 impostor 不跟随"。
## 同时只可能有一个被管制的单位，所以单值就够。
var _possession_moved_id := -1


## 渲染插值（render interpolation）。
##
## 模拟/渲染解耦之后还有最后一层台阶：模拟 30Hz、渲染 120Hz 时，若渲染帧直接
## 读模拟位置，画面每 4 帧才更新一次 —— 高帧率下这种"跳格"反而比 60fps 时更显眼，
## 它就是高帧率下剩余卡顿感的来源。大型 RTS 的标准解法是**状态插值**：
##
##   模拟步：把步兵的新位置写进 _move_targets（权威模拟状态），不直接写节点；
##   渲染帧：node.position = lerp(上一模拟状态, 当前模拟状态, alpha)，
##            alpha = _sim_accum / SIM_DT（本帧时间在两个模拟状态之间的位置）。
##
## 结果是渲染帧永远在两个真实模拟状态之间平滑移动，模拟频率与画面平滑度彻底脱钩，
## 同时让分级模拟的"批次刷新"也变得不可见（批次只影响 _move_targets 何时更新，
## 插值照样逐帧追）。
##
## 范围刻意收窄到**步兵**：数量最大（上千）、位移小、且自带 MultiMesh impostor
## 表现层；车辆的四点贴地会写 basis，直接插值位置会出现悬空/侧倾穿帮，维持直写。
## 玩家接管的单位由 possession 驱动直写，不在 _moved_ids 里，天然被排除。
##
## 确定性护栏：`_sim_decoupled()` 为假（headless 训练 / 手工步进验收）时整层旁路，
## 模拟照旧直写节点 —— 验收基线与训练结果都不会漂移。
var render_interpolation := true
## 上一模拟步的目标位置（插值起点）。权威状态永远在 _move_targets / 字典里，
## 节点位置只是显示值，所以任何一路读节点位置的 gameplay 逻辑读到的都是
## "最多落后一个模拟步"的显示位置 —— 与重建间隔为 4 步的空间索引过期同量级。
var _render_prev := PackedVector3Array()
var _move_targets := PackedVector3Array()
## 正在插值的单位 id（= 上一步移动过的步兵）。
var _interp_ids := PackedInt32Array()
var _interp_size := -1


func _interp_active() -> bool:
	return render_interpolation and _sim_decoupled()


func _interp_ensure_size() -> void:
	if _interp_size != squads.size():
		_interp_size = squads.size()
		_render_prev.resize(_interp_size)
		_move_targets.resize(_interp_size)


## 模拟步开头：把上一模拟状态冻结为插值起点，并把已停止单位的显示位置落定。
func _interp_begin_step() -> void:
	_interp_ensure_size()
	for id in _interp_ids:
		_render_prev[id] = _move_targets[id]
		# 本步不再移动的单位不在新的 _interp_ids 里，显示位置必须落到最终值。
		var node: Node3D = squads[id].node
		if node != null and is_instance_valid(node):
			node.position = _move_targets[id]


## 模拟步结尾：本步移动过的步兵进入插值集合。
func _interp_end_step() -> void:
	var inf: Dictionary = _infantry_kinds()
	_interp_ids.clear()
	for id in _moved_ids:
		var u: Dictionary = squads[id]
		var node: Node3D = u.node
		if node != null and is_instance_valid(node) and inf.has(u.kind):
			_interp_ids.append(id)


## 渲染帧：把步兵节点摆到两个模拟状态之间。每帧只碰 _interp_ids，
## 无模拟步的帧代价 = 移动步兵数 ×（一次 lerp + 一次写节点）。
func _apply_render_interpolation(delta: float) -> void:
	if not _interp_active() or _interp_ids.is_empty():
		return
	var alpha := clampf(_sim_accum / SIM_DT, 0.0, 1.0)
	if alpha >= 1.0:
		return
	for id in _interp_ids:
		var node: Node3D = squads[id].node
		if node != null and is_instance_valid(node):
			node.position = _render_prev[id].lerp(_move_targets[id], alpha)


## 供表现层同步的外部写入点（玩家接管驱动）登记"这个单位动过"。
## 让调用方只传字典、由这里统一查 id：每个调用点各自去找下标容易漏也容易错。
func _mark_view_moved(u: Dictionary) -> void:
	_view_dirty=true
	_possession_moved_id=int(u.get("traffic_index",-1))


func _infantry_kinds() -> Dictionary:
	if not _infantry_lookup.is_empty(): return _infantry_lookup
	for kind in Models.INFANTRY: _infantry_lookup[kind]=true
	return _infantry_lookup


## 惰性探测原生武器内核。探测失败只降级、不报错：换一台没编出扩展的机器时游戏照样能玩。
func _weapon_kernel_ready() -> bool:
	if not _weapon_kernel_probed:
		_weapon_kernel_probed = true
		if use_native_weapons and ClassDB.class_exists("PerfKernels"):
			_weapon_kernel = ClassDB.instantiate("PerfKernels")
			# 核对方法清单，理由同 tactical_formation._ensure_native：
			# 陈旧 DLL 会让每次调用抛一个运行时错误，洪流之下游戏看起来就是卡死，
			# 而现场表现与"原生代码在 release 下有 bug"无法区分。
			if _weapon_kernel != null:
				for method_name in ["tick_weapons", "classify_tiers", "store_set_tier_all", "add", "ping",
						"configure_store", "attach_squads", "store_sync_all", "store_refresh_unit",
						"store_mismatch_count", "store_set_tier", "store_tier",
						"tick_weapons_store"]:
					if not _weapon_kernel.has_method(method_name):
						push_warning("原生 PerfKernels 缺少方法 %s —— 多半是 DLL 陈旧，已回退到 GDScript 实现"
							% method_name)
						_weapon_kernel = null
						break
		if use_native_weapons and _weapon_kernel == null:
			push_warning("原生 PerfKernels 不可用，武器计时回退到 GDScript 实现")
	return _weapon_kernel != null


## 原生移动扫描内核开关与探测。与武器内核**共用**同一个 PerfKernels 实例；
## 探测失败（扩展没编出来 / DLL 陈旧缺 move_scan）只降级、不报错。
##
## **默认关闭，这是实测后的决定，不是保守。** verify_move_kernel.gd 证明它逐位等价，
## 但同机 A/B 显示它与调优后的 GDScript 循环互有胜负（0.81x~1.05x，噪声级）：
## 这份 GDScript 的扫描路径已经被压到每单位只有几次字典操作，而 C++ 侧的
## Variant 读取（has + operator[]）单次成本与之相当 —— 与 perf_kernels.h 顶部
## "原生守卫扫描 5.45ms 反而慢于解释器 2.68ms" 的历史实测完全一致。
## 只有当"每单位重活"（积分/分离/索敌）占比远高于扫描时它才有净收益，
## 想开它做实验时置 true 即可，行为由 verify_move_kernel.gd 把关。
var use_native_move := false
var _move_kernel_probed := false
var _move_kernel_ok := false
func _move_kernel_ready() -> bool:
	if not use_native_move: return false
	if not _weapon_kernel_ready(): return false
	if not _move_kernel_probed:
		_move_kernel_probed = true
		_move_kernel_ok = _weapon_kernel.has_method("move_scan")
		if not _move_kernel_ok:
			push_warning("原生 move_scan 缺失 —— 多半是 DLL 陈旧，移动主循环回退到 GDScript 实现")
	return _move_kernel_ok


## move_scan 的字符串配置：到站状态串与 ARRIVED_STATES 从 GDScript 传入，
## C++ 源码保持 ASCII（执行字符集不匹配时中文串会被静默写坏）。
var _move_strings := {
	"arrived": "已到达",
	"retreat": "撤退休整",
	"arrived_states": ARRIVED_STATES,
}


## 兵种 → 是否坦克（供内核识别需要炮塔回位的轻量档单位）。
var _tank_lookup := {}
func _tank_kinds() -> Dictionary:
	if _tank_lookup.is_empty():
		for kind in TANK_KINDS: _tank_lookup[kind]=true
	return _tank_lookup


## 惰性建立/重建原生单位存储。
##
## 挂在这个位置（首次扫描武器时）有两个原因：那时全部单位都已建好（编制重组也已完成），
## 而 `squads.size()` 一旦变化（增援、重开局）这里会自动重建 —— 因为字典始终是
## 被写穿的镜像，任何时候都能安全地重新同步。
func _ensure_unit_store() -> bool:
	if not use_native_store or not use_native_weapons: return false
	if not _weapon_kernel_ready(): return false
	if _store_synced_count != squads.size():
		_weapon_kernel.call("configure_store", squads.size())
		_weapon_kernel.call("attach_squads", squads)
		_weapon_kernel.call("store_sync_all")
		_store_synced_count = squads.size()
	return _weapon_kernel.call("store_ready")


## 存储此刻是否真的在接管扫描（验证脚本靠它判断走的哪条路）。
func _store_active() -> bool:
	return use_native_store and _weapon_kernel != null \
		and _weapon_kernel.call("store_ready")


## **任何直接写入存储字段之后都必须调它。**
##
## 存储接管了 `alive / possessed / cooldown / reload_remaining / ammo / reserve` 的读取，
## 所以绕过它去写字典会让原生侧读到陈旧值 —— 而且不会报错、不会崩溃，症状是
## "某个单位莫名还能开火"这种最难查的退化。这里统一走"从字典重读该单位"，
## 调用方不需要知道字段清单，少一个字段也不会漏。
##
## 兜底：`store_mismatch_count()` 会把"字典与存储不一致"数成一个数字，
## `tests/verify_unit_store.gd` 的 soak 会在任何漏掉的写入点上失败。
func store_refresh(id: int) -> void:
	if use_native_store and _weapon_kernel != null and id >= 0:
		_weapon_kernel.call("store_refresh_unit", id)


## 把模拟档位写进存储（并镜像回字典）。
##
## 单独一个入口而不是 `store_refresh`：档位由每 0.3 秒的 LOD 趟写一次、调用 2532 次，
## 用 `store_refresh` 会把该单位另外六个字段也重读一遍 —— 那是六倍的白工。
func store_set_tier(id: int, tier: int) -> void:
	if use_native_store and _weapon_kernel != null and id >= 0:
		_weapon_kernel.call("store_set_tier", id, tier)


## SimTier 枚举值 → divisor 的稠密数组，原生按 tier 直接下标取。
func _tier_divisors_packed() -> PackedInt32Array:
	if _tier_divisors_cache.is_empty():
		for tier in [SimTier.FULL, SimTier.HALF, SimTier.QUARTER, SimTier.SLEEP]:
			_tier_divisors_cache.append(int(SIM_TIER_DIVISOR.get(tier, 1)))
	return _tier_divisors_cache


func _weapon_capacity_map() -> Dictionary:
	if not _weapon_capacity.is_empty(): return _weapon_capacity
	for kind in SPECS.keys(): _weapon_capacity[kind]=int(Weapons.profile(kind).capacity)
	return _weapon_capacity


func _step_weapons(dt: float) -> void:
	# 原生内核独占整段扫描（理由见 _step_weapons_native）；关掉开关就回到下面这条
	# 纯 GDScript 参考实现，等价验证脚本正是靠这个开关比对两侧。
	if _weapon_kernel_ready():
		_step_weapons_native(dt)
		return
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


## 原生武器内核的调用侧。
##
## **为什么这样切分**：`_step_weapons` 的开销几乎全在 guard 上 —— 2532 个单位每个都要读
## `alive/cooldown/reload_remaining/target/building/bombard/possessed` 七个字段，只为得出
## "这个单位这步什么都不做"。七次解释器字典查找 × 2532，每步一万八千次，而其中真正开火的
## 只有几十到几百个。所以整段扫描 + 计时推进搬进原生，**只把真正要开火的单位回传**。
##
## **为什么开火本身不搬**：那一段要走 `_can_fire_at`（视线射线）、`Ammo` 伤害表、
## `damage_multiplier` 与 `_launch`（场景节点）。这些是玩法规则与物理查询，留在 GDScript
## 既避免重复实现，也避免把物理查询搬进 C++。
##
## **为什么行为等价**：candidates 是 id 升序，与原单循环的遍历顺序一致；原循环里
## `tick` 与"本单位开火"只读写本单位字段，因此把"全体 tick"提到"全体开火"之前不改变任何
## 单位的数值。于是命中判定消耗的 `rng` 序列与原来逐位相同。
func _step_weapons_native(dt: float) -> void:
	if _logistics_packed.is_empty(): _logistics_packed=PackedStringArray(LOGISTICS)
	if _indirect_packed.is_empty(): _indirect_packed=PackedStringArray(INDIRECT)
	# 把原生扫描与 GDScript 开火循环分开计时。
	#
	# 动机：整帧基准里 `weapons` 稳定在 5.7ms 上下，而某一轮 `shots=0`（全战场一炮未发）
	# 时它依旧是 5.7ms —— 说明成本几乎全在那趟**原生**扫描上。这很反直觉：
	# 同规模的 GDScript 前导扫描（move_loop 那段，2532 单位 × 9 次读）实测只有 2.68ms。
	# 不切开就只能继续猜，而"原生比 GDScript 还慢"这种结论必须由数字支撑。
	var scan_stamp:=Time.get_ticks_usec()
	# 存储就绪时走扁平数组版本：`alive / possessed / cooldown / reload / ammo / reserve`
	# 六项不再走字典哈希。`tick_weapons` 作为参考实现保留，同一进程内可切换 ——
	# 这台机器的跨进程噪声达 2×，只有同进程对照才能把收益归因。
	var store_on := _ensure_unit_store()
	# 分级门控只在解耦路径下启用（与移动端同一判据）：headless 训练与手工步进验收
	# 拿到的仍是逐帧全量行为，训练基线不会漂移。空 divisor 数组 = 关闭门控。
	var gating := store_on and _sim_lod_active() and use_weapon_tier_gating
	var result: Dictionary
	if store_on:
		result = _weapon_kernel.call("tick_weapons_store",squads,dt,
			_weapon_capacity_map(),_logistics_packed,_indirect_packed,
			_sim_step_index if gating else -1,
			_tier_divisors_packed() if gating else PackedInt32Array())
	else:
		result = _weapon_kernel.call("tick_weapons",squads,dt,
			_weapon_capacity_map(),_logistics_packed,_indirect_packed)
	_wp_scan_us+=Time.get_ticks_usec()-scan_stamp
	var fire_stamp:=Time.get_ticks_usec()
	# 被分频跳过的单位数（诊断 + 验证）：让"确实省掉了工作"变成可查的数字，
	# 而不是靠"变快了"反推。
	_wp_gated+=int(result.get("gated",0))
	var candidates: PackedInt32Array = result["candidates"]
	for id in candidates:
		var u: Dictionary=squads[id]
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
		# `Weapons.consume` 写在字典里的 ammo/cooldown 必须同步回存储，否则下一步
		# 原生扫描会读到陈旧值（表现为该单位还能继续开火）。
		if store_on: _weapon_kernel.call("store_refresh_unit",id)
	_wp_fire_us+=Time.get_ticks_usec()-fire_stamp
	_wp_candidates+=candidates.size()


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


## `unit_id` 是必传的：本函数直接写 `u.cooldown`，而原生存储接管了该字段的读取，
## 写完必须把该单位同步回存储，否则武器扫描看到的是旧冷却（该单位会被重复服务）。
##
## 参数名不叫 `id`：函数体里已有 `for id in _near_units(...)`，重名会直接解析失败
## （现场表现是"场景根本建不起来"，只有 err 日志里一行 Parse Error）。
func _service_unit(u: Dictionary, unit_id: int) -> void:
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
		store_refresh(unit_id)
		return
	best.suppression=maxf(0,float(best.suppression)-0.12)
	if u.kind=="supply": best.reserve=mini(int(Weapons.profile(best.kind).reserve),int(best.reserve)+30)
	u.state="补给与恢复"
	u.cooldown=1.5
	store_refresh(unit_id)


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
	if u.kind in TANK_KINDS:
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
		if u.kind == "helicopter":
			helicopter_count -= 1
		# 部署价值回收：击毁的单位把「已部署价值」退回其阵营的经济池，收入随之恢复
		#（《断箭》里歼灭战同时也是经济战）。初始编制没记 deployment_cost，默认 0 不参与。
		if u.get("deployment_cost", 0.0) > 0.0:
			(deployment if u.allied else enemy_deployment).refund_deployed(u.deployment_cost)
			u.deployment_cost = 0.0
		# 原生存储接管了 `alive` 的读取（武器扫描靠它跳过阵亡单位），阵亡必须同步 ——
		# 漏掉的话阵亡单位还能继续开火。这里本来就要 `squads.find(u)` 去清选中集，
		# 复用同一个 id，不额外付代价。
		var dead_id:=squads.find(u)
		store_refresh(dead_id)
		if u.get("possessed",false) and possession!=null: possession.leave()
		u.node.visible = false
		selected.erase(dead_id)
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
			elif u.company==4 and obj_bridge>=0 and objectives[obj_bridge].owner:
				ai_pending.append({"id":id,"pos":objectives[obj_bridge].pos+Vector3(u.platoon*190,0,(u.soldier-3.5)*36),"retreat":false})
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
		# 分频：远处且未交战的敌方单位晚几趟才刷新可见性标记。这里没有 dt 需要补偿 ——
		# 本趟只重算"此刻能不能被看见"，跳过就是晚几趟重算，不会累积误差。
		if _tier_skips(u): continue
		if not u.allied:
			if u.alive and _spotted(u,true): visible_contacts[u.node.get_instance_id()]=true
			else: visible_contacts.erase(u.node.get_instance_id())
		if not u.allied: u.node.visible=u.alive and is_visible_to_player(u)


func _update_objectives(dt: float) -> void:
	economy.step(dt)
	# 断箭式部署点经济：收入按「占区数 × 衰减系数」持续结算，敌我两侧同步推进。
	deployment.step(dt)
	enemy_deployment.step(dt)
	_ai_requisition_step(dt)
	# 军事目标 = 不带 resource 的那些。资源据点的占领进度与归属由 economy.step()
	# 按自己的三态 side 维护，这里不能再推一遍 —— 旧版用 for i in 3 靠"前三个"
	# 来隐含表达这件事，而对称场景会在末尾追加镜像目标，索引不再等于身份。
	# 占区数供部署点经济结算持续收入；敌方口径取「非我方且无争夺」（本场景
	# 军事目标开局全在敌占一侧，与玩家逐步夺取的节奏对称）。
	var ally_sectors:=0
	var foe_sectors:=0
	for i in objectives.size():
		var o: Dictionary=objectives[i]
		if o.has("resource"): continue
		var was_owner: bool=o.owner
		var was_contested: bool=o.contested
		var friends:=0
		# foes 与 friends 同口径（只数步兵）：给我方算占领进度的是 friends，
		# 给敌方算占领进度的必须是同一个尺子，否则两边对「占领」的理解都不一样。
		var foes:=0
		var enemies:=0
		var seen:=0
		# 先清零：这一圈要是一个单位都没有，旧值会一直留着，面板与司令部都会读到过期数字。
		o.allied_near=0
		o.enemy_near=0
		o.enemy_seen=0
		for id in _near_units(o.pos,165):
			var u: Dictionary=squads[id]
			if not u.alive or _flat_distance(u.node.position,o.pos)>165: continue
			if u.allied and u.kind in Models.INFANTRY: friends+=1
			elif not u.allied:
				enemies+=1
				if u.kind in Models.INFANTRY: foes+=1
				# enemy_seen 只算"我方真正看见的"守军，司令部据此判断情报够不够，
				# 而不是偷看雾里的编制。
				if is_visible_to_player(u): seen+=1
			o.allied_near=friends
			o.enemy_near=enemies
			o.enemy_seen=seen
		o.contested=friends>0 and enemies>0
		if friends>0 and enemies==0: o.progress=minf(30,o.progress+dt)
		elif i==obj_enemy_hq or i==obj_ally_hq: o.progress=0.0
		elif enemies>0 and friends==0: o.progress=maxf(0,o.progress-dt*0.8)
		o.owner=o.progress>=30
		# 敌方一侧的占领进度：与上面逐条同构（同样的 30 秒门槛、同样的 0.8 衰减、
		# 指挥旗同样一争即清零），只是把 friends/foes 对调。
		#
		# 为什么必须补这一份：军事据点（0/1/2）原先只有 owner 一个布尔，语义是
		# 「我军是否控制」。敌方 AI 复用同一套指挥逻辑时，光靠这个布尔读不出
		# 「我拿下了」，于是它永远不敢把据点当成自己的跳板 —— 连指挥旗都进不了候选，
		# 因为选旗的前置条件是「周边已有一个站稳的据点」。
		# 少了这一份，测出来的「我方胜率」里就混着「敌方根本不会打」的水分。
		#
		# 玩家胜负判定完全不受影响：它只读 progress（我方）与 losses，不读这两个新键。
		var foe_progress: float=float(o.get("foe_progress",0.0))
		if foes>0 and friends==0: foe_progress=minf(30,foe_progress+dt)
		elif i==obj_enemy_hq or i==obj_ally_hq: foe_progress=0.0
		elif friends>0 and foes==0: foe_progress=maxf(0,foe_progress-dt*0.8)
		o.foe_progress=foe_progress
		o.foe_owner=foe_progress>=30
		# 我方后方目标（home_side>0）开局的警卫排就站在圈里，30 秒后会"占领"自家司令部 ——
		# 那不是战果，所以这一类不记日志、不给奖励，面板上也不会出现误导性的战报。
		var capturable: bool = int(o.get("home_side",-1)) <= 0
		if o.owner!=was_owner and capturable: log_event(("已占领：" if o.owner else "失去控制：")+o.name)
		if o.contested and not was_contested: log_event("交战争夺："+o.name)
		o.flag.material_override=materials["blue"] if o.owner else materials["red"]
		var benefit: String=Symmetric.benefit_text(str(o.get("role","")), int(o.get("home_side",-1)))
		o.label.text="%s  %d/30秒
%s
%s"%[o.name,int(o.progress),"争夺中：先清除守军" if o.contested else "已占领" if o.owner else "步兵进入165米占领圈",benefit]
		if o.owner and not o.rewarded and capturable:
			o.rewarded=true
			deployment.on_capture()
			notice="已占领"+o.name+" · "+benefit+" · 部署点 +"+str(int(Deployment.DEFAULT_CAPTURE_BONUS))
		# 占区持续收入：司令部不计（与旧版涓流口径一致），实际数值由
		# deployment.income_rate() 统一结算，这里只维护占区计数。
		if o.owner and capturable and str(o.get("role","")) != "hq":
			ally_sectors+=1
		elif capturable and not o.owner and not o.contested:
			foe_sectors+=1
		if str(o.get("role","")) == "bridge" and o.owner and not o.contested:
			# 原来这里每 0.25 秒全量扫 2500 个单位一次。桥头补给只可能是附近的人，
			# 走 250 米格子邻域即可，行为等价（仍按真实距离过滤）。
			for friendly_id in _near_units(o.pos,220,1):
				var friendly: Dictionary=squads[friendly_id]
				if friendly.alive and friendly.allied \
						and _flat_distance(friendly.node.position,o.pos)<220 \
						and treatable(friendly,bool(friendly.resting)):
					friendly.hp=minf(friendly.max_hp,friendly.hp+dt*2)
					friendly.heal_flash=0.4
					friendly.state="南桥休整补给"
		if i==obj_enemy_hq: capture_seconds=o.progress
		# 对称场景的另一半：敌方占我方司令部的进度。正式关卡没有我方一侧的军事目标，
		# obj_ally_hq 恒为 −1，这一行永远不会赋值，foe_capture_seconds 恒为 0。
		if i==obj_ally_hq: foe_capture_seconds=foe_progress
	mission_stage=2 if (obj_bridge>=0 and objectives[obj_bridge].owner) else 1 if (obj_watch>=0 and objectives[obj_watch].owner) else 0
	deployment.set_sectors_held(ally_sectors)
	enemy_deployment.set_sectors_held(foe_sectors)
	if skirmish:
		victory_points = minf(VICTORY_THRESHOLD, victory_points + ally_sectors * VICTORY_RATE_PER_SECTOR * dt)
		victory_points_foe = minf(VICTORY_THRESHOLD, victory_points_foe + foe_sectors * VICTORY_RATE_PER_SECTOR * dt)
		_evaluate_skirmish_outcome()
	# 剧本模式的歼灭判定；遭遇战开局我方 0 单位（全靠购兵），歼灭判定由
	# Phase 4 的「战力枯竭」规则接管（部署点见底 + 无可购单位 + 无存活战力）。
	if not skirmish and losses>=allied_initial: outcome="作战失败 · 进攻部队已失去战斗力"
	elif capture_seconds>=30: outcome="作战胜利 · 指挥旗已夺取"
	elif training_symmetric_scenario and foe_capture_seconds>=30: outcome="作战失败 · 后方司令部失守"
	if outcome!="":
		notice=outcome
		flush_reports(true)
		log_event(outcome)


## 遭遇战难度 → 敌方镜像经济参数（初始点/基础收入）。PvE 难度分档就靠这张表，
## 不碰对称训练评分（AI_TRAINING_REPORT：那个被座位支配）。
const SKIRMISH_DIFFICULTY := {
	"简单": {"initial": 500.0, "rate": 4.0},
	"标准": {"initial": 1200.0, "rate": 8.0},
	"困难": {"initial": 2000.0, "rate": 14.0},
}


## 消费组卡器配置（GameManager.pending_skirmish）。读后即清，重启战斗不复活旧配置。
func _consume_pending_skirmish() -> void:
	if GameManager == null or GameManager.pending_skirmish.is_empty():
		return
	var config: Dictionary = GameManager.pending_skirmish
	GameManager.pending_skirmish = {}
	var deck: Dictionary = Dictionary(config.get("deck", {})).get("cards", {})
	if deck.is_empty():
		return
	skirmish = true
	skirmish_deck = deck.duplicate(true)
	var difficulty := str(config.get("difficulty", "标准"))
	if not SKIRMISH_DIFFICULTY.has(difficulty):
		difficulty = "标准"
	var preset: Dictionary = SKIRMISH_DIFFICULTY[difficulty]
	enemy_deployment_override = preset
	print("[遭遇战] 卡组 %s · %d 种单位 · 难度 %s" % [str(Dictionary(config.get("deck", {})).get("name", "?")), deck.size(), difficulty])
	notice = "遭遇战开始 · 部署点 %.0f：左上「指挥面板」→ 基地征调，从卡组买兵" % deployment.points


## 遭遇战敌军守备：三个军事目标 + 东部资源据点的紧凑驻军，外加一支小机动队。
## 总价值约 1200 点（与玩家启动资本对等）；敌方镜像经济会随时间补充。
## 位置与 _build_objectives / economy.SITES 的据点坐标一一对应（那里是硬编码的，这里同样）。
func _build_skirmish_forces() -> void:
	var garrison: Array = [
		# 北岭观察哨（530, -1100）
		{"p": Vector2(530, -1100), "kinds": ["rifle", "rifle", "rifle", "mg", "antitank"]},
		# 南桥据点（330, 430）
		{"p": Vector2(330, 430), "kinds": ["rifle", "rifle", "rifle", "mg", "antitank"]},
		# 敌方后方司令部（HEADQUARTERS）
		{"p": HEADQUARTERS, "kinds": ["rifle", "rifle", "rifle", "rifle", "mg", "antitank", "tank", "aa", "supply"]},
		# 东部军用机场（4400, -2470）
		{"p": Vector2(4400, -2470), "kinds": ["rifle", "rifle", "repair"]},
		# 东北农庄（3600, -3700）
		{"p": Vector2(3600, -3700), "kinds": ["rifle", "rifle"]},
		# 东部弹药库（4300, 400）
		{"p": Vector2(4300, 400), "kinds": ["rifle", "rifle", "mg"]},
		# 中部机动队（弹药库与司令部之间）
		{"p": Vector2(5000, 200), "kinds": ["recon", "light_tank"]},
	]
	for site in garrison:
		var center := Vector3(site.p.x, 0, site.p.y)
		for i in site.kinds.size():
			var offset := Vector3((i % 3) * 40.0 - 40.0, 0, (i / 3) * 45.0 - 30.0)
			var p := center + offset
			p.y = surface_height(p.x, p.z)
			_spawn_individual(p, false, site.kinds[i], 5, 3, -1, 0)
			squads.back().sector = sector_of_z(p.z)
		await _slice(0.0, 0.0, "遭遇战守备")


## 遭遇战胜负评估（每模拟步调用）：胜利点达标 / 歼灭 / 战力枯竭三路判定。
func _evaluate_skirmish_outcome() -> void:
	if outcome != "":
		return
	if victory_points >= VICTORY_THRESHOLD:
		outcome = "作战胜利 · 胜利点达标（%d）" % int(victory_points)
		_report_skirmish_result(true)
		return
	if victory_points_foe >= VICTORY_THRESHOLD:
		outcome = "作战失败 · 敌军胜利点达标"
		_report_skirmish_result(false)
		return
	var allies_alive := 0
	var foes_alive := 0
	for u in squads:
		if not u.alive: continue
		if u.allied: allies_alive += 1
		else: foes_alive += 1
	if foes_alive == 0:
		outcome = "作战胜利 · 敌军全军覆没"
		_report_skirmish_result(true)
		return
	if allies_alive == 0 and not _can_still_field_units():
		outcome = "作战失败 · 战力枯竭（无存活单位且买不起任何增援）"
		_report_skirmish_result(false)


## 还能不能翻盘：有卡组余量且买得起其中最便宜的一种。
func _can_still_field_units() -> bool:
	for kind in skirmish_deck:
		if int(skirmish_deck[kind]) > 0 and deployment.points >= purchase_cost(str(kind)):
			return true
	return false


## 遭遇战结算：回写军衔/经验（report_battle_result 落盘）。验收把它关掉 ——
## headless 跑的是真机 user:// 存档，不能被测试污染。
var skirmish_report := true


func _report_skirmish_result(victory: bool) -> void:
	if _skirmish_reported or not skirmish_report:
		return
	_skirmish_reported = true
	# 评级按战损比：买得越多、死得越少 → 评级越高
	var loss_ratio := float(losses) / maxf(1.0, float(allied_initial))
	var rating := "F"
	if victory:
		rating = "S" if loss_ratio <= 0.25 else "A" if loss_ratio <= 0.5 else "B"
	else:
		rating = "C" if deployment.points >= 300.0 else "F"
	var result: Dictionary = GameManager.report_battle_result(victory, rating, kills, losses)
	print("[遭遇战结算] %s · 评级 %s · 声望 %+d" % [outcome, rating, int(result.get("rep_gained", 0))])


## 机场锚点（直升机整备 / 固定翼返航）：西/东军用机场，取自经济据点表。
func airfield(allied: bool) -> Vector3:
	for site in economy.sites():
		if site.resource == "base" and site.side == (1 if allied else -1):
			return Vector3(site.p.x, 0, site.p.y)
	return Vector3(-4400, 0, -2470) if allied else Vector3(4400, 0, -2470)


## 购买菜单口径：遭遇战 = 卡组内还有余量的单位；剧本模式 = 旧基地征调四件套。
func purchase_roster() -> Array:
	if skirmish:
		var roster: Array = []
		for kind in skirmish_deck:
			if int(skirmish_deck[kind]) > 0:
				roster.append(str(kind))
		return roster
	return Deployment.POINT_COSTS.keys()


## 购兵单价：遭遇战走单位目录（data/unit_categories.json），剧本模式走 Phase 1 价目。
func purchase_cost(kind: String) -> float:
	if skirmish:
		return Deck.cost_of(kind)
	return float(Deployment.POINT_COSTS.get(kind, 0.0))


## 购兵统一入口：spawn + 编制登记 + 部署价值记账。玩家征调（sector_economy.requisition）
## 与敌方 AI 镜像购兵都走这里 —— 「购买单位进场」的账只有一本，敌我同规。
## 返回新单位的 squads 下标。
func _deploy_purchased_unit(kind: String, allied: bool, p: Vector3) -> int:
	_spawn_individual(p, allied, kind, 5, 3, -1, 0)
	var id := squads.size() - 1
	var cost := purchase_cost(kind)
	squads[id].deployment_cost = cost
	squads[id].sector = sector_of_z(p.z)
	if allied: allied_initial += 1
	(deployment if allied else enemy_deployment).commit_deployed(cost)
	soldier_lod.multimesh.instance_count = squads.size()
	_rebuild_unit_bins()
	_update_soldier_lod()
	return id


## 敌方镜像经济的购兵决策：节流周期与出手门槛全部来自敌方档案（ai_profile_enemy.json）。
## 生成点在敌方军用机场；敌方指挥 AI 的下个对账周期（约 6 秒）会自动收编新单位，
## 所以这里不需要（也不应该）替 AI 做战术分配。
func _ai_requisition_step(dt: float) -> void:
	if not ai_economy_buys or enemy_baseline_ai or outcome != "":
		return
	_ai_buy_timer -= dt
	if _ai_buy_timer > 0.0:
		return
	var profile: RefCounted = command_ai_enemy.profile
	_ai_buy_timer = profile.get_value("eco_buy_period")
	var kinds: Array = Deployment.POINT_COSTS.keys()
	var kind: String = kinds[rng.randi_range(0, kinds.size() - 1)]
	var cost := float(Deployment.POINT_COSTS[kind])
	if enemy_deployment.points < cost * profile.get_value("eco_buy_threshold"):
		return
	if squads.size() >= 2700:
		return
	var base := Vector3.ZERO
	for site in economy.sites():
		if site.resource == "base" and site.side == -1:
			base = Vector3(site.p.x, 0, site.p.y)
			break
	# 偏向西侧（图内），避免生成点落在地图边缘外。
	_deploy_purchased_unit(kind, false, base + Vector3(-180, 0, 230 + rng.randf_range(0, 120)))
	enemy_deployment.spend(cost)
	log_event("敌方增援进场：" + SPECS[kind].name)


## 旧支援表的标价折算成部署点后的实际花费。HUD 与本脚本共用，保证口径一致。
func support_cost(kind: String) -> float:
	return float(SUPPORT[kind].cost) * Deployment.SUPPORT_COST_SCALE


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
	# 帧率/瓶颈诊断覆盖层（F3 开关）。由 PerformanceManager 统一挂载，
	# 与 2D 战役共用同一份实现。
	PerformanceManager.attach_overlay(self)


func _update_hud() -> void:
	# AI 一个 tick 能下达多条命令，每条都会走到这里；overlay.refresh() 内部有四次全量
	# 遍历，不拦住就等于把 200ms 节流打成每秒八次扫全表。
	if headless_simulation: return
	if command_ai != null and command_ai.applying: return
	# 敌方实例下令时同样借用玩家管线，也会触发 issue_order 里的 _update_hud()。
	# 不一起拦住，敌人每道命令都会打出一遍 overlay.refresh() 的四趟全表遍历。
	if command_ai_enemy != null and command_ai_enemy.applying: return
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
	for bz in BRIDGES:
		await _solid_road(true,bz,-2880,2880,48)
	for rx in [390.0,610.0,830.0,1030.0,1450.0]:
		await _solid_road(false,rx,-1600,1600,36)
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
		if i % 120 == 0:
			await _slice(0.0, 0.0, "道路网")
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


# ── 单兵表现（高模 / impostor）────────────────────────────────────────
# 一个单位在同一帧只允许处于三种状态之一。_present_unit() 是唯一的决策与唯一的写入
# 点：它一次写完 u.model.visible 与 multimesh 实例 transform，所以不存在「模型与贴图
# 被不同系统分别隐藏」的时机 —— 那正是玩家看到的凭空消失。
# 改动前这里有三个写入点（_update_soldier_lod 的远/近两趟、_sync_soldier_transforms、
# _ensure_detail 里 queue_free 后立刻换空节点），各自用不同判据决定可见性，于是同一个
# 单位在不同帧被不同系统改写：边界处来回弹跳（闪烁），偶尔整帧两边都被隐藏。
enum View { NONE, IMPOSTOR, MODEL, STRATEGIC }

## 退出战略视图时把图标层整体清空。仍然逐实例走 hide_instance()（唯一写入入口），
## 代价是每次退出视图扫一遍实例槽 —— 只发生在镜头跨过阈值的那一趟，可以接受。
func _hide_all_strategic_icons() -> void:
	if _strategic_icons == null: return
	for id in squads.size():
		_strategic_icons.hide_instance(id)

## 高模进入 / 退出的水平距离。两值之间是迟滞带：带内维持原状态，镜头轻微平移不会让
## 整片步兵在模型与 impostor 之间反复切换。
const DETAIL_ENTER := 560.0
const DETAIL_EXIT := 720.0
## 超过这个水平距离的步兵必然是 impostor。远大于退出阈值，不会破坏迟滞。
const DETAIL_FAR := 1150.0
## 同屏高模上限（低配减半）与单趟新建上限。超预算的单位用 impostor 顶上，始终可见。
## 单趟 8 个（每 0.1 秒一趟 = 每秒最多 80 个）：模板已预热，instantiate 很便宜，
## 镜头猛地拉近时约半秒就能把 48 个名额填满，同时避免一帧里集中实例化造成尖峰。
const DETAIL_VISIBLE_MAX := 48
const DETAIL_VISIBLE_MAX_LOW := 24
const DETAIL_CREATE_PER_PASS := 8
## 已建高模的闲置保留上限。超出后回收最早闲置的，把内存上限钉住。
const DETAIL_IDLE_KEEP := 64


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
	_prewarm_detail_templates()


## 预热高模模板：9 个步兵兵种 × 敌我两方，在构建期就把模型做好并缓存。
## 不预热的话，第一次跨过细节距离要当场实例化 glb 并重建整支步枪的几十个零件，
## 那一次卡顿正好落在玩家拉近镜头的瞬间。
func _prewarm_detail_templates() -> void:
	for kind in Models.INFANTRY:
		for allied in [true,false]:
			var model: Node3D=_detail_model(kind,allied)
			model.free()


## 单兵表现的唯一决策 + 唯一写入点。幂等：同一帧内重复调用结果一致。
## [param grant] 由调用方（LOD 主趟的名额分配）给出：本趟是否分配给该单位一个同屏高模
## 名额。把「配额」留在主趟、把「表现」留在本函数，是为了让两件事各自只有一个owner。
## 返回本帧实际生效的表现状态，供诊断与回归断言使用。
func _present_unit(id: int, u: Dictionary, camera: Camera3D, grant: bool) -> int:
	var presentable: bool=u.alive and is_visible_to_player(u) and not u.get("possessed",false)
	if not presentable:
		# 迷雾未发现 / 阵亡 / 玩家第一人称接管：这一帧不表现。语义与改前完全一致，
		# 只是把「怎么隐藏」收敛到一处，不再有第二个系统去改同一个单位的可见性。
		if u.detailed_ready:
			u.model.visible=false
			u.detail_model_on=false
			_pool_detail(id,u)
		else:
			u.model.visible=false
		_write_impostor(id,u,false)
		# 阵亡 / 被迷雾吞掉的单位也必须撤掉它的战略图标，
		# 否则屏幕上会留下一个再也不会消失的亮点。
		if _strategic_icons != null: _strategic_icons.hide_instance(id)
		return View.NONE
	# 战略缩放：镜头拉远后，超过阈值的单位改用图标。刻意放在"车辆/步兵"分支之前，
	# 所以两类都会被图标化 —— 远景下玩家要的是"哪里有部队"，不是"这是坦克还是步兵"。
	if _strategic_mode and _strategic_icons != null and id < _lod_distance.size() \
			and _lod_distance[id] > STRATEGIC_DISTANCE:
		if u.detailed_ready:
			u.model.visible=false
			u.detail_model_on=false
			_pool_detail(id,u)
		else:
			u.model.visible=false
		_write_impostor(id,u,false)
		_strategic_icons.place(id,u.node.position,u.allied)
		_strategic_count+=1
		return View.STRATEGIC
	if _strategic_icons != null:
		_strategic_icons.hide_instance(id)
	# 车辆 / 飞机 / 工事没有 impostor：数量少、辨识度靠轮廓，永远用自己的模型。
	if not u.kind in Models.INFANTRY:
		if not u.detailed_ready: _ensure_detail(u)
		u.model.visible=true
		u.detail_model_on=true
		_write_impostor(id,u,false)
		return View.MODEL
	grant=grant and _wants_model(u,camera)
	if grant and u.detailed_ready:
		u.model.visible=true
		u.detail_model_on=true
		_write_impostor(id,u,false)
		return View.MODEL
	if grant and _detail_created<DETAIL_CREATE_PER_PASS:
		_detail_created+=1
		_ensure_detail(u)
		u.model.visible=true
		u.detail_model_on=true
		_write_impostor(id,u,false)
		return View.MODEL
	# 没拿到名额（或本趟建模预算用尽）：隐藏模型、显示 impostor。
	# 模型节点留在池里不销毁，下次靠近直接复显，不存在重建那一帧的空窗。
	if u.detailed_ready:
		u.model.visible=false
		u.detail_model_on=false
		_pool_detail(id,u)
	_write_impostor(id,u,true)
	return View.IMPOSTOR


## 是否应该显示高模。判据是**水平距离**而不是相机欧氏距离：相机架在 515 米高空，
## 欧氏距离里有一大截是高度差，判定会随俯仰角剧烈变化 —— 玩家平移一下镜头，
## 整片步兵就在模型与 impostor 之间翻来覆去。
func _wants_model(u: Dictionary, camera: Camera3D) -> bool:
	var flat: float=_flat_distance(camera.position,u.node.position)
	return flat<=(DETAIL_EXIT if bool(u.get("detail_model_on",false)) else DETAIL_ENTER)


## 唯一写 multimesh 实例的地方。show=false 时把实例缩到 0 并挪到地下，而不是改
## instance_count —— 后者会打乱其它单位的实例索引。
func _write_impostor(id: int, u: Dictionary, show: bool) -> void:
	if soldier_lod==null: return
	var transform: Transform3D=u.node.transform
	if not show: transform=Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*0.0001),Vector3(0,-5000,0))
	soldier_lod.multimesh.set_instance_transform(id,transform)


## 把单位的高模交回闲置池。节点不销毁，靠近时直接复显；池满时回收最早的闲置高模，
## 把内存占用钉在 DETAIL_IDLE_KEEP 个模型以内。
func _pool_detail(id: int, u: Dictionary) -> void:
	if bool(u.get("detail_pooled",false)): return
	u.detail_pooled=true
	_detail_idle.append(id)
	while _detail_idle.size()>DETAIL_IDLE_KEEP:
		var oldest: int=_detail_idle.pop_front()
		var ou: Dictionary=squads[oldest]
		if not bool(ou.get("detail_pooled",false)): continue
		ou.detail_pooled=false
		ou.detailed_ready=false
		ou.detail_model_on=false
		ou.model.queue_free()
		ou.model=Node3D.new()
		ou.node.add_child(ou.model)


func _detail_visible_cap() -> int:
	return DETAIL_VISIBLE_MAX_LOW if performance_mode else DETAIL_VISIBLE_MAX


## LOD 主趟趟内单帧扫描预算（微秒）。实测完整 scan 段 ~16ms（2532 单位的距离 +
## 定档 + 远处 impostor 写入），是 0.3 秒一次的帧率尖刺来源；分片后每帧最多
## 吃掉这个预算，尖刺从 22~33ms 压到 ~1.5ms，一趟仍在 LOD_INTERVAL 内扫完。
const LOD_SLICE_BUDGET_USEC := 1500
## 分片游标与跨片累积的优先级表（sliced 模式下 scan 分多帧跑完）。
var _lod_cursor := 0
var _lod_priority: Array[int] = []


func _update_soldier_lod(sliced: bool = false) -> void:
	if soldier_lod==null: return
	var camera:=get_viewport().get_camera_3d()
	# 分帧构建期间场景整体不可见，相机可能尚未成为当前相机。缺了这道判断会直接空引用。
	if camera==null: return
	if _pending_tiers.size()!=squads.size(): _pending_tiers.resize(squads.size())
	if _lod_distance.size()!=squads.size(): _lod_distance.resize(squads.size())
	if _lod_cursor==0:
		_tier_updates=0
		_detail_budget=_detail_visible_cap()
		_detail_created=0
		detail_count=0
		detail_impostor_count=0
		_sim_tier_counts["full"]=0
		_sim_tier_counts["half"]=0
		_sim_tier_counts["quarter"]=0
		_sim_tier_counts["sleep"]=0
		# 战略视图判定：镜头够高就说明玩家在看全局，此时远处单位改用图标。
		_strategic_mode = strategic_zoom_enabled and camera.position.y >= STRATEGIC_CAMERA_HEIGHT
		if _strategic_mode and _strategic_icons == null:
			_strategic_icons = StrategicIconsScript.new()
			_strategic_icons.name = "StrategicIcons"
			add_child(_strategic_icons)
			_strategic_icons.build(squads.size())
		elif not _strategic_mode and _strategic_icons != null:
			_hide_all_strategic_icons()
		_strategic_count = 0
		_lod_priority.clear()
	# 距离按 id 存进预分配的 PackedFloat32Array。原实现用 Dictionary 存 2532 条，
	# 排序比较器每次比较要做两次字典查找（约 2.8 万次/趟）—— 这是本趟最大的单项开销。
	var camera_position: Vector3=camera.position
	# 只有步兵参与排序与名额分配：车辆/飞机/工事永远用自己的模型，不经过这条路径。
	# 查表提到循环外：本趟要判 2532 次兵种，逐次调用会白白多出 2532 次函数调用。
	var infantry_lookup:=_infantry_kinds()
	var scan_stamp:=Time.get_ticks_usec()
	var slice_deadline:=Time.get_ticks_usec()+(LOD_SLICE_BUDGET_USEC if sliced else 0)
	while _lod_cursor<squads.size():
		# 预算检查必须在循环体最前面：continue 路径（非步兵/远处步兵）会绕过
		# 任何放在循环末尾的检查 —— 那正是预算形同虚设的原因。
		if sliced and Time.get_ticks_usec()>=slice_deadline: break
		var id: int=_lod_cursor
		_lod_cursor+=1
		var u: Dictionary=squads[id]
		var node_position: Vector3=u.node.position
		var dx:=camera_position.x-node_position.x
		var dz:=camera_position.z-node_position.z
		var flat:=sqrt(dx*dx+dz*dz)
		_lod_distance[id]=flat
		# 顺带定模拟档位：这段距离刚刚算好，不必在移动循环里再算一遍。
		_update_sim_tier(id,u,flat)
		if not infantry_lookup.has(u.kind): continue
		if not u.detailed_ready and flat>DETAIL_FAR:
			# 远处步兵必然是 impostor（或已被迷雾隐藏）：不参与排序，也不占高模名额。
			if _present_unit(id,u,camera,false)==View.IMPOSTOR: detail_impostor_count+=1
			continue
		_lod_priority.append(id)
	_lod_scan_us_total+=float(Time.get_ticks_usec()-scan_stamp)
	if _lod_cursor<squads.size(): return
	# 本趟 scan 完成：收尾段（排序/名额/表现）实测只有 ~0.7ms，整段同步执行。
	_lod_cursor=0
	_lod_passes+=1
	var present_stamp:=Time.get_ticks_usec()
	var priority: Array[int]=_lod_priority
	# 近的优先：建模预算与同屏高模名额都该先给离相机近的单位，
	# 否则屏幕外或远处的单位会把名额占满。
	priority.sort_custom(_lod_nearer)
	# 名额分配刻意分两轮：**已经在显高模、且仍然想要高模的单位先占名额**，剩下的才给
	# 新单位。若单纯按距离切名额，分界线上的一对单位会每趟互换高模与 impostor ——
	# 那正是迟滞想要消除的闪烁。这个次序同时也是低画质档位把同屏高模压到 24 个的机制。
	var granted: Dictionary={}
	for id in priority:
		var u: Dictionary=squads[id]
		if not bool(u.get("detail_model_on",false)): continue
		if _detail_budget<=0 or not _wants_model_at(u,_lod_distance[id]): continue
		_detail_budget-=1
		granted[id]=true
	for id in priority:
		var u: Dictionary=squads[id]
		if granted.has(id): continue
		if _detail_budget>0 and _wants_model_at(u,_lod_distance[id]):
			_detail_budget-=1
			granted[id]=true
		if _present_unit(id,u,camera,granted.has(id))!=View.MODEL:
			detail_impostor_count+=1
			continue
		# detail_count 沿用原语义：只统计**步兵**高模（名额就是发给步兵的）。
		detail_count+=1
		# 兜底：声称在显示高模，模型就必须真的可见。
		if not u.model.visible: lod_invariant_fixes+=1
	_lod_present_us_total+=float(Time.get_ticks_usec()-present_stamp)
	_flush_sim_tiers()
	_push_sim_stats()


## LOD 主趟分段计时（累计值 + 趟数，供基准脚本折算每趟）。scan 含远处步兵的
## 即时 impostor 写入；present 含排序、名额分配与近处单位的全部表现写入。
var _lod_scan_us_total := 0.0
var _lod_present_us_total := 0.0
var _lod_passes := 0


## 把本趟 LOD 归类出的档位一次性写进原生存储（一次跨语言，替代 2532 次）。
## 档位驱动武器/扫描的门控分频，必须在下一模拟步之前生效 —— 挂在主趟收尾
## 正好满足（主趟在 _process 里、下一模拟步由累积器触发）。
func _flush_sim_tiers() -> void:
	if _tier_updates<=0: return
	_tier_updates=0
	if use_native_store and _weapon_kernel != null and _weapon_kernel.call("store_ready"):
		_weapon_kernel.call("store_set_tier_all",_pending_tiers)
		return
	# 内核不可用时的回退：维持与逐单位路径相同的最终状态。
	for id in squads.size():
		store_set_tier(id,int(_pending_tiers[id]))


## LOD 排序比较器。用方法引用而不是闭包：闭包每次创建都要捕获环境，
## 而这里每 0.1 秒就要排一次几百个元素的数组。
func _lod_nearer(a: int, b: int) -> bool:
	return _lod_distance[a]<_lod_distance[b]


## 距离已算好时的"想要高模"判定，避免在名额分配的两趟里重复开方。
func _wants_model_at(u: Dictionary, flat: float) -> bool:
	return flat<=(DETAIL_EXIT if bool(u.get("detail_model_on",false)) else DETAIL_ENTER)


func _sync_soldier_transforms() -> void:
	if soldier_lod==null: return
	var camera:=get_viewport().get_camera_3d()
	if camera==null: return
	# 每帧趟只负责「已经在 impostor 状态的移动单位」的位置跟随，不分配新的高模名额
	# （名额由 0.1 秒一次的主趟统一分配）。但它仍然经由 _present_unit ——
	# 决策只有一个入口，任何一帧都不会出现两种表现同时隐藏。
	# 没有任何单位移动过就整段跳过：位置没变，上一帧写进 MultiMesh 的变换依然有效。
	# 注意这里**不影响**「决策只有一个入口」这条不变量 —— 跳过的是「重复执行同一次决策」，
	# 而不是换一条别的路径去改可见性。
	if not _view_dirty: return
	_detail_created=0
	# 判定顺序按代价从低到高排：`moved` 是一次字典查找，兵种查表是一次哈希，
	# 排在最后的两个条件才需要读模型状态。绝大多数单位在前两步就退出了。
	var infantry_lookup:=_infantry_kinds()
	# 只遍历"本步真正移动过"的单位（见 _moved_ids），不再扫全部 2532 个。
	# 语义不变：原实现扫全表后按 u.moved 过滤，而 u.moved 的三个写入点里
	# 飞机被兵种判定挡掉、玩家接管已显式登记，覆盖是完整的。
	# 保留 `u.moved` 复查作为廉价的一致性命中：列表给的是候选，真值仍以字段为准。
	for id in _moved_ids:
		var u: Dictionary=squads[id]
		if not u.moved: continue
		if not infantry_lookup.has(u.kind): continue
		if u.detailed_ready and bool(u.get("detail_model_on",false)): continue
		_present_unit(id,u,camera,false)
	# 玩家接管单位单独处理：它的移动不经过主移动循环，而是由子节点驱动，
	# 因此不在 _moved_ids 里（也不能放进去，会被模拟步开头的 clear 清掉）。
	if _possession_moved_id>=0:
		var pu: Dictionary=squads[_possession_moved_id]
		_present_unit(_possession_moved_id,pu,camera,false)
		_possession_moved_id=-1
	# 同步完成才清脏：中途 return 的帧（相机就绪前）下一帧会重试。
	_view_dirty=false


## 诊断 / 回归断言用：按「真实生效」判定单位当前的表现状态，而不是按记录。
## 约定：应当可见的单位必须恰好处于 MODEL 或 IMPOSTOR 之一，绝不允许 NONE。
func unit_view_state(id: int) -> int:
	var u: Dictionary=squads[id]
	if not (u.alive and is_visible_to_player(u) and not u.get("possessed",false)): return View.NONE
	# 战略图标同样是"可见表现"的一种，必须计入。漏掉这一行，LOD 不变量回归会把
	# 被图标化的单位误判成"该可见却什么都不显示"，也就是玩家看到的凭空消失。
	if _strategic_icons != null and _strategic_icons.is_shown(id): return View.STRATEGIC
	if u.kind in Models.INFANTRY:
		if u.model.visible: return View.MODEL
		if soldier_lod!=null and soldier_lod.multimesh.get_instance_transform(id).origin.y>-1000.0: return View.IMPOSTOR
		return View.NONE
	return View.MODEL if u.model.visible else View.NONE


func _height_vertex(x: float,z: float) -> float:
	var key:=Vector2i(roundi(x*10),roundi(z*10))
	if not _height_vertices.has(key): _height_vertices[key]=_terrain_height(x,z)
	return _height_vertices[key]


## 兼容旧接口：保留对 overlay 切换开关的响应，把 bool 映射到画质档位。
func set_performance_mode(enabled: bool) -> void:
	performance_mode=enabled
	apply_quality_level(PerformanceManager.Quality.LOW if enabled else PerformanceManager.Quality.HIGH)


## 按 PerformanceManager 画质档位配置单位侧渲染：阴影、LOD 细节数、太阳阴影距离。
## 渲染缩放与 MSAA 由 PerformanceManager 统一设置，此处只处理场景内单位。
func apply_quality_level(level: PerformanceManager.Quality) -> void:
	var low := level==PerformanceManager.Quality.LOW
	performance_mode=low
	for child in get_children():
		if child is MultiMeshInstance3D and child!=soldier_lod:
			child.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if low else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_apply_view_distance()
	_update_soldier_lod()


## 可视距离变化时的响应：把新的阴影预算套到本场景的太阳光上。
## 具体数值由 PerformanceManager 决定，本场景只负责接线，避免两处各存一份阈值。
func _on_view_distance_changed(_view_distance: float) -> void:
	_apply_view_distance()


## 太阳阴影范围跟随可视距离收放。阴影最大距离是阴影开销最有效的单旋钮：
## 采样精度被摊在整个距离范围上，收近它同时降低阴影绘制量与采样成本。
func _apply_view_distance() -> void:
	var sun:=get_node_or_null("Sun") as DirectionalLight3D
	PerformanceManager.apply_shadow_budget(sun)


func _ensure_detail(u: Dictionary) -> void:
	if u.detailed_ready: return
	u.model.queue_free()
	u.model=_detail_model(u.kind,u.allied)
	u.node.add_child(u.model)
	u.detailed_ready=true
	u.detail_pooled=false


func _detail_model(kind: String,allied: bool) -> Node3D:
	var key:=kind+str(allied)
	if _detail_templates.has(key): return _detail_templates[key].instantiate()
	var model:=Models.create(kind,allied)
	# 带骨骼的步兵不做静态合批（合批会丢掉蒙皮与骨架），但同样要落模板缓存：
	# 改动前这里对步兵直接 return、从不进 _detail_templates，于是每次
	# 「impostor↔模型」切换都要重新实例化 glb、重建整支步枪的几十个零件 ——
	# 既掉帧，又在切换那几帧露出空窗。现在一律缓存，切换只剩一次 instantiate。
	if not model.has_node("HumanRig"):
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
		for surface in part.mesh.get_surface_count():
			var material: Material=part.get_surface_override_material(surface)
			if material==null: material=part.material_override
			if not batches.has(material):
				var tool:=SurfaceTool.new()
				tool.begin(Mesh.PRIMITIVE_TRIANGLES)
				batches[material]=tool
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
 "hedgehog":{"name":"反坦克障碍","cost":10,"cooldown":6},
 "smoke":{"name":"烟雾掩护","cost":6,"cooldown":12}
}
func arm_support(kind: String) -> void:
	if not SUPPORT.has(kind): return
	support_target_mode=kind
	support_hover=null
	notice=SUPPORT[kind].name+"：左键地面指定位置，Esc取消"
	_update_hud()


## 执行一次支援。玩家路径由 UI 的 support_target_mode 驱动；司令部（战区 AI）走
## kind_override + crew_override + ai_source，直接指定兵种、目标与执行单位，
## 不碰玩家的选中集、不抢指挥权、也不覆盖玩家的提示条。
func execute_support(point: Vector3, kind_override := "", crew_override: Array = [], ai_source := "") -> bool:
	var from_player:=kind_override==""
	var kind:=support_target_mode if from_player else kind_override
	if not SUPPORT.has(kind): return false
	var crew: Array=selected if crew_override.is_empty() else crew_override
	if kind=="bombard" and ai_source=="": mark_player_control(crew)
	point.y=surface_height(point.x,point.z)
	if kind=="bombard":
		var count:=0
		for id in crew:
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
		if from_player:
			notice="%d个炮兵单位执行区域压制；警戒可停止"%count
			support_target_mode=""
		else:
			log_event("%s：%d个炮兵单位实施区域压制" % [ai_source if ai_source!="" else "司令部",count])
		support_markers.append({"kind":kind,"target":point,"expires":elapsed+10})
		return count>0
	# 断箭式遭遇战：固定翼"支援"改由已购攻击机执行（出击制）—— 不花部署点、
	# 不再放装饰航线。飞机本身是花部署点买的资产，整备冷却是天然节奏阀。
	if skirmish and kind in ["fighter","attack_plane","bomber"]:
		var pilot: int = air_wing.sortie(point)
		if pilot < 0:
			if from_player: notice="无可出击的固定翼（需先购入攻击机并等整备完成）"
			return false
		if from_player:
			notice=SUPPORT[kind].name+"已出击"
			support_target_mode=""
		else:
			log_event("司令部：固定翼已进入目标区")
		support_markers.append({"kind":kind,"target":point,"expires":elapsed+12})
		return true
	var spec: Dictionary=SUPPORT[kind]
	# 旧支援表按「支援点」标价，现在折算成部署点（×SUPPORT_COST_SCALE），
	# 与购兵共用一个池子 —— 这是断箭式经济统一的代价侧。
	var support_kind_cost := float(spec.cost) * Deployment.SUPPORT_COST_SCALE
	if not deployment.can_afford(support_kind_cost) or elapsed<float(support_cooldowns.get(kind,0)):
		if from_player: notice="部署点不足或尚在冷却"
		return false
	if kind in ["sandbags","trench","bunker","mines","wire","hedgehog"]:
		var nearby:=false
		for u in squads:
			if u.alive and u.allied and u.kind=="engineer" and _flat_distance(u.node.position,point)<240: nearby=true
		if not nearby or not clear_walk_segment(point,point):
			if from_player: notice="需要240米内存活工兵，且位置必须可通行"
			return false
		if field_works.size()>=24:
			if from_player: notice="场上工事已达24处上限"
			return false
		var model:=Models.create(kind)
		add_child(model)
		model.position=point
		_field_works_changed(); field_works.append({"kind":kind,"node":model,"pos":point,"ttl":600.0,"used":false})
		physical_cover.fort(model,kind)
		_refresh_cover_navigation(point)
	elif kind=="smoke":
		# 烟幕：登记遮蔽圆柱 + 立即失效视线缓存；视觉由 _step_support 周期性补烟。
		smoke_screens.append({"pos":Vector2(point.x,point.z),"radius":170.0,"ttl":45.0,"puff_timer":0.0})
		_sight_cache.clear()
		fx.smoke_screen(point+Vector3.UP*22,170.0)
	else:
		if support_flights.size()>=3:
			if from_player: notice="空中支援航线繁忙"
			return false
		var model:=Models.create(kind)
		add_child(model)
		model.position=point+Vector3(-1000,300,0)
		support_flights.append({"node":model,"kind":kind,"target":point,"age":0.0,"fired":false})
		if kind=="uav":
			recon_until=elapsed+45
			recon_center=point
	deployment.spend(support_kind_cost)
	support_cooldowns[kind]=elapsed+spec.cooldown
	support_markers.append({"kind":kind,"target":point,"expires":elapsed+12})
	if from_player:
		support_target_mode=""
		notice=spec.name+"已执行"
	else:
		log_event("%s：%s已进入目标区" % [ai_source if ai_source!="" else "司令部",spec.name])
	return true


func _step_support(dt: float) -> void:
	# 烟幕寿命与补烟：粒子寿命只有几秒，靠周期补发撑满整段遮蔽时间。
	for i in range(smoke_screens.size()-1,-1,-1):
		var s: Dictionary=smoke_screens[i]
		s.ttl=float(s.ttl)-dt
		if s.ttl<=0.0:
			smoke_screens.remove_at(i)
			_sight_cache.clear()
			continue
		s.puff_timer=float(s.puff_timer)-dt
		if s.puff_timer<=0.0:
			s.puff_timer=4.0
			fx.smoke_screen(Vector3(float(s.pos.x),surface_height(float(s.pos.x),float(s.pos.z))+22.0,float(s.pos.y)),float(s.radius))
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
				_field_works_changed(); field_works.append({"kind":"medical_cache","node":cache,"pos":flight.target,"ttl":75.0,"used":false})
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
			# 只查格子邻域，不再全量扫 2500 个单位。180 米半径下候选只有个位数。
			for id in _near_units(work.pos,180,1):
				var u: Dictionary=squads[id]
				# bins 是 250 米的格子，半径查询会带回格子角落上的远邻，必须再按真实距离过滤。
				if u.allied and u.alive and _flat_distance(u.node.position,work.pos)<180 \
						and treatable(u,bool(u.resting)):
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
			_field_works_changed(); field_works.remove_at(i)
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
	_field_works_changed(); field_works.append({"kind":"sandbags","node":model,"pos":point,"ttl":600.0,"used":false})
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
	# 遭遇战开局我方零单位（全靠购兵）：没有可整编的编制，而专组分队的
	# select→save_task_group 在空选择下不追加分组，task_groups[-1] 会越界 —— 跳过。
	if skirmish:
		selected.clear()
		return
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
