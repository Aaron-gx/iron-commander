extends Node
## Autoload: CommandBus —— 锁步命令流核心。
##
## 只传命令，不传状态：客户端用 `client_send_command` 上报意图，主机校验后
## 用 `broadcast_command` 把「执行 tick + 命令批次」广播给所有端；所有端在
## **同一 tick** 以**同一顺序**应用同一批次，从而保证确定性一致。
##
## 时序（10Hz，`INPUT_DELAY_TICKS = 3` ⇒ 300ms 输入延迟缓冲）：
## ```
##  tick T      推入命令 → 调度到 exec_tick = T + DELAY
##  tick T 末   flush_tick(T) → 主机广播 _outbox[T + DELAY]
##  tick E 初   begin_tick(E) → 全端应用同一批次 → _simulate_tick()
## ```
## 该缓冲覆盖策划书 §7 要求的 150ms 延迟 + 3% 丢包（reliable 重传）后仍能对齐。

signal batch_applied(tick: int, batch: Array)
signal command_rejected(reason: String, sender: int, cmd_type: int)

enum Cmd {
	DEPLOY_UNIT,
	ORDER_MOVE,
	ORDER_ATTACK,
	ORDER_ATTACK_MOVE,
	ORDER_STOP,
	ORDER_HOLD,
	BUILD_FORT,
	CALL_BARRAGE,
	CALL_SKILL,
	CALL_AIR,
	RECON,
	SET_GROUP,
}

const CMD_NAMES := [
	"DEPLOY_UNIT", "ORDER_MOVE", "ORDER_ATTACK", "ORDER_ATTACK_MOVE",
	"ORDER_STOP", "ORDER_HOLD", "BUILD_FORT", "CALL_BARRAGE",
	"CALL_SKILL", "CALL_AIR", "RECON", "SET_GROUP",
]

const MAX_COMMANDS_PER_TICK := 64
const INPUT_DELAY_TICKS := 3

## 已应用命令的完整流水（调试/录像）。
var command_queue: Array[Dictionary] = []

var current_tick := 0
var spectator := false
var rejected_count := 0
var late_dropped := 0
var applied_count := 0

## 主机校验回调：(cmd_type:int, payload:Dictionary, sender:int) -> bool
var validator: Callable = Callable()
## 应用回调：(cmd_type:int, payload:Dictionary, sender:int) -> void
var applier: Callable = Callable()
## 观战者判定回调：(peer_id:int) -> bool
var spectator_check: Callable = Callable()

var _next_seq := 0
var _outbox: Dictionary = {}      # exec_tick -> Array[Dictionary]（主机待广播）
var _inbox: Dictionary = {}       # exec_tick -> Array[Dictionary]（全端待应用）
var _last_seq_by_sender: Dictionary = {}
var _tick_cmd_count: Dictionary = {}   # sender -> int（本 tick 已接收数）


func _ready() -> void:
	# 默认无校验（单机/离线路径）——多人时由 battle_scene 注入真实校验器。
	pass


func reset() -> void:
	command_queue.clear()
	current_tick = 0
	rejected_count = 0
	late_dropped = 0
	applied_count = 0
	_next_seq = 0
	_outbox.clear()
	_inbox.clear()
	_last_seq_by_sender.clear()
	_tick_cmd_count.clear()


# ==================== 本地命令 ====================

## 主机/客户端本地命令入口。观战者无输入。
func push_local(cmd_type: int, payload: Dictionary) -> void:
	if spectator:
		return
	var seq := _next_seq
	_next_seq += 1
	if _online():
		if multiplayer.is_server():
			if not _validate(cmd_type, payload, 1):
				reject("本地命令校验失败", 1, cmd_type)
				return
			_schedule(_make_cmd(cmd_type, payload, seq, 1))
		else:
			client_send_command.rpc_id(1, cmd_type, payload, seq)
	else:
		# 离线（单机 / 进程内测试）：立即应用，语义与在线一致（先命令后模拟）。
		apply_batch([_make_cmd(cmd_type, payload, seq, 1)])


func _make_cmd(cmd_type: int, payload: Dictionary, seq: int, sender: int) -> Dictionary:
	return {"seq": seq, "type": cmd_type, "payload": payload, "sender": sender}


## 每 tick 末尾调用：主机把「执行 tick 落在视野内」的批次全部广播出去，
## 每个批次带着自己的执行 tick，接收端据此在正确的 tick 应用。
func flush_tick(tick: int) -> void:
	if not _online() or not multiplayer.is_server():
		_purge_late(tick)
		return
	var horizon := tick + INPUT_DELAY_TICKS
	var due: Array = []
	for k in _outbox.keys():
		if int(k) <= horizon:
			due.append(int(k))
	due.sort()
	for k in due:
		var batch: Array = _outbox[k]
		_outbox.erase(k)
		if not batch.is_empty():
			broadcast_command.rpc(k, batch)
	_purge_late(tick)


