class_name EnemyAI
extends Node
## 敌方基础 AI：警戒 → 发现/受击 → 武器组原地射击 / 步兵推进

var map: BattleMap
var units: Array[Unit] = []
var active := false
var alerted := false
var last_known_player_pos := Vector2.ZERO

# ==================== 多人 / 确定性 ====================
## 本对局上下文：用于固定顺序遍历（替代 get_nodes_in_group）
var ctx: SimContext = null
## true 时不由 _process 自驱，改由固定 tick 调用 sim_step()
var sim_driven := false
## 本 AI 的敌对阵营（合作战 = 0 即玩家方；PvP 下 AI 停用）
var target_team := Unit.Team.PLAYER

var _think_timer := 0.0


func setup(p_map: BattleMap) -> void:
	map = p_map


func activate(p_units: Array) -> void:
	units.assign(p_units)
	active = true
	alerted = false


func _process(delta: float) -> void:
	if sim_driven:
		return
	sim_step(delta)


## 固定 tick 决策节拍：0.4s 恰为 4 个 10Hz tick，保证各端 AI 行为一致。
func sim_step(delta: float) -> void:
	if not active or units.is_empty():
		return
	_think_timer -= delta
	if _think_timer > 0.0:
		return
	_think_timer = 0.4
	_think()


func _think() -> void:
	# 清理已阵亡/已释放的单位引用
	for i in range(units.size() - 1, -1, -1):
		var u = units[i]
		if u == null or not is_instance_valid(u) or u.dead:
			units.remove_at(i)
	var players := _alive_players()
	if players.is_empty():
		return
	for u in units:
		if not u.dead and u.under_fire > 0.0:
			alerted = true
			last_known_player_pos = u.position
			break
	for u in units:
		if u.dead:
			continue
		for p in players:
			if u.position.distance_to(p.position) <= (u.def.sight_range + 1.0) * BattleMap.TILE:
				alerted = true
				last_known_player_pos = p.position
				break
		if alerted and u.under_fire > 0.0:
			break
	if not alerted:
		return
	for u in units:
		if u.dead:
			continue
		_unit_think(u, players)


func _unit_think(u: Unit, players: Array) -> void:
	# 坦克：冲锋接敌，优先摧毁玩家载具
	if u.is_vehicle() and u.def.id != "supply_truck":
		_tank_think(u, players)
		return
	# 补给车：跟随大部队后方，遇敌脱离
	if u.def.id == "supply_truck":
		_truck_think(u, players)
		return
	if u._target_valid():
		_check_mortar_retreat(u, players)
		return
	var nearest: Unit = null
	var nd := INF
	for p in players:
		var d := u.position.distance_to(p.position)
		if d < nd:
			nd = d
			nearest = p
	if nearest == null:
		return
	var detect := (u.def.sight_range + 1.0) * BattleMap.TILE
	var is_weapon_team := u.def.id != "infantry_rifle"
	if nd <= detect:
		u.order_attack(nearest)
		if is_weapon_team:
			u.hold = true  # 机枪/迫击炮/反坦克占领阵地，不追击
	else:
		if not is_weapon_team:
			u.order_move(last_known_player_pos, true)
	# 迫击炮射程外：前移至炮击距离（机枪组原地守备）
	if u.def.id == "infantry_mortar" and not u._is_moving():
		var max_range := 0.0
		for w in u.weapons:
			max_range = maxf(max_range, w.max_range)
		if nd > max_range * BattleMap.TILE:
			var dir := (u.position - nearest.position).normalized()
			if dir.length() < 0.01:
				dir = Vector2.LEFT
			u.order_move(nearest.position + dir * max_range * 0.8 * BattleMap.TILE, true)
	_check_mortar_retreat(u, players)


func _tank_think(u: Unit, players: Array) -> void:
	if u._target_valid():
		return
	# 优先攻击玩家载具，其次最近软目标
	var best: Unit = null
	var best_score := -INF
	for p in players:
		var score := -u.position.distance_to(p.position) / BattleMap.TILE
		if p.is_vehicle():
			score += 8.0
		if score > best_score:
			best_score = score
			best = p
	if best != null:
		u.order_attack(best)
		return
	# 未接敌：向最后已知玩家位置推进
	if alerted:
		u.order_move(last_known_player_pos, true)


func _truck_think(u: Unit, players: Array) -> void:
	# 遇敌脱离
	var nearest: Unit = null
	var nd := INF
	for p in players:
		var d := u.position.distance_to(p.position)
		if d < nd:
			nd = d
			nearest = p
	if nearest != null and nd < 6.0 * BattleMap.TILE:
		var away := (u.position - nearest.position).normalized()
		if away.length() < 0.01:
			away = Vector2.RIGHT
		u.order_move(u.position + away * 5.0 * BattleMap.TILE)
		return
	# 跟随友军大部队后方（敌军居东，后方为东侧）
	var centroid := Vector2.ZERO
	var combat_units := 0
	for f in _units():
		if f == null or f.dead or int(f.team) == target_team or f == u or f.def.id == "supply_truck":
			continue
		centroid += f.position
		combat_units += 1
	if combat_units == 0:
		return
	centroid /= float(combat_units)
	var dest := centroid + Vector2(4.5, 0.0) * BattleMap.TILE
	dest.x = clampf(dest.x, 40.0, BattleMap.MAP_W * BattleMap.TILE - 40.0)
	dest.y = clampf(dest.y, 40.0, BattleMap.MAP_H * BattleMap.TILE - 40.0)
	if u.position.distance_to(dest) > 3.5 * BattleMap.TILE and not u._is_moving():
		u.order_move(dest)


## `players` 由 `_think()` 一次算好后透传，避免每个单位都重新做一次 O(n) 全表扫描。
func _check_mortar_retreat(u: Unit, players: Array) -> void:
	if u.def.id != "infantry_mortar":
		return
	if players.is_empty():
		return
	var nearest: Unit = null
	var nd := INF
	for p in players:
		var d := u.position.distance_to(p.position)
		if d < nd:
			nd = d
			nearest = p
	if nd < 2.3 * BattleMap.TILE and not u._is_moving():
		var away := (u.position - nearest.position).normalized()
		if away.length() < 0.01:
			away = Vector2.RIGHT
		u.order_move(u.position + away * 4.0 * BattleMap.TILE)


func _alive_players() -> Array:
	var list: Array = []
	for u in _units():
		if u != null and not u.dead and int(u.team) == target_team:
			list.append(u)
	return list


## 固定顺序的单位遍历源（多人下按 net_id 升序，各端一致）。
func _units() -> Array:
	if ctx != null:
		return ctx.units_sorted()
	return get_tree().get_nodes_in_group("units")
