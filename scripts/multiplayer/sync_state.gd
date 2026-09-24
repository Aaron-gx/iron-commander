extends Node
## Autoload: SyncState —— 确定性会话上下文 + 一致性校验和 + 快照重建 + 漂移检测。
##
## 权威铁律：校验和由各端自行计算（各端跑同一份确定性模拟），客户端上报主机，
## 主机比对；不一致则标记漂移并触发快照重建。中途加入的观战者同样走快照重建。
##
## 说明：`report_checksum` 在策划书 §1.3 的签名基础上增加了 `tick` 形参。
## 原因是主机需要把上报值与「同一 tick 的本地校验和」比对；若不带 tick，
## 上报到达时主机的本地校验和可能已经推进，比对结果不可靠。

signal checksum_mismatch(local_checksum: int, remote_checksum: int, peer_id: int, tick: int)
signal checksum_ok(tick: int, peer_id: int)
signal snapshot_applied(tick: int)
signal drift_recovered(peer_id: int)

const CHECKSUM_INTERVAL_TICKS := 50      # 10Hz 下 = 每 5 秒一次
const HISTORY_LIMIT := 32
const MAX_SNAPSHOT_UNITS := 6000

## 当前活跃对局上下文（线上会话）。单机也会创建，保证随机源统一。
var active_ctx: SimContext = null
var last_local_checksum: int = 0
var last_checksum_tick: int = 0
var drift_count: int = 0

var checksum_interval_ticks := CHECKSUM_INTERVAL_TICKS

var _remote_checksums: Dictionary = {}   # peer_id -> {tick:int, checksum:int}
var _local_history: Dictionary = {}      # tick -> checksum
var _history_ticks: Array = []
var _drift_log: Array = []


# ==================== 会话生命周期 ====================

func begin_session(ctx: SimContext) -> void:
	active_ctx = ctx
	last_local_checksum = 0
	last_checksum_tick = 0
	_remote_checksums.clear()
	_local_history.clear()
	_history_ticks.clear()


func end_session() -> void:
	active_ctx = null


func active() -> SimContext:
	return active_ctx


# ==================== 校验和 ====================

## 对「存活单位 ID + 关键属性」做纯整数哈希（位置/士气等浮点先量化）。
func compute_checksum(ctx: SimContext = null) -> int:
	var c: SimContext = ctx if ctx != null else active_ctx
	if c == null:
		return 0
	var vals: Array = []
	vals.append(c.unit_count())
	vals.append(c.net_id_counter)
	for u in c.units_sorted():
		var q := Determinism.quantize_pos(u.position)
		vals.append(int(u.net_id))
		vals.append(int(u.team))
		vals.append(1 if u.dead else 0)
		vals.append(int(u.hp))
		vals.append(Determinism.quantize_f(u.ammo))
		vals.append(Determinism.quantize_f(u.fuel))
		vals.append(Determinism.quantize_f(u.morale))
		vals.append(Determinism.quantize_f(u.suppression))
		vals.append(q.x)
		vals.append(q.y)
		vals.append(int(u.stance))
		vals.append(Determinism.quantize_f(u.facing))
	var cs := Determinism.fnv1a_ints(vals)
	last_local_checksum = cs
	return cs


func should_check(tick: int) -> bool:
	return tick > 0 and tick % maxi(1, checksum_interval_ticks) == 0


## 在固定 tick 末尾调用：计算本地校验和，并按身份广播/上报。
func tick_checksum(tick: int, ctx: SimContext = null) -> int:
	var cs := compute_checksum(ctx)
	last_checksum_tick = tick
	_local_history[tick] = cs
	_history_ticks.append(tick)
	while _history_ticks.size() > HISTORY_LIMIT:
		var old: int = _history_ticks.pop_front()
		_local_history.erase(old)
	if _online():
		if multiplayer.is_server():
			broadcast_checksum.rpc(tick, cs)
			_register_remote(multiplayer.get_unique_id(), cs, tick)
		else:
			report_checksum.rpc_id(1, multiplayer.get_unique_id(), cs, tick)
	return cs


@rpc("authority", "reliable", "call_local")
func broadcast_checksum(tick: int, checksum: int) -> void:
	if multiplayer.is_server():
		_register_remote(multiplayer.get_unique_id(), checksum, tick)
		return
	_register_remote(1, checksum, tick)
	_compare_local(1, checksum, tick)


## 客户端 → 主机：上报本端校验和。
@rpc("any_peer", "reliable")
func report_checksum(peer_id: int, checksum: int, tick: int = -1) -> void:
	if not _online() or not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	# 防冒名：sender 为 0 表示本地直调（测试），否则必须与声称的 peer_id 一致
	if sender != 0 and sender != peer_id:
		return
	if peer_id == 1:
		return
	var t: int = tick if tick >= 0 else last_checksum_tick
	_register_remote(peer_id, checksum, t)
	_compare_local(peer_id, checksum, t)


