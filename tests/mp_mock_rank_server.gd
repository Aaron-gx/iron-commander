class_name MpMockRankServer
extends RefCounted
## 天梯服务端的进程内等价实现（无 socket），与 `rank_server/main.py`（FastAPI）保持同一契约。
##
## 为什么不用 TCPServer 起真 HTTP：headless 下 `StreamPeerTCP` 的可用字节读取在连接
## 关闭竞态时会持续报错，噪声大且脆弱。这里把「协议逻辑」做成纯函数，测试直接注入到
## `RankClient.mock_transport`，既验证了客户端的请求构造/响应解析/ELO 与防刷规则，
## 也避免把 socket 细节混进验收。真实 HTTP 通路由 `rank_server` + `run_mp_acceptance.ps1` 覆盖。

const MIN_DURATION := 60
const REPORT_COOLDOWN := 30.0
const K := 32
const START_ELO := 1200

var players := {}          # device_id -> {name, elo, wins, losses, streak}
var queue: Array = []      # device_id
var rooms := {}            # room_id -> {seed, players:[a,b], reported:{}}
var _match_result := {}    # device_id -> 匹配响应（一次性取走）
var _last_report := {}


func transport() -> Callable:
	return Callable(self, "_dispatch")


## 与 HTTP 层解耦的分发入口：返回 Dictionary（含 detail 表示失败）。
func _dispatch(_kind: String, method: int, path: String, body: Dictionary) -> Dictionary:
	match path.split("?")[0]:
		"/api/v1/rank/queue":
			return _queue(body)
		"/api/v1/rank/poll":
			return _poll(body)
		"/api/v1/rank/report":
			return _report(body)
		"/api/v1/rank/profile":
			# GET 查询串里带 device_id（与 FastAPI 的 query 参数一致）
			var did := String(body.get("device_id", ""))
			if did == "":
				var q := path.split("?")
				if q.size() > 1:
					for kv in String(q[1]).split("&"):
						var pair := kv.split("=")
						if pair.size() == 2 and pair[0] == "device_id":
							did = pair[1]
			return _profile(did)
		"/api/v1/health":
			return {"status": "ok"}
	return {"detail": "not found"}


func _ensure(device_id: String, pname := "") -> Dictionary:
	if not players.has(device_id):
		players[device_id] = {"name": pname if pname != "" else "指挥官",
			"elo": START_ELO, "wins": 0, "losses": 0, "streak": 0}
	return players[device_id]


static func rank_of(elo: int) -> String:
	var tiers := [[1800, "大师"], [1650, "钻石"], [1500, "白金"], [1350, "黄金"], [1200, "白银"]]
	for t in tiers:
		if elo >= int(t[0]):
			return String(t[1])
	return "青铜"


static func elo_delta(a: float, b: float, won: bool) -> int:
	var expected := 1.0 / (1.0 + pow(10.0, (b - a) / 400.0))
	return int(round(K * ((1.0 if won else 0.0) - expected)))


func _queue(p: Dictionary) -> Dictionary:
	var device := String(p.get("device_id", ""))
	var prof := _ensure(device, String(p.get("name", "")))
	if String(p.get("name", "")) != "":
		prof["name"] = String(p.get("name", ""))
	if not queue.has(device):
		queue.append(device)
	return {"ticket": "tk-%d-%d" % [Time.get_ticks_msec(), randi() % 9999],
		"elo": int(prof["elo"]), "rank": rank_of(int(prof["elo"]))}


func _try_match() -> void:
	if _match_result.size() > 0 or queue.size() < 2:
		return
	var a: String = queue.pop_front()
	var b: String = queue.pop_front()
	var ea := int(_ensure(a)["elo"])
	var eb := int(_ensure(b)["elo"])
	var seed_value := randi() % 900000 + 100000
	var room := "room-%d-%d" % [Time.get_ticks_msec(), randi() % 9999]
	# 记录撮合时刻的双方积分：结算必须基于赛前积分，才能保证双方加减分严格对称
	rooms[room] = {"seed": seed_value, "players": [a, b], "reported": {},
		"elo_a": ea, "elo_b": eb}
	_match_result[a] = {"status": "matched", "room_id": room, "seed": seed_value,
		"opponent": {"name": String(_ensure(b)["name"]), "elo": eb},
		"host": "me" if ea >= eb else "opponent"}
	_match_result[b] = {"status": "matched", "room_id": room, "seed": seed_value,
		"opponent": {"name": String(_ensure(a)["name"]), "elo": ea},
		"host": "me" if eb > ea else "opponent"}


func _poll(p: Dictionary) -> Dictionary:
	var device := String(p.get("device_id", ""))
	_try_match()
	if _match_result.has(device):
		var r: Dictionary = _match_result[device]
		_match_result.erase(device)
		return r
	return {"status": "waiting", "queued": queue.size()}


func _report(p: Dictionary) -> Dictionary:
	var device := String(p.get("device_id", ""))
	var room_id := String(p.get("room_id", ""))
	var result := String(p.get("result", "win"))
	var duration := int(p.get("duration", 0))
	if not rooms.has(room_id):
		return {"detail": "对局不存在或已结算（room_id 一次性）"}
	var room: Dictionary = rooms[room_id]
	if not (room["players"] as Array).has(device):
		return {"detail": "非本对局参战者"}
	if (room["reported"] as Dictionary).has(device):
		return {"detail": "重复上报被拒绝"}
	var now := Time.get_ticks_msec() / 1000.0
	if _last_report.has(device) and now - float(_last_report[device]) < REPORT_COOLDOWN:
		return {"detail": "上报过于频繁，被防刷规则拦截"}
	if duration < MIN_DURATION:
		return {"detail": "对局时长不足 %d 秒，判定为刷分" % MIN_DURATION}
	_last_report[device] = now
	var opp := ""
	for pid in room["players"]:
		if String(pid) != device:
			opp = String(pid)
	var me := _ensure(device)
	_ensure(opp)
	var is_a := String((room["players"] as Array)[0]) == device
	var ea := float(room.get("elo_a", me["elo"])) if is_a else float(room.get("elo_b", me["elo"]))
	var eb := float(room.get("elo_b", 1200)) if is_a else float(room.get("elo_a", 1200))
	var won := result == "win"
	var delta := elo_delta(ea, eb, won)
	me["elo"] = clampi(int(ea) + delta, 100, 3000)
	if won:
		me["wins"] = int(me["wins"]) + 1
		me["streak"] = maxi(1, int(me["streak"]) + 1)
	else:
		me["losses"] = int(me["losses"]) + 1
		me["streak"] = mini(-1, int(me["streak"]) - 1)
	(room["reported"] as Dictionary)[device] = true
	if (room["reported"] as Dictionary).size() >= 2:
		rooms.erase(room_id)
	return {"elo": int(me["elo"]), "delta": delta, "rank": rank_of(int(me["elo"])),
		"wins": int(me["wins"]), "losses": int(me["losses"]), "streak": int(me["streak"])}


func _profile(device: String) -> Dictionary:
	if not players.has(device):
		return {"detail": "未注册"}
	var p: Dictionary = players[device]
	return {"name": p["name"], "elo": int(p["elo"]), "rank": rank_of(int(p["elo"])),
		"wins": int(p["wins"]), "losses": int(p["losses"]), "streak": int(p["streak"])}
