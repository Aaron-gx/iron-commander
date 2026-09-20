class_name StrategicAI
extends RefCounted
## 战略沙盘战役 AI（符合 Phase 4 宏观战役AI规范）
## 支持多兵团协同包围、切断走廊、主动撤退保存实力与穿插要地

static func decide_group_action(g: Dictionary, state: Dictionary, adj: Dictionary, data: Dictionary) -> Dictionary:
	var here: String = String(g.get("region", ""))
	if here == "" or not adj.has(here):
		return {"action": "hold", "target_region": here, "reason": "无可行走路线"}

	var neighbors: Array = (adj[here] as Dictionary).keys()
	var g_units: Array = g.get("units", [])
	var g_power: float = _calculate_power(g_units)
	var is_starving: bool = int(g.get("starving", 0)) > 0 or float(g.get("supply", 1.0)) < 0.4

	# 1. 补给危机：若被切断包围，优先沿可连通走廊向友军补给点撤退
	if is_starving:
		for rid in neighbors:
			if int(state["regions"].get(rid, -1)) == 1:
				return {
					"action": "retreat",
					"target_region": rid,
					"reason": "补给线受阻，撤回后方友军阵地补充补给"
				}

	# 2. 战术穿插：优先占领无重兵守卫的我军关键交通走廊或机场、工业城
	var target_neutral_or_player: Array = []
	for rid in neighbors:
		var owner: int = int(state["regions"].get(rid, -1))
		if owner != 1:
			var player_defenders := _get_player_units_at(rid, state)
			if player_defenders.is_empty():
				target_neutral_or_player.append(rid)

	if not target_neutral_or_player.is_empty():
		# 优先按战略价值排序 (hq > airfield > city > junction > fortress > field)
		var best_vacant := ""
		var max_val := -1
		for rid in target_neutral_or_player:
			var val := _get_region_value(rid, data)
			if val > max_val:
				max_val = val
				best_vacant = rid
		if best_vacant != "":
			return {
				"action": "move",
				"target_region": best_vacant,
				"reason": "战术穿插，占领无防守的战略要地"
			}

	# 3. 协同进攻：进攻能够击破的相邻我方阵地
	var best_attack_target := ""
	var best_score := -999.0
	for rid in neighbors:
		var owner: int = int(state["regions"].get(rid, -1))
		if owner == 0:
			var p_units := _get_player_units_at(rid, state)
			var p_power := _calculate_power(p_units)
			# 兵力优势时发起进攻
			if g_power > p_power * 0.85:
				var score := (g_power - p_power) + _get_region_value(rid, data) * 2.0
				if score > best_score:
					best_score = score
					best_attack_target = rid

	if best_attack_target != "":
		return {
			"action": "attack",
			"target_region": best_attack_target,
			"reason": "集中优势兵力突击夺取敌阵地"
		}

	# 4. 稳守或向友方前线集结
	for rid in neighbors:
		if int(state["regions"].get(rid, -1)) == 1:
			# 若邻近区域正与玩家接壤，可前移加强防线
			var r_neighbors: Array = (adj[rid] as Dictionary).keys()
			for rn in r_neighbors:
				if int(state["regions"].get(rn, -1)) == 0:
					return {
						"action": "move",
						"target_region": rid,
						"reason": "向交火线前沿集结重兵"
					}

	return {"action": "hold", "target_region": here, "reason": "保持警戒防御态势"}


static func _calculate_power(units: Array) -> float:
	var p := 0.0
	for uid in units:
		var s := String(uid)
		if s.begins_with("heavy_tank") or s.begins_with("howitzer"):
			p += 4.5
		elif s.begins_with("medium_tank"):
			p += 3.0
		elif s.begins_with("light_tank") or s.begins_with("apc"):
			p += 2.0
		elif s.begins_with("infantry_at") or s.begins_with("infantry_mg"):
			p += 1.5
		elif s.begins_with("supply_truck"):
			p += 0.5
		else:
			p += 1.0
	return p


static func _get_player_units_at(rid: String, state: Dictionary) -> Array:
	var list: Array = []
	for g in state.get("groups", []):
		if int(g.get("team", 0)) == 0 and String(g.get("region", "")) == rid:
			for u in g.get("units", []):
				list.append(u)
	return list


static func _get_region_value(rid: String, data: Dictionary) -> int:
	for r in data.get("regions", []):
		if r.get("id", "") == rid:
			var t := String(r.get("type", "field"))
			match t:
				"hq": return 10
				"airfield": return 7
				"city": return 6
				"junction": return 5
				"fortress": return 4
				_: return 2
	return 1
