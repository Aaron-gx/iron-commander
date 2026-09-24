extends Node
## 合作战验收（策划书 §2）：部署区共用、单位归属隔离、锁步 AI 一致、
## 出局转观战、技能冷却独立、全灭敌军胜利。

var passed := 0
var failed := 0
var a: Node
var b: Node


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok:
		passed += 1
	else:
		failed += 1


func _ready() -> void:
	await _run()
	print("MP COOP RESULT passed=%d failed=%d" % [passed, failed])
	await get_tree().process_frame
	get_tree().quit(0 if failed == 0 else 1)


func _players() -> Dictionary:
	return {
		1: {"name": "甲", "side": 0, "team": 0, "ready": true, "spectator": false},
		2: {"name": "乙", "side": 0, "team": 0, "ready": true, "spectator": false},
	}


func _run() -> void:
	var players := _players()
	a = MpHarness.make(self, MpHarness.base_cfg("coop", 1, players, "sym_battlefield"))
	b = MpHarness.make(self, MpHarness.base_cfg("coop", 2, players, "sym_battlefield"))

	check(MpMatch.combatants(players, "coop").size() == 2, "合作战参战人数 2")
	check(MpMatch.COOP_MAX_PLAYERS == 4, "合作战人数上限为 4")
	var z := MpMatch.deploy_zone(0, "coop")
	check(z == Rect2i(1, 2, 6, BattleMap.MAP_H - 4), "合作战与单机共用同一侧部署区（零回归）")

	# ---- 命令化部署 ----
	var cmds: Array = MpHarness.deploy_cmds(a, 1, MpHarness.tiles(6, 2)) \
		+ MpHarness.deploy_cmds(a, 2, MpHarness.tiles(6, 4))
	check(cmds.size() == 12, "两名玩家各部署 6 个作战单位")
	var valid := true
	for c in cmds:
		if not a._mp_validate(int(c["type"]), Dictionary(c["payload"]), int(c["sender"])):
			valid = false
	check(valid, "全部分部署命令通过主机校验（部署区/槽位/重复放置）")
	MpHarness.step(a, b, cmds)

	check(a.player_units.size() == 6 and b.player_units.size() == 6, "各端只指挥自己放置的单位")
	var ids := MpHarness.ids(a)
	check(ids == MpHarness.ids(b), "两端净 ID 集合一致")
	var p2_units: Array = []
	for u in b.player_units:
		p2_units.append(int(u.net_id))

	# ---- 单位归属隔离 ----
	var own_unit: int = int((a.player_units[0] as Unit).net_id)
	var other_unit: int = int(p2_units[0])
	check(a._mp_validate(CommandBus.Cmd.ORDER_MOVE, {"unit_ids": [own_unit], "dest": [1200.0, 600.0]}, 1),
		"玩家可指挥自己的单位")
	check(not a._mp_validate(CommandBus.Cmd.ORDER_MOVE, {"unit_ids": [other_unit], "dest": [1200.0, 600.0]}, 1),
		"玩家无法越权指挥他人单位（get_remote_sender_id 校验语义）")
	check(not a._mp_validate(CommandBus.Cmd.ORDER_STOP, {"unit_ids": [1]}, 1),
		"任何玩家都无法指挥 AI 敌军单位")

	# ---- 进入战斗并推进 ----
	a.mp_debug_force_combat()
	b.mp_debug_force_combat()
	var enemies := MpHarness.enemy_ids(a)
	check(enemies.size() >= 6, "增强版敌军按种子确定性生成（%d 个）" % enemies.size())
	check(not a._mp_validate(CommandBus.Cmd.ORDER_ATTACK, {"unit_ids": [own_unit], "target_net_id": int(enemies[0])}, 2),
		"越权攻击命令被拒绝")

	var batch: Array = [
		MpHarness.cmd(CommandBus.Cmd.ORDER_ATTACK_MOVE, {"unit_ids": ids.slice(6, 9), "dest": [1300.0, 700.0], "attack_move": true}, 1),
		MpHarness.cmd(CommandBus.Cmd.ORDER_ATTACK, {"unit_ids": p2_units.slice(0, 2), "target_net_id": int(enemies[0])}, 2),
	]
	var mismatch := 0
	for t in 300:
		MpHarness.step(a, b, batch if t % 90 == 30 else [])
		if a.mp_debug_checksum() != b.mp_debug_checksum():
			mismatch += 1
	check(mismatch == 0, "合作战 30 模拟秒锁步零漂移（不一致 tick=%d）" % mismatch)
	var pa: Array = []
	var pb: Array = []
	for u in MpHarness.enemy_ids(a):
		pa.append((a.ctx.find_unit(int(u)) as Unit).position)
	for u in MpHarness.enemy_ids(b):
		pb.append((b.ctx.find_unit(int(u)) as Unit).position)
	check(pa == pb, "AI 敌军行为两端完全一致（位置逐位相同）")

	# ---- 技能冷却独立 ----
	a._mp_apply_skill("inspire_charge", [(a.player_units[0] as Unit).net_id], 1)
	var cd1: Dictionary = a.skill_cooldowns_by_peer.get(1, {})
	var cd2: Dictionary = a.skill_cooldowns_by_peer.get(2, {})
	check(cd1.has("inspire_charge") and not cd2.has("inspire_charge"),
		"各玩家指挥官技能冷却独立（甲冷却中，乙不受影响）")

	# ---- 乙全军覆没 → 转观战；甲继续作战 ----
	for nid in p2_units:
		MpHarness.kill_unit(a, nid)
		MpHarness.kill_unit(b, nid)
	a._mp_check_outcome()
	b._mp_check_outcome()
	check(a._mp_out_peers.has(2) and b._mp_out_peers.has(2), "某玩家全灭后标记出局")
	check(b._mp_spectator and b.fog.spectator_see_all, "出局玩家本端自动转为观战（上帝视角）")
	check(not a._mp_ended, "其余玩家继续作战，对局未结束")

	# ---- 全灭敌军 → 胜利 ----
	for nid in MpHarness.enemy_ids(a):
		MpHarness.kill_unit(a, nid)
	for nid in MpHarness.enemy_ids(b):
		MpHarness.kill_unit(b, nid)
	a._mp_check_outcome()
	b._mp_check_outcome()
	check(a._mp_ended and b._mp_ended, "全灭敌军后对局结束并广播结算")
	check(MpMatch.coop_outcome(0, {1: 3, 2: 0}) == 1, "胜负判定：敌军全灭 = 胜利")
	check(MpMatch.coop_outcome(4, {1: 0, 2: 0}) == 2, "胜负判定：全队出局 = 失败")

	a.queue_free()
	b.queue_free()
