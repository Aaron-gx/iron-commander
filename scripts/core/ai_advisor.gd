class_name AIAdvisor
extends RefCounted
## AI 参谋与任务生成系统（支持本地专家引擎 + 可选云端 FastAPI 双模降级）
## 严格符合 05-AI系统.md 规范

const DEFAULT_API_URL := "http://127.0.0.1:8000"

## 获取战术参谋建议（战斗中实时调用）
static func get_tactical_advice(ctx: Dictionary) -> Dictionary:
	var my_count: int = int(ctx.get("my_alive", 0))
	var enemy_count: int = int(ctx.get("enemy_alive", 0))
	var my_tanks: int = int(ctx.get("my_tanks", 0))
	var enemy_tanks: int = int(ctx.get("enemy_tanks", 0))
	var enemy_mortars: int = int(ctx.get("enemy_mortars", 0))
	var weather: String = String(ctx.get("weather", "clear"))
	var low_ammo: bool = bool(ctx.get("low_ammo", false))
	var suppressed_count: int = int(ctx.get("suppressed", 0))

	var suggestions: Array = []

	# 1. 后勤威胁优先
	if low_ammo:
		suggestions.append({
			"action": "立即指派补给车向前线受阻部队机动，建立临时弹药分发点",
			"reason": "部分前线班组弹药消耗殆尽，失去还击能力并面临严重士气瓦解",
			"risk": "低——补给车需避免直接暴露在敌军直射火力下"
		})

	# 2. 压制与炮火威胁
	if enemy_mortars > 0:
		suggestions.append({
			"action": "呼叫炮火覆盖或派轻装分队由侧翼快速穿插，敲掉敌军曲射迫击炮阵地",
			"reason": "敌方迫击炮群正在对主阵地施加间接压制，拖延我方进攻节奏",
			"risk": "中等——穿插分队需避开敌中央重机枪火力交叉网"
		})
	elif suppressed_count > 0:
		suggestions.append({
			"action": "令受压制步兵利用掩体坚守阵地（D键），调集伴随火力对敌集火压制（A键）",
			"reason": "正面强攻会导致伤亡激增，待敌火力被压制后方可交替掩护跃进",
			"risk": "低——依托防御工事可有效吸收敌军火力"
		})

	# 3. 装甲突击与反装甲
	if enemy_tanks > 0:
		if my_tanks > 0:
			suggestions.append({
				"action": "引导反坦克组隐蔽在侧翼树林设伏，我方战车正面佯动诱敌",
				"reason": "敌方坦克正面装甲厚重，侧翼与后部发动机格栅防护脆弱，火箭筒侧击命中率极高",
				"risk": "高——正面战车需保持距离，切勿单独突入敌射程内"
			})
		else:
			suggestions.append({
				"action": "反坦克组占领高地或建筑据点，工兵在咽喉公路快速布设雷场迟滞",
				"reason": "纯步兵在开阔地迎战敌装甲将遭受毁灭打击，必须以工事与地雷封锁通路",
				"risk": "中等——工兵布雷时需步兵机枪组提供持续火力掩护"
			})
	elif my_tanks > 0:
		suggestions.append({
			"action": "命令装甲战车集中成锋形阵快速突贯，步兵紧跟撕开的防线缺口向两侧扫荡",
			"reason": "敌方缺乏重型反装甲火力，集中装甲突击能快速撕裂敌方防御阵型并引发敌军溃逃",
			"risk": "低——注意警惕可能存在的敌方隐藏反坦克伏击阵地"
		})

	# 4. 天气与环境
	if weather == "fog" or weather == "night":
		suggestions.append({
			"action": "下达攻击移动推进，侦察单位前出30米探明敌情，避免盲目突进遭遇伏击",
			"reason": "恶劣能见度导致视野极度收缩，先敌发现即先敌开火",
			"risk": "中等——夜间步兵射击精度下降，宜短兵相接速战速决"
		})

	# 默认通用战术
	if suggestions.is_empty():
		if my_count >= enemy_count:
			suggestions.append({
				"action": "保持正面火力牵制，分兵向敌翼侧迂回包抄，形成向心交叉火力",
				"reason": "侧后攻击具备高额命中加成并重创敌方士气",
				"risk": "低——敌正面已被我主力牵制，无法兼顾侧后"
			})
		else:
			suggestions.append({
				"action": "后撤收缩至高地森林掩体一线设防，等待敌军冒进进入我交叉杀伤区",
				"reason": "兵力处于劣势时，依托地形防御倍增战斗力，以消耗战扭转均势",
				"risk": "中等——后撤中需避免被敌坦克缠住"
			})

	var overall: String = ""
	if my_count > enemy_count * 1.5:
		overall = "我方态势处于绝对优势，建议果断发起向心突击，全歼敌军残部。"
	elif enemy_count > my_count * 1.3:
		overall = "敌众我寡，切忌正面决战！建议依托工事与火炮梯次阻击，消耗敌有生力量。"
	else:
		overall = "双方犬牙交错，胜负取决于关键支撑点（高地/城镇）的争夺与步坦协同质量。"

	return {
		"suggestions": suggestions,
		"overall": overall
	}