## 供测试与非网络路径直接提交（不经过 RPC）。
func submit_checksum(peer_id: int, checksum: int, tick: int) -> bool:
	_register_remote(peer_id, checksum, tick)
	return _compare_local(peer_id, checksum, tick)


func _register_remote(peer_id: int, checksum: int, tick: int) -> void:
	_remote_checksums[peer_id] = {"tick": tick, "checksum": checksum}


## 返回 true 表示一致。
func _compare_local(peer_id: int, checksum: int, tick: int) -> bool:
	var expect: int = int(_local_history.get(tick, -1))
	if expect == -1:
		return true
	if expect == checksum:
		checksum_ok.emit(tick, peer_id)
		return true
	drift_count += 1
	_drift_log.append({"peer_id": peer_id, "tick": tick, "expected": expect, "got": checksum})
	if _drift_log.size() > 64:
		_drift_log.pop_front()
	checksum_mismatch.emit(expect, checksum, peer_id, tick)
	return false


func remote_checksum(peer_id: int) -> int:
	var e: Dictionary = _remote_checksums.get(peer_id, {})
	return int(e.get("checksum", -1))


func drift_log() -> Array:
	return _drift_log.duplicate()


func reset_drift() -> void:
	drift_count = 0
	_drift_log.clear()


# ==================== 快照 ====================

## 全量快照：种子 + RNG 内部状态 + 净 ID 计数 + 单位状态。用于中途观战/重连/漂移兜底。
func build_snapshot(ctx: SimContext = null, tick: int = -1) -> Dictionary:
	var c: SimContext = ctx if ctx != null else active_ctx
	if c == null:
		return {}
	var list: Array = []
	var n := 0
	for u in c.units_sorted():
		if n >= MAX_SNAPSHOT_UNITS:
			break
		n += 1
		list.append({
			"net_id": int(u.net_id),
			"def_id": u.def.id,
			"team": int(u.team),
			"owner": int(u.owner_peer),
			"name": u.unit_name,
			"pos": [u.position.x, u.position.y],
			"hp": int(u.hp),
			"ammo": u.ammo,
			"fuel": u.fuel,
			"morale": u.morale,
			"suppression": u.suppression,
			"stance": int(u.stance),
			"facing": u.facing,
			"dead": u.dead,
			# 仿真相关但不在校验和里的隐藏状态：不带上它们，观战端会在
			# 「开火节奏/索敌/补给/建造」上与原局分叉（校验和随后才暴露差异）
			"under_fire": u.under_fire,
			"fired_recently": u.fired_recently,
			"scan_timer": u._scan_timer,
			"repath_timer": u._repath_timer,
			"supply_timer": u._supply_timer,
			"mine_timer": u._mine_timer,
			"refuse_cd": u._refuse_cooldown,
			"no_fire_since": u._no_fire_since,
			"ammo_reported": u._ammo_reported,
			"ammo_morale_hit": u._ammo_morale_hit,
			"exp_debt": u._exp_debt,
			"cooldowns": u.cooldowns.duplicate(),
			"hold": u.hold,
			"deploy_progress": u.deploy_progress,
			"first_shot_ready": u.first_shot_ready,
			"rout_active": u.rout_active,
			"exp_points": u.exp_points,
			"exp_level": u.exp_level,
			"kills": u.kills,
			"damage_dealt": u.damage_dealt,
			"target": int(u.target.net_id) if (u.target != null and is_instance_valid(u.target)) else -1,
			"seg": u.seg,
			"path": _pack_path(u.path),
			"has_am_dest": u.has_attack_move_dest,
			"am_dest": [u.attack_move_dest.x, u.attack_move_dest.y],
			"build_order": u.build_order.duplicate(),
		})
	return {
		"tick": tick,
		"seed": c.seed_value,
		"rng_state": c.rng.get_state(),
		"net_id_counter": c.net_id_counter,
		"mode": c.mode,
		"view_team": c.view_team,
		"units": list,
	}


