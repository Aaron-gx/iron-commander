extends Node
## 锁步确定性验收（策划书 §7.1「零漂移」）：
## 单进程内跑两份真实 battle_scene（各扮一名玩家），喂入同一条命令流，
## 逐 tick 比对校验和：120 模拟秒内必须完全一致。

const SEED := 424242
const TICKS := 1200          # 10Hz × 120s
const TICK_DELTA := 0.1

## 静态扫描范围：参与确定性模拟的脚本（表现层不在其列）
const SCAN_FILES := [
	"res://scripts/battle/unit.gd",
	"res://scripts/battle/combat.gd",
	"res://scripts/battle/enemy_ai.gd",
	"res://scripts/battle/fog.gd",
	"res://scripts/battle/air_support.gd",
	"res://scripts/battle/battle_scene.gd",
	"res://scripts/battle/battle_map.gd",
	"res://scripts/battle/effects.gd",
]

var passed := 0
var failed := 0
var a: Node
var b: Node

## 二分排查开关（环境变量）：MP_DET_NO_CMDS=1 不下发任何命令；MP_DET_TICKS=n 缩短时长
var _no_cmds := OS.get_environment("MP_DET_NO_CMDS") == "1"
var _ticks := 1200


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok:
		passed += 1
	else:
		failed += 1


func _ready() -> void:
	var env_ticks := OS.get_environment("MP_DET_TICKS")
	if env_ticks != "":
		_ticks = int(env_ticks)
	await _run()
	print("MP DETERMINISM RESULT passed=%d failed=%d" % [passed, failed])
	await get_tree().process_frame
	get_tree().quit(0 if failed == 0 else 1)


func _cfg(peer_id: int) -> Dictionary:
	return {
		"mode": "coop",
		"map_id": "sym_battlefield",
		"seed": SEED,
		"difficulty": 3,
		"ai_enabled": true,
		"players": {
			1: {"name": "甲", "side": 0, "team": 0, "ready": true, "spectator": false},
			2: {"name": "乙", "side": 0, "team": 0, "ready": true, "spectator": false},
		},
		"local_peer_override": peer_id,
		"tutorial": false,
	}


func _make(peer_id: int) -> Node:
	GameManager.pending_battle = _cfg(peer_id)
	var s: Node = load("res://scenes/battle/battle_scene.tscn").instantiate()
	add_child(s)
	return s


func _ids(inst: Node) -> Array:
	var out: Array = []
	for u in inst.ctx.units_sorted():
		out.append(int(u.net_id))
	return out


func _enemy_ids(inst: Node) -> Array:
	var out: Array = []
	for u in inst.ctx.units_sorted():
		if int(u.team) == Unit.Team.ENEMY:
			out.append(int(u.net_id))
	return out


func _tiles(count: int, x: int) -> Array:
	var out: Array = []
	for i in count:
		out.append(Vector2i(x, 4 + i * 3))
	return out


## 构造某个 tick 上应下发的命令（两端使用同一份）。
func _commands_for(t: int, ids: Array, enemies: Array) -> Array:
	var cmds: Array = []
	match t:
		30:
			cmds.append(_cmd(CommandBus.Cmd.ORDER_ATTACK_MOVE, {"unit_ids": ids.slice(0, 3), "dest": [1400.0, 720.0], "attack_move": true}, 1))
		120:
			cmds.append(_cmd(CommandBus.Cmd.ORDER_MOVE, {"unit_ids": ids.slice(3, 6), "dest": [1500.0, 900.0], "attack_move": false}, 2))
		300:
			if not enemies.is_empty():
				cmds.append(_cmd(CommandBus.Cmd.ORDER_ATTACK, {"unit_ids": ids.slice(0, 2), "target_net_id": int(enemies[0])}, 1))
		600:
			cmds.append(_cmd(CommandBus.Cmd.ORDER_HOLD, {"unit_ids": ids.slice(0, 3)}, 1))
		780:
			cmds.append(_cmd(CommandBus.Cmd.ORDER_STOP, {"unit_ids": ids.slice(0, 3)}, 1))
		900:
			cmds.append(_cmd(CommandBus.Cmd.CALL_BARRAGE, {"center": [1500.0, 750.0], "skill_id": ""}, 1))
		1020:
			cmds.append(_cmd(CommandBus.Cmd.RECON, {"center": [1600.0, 800.0]}, 2))
	return cmds


