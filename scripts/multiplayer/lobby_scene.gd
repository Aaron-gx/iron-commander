extends Control
## 多人作战指挥大厅：建连 / 玩家席位 / 对局配置 / 就绪 / 开局。
##
## 沿用项目约定：`.tscn` 只作挂脚本的空壳，全部控件由脚本代码构建。
## 权威铁律：阵营分配、开局时机由主机决定；客户端只上报昵称与就绪。

const HOST_PANEL_W := 520.0
const MID_PANEL_W := 660.0
const LOG_PANEL_W := 520.0
const PANEL_TOP := 118.0
const PANEL_H := 660.0

const MODES := [
	["coop", "合作战 PvE", "2-4 人同队，共抗增强 AI"],
	["pvp1v1", "PvP 1v1", "红蓝对称，正面交锋"],
	["pvp2v2", "PvP 2v2", "两队各两人，队内互见"],
	["spectator", "观战模式", "第三方只读，上帝视角"],
]

const MAPS := [
	["bridgehead", "桥头堡", "经典河谷攻防"],
	["sym_battlefield", "对称战场", "左右镜像，PvP 专用"],
]

const COLS := [
	Color(0.22, 0.85, 1.0),
	Color(0.24, 0.72, 1.0),
	Color(0.95, 0.32, 0.28),
	Color(0.32, 0.82, 0.35),
	Color(0.95, 0.78, 0.22),
]

var _bg: Control
var _status_label: Label
var _name_label: Label
var _seats_box: VBoxContainer
var _mode_opt: OptionButton
var _map_opt: OptionButton
var _diff_opt: OptionButton
var _seed_label: Label
var _log_box: VBoxContainer
var _log_scroll: ScrollContainer
var _primary_btn: Button
var _host_btn: Button
var _join_btn: Button
var _ready_btn: Button
var _rank_btn: Button
var _leave_btn: Button
var _back_btn: Button
var _hint: Label
var _ip_edit: LineEdit

var _roster_dirty := true
var _spectator_local := false
var _launched := false
var _radar_phase := 0.0
var _wait_seconds := 0.0


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_preset(PRESET_FULL_RECT)
	NetworkManager.my_name = GameManager.commander_name if GameManager.commander_name != "" else "指挥官"
	_build_background()
	_build_top_bar()
	_build_seat_panel()
	_build_config_panel()
	_build_log_panel()
	_build_bottom_bar()
	_connect_network_signals()
	_log("作战终端就绪。建立或加入房间以开始。", Color(0.4, 0.85, 1.0))
	if NetworkManager.is_online():
		_refresh_roster()
	_refresh_buttons()


func _process(delta: float) -> void:
	_radar_phase = fmod(_radar_phase + delta * 1.6, TAU)
	if _bg:
		_bg.queue_redraw()
	if _roster_dirty:
		_roster_dirty = false
		_refresh_roster()
	_refresh_status()


# ==================== 信号 ====================

func _connect_network_signals() -> void:
	NetworkManager.player_joined.connect(_on_player_joined)
	NetworkManager.player_left.connect(_on_player_left)
	NetworkManager.game_config_received.connect(_on_game_config)
	NetworkManager.connection_failed.connect(_on_connection_failed)
	NetworkManager.connection_state_changed.connect(_on_state_changed)
	NetworkManager.server_disconnected.connect(_on_server_disconnected)


func _on_player_joined(peer_id: int, profile: Dictionary) -> void:
	_roster_dirty = true
	_log("%s 进入房间（Peer %d）" % [String(profile.get("name", "?")), peer_id], Color(0.35, 0.85, 1.0))


func _on_player_left(peer_id: int) -> void:
	_roster_dirty = true
	_log("Peer %d 已离开房间" % peer_id, Color(0.95, 0.68, 0.3))


