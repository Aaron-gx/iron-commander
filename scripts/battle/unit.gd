class_name Unit
extends Node2D
## 作战单位：状态机、武器、士气（压制/溃逃）、油料、工兵建造、补给光环、经验

const IsoRenderer = preload("res://scripts/battle/iso_renderer.gd")
const SpriteLoader = preload("res://scripts/battle/sprite_loader.gd")

signal died(unit: Unit)
signal ammo_empty(unit: Unit)
signal order_refused(unit: Unit, reason: String)
signal build_completed(unit: Unit, tile: Vector2i, fort_type: String)

enum Team { PLAYER = 0, ENEMY = 1 }
enum Stance { IDLE, MOVING, ATTACK_MOVE, ATTACKING, HOLDING, ROUTING }
enum MoraleState { HIGH, NORMAL, SHAKEN, LOCKED, ROUTING }

const TEAM_COLORS: Array[Color] = [
	Color(0.34, 0.53, 0.76),
	Color(0.76, 0.56, 0.26),
]
const TEAM_OUTLINE: Array[Color] = [
	Color(0.18, 0.32, 0.50),
	Color(0.55, 0.38, 0.15),
]

var def: UnitDef
var team: Team = Team.PLAYER
var unit_name := ""
var map: BattleMap
var fx: Effects
var fog: Fog
var splash_callback: Callable

# ==================== 多人 / 确定性 ====================
## 本对局的确定性上下文（单机同样注入，保证随机源与遍历顺序统一）
var ctx: SimContext = null
## 跨端一致的净 ID（由 ctx 单调分配，命令应用顺序决定）
var net_id: int = 0
## 归属玩家（合作战/PvP 所有权隔离；0 = 无主，如 AI 单位）
var owner_peer: int = 0
## 本单位随机源。多人模式指向 ctx.rng（全端共享同一确定性序列）
var rng: SyncRNG = SyncRNG.new()
## true 时不再由 _process 自行推进，改由固定 tick 外部驱动 sim_step()
var sim_driven := false

var hp := 100
var armor := 0
var ammo := 0
var fuel := 0
var cargo := 0
var morale := 100.0
var suppression := 0.0
var exp_points := 0
var exp_level := 0
var start_level := 0
var kills := 0
var damage_dealt := 0

# 战斗修正（指挥官技能/天气由战斗场景注入）
var dmg_mult := 1.0
var dmg_taken_mult := 1.0
var speed_mult := 1.0
var build_speed_mult := 1.0
var resupply_mult := 1.0
var cargo_mult := 1.0
var no_rout := false
var morale_lock := -1.0
var fort_morale_floor := 0.0
var flank_bonus := 0.0
var defend_dmg_mult := 1.0
var first_shot_bonus := 0.0
var first_shot_ready := true
var weather := "clear"

var stance: Stance = Stance.IDLE
var path: Array[Vector2] = []
var seg := 0
var attack_move_dest := Vector2.ZERO
var has_attack_move_dest := false
var target: Unit = null
var hold := false
var deploy_progress := 0.0
var facing := 0.0
var under_fire := 0.0
var fired_recently := 0.0
var dead := false
var selected := false
var build_order := {}  # {tile, type, progress, total}
var rout_active := false

var weapons: Array = []
var cooldowns: Array[float] = []
var _scan_timer := 0.0
var _repath_timer := 0.0
var _supply_timer := 0.0
var _mine_timer := 0.0
var _ammo_reported := false
var _ammo_morale_hit := false
var _exp_debt := 0.0
var _refuse_cooldown := 0.0
var _no_fire_since := 0.0

# ---- 按需重绘：缓存 _draw() 实际读取的可视状态（无变化则不 queue_redraw）----
# 说明：Node2D.position 变化由节点变换处理，不需要重绘；只有下面这些“内容”变化才需要。
var _vis_valid := false
var _vis_facing := 1e30
var _vis_fired := -1.0
var _vis_hp := -1
var _vis_ammo := -1.0
var _vis_fuel := -1.0
var _vis_cargo := -1
var _vis_morale := -1.0
var _vis_suppression := -1.0
var _vis_selected := false
var _vis_path_len := -1
var _vis_seg := -1
var _vis_deploy := -1.0
var _vis_moving := false
var _vis_build := -2.0
var _vis_under_fire := false
var _vis_rout := false
var _vis_exp := -1


static func create(unit_def: UnitDef, p_team: int, p_name: String, pos: Vector2,
		p_map: BattleMap, p_fx: Effects, splash_cb: Callable,
		p_ctx: SimContext = null, p_owner: int = 0) -> Unit:
	var u := Unit.new()
	u.def = unit_def
	u.team = p_team
	u.unit_name = p_name
	u.position = pos
	u.map = p_map
	u.fx = p_fx
	u.splash_callback = splash_cb
	u.owner_peer = p_owner
	if p_ctx != null:
		u.ctx = p_ctx
		u.rng = p_ctx.rng
		u.net_id = p_ctx.assign_net_id()
	u.hp = unit_def.max_hp
	u.armor = unit_def.armor
	u.ammo = unit_def.ammo_capacity
	u.fuel = unit_def.fuel_capacity
	u.cargo = int(unit_def.cargo_capacity * u.cargo_mult)
	u.morale = float(unit_def.base_morale)
	for wid in unit_def.weapon_ids:
		var w := DataLoader.get_weapon(wid)
		if w:
			u.weapons.append(w)
	u.cooldowns.resize(u.weapons.size())
	for i in u.cooldowns.size():
		u.cooldowns[i] = 0.0
	return u


# ==================== 命令接口 ====================

