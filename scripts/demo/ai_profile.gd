extends RefCounted
## AI 参数档案：指挥 AI 全部可调旋钮的具名容器 + 持久化契约。
##
## 存在的意义是让「训练」有明确的搜索空间和可复现的产物：
##   · DEFAULTS 就是 sector_command_ai 改造前的硬编码常量 —— 不接档案时行为与旧版一致，
##     所以「训练没跑过」和「训练跑坏了」都不会把游戏改坏；
##   · LIMITS 给出每个参数的合法区间，set_value() 一律 clamp ——
##     搜索算法再怎么乱走也产不出会崩或会卡死的参数；
##   · save/load 走 JSON，训练产物就是一个能进版本库、能人工审阅的小文件。
##
## 硬约束：本文件不认识「我方」「敌方」。同一份档案既能配我军也能配敌军，
## 对局里对抗的双方只是两份不同的档案实例 —— 结构上不存在「给某一方偷偷加强」的代码路径。

## 各参数的合法区间（闭区间）。区间是「战术上说得通」的范围，不是「数值上能跑」的范围：
## 比如 crossing_slots 上限 7 而不是 99，是因为桥面只有 390×66，塞太多只会互锁。
const LIMITS := {
	"army_period": Vector2(4.0, 14.0),
	"division_period": Vector2(3.0, 9.0),
	"regiment_period": Vector2(2.0, 7.0),
	"scout_radius": Vector2(300.0, 1200.0),
	"intel_patience": Vector2(6.0, 32.0),
	"staging_from_bridge": Vector2(180.0, 900.0),
	"assemble_radius": Vector2(280.0, 900.0),
	"assemble_target": Vector2(0.40, 0.95),
	"assemble_patience": Vector2(5.0, 30.0),
	"shape_seconds": Vector2(2.0, 16.0),
	"breach_patience": Vector2(5.0, 35.0),
	"seize_patience": Vector2(15.0, 90.0),
	"fire_reach": Vector2(700.0, 2200.0),
	"crossing_slots": Vector2(1.0, 7.0),
	"scout_regiments": Vector2(1.0, 4.0),
	"lane_offset": Vector2(0.0, 320.0),
	"hurt_limit": Vector2(0.18, 0.62),
	"attack_commit": Vector2(0.55, 0.98),
	"defend_commit": Vector2(0.25, 0.75),
	"doctrine_attack_ratio": Vector2(1.05, 2.20),
	"doctrine_defend_ratio": Vector2(0.55, 1.05),
	"reserve_threat_ratio": Vector2(0.90, 1.60),
	"w_high": Vector2(0.0, 1.0),
	"w_cover": Vector2(0.0, 1.0),
	"w_conceal": Vector2(0.0, 1.0),
	"w_slope": Vector2(0.0, 1.0),
	"w_lane": Vector2(0.0, 1.0),
	# ── 战术能力旋钮（v11）────────────────────────────────────────
	# 这 11 个参数控制「以前根本不存在的战术行为」。它们的默认值一律等于
	# **不启用时的旧行为**，所以「训练没跑过」与「训练跑坏了」都不会把游戏改坏；
	# 能力是否真的有用，由搜索用实跑数字决定 —— 默认关闭不等于永远关闭，
	# 训练产出的 config/ai_profile.json 会把实测有效的那些打开。
	"defense_echelon": Vector2(1.0, 4.0),     # 防御纵深梯次层数（1 = 原地据守，旧行为）
	"defense_depth": Vector2(150.0, 700.0),   # 相邻两层之间的纵深（米）
	"strongpoint_cover": Vector2(0.0, 1.0),   # 支撑点选择里「掩体」相对「高地」的权重
	"abandon_hold": Vector2(0.0, 1.0),        # 允许迟滞有序后撤的程度（0 = 死守，旧行为）
	"counter_attack_ratio": Vector2(0.80, 1.80), # 反冲击所需局部兵力比（1.05 = 旧版写死阈值）
	"counter_attack_delay": Vector2(0.0, 45.0),  # 丢失据点后等待多久再组织反冲击（秒）
	"reserve_axis_weight": Vector2(0.0, 1.0),    # 反冲击总开关 + 预备队投入方向的威胁加权
	"sector_sync": Vector2(0.0, 1.0),         # 三战区时间协同强度（0 = 各打各的，旧行为）
	"feint_scale": Vector2(0.0, 0.50),        # 佯动兵力占非主攻团的比例（0 = 无佯动，旧行为）
	"retreat_terrain": Vector2(0.0, 1.0),     # 退却落点过地形评分的权重（0 = 直线回家，旧行为）
	"intel_adapt": Vector2(0.0, 1.0),         # 侦察强度随态势自适应的幅度（0 = 静态，旧行为）
	# ── 部署点经济旋钮（断箭式经济，Phase 1）──────────────────────
	# 敌方镜像经济只用这五个参数。PvE 难度分档 = 调档文件里这几个值，
	# 不再依赖对称自对弈评分（AI_TRAINING_REPORT 的结论是那个评分被座位支配）。
	"eco_initial": Vector2(300.0, 3000.0),    # 开局部署点（玩家侧默认 1200）
	"eco_base_rate": Vector2(2.0, 20.0),      # 基础收入（点/秒）
	"eco_sector_rate": Vector2(0.0, 6.0),     # 每占区追加收入（点/秒）
	"eco_buy_period": Vector2(5.0, 40.0),     # 购兵决策节流周期（秒）
	"eco_buy_threshold": Vector2(1.0, 3.0),   # 攒到「单价 × 门槛」才出手
}