## 获取战后复盘教官评语
static func get_battle_review(victory: bool, rating: String, kills: int, losses: int, time_sec: int) -> Dictionary:
	var comments: Array = []
	var improvements: Array = []
	var doctrine := ""

	if victory:
		match rating:
			"S":
				comments.append("指挥沉着果决，战术执行近乎教科书典范，战损率控制在极低水平！")
				comments.append("步兵与重武器协同默契，阵地掩体与射程优势发挥充分。")
				improvements.append("继续保持这种零伤亡或极低伤亡的严谨指挥风格。")
				doctrine = "【军事原则 · 节约兵力】：真正的胜利不仅在于消灭敌人，更在于以最小代价达成战略目标并完整保存主力。"
			"A":
				comments.append("出色达成了战役战术目标，整体推进节奏紧凑有序。")
				improvements.append("在遭遇敌顽抗或装甲反扑时，机枪与反坦克火力展开稍显迟疑，略有不必要的轻微伤亡。")
				doctrine = "【军事原则 · 集中兵力】：在决定性时间与地点投入压倒性优势兵力，迅速击破敌防线核心枢纽。"
			"B", "C":
				comments.append("虽然击败了敌军，但部队遭受了较沉重的战术伤亡，胜得十分惊险。")
				improvements.append("进攻时缺乏对敌侧翼的迂回侦察，部分班组在开阔地直面敌机枪压制。")
				improvements.append("补给与掩体利用不足，建议多让步兵利用高地与森林防御加成。")
				doctrine = "【军事原则 · 火力与机动】：单纯的肉体冲锋无法对抗密集的交叉火网，机动是为火力创造发射阵位，火力是为机动开辟安全走廊。"
			_:
				comments.append("勉强肃清战场残敌。")
				improvements.append("部队战力耗尽，亟需在后续战斗中强化后勤保护与防空反装甲阵位布置。")
				doctrine = "【军事原则 · 诸兵种协同】：步坦炮缺一不可，脱节落单的战车就是步兵反坦克的活靶子。"
	else:
		comments.append("战局失控，我军防御被敌撕裂或主力在激战中耗尽。")
		improvements.append("未能在第一时间压制敌火力核心，部队士气崩溃溃逃未及时整饬。")
		improvements.append("后勤补给车过早脱离护卫或反装甲火力不足，导致硬目标无法被有效击穿。")
		doctrine = "【军事原则 · 预备队与阵地弹性】：永远不要将所有筹码一次性推上正面，留有预备队方能在危局时刻封堵防线缺口或实施侧后反击。"

	return {
		"headline": "【教官总评】" + ("打得漂亮，具备高级指挥官风范！" if rating == "S" else ("任务完成，但仍有打磨空间。" if victory else "战术失败，务必总结血的教训！")),
		"strengths": comments,
		"improvements": improvements,
		"doctrine": doctrine
	}


## 动态任务生成引擎（根据玩家军衔自动生成剧情任务）
static func generate_random_mission(player_rank: int) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.randomize()

	var locations := [
		"东部高地前沿", "白桦林伏击圈", "黑石废墟镇", "铁流交叉路口",
		"红枫河畔桥头堡", "鹰巢要塞外围", "向日葵农场", "无名狭谷"
	]
	var loc = locations[r.randi() % locations.size()]

	var weather_types := ["clear", "rain", "fog", "night"]
	var w: String = weather_types[r.randi() % weather_types.size()]

	var mission_names := [
		"刺刀破晓", "雷霆穿插", "猎鹰行动", "钢铁之怒", "血色黎明", "断刃阻击", "风暴前夕"
	]
	var m_name: String = "%s · %s" % [mission_names[r.randi() % mission_names.size()], loc]

	# 根据军衔配置预算
	var player_budget: int = clampi(player_rank * 3 + 2, 4, 18)
	var player_units := {}
	var enemy_units := {}

	# 玩家部队生成
	var available := GameManager.units_for_rank(player_rank)
	if available.is_empty():
		available = ["infantry_rifle", "infantry_mg"]

	for i in player_budget:
		var u_id: String = String(available[r.randi() % available.size()])
		player_units[u_id] = int(player_units.get(u_id, 0)) + 1

	# 敌军部队生成（兵力大致相当）
	var enemy_budget := int(player_budget * r.randf_range(0.9, 1.25))
	for i in enemy_budget:
		var u_id: String = String(available[r.randi() % available.size()])
		enemy_units[u_id] = int(enemy_units.get(u_id, 0)) + 1

	var brief := "情报部截获密电：敌方主力分队正在【%s】集结。当前战场气候为【%s】。上级命令你部立即开进，在限定时间内彻底消灭敌军！" % [loc, w]

	return {
		"mission_id": "rnd_%d" % r.randi(),
		"name": m_name,
		"brief": brief,
		"config": {
			"tutorial": false,
			"random_map": true,
			"seed": r.randi() % 1000000,
			"fog": true,
			"weather": w,
			"barrages": clampi(player_rank, 1, 5),
			"air_support": player_rank >= 4,
			"player": player_units,
			"enemy": enemy_units
		}
	}