func order_move(dest: Vector2, attack_move := false) -> void:
	if dead or rout_active:
		return
	if is_vehicle() and fuel <= 0.0:
		order_refused.emit(self, "%s 油料耗尽，无法移动！" % unit_name)
		return
	var target_tile := map.world_to_tile(dest)
	target_tile.x = clampi(target_tile.x, 0, map.MAP_W - 1)
	target_tile.y = clampi(target_tile.y, 0, map.MAP_H - 1)
	dest = map.tile_center(target_tile)
	if is_vehicle() and map.terrain_at_world(dest).move_cost_vehicle > 100.0:
		order_refused.emit(self, "%s 无法进入建筑区！" % unit_name)
		return
	path = map.find_path_world(position, dest, is_vehicle())
	seg = 0
	if path.is_empty():
		if is_vehicle():
			order_refused.emit(self, "%s 无法抵达该位置！" % unit_name)
			return
		path = [dest]
	if def.deploy_time > 0.0:
		deploy_progress = 0.0
	if attack_move:
		stance = Stance.ATTACK_MOVE
		attack_move_dest = dest
		has_attack_move_dest = true
	else:
		stance = Stance.MOVING
		has_attack_move_dest = false
	hold = false
	target = null


func order_attack(t: Unit) -> void:
	if dead or rout_active or t == null or t.dead or t.team == team:
		return
	# 动摇（士气<50）时可能拒绝进攻命令
	if morale < 50.0 and _refuse_cooldown <= 0.0 and rng.randf() < 0.3:
		_refuse_cooldown = 4.0
		order_refused.emit(self, "%s 士气动搖，拒绝进攻命令！" % unit_name)
		return
	target = t
	first_shot_ready = true
	stance = Stance.ATTACKING
	hold = false
	path = []


func order_stop() -> void:
	if dead or rout_active:
		return
	path = []
	seg = 0
	stance = Stance.IDLE
	has_attack_move_dest = false
	target = null


func order_hold() -> void:
	if dead or rout_active:
		return
	order_stop()
	stance = Stance.HOLDING
	hold = true


func order_build(tile: Vector2i, fort_type: String) -> void:
	if dead or rout_active or not def.can_build:
		return
	var totals := {"sandbag": 8.0, "trench": 14.0, "mine": 6.0}
	if not totals.has(fort_type):
		return
	if map.fort_at(tile) != "":
		order_refused.emit(self, "该位置已有工事！")
		return
	build_order = {"tile": tile, "type": fort_type, "progress": 0.0, "total": totals[fort_type]}
	order_move(map.tile_center(tile))


# ==================== 主循环 ====================

## 单机：由渲染帧驱动（行为与改造前一致）。
## 多人：`sim_driven = true`，改由 battle_scene 的固定 10Hz tick 调用 `sim_step(TICK_DELTA)`。
func _process(delta: float) -> void:
	if sim_driven:
		return
	sim_step(delta)


## 确定性仿真步进。多人模式下 dt 恒为 TICK_DELTA，保证各端位移与随机消耗一致。
func sim_step(delta: float) -> void:
	if dead:
		return
	under_fire = maxf(0.0, under_fire - delta)
	fired_recently = maxf(0.0, fired_recently - delta)
	_refuse_cooldown = maxf(0.0, _refuse_cooldown - delta)
	for i in cooldowns.size():
		cooldowns[i] = maxf(0.0, cooldowns[i] - delta)

	# 压制衰减（移动中恢复更快）
	if under_fire <= 0.0:
		var recover := 12.0 if _is_moving() else 7.0
		suppression = maxf(0.0, suppression - recover * delta)
		_no_fire_since += delta
	else:
		_no_fire_since = 0.0

	_update_morale(delta)
	if rout_active:
		_update_rout(delta)
		z_index = 10 + int(position.y)
		_sync_redraw()
		return
	if morale_state() == MoraleState.LOCKED:
		# 士气崩溃（压制）：无法移动和射击
		path = []
		z_index = 10 + int(position.y)
		_sync_redraw()
		return

	# 架设进度
	if def.deploy_time > 0.0 and not _is_moving():
		deploy_progress = minf(def.deploy_time, deploy_progress + delta)

	# 工兵建造
	_update_build(delta)
	# 工兵排雷
	if def.can_build:
		_update_mine_clear(delta)
	# 补给车光环
	if def.id == "supply_truck":
		_update_supply_aura(delta)

	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = 0.3
		_scan()

	_stance_update(delta)
	_apply_separation_physics(delta)
	_check_mine_step()
	z_index = 10 + int(position.y)
	_sync_redraw()


## 按需重绘：仅当 _draw() 读取的状态发生变化时才 queue_redraw()。
## 静止且状态稳定的单位不再每帧重绘 —— 这是低帧下 2D 战场的主要开销之一。
func _sync_redraw() -> void:
	# 压制 / 士气崩溃时精灵按挂钟闪烁；选中单位含动态路径折线。这两类数量少，
	# 直接逐帧重绘以维持动画与路径的实时性。
	if is_suppressed() or morale_state() == MoraleState.LOCKED or selected:
		queue_redraw()
		_store_vis()
		return
	var build_p := float(build_order.get("progress", -1.0)) if not build_order.is_empty() else -1.0
	var changed := (not _vis_valid) \
		or _vis_facing != facing or _vis_fired != fired_recently \
		or _vis_hp != hp or _vis_ammo != ammo or _vis_fuel != fuel or _vis_cargo != cargo \
		or _vis_morale != morale or _vis_suppression != suppression \
		or _vis_selected != selected or _vis_path_len != path.size() or _vis_seg != seg \
		or _vis_deploy != deploy_progress or _vis_moving != _is_moving() \
		or _vis_under_fire != (under_fire > 0.0) or _vis_rout != rout_active \
		or _vis_exp != exp_level or _vis_build != build_p
	if changed:
		queue_redraw()
	_store_vis()