## 默认值 = sector_command_ai.gd 改造前的硬编码常量。改动这里等于改动「不训练时的基线」，
## 必须同时在 AI_TRAINING_REPORT.md 里说明，否则基线一变，历史胜率就不可比了。
const DEFAULTS := {
	"army_period": 8.0,
	"division_period": 5.0,
	"regiment_period": 3.5,
	"scout_radius": 650.0,
	"intel_patience": 18.0,
	"staging_from_bridge": 430.0,
	"assemble_radius": 520.0,
	"assemble_target": 0.65,
	"assemble_patience": 12.0,
	"shape_seconds": 6.0,
	"breach_patience": 14.0,
	"seize_patience": 45.0,
	"fire_reach": 1500.0,
	"crossing_slots": 3.0,
	"scout_regiments": 2.0,
	"lane_offset": 110.0,
	"hurt_limit": 0.45,
	"attack_commit": 0.85,
	"defend_commit": 0.45,
	"doctrine_attack_ratio": 1.45,
	"doctrine_defend_ratio": 0.85,
	"reserve_threat_ratio": 1.05,
	"w_high": 0.30,
	"w_cover": 0.34,
	"w_conceal": 0.16,
	"w_slope": 0.20,
	"w_lane": 0.10,
	# 战术能力旋钮的默认值：全部等于「不启用时的旧行为」。
	"defense_echelon": 1.0,
	"defense_depth": 320.0,
	"strongpoint_cover": 0.34,
	"abandon_hold": 0.0,
	"counter_attack_ratio": 1.05,
	"counter_attack_delay": 0.0,
	"reserve_axis_weight": 0.0,
	"sector_sync": 0.0,
	"feint_scale": 0.0,
	"retreat_terrain": 0.0,
	"intel_adapt": 0.0,
	# 部署点经济默认值 = 与玩家侧 deployment_economy.gd 的出厂参数一致，
	# 保证「没调过档」时敌我经济同规，难度差异全部来自显式的档文件。
	"eco_initial": 1200.0,
	"eco_base_rate": 8.0,
	"eco_sector_rate": 1.5,
	"eco_buy_period": 15.0,
	"eco_buy_threshold": 1.6,
}

## 训练产物默认落点。开发/无头训练下 res:// 可写；导出后不可写，届时回退到 user://。
const DEFAULT_PATH := "res://config/ai_profile.json"
const USER_PATH := "user://ai_profile.json"
## 敌方（对抗模型）的档案落点。
##
## 为什么敌方要单独一份：目标是「让玩家觉得 AI 强」，而玩家的对手就是这一侧。
## 用同一份档案训两边，等于把提升对半分给了玩家自己的自动指挥 —— 玩家感受到的
## 对手强度只涨了一半。分开之后可以只把资源投在对手侧，并且能独立验证「敌方变强了」。
##
## 契约不变：文件缺失 / JSON 损坏 / 字段类型不对，一律安静回退到 DEFAULTS
## （见 load_or_default）。所以「没训过」与「训坏了」都不会让敌方 AI 失效。
const ENEMY_PATH := "res://config/ai_profile_enemy.json"

var values: Dictionary = {}


func _init() -> void:
	values = DEFAULTS.duplicate(true)


func get_value(key: String) -> float:
	return float(values.get(key, DEFAULTS.get(key, 0.0)))


func get_int(key: String) -> int:
	return int(round(get_value(key)))


func set_value(key: String, value: float) -> void:
	if not LIMITS.has(key):
		return
	var span: Vector2 = LIMITS[key]
	values[key] = clampf(value, span.x, span.y)


func keys() -> Array:
	return DEFAULTS.keys()


func to_dict() -> Dictionary:
	return values.duplicate(true)


