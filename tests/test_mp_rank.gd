extends Node
## 天梯验收（策划书 §5）：排队→撮合→同 room_id 与 seed→上报→ELO/段位变动→防刷。

var passed := 0
var failed := 0
var server: MpMockRankServer


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok:
		passed += 1
	else:
		failed += 1


func _ready() -> void:
	await _run()
	print("MP RANK RESULT passed=%d failed=%d" % [passed, failed])
	await get_tree().process_frame
	get_tree().quit(0 if failed == 0 else 1)


func _client(id: String, pname: String, use_mock := true) -> RankClient:
	var c := RankClient.new()
	c.device_id = id
	c.player_name = pname
	if use_mock:
		c.mock_transport = server.transport()
	add_child(c)
	return c


## 触发一个请求并等待其完成（成功或失败都返回，data 里带 detail 表示失败）。
func _call(client: RankClient, invoke: Callable, timeout := 6.0) -> Dictionary:
	var box := {"done": false, "data": {}}
	var on_ok := func(_kind: String, d: Dictionary) -> void:
		box["done"] = true
		box["data"] = d
	var on_err := func(_kind: String, msg: String) -> void:
		box["done"] = true
		box["data"] = {"detail": msg}
	client.request_done.connect(on_ok, CONNECT_ONE_SHOT)
	client.request_failed.connect(on_err, CONNECT_ONE_SHOT)
	invoke.call(client)
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while not bool(box["done"]) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if client.request_done.is_connected(on_ok):
		client.request_done.disconnect(on_ok)
	if client.request_failed.is_connected(on_err):
		client.request_failed.disconnect(on_err)
	return box["data"]


func _run() -> void:
	server = MpMockRankServer.new()
	check(server.transport().is_valid(), "内置天梯服务端就绪（与 rank_server/main.py 同契约）")

	var pa := _client("device-A", "甲")
	var pb := _client("device-B", "乙")

	# ---- 排队 ----
	var qa := await _call(pa, func(c: RankClient): c.queue_match())
	check(qa.has("ticket"), "甲进入匹配池并取得 ticket")
	var qb := await _call(pb, func(c: RankClient): c.queue_match())
	check(qb.has("ticket"), "乙进入匹配池并取得 ticket")
	check(int(qa.get("elo", 0)) == 1200, "初始 ELO 为 1200")
	check(String(qa.get("rank", "")) == "白银", "初始段位映射为白银（1200 分，六档体系）")

	# ---- 撮合 ----
	var ra := await _call(pa, func(c: RankClient): c.poll_match())
	var rb := await _call(pb, func(c: RankClient): c.poll_match())
	check(String(ra.get("status", "")) == "matched", "撮合成功")
	check(String(ra.get("room_id", "")) == String(rb.get("room_id", "")) and String(ra.get("room_id", "")) != "",
		"双方取得同一 room_id")
	check(int(ra.get("seed", 0)) == int(rb.get("seed", 0)) and int(ra.get("seed", 0)) != 0,
		"双方取得同一锁步种子（由服务器生成下发）")
	check(String(ra.get("host", "")) != String(rb.get("host", "")), "服务器指定 P2P 主机方向（分数较高者为主机）")
	var room_id := String(ra.get("room_id", ""))

	# ---- 防刷：过短对局 ----
	var short_res := await _call(pa, func(c: RankClient): c.report_result(room_id, "win", 5))
	check(short_res.has("detail"), "对局时长不足 60 秒被拒（防刷）")

	# ---- 正常上报与 ELO 结算 ----
	var win_res := await _call(pa, func(c: RankClient): c.report_result(room_id, "win", 480))
	check(win_res.has("elo"), "胜方上报成功")
	check(int(win_res.get("delta", 0)) > 0, "胜方 ELO 上升（+%d）" % int(win_res.get("delta", 0)))
	var lose_res := await _call(pb, func(c: RankClient): c.report_result(room_id, "loss", 480))
	check(lose_res.has("elo"), "负方上报成功")
	check(int(lose_res.get("delta", 0)) < 0, "负方 ELO 下降（%d）" % int(lose_res.get("delta", 0)))
	check(int(win_res.get("delta", 0)) == -int(lose_res.get("delta", 0)), "ELO 结算对称守恒（K=32）")
	check(String(win_res.get("rank", "")) != "", "上报响应携带段位")

	# ---- 防刷：重复上报 ----
	var dup := await _call(pa, func(c: RankClient): c.report_result(room_id, "win", 480))
	check(dup.has("detail"), "同一 room_id 重复上报被拒绝（一次性）")

	# ---- 防刷：上报频率 ----
	server._last_report["device-A"] = Time.get_ticks_msec() / 1000.0
	server.rooms["room-fake"] = {"seed": 1, "players": ["device-A", "device-B"], "reported": {}}
	var freq := await _call(pa, func(c: RankClient): c.report_result("room-fake", "win", 480))
	check(freq.has("detail"), "上报频率超限被拒绝")

	# ---- 段位与战绩查询 ----
	var prof := await _call(pa, func(c: RankClient): c.fetch_profile())
	check(prof.has("elo") and prof.has("rank"), "可查询天梯分与段位")
	check(int(prof.get("wins", 0)) == 1 and int(prof.get("losses", 0)) == 0, "胜/负场次正确累计")

	# ---- 真实 HTTP 路径：云端不可达时的降级提示 ----
	var dead := _client("device-C", "丙", false)
	dead.base_url = "http://127.0.0.1:1"
	var fail := await _call(dead, func(c: RankClient): c.fetch_profile(), 10.0)
	check(fail.has("detail"), "真实 HTTP 路径下服务端不可达时返回可展示的降级错误")

	for c in [pa, pb, dead]:
		c.queue_free()
