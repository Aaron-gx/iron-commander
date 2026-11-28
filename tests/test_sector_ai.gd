extends Node
## 战区指挥 AI 的行为验收：不碰任何玩家操作，把仗加速跑 6 分钟，检查三个战区是否各自
## 朝本带内的据点推进、条令是否自动切换、AI 是否越界去管别的战区、以及耗时是否失控。
## 用手动 _process(0.25) 推进，不依赖渲染帧率。

const Battle = preload("res://scripts/demo/regiment_battle.gd")
const TICKS := 1440

var b: Node3D
var _seen_reports: Dictionary = {}
var doctrine_switches := 0
var passed := 0
var _heal_probe: Dictionary = {}
var combat_heals := 0
var wounded_samples := 0
var covered_samples := 0
var failed := 0


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok: passed += 1
	else: failed += 1


func _ready() -> void:
	b = Battle.new()
	# 验收必须与可变的训练产物解耦：固定跑出厂默认档案。

	b.use_trained_profiles = false
	# 经济购兵与训练产物同理：旧验收只测指挥 AI 机制，敌方增援会让
	# 条令切换/耗时断言随经济节奏漂移（断箭式经济 Phase 1 引入）。
	b.ai_economy_buys = false
	add_child(b)
	b.set_process(false)
	await get_tree().process_frame
	_run()


# 每个战区我军的平均位移（相对集结地）与 z 轴分布。
func _sector_spread(sector: int) -> Dictionary:
	var moved := 0.0
	var count := 0
	var outside := 0
	for u in b.squads:
		if not u.alive or not u.allied or int(u.get("sector", 0)) != sector: continue
		if u.kind == "attack_plane": continue
		count += 1
		moved += b._flat_distance(u.node.position, u.home)
		var z: float = u.node.position.z
		if sector == 1 and z > -1200.0: outside += 1
		if sector == 2 and z < 800.0: outside += 1
	return {"moved": moved / maxf(1.0, float(count)), "count": count, "outside": outside}


# 没休整、还在掉血阈值以下的伤员，两次采样之间血量回升就说明交战中真被救了。
func _probe_healing() -> void:
	var seen: Dictionary = {}
	for id in b.squads.size():
		var u: Dictionary = b.squads[id]
		if not u.alive or not u.allied or u.resting: continue
		if not str(u.kind) in b.Models.INFANTRY: continue
		if float(u.hp) >= float(u.max_hp): continue
		seen[id] = float(u.hp)
		wounded_samples += 1
		if _heal_probe.has(id) and float(u.hp) > float(_heal_probe[id]): combat_heals += 1
		for m in b._near_units(u.node.position, 150.0):
			if str(b.squads[m].kind) == "medic" and b.squads[m].alive:
				covered_samples += 1
				break
	_heal_probe = seen