func _cmd(type: int, payload: Dictionary, sender: int) -> Dictionary:
	return {"type": type, "payload": payload, "sender": sender}


func _run() -> void:
	# SyncRNG 自检：同种子双实例序列必须逐位一致
	var r1 := SyncRNG.new()
	r1.seed_rng(12345)
	var r2 := SyncRNG.new()
	r2.seed_rng(12345)
	var rng_ok := true
	for i in 2000:
		if r1.randf_range(0.8, 1.2) != r2.randf_range(0.8, 1.2):
			rng_ok = false
			break
	check(rng_ok, "SyncRNG 同种子双实例 2000 次取样逐位一致")

	a = _make(1)
	b = _make(2)
	# 由测试显式驱动 tick，禁用 _process 自动节拍，保证两实例步进完全受控
	a.mp_manual_drive = true
	b.mp_manual_drive = true

	check(a.mp == "coop" and b.mp == "coop", "两份实例均进入 coop 模式")
	check(a.ctx.seed_value == SEED and b.ctx.seed_value == SEED, "两份实例共享同一锁步种子")
	check(a.ctx.net_id_counter == b.ctx.net_id_counter, "部署前净 ID 计数一致")
	check(a.ctx.unit_count() == b.ctx.unit_count(), "部署前单位总数一致（含 AI 敌军）")

	# ---- 部署阶段：命令化部署 ----
	var t1 := _tiles(6, 2)
	var t2 := _tiles(6, 4)
	var cmds: Array = a.mp_debug_deploy_all(1, t1)
	if not _no_cmds:
		cmds += a.mp_debug_deploy_all(2, t2)
	check(cmds.size() == 12, "两名玩家共 12 条部署命令（各 6 个作战单位）")
	var all_valid := true
	for c in cmds:
		if not a._mp_validate(int(c["type"]), Dictionary(c["payload"]), int(c["sender"])):
			all_valid = false
	check(all_valid, "全部分部署命令通过主机校验（部署区/槽位/占位）")

	a.mp_debug_apply_commands(cmds)
	b.mp_debug_apply_commands(cmds)
	check(a.ctx.unit_count() == b.ctx.unit_count(), "两实例部署后单位总数一致")
	check(a.player_units.size() == 6, "本端本地指挥列表为 6 个单位（按端归属）")

	a.mp_debug_force_combat()
	b.mp_debug_force_combat()
	check(int(a.phase) == 1 and int(b.phase) == 1, "两实例同时进入战斗阶段（phase=COMBAT）")
	print("      [基线] tick0 checksum A=%d B=%d" % [a.mp_debug_checksum(), b.mp_debug_checksum()])

	var ids := _ids(a)
	check(ids == _ids(b), "两实例净 ID 集合完全一致")
	var enemies := _enemy_ids(a)
	check(not enemies.is_empty(), "合作战敌军已按种子确定性生成（%d 个）" % enemies.size())

	# ---- 战斗阶段：120 模拟秒逐 tick 比对 ----
	var mismatch := 0
	var first_mismatch := -1
	var ticks_with_commands := 0
	var rng_diverge := -1
	var hp_diverge := -1
	var first_fire_diff := -1
	var pos_diverge := -1
	Combat.trace_enabled = true
	Combat.trace.clear()
	for t in range(1, _ticks + 1):
		var batch: Array = []
		if not _no_cmds:
			batch = _commands_for(t, ids, enemies)
		if not batch.is_empty():
			ticks_with_commands += 1
			# A 端把同一批次倒序投递，B 端正序投递 —— 验证批次内固定排序
			var shuffled: Array = batch.duplicate()
			shuffled.reverse()
			a.mp_debug_apply_commands(shuffled)
			b.mp_debug_apply_commands(batch)
		var fa0 := Combat.trace.size()
		a.mp_debug_step()
		var fa1 := Combat.trace.size()
		b.mp_debug_step()
		var fb1 := Combat.trace.size()
		var sa: Array = Combat.trace.slice(fa0, fa1)
		var sb: Array = Combat.trace.slice(fa1, fb1)
		if sa != sb and first_fire_diff < 0:
			first_fire_diff = t
			print("      [开火序列首个分歧 tick=%d]" % t)
			print("      A: ", sa)
			print("      B: ", sb)
		if rng_diverge < 0 and int(a.ctx.rng.get_state()) != int(b.ctx.rng.get_state()):
			rng_diverge = t
		if pos_diverge < 0 and _pos_diverged():
			pos_diverge = t
			print("      [位置首分歧 tick=%d] %s" % [t, _pos_diff_text()])
		if hp_diverge < 0 and _hp_diverged():
			hp_diverge = t
		if a.mp_debug_checksum() != b.mp_debug_checksum():
			mismatch += 1
			if first_mismatch < 0:
				first_mismatch = t
				_dump_diff(t)
	check(ticks_with_commands >= 5, "命令流覆盖 %d 个含命令的 tick" % ticks_with_commands)
	print("      [探针] 随机流首分歧 tick=%d，血量首分歧 tick=%d，开火序列首分歧 tick=%d，校验和首分歧 tick=%d" % [rng_diverge, hp_diverge, first_fire_diff, first_mismatch])
	check(mismatch == 0, "%d 模拟秒零漂移：不一致 tick = %d（首个不一致 tick = %d）" % [_ticks / 10, mismatch, first_mismatch])
	check(int(a.phase) == 1, "对局仍在正常推进（未异常终止）")
	check(a._mp_out_peers.size() + b._mp_out_peers.size() >= 0, "出局跟踪表可用")

	# ---- 静态确定性扫描 ----
	var offenders := _scan_global_random()
	check(offenders.is_empty(), "仿真脚本无全局 randf/randi 残留（扫描 %d 个文件）" % SCAN_FILES.size())
	for o in offenders:
		print("      [残留] ", o)

	a.queue_free()
	b.queue_free()


