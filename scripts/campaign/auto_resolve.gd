class_name AutoResolve
extends RefCounted
## 自动结算：基于战斗力比值的损失计算（03-战役系统.md 八）


static func unit_power(def_id: String) -> float:
	var def := DataLoader.get_unit(def_id)
	if def == null:
		return 0.0
	var power := float(def.max_hp)
	if def.armor > 0:
		power *= 1.5
	return power


static func group_power(units: Array, supply := 1.0, defense_bonus := 1.0) -> float:
	var power := 0.0
	for def_id in units:
		power += unit_power(String(def_id))
	power *= clampf(supply, 0.3, 1.0)
	power *= defense_bonus
	return power


## 结算：返回 {attacker_wins, attacker_losses(阵亡数), defender_losses, ratio}
static func resolve(attacker_units: Array, defender_units: Array,
		attacker_supply := 1.0, defender_supply := 1.0, defender_defense_bonus := 1.0) -> Dictionary:
	var atk_power := group_power(attacker_units, attacker_supply)
	var def_power := group_power(defender_units, defender_supply, defender_defense_bonus)
	if def_power <= 0.0:
		return {"attacker_wins": true, "attacker_losses": 0, "defender_losses": defender_units.size(), "ratio": 99.0}
	if atk_power <= 0.0:
		return {"attacker_wins": false, "attacker_losses": attacker_units.size(), "defender_losses": 0, "ratio": 0.0}
	var ratio := atk_power / def_power
	var atk_loss_pct := 0.0
	var def_loss_pct := 0.0
	if ratio > 3.0:
		atk_loss_pct = 0.05
		def_loss_pct = 0.80
	elif ratio > 2.0:
		atk_loss_pct = 0.15
		def_loss_pct = 0.50
	elif ratio > 1.5:
		atk_loss_pct = 0.25
		def_loss_pct = 0.35
	elif ratio > 1.0:
		atk_loss_pct = 0.30
		def_loss_pct = 0.30
	else:
		atk_loss_pct = 0.40
		def_loss_pct = 0.20
	atk_loss_pct = clampf(atk_loss_pct + randf_range(-0.1, 0.1), 0.0, 1.0)
	def_loss_pct = clampf(def_loss_pct + randf_range(-0.1, 0.1), 0.0, 1.0)
	return {
		"attacker_wins": ratio > 1.0,
		"attacker_losses": mini(attacker_units.size(), int(round(atk_loss_pct * attacker_units.size()))),
		"defender_losses": mini(defender_units.size(), int(round(def_loss_pct * defender_units.size()))),
		"ratio": ratio,
	}


## 随机移除 n 个单位（结算损失）
static func apply_losses(units: Array, count: int) -> Array:
	var remaining := units.duplicate()
	for i in count:
		if remaining.is_empty():
			break
		remaining.remove_at(randi() % remaining.size())
	return remaining
