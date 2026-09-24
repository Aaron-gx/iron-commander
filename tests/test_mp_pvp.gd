extends Node
## PvP 验收（策划书 §3）：镜像部署区、按阵营迷雾、越权拦截、公平胜负、2v2 分队。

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
	print("MP PVP RESULT passed=%d failed=%d" % [passed, failed])
	await get_tree().process_frame
	get_tree().quit(0 if failed == 0 else 1)


func _players() -> Dictionary:
	return {
		1: {"name": "红方", "side": 0, "team": 0, "ready": true, "spectator": false},
		2: {"name": "蓝方", "side": 1, "team": 1, "ready": true, "spectator": false},
	}


func _run() -> void:
	# ---- 规则层：镜像部署区与分队 ----
	var zr := MpMatch.deploy_zone(0, "pvp")
	var zb := MpMatch.deploy_zone(1, "pvp")
	check(zr == Rect2i(1, 2, 6, BattleMap.MAP_H - 4), "红方部署区在西侧")
	check(zb == Rect2i(BattleMap.MAP_W - 7, 2, 6, BattleMap.MAP_H - 4), "蓝方部署区在东侧")
	check(zb.position.x == BattleMap.MAP_W - 1 - (zr.position.x + zr.size.x - 1), "红蓝部署区严格镜像")
	check(MpMatch.tile_in_deploy_zone(Vector2i(3, 10), 0, "pvp"), "红方可部署于西侧")
	check(not MpMatch.tile_in_deploy_zone(Vector2i(3, 10), 1, "pvp"), "蓝方不可部署于西侧（镜像限制）")
	var sides := MpMatch.assign_sides("pvp", [11, 12, 13, 14])
	check(int(sides[11]) == 0 and int(sides[12]) == 1 and int(sides[13]) == 0 and int(sides[14]) == 1,
		"2v2 自动交替分队（红蓝红蓝）")
	check(MpMatch.loadout("pvp", 0) == MpMatch.loadout("pvp", 1), "红蓝使用同一张出装表（属性对等）")

	# ---- 对战实例 ----
	var players := _players()
	a = MpHarness.make(self, MpHarness.base_cfg("pvp", 1, players, "sym_battlefield"))
	b = MpHarness.make(self, MpHarness.base_cfg("pvp", 2, players, "sym_battlefield"))
	check(a.ctx.view_team == 0 and b.ctx.view_team == 1, "红端视角=0，蓝端视角=1")
	check(int(a.fog.view_team) == 0 and int(b.fog.view_team) == 1, "迷雾按阵营独立计算")

	var cmds: Array = MpHarness.deploy_cmds(a, 1, MpHarness.tiles(6, 2)) \
		+ MpHarness.deploy_cmds(a, 2, MpHarness.tiles(6, 34))
	var valid := true
	for c in cmds:
		if not a._mp_validate(int(c["type"]), Dictionary(c["payload"]), int(c["sender"])):
			valid = false
	check(valid, "双方均只能在自己半场部署（主机校验通过）")
	var bad: bool = a._mp_validate(CommandBus.Cmd.DEPLOY_UNIT, {"slot": 0, "def_id": "infantry_rifle", "tile": [34, 6]}, 1)
	check(not bad, "红方尝试部署到蓝方半场被拒绝")
	MpHarness.step(a, b, cmds)

	var red_ids: Array = []
	var blue_ids: Array = []
	for u in a.player_units:
		red_ids.append(int(u.net_id))
	for u in b.player_units:
		blue_ids.append(int(u.net_id))
	check(red_ids.size() == 6 and blue_ids.size() == 6, "红蓝各 6 个作战单位")

	# ---- 迷雾信息不对称 ----
	var blue_pos: Vector2 = (b.player_units[0] as Unit).position
	var red_pos: Vector2 = (a.player_units[0] as Unit).position
	a.fog.refresh()
	b.fog.refresh()
	check(a.fog.is_visible_world(red_pos), "红端可见己方单位")
	check(not b.fog.is_visible_world(red_pos), "蓝端看不到红方迷雾后的单位（信息不对称）")
	check(b.fog.is_visible_world(blue_pos), "蓝端可见己方单位")
	check(not a.fog.is_visible_world(blue_pos), "红端看不到蓝方迷雾后的单位")

	# ---- 越权拦截 ----
	check(not a._mp_validate(CommandBus.Cmd.ORDER_MOVE, {"unit_ids": [int(blue_ids[0])], "dest": [1200.0, 600.0]}, 1),
		"红方指挥蓝方单位被拒绝")
	check(not b._mp_validate(CommandBus.Cmd.ORDER_MOVE, {"unit_ids": [int(red_ids[0])], "dest": [1200.0, 600.0]}, 2),
		"蓝方指挥红方单位被拒绝")

	# ---- 对战推进与确定性 ----
	a.mp_debug_force_combat()
	b.mp_debug_force_combat()
	var mismatch := 0
	var batch: Array = [
		MpHarness.cmd(CommandBus.Cmd.ORDER_ATTACK_MOVE, {"unit_ids": red_ids.slice(0, 3), "dest": [960.0, 720.0], "attack_move": true}, 1),
		MpHarness.cmd(CommandBus.Cmd.ORDER_ATTACK_MOVE, {"unit_ids": blue_ids.slice(0, 3), "dest": [960.0, 720.0], "attack_move": true}, 2),
	]
	for t in 300:
		MpHarness.step(a, b, batch if t % 60 == 20 else [])
		if a.mp_debug_checksum() != b.mp_debug_checksum():
			mismatch += 1
	check(mismatch == 0, "PvP 30 模拟秒锁步零漂移（不一致 tick=%d）" % mismatch)

	# ---- 公平胜负（确定性全灭检测，双向） ----
	check(MpMatch.pvp_winner({0: 3, 1: 0}) == 0, "蓝方全灭 → 红方胜")
	check(MpMatch.pvp_winner({0: 0, 1: 3}) == 1, "红方全灭 → 蓝方胜")
	check(MpMatch.pvp_winner({0: 2, 1: 2}) == -1, "双方均有存活 → 对局继续")
	check(MpMatch.pvp_winner({0: 0, 1: 0}) == -2, "同时全灭 → 平局")
	for nid in blue_ids:
		MpHarness.kill_unit(a, nid)
		MpHarness.kill_unit(b, nid)
	a._mp_check_outcome()
	b._mp_check_outcome()
	check(a._mp_ended and b._mp_ended, "一方全灭后两端同时结算（主机广播语义）")

	a.queue_free()
	b.queue_free()
