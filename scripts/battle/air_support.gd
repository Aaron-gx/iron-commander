class_name AirSupport
extends Node2D
## 空军与海军支援系统（符合 01-兵种与武器.md 六与 08-开发计划.md Phase 4）
## 侦察机侦察、攻击机俯冲扫射、轰炸机地毯轰炸、海军舰炮支援

signal air_mission_started(mission_type: String)
signal air_mission_ended(mission_type: String)

enum AirMission { NONE, RECON, STRAFE, BOMB, NAVAL }

var map: BattleMap
var fx: Effects
var fog: Fog
var active_runs: Array[Dictionary] = [] # [{type, start_pos, end_pos, progress, speed, weapon, target_pos, ...}]

var recon_cooldown := 0.0
var strafe_cooldown := 0.0
var bomb_cooldown := 0.0
var naval_cooldown := 0.0

var naval_available := false
var air_available := true

# ==================== 多人 / 确定性 ====================
var ctx: SimContext = null
var rng: SyncRNG = SyncRNG.new()
var sim_driven := false
## 呼叫方阵营：决定支援武器的命中过滤与曳光弹颜色（PvP 下红蓝各自呼叫）
var call_team := Unit.Team.PLAYER
## 舰炮延迟落弹调度（替代原 SceneTreeTimer，保证跨端一致）
var _naval_pending: Array = []  # [{t:float, pos:Vector2, radius:float}]


func setup(p_map: BattleMap, p_fx: Effects, p_fog: Fog) -> void:
	map = p_map
	fx = p_fx
	fog = p_fog
	z_index = 80 # 高于地面单位和特效


func _process(delta: float) -> void:
	if sim_driven:
		return
	sim_step(delta)


func sim_step(delta: float) -> void:
	recon_cooldown = maxf(0.0, recon_cooldown - delta)
	strafe_cooldown = maxf(0.0, strafe_cooldown - delta)
	bomb_cooldown = maxf(0.0, bomb_cooldown - delta)
	naval_cooldown = maxf(0.0, naval_cooldown - delta)

	_update_naval_pending(delta)

	if active_runs.is_empty():
		return

	for i in range(active_runs.size() - 1, -1, -1):
		var run := active_runs[i]
		run["progress"] += delta * float(run["speed"])
		var p: float = float(run["progress"])

		# 攻击机扫射
		if run["type"] == AirMission.STRAFE:
			_update_strafe(run, delta)
		# 轰炸机投弹
		elif run["type"] == AirMission.BOMB:
			_update_bomb(run, delta)
		# 侦察机揭示
		elif run["type"] == AirMission.RECON:
			_update_recon(run)

		if p >= 1.0:
			air_mission_ended.emit(String(run["name"]))
			active_runs.remove_at(i)

	queue_redraw()


func _update_naval_pending(delta: float) -> void:
	if _naval_pending.is_empty():
		return
	for i in range(_naval_pending.size() - 1, -1, -1):
		var s: Dictionary = _naval_pending[i]
		s["t"] = float(s["t"]) - delta
		if float(s["t"]) > 0.0:
			continue
		_naval_pending.remove_at(i)
		_detonate_naval(s)


func _detonate_naval(s: Dictionary) -> void:
	if map == null:
		return
	var target_pos: Vector2 = s["pos"]
	var radius: float = s["radius"]
	var splash_pos := target_pos + Vector2(rng.randf_range(-60, 60), rng.randf_range(-60, 60))
	fx.explosion(splash_pos, radius)
	AudioManager.play("explosion", 0.0)
	var weapon := DataLoader.get_weapon("naval_shell")
	for u in _units():
		if u == null or u.dead or int(u.team) == call_team:
			continue
		var d: float = (u as Unit).position.distance_to(splash_pos)
		if d <= radius:
			var falloff := 1.0 - d / maxf(radius, 1.0)
			u.add_suppression(80.0 * falloff)
			u.take_damage(maxi(15, int(weapon.damage_hard * falloff)), null)


