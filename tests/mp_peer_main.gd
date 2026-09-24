extends Node
## 无头对端进程（跨进程真实 ENet 验收用）。
##
## 用法：godot --headless --path <proj> res://tests/mp_peer_main.tscn -- \
##          --role=host|client --port=7791 --out=<绝对路径>
##
## 主机：建服 → 等待客户端 → 收到并广播命令 → 若干秒后把统计写入 out 文件并退出。
## 客户端：连服 → 驱动 tick → 若干秒后退出。

const RUN_SECONDS_HOST := 30.0
const RUN_SECONDS_CLIENT := 40.0
const HOST_EARLY_EXIT_AFTER := 5.0
const TICK_DELTA := 0.1

var role := "host"
var port := 7788
var out_path := ""

var _tick := 0
var _accum := 0.0
var _elapsed := 0.0
var _joined: Array = []
var _received_from_clients := 0
var _done := false


func _ready() -> void:
	_parse_args()
	NetworkManager.my_name = "对端-%s" % role
	NetworkManager.player_joined.connect(_on_player_joined)
	CommandBus.batch_applied.connect(_on_batch_applied)
	print("[MP-PEER] role=%s port=%d" % [role, port])
	if role == "host":
		var err := NetworkManager.create_server(port)
		print("[MP-PEER] create_server err=%d" % err)
	else:
		var err2 := NetworkManager.join_server("127.0.0.1", port)
		print("[MP-PEER] join_server err=%d" % err2)


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--role="):
			role = a.substr(7)
		elif a.begins_with("--port="):
			port = int(a.substr(7))
		elif a.begins_with("--out="):
			out_path = a.substr(6)


func _on_player_joined(peer_id: int, profile: Dictionary) -> void:
	if not _joined.has(peer_id):
		_joined.append(peer_id)
	print("[MP-PEER] player_joined %d %s" % [peer_id, String(profile.get("name", ""))])


func _on_batch_applied(_tick: int, batch: Array) -> void:
	for c in batch:
		if int(c.get("sender", 1)) != 1:
			_received_from_clients += 1


func _process(delta: float) -> void:
	_elapsed += delta
	_accum += delta
	while _accum >= TICK_DELTA:
		_accum -= TICK_DELTA
		_tick += 1
		CommandBus.begin_tick(_tick)
		CommandBus.flush_tick(_tick)
		# 收到客户端命令后稍等再退出，保证客户端来得及完成握手与断言
		if role == "host" and not _done and _received_from_clients > 0 and _elapsed >= HOST_EARLY_EXIT_AFTER:
			_finish()
			return
	var limit := RUN_SECONDS_HOST if role == "host" else RUN_SECONDS_CLIENT
	if not _done and _elapsed >= limit:
		_finish()


func _finish() -> void:
	_done = true
	if out_path != "":
		var players: Array = []
		for pid in NetworkManager.players.keys():
			players.append(int(pid))
		var data := {
			"role": role,
			"state": NetworkManager.state,
			"tick": _tick,
			"players": players,
			"joined": _joined,
			"client_cmds": _received_from_clients,
			"applied": CommandBus.applied_count,
			"rejected": CommandBus.rejected_count,
			"my_peer_id": NetworkManager.my_peer_id,
		}
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(data))
			f.close()
	print("[MP-PEER] done role=%s tick=%d client_cmds=%d applied=%d" % [
		role, _tick, _received_from_clients, CommandBus.applied_count])
	get_tree().quit(0)
