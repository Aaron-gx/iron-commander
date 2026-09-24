class_name MpMatch
extends RefCounted
## 多人模式规则集中地：阵营归属、部署区约束、单位归属校验、胜负条件、观战席上限。
##
## 纯静态工具类，无状态。所有判断在同一输入下各端结果必然一致 —— 这是锁步的前提
## （禁止依赖本端 UI 状态、时间或随机）。

const MODE_SINGLE := "single"
const MODE_COOP := "coop"
const MODE_PVP := "pvp"

const TEAM_RED := 0
const TEAM_BLUE := 1

const MAX_COMBATANTS := 8
const MAX_SPECTATORS := 4
const COOP_MAX_PLAYERS := 4
const PVP_MAX_PLAYERS := 4

## 合作战：每人一份标准出装（部署点数由兵种数量体现）
const COOP_LOADOUT := {
	"infantry_rifle": 3,
	"infantry_mg": 1,
	"infantry_mortar": 1,
	"engineer": 1,
}
## PvP：镜像对称的通用出装（红蓝使用同一张表 ⇒ 属性完全对等）
const PVP_LOADOUT := {
	"infantry_rifle": 2,
	"infantry_mg": 1,
	"infantry_at": 1,
	"light_tank": 1,
	"engineer": 1,
}


static func is_mp(mode: String) -> bool:
	return mode == MODE_COOP or mode == MODE_PVP


static func is_pvp(mode: String) -> bool:
	return mode == MODE_PVP


# ==================== 席位与阵营 ====================

## 参战玩家（按 peer_id 升序，保证各端名单顺序一致）。
static func combatants(players: Dictionary, mode: String = MODE_COOP) -> Array:
	var limit: int = PVP_MAX_PLAYERS if is_pvp(mode) else COOP_MAX_PLAYERS
	var out: Array = []
	var ids: Array = players.keys()
	ids.sort()
	for pid in ids:
		var p: Dictionary = players[pid]
		if bool(p.get("spectator", false)):
			continue
		out.append(int(pid))
		if out.size() >= limit:
			break
	return out


static func spectators(players: Dictionary) -> Array:
	var out: Array = []
	var ids: Array = players.keys()
	ids.sort()
	for pid in ids:
		if bool(players[pid].get("spectator", false)):
			out.append(int(pid))
	return out


static func team_of(players: Dictionary, peer_id: int) -> int:
	var p: Dictionary = players.get(peer_id, {})
	if p.has("team"):
		return int(p["team"])
	return int(p.get("side", 0))


static func is_spectator(players: Dictionary, peer_id: int) -> bool:
	var p: Dictionary = players.get(peer_id, {})
	return bool(p.get("spectator", false))


## 观战席是否还有空位（不占对战名额）。
static func can_add_spectator(players: Dictionary) -> bool:
	return spectators(players).size() < MAX_SPECTATORS


# ==================== 部署区 ====================

## 合作战：双方共用西侧条带（与单机部署区完全一致，零回归）。
## PvP：红方西侧、蓝方东侧，严格镜像。
static func deploy_zone(team: int, mode: String) -> Rect2i:
	var w := 6
	var h := BattleMap.MAP_H - 4
	if is_pvp(mode) and team == TEAM_BLUE:
		return Rect2i(BattleMap.MAP_W - 1 - w, 2, w, h)
	return Rect2i(1, 2, w, h)


static func tile_in_deploy_zone(tile: Vector2i, team: int, mode: String) -> bool:
	return deploy_zone(team, mode).has_point(tile)


# ==================== 出装与敌军 ====================

static func loadout(mode: String, side: int = 0) -> Dictionary:
	var base: Dictionary = PVP_LOADOUT if is_pvp(mode) else COOP_LOADOUT
	return base.duplicate()


## 增强版敌军：随参战人数与难度提升（合作战专用；PvP 无 AI）。
static func enemy_force(combatant_count: int, difficulty: int) -> Dictionary:
	var extra := maxi(0, combatant_count - 1)
	var diff := clampi(difficulty, 1, 5) - 1
	var force := {
		"infantry_rifle": 2 + extra + diff,
		"infantry_mg": 1 + int(extra / 2) + int(diff / 2),
	}
	if difficulty >= 3:
		force["infantry_at"] = 1 + int(diff / 3)
	if combatant_count >= 3 and difficulty >= 4:
		force["light_tank"] = 1
	return force


# ==================== 单位归属 ====================

## 玩家只能指挥自己放置的单位（AI 单位 owner=0，任何玩家都不可指挥）。
static func owns_unit(unit, sender: int) -> bool:
	if unit == null:
		return false
	return int(unit.owner_peer) == sender and sender > 0


# ==================== 胜负 ====================

## 合作战：1 = 胜利（全灭敌军）、2 = 失败（全队出局）、0 = 继续。
static func coop_outcome(enemy_alive: int, players_alive: Dictionary) -> int:
	if enemy_alive <= 0:
		return 1
	var total := 0
	for k in players_alive.keys():
		total += int(players_alive[k])
	if total <= 0:
		return 2
	return 0


## PvP：返回 -1 = 继续，0/1 = 获胜方阵营，-2 = 同时全灭（平局）。
static func pvp_winner(alive_by_team: Dictionary) -> int:
	var red: int = int(alive_by_team.get(TEAM_RED, 0))
	var blue: int = int(alive_by_team.get(TEAM_BLUE, 0))
	if red <= 0 and blue <= 0:
		return -2
	if blue <= 0:
		return TEAM_RED
	if red <= 0:
		return TEAM_BLUE
	return -1


# ==================== 开局阵营分配（主机执行） ====================

static func assign_sides(mode: String, ids: Array) -> Dictionary:
	var sides: Dictionary = {}
	for i in ids.size():
		if is_pvp(mode):
			sides[int(ids[i])] = TEAM_BLUE if i % 2 == 1 else TEAM_RED
		else:
			sides[int(ids[i])] = TEAM_RED
	return sides