func _store_vis() -> void:
	_vis_valid = true
	_vis_facing = facing
	_vis_fired = fired_recently
	_vis_hp = hp
	_vis_ammo = ammo
	_vis_fuel = fuel
	_vis_cargo = cargo
	_vis_morale = morale
	_vis_suppression = suppression
	_vis_selected = selected
	_vis_path_len = path.size()
	_vis_seg = seg
	_vis_deploy = deploy_progress
	_vis_moving = _is_moving()
	_vis_build = float(build_order.get("progress", -1.0)) if not build_order.is_empty() else -1.0
	_vis_under_fire = under_fire > 0.0
	_vis_rout = rout_active
	_vis_exp = exp_level


func _update_morale(delta: float) -> void:
	if under_fire > 0.0:
		morale -= 3.0 * delta
	var has_friendly_supply := false
	if ammo <= 0 and def.ammo_capacity > 0:
		for n in _units():
			var u := n as Unit
			if u != null and not u.dead and u.team == team and u.def.id == "supply_truck" and u.cargo > 0:
				has_friendly_supply = true
				break
		morale -= (5.0 if not has_friendly_supply else 2.0) * delta
		if not _ammo_morale_hit:
			_ammo_morale_hit = true
			morale -= 20.0
			fx.text_popup(position, "弹药耗尽！", Color(1.0, 0.5, 0.3))
	elif ammo > 0:
		_ammo_morale_hit = false
	var my_tile := map.world_to_tile(position)
	var in_cover := map.defense_at(my_tile) >= 30 or map.fort_at(my_tile) != ""
	if under_fire <= 0.0:
		if ammo > 0 or def.ammo_capacity == 0 or has_friendly_supply:
			if in_cover:
				morale += 3.0 * delta
			if _no_fire_since >= 6.0:
				morale += def.morale_recovery * 0.4 * delta
	# 技能：堡垒心理
	if fort_morale_floor > 0.0 and map.fort_at(my_tile) != "":
		morale = maxf(morale, fort_morale_floor)
	# 技能：绝不后退
	if morale_lock >= 0.0:
		morale = maxf(morale, morale_lock)
	morale = clampf(morale, 0.0, 100.0)
	# 溃逃判定与恢复
	if not rout_active and morale < float(def.rout_threshold) and not no_rout:
		rout_active = true
		stance = Stance.ROUTING
		path = []
		target = null
		hold = false
		fx.text_popup(position, "溃逃！", Color(1.0, 0.3, 0.2))


func _update_rout(delta: float) -> void:
	if morale >= float(def.rout_threshold) + 20.0 or no_rout:
		rout_active = false
		stance = Stance.HOLDING
		hold = true
		path = []
		return
	var cur_tile := map.world_to_tile(position)
	var dest_tile_x := 1 if team == Team.PLAYER else map.MAP_W - 2
	var dest := map.tile_center(Vector2i(dest_tile_x, clampi(cur_tile.y, 1, map.MAP_H - 2)))
	if position.distance_to(dest) < IsoRenderer.ISO_W * 1.5:
		fx.text_popup(position, "脱离战场", Color(0.8, 0.4, 0.4))
		_die(null)
		return
	_repath_timer -= delta
	if _repath_timer <= 0.0 or path.is_empty():
		_repath_timer = 1.2
		path = map.find_path_world(position, dest, is_vehicle())
		if path.is_empty():
			path = [dest]
		seg = 0
	_move_along_path(delta, 1.3)


func morale_state() -> MoraleState:
	if rout_active:
		return MoraleState.ROUTING
	if morale < 30.0:
		return MoraleState.LOCKED
	if morale < 50.0:
		return MoraleState.SHAKEN
	if morale >= 80.0:
		return MoraleState.HIGH
	return MoraleState.NORMAL


func add_morale(amount: float) -> void:
	if dead:
		return
	morale = clampf(morale + amount, 0.0, 100.0)


func _update_build(delta: float) -> void:
	if build_order.is_empty():
		return
	var tile: Vector2i = build_order["tile"]
	if map.fort_at(tile) != "":
		build_order = {}  # 位置被占用
		return
	if _is_moving():
		return
	# 需在目标格附近
	if position.distance_to(map.tile_center(tile)) > BattleMap.TILE * 0.9:
		order_move(map.tile_center(tile))
		return
	build_order["progress"] = float(build_order["progress"]) + delta * build_speed_mult
	if float(build_order["progress"]) >= float(build_order["total"]):
		var ftype: String = build_order["type"]
		build_order = {}
		build_completed.emit(self, tile, ftype)


func _update_mine_clear(delta: float) -> void:
	_mine_timer -= delta
	if _mine_timer > 0.0:
		return
	_mine_timer = 0.5
	var my_tile := map.world_to_tile(position)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var c := my_tile + Vector2i(dx, dy)
			if map.fort_at(c) == "mine" and not map.is_friendly_fort(c, team):
				map.fort_clear_progress[c] = map.fort_clear_progress.get(c, 0.0) + 0.5
				if float(map.fort_clear_progress[c]) >= 3.0:
					map.remove_fort(c)
					fx.text_popup(map.tile_center(c), "已排雷", Color(0.5, 0.9, 0.5))
					AudioManager.play("command", -8.0)
				return