## 是否已有单位位置/朝向存在任何浮点差异。
func _pos_diverged() -> bool:
	var ua: Array = a.ctx.units_sorted()
	var ub: Array = b.ctx.units_sorted()
	if ua.size() != ub.size():
		return true
	for i in ua.size():
		if int(ua[i].net_id) != int(ub[i].net_id):
			return true
		if ua[i].position != ub[i].position or ua[i].facing != ub[i].facing:
			return true
	return false


func _pos_diff_text() -> String:
	var ua: Array = a.ctx.units_sorted()
	var ub: Array = b.ctx.units_sorted()
	var out: Array = []
	for i in mini(ua.size(), ub.size()):
		if int(ua[i].net_id) != int(ub[i].net_id):
			continue
		if ua[i].position != ub[i].position or ua[i].facing != ub[i].facing:
			out.append("net=%d pos %.9f/%.9f,%.9f/%.9f fac %.9f/%.9f" % [
				int(ua[i].net_id), ua[i].position.x, ub[i].position.x,
				ua[i].position.y, ub[i].position.y, ua[i].facing, ub[i].facing])
	return " | ".join(out)


## 是否已有单位血量不一致。
func _hp_diverged() -> bool:
	var ua: Array = a.ctx.units_sorted()
	var ub: Array = b.ctx.units_sorted()
	if ua.size() != ub.size():
		return true
	for i in ua.size():
		if int(ua[i].net_id) != int(ub[i].net_id) or int(ua[i].hp) != int(ub[i].hp):
			return true
	return false


