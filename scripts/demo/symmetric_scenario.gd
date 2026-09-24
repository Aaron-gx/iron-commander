extends RefCounted
## 训练专用的对称对抗场景。
##
## ── 为什么需要它 ────────────────────────────────────────────────
## 正式关卡里三个军事目标（北岭观察哨 x=530、南桥据点 x=330、敌方后方司令部
## x=6000）**全在河东 = 敌方一侧**，地图把角色钉死了：我方只能渡河进攻，敌方只能守。
## 实测后果是胜负被「阵营座位」饱和 —— 同档案镜像局攻方 12/12 胜、角色对调后
## 我方依然 6/6 胜，胜率与参数、与条令都无关。参数搜索因此完全没有梯度：
## 24 个候选的适应度全落在 +1.14~+1.20（跨度 0.06），分不出信号与噪声。
##
## 这个文件给出一个「双方都是进攻方」的版本：把三个军事目标做**中心对称**
## （x,z → −x,−z）复制一组挂到我方一侧，于是双方各自都有「两个桥头堡 + 一个
## 敌方后方司令部」要打，谁也不天生占优，胜负重新变成 AI 强弱的函数。
##
## ── 为什么是中心对称而不是左右镜像 ──────────────────────────────
## 左右镜像（x → −x）得到的是两条平行轴线：双方各自向北/向南推，要绕很远才接触，
## 300 秒里打不出差别。中心对称让两条进攻路线**交叉**，接触早、战斗充分，
## 战力差这个连续指标才分辨得出强弱。
##
## ── 边界 ────────────────────────────────────────────────────────
## 正式关卡不读这个文件（只有 training_symmetric_scenario=true 时才挂上去），
## 所以它怎么改都不会影响玩家体验。
##
## 几何核对（河心在 x≈0）：正式关卡的 (530,−1100)、(330,430)、(6000,0) 全在河东；
## 取反得到 (−530,1100)、(−330,−430)、(−6000,0) 全在河西。于是**双方都必须渡河**
## 才能打到对方的桥头堡与司令部 —— 这正是对称性的来源。
## 附带一处巧的：(330,430) 正好落在 z=430 的桥面上（BRIDGES 含 430），
## 它的镜像 (−330,−430) 正好落在 z=−430 的桥面上，两边都是「桥头堡」。

const HQ_SECONDS := 30.0
const STRENGTH_EDGE := 1.05
const STRENGTH_DEAD_ZONE := 0.95

## 正式关卡三个军事目标的角色（按 objectives 索引 0..2）。
## watch = 观察哨（全域炮兵观察）、bridge = 桥头堡（前进休整站）、hq = 后方司令部。
const BASE_ROLES := ["watch", "bridge", "hq"]

## 目标价值观：角色 → 集团军主指打分里的基础分。
## 取代原来按索引写死的 STAGE_VALUE（{0:3.2, 1:3.0}）与 HEADQUARTERS_OBJECTIVE(2)：
## 索引在对称场景里会漂，角色不会。
const ROLE_VALUE := {"watch": 3.2, "bridge": 3.0, "hq": 9.0}

## 面板文案。必须跟着归属走 —— 我方后方的桥不该被写成「南桥」。
## 敌方一侧（home_side<0）用第一组，保持与改造前逐字一致，避免历史日志对不上。
const ROLE_BENEFIT := {
	"watch": "观察哨：全域炮兵观察 + 支援点",
	"bridge": "南桥：前进休整站 + 持续支援点",
	"hq": "指挥旗：控制30秒获胜",
}
const ROLE_BENEFIT_HOME := {
	"watch": "哨所：全域炮兵观察 + 支援点",
	"bridge": "桥头堡：前进休整站 + 持续支援点",
	"hq": "我方司令部：失守即败",
}


## 需要追加到 objectives 尾部的镜像目标（中心对称，x 与 z 同时取反）。
## 索引落在正式关卡 12 项之后（12/13/14），不改动资源据点的既有序号 ——
## 资源据点的索引被 sector_economy 与经济面板依赖，挪动它们的风险远大于收益。
static func mirror_entries() -> Array:
	return [
		{"name": "西部观察哨", "p": Vector2(-530.0, 1100.0), "role": "watch", "home_side": 1, "pair": 0},
		{"name": "北桥据点", "p": Vector2(-330.0, -430.0), "role": "bridge", "home_side": 1, "pair": 1},
		{"name": "我方后方司令部", "p": Vector2(-6000.0, 0.0), "role": "hq", "home_side": 1, "pair": 2},
	]