func _update_supply_aura(delta: float) -> void:
	# 在部署区缓慢自补（累积小数，避免 int() 截断归零）
	if team == Team.PLAYER and map.deploy_zone.has_point(map.world_to_tile(position)):
		_cargo_refill_accum += 30.0 * delta
		if _cargo_refill_accum >= 1.0:
			var add := int(_cargo_refill_accum)
			_cargo_refill_accum -= add
			cargo = mini(int(def.cargo_capacity * cargo_mult), cargo + add)
	_supply_timer -= delta
	if _supply_timer > 0.0 or cargo <= 0:
		return
	_supply_timer = 0.5
	for n in _units():
		var u := n as Unit
		if u == null or u.dead or u == self or u.team != team:
			continue
		if position.distance_to(u.position) > BattleMap.TILE * 2.5:
			continue
		var transferred := false
		if u.def.ammo_capacity > 0 and u.ammo < u.def.ammo_capacity:
			var amt := mini(int(ceil(6.0 * resupply_mult)), cargo)
			if amt > 0:
				u.ammo = mini(u.def.ammo_capacity, u.ammo + amt)
				cargo -= amt
				transferred = true
		if u.def.fuel_capacity > 0 and u.fuel < u.def.fuel_capacity:
			var famt := mini(int(ceil(4.0 * resupply_mult)), cargo)
			if famt > 0:
				u.fuel = mini(u.def.fuel_capacity, u.fuel + famt)
				cargo -= famt
				transferred = true
		if transferred:
			fx.text_popup(u.position + Vector2(0, -20), "补给", Color(0.4, 0.85, 0.5))
		if cargo <= 0:
			break


var _cargo_refill_accum := 0.0


## 踩上敌方雷场：引爆（对载具使用穿甲伤害）
func _check_mine_step() -> void:
	if dead:
		return
	var my_tile := map.world_to_tile(position)
	var ftype := map.fort_at(my_tile)
	if ftype != "mine" or map.is_friendly_fort(my_tile, team):
		return
	map.remove_fort(my_tile)
	var mine_w := DataLoader.get_weapon("mine")
	if mine_w == null:
		return
	var dmg: int = mine_w.damage_hard if armor > 0 else mine_w.damage_soft
	var pos := position
	fx.explosion(pos, mine_w.splash_radius * BattleMap.TILE)
	AudioManager.play("explosion", -4.0)
	# 溅射波及附近单位（触发者已在循环外结算，不重复）
	for n in _units():
		var u := n as Unit
		if u == null or u.dead or u == self:
			continue
		var d: float = u.position.distance_to(pos)
		var radius: float = mine_w.splash_radius * BattleMap.TILE
		if d > radius:
			continue
		var falloff := 1.0 - d / maxf(radius, 1.0)
		var sdmg: int = mine_w.damage_hard if u.armor > 0 else mine_w.damage_soft
		u.add_suppression(60.0 * falloff)
		u.take_damage(maxi(3, int(sdmg * falloff)), null)
	add_suppression(70.0)
	take_damage(dmg, null)


## 固定顺序的单位遍历源。多人下按 net_id 升序（各端一致）；单机保持原分组遍历。
func _units() -> Array:
	if ctx != null:
		return ctx.units_sorted()
	return get_tree().get_nodes_in_group("units")


func is_vehicle() -> bool:
	return def.is_vehicle()


func _is_moving() -> bool:
	return stance == Stance.MOVING or stance == Stance.ATTACK_MOVE or (stance == Stance.ATTACKING and not path.is_empty())


func _target_valid() -> bool:
	return target != null and is_instance_valid(target) and not target.dead


func _scan() -> void:
	if _target_valid():
		return
	var acquire_range := def.sight_range
	if stance == Stance.IDLE or stance == Stance.HOLDING:
		var max_range := 0.0
		for w in weapons:
			max_range = maxf(max_range, w.max_range)
		acquire_range = max_range
	var new_target := _nearest_enemy(acquire_range)
	if new_target != null:
		first_shot_ready = true
	target = new_target


func _can_damage_target(enemy: Unit) -> bool:
	if enemy == null or not is_instance_valid(enemy) or enemy.dead:
		return false
	if enemy.armor <= 0:
		return ammo > 0 or weapons.is_empty()
	for w in weapons:
		if ammo >= w.ammo_per_shot and (w.armor_penetration > 0 or w.damage_hard > 5):
			return true
	return false


func _nearest_enemy(range_tiles: float) -> Unit:
	var best: Unit = null
	var best_d := range_tiles * BattleMap.TILE
	var best_can_dmg := false
	for n in _units():
		var u := n as Unit
		if u == null or u.dead or u.team == team:
			continue
		# 只索敌「本方迷雾内可见」的目标。注意：过滤阵营由 fog.target_filter_team 决定，
		# PvP 下为 -1（禁用），否则各端会因视野差异产生索敌分歧 → 锁步漂移。
		if fog != null and fog.enabled and int(fog.target_filter_team) >= 0 \
				and team == fog.target_filter_team and not fog.is_visible_world(u.position):
			continue
		var can_dmg := _can_damage_target(u)
		var d := position.distance_to(u.position)
		if best == null or (can_dmg and not best_can_dmg) or (can_dmg == best_can_dmg and d < best_d):
			best_d = d
			best = u
			best_can_dmg = can_dmg
	return best


func _stance_update(delta: float) -> void:
	match stance:
		Stance.MOVING, Stance.ATTACK_MOVE:
			_move_along_path(delta)
			if stance == Stance.ATTACK_MOVE and _target_valid():
				stance = Stance.ATTACKING
		Stance.ATTACKING:
			_update_attacking(delta)
		Stance.IDLE, Stance.HOLDING:
			_update_idle_fire(delta)
		_:
			pass


