extends Node
## 多人地基验收：连接层生命周期、命令准入安全、跨进程真实 ENet + RPC 回环。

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
	print("MP FOUNDATION RESULT passed=%d failed=%d" % [passed, failed])
	await get_tree().process_frame
	get_tree().quit(0 if failed == 0 else 1)


func _run() -> void:
	_test_lifecycle()
	_test_command_security()
	await _test_cross_process()


# ---------- 1. 连接层生命周期 ----------

func _test_lifecycle() -> void:
	check(NetworkManager.state == "offline", "初始状态为 offline")
	check(not NetworkManager.is_online(), "离线时 is_online() 为假")
	NetworkManager.my_name = "测试指挥官"

	var err := NetworkManager.create_server(7790)
	check(err == OK, "create_server 返回 OK")
	check(NetworkManager.state == "hosting", "创建后状态为 hosting")
	check(NetworkManager.is_host, "主机标志置位")
	check(NetworkManager.players.size() == 1, "主机自动占据 1 号席位")
	check(int(NetworkManager.players[1]["name"]) != 0 or String(NetworkManager.players[1]["name"]) == "测试指挥官",
		"主机席位记录了昵称")

	check(not NetworkManager.all_ready(), "未就绪时 all_ready() 为假")
	NetworkManager.set_player_ready(true)
	check(NetworkManager.all_ready(), "就绪后 all_ready() 为真")
	check(NetworkManager.combatant_count() == 1, "参战人数统计为 1")
	check(NetworkManager.spectator_count() == 0, "观战人数为 0")

	NetworkManager.disconnect_from_network()
	check(NetworkManager.state == "offline", "断连后状态回到 offline")
	check(NetworkManager.players.is_empty(), "断连后玩家列表清空")


# ---------- 2. 命令准入安全（与线上同一函数） ----------

func _test_command_security() -> void:
	CommandBus.reset()
	CommandBus.spectator_check = func(pid: int) -> bool: return pid == 9

	check(CommandBus.ingest_remote(2, CommandBus.Cmd.ORDER_STOP, {"unit_ids": [1]}, 1),
		"合法远端命令被接受")
	check(not CommandBus.ingest_remote(2, CommandBus.Cmd.ORDER_STOP, {"unit_ids": [1]}, 1),
		"重复 seq 被拒绝（防重放）")
	check(not CommandBus.ingest_remote(2, CommandBus.Cmd.ORDER_STOP, {"unit_ids": [1]}, 0),
		"乱序 seq 被拒绝")
	check(not CommandBus.ingest_remote(9, CommandBus.Cmd.ORDER_STOP, {"unit_ids": [1]}, 7),
		"观战者命令被拒绝")
	check(not CommandBus.ingest_remote(0, CommandBus.Cmd.ORDER_STOP, {"unit_ids": [1]}, 8),
		"非法发送者被拒绝")

	CommandBus.validator = func(_t: int, _p: Dictionary, s: int) -> bool: return s != 5
	check(not CommandBus.ingest_remote(5, CommandBus.Cmd.ORDER_MOVE, {"unit_ids": [1]}, 20),
		"越权命令被校验器拦下")
	check(CommandBus.ingest_remote(6, CommandBus.Cmd.ORDER_MOVE, {"unit_ids": [1]}, 21),
		"合法命令通过校验器")

	CommandBus.validator = Callable()
	var accepted := 0
	for i in 200:
		if CommandBus.ingest_remote(3, CommandBus.Cmd.ORDER_STOP, {"unit_ids": [1]}, 1000 + i):
			accepted += 1
	check(accepted == CommandBus.MAX_COMMANDS_PER_TICK,
		"每 tick 每端命令数被限流到 %d" % CommandBus.MAX_COMMANDS_PER_TICK)
	check(CommandBus.rejected_count > 0, "被拒绝命令有计数（可观测）")

	# 批次内固定排序：同一批命令打乱顺序投递，应用结果必须一致
	CommandBus.reset()
	var batch: Array = [
		{"seq": 2, "type": CommandBus.Cmd.ORDER_STOP, "payload": {"unit_ids": [2]}, "sender": 2},
		{"seq": 1, "type": CommandBus.Cmd.ORDER_STOP, "payload": {"unit_ids": [1]}, "sender": 1},
		{"seq": 3, "type": CommandBus.Cmd.ORDER_STOP, "payload": {"unit_ids": [3]}, "sender": 1},
	]
	var applied_order: Array = []
	CommandBus.applier = func(t: int, p: Dictionary, s: int) -> void:
		applied_order.append("%d:%d" % [s, int(p["unit_ids"][0])])
	CommandBus.apply_batch(batch)
	check(applied_order == ["1:1", "1:3", "2:2"], "批次按 (sender, seq) 固定排序后应用")


