extends RefCounted
## 断箭式部署点经济 —— 取代旧「支援点 + 四资源征调」的单一军事货币。
##
## 还原《断箭》(Broken Arrow) 的经济规则：
##   · 收入 = (基础速率 + 每占区加成) × max(地板, 1 - 已部署价值 / 卡组总值)
##     —— 场上部队越多收入越低，玩家在「扩张压制」与「保收入续航」之间取舍；
##   · 单位被击毁后其价值从「已部署」退回，收入随之恢复；
##   · 购兵、支援能力、征调全部从同一口池子支出。
##
## Phase 1 过渡约定：现有关卡开局双方就各有一支编制完整的大军，若把初始兵力
## 折进「已部署价值」，收入从第一秒就贴地板。因此本阶段只统计「购买进场」的
## 单位；Phase 2 卡组化遭遇战里初始波同样是花部署点买出来的，统计自然全量。

## 收入地板：满编时收入不再继续下降，保底 20% —— 否则僵局局永远翻不了盘。
const INCOME_FLOOR := 0.2

## 占领一个据点的一次性奖励默认值（承接旧版 +35 支援点的正反馈节奏）。
const DEFAULT_CAPTURE_BONUS := 35.0

## Phase 2 卡组接入前的默认卡组总值。它只是收入衰减的分母，不是购买上限。
const DEFAULT_DECK_VALUE := 8000.0

## 旧支援能力的成本换算：旧表按「上限 200、涓流 0.5/秒」标价，新经济收入是
## 旧涓流的十几倍，不放大成本的话支援能力会变成无限泉水。×10 保持相对节奏。
const SUPPORT_COST_SCALE := 10.0

## 购兵价目（部署点）。Phase 2 移交 data/unit_categories.json 全谱系管理，
## Phase 1 先覆盖基地征调已有的四种与敌方 AI 镜像购兵。
const POINT_COSTS := {
	"supply": 40.0,
	"apc": 90.0,
	"tank": 140.0,
	"attack_plane": 320.0,
}

var points: float
var deck_value: float
var deployed_value := 0.0
var base_rate: float
var sector_rate: float
var sector_bonus: float
var cap: float
var sectors_held := 0


func _init(initial := 1200.0, deck := DEFAULT_DECK_VALUE, rate := 8.0,
		sector := 1.5, bonus := DEFAULT_CAPTURE_BONUS, max_points := 9999.0) -> void:
	points = initial
	deck_value = maxf(1.0, deck)
	base_rate = rate
	sector_rate = sector
	sector_bonus = bonus
	cap = max_points


func income_rate() -> float:
	return (base_rate + sector_rate * sectors_held) \
			* maxf(INCOME_FLOOR, 1.0 - deployed_value / deck_value)


func step(dt: float) -> void:
	points = minf(cap, points + income_rate() * dt)


func can_afford(cost: float) -> bool:
	return points >= cost


func spend(cost: float) -> bool:
	if points < cost:
		return false
	points -= cost
	return true


## 购买的单位进场：把价值计入「已部署」，收入开始衰减。
func commit_deployed(cost: float) -> void:
	deployed_value += maxf(0.0, cost)


## 单位被击毁：价值退回，收入恢复 —— 《断箭》里打掉敌人的部队就是在
## 削它的经济续航，这也是压制打法的收益来源。
func refund_deployed(cost: float) -> void:
	deployed_value = maxf(0.0, deployed_value - maxf(0.0, cost))


## 占领据点的一次性奖励（承接旧版 +35 支援点的正反馈节奏）。
func on_capture() -> void:
	points = minf(cap, points + sector_bonus)


func set_sectors_held(count: int) -> void:
	sectors_held = maxi(0, count)


func describe() -> String:
	return "部署点 %.0f · 收入 %.1f/秒（占区 %d）" % [points, income_rate(), sectors_held]