## 固定顺序的单位遍历源（多人下按 net_id 升序，各端一致）。
func _units() -> Array:
	if ctx != null:
		return ctx.units_sorted()
	return get_tree().get_nodes_in_group("units")


func can_call_recon() -> bool:
	return air_available and recon_cooldown <= 0.0


func can_call_strafe() -> bool:
	return air_available and strafe_cooldown <= 0.0


func can_call_bomb() -> bool:
	return air_available and bomb_cooldown <= 0.0


func can_call_naval() -> bool:
	return naval_available and naval_cooldown <= 0.0


## 呼叫空中侦察（大范围揭示迷雾）
func call_recon(target_pos: Vector2) -> bool:
	if not can_call_recon():
		return false
	recon_cooldown = 45.0
	var from := Vector2(-200, target_pos.y - 150)
	var to := Vector2(map.MAP_W * BattleMap.TILE + 200, target_pos.y + 150)
	active_runs.append({
		"name": "recon",
		"type": AirMission.RECON,
		"from": from,
		"to": to,
		"target": target_pos,
		"progress": 0.0,
		"speed": 0.35, # 约3秒穿过战场
		"revealed": false
	})
	AudioManager.play("command", -4.0)
	air_mission_started.emit("空中侦察机出击")
	return true


## 呼叫对地攻击机（俯冲扫射通道）
func call_strafe(target_pos: Vector2) -> bool:
	if not can_call_strafe():
		return false
	strafe_cooldown = 50.0
	var from := Vector2(-200, target_pos.y - 80)
	var to := Vector2(map.MAP_W * BattleMap.TILE + 200, target_pos.y + 80)
	active_runs.append({
		"name": "strafe",
		"type": AirMission.STRAFE,
		"from": from,
		"to": to,
		"target": target_pos,
		"progress": 0.0,
		"speed": 0.40,
		"fired_shots": 0,
		"max_shots": 12,
		"shot_timer": 0.0
	})
	AudioManager.play("mg", -2.0)
	air_mission_started.emit("攻击机俯冲扫射")
	return true


## 呼叫重型轰炸机（地毯式轰炸）
func call_bomb(target_pos: Vector2) -> bool:
	if not can_call_bomb():
		return false
	bomb_cooldown = 70.0
	var from := Vector2(-200, target_pos.y)
	var to := Vector2(map.MAP_W * BattleMap.TILE + 200, target_pos.y)
	active_runs.append({
		"name": "bomb",
		"type": AirMission.BOMB,
		"from": from,
		"to": to,
		"target": target_pos,
		"progress": 0.0,
		"speed": 0.25, # 稳重飞行
		"dropped": 0,
		"total_bombs": 5,
		"drop_timer": 0.0
	})
	AudioManager.play("alert", -4.0)
	air_mission_started.emit("轰炸机编队地毯轰炸")
	return true


## 呼叫海军舰炮支援（限时大口径炮火）
func call_naval(target_pos: Vector2) -> bool:
	if not can_call_naval():
		return false
	naval_cooldown = 60.0
	AudioManager.play("explosion", -2.0)
	fx.order_marker(target_pos, Color(0.2, 0.6, 1.0))
	fx.text_popup(target_pos, "舰炮校射中！", Color(0.3, 0.8, 1.0))
	air_mission_started.emit("战列舰巨炮齐射")

	# 延迟落弹 3 发（确定性调度，不用 SceneTreeTimer）
	for i in 3:
		_naval_pending.append({
			"t": 1.2 + i * 0.5,
			"pos": target_pos,
			"radius": 4.0 * BattleMap.TILE,
		})
	return true


func _update_recon(run: Dictionary) -> void:
	if not run["revealed"] and run["progress"] >= 0.4:
		run["revealed"] = true
		if fog != null:
			fog.reveal_circle(run["target"], 12.0, 35.0)
			fx.text_popup(run["target"], "视野大范围揭示！", Color(0.3, 0.9, 1.0))