func _update_attacking(delta: float) -> void:
	if not _target_valid():
		target = null
		if has_attack_move_dest:
			order_move(attack_move_dest, true)
		else:
			stance = Stance.HOLDING if hold else Stance.IDLE
		return
	var dist_tiles := position.distance_to(target.position) / BattleMap.TILE
	var w: WeaponDef = _best_weapon(dist_tiles)
	if w != null:
		path = []
		facing = rotate_toward(facing, (target.position - position).angle(), get_max_turn_speed() * delta)
		_try_fire(w)
		return
	if not _can_damage_target(target):
		var alt := _nearest_enemy(def.sight_range)
		if alt != null and alt != target and _can_damage_target(alt):
			target = alt
			return
	if hold:
		facing = rotate_toward(facing, (target.position - position).angle(), get_max_turn_speed() * delta)
		return
	# 追击：贴近至主武器射程的 75%，节流重寻路
	_repath_timer -= delta
	if _repath_timer <= 0.0 or path.is_empty():
		var desired := _approach_position(target.position)
		if position.distance_to(desired) > BattleMap.TILE * 0.6:
			_repath_timer = 0.7
			path = map.find_path_world(position, desired, is_vehicle())
			if path.is_empty():
				path = [desired]
			seg = 0
			if def.deploy_time > 0.0:
				deploy_progress = 0.0
		else:
			path = []
	_move_along_path(delta)


func _approach_position(target_pos: Vector2) -> Vector2:
	var max_range := 3.0
	for w in weapons:
		max_range = maxf(max_range, w.max_range)
	var dir := (position - target_pos).normalized()
	if dir.length() < 0.01:
		dir = Vector2.LEFT
	return target_pos + dir * max_range * 0.75 * BattleMap.TILE


func _update_idle_fire(delta: float) -> void:
	if not _target_valid():
		target = null
		return
	var dist_tiles := position.distance_to(target.position) / BattleMap.TILE
	var w: WeaponDef = _best_weapon(dist_tiles)
	if w != null:
		facing = rotate_toward(facing, (target.position - position).angle(), get_max_turn_speed() * delta)
		_try_fire(w)


func _best_weapon(dist_tiles: float) -> WeaponDef:
	var best: WeaponDef = null
	var best_value := 0.0
	var target_armor := 0
	if _target_valid():
		target_armor = target.armor
	for w in weapons:
		if ammo < w.ammo_per_shot:
			continue
		if dist_tiles < w.min_range or dist_tiles > w.max_range:
			continue
		var value: float = w.expected_damage(target_armor)
		if value > best_value:
			best_value = value
			best = w
	return best


func _try_fire(weapon: WeaponDef) -> void:
	if weapon.requires_deploy and deploy_progress < def.deploy_time:
		return
	var idx := weapons.find(weapon)
	if ammo < weapon.ammo_per_shot:
		if not _ammo_reported:
			_ammo_reported = true
			ammo_empty.emit(self)
		return
	cooldowns[idx] = 1.0 / maxf(weapon.rate_of_fire, 0.05)
	ammo -= weapon.ammo_per_shot
	fired_recently = 0.12
	match weapon.weapon_type:
		"mortar":
			Combat.fire_indirect(self, target, weapon, fx)
			AudioManager.play("mortar", -6.0)
		"cannon":
			Combat.fire_direct(self, target, weapon, fx, map)
			AudioManager.play("explosion", -10.0)
		"at":
			Combat.fire_direct(self, target, weapon, fx, map)
			AudioManager.play("mg", -6.0)
		"mg":
			Combat.fire_direct(self, target, weapon, fx, map)
			AudioManager.play("mg", -9.0)
		_:
			Combat.fire_direct(self, target, weapon, fx, map)
			AudioManager.play("rifle", -12.0)


# ==================== 移动 ====================

func _move_along_path(delta: float, speed_factor := 1.0) -> void:
	if path.is_empty():
		return
	if is_vehicle() and fuel <= 0.0:
		return
	var mult := speed_factor * speed_mult * WeatherSys.speed_mult(weather)
	# 士气高昂 +10% 速度
	if morale >= 80.0:
		mult *= 1.1
	var prev_pos := position
	var remaining := def.speed * BattleMap.TILE * delta * mult
	while remaining > 0.0 and seg < path.size():
		var dest: Vector2 = path[seg]
		var to_dest := dest - position
		var d := to_dest.length()
		if d < 1.0:
			position = dest
			seg += 1
			continue

		# 物理角速度约束与履带差速/转向动力学
		var target_angle := to_dest.angle()
		var diff := angle_difference(facing, target_angle)
		var max_turn := get_max_turn_speed()
		facing = rotate_toward(facing, target_angle, max_turn * delta)

		# 大转向减速：装甲车辆大角度转向时显著减速（差速制动），转向角对齐后再全速前进
		var turn_speed_mult := 1.0
		if is_vehicle():
			var abs_diff := absf(diff)
			if abs_diff > 1.25:  # > ~72度：履带差速原地转向
				turn_speed_mult = 0.05
			elif abs_diff > 0.62:  # > ~36度：弯道减速
				turn_speed_mult = 0.40

		var cost := maxf(move_cost_at(dest), 0.1)
		var effective_step := (remaining * turn_speed_mult) / cost
		if d <= effective_step:
			remaining -= (d * cost) / turn_speed_mult
			position = dest
			seg += 1
		else:
			position += to_dest.normalized() * effective_step
			remaining = 0.0

	# 油料消耗：每格 1 点
	if is_vehicle():
		var moved := position.distance_to(prev_pos) / BattleMap.TILE
		fuel = maxf(0.0, fuel - moved)
	if seg >= path.size():
		path = []
		seg = 0
		if stance == Stance.MOVING:
			stance = Stance.IDLE
		elif stance == Stance.ATTACK_MOVE:
			stance = Stance.IDLE
			has_attack_move_dest = false