func _on_state_changed(state: String) -> void:
	_roster_dirty = true
	_refresh_buttons()
	match state:
		"hosting":
			_log("房间已创建，监听端口 %d" % NetworkManager.PORT, Color(0.32, 0.82, 0.35))
		"connecting":
			_log("正在连接主机…", Color(0.95, 0.78, 0.22))
		"connected":
			_log("已连接主机，等待主机下发对局配置", Color(0.32, 0.82, 0.35))
		_:
			_log("已断开连接", Color(0.95, 0.42, 0.32))


func _on_connection_failed(reason: String) -> void:
	_log(reason, Color(0.95, 0.32, 0.28))
	_refresh_buttons()


func _on_server_disconnected() -> void:
	_log("主机已断开，本局终止", Color(0.95, 0.32, 0.28))
	_refresh_buttons()


func _on_game_config(cfg: Dictionary) -> void:
	if _launched:
		return
	_launched = true
	_log("收到开局指令，正在进入战场…", Color(0.32, 0.82, 0.35))
	if get_node_or_null("/root/Loading"):
		await Loading.goto_scene("res://scenes/battle/battle_scene.tscn")
	else:
		GameManager.start_multiplayer(cfg)


# ==================== 背景 ====================

func _build_background() -> void:
	var layer := BgLayer.new()
	layer.set_anchors_preset(PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.radar_phase_getter = func(): return _radar_phase
	add_child(layer)
	_bg = layer


# ==================== 顶部状态栏 ====================

func _build_top_bar() -> void:
	var bar := Panel.new()
	bar.position = Vector2(0, 0)
	bar.size = Vector2(1920, 96)
	bar.anchor_right = 1.0
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.add_theme_stylebox_override("panel", _glass(Color(0.05, 0.08, 0.13, 0.92), Color(0.24, 0.60, 0.82, 0.75)))
	add_child(bar)

	var title := UITheme.make_label("多人作战指挥", 32, UITheme.COL_TEXT)
	title.position = Vector2(56, 22)
	bar.add_child(title)

	var sub := UITheme.make_label("MULTI-COMMAND TERMINAL · LOCKSTEP LINK", 13, UITheme.COL_TEXT_DIM)
	sub.position = Vector2(58, 62)
	bar.add_child(sub)

	_status_label = UITheme.make_label("", 15, UITheme.COL_ACCENT)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_label.anchor_left = 1.0
	_status_label.anchor_right = 1.0
	_status_label.offset_left = -700
	_status_label.offset_right = -56
	_status_label.offset_top = 30
	_status_label.size = Vector2(644, 24)
	bar.add_child(_status_label)

	_name_label = UITheme.make_label("", 15, UITheme.COL_TEXT_DIM)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_name_label.anchor_left = 1.0
	_name_label.anchor_right = 1.0
	_name_label.offset_left = -700
	_name_label.offset_right = -56
	_name_label.offset_top = 56
	_name_label.size = Vector2(644, 22)
	bar.add_child(_name_label)

	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "主机 IP（默认 127.0.0.1）"
	_ip_edit.text = "127.0.0.1"
	_ip_edit.position = Vector2(640, 30)
	_ip_edit.size = Vector2(300, 34)
	bar.add_child(_ip_edit)


# ==================== 左侧：玩家席位 ====================

func _build_seat_panel() -> void:
	var panel := Panel.new()
	panel.position = Vector2(56, PANEL_TOP)
	panel.size = Vector2(HOST_PANEL_W, PANEL_H)
	panel.add_theme_stylebox_override("panel", _glass(UITheme.COL_BG, UITheme.COL_BORDER))
	add_child(panel)

	var head := UITheme.make_label("作战席位 / ROSTER", 15, UITheme.COL_ACCENT)
	head.position = Vector2(22, 16)
	panel.add_child(head)

	var note := UITheme.make_label("主机为 Peer 1 · 观战席不占对战名额", 12, UITheme.COL_TEXT_DIM)
	note.position = Vector2(22, 40)
	panel.add_child(note)

	_seats_box = VBoxContainer.new()
	_seats_box.position = Vector2(18, 72)
	_seats_box.size = Vector2(HOST_PANEL_W - 36, PANEL_H - 92)
	_seats_box.add_theme_constant_override("separation", 8)
	panel.add_child(_seats_box)


func _refresh_roster() -> void:
	if _seats_box == null:
		return
	for c in _seats_box.get_children():
		c.queue_free()
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	var capacity := NetworkManager.MAX_CLIENTS + NetworkManager.MAX_SPECTATORS
	for i in capacity:
		var row := _make_seat_row(ids[i] if i < ids.size() else -1)
		_seats_box.add_child(row)
	_refresh_buttons()


func _make_seat_row(peer_id: int) -> Control:
	var row := Panel.new()
	row.custom_minimum_size = Vector2(0, 52)
	var occupied := peer_id >= 0
	var is_me := occupied and peer_id == NetworkManager.my_peer_id
	var border := UITheme.COL_BORDER
	var bg := Color(0.07, 0.12, 0.19, 0.85)
	if occupied:
		var p: Dictionary = NetworkManager.players[peer_id]
		if bool(p.get("spectator", false)):
			border = Color(0.55, 0.62, 0.72, 0.8)
		elif int(p.get("side", 0)) == 1:
			border = Color(0.95, 0.36, 0.30, 0.85)
			bg = Color(0.16, 0.09, 0.10, 0.85)
		else:
			border = Color(0.24, 0.62, 0.95, 0.85)
			bg = Color(0.07, 0.13, 0.22, 0.85)
	row.add_theme_stylebox_override("panel", _glass(bg, border, 3))

	var idx_lbl := UITheme.make_label("%02d" % (peer_id if occupied else 0), 13, UITheme.COL_TEXT_DIM)
	idx_lbl.position = Vector2(12, 16)
	row.add_child(idx_lbl)

	if not occupied:
		var empty := UITheme.make_label("— 空置席位 —", 14, Color(0.42, 0.50, 0.58, 0.8))
		empty.position = Vector2(52, 15)
		row.add_child(empty)
		return row

	var p2: Dictionary = NetworkManager.players[peer_id]
	var name_txt := String(p2.get("name", "玩家"))
	if is_me:
		name_txt += "（本端）"
	var nm := UITheme.make_label(name_txt, 15, UITheme.COL_TEXT)
	nm.position = Vector2(52, 8)
	row.add_child(nm)

	var role := "指挥官"
	var role_col := UITheme.COL_FRIENDLY
	if bool(p2.get("spectator", false)):
		role = "观战者"
		role_col = Color(0.62, 0.68, 0.76)
	elif int(p2.get("side", 0)) == 1:
		role = "蓝方 · 指挥官"
		role_col = UITheme.COL_ENEMY
	elif int(p2.get("side", 0)) == 0:
		role = "红方 · 指挥官" if NetworkManager.game_config.get("mode", "") == "pvp" else "同盟 · 指挥官"
		role_col = UITheme.COL_FRIENDLY
	var rl := UITheme.make_label(role, 12, role_col)
	rl.position = Vector2(52, 29)
	row.add_child(rl)

	var ready_txt := "已就绪" if bool(p2.get("ready", false)) else "待命"
	var ready_col := Color(0.32, 0.82, 0.35) if bool(p2.get("ready", false)) else Color(0.95, 0.78, 0.22)
	var rl2 := UITheme.make_label(ready_txt, 13, ready_col)
	rl2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rl2.position = Vector2(row.custom_minimum_size.x - 96, 17)
	rl2.size = Vector2(84, 20)
	rl2.anchor_left = 1.0
	rl2.anchor_right = 1.0
	rl2.offset_left = -104
	rl2.offset_right = -14
	row.add_child(rl2)
	return row


# ==================== 中部：对局配置 ====================

func _build_config_panel() -> void:
	var x := 56 + HOST_PANEL_W + 34
	var panel := Panel.new()
	panel.position = Vector2(x, PANEL_TOP)
	panel.size = Vector2(MID_PANEL_W, PANEL_H)
	panel.add_theme_stylebox_override("panel", _glass(UITheme.COL_BG, UITheme.COL_BORDER))
	add_child(panel)

	var head := UITheme.make_label("对局配置 / MISSION SETUP", 15, UITheme.COL_ACCENT)
	head.position = Vector2(24, 16)
	panel.add_child(head)

	var hint := UITheme.make_label("仅主机可修改；客机视角为只读", 12, UITheme.COL_TEXT_DIM)
	hint.position = Vector2(24, 40)
	panel.add_child(hint)

	var y := 78.0
	panel.add_child(_field_label("作战模式", y))
	_mode_opt = OptionButton.new()
	_mode_opt.position = Vector2(24, y + 24)
	_mode_opt.size = Vector2(MID_PANEL_W - 48, 36)
	for m in MODES:
		_mode_opt.add_item(String(m[1]))
	_mode_opt.item_selected.connect(_on_mode_changed)
	panel.add_child(_mode_opt)
	var mode_desc := UITheme.make_label(String(MODES[0][2]), 12, UITheme.COL_TEXT_DIM)
	mode_desc.position = Vector2(24, y + 64)
	mode_desc.name = "ModeDesc"
	panel.add_child(mode_desc)

	y += 108
	panel.add_child(_field_label("战场地图", y))
	_map_opt = OptionButton.new()
	_map_opt.position = Vector2(24, y + 24)
	_map_opt.size = Vector2(MID_PANEL_W - 48, 36)
	for m in MAPS:
		_map_opt.add_item(String(m[1]))
	panel.add_child(_map_opt)

	y += 92
	panel.add_child(_field_label("敌军难度", y))
	_diff_opt = OptionButton.new()
	_diff_opt.position = Vector2(24, y + 24)
	_diff_opt.size = Vector2(MID_PANEL_W - 48, 36)
	for i in 5:
		_diff_opt.add_item("等级 %d" % (i + 1))
	_diff_opt.selected = 2
	panel.add_child(_diff_opt)

	y += 92
	panel.add_child(_field_label("锁步种子", y))
	var seed_row := HBoxContainer.new()
	seed_row.position = Vector2(24, y + 24)
	seed_row.size = Vector2(MID_PANEL_W - 48, 36)
	seed_row.add_theme_constant_override("separation", 10)
	panel.add_child(seed_row)
	_seed_label = UITheme.make_label("—", 18, UITheme.COL_ACCENT)
	_seed_label.custom_minimum_size = Vector2(200, 36)
	seed_row.add_child(_seed_label)
	var reseed := UITheme.make_button("重掷种子", 13)
	reseed.custom_minimum_size = Vector2(120, 34)
	reseed.pressed.connect(_reroll_seed)
	seed_row.add_child(reseed)

	_hint = UITheme.make_label("", 13, UITheme.COL_TEXT_DIM)
	_hint.position = Vector2(24, PANEL_H - 74)
	_hint.size = Vector2(MID_PANEL_W - 48, 60)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_hint)