func _purge_late(tick: int) -> void:
	var stale: Array = []
	for k in _outbox.keys():
		if int(k) <= tick:
			stale.append(k)
	for k in stale:
		_outbox.erase(k)


func _schedule(cmd: Dictionary) -> void:
	var exec_tick: int = maxi(current_tick + INPUT_DELAY_TICKS, current_tick + 1)
	var batch: Array = _outbox.get(exec_tick, [])
	batch.append(cmd)
	_outbox[exec_tick] = batch


# ==================== 批次应用 ====================

## 每 tick 开始调用：应用本 tick 的命令批次（先命令，后模拟）。
func begin_tick(tick: int) -> void:
	current_tick = tick
	_tick_cmd_count.clear()
	var batch: Array = _inbox.get(tick, [])
	_inbox.erase(tick)
	if not batch.is_empty():
		apply_batch(batch)


## 应用一个命令批次到模拟。批次内按 (sender, seq) 固定排序，保证各端顺序一致。
func apply_batch(batch: Array) -> void:
	if batch.is_empty():
		return
	var ordered: Array = batch.duplicate()
	ordered.sort_custom(func(a, b):
		var sa := int(a.get("sender", 0))
		var sb := int(b.get("sender", 0))
		if sa != sb:
			return sa < sb
		return int(a.get("seq", 0)) < int(b.get("seq", 0)))
	for cmd in ordered:
		if typeof(cmd) != TYPE_DICTIONARY:
			continue
		var c: Dictionary = cmd
		command_queue.append(c)
		applied_count += 1
		if applier.is_valid():
			applier.call(int(c.get("type", 0)), Dictionary(c.get("payload", {})), int(c.get("sender", 1)))
	batch_applied.emit(current_tick, ordered)


# ==================== 网络入口 ====================

## 主机侧的远端命令准入检查。返回 true 表示已接受并调度。
## `client_send_command`（真实网络路径）与验收测试都走这里，保证被测逻辑与线上一致。
func ingest_remote(sender: int, cmd_type: int, payload: Dictionary, seq: int) -> bool:
	if sender <= 0:
		return false
	if _is_spectator_peer(sender):
		reject("观战者不可下达命令", sender, cmd_type)
		return false
	if not _accept_seq(sender, seq):
		reject("命令序号异常（重复或乱序）", sender, cmd_type)
		return false
	var cnt: int = int(_tick_cmd_count.get(sender, 0))
	if cnt >= MAX_COMMANDS_PER_TICK:
		reject("命令频率超限", sender, cmd_type)
		return false
	_tick_cmd_count[sender] = cnt + 1
	if not _validate(cmd_type, payload, sender):
		reject("命令校验失败（越权或非法目标）", sender, cmd_type)
		return false
	_schedule(_make_cmd(cmd_type, payload, seq, sender))
	return true


## 客户端 → 主机：上报意图。
@rpc("any_peer", "reliable")
func client_send_command(cmd_type: int, payload: Dictionary, seq: int) -> void:
	if not _online() or not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		return
	ingest_remote(sender, cmd_type, payload, seq)


## 主机 → 全员：广播命令批次（含自己 call_local）。
@rpc("authority", "reliable", "call_local")
func broadcast_command(exec_tick: int, batch: Array) -> void:
	_deliver(exec_tick, batch)


func _deliver(exec_tick: int, batch: Array) -> void:
	if exec_tick < current_tick:
		late_dropped += batch.size()
		return
	var buf: Array = _inbox.get(exec_tick, [])
	buf.append_array(batch)
	_inbox[exec_tick] = buf


# ==================== 校验 ====================

func _validate(cmd_type: int, payload: Dictionary, sender: int) -> bool:
	if validator.is_valid():
		return bool(validator.call(cmd_type, payload, sender))
	return true


func _accept_seq(sender: int, seq: int) -> bool:
	var last: int = int(_last_seq_by_sender.get(sender, -1))
	if seq <= last:
		return false
	_last_seq_by_sender[sender] = seq
	return true


func _is_spectator_peer(peer_id: int) -> bool:
	if spectator_check.is_valid():
		return bool(spectator_check.call(peer_id))
	return false


func reject(reason: String, sender: int, cmd_type: int) -> void:
	rejected_count += 1
	command_rejected.emit(reason, sender, cmd_type)


# ==================== 工具 ====================

func cmd_name(cmd_type: int) -> String:
	if cmd_type >= 0 and cmd_type < CMD_NAMES.size():
		return CMD_NAMES[cmd_type]
	return "UNKNOWN(%d)" % cmd_type


func pending_outbox_count() -> int:
	var n := 0
	for k in _outbox.keys():
		n += (_outbox[k] as Array).size()
	return n


func pending_inbox_count() -> int:
	var n := 0
	for k in _inbox.keys():
		n += (_inbox[k] as Array).size()
	return n


func _online() -> bool:
	return multiplayer != null and multiplayer.has_multiplayer_peer()