func move_cost_at(p: Vector2) -> float:
	if is_vehicle():
		return map.terrain_at_world(p).move_cost_vehicle
	return map.terrain_at_world(p).move_cost


# ==================== 受击/成长 ====================

func is_suppressed() -> bool:
	return suppression > 60.0


func add_suppression(amount: float) -> void:
	suppression = minf(100.0, suppression + amount)


func take_damage(amount: int, attacker: Unit) -> void:
	if dead:
		return
	var final := maxi(1, int(amount * dmg_taken_mult))
	if hold:
		final = maxi(1, int(final * 0.8))
	hp -= final
	under_fire = 2.5
	add_morale(-0.15 * final)
	fx.damage_number(position, final, team == Team.PLAYER)
	if attacker != null and is_instance_valid(attacker):
		attacker.damage_dealt += final
		attacker.add_exp(final / 10.0)
	if hp <= 0:
		_die(attacker)


func add_exp(amount: float) -> void:
	_exp_debt += amount
	while _exp_debt >= 10.0:
		_exp_debt -= 10.0
		exp_points += 1
	while exp_level < 4 and exp_points >= Combat.exp_for_level(exp_level + 1):
		exp_level += 1
		fx.text_popup(position, "晋升 %s！" % Combat.level_name(exp_level), Color(1.0, 0.85, 0.3))
		AudioManager.play("levelup", -4.0)


func _die(attacker: Unit) -> void:
	if dead:
		return
	dead = true
	if attacker != null and is_instance_valid(attacker):
		attacker.kills += 1
		attacker.add_exp(20.0 + 20.0 * exp_level)
		attacker.add_morale(12.0)
	fx.death_effect(position, team)
	AudioManager.play("hit", -8.0)
	# 身边友军阵亡 → 士气 -15
	for n in _units():
		var u := n as Unit
		if u != null and not u.dead and u.team == team and u != self:
			if u.position.distance_to(position) <= BattleMap.TILE * 5.0:
				u.add_morale(-15.0)
	died.emit(self)
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, 0.8)
	tween.tween_callback(queue_free)


# ==================== 查询 ====================

func hp_ratio() -> float:
	return clampf(float(hp) / float(def.max_hp), 0.0, 1.0)


func ammo_ratio() -> float:
	if def.ammo_capacity <= 0:
		return 1.0
	return clampf(float(ammo) / float(def.ammo_capacity), 0.0, 1.0)


func fuel_ratio() -> float:
	if def.fuel_capacity <= 0:
		return 1.0
	return clampf(float(fuel) / float(def.fuel_capacity), 0.0, 1.0)


func cargo_ratio() -> float:
	if def.cargo_capacity <= 0:
		return 1.0
	return clampf(float(cargo) / float(def.cargo_capacity * cargo_mult), 0.0, 1.0)


func morale_text() -> String:
	match morale_state():
		MoraleState.HIGH: return "高昂"
		MoraleState.NORMAL: return "正常"
		MoraleState.SHAKEN: return "动摇"
		MoraleState.LOCKED: return "崩溃"
		_: return "溃逃"


func status_text() -> String:
	if dead:
		return "阵亡"
	if rout_active:
		return "溃逃中"
	if morale_state() == MoraleState.LOCKED:
		return "士气崩溃"
	if def.id == "supply_truck" and cargo <= 0:
		return "补给耗尽"
	if ammo <= 0 and def.ammo_capacity > 0:
		return "弹药耗尽"
	if not build_order.is_empty():
		return "建造中 %d%%" % int(float(build_order["progress"]) / float(build_order["total"]) * 100)
	if def.deploy_time > 0.0 and deploy_progress < def.deploy_time and not _is_moving():
		return "架设中"
	if is_suppressed():
		return "被压制"
	match stance:
		Stance.MOVING:
			return "移动中"
		Stance.ATTACK_MOVE:
			return "攻击移动"
		Stance.ATTACKING:
			return "交战中" if _target_valid() else "待命"
		Stance.HOLDING:
			return "防御中"
		_:
			return "待命"


func weapon_text() -> String:
	if weapons.is_empty():
		return "无武装（后勤单位）"
	var parts: Array = []
	for w in weapons:
		parts.append("%s(%s格)" % [w.display_name, w.max_range])
	return " ".join(parts)


func get_muzzle_position() -> Vector2:
	return position + Vector2.from_angle(facing) * (20.0 if is_vehicle() else 15.0)


func unit_id_hash() -> int:
	return int(position.x * 31 + position.y * 17) + get_instance_id() % 100


# ==================== 物理引擎与动力学接口 ====================

func get_collision_radius() -> float:
	if def == null:
		return 18.0
	match def.id:
		"heavy_tank":
			return 34.0
		"medium_tank", "tank":
			return 28.0
		"light_tank", "apc", "supply_truck", "recon_car":
			return 24.0
		"howitzer", "at_gun", "infantry_mortar":
			return 20.0
		"infantry_mg", "infantry_at", "engineer":
			return 17.0
		"infantry_rifle", "sniper", "medic":
			return 15.0
		_:
			return 24.0 if is_vehicle() else 16.0


func get_mass() -> float:
	if def == null:
		return 1.0
	match def.id:
		"heavy_tank":
			return 5.5
		"medium_tank", "tank":
			return 3.8
		"light_tank", "apc", "supply_truck", "recon_car":
			return 2.5
		"howitzer", "at_gun":
			return 2.0
		_:
			return 2.0 if is_vehicle() else 1.0


func get_max_turn_speed() -> float:
	if def == null:
		return 6.0
	match def.id:
		"heavy_tank":
			return 2.2  # ~126 deg/s
		"medium_tank", "tank":
			return 3.0  # ~172 deg/s
		"howitzer":
			return 2.0  # ~114 deg/s
		"light_tank", "apc", "supply_truck", "recon_car":
			return 4.0  # ~230 deg/s
		_:
			return 12.0  # 步兵转向极快，灵活敏捷


