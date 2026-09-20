class_name Fog
extends Node2D
## 战争迷雾：三态（未知=全黑 / 已探索=地形可见敌军隐藏 / 可见=完整显示）
## 射线投射法计算视野，森林/建筑阻挡视线，高地每级+2视野并可俯视低矮障碍

const IsoRenderer = preload("res://scripts/battle/iso_renderer.gd")

enum State { UNKNOWN = 0, EXPLORED = 1, VISIBLE = 2 }

const RAY_STEP_DEG := 5.0
const UPDATE_INTERVAL := 0.3

var map: BattleMap
var enabled := true
var states: Array[int] = []
var sight_bonus := 0.0        # 侦察本能等加成
var sight_mult := 1.0         # 天气修正
var extra_reveals: Array = [] # 空中侦察等临时揭示区域 [{pos, radius, until}]
var _timer := 0.0
var _player_cache: Array = []


func setup(p_map: BattleMap) -> void:
	map = p_map
	states.resize(BattleMap.MAP_W * BattleMap.MAP_H)
	states.fill(State.EXPLORED)
	z_index = -4


func _process(delta: float) -> void:
	if not enabled or map == null:
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = UPDATE_INTERVAL
		refresh()
	# 临时揭示区域过期
	var now := Time.get_ticks_msec() / 1000.0
	for i in range(extra_reveals.size() - 1, -1, -1):
		if extra_reveals[i]["until"] <= now:
			extra_reveals.remove_at(i)
	queue_redraw()


func refresh() -> void:
	if states.is_empty():
		return
	# 可见 → 已探索
	for i in states.size():
		if states[i] == State.VISIBLE:
			states[i] = State.EXPLORED
	_player_cache.clear()
	for n in get_tree().get_nodes_in_group("units"):
		var u := n as Unit
		if u != null and not u.dead and u.team == Unit.Team.PLAYER:
			_player_cache.append(u)
	for u in _player_cache:
		_reveal_from_unit(u)
	_reveal_extras()
	_update_enemy_visibility()


func _reveal_from_unit(u: Unit) -> void:
	var origin := map.world_to_tile(u.position)
	var my_height := map.height_at(origin)
	var sight: float = (u.def.sight_range + sight_bonus + my_height * 2.0) * sight_mult
	sight = maxf(sight, 1.5)
	var sight_int := int(ceil(sight))
	for deg in range(0, 360, int(RAY_STEP_DEG)):
		var dir := Vector2.from_angle(deg_to_rad(deg))
		for step in range(1, sight_int + 1):
			var check := origin + Vector2i(int(round(dir.x * step)), int(round(dir.y * step)))
			if not map.in_bounds(check):
				break
			_set_visible(check)
			var t := map.terrain_at(check)
			if t.blocks_sight:
				# 高处可以俯视低矮障碍物
				if my_height <= t.height + 1:
					break
			if map.height_at(check) > my_height + 1:
				break  # 更高的地形挡住射线


func _reveal_extras() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for r in extra_reveals:
		if r["until"] <= now:
			continue
		var c := map.world_to_tile(r["pos"])
		var rad := int(ceil(r["radius"]))
		for y in range(c.y - rad, c.y + rad + 1):
			for x in range(c.x - rad, c.x + rad + 1):
				var t := Vector2i(x, y)
				if map.in_bounds(t) and (Vector2(t) - Vector2(c)).length() <= rad:
					_set_visible(t)


func _set_visible(c: Vector2i) -> void:
	states[c.y * BattleMap.MAP_W + c.x] = State.VISIBLE


func is_visible_tile(c: Vector2i) -> bool:
	if not enabled or not map.in_bounds(c):
		return not enabled
	return states[c.y * BattleMap.MAP_W + c.x] == State.VISIBLE


func is_visible_world(p: Vector2) -> bool:
	return is_visible_tile(map.world_to_tile(p))


func is_explored_tile(c: Vector2i) -> bool:
	if not enabled or not map.in_bounds(c):
		return true
	return states[c.y * BattleMap.MAP_W + c.x] != State.UNKNOWN


func reveal_area(pos: Vector2, radius: float, duration: float) -> void:
	extra_reveals.append({
		"pos": pos, "radius": radius,
		"until": Time.get_ticks_msec() / 1000.0 + duration,
	})


func reveal_circle(pos: Vector2, radius: float, duration: float) -> void:
	reveal_area(pos, radius, duration)


func _update_enemy_visibility() -> void:
	for n in get_tree().get_nodes_in_group("units"):
		var u := n as Unit
		if u == null or u.dead:
			continue
		if u.team != Unit.Team.ENEMY:
			continue
		u.visible = is_visible_world(u.position)


func _draw() -> void:
	if not enabled or states.is_empty():
		return
	var parent_node := get_parent()
	if parent_node != null and parent_node.get("phase") == 0:
		return # 部署阶段让玩家清晰观察全图与部署区
	var unknown := Color(0.06, 0.05, 0.04, 0.72)
	var explored := Color(0.10, 0.08, 0.06, 0.20)
	for y in BattleMap.MAP_H:
		for x in BattleMap.MAP_W:
			var s: int = states[y * BattleMap.MAP_W + x]
			if s == State.VISIBLE:
				continue
			var col := unknown if s == State.UNKNOWN else explored
			var center := IsoRenderer.grid_to_screen(x, y)
			var pts := IsoRenderer.get_iso_diamond_points(float(IsoRenderer.HALF_W), float(IsoRenderer.HALF_H))
			for i in pts.size():
				pts[i] += center
			draw_colored_polygon(pts, col)
