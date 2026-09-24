class_name Combat
extends RefCounted
## 战斗计算 — 公式来自 02-战斗系统.md

const EXP_LEVELS := [0, 100, 300, 600, 1000]
const LEVEL_NAMES := ["新兵", "老兵", "精锐", "王牌", "传奇"]

## 验收用追踪（默认关闭）：记录每次开火的「攻击者净ID|命中与否」，用于锁步差异定位。
static var trace_enabled := false
static var trace: Array = []


static func level_name(level: int) -> String:
	return LEVEL_NAMES[clampi(level, 0, LEVEL_NAMES.size() - 1)]


static func exp_for_level(level: int) -> int:
	return EXP_LEVELS[clampi(level, 0, EXP_LEVELS.size() - 1)]


## 命中率：基础 + 经验 - 地形防御 - 隐蔽 ± 高度差，被压制减半，天气修正
static func hit_chance(attacker: Unit, defender: Unit, weapon: WeaponDef, map: BattleMap) -> float:
	var hc: float = weapon.accuracy
	hc += attacker.exp_level * 0.05
	var d_tile := map.world_to_tile(defender.position)
	var terrain := map.terrain_at(d_tile)
	hc -= (terrain.defense_bonus + map.fort_defense(d_tile)) * 0.005
	var stealth: float = clampf(defender.def.stealth + terrain.stealth_bonus, 0.0, 0.95)
	hc -= stealth * 0.3
	var h_att := map.height_at(map.world_to_tile(attacker.position))
	if h_att > terrain.height:
		hc += 0.15
	elif h_att < terrain.height:
		hc -= 0.15
	if attacker.is_suppressed():
		hc *= 0.5
	if attacker.team == Unit.Team.PLAYER and GameManager.commander != null:
		hc += GameManager.commander.get_accuracy_bonus()
	hc *= WeatherSys.acc_mult(attacker.weather)
	if attacker.team == Unit.Team.ENEMY:
		hc *= AdaptiveDifficulty.get_ai_accuracy_modifier()
	return clampf(hc, 0.05, 0.95)


## 侧翼/背刺判定：从守军正面 ±60° 以外接近算侧击，正后方算背刺
static func _flank_factor(attacker: Unit, defender: Unit, flank_bonus: float) -> float:
	if flank_bonus <= 0.0:
		return 1.0
	var to_attacker := (attacker.position - defender.position).normalized()
	var facing_dir := Vector2.from_angle(defender.facing)
	var dot := to_attacker.dot(facing_dir)
	if dot < -0.5:
		return 1.0 + flank_bonus  # 背刺
	if dot < 0.5:
		return 1.0 + flank_bonus * 0.5  # 侧击
	return 1.0


## 最终伤害：基础 × 距离修正 × 穿甲 × 技能修正 × 随机波动
static func calc_damage(attacker: Unit, defender: Unit, weapon: WeaponDef, dist_tiles: float) -> int:
	var base: float = weapon.damage_hard if defender.armor > 0 else weapon.damage_soft
	var dist_factor := 1.0
	if dist_tiles < weapon.optimal_range:
		dist_factor = 0.8
	elif dist_tiles > weapon.optimal_range:
		dist_factor = maxf(0.3, 1.0 - (dist_tiles - weapon.optimal_range) * 0.15)
	var pen_factor := 1.0
	if defender.armor > 0:
		if weapon.armor_penetration < defender.armor * 0.5:
			pen_factor = 0.1
		elif weapon.armor_penetration < defender.armor:
			pen_factor = 0.5
	var dmg := base * dist_factor * pen_factor
	# 技能修正
	dmg *= attacker.dmg_mult
	dmg *= _flank_factor(attacker, defender, attacker.flank_bonus)
	if attacker.first_shot_ready and attacker.first_shot_bonus > 0.0:
		dmg *= 1.0 + attacker.first_shot_bonus
	if attacker.hold and attacker.defend_dmg_mult != 1.0:
		dmg *= attacker.defend_dmg_mult
	dmg *= attacker.rng.randf_range(0.8, 1.2)
	if trace_enabled:
		trace.append("D%d=%.4f" % [int(attacker.net_id), dmg])
	return maxi(1, int(dmg))


static func fire_direct(attacker: Unit, defender: Unit, weapon: WeaponDef, fx: Effects, map: BattleMap) -> void:
	var dist_tiles := attacker.position.distance_to(defender.position) / BattleMap.TILE
	if trace_enabled:
		trace.append("H%d p%d" % [int(attacker.net_id), int(attacker.rng.get_state())])
	var hit := attacker.rng.randf() <= hit_chance(attacker, defender, weapon, map)
	if trace_enabled:
		trace.append("%d|%s" % [int(attacker.net_id), str(hit)])

	var muzzle := attacker.get_muzzle_position()
	var end: Vector2
	if hit:
		end = defender.position + Vector2(attacker.rng.randf_range(-6, 6), attacker.rng.randf_range(-6, 6))
	else:
		var perp := Vector2(-1, 0).rotated(attacker.rng.randf() * TAU) * attacker.rng.randf_range(14, 40)
		end = defender.position + perp
	fx.tracer(muzzle, end, attacker.team)
	if hit:
		var dmg := calc_damage(attacker, defender, weapon, dist_tiles)
		defender.add_suppression(weapon.suppression * 30.0)
		defender.take_damage(dmg, attacker)
		fx.hit_spark(end)
	else:
		defender.add_suppression(weapon.suppression * 12.0)
		fx.dirt_puff(end)
	attacker.first_shot_ready = false


## 间接射击：精度决定落点散布，伤害由溅射结算
static func fire_indirect(attacker: Unit, defender: Unit, weapon: WeaponDef, fx: Effects) -> void:
	var scatter: float = (1.0 - weapon.accuracy) * 2.0 * BattleMap.TILE
	scatter /= clampf(WeatherSys.acc_mult(attacker.weather), 0.3, 1.0)
	var offset := Vector2.from_angle(attacker.rng.randf() * TAU) * attacker.rng.randf() * scatter
	if trace_enabled:
		trace.append("%d|I" % int(attacker.net_id))
	var impact: Vector2 = defender.position + offset
	var dist := attacker.position.distance_to(impact)
	var flight := 0.9 + dist / 700.0
	fx.mortar_shell(attacker.get_muzzle_position(), impact, weapon, attacker, attacker.splash_callback)