func _run() -> void:
	var ai = b.command_ai
	var samples: Array[Dictionary] = []
	for tick in TICKS:
		b._process(0.25)
		# 真机 60fps 下异步队列每个模拟秒能跑 60 轮，手动步进只有 4 轮。不补齐排空能力，
		# 测出来的就是"排队慢"而不是"逻辑慢"，视野延迟与路线积压都会失真。
		for i in 14:
			b._drain_visibility()
			b._drain_routes()
		if tick % 8 == 0:
			_probe_healing()
			for line in b.battle_reports:
				if _seen_reports.has(line): continue
				_seen_reports[line]=true
				if str(line).contains("集团军转为"): doctrine_switches += 1
		if tick % 40 == 0:
			samples.append({"tick": tick, "mid": _sector_spread(0), "north": _sector_spread(1), "south": _sector_spread(2)})
	# 1) 结构：三级都在，且没越界管别的战区
	check(ai.armies.size() == 3, "三级指挥结构建立 3 个集团军")
	var regiment_total: int = ai.regiments.size()
	check(regiment_total >= 60 and regiment_total <= 63, "团级命令主体 %d 个（不满编的师不额外造空团）" % regiment_total)
	var ways := {}
	for key in ai.regiments:
		var r: Dictionary = ai.regiments[key]
		ways[int(r.sector)] = true
	check(ways.size() == 3, "三个战区各自有团在计划")
	# 2) 主攻目标必须落在本战区内
	var strayed := 0
	for sector in 3:
		var a: Dictionary = ai.army(sector)
		for index in [int(a.main_objective), int(a.secondary_objective)]:
			if index < 0: continue
			if int(b.objectives[index].get("sector", -1)) != sector: strayed += 1
	check(strayed == 0, "主攻与助攻目标都在本战区带内，没有三区挤向中央指挥旗")
	# 3) 部队真的在动：每个战区相对集结地都有位移
	var last: Dictionary = samples[samples.size() - 1]
	var late_middle: Dictionary = last.mid
	var late_north: Dictionary = last.north
	var late_south: Dictionary = last.south
	print("AIDIAG 结局=", str(b.outcome), " 待算路线=", b.pending_routes.size(), " 队列=", ai.pending.size(),
		" 让路=", int(ai.stats.backlog_yields), " 单条命令峰值=", "%.2f"%float(ai.stats.order_ms_max), " 计划=", "%.2f"%float(ai.stats.plan_ms_max), " 想=", "%.2f"%float(ai.stats.think_ms_max), " 统计=", "%.2f"%float(ai.stats.stat_ms_max), " 军令周期=", [ai.army(0).next_plan - b.elapsed, ai.army(1).next_plan - b.elapsed, ai.army(2).next_plan - b.elapsed],
		" 团想=", [ai.regiment(11).next_think - b.elapsed, ai.regiment(12).next_think - b.elapsed])
	check(float(late_middle.moved) > 30.0, "中部平均推进 %.0f m" % float(late_middle.moved))
	check(float(late_north.moved) > 30.0, "北部平均推进 %.0f m" % float(late_north.moved))
	check(float(late_south.moved) > 30.0, "南部平均推进 %.0f m" % float(late_south.moved))
	check(int(late_north.outside) < int(late_north.count * 0.35), "北部 %d/%d 越带到中部的比例受限" % [int(late_north.outside), int(late_north.count)])
	check(int(late_south.outside) < int(late_south.count * 0.35), "南部 %d/%d 越带到中部的比例受限" % [int(late_south.outside), int(late_south.count)])
	# 4) 指挥权：全程没碰玩家操作，所以 AI 必须实际下过命令
	check(int(ai.stats.orders) > 60, "AI 自主下令 %d 次" % int(ai.stats.orders))
	var source_lines := 0
	for line in b.battle_reports:
		if str(line).contains("司令部"): source_lines += 1
	check(source_lines > 0, "战报里能看到命令来源（%d 条留存）" % source_lines)
	check(doctrine_switches > 0, "条令随战况自动切换 %d 次（当前 %s/%s/%s）" % [
		doctrine_switches, ai.army(0).posture, ai.army(1).posture, ai.army(2).posture])
	# 4b) 三个战区的主攻目标互不相同
	var mains := {}
	for sector in 3:
		var main: int = int(ai.army(sector).main_objective)
		if main >= 0: mains[str(b.objectives[main].name)] = true
	check(mains.size() == 3, "三个战区各打各的：%s" % str(mains.keys()))
	# 5) 预算：撞墙次数相对 tick 数很小，且单步耗时不至于卡帧
	check(int(ai.stats.budget_hits) < TICKS * 0.15, "预算让路 %d / %d tick" % [int(ai.stats.budget_hits), TICKS])
	check(float(ai.stats.ms_max) < 20.0, "指挥 AI 单步峰值 %.2f ms" % float(ai.stats.ms_max))
	check(float(ai.stats.ms_avg) < 1.4, "指挥 AI 平均 %.3f ms" % float(ai.stats.ms_avg))
	# 10) 视野按兵种分档：侦察车必须比步兵看得远得多，且候选池没把延迟拖爆
	# 0.75 秒是这套异步视野队列改动前就有的上限（job 过期线是 0.8 秒）；把候选池从
	# 1100 提到 1800 之后实测没有变化，所以这里守的是"别变得更差"。
	check(float(b.visibility_max_latency) < 0.8, "视野最大延迟 %.2f 秒（改动前同值）" % float(b.visibility_max_latency))
	var recon_sight: float = b._sight_of({"kind": "recon", "node": Node3D.new()})
	var rifle_sight: float = b._sight_of({"kind": "rifle", "node": Node3D.new()})
	var gun_sight: float = b._sight_of({"kind": "howitzer", "node": Node3D.new()})
	check(recon_sight >= 1800.0 and rifle_sight >= 900.0 and gun_sight <= 500.0,
		"视野分档：侦察车 %.0f / 步兵 %.0f / 火炮 %.0f（旧版一律 620）" % [recon_sight, rifle_sight, gun_sight])
	var prone := {"kind": "rifle", "node": Node3D.new(), "stance": "prone", "hp": 100.0, "max_hp": 100.0}
	var upright := prone.duplicate(true)
	upright.stance = "stand"
	var observer := {"kind": "rifle", "node": Node3D.new()}
	check(b._effective_sight(observer, prone) < b._effective_sight(observer, upright) * 0.95,
		"卧倒的敌人更难被发现：%.0f 对 %.0f" % [b._effective_sight(observer, prone), b._effective_sight(observer, upright)])
	# 11) AI 会派部队前出警戒
	var recon_units := 0
	for key in ai.regiments:
		if str(ai.regiments[key].decision) == "recon": recon_units += 1
	check(int(ai.army(0).recon_regiment) >= 0 or int(ai.army(1).recon_regiment) >= 0 or int(ai.army(2).recon_regiment) >= 0,
		"至少一个战区有前出侦察团（%d 个团在侦察）" % recon_units)
	# 12) 伤亡要发生：AI 代理的战区得跟敌人接上火
	check(int(b.losses) > 0, "战斗确实发生：我军损失 %d" % int(b.losses))
	# 7) 接管与交还：玩家下令把整团从 AI 手里接走，交还后 AI 立刻能重新下令。
	# 必须挑「还有活人」的团：敌方现在也由同级的战区指挥 AI 指挥，相同模拟时长下的伤亡
	# 明显更高，南部有些团已经打光。而对一个全员阵亡的团断言「归玩家指挥」没有意义
	# —— is_player_pinned 会跳过阵亡成员，必然返回 false。这不是放宽断言，
	# 而是把测试的前置条件补全：被接管的必须是一支还存在的部队。
	var key := -1
	for pass_sector in [2, 0, 1]:
		if key >= 0: break
		for k in ai.regiments:
			var r: Dictionary = ai.regiments[k]
			if int(r.sector) != pass_sector or (r.members as Array).size() < 8: continue
			var living := 0
			for id in r.members:
				if b.squads[id].alive: living += 1
			if living >= 8:
				key = int(k)
				break
	check(key >= 0, "找到一支仍有 8 个活人的团用于验证接管")
	var taken: Dictionary = ai.regiments[key]
	var before: int = int(ai.stats.orders)
	b.selected.assign(taken.members)
	b.stop_selected()
	var alive_heads := 0
	for id in taken.members:
		if b.squads[id].alive: alive_heads += 1
	check(ai.is_player_pinned(taken), "玩家下令后整团归玩家指挥（成员 %d 存活 %d）" % [(taken.members as Array).size(), alive_heads])
	ai.order_regiment(key)
	check(int(ai.stats.orders) == before, "接管期间 AI 不抢指挥权")
	check(ai.release(b.selected) == 1, "移交指挥权命中该团")
	check(not ai.is_player_pinned(taken), "交还后立刻解除接管")
	b.pending_routes.clear()
	var settled := 0
	while int(ai.stats.orders) == before and settled < 12:
		b._process(0.25)
		for i in 8:
			b._drain_routes()
		settled += 1
	check(int(ai.stats.orders) > before, "交还后 AI 重新接管该团（%d 个 tick 内）" % settled)
	# 9) 交战中救治：AI 从没点过"休整治疗"，伤员也得能被救回来
	check(combat_heals > 0, "交战中未经休整完成救治 %d 次（伤员采样 %d）" % [combat_heals, wounded_samples])
	check(covered_samples * 2 > wounded_samples, "%d/%d 伤员采样时 150 米内有医疗兵（医疗兵随班展开）" % [covered_samples, wounded_samples])
	# 8) 只切作用域不该把 AI 关掉
	b.selected.assign(taken.members)
	b._refresh_selection()
	check(not ai.is_player_pinned(taken), "选中而不命令不中断 AI 代理")
	print("AIRESULT passed=%d failed=%d orders=%d planned=%d budget=%d ms_avg=%.3f ms_max=%.3f" % [
		passed, failed, int(ai.stats.orders), int(ai.stats.planned), int(ai.stats.budget_hits),
		float(ai.stats.ms_avg), float(ai.stats.ms_max)])
	print("AISTATE 中部=", ai.army(0).order, " 北部=", ai.army(1).order, " 南部=", ai.army(2).order)
	for sector in 3:
		var s: Dictionary = ai.sector_summary(sector)
		print("AISTATE ", b.SECTOR_NAMES[sector], " 条令=", s.posture, " 锁=", s.locked, " 战力=", s.strength,
			" 比=", "%.2f" % s.ratio, " 团=", s.regiments, " 下令样本=", s.orders)
	get_tree().quit()
