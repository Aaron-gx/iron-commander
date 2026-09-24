class_name Fog
extends Node2D
## 战争迷雾：三态（未知=全黑 / 已探索=地形可见敌军隐藏 / 可见=完整显示）
## 射线投射法计算视野，森林/建筑阻挡视线，高地每级+2视野并可俯视低矮障碍
##
## 多人改造（最小侵入）：
## - `view_team`：本端可见阵营。合作战=0（队友互见、AI 被雾遮）；PvP 红端=0、蓝端=1。
##   各端只算自己阵营的视野 ⇒ 天然信息不对称，无需同步迷雾。
## - `spectator_see_all`：观战者上帝视角，直接全图可见。
## - 计时改用确定性累加 `_elapsed`（原 `Time.get_ticks_msec()` 是挂钟，跨端不一致）。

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

# ==================== 多人 / 确定性 ====================
var ctx: SimContext = null
var view_team := Unit.Team.PLAYER
## 索敌迷雾过滤使用的阵营。单机/合作战 = 0（各端一致）；
## PvP 下为 -1（禁用过滤）—— 因为每端只算自己阵营的迷雾，若索敌依赖它，
## 两端对「谁看得见谁」的判断会不同，锁步必然漂移。信息不对称保留在渲染层。
var target_filter_team := Unit.Team.PLAYER
var spectator_see_all := false
var sim_driven := false

var _timer := 0.0
var _elapsed := 0.0
var _player_cache: Array = []
## 上一次实际重绘时的可见性快照（PackedByteArray，逐格 int）。refresh() 后与之比对，
## 只有可见性真的变化才 queue_redraw() —— 避免每帧无条件重绘整张 40×30 迷雾网格。
var _drawn_states := PackedByteArray()


func setup(p_map: BattleMap) -> void:
	map = p_map
	states.resize(BattleMap.MAP_W * BattleMap.MAP_H)
	states.fill(State.EXPLORED)
	z_index = -4


func _process(delta: float) -> void:
	if sim_driven:
		return
	sim_step(delta)


func sim_step(delta: float) -> void:
	if not enabled or map == null:
		return
	_elapsed += delta
	_timer -= delta
	if _timer <= 0.0:
		_timer = UPDATE_INTERVAL
		refresh()
	# 临时揭示区域过期（确定性时钟）
	for i in range(extra_reveals.size() - 1, -1, -1):
		if float(extra_reveals[i]["until"]) <= _elapsed:
			extra_reveals.remove_at(i)
	# 注意：不在此处无条件 queue_redraw()。可见性只在 refresh()（0.3s 节拍）中改变，
	# 由 refresh() 比对快照后按需重绘。


func refresh() -> void:
	if states.is_empty():
		return
	if spectator_see_all:
		states.fill(State.VISIBLE)
		for u in _units():
			u.visible = not u.dead
		return
	# 可见 → 已探索
	for i in states.size():
		if states[i] == State.VISIBLE:
			states[i] = State.EXPLORED
	_player_cache.clear()
	for u in _units():
		if not u.dead and int(u.team) == view_team:
			_player_cache.append(u)
	for u in _player_cache:
		_reveal_from_unit(u)
	_reveal_extras()
	_update_unit_visibility()
	if _pack_states() != _drawn_states:
		_drawn_states = _pack_states()
		queue_redraw()


## 把 states 打包成紧凑字节数组，用于 refresh() 后的变化比对（40×30=1200 字节/次，0.3s 一次）。
func _pack_states() -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(states.size())
	for i in states.size():
		out[i] = states[i]
	return out


func _units() -> Array:
	if ctx != null:
		return ctx.units_sorted()
	return get_tree().get_nodes_in_group("units")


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
	for r in extra_reveals:
		if float(r["until"]) <= _elapsed:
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
	if spectator_see_all:
		return true
	if not enabled or not map.in_bounds(c):
		return not enabled
	return states[c.y * BattleMap.MAP_W + c.x] == State.VISIBLE


func is_visible_world(p: Vector2) -> bool:
	return is_visible_tile(map.world_to_tile(p))


func is_explored_tile(c: Vector2i) -> bool:
	if spectator_see_all:
		return true
	if not enabled or not map.in_bounds(c):
		return true
	return states[c.y * BattleMap.MAP_W + c.x] != State.UNKNOWN


func reveal_area(pos: Vector2, radius: float, duration: float) -> void:
	extra_reveals.append({
		"pos": pos, "radius": radius,
		"until": _elapsed + duration,
	})


func reveal_circle(pos: Vector2, radius: float, duration: float) -> void:
	reveal_area(pos, radius, duration)


## 己方单位常显；敌方单位仅在进入本方视野时可见。
func _update_unit_visibility() -> void:
	for u in _units():
		if int(u.team) == view_team:
			u.visible = not u.dead
		else:
			u.visible = (not u.dead) and is_visible_world(u.position)


func _draw() -> void:
	if not enabled or states.is_empty() or spectator_see_all:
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