## 刚体防穿模物理碰撞分离算法（按质量比分配推力，彻底消灭单位重叠穿模）
func _apply_separation_physics(delta: float) -> void:
	if dead or map == null:
		return
	var r_self := get_collision_radius()
	var m_self := get_mass()
	var tree := get_tree()
	if tree == null:
		return
	var units := _units()
	for n in units:
		var other := n as Unit
		if other == null or other == self or other.dead or not is_instance_valid(other):
			continue
		var offset := position - other.position
		var dist := offset.length()
		var min_dist := r_self + other.get_collision_radius()
		if dist < min_dist:
			var penetration := min_dist - dist
			var normal: Vector2
			if dist < 0.001:
				# 锁步确定性：完全重叠时用 net_id 推导方向（实例 ID 跨端不一致，禁止使用）
				var ang := float(((net_id * 37 + other.net_id * 19) % 360 + 360) % 360) * (PI / 180.0)
				normal = Vector2.from_angle(ang)
			else:
				normal = offset / dist
			var m_other := other.get_mass()
			var total_m := m_self + m_other
			var w_self := m_other / total_m
			var push_rate := clampf(delta * 14.0, 0.20, 1.0)
			position += normal * penetration * push_rate * w_self

	# 确保不被挤出地图可视边界
	var bounds := map.get_map_bounds()
	var pad := r_self + 8.0
	position.x = clampf(position.x, bounds.position.x + pad, bounds.end.x - pad)
	position.y = clampf(position.y, bounds.position.y + pad, bounds.end.y - pad)


# ==================== 绘制 ====================

func _draw() -> void:
	if dead:
		return
	if is_vehicle():
		_draw_vehicle()
	else:
		_draw_infantry()
	_draw_common()


func _draw_infantry() -> void:
	var tex := SpriteLoader.get_unit_texture(def.id, team)
	if tex:
		# 1. 脚底等距椭圆/菱形阴影
		var shadow_pts := IsoRenderer.get_iso_diamond_points(12.0, 6.0)
		draw_colored_polygon(shadow_pts, Color(0.12, 0.09, 0.05, 0.35))
		
		# 2. 步兵贴图 (支持左右水平朝向翻转)
		var flip_h := (cos(facing) < 0.0)
		var tw := float(tex.get_width())
		var th := float(tex.get_height())
		var dest_rect: Rect2
		if flip_h:
			dest_rect = Rect2(tw * 0.5, -th + 8.0, -tw, th)
		else:
			dest_rect = Rect2(-tw * 0.5, -th + 8.0, tw, th)
		
		var draw_mod := Color.WHITE
		if (is_suppressed() or morale_state() == MoraleState.LOCKED) and int(Time.get_ticks_msec() / 120) % 2 == 0:
			draw_mod = Color(1.3, 1.3, 1.3, 1.0)
		
		draw_texture_rect(tex, dest_rect, false, draw_mod)
		
		# 3. 枪口焰
		if fired_recently > 0.0:
			var dir := Vector2.from_angle(facing)
			var muzzle_pos := dir * 16.0 + Vector2(0.0, -10.0)
			draw_circle(muzzle_pos, 4.0, Color(1.0, 0.85, 0.3, 0.9))
			draw_circle(muzzle_pos, 2.0, Color(1.0, 1.0, 0.9))
	else:
		_draw_infantry_fallback()


func _draw_vehicle() -> void:
	var tex := SpriteLoader.get_unit_texture(def.id, team)
	if tex:
		# 1. 履带/底盘等距投影
		var shadow_pts := IsoRenderer.get_iso_diamond_points(24.0, 12.0)
		draw_colored_polygon(shadow_pts, Color(0.10, 0.08, 0.05, 0.4))
		
		# 2. 车体贴图 (根据面向翻转)
		var flip_h := (cos(facing) < 0.0)
		var tw := float(tex.get_width())
		var th := float(tex.get_height())
		var dest_rect: Rect2
		if flip_h:
			dest_rect = Rect2(tw * 0.5, -th + 14.0, -tw, th)
		else:
			dest_rect = Rect2(-tw * 0.5, -th + 14.0, tw, th)
		
		var hurt := 1.0 - hp_ratio() * 0.3
		draw_texture_rect(tex, dest_rect, false, Color.WHITE.darkened(1.0 - hurt))
		
		# 3. 开火主炮火球
		if fired_recently > 0.0:
			var dir := Vector2.from_angle(facing)
			var muzzle_pos := dir * 26.0 + Vector2(0.0, -8.0)
			draw_circle(muzzle_pos, 6.0, Color(1.0, 0.85, 0.3, 0.95))
			draw_circle(muzzle_pos, 3.0, Color(1.0, 1.0, 0.8))
	else:
		_draw_vehicle_fallback()


func _draw_infantry_fallback() -> void:
	var base := TEAM_COLORS[team]
	var outline := TEAM_OUTLINE[team]
	draw_circle(Vector2(0, 4), 10, Color(0, 0, 0, 0.25))
	draw_circle(Vector2(0, -6), 9, base)
	var dir := Vector2.from_angle(facing)
	draw_line(Vector2(0, -6), Vector2(0, -6) + dir * 14, outline, 2.5)


func _draw_vehicle_fallback() -> void:
	var base := TEAM_COLORS[team]
	var dir := Vector2.from_angle(facing)
	var shadow_pts := IsoRenderer.get_iso_diamond_points(20.0, 10.0)
	draw_colored_polygon(shadow_pts, Color(0, 0, 0, 0.3))
	draw_rect(Rect2(-16, -18, 32, 16), base)
	draw_line(Vector2(0, -10), Vector2(0, -10) + dir * 20, Color(0.1, 0.1, 0.1), 3.0)


