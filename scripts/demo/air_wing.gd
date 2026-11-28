extends RefCounted
## 断箭式固定翼出击制（air wing）。
##
## 购入的攻击机停在机场待命（GROUND）；接到出击指令（遭遇战支援菜单呼叫，或
## 选中飞机直接下令）后飞临目标区交战（SORTIE）；滞空到时或弹药见底则返航（RTB），
## 回到机场圈后整备（REARM：冷却 + 弹药重置）再回到待命。被击落即损失该机 ——
## 卡组份数在购买时已扣，坠机 = 这份 availability 永久消耗，符合《断箭》的飞机循环：
## 飞机是可重复出击的资产，而不是一次性技能。
##
## 飞行本身复用既有 Flight.autopilot（含燃油、坠机与地形前瞻），本模块只管状态机。

const SORTIE_SECONDS := 45.0   # 滞空交战时长（弹药耗尽会提前返航）
const REARM_SECONDS := 45.0    # 落地整备冷却
const AIRFIELD_RADIUS := 400.0 # 返航落地判定圈

var battle: Node3D
## squad_id -> {state: GROUND/SORTIE/RTB/REARM, timer, target}
var planes: Dictionary = {}


func _init(b: Node3D = null) -> void:
	battle = b


func register(id: int) -> void:
	planes[id] = {"state": "GROUND", "timer": 0.0, "target": Vector3.ZERO}


func unregister(id: int) -> void:
	planes.erase(id)


func state_of(id: int) -> String:
	return str(planes.get(id, {}).get("state", ""))


func ready_count() -> int:
	var count := 0
	for id in planes:
		if str(planes[id]["state"]) == "GROUND":
			count += 1
	return count


## 出击：调一架待命飞机飞往目标区。返回起飞的 squad id（-1 = 无机可用）。
func sortie(target: Vector3) -> int:
	for id in planes:
		var plane: Dictionary = planes[id]
		if str(plane["state"]) != "GROUND":
			continue
		var u: Dictionary = battle.squads[id]
		if not u.alive:
			continue
		plane["state"] = "SORTIE"
		plane["timer"] = SORTIE_SECONDS
		plane["target"] = target
		u.state = "出击 · 飞赴目标区"
		battle.route(u, target)
		return id
	return -1


func step(dt: float) -> void:
	if planes.is_empty() or battle == null:
		return
	var home: Vector3 = battle.airfield(true)
	for id in planes.keys():
		var plane: Dictionary = planes[id]
		var u: Dictionary = battle.squads[id]
		if not u.alive:
			# 坠机除名：availability 在购入时已扣，这里不再找补。
			planes.erase(id)
			continue
		match str(plane["state"]):
			"GROUND":
				# 玩家直接给飞机下命令（不走支援菜单）同样视为一次出击。
				if u.waypoint < u.path.size():
					plane["state"] = "SORTIE"
					plane["timer"] = SORTIE_SECONDS
					plane["target"] = u.path[u.path.size() - 1]
					u.state = "出击"
			"SORTIE":
				plane["timer"] = float(plane["timer"]) - dt
				if float(plane["timer"]) <= 0.0 or int(u.get("reserve", 0)) <= 24:
					plane["state"] = "RTB"
					battle.route(u, home)
					u.state = "弹药耗尽 · 返航"
			"RTB":
				# 回到场圈即转入整备；整备期间 autopilot 的「绕场待命」正好是起落航线。
				if battle._flat_distance(u.node.position, home) < AIRFIELD_RADIUS:
					plane["state"] = "REARM"
					plane["timer"] = REARM_SECONDS
					u.state = "整备中"
			"REARM":
				plane["timer"] = float(plane["timer"]) - dt
				if float(plane["timer"]) <= 0.0:
					plane["state"] = "GROUND"
					battle.Weapons.initialize(u)
					u.state = "待命"