## 应用快照。缺失的单位通过 `ctx.unit_factory` 重建（观战者中途加入时必须）。
func apply_snapshot(ctx: SimContext, snap: Dictionary) -> bool:
	var c: SimContext = ctx if ctx != null else active_ctx
	if c == null or snap.is_empty():
		return false
	c.rng.set_state(int(snap.get("rng_state", 1)))
	c.net_id_counter = int(snap.get("net_id_counter", c.net_id_counter))
	for entry in Array(snap.get("units", [])):
		var net_id := int(entry.get("net_id", 0))
		var u = c.find_unit(net_id)
		if u == null and c.unit_factory.is_valid():
			u = c.unit_factory.call(
				String(entry.get("def_id", "")),
				int(entry.get("team", 0)),
				net_id,
				int(entry.get("owner", 0)),
				Vector2(float(entry.get("pos", [0, 0])[0]), float(entry.get("pos", [0, 0])[1])))
			if u != null:
				c.register_unit(u)
		if u == null:
			continue
		_apply_unit_entry(u, entry, c)
	# 快照重建会新增单位（register_unit 已置脏），这里再显式置脏一次，
	# 覆盖「工厂返回 null 但 units 集合已变化」等边界，保证缓存不残留旧集合。
	c.mark_units_dirty()
	snapshot_applied.emit(int(snap.get("tick", -1)))
	return true


func _apply_unit_entry(u, entry: Dictionary, c: SimContext) -> void:
	var p: Array = entry.get("pos", [0.0, 0.0])
	u.position = Vector2(float(p[0]), float(p[1]))
	u.hp = int(entry.get("hp", u.hp))
	u.ammo = float(entry.get("ammo", u.ammo))
	u.fuel = float(entry.get("fuel", u.fuel))
	u.morale = float(entry.get("morale", u.morale))
	u.suppression = float(entry.get("suppression", u.suppression))
	u.stance = int(entry.get("stance", u.stance))
	u.facing = float(entry.get("facing", u.facing))
	u.dead = bool(entry.get("dead", u.dead))
	u.under_fire = float(entry.get("under_fire", u.under_fire))
	u.fired_recently = float(entry.get("fired_recently", u.fired_recently))
	u._scan_timer = float(entry.get("scan_timer", u._scan_timer))
	u._repath_timer = float(entry.get("repath_timer", u._repath_timer))
	u._supply_timer = float(entry.get("supply_timer", u._supply_timer))
	u._mine_timer = float(entry.get("mine_timer", u._mine_timer))
	u._refuse_cooldown = float(entry.get("refuse_cd", u._refuse_cooldown))
	u._no_fire_since = float(entry.get("no_fire_since", u._no_fire_since))
	u._ammo_reported = bool(entry.get("ammo_reported", u._ammo_reported))
	u._ammo_morale_hit = bool(entry.get("ammo_morale_hit", u._ammo_morale_hit))
	u._exp_debt = float(entry.get("exp_debt", u._exp_debt))
	u.hold = bool(entry.get("hold", u.hold))
	u.deploy_progress = float(entry.get("deploy_progress", u.deploy_progress))
	u.first_shot_ready = bool(entry.get("first_shot_ready", u.first_shot_ready))
	u.rout_active = bool(entry.get("rout_active", u.rout_active))
	u.exp_points = int(entry.get("exp_points", u.exp_points))
	u.exp_level = int(entry.get("exp_level", u.exp_level))
	u.kills = int(entry.get("kills", u.kills))
	u.damage_dealt = int(entry.get("damage_dealt", u.damage_dealt))
	var cds: Array = entry.get("cooldowns", [])
	u.cooldowns.resize(cds.size())
	for i in cds.size():
		u.cooldowns[i] = float(cds[i])
	var tgt := int(entry.get("target", -1))
	u.target = c.find_unit(tgt) if tgt >= 0 else null
	u.path = _unpack_path(entry.get("path", []))
	u.seg = int(entry.get("seg", u.seg))
	u.has_attack_move_dest = bool(entry.get("has_am_dest", u.has_attack_move_dest))
	var amd: Array = entry.get("am_dest", [])
	if amd.size() >= 2:
		u.attack_move_dest = Vector2(float(amd[0]), float(amd[1]))
	u.build_order = (entry.get("build_order", {}) as Dictionary).duplicate()
	u.visible = not u.dead


static func _pack_path(path: Array) -> Array:
	var out: Array = []
	for p in path:
		out.append([(p as Vector2).x, (p as Vector2).y])
	return out


static func _unpack_path(raw: Array) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for p in raw:
		var a: Array = p
		if a.size() >= 2:
			out.append(Vector2(float(a[0]), float(a[1])))
	return out


## 请求主机下发全量快照（中途加入观战 / 重连 / 漂移兜底）。
@rpc("any_peer", "reliable")
func request_snapshot(reason: String = "") -> void:
	if not _online() or not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		return
	send_snapshot.rpc_id(sender, build_snapshot(active_ctx, last_checksum_tick))


@rpc("authority", "reliable")
func send_snapshot(snap: Dictionary) -> void:
	apply_snapshot(active_ctx, snap)


func _online() -> bool:
	return multiplayer != null and multiplayer.has_multiplayer_peer()