func _draw_common() -> void:
	# 0. 选中单位的战术行军路径折线（地面投影）
	if selected and path.size() > seg:
		var pts: Array[Vector2] = [Vector2.ZERO]
		for i in range(seg, path.size()):
			pts.append(path[i] - position)
		if pts.size() >= 2:
			var path_col := Color(0.22, 0.85, 1.0, 0.75) if team == Team.PLAYER else Color(1.0, 0.4, 0.3, 0.75)
			for i in range(pts.size() - 1):
				draw_dashed_line(pts[i], pts[i+1], path_col, 2.0, 6.0)
			var end_pt := pts[-1]
			var diamond := IsoRenderer.get_iso_diamond_points(12.0, 6.0)
			for j in diamond.size():
				diamond[j] += end_pt
			draw_polyline(diamond + PackedVector2Array([diamond[0]]), path_col, 2.0)

	# 1. 2.5D 等距菱形选中环
	if selected:
		var hw := float(IsoRenderer.HALF_W) * 0.75
		var hh := float(IsoRenderer.HALF_H) * 0.75
		var pts := IsoRenderer.get_iso_diamond_points(hw, hh)
		draw_polyline(pts + PackedVector2Array([pts[0]]), Color(1.0, 1.0, 1.0, 0.9), 2.0)
		draw_colored_polygon(pts, Color(0.22, 0.85, 1.0, 0.16))

	# 2. 现代战术头顶倒三角军标指示（写实战术风格）
	var tag_y := -54.0
	var tag_col := Color(0.22, 0.85, 1.0, 0.95) if team == Team.PLAYER else Color(1.0, 0.30, 0.28, 0.95)
	var tri_pts := PackedVector2Array([
		Vector2(-5.0, tag_y - 6.0),
		Vector2(5.0, tag_y - 6.0),
		Vector2(0.0, tag_y)
	])
	draw_colored_polygon(tri_pts, tag_col)
	if selected:
		var halo_pts := PackedVector2Array([
			Vector2(-7.0, tag_y - 8.0),
			Vector2(7.0, tag_y - 8.0),
			Vector2(0.0, tag_y + 2.0),
			Vector2(-7.0, tag_y - 8.0)
		])
		draw_polyline(halo_pts, Color(1.0, 1.0, 1.0, 0.9), 1.5)

	# 架设进度弧
	if def.deploy_time > 0.0 and deploy_progress < def.deploy_time and not _is_moving():
		var progress := deploy_progress / def.deploy_time
		draw_arc(Vector2(0, -16), 16.0, -PI / 2, -PI / 2 + TAU * progress, 18, Color(1.0, 0.62, 0.15), 2.5)

	# 建造进度弧
	if not build_order.is_empty():
		var bp := float(build_order["progress"]) / float(build_order["total"])
		draw_arc(Vector2(0, -16), 16.0, -PI / 2, -PI / 2 + TAU * bp, 18, Color(0.4, 0.85, 0.5), 2.5)

	# 交战指示
	if under_fire > 0.0:
		draw_circle(Vector2(16, -38), 3.0, Color(1.0, 0.25, 0.2))

	# 溃逃标记
	if rout_active:
		draw_circle(Vector2(-16, -38), 3.0, Color(1.0, 0.5, 0.1))
		draw_string(UITheme.get_font(), Vector2(-24, -46), "溃逃",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.5, 0.3))

	# 状态条 (位于等距精灵头顶上方 y = -42 处)
	var bar_origin := Vector2(-16, -42)
	_draw_bar(bar_origin, 32, 4, hp_ratio(), _hp_color())
	if def.ammo_capacity > 0:
		_draw_bar(bar_origin + Vector2(0, 5), 32, 3, ammo_ratio(), UITheme.COL_AMMO)

	# 士气条（受伤时显示）
	if morale < 95.0:
		var mc := Color(0.9, 0.8, 0.3)
		if morale < 50.0:
			mc = Color(0.95, 0.55, 0.2)
		if morale < 30.0:
			mc = Color(0.95, 0.3, 0.2)
		_draw_bar(bar_origin + Vector2(0, 9), 32, 2, morale / 100.0, mc)
	elif suppression > 5.0:
		_draw_bar(bar_origin + Vector2(0, 9), 32, 2, suppression / 100.0, UITheme.COL_SUPPRESS)

	# 油料条（车辆）
	if is_vehicle() and def.fuel_capacity > 0:
		_draw_bar(bar_origin + Vector2(0, 12), 32, 2, fuel_ratio(), Color(0.85, 0.5, 0.2))

	# 补给车货舱条
	if def.id == "supply_truck":
		_draw_bar(bar_origin + Vector2(0, 12), 32, 2, cargo_ratio(), Color(0.4, 0.8, 0.45))

	# 经验等级点
	for i in exp_level:
		draw_rect(Rect2(bar_origin + Vector2(i * 5.0, -6), Vector2(3.5, 3.5)), Color(1.0, 0.85, 0.3))


func _hp_color() -> Color:
	var r := hp_ratio()
	if r > 0.5:
		return UITheme.COL_HP_HIGH
	if r > 0.25:
		return UITheme.COL_HP_MID
	return UITheme.COL_HP_LOW


func _draw_bar(origin: Vector2, w: float, h: float, ratio: float, color: Color) -> void:
	draw_rect(Rect2(origin - Vector2(1, 1), Vector2(w + 2, h + 2)), Color(0, 0, 0, 0.65))
	draw_rect(Rect2(origin, Vector2(w * ratio, h)), color)

