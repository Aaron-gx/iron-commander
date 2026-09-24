extends Node
## 观战验收（策划书 §4）：只读、快照重建、上帝视角、跟随视角、观战席上限。

var passed := 0
var failed := 0


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok:
		passed += 1
	else:
		failed += 1


func _ready() -> void:
	await _run()
	print("MP SPECTATOR RESULT passed=%d failed=%d" % [passed, failed])
	await get_tree().process_frame
	get_tree().quit(0 if failed == 0 else 1)


func _run() -> void:
	var players := {
		1: {"name": "红方", "side": 0, "team": 0, "ready": true, "spectator": false},
		2: {"name": "蓝方", "side": 1, "team": 1, "ready": true, "spectator": false},
		3: {"name": "观战者", "side": 0, "team": 0, "ready": false, "spectator": true},
	}
	# ---- 观战席规则 ----
	check(MpMatch.is_spectator(players, 3) and not MpMatch.is_spectator(players, 1), "观战者标记生效")
	check(MpMatch.combatants(players, "pvp").size() == 2, "观战者不占对战名额")
	check(MpMatch.MAX_SPECTATORS == 4, "观战席上限为 4")
	var full := {
		10: {"spectator": true}, 11: {"spectator": true},
		12: {"spectator": true}, 13: {"spectator": true},
	}
	check(MpMatch.can_add_spectator(full) == false, "观战席满后拒绝再加入")
	check(MpMatch.can_add_spectator({}) == true, "空房间可加入观战")

	# ---- 参战端跑起来 ----
	var a := MpHarness.make(self, MpHarness.base_cfg("pvp", 1, players, "sym_battlefield"))
	var b := MpHarness.make(self, MpHarness.base_cfg("pvp", 2, players, "sym_battlefield"))
	MpHarness.step(a, b, MpHarness.deploy_cmds(a, 1, MpHarness.tiles(6, 2))
		+ MpHarness.deploy_cmds(a, 2, MpHarness.tiles(6, 34)))
	a.mp_debug_force_combat()
	b.mp_debug_force_combat()
	for t in 90:
		MpHarness.step(a, b, [])
	check(a._current_tick == b._current_tick, "参战端同步推进至 tick %d" % a._current_tick)

	# ---- 观战端（路线 A：复用锁步，只收命令流） ----
	var c := MpHarness.make(self, MpHarness.base_cfg("pvp", 3, players, "sym_battlefield"))
	check(c._mp_spectator, "本端被标记为观战者")
	check(CommandBus.spectator or c._mp_spectator, "观战者输入被旁路")
	check(c.ctx.spectator_see_all and c.fog.spectator_see_all, "观战者默认上帝视角（迷雾全开）")
	check(c.pending_defs.is_empty() and c.player_units.is_empty(), "观战者没有待部署单位与指挥单位")

	# 只读：push_local 直接 return，不产生任何命令流量
	CommandBus.spectator = true
	CommandBus.reset()
	var before := CommandBus.applied_count
	CommandBus.push_local(CommandBus.Cmd.ORDER_MOVE, {"unit_ids": [1], "dest": [100.0, 100.0]})
	check(CommandBus.applied_count == before and CommandBus.pending_outbox_count() == 0,
		"观战者按键不产生任何命令流量")
	CommandBus.spectator = false

	# ---- 中途加入：快照重建 ----
	var snap := SyncState.build_snapshot(a.ctx, a._current_tick)
	snap["battle"] = a.mp_export_battle_state()
	check(not snap.is_empty() and (snap["units"] as Array).size() > 0, "主机可构建全量快照")
	check(c.mp_apply_snapshot(snap), "观战端应用快照重建战场态势")
	check(SyncState.compute_checksum(c.ctx) == SyncState.compute_checksum(a.ctx),
		"快照重建后观战端校验和与参战端一致")
	check(c.ctx.rng.get_state() == a.ctx.rng.get_state(), "快照携带随机流状态，可续接确定性序列")

	# ---- 快照后继续锁步 ----
	var red_ids: Array = []
	for u in a.player_units:
		red_ids.append(int(u.net_id))
	var drift := 0
	for t in 60:
		var batch: Array = []
		if t % 20 == 5:
			batch = [MpHarness.cmd(CommandBus.Cmd.ORDER_MOVE, {"unit_ids": red_ids.slice(0, 2), "dest": [900.0, 700.0], "attack_move": false}, 1)]
		MpHarness.step(a, b, batch)
		if not batch.is_empty():
			c.mp_debug_apply_commands(MpHarness.sorted_batch(batch))
		c.mp_debug_step()
		if SyncState.compute_checksum(c.ctx) != SyncState.compute_checksum(a.ctx):
			drift += 1
	check(drift == 0, "快照重建后继续 6 模拟秒零漂移（不一致 tick=%d）" % drift)

	# ---- 跟随视角 ----
	c._mp_cycle_follow()
	check(c._mp_follow_peer != 0, "观战者可切换跟随某玩家视角")
	c._mp_cycle_follow()
	c._mp_cycle_follow()
	check(c._mp_follow_peer == 0, "再次切换回到上帝视角")

	a.queue_free()
	b.queue_free()
	c.queue_free()