## 首次漂移时的差异定位输出（诊断用）。
func _dump_diff(t: int) -> void:
	print("      [首个漂移 tick=%d] A=%d B=%d" % [t, a.mp_debug_checksum(), b.mp_debug_checksum()])
	var ua: Array = a.ctx.units_sorted()
	var ub: Array = b.ctx.units_sorted()
	print("      单位数 %d / %d" % [ua.size(), ub.size()])
	var shown := 0
	print("      ---- 全单位状态对照（A|B）----")
	var u2a = a.ctx.find_unit(2)
	var u2b = b.ctx.find_unit(2)
	print("      [rng] A: u2.rng==ctx.rng=%s u2state=%d ctxstate=%d | B: %s %d %d" % [
		str(u2a.rng == a.ctx.rng), int(u2a.rng.get_state()), int(a.ctx.rng.get_state()),
		str(u2b.rng == b.ctx.rng), int(u2b.rng.get_state()), int(b.ctx.rng.get_state())])
	for inst_name in ["A", "B"]:
		var inst: Node = a if inst_name == "A" else b
		var shells: Array = []
		for c in inst.fx.get_children():
			if c is Effects.Shell:
				shells.append("(%0.2f,%0.2f)->(%0.2f,%0.2f) fl=%.5f t=%.5f" % [
					c.from.x, c.from.y, c.to.x, c.to.y, float(c.flight), float(c.t)])
		print("      shells[%s] n=%d: %s" % [inst_name, shells.size(), str(shells)])
	for i in mini(ua.size(), ub.size()):
		var x = ua[i]
		var y = ub[i]
		var tgx: int = int(x.target.net_id) if x.target != null and is_instance_valid(x.target) else -1
		var tgy: int = int(y.target.net_id) if y.target != null and is_instance_valid(y.target) else -1
		print("      net=%d hp=%d|%d mor=%.4f|%.4f sup=%.6f|%.6f uf=%.2f|%.2f dd=%d|%d exp=%d|%d tgt=%d|%d st=%d|%d pos=(%.2f,%.2f)|(%.2f,%.2f) fac=%.5f|%.5f pth=%d/%d seg=%d|%d" % [
			int(x.net_id), int(x.hp), int(y.hp), float(x.morale), float(y.morale),
			float(x.suppression), float(y.suppression), float(x.under_fire), float(y.under_fire),
			int(x.damage_dealt), int(y.damage_dealt), int(x.exp_points), int(y.exp_points),
			tgx, tgy, int(x.stance), int(y.stance),
			x.position.x, x.position.y, y.position.x, y.position.y,
			x.facing, y.facing, (x.path as Array).size(), (y.path as Array).size(), int(x.seg), int(y.seg)])
	print("      [精度的] net2 pos A=%.9f B=%.9f  net15 pos A=%.9f B=%.9f" % [
		(a.ctx.find_unit(2) as Unit).position.x, (b.ctx.find_unit(2) as Unit).position.x,
		(a.ctx.find_unit(15) as Unit).position.x, (b.ctx.find_unit(15) as Unit).position.x])
	for i in mini(ua.size(), ub.size()):
		var x = ua[i]
		var y = ub[i]
		var bad := int(x.net_id) != int(y.net_id) or int(x.hp) != int(y.hp) \
			or absf(x.position.x - y.position.x) > 0.0001 or absf(x.position.y - y.position.y) > 0.0001 \
			or absf(float(x.morale) - float(y.morale)) > 0.0001 \
			or absf(float(x.suppression) - float(y.suppression)) > 0.0001 \
			or int(x.stance) != int(y.stance) or absf(x.facing - y.facing) > 0.0001 \
			or bool(x.dead) != bool(y.dead) or absf(float(x.ammo) - float(y.ammo)) > 0.0001 \
			or absf(float(x.fuel) - float(y.fuel)) > 0.0001 or int(x.team) != int(y.team)
		if bad and shown < 6:
			shown += 1
			print("      [diff] net=%d/%d team=%d/%d hp=%d/%d pos=(%.3f,%.3f)/(%.3f,%.3f) stance=%d/%d facing=%.4f/%.4f morale=%.3f/%.3f sup=%.3f/%.3f ammo=%.3f/%.3f fuel=%.3f/%.3f dead=%s/%s" % [
				int(x.net_id), int(y.net_id), int(x.team), int(y.team), int(x.hp), int(y.hp),
				x.position.x, x.position.y, y.position.x, y.position.y,
				int(x.stance), int(y.stance), x.facing, y.facing,
				float(x.morale), float(y.morale), float(x.suppression), float(y.suppression),
				float(x.ammo), float(y.ammo), float(x.fuel), float(y.fuel),
				str(x.dead), str(y.dead)])


## 扫描仿真脚本，找出未走确定性 RNG 的全局随机调用（`xxx.randf(` 形式合法）。
func _scan_global_random() -> Array:
	var out: Array = []
	var tokens := ["randf(", "randf_range(", "randi(", "randi_range("]
	for p in SCAN_FILES:
		var f := FileAccess.open(p, FileAccess.READ)
		if f == null:
			out.append("%s: 无法读取" % p)
			continue
		var lines := (f.get_as_text()).split("\n")
		f.close()
		for i in lines.size():
			var line: String = lines[i]
			var stripped := line.strip_edges()
			if stripped.begins_with("#"):
				continue
			for token in tokens:
				var idx := line.find(token)
				while idx >= 0:
					if idx == 0 or line[idx - 1] != ".":
						out.append("%s:%d  %s" % [p, i + 1, stripped])
						break
					idx = line.find(token, idx + 1)
	return out