func _field_label(text: String, y: float) -> Label:
	var l := UITheme.make_label(text, 13, UITheme.COL_TEXT_DIM)
	l.position = Vector2(24, y)
	return l


func _on_mode_changed(idx: int) -> void:
	var desc := "ModeDesc"
	var d := find_child(desc, true, false)
	if d:
		d.text = String(MODES[idx][2])
	_spectator_local = String(MODES[idx][0]) == "spectator"
	_map_opt.selected = 1 if String(MODES[idx][0]).begins_with("pvp") else 0
	_refresh_buttons()


func _current_mode() -> String:
	return String(MODES[_mode_opt.selected][0])


func _current_map() -> String:
	return String(MAPS[_map_opt.selected][0])


func _reroll_seed() -> void:
	_seed_label.text = str(randi() % 900000 + 100000)
	_log("已重掷锁步种子：%s" % _seed_label.text, UITheme.COL_TEXT_DIM)


# ==================== 右侧：情报日志 ====================

func _build_log_panel() -> void:
	var x := 56 + HOST_PANEL_W + 34 + MID_PANEL_W + 34
	var panel := Panel.new()
	panel.position = Vector2(x, PANEL_TOP)
	panel.size = Vector2(LOG_PANEL_W, PANEL_H)
	panel.add_theme_stylebox_override("panel", _glass(UITheme.COL_BG, UITheme.COL_BORDER))
	add_child(panel)

	var head := UITheme.make_label("情报日志 / INTEL FEED", 15, UITheme.COL_ACCENT)
	head.position = Vector2(22, 16)
	panel.add_child(head)

	_log_scroll = ScrollContainer.new()
	_log_scroll.position = Vector2(14, 50)
	_log_scroll.size = Vector2(LOG_PANEL_W - 28, PANEL_H - 66)
	_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(_log_scroll)

	_log_box = VBoxContainer.new()
	_log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_box.add_theme_constant_override("separation", 6)
	_log_scroll.add_child(_log_box)


