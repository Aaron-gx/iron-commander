extends Control
## 天梯匹配大厅：段位展示、开始匹配（雷达脉冲等待）、撮合成功进入战场。

const RANK_TIERS := [
	[1800, "大师", Color(0.55, 0.42, 0.95)],
	[1650, "钻石", Color(0.35, 0.85, 0.95)],
	[1500, "白金", Color(0.45, 0.80, 0.60)],
	[1350, "黄金", Color(0.92, 0.78, 0.30)],
	[1200, "白银", Color(0.70, 0.74, 0.80)],
	[-99999, "青铜", Color(0.72, 0.52, 0.34)],
]

var _client: RankClient
var _bg: Control
var _name_lbl: Label
var _rank_lbl: Label
var _elo_lbl: Label
var _record_lbl: Label
var _match_btn: Button
var _cancel_btn: Button
var _status_lbl: Label
var _opponent_lbl: Label
var _phase := "idle"          # idle / queueing / matched
var _phase_t := 0.0
var _room_id := ""
var _seed_value := 0
var _host_me := true
var _opponent_name := ""
var _radar := 0.0


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_preset(PRESET_FULL_RECT)
	_client = RankClient.new()
	_client.player_name = NetworkManager.my_name if NetworkManager.my_name != "" else "指挥官"
	_client.base_url = "http://127.0.0.1:8000"
	add_child(_client)
	_client.request_done.connect(_on_done)
	_client.request_failed.connect(_on_fail)
	_build()
	_client.fetch_profile()


func _build() -> void:
	var layer := BgLayer.new()
	layer.set_anchors_preset(PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layer)
	_bg = layer

	var head := UITheme.make_label("天梯匹配", 32, UITheme.COL_TEXT)
	head.position = Vector2(56, 24)
	add_child(head)
	var sub := UITheme.make_label("RANKED MATCHMAKING · ELO K=32", 13, UITheme.COL_TEXT_DIM)
	sub.position = Vector2(58, 64)
	add_child(sub)

	# 指挥官卡
	var card := Panel.new()
	card.position = Vector2(56, 120)
	card.size = Vector2(520, 200)
	card.add_theme_stylebox_override("panel", _glass(UITheme.COL_BG, UITheme.COL_BORDER))
	add_child(card)
	_name_lbl = UITheme.make_label(_client.player_name, 20, UITheme.COL_TEXT)
	_name_lbl.position = Vector2(24, 20)
	card.add_child(_name_lbl)
	_rank_lbl = UITheme.make_label("—", 26, UITheme.COL_ACCENT)
	_rank_lbl.position = Vector2(24, 58)
	card.add_child(_rank_lbl)
	_elo_lbl = UITheme.make_label("积分 —", 16, UITheme.COL_TEXT_DIM)
	_elo_lbl.position = Vector2(24, 100)
	card.add_child(_elo_lbl)
	_record_lbl = UITheme.make_label("胜 0 / 负 0 · 连胜 0", 14, UITheme.COL_TEXT_DIM)
	_record_lbl.position = Vector2(24, 132)
	card.add_child(_record_lbl)

	# 匹配按钮区
	var mid := Panel.new()
	mid.position = Vector2(620, 120)
	mid.size = Vector2(640, 200)
	mid.add_theme_stylebox_override("panel", _glass(UITheme.COL_BG, UITheme.COL_BORDER))
	add_child(mid)
	_match_btn = UITheme.make_hero_button("开始匹配", 20, true)
	_match_btn.position = Vector2(150, 40)
	_match_btn.size = Vector2(340, 60)
	_match_btn.pressed.connect(_on_match)
	mid.add_child(_match_btn)
	_cancel_btn = UITheme.make_button("取消匹配", 14)
	_cancel_btn.position = Vector2(150, 112)
	_cancel_btn.size = Vector2(340, 40)
	_cancel_btn.visible = false
	_cancel_btn.pressed.connect(_on_cancel)
	mid.add_child(_cancel_btn)

	# 战绩 / 状态面板
	var right := Panel.new()
	right.position = Vector2(1300, 120)
	right.size = Vector2(560, 200)
	right.add_theme_stylebox_override("panel", _glass(UITheme.COL_BG, UITheme.COL_BORDER))
	add_child(right)
	var rh := UITheme.make_label("情报 / STATUS", 14, UITheme.COL_ACCENT)
	rh.position = Vector2(20, 14)
	right.add_child(rh)
	_status_lbl = UITheme.make_label("服务端：未连接", 13, UITheme.COL_TEXT_DIM)
	_status_lbl.position = Vector2(20, 44)
	_status_lbl.size = Vector2(520, 60)
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_status_lbl)
	_opponent_lbl = UITheme.make_label("", 15, Color(0.32, 0.82, 0.35))
	_opponent_lbl.position = Vector2(20, 118)
	_opponent_lbl.size = Vector2(520, 60)
	_opponent_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_opponent_lbl)

	var back := UITheme.make_button("返回主菜单", 15)
	back.position = Vector2(56, 960)
	back.size = Vector2(200, 46)
	back.pressed.connect(func():
		if _phase != "queueing":
			GameManager.goto_main_menu())
	add_child(back)