## 目标价值：军事目标按角色查表，资源据点回落到各自的资源权重。
static func objective_value(role: String, fallback: float) -> float:
	return float(ROLE_VALUE.get(role, fallback))


## 面板文案：按角色 + 归属查。
static func benefit_text(role: String, home_side: int) -> String:
	if home_side > 0:
		return str(ROLE_BENEFIT_HOME.get(role, ""))
	return str(ROLE_BENEFIT.get(role, ""))


## 对称胜负判定。state 约定：
##   ally_hq / enemy_hq       float  我方 / 敌方独占对方司令部圈的累计秒数
##   ally_lost / enemy_lost   int    我方 / 敌方阵亡数
##   ally_initial / enemy_initial  int
##   timeout                  bool   是否已到时
## 返回 {"winner": 1/−1/0, "reason": String, "ratio": float}
##
## 双方各有一条**完全同构**的取胜路径（夺下对方司令部并独占 30 秒），
## 不需要「开局站在旗圈里的一方不能夺冠」那类特例 —— 谁都不站在对方司令部圈里。
## 这条特例本身就是座位不对称的补丁，场景对称之后它自然消失了。
static func verdict(state: Dictionary) -> Dictionary:
	var ally_hq := float(state.get("ally_hq", 0.0))
	var enemy_hq := float(state.get("enemy_hq", 0.0))
	var ally_lost := int(state.get("ally_lost", 0))
	var enemy_lost := int(state.get("enemy_lost", 0))
	var ally_initial := maxi(1, int(state.get("ally_initial", 1)))
	var enemy_initial := maxi(1, int(state.get("enemy_initial", 1)))
	# 两家司令部同时被占满：按占得更久的算。写成「先查我方」会让判定不对称
	# （同一个局面换个座位得出不同结论），is_symmetric() 那一条断言就是抓这个的。
	if ally_hq >= HQ_SECONDS or enemy_hq >= HQ_SECONDS:
		if absf(ally_hq - enemy_hq) < 0.001:
			return {"winner": 0, "reason": "mutual_hq", "ratio": 1.0}
		return {"winner": 1 if ally_hq > enemy_hq else -1, "reason": "hq", "ratio": 1.0}
	if ally_lost >= ally_initial: return {"winner": -1, "reason": "annihilation", "ratio": 0.0}
	if enemy_lost >= enemy_initial: return {"winner": 1, "reason": "annihilation", "ratio": 1.0}
	if not bool(state.get("timeout", false)):
		return {"winner": 0, "reason": "running", "ratio": 1.0}
	var ratio := float(ally_initial - ally_lost) / maxf(1.0, float(enemy_initial - enemy_lost))
	if ratio > STRENGTH_EDGE: return {"winner": 1, "reason": "time_strength", "ratio": ratio}
	if ratio < STRENGTH_DEAD_ZONE: return {"winner": -1, "reason": "time_strength", "ratio": ratio}
	return {"winner": 0, "reason": "draw_strength", "ratio": ratio}


## 判定规则的结构性自检：把双方的输入互换，结论必须同步互换、原因必须相同。
##
## 意义在于「对称性不靠人肉审查，而是可执行的检查」：今后任何人在 verdict 里加一条
## 只对某一方生效的规则（或调换两个分支的顺序），这个函数立刻返回 false。
static func is_symmetric(state: Dictionary) -> bool:
	var swapped := {}
	for key in state:
		var name := str(key)
		if name.begins_with("ally_"):
			swapped["enemy_" + name.substr(5)] = state[key]
		elif name.begins_with("enemy_"):
			swapped["ally_" + name.substr(6)] = state[key]
		else:
			swapped[name] = state[key]
	var a: Dictionary = verdict(state)
	var b: Dictionary = verdict(swapped)
	return int(b.winner) == -int(a.winner) and str(b.reason) == str(a.reason)