func _log(text: String, color: Color) -> void:
	if _log_box == null:
		return
	var stamp := Time.get_time_string_from_system()
	var l := UITheme.make_label("[%s] %s" % [stamp, text], 13, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(LOG_PANEL_W - 46, 0)
	_log_box.add_child(l)
	while _log_box.get_child_count() > 60:
		_log_box.get_child(0).queue_free()
	_scroll_log_to_bottom.call_deferred()


func _scroll_log_to_bottom() -> void:
	if _log_scroll != null:
		_log_scroll.scroll_vertical = int(_log_scroll.get_v_scroll_bar().max_value)


# ==================== 底部操作栏 ====================

func _build_bottom_bar() -> void:
	var bar := Panel.new()
	bar.position = Vector2(56, PANEL_TOP + PANEL_H + 24)
	bar.size = Vector2(HOST_PANEL_W + MID_PANEL_W + LOG_PANEL_W + 68, 108)
	bar.add_theme_stylebox_override("panel", _glass(Color(0.05, 0.08, 0.13, 0.92), UITheme.COL_BORDER))
	add_child(bar)

	_host_btn = UITheme.make_hero_button("创建房间", 16, true)
	_host_btn.position = Vector2(28, 30)
	_host_btn.size = Vector2(160, 48)
	_host_btn.pressed.connect(_on_create_host)
	bar.add_child(_host_btn)

	_join_btn = UITheme.make_hero_button("加入房间", 16)
	_join_btn.position = Vector2(200, 30)
	_join_btn.size = Vector2(160, 48)
	_join_btn.pressed.connect(_on_join)
	bar.add_child(_join_btn)

	_primary_btn = UITheme.make_hero_button("开始战斗", 18, true)
	_primary_btn.position = Vector2(372, 30)
	_primary_btn.size = Vector2(190, 48)
	_primary_btn.pressed.connect(_start_battle)
	bar.add_child(_primary_btn)

	_ready_btn = UITheme.make_hero_button("就绪", 16)
	_ready_btn.position = Vector2(574, 30)
	_ready_btn.size = Vector2(150, 48)
	_ready_btn.pressed.connect(_on_ready_toggle)
	bar.add_child(_ready_btn)

	_rank_btn = UITheme.make_button("天梯匹配", 15)
	_rank_btn.position = Vector2(736, 30)
	_rank_btn.size = Vector2(160, 48)
	_rank_btn.pressed.connect(func(): GameManager.goto_rank_lobby())
	bar.add_child(_rank_btn)

	_leave_btn = UITheme.make_button("离开房间", 15)
	_leave_btn.position = Vector2(908, 30)
	_leave_btn.size = Vector2(160, 48)
	_leave_btn.pressed.connect(_on_leave)
	bar.add_child(_leave_btn)

	_back_btn = UITheme.make_button("返回主菜单", 15)
	_back_btn.position = Vector2(1080, 30)
	_back_btn.size = Vector2(180, 48)
	_back_btn.pressed.connect(_on_back)
	bar.add_child(_back_btn)


func _refresh_buttons() -> void:
	if _primary_btn == null:
		return
	var online := NetworkManager.is_online()
	var is_host := NetworkManager.is_host

	_host_btn.disabled = online
	_join_btn.disabled = online
	_host_btn.visible = not online
	_join_btn.visible = not online

	if is_host:
		var combatants := NetworkManager.combatant_count()
		var can_start := NetworkManager.all_ready() and combatants >= 2
		_primary_btn.visible = true
		_primary_btn.text = "开始战斗"
		_primary_btn.disabled = not can_start
	else:
		_primary_btn.visible = false

	_ready_btn.visible = online and not is_host
	_ready_btn.disabled = not online
	var me: Dictionary = NetworkManager.players.get(NetworkManager.my_peer_id, {})
	_ready_btn.text = "取消就绪" if bool(me.get("ready", false)) else "就绪"

	_leave_btn.disabled = not online
	_rank_btn.disabled = online  # 已在房间中不再进入天梯匹配

	var cfg_readonly := online and not is_host
	_mode_opt.disabled = cfg_readonly
	_map_opt.disabled = cfg_readonly
	_diff_opt.disabled = cfg_readonly
	if _seed_label:
		_seed_label.modulate = Color(1, 1, 1, 1) if not cfg_readonly else Color(1, 1, 1, 0.45)

	if _hint:
		if not online:
			_hint.text = "以「创建房间」作为主机开局，或输入主机 IP 后加入。局域网直连需主机放行端口 %d。" % NetworkManager.PORT
		elif is_host:
			_hint.text = "等待所有指挥官就绪后即可开始战斗。本端作为主机，将权威裁定阵营分配与胜负结算。"
		else:
			_hint.text = "已连接主机。切换「就绪」等待主机开局；阵营由主机分配。"


func _refresh_status() -> void:
	if _status_label == null:
		return
	var online := NetworkManager.is_online()
	var text := "未连接"
	var col := UITheme.COL_TEXT_DIM
	if NetworkManager.state == "hosting":
		text = "主机 · 监听 %d" % NetworkManager.PORT
		col = Color(0.32, 0.82, 0.35)
	elif NetworkManager.state == "connecting":
		text = "连接中…"
		col = Color(0.95, 0.78, 0.22)
	elif NetworkManager.state == "connected":
		text = "已连接主机"
		col = UITheme.COL_ACCENT
	if online:
		var me: Dictionary = NetworkManager.players.get(NetworkManager.my_peer_id, {})
		if bool(me.get("spectator", false)):
			text += " · 观战席"
	_name_label.text = "本端昵称：%s   PeerID %d" % [NetworkManager.my_name, NetworkManager.my_peer_id]
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", col)


# ==================== 操作 ====================

func _on_create_host() -> void:
	if _seed_label.text == "—":
		_seed_label.text = str(randi() % 900000 + 100000)
	var err := NetworkManager.create_server()
	if err != OK:
		_log("创建房间失败：错误码 %d" % err, Color(0.95, 0.32, 0.28))
		return
	_refresh_roster()


func _on_join() -> void:
	var addr := _ip_edit.text.strip_edges()
	if addr == "":
		addr = "127.0.0.1"
	var err := NetworkManager.join_server(addr)
	if err != OK:
		_log("加入房间失败：错误码 %d" % err, Color(0.95, 0.32, 0.28))
		return
	_log("正在连接 %s:%d …" % [addr, NetworkManager.PORT], Color(0.95, 0.78, 0.22))
	_roster_dirty = true


func _on_ready_toggle() -> void:
	var me: Dictionary = NetworkManager.players.get(NetworkManager.my_peer_id, {})
	var now := not bool(me.get("ready", false))
	NetworkManager.set_player_ready(now)
	_log("本端已%s" % ("就绪" if now else "取消就绪"), Color(0.32, 0.82, 0.35) if now else UITheme.COL_TEXT_DIM)
	_roster_dirty = true


func _on_leave() -> void:
	NetworkManager.disconnect_from_network()
	_launched = false
	_roster_dirty = true
	_log("已离开房间", Color(0.95, 0.68, 0.3))


func _on_back() -> void:
	if NetworkManager.is_online():
		NetworkManager.disconnect_from_network()
	GameManager.goto_main_menu()


# ==================== 开局 ====================

func _host_assign() -> Dictionary:
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	var mode := _current_mode()
	var spectator := mode == "spectator"
	var combatants: Array = []
	for pid in ids:
		if int(pid) == NetworkManager.my_peer_id and spectator:
			continue
		combatants.append(pid)
	var players := {}
	var red: Array = []
	var blue: Array = []
	for i in ids.size():
		var pid: int = ids[i]
		var p: Dictionary = NetworkManager.players[pid]
		var side := 0
		var team := 0
		var is_spec := spectator and i == 0
		if not is_spec:
			var ci := combatants.find(pid)
			if mode == "pvp1v1":
				side = 0 if ci < 1 else 1
			elif mode == "pvp2v2":
				side = 0 if ci % 2 == 0 else 1
			team = side
			if side == 0:
				red.append(pid)
			else:
				blue.append(pid)
		players[pid] = {
			"name": String(p.get("name", "玩家%d" % pid)),
			"side": side,
			"team": team,
			"ready": bool(p.get("ready", false)),
			"spectator": is_spec,
		}
	return {"players": players, "red": red, "blue": blue}


func _start_battle() -> void:
	var assign := _host_assign()
	var seed_val := int(_seed_label.text) if _seed_label.text.is_valid_int() else 123456
	var mode := _current_mode()
	var is_pvp := mode.begins_with("pvp")
	var cfg := {
		"mode": "pvp" if is_pvp else "coop",
		"map_id": _current_map(),
		"seed": seed_val,
		"difficulty": _diff_opt.selected + 1,
		"ai_enabled": not is_pvp,
		"players": assign["players"],
		"teams": {"red": assign["red"], "blue": assign["blue"]},
		"local_peer": NetworkManager.my_peer_id,
		"is_host": true,
		"spectator_mode": mode == "spectator",
	}
	_log("下发对局配置：模式=%s 地图=%s 种子=%d" % [cfg["mode"], cfg["map_id"], seed_val], UITheme.COL_ACCENT)
	NetworkManager.broadcast(cfg)


# ==================== 绘制辅助 ====================

func _glass(bg: Color, border: Color, radius := 4) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.border_blend = true
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


## 背景层：战场底图 + 战术网格 + 雷达扫描微动效。
class BgLayer extends Control:
	var radar_phase_getter: Callable = Callable()

	func _draw() -> void:
		UITheme.draw_tactical_background(self)
		var s := size
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.05, 0.08, 0.13, 0.62))
		var grid_col := Color(0.22, 0.60, 0.85, 0.07)
		var step := 64.0
		var x := 0.0
		while x < s.x:
			draw_line(Vector2(x, 0), Vector2(x, s.y), grid_col, 1.0)
			x += step
		var y := 0.0
		while y < s.y:
			draw_line(Vector2(0, y), Vector2(s.x, y), grid_col, 1.0)
			y += step
		var phase := 0.0
		if radar_phase_getter.is_valid():
			phase = float(radar_phase_getter.call())
		var center := Vector2(s.x * 0.5, s.y * 0.5)
		var radius := maxf(s.x, s.y) * 0.55
		var sweep := Color(0.22, 0.85, 1.0, 0.05)
		draw_arc(center, radius * 0.55, phase, phase + 0.7, 32, sweep, 26.0)
		draw_circle(center, 3.0, Color(0.22, 0.85, 1.0, 0.35))