func _process(delta: float) -> void:
	_radar = fmod(_radar + delta * 1.8, TAU)
	if _bg:
		_bg.queue_redraw()
	if _phase == "queueing":
		_phase_t += delta
		_status_lbl.text = "正在匹配… 已等待 %.0f 秒（分差范围 ±150，优先同段位）" % _phase_t
		_match_btn.text = "匹配中…"
		_client.poll_match()


func _on_match() -> void:
	if _phase != "idle":
		return
	_phase = "queueing"
	_phase_t = 0.0
	_match_btn.disabled = true
	_cancel_btn.visible = true
	_client.queue_match()


func _on_cancel() -> void:
	_phase = "idle"
	_match_btn.disabled = false
	_match_btn.text = "开始匹配"
	_cancel_btn.visible = false
	_status_lbl.text = "已取消匹配"


func _on_done(kind: String, data: Dictionary) -> void:
	match kind:
		"profile":
			_apply_profile(data)
			_status_lbl.text = "服务端：已连接（ELO 体系 · 段位六档）"
		"queue":
			_status_lbl.text = "已进入匹配池（ticket %s）" % String(data.get("ticket", ""))
		"poll":
			if _phase == "queueing" and String(data.get("status", "")) == "matched":
				_on_matched(data)
		"report":
			_apply_profile({
				"elo": int(data.get("elo", 0)), "rank": String(data.get("rank", "")),
				"wins": int(data.get("wins", 0)), "losses": int(data.get("losses", 0)),
				"streak": int(data.get("streak", 0))})
			_status_lbl.text = "本局结算：%+d 分" % int(data.get("delta", 0))


func _on_fail(kind: String, error: String) -> void:
	if kind == "poll" and _phase == "queueing":
		return  # 轮询失败静默重试
	_status_lbl.text = "服务不可用：%s（已降级为本地提示）" % error
	_status_lbl.add_theme_color_override("font_color", Color(0.95, 0.78, 0.22))


func _on_matched(data: Dictionary) -> void:
	_phase = "matched"
	_room_id = String(data.get("room_id", ""))
	_seed_value = int(data.get("seed", 0))
	_host_me = String(data.get("host", "me")) == "me"
	var opp: Dictionary = data.get("opponent", {})
	_opponent_name = String(opp.get("name", ""))
	_opponent_lbl.text = "对手：%s（%d 分）· %d 秒后进入战场\n本端将作为%s" % [
		_opponent_name, int(opp.get("elo", 1200)), 3, "主机" if _host_me else "客机"]
	_status_lbl.text = "对局房间 %s · 锁步种子 %d" % [_room_id, _seed_value]
	await get_tree().create_timer(3.0).timeout
	if _phase != "matched":
		return
	var cfg := {
		"mode": "pvp", "map_id": "sym_battlefield", "seed": _seed_value,
		"difficulty": 3, "ai_enabled": false,
		"players": {
			1: {"name": _client.player_name, "side": 0, "team": 0, "ready": true, "spectator": false},
			2: {"name": _opponent_name, "side": 1, "team": 1, "ready": true, "spectator": false},
		},
		"teams": {"red": [1], "blue": [2]},
		"local_peer": NetworkManager.my_peer_id, "is_host": _host_me,
		"rank_room": _room_id,
	}
	NetworkManager.broadcast(cfg)


func _apply_profile(p: Dictionary) -> void:
	_name_lbl.text = _client.player_name
	_rank_lbl.text = String(p.get("rank", "—"))
	var tier_color := Color(0.72, 0.52, 0.34)
	for t in RANK_TIERS:
		if int(p.get("elo", 0)) >= int(t[0]):
			tier_color = t[2]
			break
	_rank_lbl.add_theme_color_override("font_color", tier_color)
	_elo_lbl.text = "积分 %d" % int(p.get("elo", 1200))
	_record_lbl.text = "胜 %d / 负 %d · 连胜 %d" % [
		int(p.get("wins", 0)), int(p.get("losses", 0)), int(p.get("streak", 0))]


func _glass(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.border_blend = true
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


class BgLayer extends Control:
	var _phase := 0.0

	func _process(delta: float) -> void:
		_phase = fmod(_phase + delta * 0.6, TAU)

	func _draw() -> void:
		UITheme.draw_tactical_background(self)
		var s := size
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.05, 0.08, 0.13, 0.68))
		var center := Vector2(s.x * 0.5, s.y * 0.55)
		for i in 4:
			var r := 120.0 + i * 130.0 + sin(_phase + i) * 14.0
			draw_arc(center, r, 0, TAU, 64, Color(0.22, 0.60, 0.85, 0.10 - i * 0.015), 1.5)