# ---------- 3. 跨进程真实 ENet + RPC ----------

func _test_cross_process() -> void:
	CommandBus.reset()
	CommandBus.validator = Callable()
	CommandBus.applier = Callable()
	CommandBus.spectator_check = Callable()
	NetworkManager.disconnect_from_network()

	var out := MpNetLoopback.temp_result_path("host")
	var pid := MpNetLoopback.launch_peer("host", 7791, out)
	if pid <= 0:
		check(false, "无法拉起对端进程（Godot 可执行文件路径缺失）")
		return
	check(true, "已拉起独立对端进程作为主机")

	await get_tree().create_timer(1.6).timeout
	NetworkManager.my_name = "客户端-测试"
	var err := NetworkManager.join_server("127.0.0.1", 7791)
	check(err == OK, "join_server 发起连接")

	var deadline := Time.get_ticks_msec() + 12000
	while NetworkManager.state != "connected" and Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(0.1).timeout
	check(NetworkManager.state == "connected", "真实 ENet 连接已建立")
	# peer_id 由主机在收到 profile 后回灌，需等一个 RPC 往返
	var pid_deadline := Time.get_ticks_msec() + 5000
	while NetworkManager.my_peer_id != 2 and Time.get_ticks_msec() < pid_deadline:
		await get_tree().create_timer(0.1).timeout
	# Godot 的 ENet 客户端 peer_id 由引擎随机分配（非固定 2/3/4），
	# 主机通过 confirm_peer_id 回灌，客户端只需确认「自己不是主机(1)且与主机一致」
	check(NetworkManager.my_peer_id > 1, "客户端取得非主机 peer_id（%d，由主机确认）" % NetworkManager.my_peer_id)
	check(NetworkManager.players.has(NetworkManager.my_peer_id), "主机名单中包含本端 peer_id")

	# 上报一条命令，验证 客户端→主机→广播→客户端 的完整回环
	CommandBus.push_local(CommandBus.Cmd.ORDER_STOP, {"unit_ids": [1]})
	# 命令按「执行 tick」投递，主机的 tick 进度不回传，故本端需要多跑一段 tick
	# 才能覆盖到该批次的执行时刻（这正是输入延迟缓冲的代价）
	var tick := 0
	for i in 240:
		tick += 1
		CommandBus.begin_tick(tick)
		if i % 8 == 0:
			await get_tree().create_timer(0.03).timeout
	check(CommandBus.applied_count >= 1, "客户端收到主机广播的命令（命令回环成功）")

	var res := await MpNetLoopback.await_result(out, 10.0)
	check(not res.is_empty(), "对端进程写出了验证结果")
	check(int(res.get("client_cmds", 0)) >= 1, "主机确认收到客户端上报的命令")
	check(Array(res.get("joined", [])).size() >= 2, "主机侧玩家列表包含两个端")
	check(String(res.get("state", "")) == "hosting", "主机侧状态为 hosting")

	NetworkManager.disconnect_from_network()
	check(NetworkManager.state == "offline", "验收结束后可正常断连")