func _update_strafe(run: Dictionary, delta: float) -> void:
	run["shot_timer"] -= delta
	if run["progress"] >= 0.3 and run["progress"] <= 0.8 and run["fired_shots"] < run["max_shots"]:
		if run["shot_timer"] <= 0.0:
			run["shot_timer"] = 0.06
			run["fired_shots"] += 1
			var pos := (run["from"] as Vector2).lerp(run["to"] as Vector2, run["progress"])
			var ground_hit := pos + Vector2(rng.randf_range(-20, 20), 40 + rng.randf_range(-15, 15))
			fx.tracer(pos, ground_hit, call_team)
			fx.hit_spark(ground_hit)
			# 伤害扫荡
			for u in _units():
				if u != null and not u.dead and int(u.team) != call_team:
					if u.position.distance_to(ground_hit) <= 2.2 * BattleMap.TILE:
						u.add_suppression(25.0)
						u.take_damage(rng.randi_range(6, 14), null)


func _update_bomb(run: Dictionary, delta: float) -> void:
	run["drop_timer"] -= delta
	if run["progress"] >= 0.35 and run["progress"] <= 0.75 and run["dropped"] < run["total_bombs"]:
		if run["drop_timer"] <= 0.0:
			run["drop_timer"] = 0.16
			run["dropped"] += 1
			var drop_pos := (run["from"] as Vector2).lerp(run["to"] as Vector2, run["progress"])
			var ground_impact := drop_pos + Vector2(rng.randf_range(-30, 30), 60 + rng.randf_range(-20, 20))
			var weapon := DataLoader.get_weapon("air_bomb")
			fx.explosion(ground_impact, 3.0 * BattleMap.TILE)
			AudioManager.play("explosion", -4.0)
			for u in _units():
				if u != null and not u.dead and int(u.team) != call_team:
					var d: float = (u as Unit).position.distance_to(ground_impact)
					if d <= 3.0 * BattleMap.TILE:
						var falloff := 1.0 - d / (3.0 * BattleMap.TILE)
						u.add_suppression(60.0 * falloff)
						u.take_damage(maxi(10, int(weapon.damage_soft * falloff)), null)


func _draw() -> void:
	# 绘制空中飞机模型与阴影
	for run in active_runs:
		var p: float = float(run["progress"])
		var air_pos := (run["from"] as Vector2).lerp(run["to"] as Vector2, p)
		var shadow_pos := air_pos + Vector2(0, 50)
		var m_type: int = int(run["type"])

		# 地面飞机投影
		draw_circle(shadow_pos, 16.0, Color(0, 0, 0, 0.25))

		# 空中机体（三角形/箭形低多边形战机）
		var dir := ((run["to"] as Vector2) - (run["from"] as Vector2)).normalized()
		var perp := Vector2(-dir.y, dir.x)

		if m_type == AirMission.BOMB:
			# 重型双发轰炸机
			var nose := air_pos + dir * 28.0
			var tail := air_pos - dir * 22.0
			var wing_l := air_pos - dir * 4.0 + perp * 38.0
			var wing_r := air_pos - dir * 4.0 - perp * 38.0
			draw_polygon(PackedVector2Array([nose, wing_l, tail, wing_r]),
				PackedColorArray([Color(0.3, 0.35, 0.32), Color(0.24, 0.28, 0.25), Color(0.2, 0.24, 0.21), Color(0.24, 0.28, 0.25)]))
		else:
			# 战斗/侦察单翼机
			var nose := air_pos + dir * 20.0
			var tail := air_pos - dir * 16.0
			var wing_l := air_pos - dir * 2.0 + perp * 26.0
			var wing_r := air_pos - dir * 2.0 - perp * 26.0
			draw_polygon(PackedVector2Array([nose, wing_l, tail, wing_r]),
				PackedColorArray([Color(0.4, 0.5, 0.6), Color(0.32, 0.4, 0.48), Color(0.25, 0.32, 0.4), Color(0.32, 0.4, 0.48)]))
