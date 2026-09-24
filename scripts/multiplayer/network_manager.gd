extends Node
## Autoload: NetworkManager —— ENet 建连/断连、玩家列表维护、对局配置广播。
##
## 权威铁律：主机（Peer 1）是唯一权威。客户端只上报「意图」与「就绪」，
## 阵营分配、开局时机、结算结果全部由主机决定并广播。

signal player_joined(peer_id: int, profile: Dictionary)
signal player_left(peer_id: int)
signal game_config_received(cfg: Dictionary)
signal connection_failed(reason: String)
signal connection_state_changed(state: String)
signal server_disconnected()

const PORT := 7777
const MAX_CLIENTS := 8
const MAX_SPECTATORS := 4

## 连接状态：offline / hosting / connecting / connected
var state: String = "offline"
var is_host := false
var my_peer_id := 1
## peer_id -> {name:String, side:int, team:int, ready:bool, spectator:bool}
var players: Dictionary = {}
var game_config: Dictionary = {}
var my_name := "指挥官"

var _peer: ENetMultiplayerPeer = null


func _ready() -> void:
	# 单机运行时也保持离线状态，不建立任何连接。
	if multiplayer.has_multiplayer_peer():
		multiplayer.multiplayer_peer = null
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


# ==================== 建连 / 断连 ====================

func create_server(port: int = PORT) -> Error:
	disconnect_from_network()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS + MAX_SPECTATORS)
	if err != OK:
		connection_failed.emit("创建房间失败（端口 %d 可能被占用）" % port)
		return err
	_peer = peer
	multiplayer.multiplayer_peer = peer
	is_host = true
	my_peer_id = 1
	_set_state("hosting")
	players.clear()
	players[1] = _make_profile(my_name, 0, 0)
	# 主机并入同一套事件流，保证 host 也能走一遍「玩家加入」逻辑
	player_joined.emit(1, players[1])
	return OK


func join_server(address: String, port: int = PORT) -> Error:
	disconnect_from_network()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		connection_failed.emit("无法连接 %s:%d" % [address, port])
		return err
	_peer = peer
	multiplayer.multiplayer_peer = peer
	is_host = false
	_set_state("connecting")
	return OK


func disconnect_from_network() -> void:
	if _peer != null:
		_peer.close()
	_peer = null
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer = null
	players.clear()
	is_host = false
	my_peer_id = 1
	game_config = {}
	_set_state("offline")


func is_online() -> bool:
	return state == "hosting" or state == "connected"


# ==================== 玩家档案 ====================

func _make_profile(p_name: String, side: int, team: int, spectator: bool = false) -> Dictionary:
	return {"name": p_name, "side": side, "team": team, "ready": false, "spectator": spectator}


## 客户端上报自己的昵称（主机据此建立/更新档案）。
@rpc("any_peer", "reliable")
func register_profile(p_name: String) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		return
	var existing: Dictionary = players.get(sender, {})
	if existing.is_empty() and players.size() >= MAX_CLIENTS + MAX_SPECTATORS:
		return
	# _on_peer_connected 会先放一个占位档案，这里用真实昵称覆盖它（不能直接 return，
	# 否则客户端永远进不了房间名单）
	var p := _make_profile(p_name, int(existing.get("side", 0)), int(existing.get("team", 0)))
	players[sender] = p
	player_joined.emit(sender, p)
	# 告知该客户端它在本局中的 peer_id（不依赖 get_unique_id 的实现细节）
	confirm_peer_id.rpc_id(sender, sender)
	# 把完整房间状态回灌给所有端，保证列表一致
	sync_roster.rpc(players)


## 主机 → 指定客户端：确认其在房间中的 peer_id。
@rpc("authority", "reliable")
func confirm_peer_id(peer_id: int) -> void:
	my_peer_id = peer_id


## 主机 → 全员：同步玩家列表（含阵营分配结果）。
@rpc("authority", "reliable", "call_local")
func sync_roster(roster: Dictionary) -> void:
	players = roster.duplicate(true)
	if multiplayer.is_server():
		my_peer_id = 1
	for pid in players.keys():
		player_joined.emit(int(pid), players[pid])


## 主机 → 全员：下发对局配置（含锁步种子）。
@rpc("authority", "reliable", "call_local")
func apply_config(cfg: Dictionary) -> void:
	game_config = cfg.duplicate(true)
	game_config_received.emit(game_config)


## 主机下发对局配置的唯一入口。
func broadcast(config: Dictionary) -> void:
	if not is_host:
		return
	game_config = config.duplicate(true)
	if multiplayer.has_multiplayer_peer():
		apply_config.rpc(game_config)
	else:
		game_config_received.emit(game_config)


## 客户端上报就绪状态；主机汇总后决定开局。
func set_player_ready(ready: bool) -> void:
	if multiplayer.has_multiplayer_peer():
		if multiplayer.is_server():
			_set_ready_local(multiplayer.get_unique_id(), ready)
			sync_roster.rpc(players)
		else:
			report_ready.rpc_id(1, ready)
	else:
		_set_ready_local(1, ready)


@rpc("any_peer", "reliable")
func report_ready(ready: bool) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		return
	_set_ready_local(sender, ready)
	sync_roster.rpc(players)


func _set_ready_local(peer_id: int, ready: bool) -> void:
	if players.has(peer_id):
		players[peer_id]["ready"] = ready


## 所有参战端（非观战者）是否都已就绪。
func all_ready() -> bool:
	var any := false
	for pid in players.keys():
		var p: Dictionary = players[pid]
		if bool(p.get("spectator", false)):
			continue
		any = true
		if not bool(p.get("ready", false)):
			return false
	return any


func side_of(peer_id: int) -> int:
	var p: Dictionary = players.get(peer_id, {})
	return int(p.get("side", 0))


func team_of(peer_id: int) -> int:
	var p: Dictionary = players.get(peer_id, {})
	return int(p.get("team", 0))


func is_spectator(peer_id: int = -1) -> bool:
	var pid := peer_id if peer_id > 0 else multiplayer.get_unique_id()
	var p: Dictionary = players.get(pid, {})
	return bool(p.get("spectator", false))


func spectator_count() -> int:
	var n := 0
	for pid in players.keys():
		if bool(players[pid].get("spectator", false)):
			n += 1
	return n


func combatant_count() -> int:
	return players.size() - spectator_count()


# ==================== 事件回调 ====================

func _on_peer_connected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	# 等待客户端上报 profile；此处仅在列表里占位，避免加入事件丢失
	if not players.has(peer_id):
		players[peer_id] = _make_profile("玩家%d" % peer_id, 0, 0)
	print("[MP] peer %d 已连接" % peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	if players.has(peer_id):
		players.erase(peer_id)
	player_left.emit(peer_id)
	if multiplayer.is_server():
		sync_roster.rpc(players)
	print("[MP] peer %d 已断开" % peer_id)


func _on_connected_to_server() -> void:
	_set_state("connected")
	register_profile.rpc_id(1, my_name)


func _on_connection_failed() -> void:
	_set_state("offline")
	connection_failed.emit("连接主机失败")


func _on_server_disconnected() -> void:
	_set_state("offline")
	server_disconnected.emit()


func _set_state(s: String) -> void:
	if state == s:
		return
	state = s
	connection_state_changed.emit(state)