## 从任意字典构造：缺项用默认值补齐、越界自动 clamp。损坏的档案因此永远不会让 AI 失效。
static func from_dict(data: Dictionary) -> RefCounted:
	var profile := new()
	for key in DEFAULTS:
		var name := str(key)
		# 值不是数字（被人手改坏、被别的工具写坏、类型写成了字符串）时用**出厂默认**，
		# 而不是让 float() 把非数字静默变成 0.0 —— 那会被 clamp 到区间下界，
		# 等于把一个极端值塞给 AI（实测：hurt_limit 写成 "垃圾" 会得到 0.18，
		# 也就是"只要掉两成血就撤"，而不是默认的 0.45）。
		# 缺项与坏值都不该让 AI 偏离出厂设定 —— 这是「损坏的档案永远不会让 AI 失效」的完整含义。
		if not data.has(name) or not (data[name] is float or data[name] is int):
			profile.set_value(name, DEFAULTS[name])
			continue
		profile.set_value(name, float(data[name]))
	return profile


## 随机扰动：`scale` 是相对区间宽度的标准差。走正态而不是均匀分布，
## 这样「小步微调」比「直接跳到区间边界」的概率高得多 —— 爬山才不会一开始就乱蹦。
func mutate(rng: RandomNumberGenerator, scale: float) -> RefCounted:
	var child := new()
	for key in DEFAULTS:
		var span: Vector2 = LIMITS[key]
		var width := span.y - span.x
		child.set_value(str(key), get_value(str(key)) + rng.randfn(0.0, 1.0) * width * scale)
	return child


## 两个档案的线性混合，用于「上一代最优 × 当前最优」的联赛式探索。
static func blend(a: RefCounted, b: RefCounted, t: float) -> RefCounted:
	var child := new()
	for key in DEFAULTS:
		var name := str(key)
		child.set_value(name, lerpf(a.get_value(name), b.get_value(name), t))
	return child


func duplicate_profile() -> RefCounted:
	return from_dict(values)


## 地形评分权重：指挥 AI 自己发起的每一次地形评估都显式传这份权重，
## 于是「地形偏好」也进了搜索空间，而不是写死在 terrain_tactics 里。
func terrain_weights() -> Dictionary:
	return {
		"high": get_value("w_high"),
		"cover": get_value("w_cover"),
		"conceal": get_value("w_conceal"),
		"slope": get_value("w_slope"),
		"lane": get_value("w_lane"),
	}


## 落盘。返回 false 表示写不进去（导出后的只读 res://），由调用方决定降级策略，
## 不在这里静默吞掉 —— 训练产物丢了而没人知道是最糟的结果。
func save(path := DEFAULT_PATH) -> bool:
	var target := path
	var directory := target.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		DirAccess.make_dir_recursive_absolute(directory)
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null and target == DEFAULT_PATH:
		target = USER_PATH
		file = FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(values, "  "))
	file.close()
	return true


## 读盘。文件缺失 / JSON 损坏 / 字段类型不对，一律安静回退到默认档案 ——
## AI 的可用性不能依赖一个文本文件是否被人手改坏。
static func load_or_default(path := DEFAULT_PATH) -> RefCounted:
	var target := path
	if not FileAccess.file_exists(target) and target == DEFAULT_PATH and FileAccess.file_exists(USER_PATH):
		target = USER_PATH
	if not FileAccess.file_exists(target):
		return new()
	var file := FileAccess.open(target, FileAccess.READ)
	if file == null:
		return new()
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		return new()
	return from_dict(parsed)


## 相对出厂默认的差异，只列真正改过的键。
##
## 用途：游戏启动时把「训练产物到底生效了什么」打到日志里。
## 为什么值得单独有这个函数：这份档案曾经沉默地失效过整整两轮 ——
## `command_ai.profile` 一直是出厂默认、`config/*.json` 只有训练器在读，
## 训练成果对玩家零影响，而日志里没有任何迹象。
## 「加载了」和「加载到的是训练值」必须是一眼可见的两件事，而不是靠人去比对文件。
func diff_from_defaults() -> Dictionary:
	var out := {}
	for key in DEFAULTS:
		var name := str(key)
		var current := get_value(name)
		if absf(current - float(DEFAULTS[name])) > 1e-6:
			out[name] = current
	return out


## 差异的一行摘要。空差异会明确写成「出厂默认」，而不是留一片空白让人去猜。
func describe_diff() -> String:
	var d := diff_from_defaults()
	if d.is_empty():
		return "出厂默认（与该键的 DEFAULTS 无差异）"
	var parts: Array[String] = []
	for key in d:
		parts.append("%s=%.3f" % [str(key), float(d[key])])
	return "%d 项差异：%s" % [d.size(), " ".join(parts)]


## 诊断/报告用的一行摘要。训练日志里用它区分「第几代、什么参数」。
func describe() -> String:
	return "army=%.1f reg=%.1f intel=%.0f asm=%.2f slots=%d seize=%.0f w=[%.2f/%.2f/%.2f/%.2f/%.2f]" % [
		get_value("army_period"), get_value("regiment_period"), get_value("intel_patience"),
		get_value("assemble_target"), get_int("crossing_slots"), get_value("seize_patience"),
		get_value("w_high"), get_value("w_cover"), get_value("w_conceal"),
		get_value("w_slope"), get_value("w_lane")]
