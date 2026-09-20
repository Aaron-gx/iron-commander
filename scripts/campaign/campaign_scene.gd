class_name CampaignScene
extends Control
## 战役地图：回合制战略层 — 区域占领、连接移动、补给线、手动/自动战斗、敌方AI、存档

const OWNER_COLORS := {
	0: Color(0.30, 0.52, 0.80),
	1: Color(0.80, 0.52, 0.24),
	-1: Color(0.42, 0.46, 0.42),
}
const TYPE_ICONS := {
	"hq": "★", "city": "城", "junction": "十", "field": "野",
	"airfield": "机", "fortress": "垒",
}
const MAP_LEFT := 344.0
const MAP_TOP := 64.0
const MAP_BOTTOM := 176.0

var data: Dictionary
var state := {}
var rng := RandomNumberGenerator.new()

var map_view: Control
var turn_label: Label
var weather_label: Label
var objective_label: Label
var info_box: VBoxContainer
var group_box: VBoxContainer
var log_label: Label
var end_turn_btn: Button
var prompt: Control
var prompt_title: Label
var prompt_body: Label
var end_overlay: Control
var end_title: Label
var end_body: Label
var enemy_turn_label: Label

var selected_group := ""
var selected_region := ""
var _adj := {}          # rid -> {rid: capacity}
var _battle_target := ""  # 弹窗对应的进攻目标
var _busy := false
var _time := 0.0
var _map_tf := Transform2D()
var _settings_dialog: SettingsDialog
var _help_dialog: HelpDialog


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_preset(PRESET_FULL_RECT)
	var is_sandbox: bool = GameManager.is_sandbox_campaign
	rng.seed = hash("sandbox" if is_sandbox else "campaign") % 100000
	data = DataLoader.get_sandbox() if is_sandbox else DataLoader.get_campaign()
	_build_adj()
	var saved: Dictionary = GameManager.sandbox_state if is_sandbox else GameManager.campaign_state
	if saved.is_empty():
		state = _new_state()
	else:
		state = saved
	_apply_pending_battle()
	_build_ui()
	_check_victory()
	_refresh_all()


# ==================== 数据构建 ====================

func _build_adj() -> void:
	_adj.clear()
	for r in data["regions"]:
		_adj[r["id"]] = {}
	for c in data["connections"]:
		var cap := float(c.get("capacity", 10))
		_adj[c["from"]][c["to"]] = cap
		_adj[c["to"]][c["from"]] = cap


func _new_state() -> Dictionary:
	var regions := {}
	for r in data["regions"]:
		regions[r["id"]] = int(r["owner"])
	var garrisons := {}
	var garr_cfg: Dictionary = data["enemy"]["garrisons"]
	for rid in garr_cfg.keys():
		garrisons[rid] = (garr_cfg[rid] as Array).duplicate()
	var groups: Array = []
	for g in data["player"]["groups"]:
		groups.append(_make_group(g, 0))
	for g in data["enemy"]["groups"]:
		groups.append(_make_group(g, 1))
	return {
		"turn": 1,
		"weather": "clear",
		"regions": regions,
		"garrisons": garrisons,
		"groups": groups,
		"reinforced": [],
		"group_seq": 100,
		"log": ["边境战争爆发！向东推进，夺取敌军司令部。"],
	}


func _make_group(g: Dictionary, team: int) -> Dictionary:
	return {
		"id": g["id"], "name": g["name"], "team": team,
		"region": g["region"], "units": (g["units"] as Array).duplicate(),
		"mp": 2, "supply": 1.0, "starving": 0,
	}


# ==================== 查询 ====================

func _region(rid: String) -> Dictionary:
	for r in data["regions"]:
		if r["id"] == rid:
			return r
	return {}


func _region_name(rid: String) -> String:
	return String(_region(rid).get("name", rid))


func _groups_of(team: int) -> Array:
	var list: Array = []
	for g in state["groups"]:
		if int(g["team"]) == team and (g["units"] as Array).size() > 0:
			list.append(g)
	return list


func _group(gid: String) -> Dictionary:
	for g in state["groups"]:
		if g["id"] == gid:
			return g
	return {}


func _groups_at(rid: String, team: int) -> Array:
	var list: Array = []
	for g in _groups_of(team):
		if g["region"] == rid:
			list.append(g)
	return list


func _garrison_of(rid: String) -> Array:
	var g: Array = state["garrisons"].get(rid, [])
	return g


## 区域内全部敌守军（驻军 + 敌方机动部队）
func _defenders_of(rid: String) -> Array:
	var defenders: Array = _garrison_of(rid).duplicate()
	for g in _groups_at(rid, 1):
		defenders.append_array(g["units"])
	return defenders


func _counts(units: Array) -> Dictionary:
	var c := {}
	for u in units:
		c[u] = int(c.get(u, 0)) + 1
	return c


func _units_text(units: Array) -> String:
	if units.is_empty():
		return "无"
	var c := _counts(units)
	var parts: Array = []
	for id in c.keys():
		var def := DataLoader.get_unit(String(id))
		parts.append("%s×%d" % [def.display_name if def else id, c[id]])
	return " ".join(parts)


# ==================== 补给 ====================

func _recalc_supply() -> void:
	for g in state["groups"]:
		g["supply"] = _supply_for(g)


func _supply_for(g: Dictionary) -> float:
	var team := int(g["team"])
	var sources: Array = []
	for rid in (state["regions"] as Dictionary).keys():
		if int(state["regions"][rid]) == team and float(_region(rid).get("supply_value", 0)) > 0.0:
			sources.append(rid)
	if sources.is_empty() or sources.has(g["region"]):
		return 1.0 if not sources.is_empty() else 0.0
	# BFS 最短路（只经己方区域）
	var prev := {g["region"]: ""}
	var queue: Array = [g["region"]]
	var found := false
	while not queue.is_empty() and not found:
		var cur: String = queue.pop_front()
		for nxt in (_adj[cur] as Dictionary).keys():
			if prev.has(nxt) or int(state["regions"][nxt]) != team:
				continue
			prev[nxt] = cur
			if sources.has(nxt):
				found = true
				break
			queue.append(nxt)
	if not found:
		return 0.0
	# 回溯路径取瓶颈容量
	var path_tail: String = ""
	for s in sources:
		if prev.has(s):
			path_tail = s
			break
	var bottleneck := INF
	var cur := path_tail
	while cur != "" and cur != g["region"]:
		var p: String = prev[cur]
		bottleneck = minf(bottleneck, float((_adj[p] as Dictionary).get(cur, 10)))
		cur = p
	var demand := float((g["units"] as Array).size())
	return clampf(bottleneck / maxf(demand, 1.0), 0.0, 1.0)


func _ammo_mult(group: Dictionary) -> float:
	var s := float(group.get("supply", 1.0))
	if s >= 0.8:
		return 1.0
	if s >= 0.5:
		return 0.85
	if s >= 0.2:
		return 0.7
	return 0.5


func _supply_text(s: float) -> String:
	if s >= 0.8:
		return "补给畅通"
	if s >= 0.5:
		return "补给偏低"
	if s >= 0.2:
		return "补给紧张"
	return "补给切断！"


# ==================== UI 构建 ====================

func _build_ui() -> void:
	map_view = Control.new()
	map_view.set_anchors_preset(PRESET_FULL_RECT)
	map_view.draw.connect(_draw_map)
	map_view.gui_input.connect(_on_map_input)
	add_child(map_view)

	# 顶栏
	var top := Panel.new()
	top.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
	top.offset_bottom = 54
	add_child(top)
	var top_box := HBoxContainer.new()
	top_box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	top_box.offset_left = 12
	top_box.offset_right = -12
	top_box.add_theme_constant_override("separation", 16)
	top.add_child(top_box)
	var title := UITheme.make_label("🗺 %s" % data.get("name", "边境战争"), 19, UITheme.COL_ACCENT)
	top_box.add_child(title)
	turn_label = UITheme.make_label("回合 1", 16)
	top_box.add_child(turn_label)
	weather_label = UITheme.make_label("☀ 晴", 16, UITheme.COL_TEXT_DIM)
	top_box.add_child(weather_label)
	var rank_l := UITheme.make_label("🎖 %s ⭐%d" % [GameManager.rank_name(), GameManager.reputation],
		16, UITheme.COL_TEXT_DIM)
	top_box.add_child(rank_l)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_box.add_child(spacer)
	var restart_btn := UITheme.make_button("🔄 新战役", 14)
	restart_btn.pressed.connect(_confirm_restart)
	top_box.add_child(restart_btn)
	var help_btn := UITheme.make_button("📖 手册", 14)
	help_btn.pressed.connect(_open_help)
	top_box.add_child(help_btn)
	var settings_btn := UITheme.make_button("⚙ 设置", 14)
	settings_btn.pressed.connect(_open_settings)
	top_box.add_child(settings_btn)
	var menu_btn := UITheme.make_button("🏠 主菜单", 14)
	menu_btn.pressed.connect(func(): GameManager.goto_main_menu())
	top_box.add_child(menu_btn)
	end_turn_btn = UITheme.make_button("⏭ 结束回合", 17)
	end_turn_btn.pressed.connect(_on_end_turn)
	top_box.add_child(end_turn_btn)

	# 左侧情报面板
	var left := Panel.new()
	left.set_anchors_preset(PRESET_LEFT_WIDE)
	left.offset_top = 62
	left.offset_bottom = -168
	add_child(left)
	var left_scroll := ScrollContainer.new()
	left_scroll.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	left_scroll.offset_left = 8
	left_scroll.offset_right = -8
	left_scroll.offset_top = 8
	left_scroll.offset_bottom = -8
	left.add_child(left_scroll)
	info_box = VBoxContainer.new()
	info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_box.add_theme_constant_override("separation", 6)
	left_scroll.add_child(info_box)

	# 底部编队面板
	var bottom := Panel.new()
	bottom.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	bottom.offset_top = -160
	add_child(bottom)
	group_box = VBoxContainer.new()
	group_box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	group_box.offset_left = 14
	group_box.offset_right = -14
	group_box.offset_top = 8
	group_box.offset_bottom = -8
	group_box.add_theme_constant_override("separation", 5)
	bottom.add_child(group_box)

	# 日志
	log_label = UITheme.make_label("", 13, Color(0.85, 0.88, 0.8))
	log_label.set_anchors_preset(PRESET_TOP_LEFT)
	log_label.offset_left = 352
	log_label.offset_top = 60
	log_label.offset_right = 1000
	log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(log_label)

	# 敌方回合提示
	enemy_turn_label = UITheme.make_label("── 敌方回合 ──", 26, Color(0.9, 0.6, 0.3))
	enemy_turn_label.set_anchors_preset(PRESET_CENTER)
	enemy_turn_label.offset_left = -300
	enemy_turn_label.offset_right = 300
	enemy_turn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	enemy_turn_label.modulate.a = 0.0
	add_child(enemy_turn_label)

	_build_prompt()
	_build_end_overlay()


func _build_prompt() -> void:
	prompt = Control.new()
	prompt.set_anchors_preset(PRESET_FULL_RECT)
	prompt.mouse_filter = Control.MOUSE_FILTER_STOP
	prompt.hide()
	add_child(prompt)

	var dim := ColorRect.new()
	dim.set_anchors_preset(PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.6)
	prompt.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	prompt.add_child(center)

	var p := UITheme.make_panel()
	p.custom_minimum_size = Vector2(480, 320)
	center.add_child(p)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	box.offset_left = 20
	box.offset_right = -20
	box.offset_top = 16
	box.offset_bottom = -16
	box.add_theme_constant_override("separation", 10)
	p.add_child(box)
	prompt_title = UITheme.make_label("进攻", 20, UITheme.COL_ACCENT)
	prompt_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(prompt_title)
	prompt_body = UITheme.make_label("", 15)
	prompt_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(prompt_body)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 14)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(btn_row)
	var manual := UITheme.make_button("⚔ 手动指挥", 16)
	manual.pressed.connect(func(): _resolve_prompt("manual"))
	btn_row.add_child(manual)
	var auto_btn := UITheme.make_button("⚡ 自动结算", 16)
	auto_btn.pressed.connect(func(): _resolve_prompt("auto"))
	btn_row.add_child(auto_btn)
	var cancel := UITheme.make_button("取消", 16)
	cancel.pressed.connect(func(): _resolve_prompt("cancel"))
	btn_row.add_child(cancel)


func _build_end_overlay() -> void:
	end_overlay = Control.new()
	end_overlay.set_anchors_preset(PRESET_FULL_RECT)
	end_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	end_overlay.hide()
	add_child(end_overlay)
	var dim := ColorRect.new()
	dim.set_anchors_preset(PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.7)
	end_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	end_overlay.add_child(center)

	var p := UITheme.make_panel()
	p.custom_minimum_size = Vector2(540, 360)
	center.add_child(p)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	box.offset_left = 24
	box.offset_right = -24
	box.offset_top = 20
	box.offset_bottom = -20
	box.add_theme_constant_override("separation", 14)
	p.add_child(box)
	end_title = UITheme.make_label("战役胜利！", 30, UITheme.COL_ACCENT)
	end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(end_title)
	end_body = UITheme.make_label("", 16)
	end_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(end_body)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 16)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(btn_row)
	var again := UITheme.make_button("🔄 重新开始战役", 16)
	again.pressed.connect(func():
		GameManager.reset_campaign()
		GameManager.start_campaign())
	btn_row.add_child(again)
	var menu := UITheme.make_button("🏠 返回主菜单", 16)
	menu.pressed.connect(func(): GameManager.goto_main_menu())
	btn_row.add_child(menu)


func _confirm_restart() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.dialog_text = "放弃当前战役进度，重新开始？"
	dlg.ok_button_text = "重新开始"
	dlg.cancel_button_text = "继续当前战役"
	dlg.confirmed.connect(func():
		GameManager.reset_campaign()
		GameManager.start_campaign())
	add_child(dlg)
	dlg.popup_centered()


# ==================== 刷新 ====================

func _refresh_all() -> void:
	turn_label.text = "回合 %d / %d" % [state["turn"], int(data.get("turn_limit", 20))]
	weather_label.text = WeatherSys.label(String(state["weather"]))
	weather_label.tooltip_text = "天气影响战斗：视野/移动/命中"
	_refresh_info()
	_refresh_group()
	_refresh_log()
	map_view.queue_redraw()


func _refresh_info() -> void:
	for c in info_box.get_children():
		c.queue_free()
	info_box.add_child(UITheme.make_label("── 战役目标 ──", 16, UITheme.COL_ACCENT))
	var capture: Array = data["victory"]["capture"]
	for rid in capture:
		var owned := int(state["regions"][rid]) == 0
		info_box.add_child(UITheme.make_label(
			"%s %s" % ["✅" if owned else "⬜", _region_name(rid)],
			15, UITheme.COL_TEXT if owned else UITheme.COL_TEXT_DIM))
	info_box.add_child(UITheme.make_label("", 8))
	info_box.add_child(UITheme.make_label("── 区域情报 ──", 16, UITheme.COL_ACCENT))
	if selected_region == "":
		info_box.add_child(UITheme.make_label("点击地图区域查看情报\n点击己方编队选中\n选中后点击相邻区域移动/进攻", 14, UITheme.COL_TEXT_DIM))
		return
	var r := _region(selected_region)
	var owner := int(state["regions"][selected_region])
	var owner_text := "我方" if owner == 0 else ("敌方" if owner == 1 else "中立")
	info_box.add_child(UITheme.make_label("%s（%s）" % [r["name"], owner_text], 17, UITheme.COL_ACCENT))
	var type_names := {"hq": "指挥部", "city": "城镇", "junction": "交通枢纽", "field": "野外", "airfield": "机场", "fortress": "要塞"}
	var lines: Array = [
		"类型：%s" % type_names.get(String(r["type"]), String(r["type"])),
		"防御加成：×%.1f" % float(r.get("defense_bonus", 1.0)),
	]
	if int(r.get("victory_points", 0)) > 0:
		lines.append("胜利点数：%d ⭐" % int(r["victory_points"]))
	if float(r.get("supply_value", 0)) > 0.0:
		lines.append("补给产出：%d/回合" % int(r["supply_value"]))
	info_box.add_child(UITheme.make_label("\n".join(lines), 14))
	# 守军情报：与任意我方区域相邻才可见
	var known := false
	for nxt in (_adj[selected_region] as Dictionary).keys():
		if int(state["regions"][nxt]) == 0:
			known = true
			break
	var garrison := _garrison_of(selected_region)
	var enemy_groups := _groups_at(selected_region, 1)
	var player_groups := _groups_at(selected_region, 0)
	if owner == 1:
		if known:
			var def_all: Array = _defenders_of(selected_region)
			info_box.add_child(UITheme.make_label("守军（侦察）：", 15, UITheme.COL_ACCENT))
			info_box.add_child(UITheme.make_label(_units_text(def_all), 14))
			info_box.add_child(UITheme.make_label("敌军战力约 %d" % int(AutoResolve.group_power(def_all)), 14, UITheme.COL_TEXT_DIM))
		else:
			info_box.add_child(UITheme.make_label("守军：情报不明（需相邻侦察）", 14, UITheme.COL_TEXT_DIM))
	if not garrison.is_empty() and owner != 1:
		info_box.add_child(UITheme.make_label("驻军：%s" % _units_text(garrison), 14))
	if not player_groups.is_empty():
		var names: Array = []
		for g in player_groups:
			names.append(String(g["name"]))
		info_box.add_child(UITheme.make_label("我方编队：%s" % "、".join(names), 14))
	if not enemy_groups.is_empty() and owner != 1:
		var enames: Array = []
		for g in enemy_groups:
			enames.append(String(g["name"]))
		info_box.add_child(UITheme.make_label("敌军编队：%s" % "、".join(enames), 14, Color(0.9, 0.6, 0.4)))


func _refresh_group() -> void:
	for c in group_box.get_children():
		c.queue_free()
	if selected_group == "":
		var g0: Dictionary = _first_player_group()
		if g0.is_empty():
			group_box.add_child(UITheme.make_label("没有可用编队——等待增援抵达大本营", 15, UITheme.COL_TEXT_DIM))
			return
		selected_group = String(g0["id"])
	var g := _group(selected_group)
	if g.is_empty() or (g["units"] as Array).is_empty():
		selected_group = ""
		group_box.add_child(UITheme.make_label("编队已覆灭", 15, UITheme.COL_TEXT_DIM))
		return
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 14)
	group_box.add_child(title_row)
	title_row.add_child(UITheme.make_label("⚑ %s" % g["name"], 18, UITheme.COL_ACCENT))
	title_row.add_child(UITheme.make_label("位于 %s" % _region_name(String(g["region"])), 15))
	title_row.add_child(UITheme.make_label("行动力 %d" % int(g["mp"]), 15, UITheme.COL_TEXT_DIM))
	var supply := float(g["supply"])
	var s_col := Color(0.4, 0.85, 0.45)
	if supply < 0.5:
		s_col = Color(0.9, 0.7, 0.3)
	if supply < 0.2:
		s_col = Color(0.9, 0.4, 0.3)
	title_row.add_child(UITheme.make_label(_supply_text(supply), 15, s_col))
	var bar := UITheme.make_bar(300, 12, s_col)
	bar.set_ratio(supply)
	group_box.add_child(bar)
	var units_row := HBoxContainer.new()
	units_row.add_theme_constant_override("separation", 10)
	group_box.add_child(units_row)
	units_row.add_child(UITheme.make_label("编制：", 14, UITheme.COL_TEXT_DIM))
	units_row.add_child(UITheme.make_label(_units_text(g["units"]), 15))
	units_row.add_child(UITheme.make_label("  战力 %d" % int(AutoResolve.group_power(g["units"], supply)), 14, UITheme.COL_TEXT_DIM))
	group_box.add_child(UITheme.make_label(
		"点击相邻区域：绿色=移动 · 红色=进攻（可选手动指挥或自动结算）", 13, UITheme.COL_TEXT_DIM))


func _first_player_group() -> Dictionary:
	for g in state["groups"]:
		if int(g["team"]) == 0 and (g["units"] as Array).size() > 0:
			return g
	return {}


func _refresh_log() -> void:
	var log: Array = state["log"]
	var lines: Array = []
	for i in range(log.size() - 1, maxi(-1, log.size() - 5), -1):
		lines.append(String(log[i]))
	log_label.text = "\n".join(lines)


func _log(msg: String) -> void:
	state["log"].append(msg)
	if state["log"].size() > 40:
		state["log"] = state["log"].slice(state["log"].size() - 40)
	_refresh_log()


# ==================== 地图绘制 ====================

func _v2(val) -> Vector2:
	if val is Vector2:
		return val
	if val is Array and val.size() >= 2:
		return Vector2(float(val[0]), float(val[1]))
	return Vector2.ZERO


func _map_tf_compute() -> Transform2D:
	var avail := Vector2(size.x - MAP_LEFT - 24.0, size.y - MAP_TOP - MAP_BOTTOM)
	var logical: Vector2 = _v2(data.get("map_size", [1600, 900]))
	var s := minf(avail.x / logical.x, avail.y / logical.y)
	var off := Vector2(MAP_LEFT, MAP_TOP) + (avail - logical * s) / 2.0
	return Transform2D(Vector2(s, 0.0), Vector2(0.0, s), off)


func _process(delta: float) -> void:
	_time += delta
	map_view.queue_redraw()


func _draw_map() -> void:
	_map_tf = _map_tf_compute()
	var rect := Rect2(Vector2.ZERO, size)

	# 1. 战区作战桌与军用纸质地图底色
	map_view.draw_rect(rect, Color(0.08, 0.095, 0.085))
	
	# 绘制等高线与军用纸质地图底板
	var map_area := Rect2(MAP_LEFT, MAP_TOP, size.x - MAP_LEFT - 16.0, size.y - MAP_TOP - MAP_BOTTOM)
	map_view.draw_rect(map_area, Color(0.11, 0.13, 0.115))
	map_view.draw_rect(map_area, Color(0.28, 0.35, 0.28), false, 2.0)
	
	# 纸质战术地图十字刻度网格
	var grid_step := 90.0
	var gx_count := int(map_area.size.x / grid_step) + 1
	var gy_count := int(map_area.size.y / grid_step) + 1
	for xi in gx_count:
		var x_pos := map_area.position.x + xi * grid_step
		map_view.draw_line(Vector2(x_pos, map_area.position.y), Vector2(x_pos, map_area.end.y), Color(0.18, 0.22, 0.18, 0.4), 1.0)
	for yi in gy_count:
		var y_pos := map_area.position.y + yi * grid_step
		map_view.draw_line(Vector2(map_area.position.x, y_pos), Vector2(map_area.end.x, y_pos), Color(0.18, 0.22, 0.18, 0.4), 1.0)
	
	# 右上角战术机密印章与罗盘
	map_view.draw_string(UITheme.get_font(), map_area.position + Vector2(16, 26),
		"★ TOP SECRET // OPERATIONAL THEATER MAP // SECTOR-HQ ★", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.7, 0.6, 0.3, 0.6))
	map_view.draw_string(UITheme.get_font(), Vector2(map_area.end.x - 180, map_area.position.y + 26),
		"🧭 N ↑ (GRID 32-W)", HORIZONTAL_ALIGNMENT_RIGHT, -1, 13, Color(0.6, 0.7, 0.6, 0.7))

	map_view.draw_set_transform_matrix(_map_tf)

	# 2. 战略交通线与行军干道
	for c in data["connections"]:
		var a: Vector2 = _v2(_region(c["from"])["pos"])
		var b: Vector2 = _v2(_region(c["to"])["pos"])
		var owner_a := int(state["regions"][c["from"]])
		var owner_b := int(state["regions"][c["to"]])
		var both_player := owner_a == 0 and owner_b == 0
		var both_enemy := owner_a == 1 and owner_b == 1
		var is_highway := String(c.get("type", "")) == "highway"
		
		# 底部投影阴影
		map_view.draw_line(a + Vector2(2, 3), b + Vector2(2, 3), Color(0.04, 0.05, 0.04, 0.5), 6.0 if is_highway else 4.0)
		
		var col := Color(0.35, 0.38, 0.33, 0.9)
		if both_player:
			col = Color(0.32, 0.62, 0.92, 0.9)
		elif both_enemy:
			col = Color(0.85, 0.48, 0.3, 0.9)
		
		var line_w := 6.0 if is_highway else 3.5
		map_view.draw_line(a, b, col, line_w)
		if is_highway:
			map_view.draw_line(a, b, Color(0.14, 0.16, 0.13), line_w - 2.5)

	# 3. 区域据点与战略要塞
	var pulse := 0.5 + 0.5 * sin(_time * 4.0)
	for r in data["regions"]:
		var rid: String = r["id"]
		var pos: Vector2 = _v2(r["pos"])
		var owner := int(state["regions"][rid])
		var col: Color = OWNER_COLORS[owner]
		
		# 据点多层立体徽标
		map_view.draw_circle(pos + Vector2(2, 4), 34.0, Color(0.03, 0.04, 0.03, 0.5))
		map_view.draw_circle(pos, 32.0, Color(0.10, 0.12, 0.10))
		map_view.draw_circle(pos, 28.0, col)
		map_view.draw_circle(pos, 28.0, Color(0.05, 0.07, 0.05), false, 2.0)
		
		# 内部军用类型图标
		var icon_str: String = TYPE_ICONS.get(String(r["type"]), "?")
		map_view.draw_string(UITheme.get_font(), pos + Vector2(-11, 8),
			icon_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1, 1, 1, 0.95))
			
		# 胜利点金星
		var vp := int(r.get("victory_points", 0))
		if vp > 0:
			var star_text := "★".repeat(vp)
			map_view.draw_string(UITheme.get_font(), pos + Vector2(-10 * vp, -34),
				star_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.88, 0.25))
				
		# 军事地名铭牌底板
		var name_str := String(r["name"])
		var name_pos := pos + Vector2(-48, 48)
		map_view.draw_rect(Rect2(name_pos, Vector2(96, 20)), Color(0.08, 0.10, 0.08, 0.88))
		map_view.draw_rect(Rect2(name_pos, Vector2(96, 20)), Color(0.3, 0.38, 0.3), false, 1.0)
		map_view.draw_string(UITheme.get_font(), name_pos + Vector2(0, 15),
			name_str, HORIZONTAL_ALIGNMENT_CENTER, 96, 14, Color(0.95, 0.95, 0.9))

		# 选中区域战术十字光标
		if rid == selected_region:
			map_view.draw_arc(pos, 38.0, 0, TAU, 32, Color(1.0, 0.9, 0.3), 2.5)
			map_view.draw_line(pos - Vector2(44, 0), pos - Vector2(36, 0), Color.YELLOW, 2.0)
			map_view.draw_line(pos + Vector2(36, 0), pos + Vector2(44, 0), Color.YELLOW, 2.0)
			map_view.draw_line(pos - Vector2(0, 44), pos - Vector2(0, 36), Color.YELLOW, 2.0)
			map_view.draw_line(pos + Vector2(0, 36), pos + Vector2(0, 44), Color.YELLOW, 2.0)
			
		# 可行动高亮指示
		if selected_group != "":
			var g := _group(selected_group)
			if not g.is_empty() and String(g["region"]) != rid and (_adj[String(g["region"])] as Dictionary).has(rid):
				var enemy_here := int(state["regions"][rid]) == 1 or not _defenders_of(rid).is_empty()
				var tcol := Color(0.95, 0.3, 0.25, 0.55 + 0.45 * pulse) if enemy_here else Color(0.3, 0.95, 0.45, 0.55 + 0.45 * pulse)
				map_view.draw_arc(pos, 44.0, 0, TAU, 32, tcol, 3.5)

	# 4. NATO 北约战术大兵团军标 (Tactical Counters)
	for g in state["groups"]:
		if (g["units"] as Array).is_empty():
			continue
		var rid: String = g["region"]
		var pos: Vector2 = _v2(_region(rid)["pos"])
		var team := int(g["team"])
		var siblings := _groups_at(rid, team)
		var idx := 0
		for i in siblings.size():
			if siblings[i]["id"] == g["id"]:
				idx = i
				break
		var badge_pos := pos + Vector2(-22.0 + idx * 46.0, 72.0)
		var bcol := Color(0.30, 0.55, 0.88) if team == 0 else Color(0.88, 0.44, 0.22)
		
		# 阴影与兵牌底色
		map_view.draw_rect(Rect2(badge_pos + Vector2(1, 2), Vector2(42, 20)), Color(0, 0, 0, 0.45))
		map_view.draw_rect(Rect2(badge_pos, Vector2(42, 20)), Color(0.12, 0.14, 0.12))
		map_view.draw_rect(Rect2(badge_pos, Vector2(42, 20)), bcol, false, 2.0)
		
		# NATO 步兵标志交叉线与兵力数
		map_view.draw_line(badge_pos + Vector2(4, 3), badge_pos + Vector2(14, 17), bcol.lightened(0.2), 1.2)
		map_view.draw_line(badge_pos + Vector2(14, 3), badge_pos + Vector2(4, 17), bcol.lightened(0.2), 1.2)
		map_view.draw_string(UITheme.get_font(), badge_pos + Vector2(18, 15),
			str((g["units"] as Array).size()), HORIZONTAL_ALIGNMENT_CENTER, 22, 14, Color.WHITE)
			
		if g["id"] == selected_group:
			map_view.draw_rect(Rect2(badge_pos - Vector2(3, 3), Vector2(48, 26)), Color(1.0, 0.85, 0.3), false, 2.0)

	map_view.draw_set_transform_matrix(Transform2D())


# ==================== 输入 ====================

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if _settings_dialog != null and _settings_dialog.visible:
				_settings_dialog.visible = false
				get_viewport().set_input_as_handled()
			elif _help_dialog != null and _help_dialog.visible:
				_help_dialog.visible = false
				get_viewport().set_input_as_handled()
			elif prompt != null and prompt.visible:
				_resolve_prompt("cancel")
				get_viewport().set_input_as_handled()
			elif selected_group != "" or selected_region != "":
				selected_group = ""
				selected_region = ""
				_refresh_all()
				get_viewport().set_input_as_handled()
			else:
				GameManager.goto_main_menu()
				get_viewport().set_input_as_handled()


func _on_map_input(event: InputEvent) -> void:
	if _busy or not end_overlay.is_hidden():
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var logical: Vector2 = _map_tf.affine_inverse() * event.position
		var hit := ""
		var best_d := 46.0
		for r in data["regions"]:
			var d: float = _v2(r["pos"]).distance_to(logical)
			if d < best_d:
				best_d = d
				hit = String(r["id"])
		if hit != "":
			_on_region_clicked(hit)


func _on_region_clicked(rid: String) -> void:
	AudioManager.play("click", -8.0)
	# 已选编队 → 相邻区域：移动 / 进攻
	if selected_group != "":
		var g := _group(selected_group)
		if not g.is_empty() and String(g["region"]) != rid and (_adj[String(g["region"])] as Dictionary).has(rid):
			selected_region = rid
			if int(g["mp"]) <= 0:
				_log("⚑ %s 本回合行动力耗尽" % String(g["name"]))
				_refresh_all()
				return
			var defenders := _defenders_of(rid)
			if int(state["regions"][rid]) == 1 or not defenders.is_empty():
				if int(state["regions"][rid]) == 0:
					_log("该区域已有敌军渗透，无法进入！")
					_refresh_all()
					return
				_battle_prompt(g, rid)
				return
			_move_group(g, rid)
			return
	# 点击己方编队所在区域 → 循环选择
	var pgroups := _groups_at(rid, 0)
	if not pgroups.is_empty():
		var idx := -1
		for i in pgroups.size():
			if pgroups[i]["id"] == selected_group:
				idx = i
				break
		var next_idx := (idx + 1) % (pgroups.size() + 1)
		if next_idx >= pgroups.size():
			selected_group = ""
		else:
			selected_group = String(pgroups[next_idx]["id"])
		selected_region = rid
		_refresh_all()
		return
	# 普通查看
	selected_region = rid
	selected_group = ""
	_refresh_all()


func _move_group(g: Dictionary, rid: String) -> void:
	var from_name := _region_name(String(g["region"]))
	g["region"] = rid
	g["mp"] = int(g["mp"]) - 1
	var owner := int(state["regions"][rid])
	if owner == -1:
		state["regions"][rid] = 0
		_log("⚑ %s 占领 %s（中立）" % [String(g["name"]), _region_name(rid)])
	elif owner == 1 and _defenders_of(rid).is_empty():
		state["regions"][rid] = 0
		_capture_region(rid)
	_recalc_supply()
	_save()
	_refresh_all()


func _capture_region(rid: String) -> void:
	var r := _region(rid)
	_log("🎉 攻占 %s！" % String(r["name"]))
	var vp := int(r.get("victory_points", 0))
	if vp > 0:
		var result: Dictionary = GameManager.grant_reputation(30 * vp)
		_log("获得声望 +%d%s" % [30 * vp, "，晋升！" if int(result.get("promoted_to", 0)) > 0 else ""])


# ==================== 战斗 ====================

func _battle_prompt(g: Dictionary, rid: String) -> void:
	_battle_target = rid
	var defenders := _defenders_of(rid)
	var def_power := AutoResolve.group_power(defenders, 1.0, float(_region(rid).get("defense_bonus", 1.0)))
	var atk_power := AutoResolve.group_power(g["units"], float(g["supply"]))
	prompt_title.text = "进攻 %s" % _region_name(rid)
	var odds := "势均力敌"
	if atk_power > def_power * 2.0:
		odds = "我方占优"
	elif atk_power > def_power * 1.3:
		odds = "略占上风"
	elif def_power > atk_power * 1.3:
		odds = "敌强我弱"
	prompt_body.text = "我方战力 %d  vs  敌方守军约 %d（%s）\n守军：%s\n手动指挥可微操，自动结算立即见分晓" % [
		int(atk_power), int(def_power), odds, _units_text(defenders)]
	prompt.show()


func _resolve_prompt(choice: String) -> void:
	prompt.hide()
	if choice == "cancel" or _battle_target == "":
		_battle_target = ""
		return
	var g := _group(selected_group)
	if g.is_empty():
		_battle_target = ""
		return
	var rid := _battle_target
	_battle_target = ""
	g["mp"] = 0
	if choice == "manual":
		_launch_manual(g, rid)
	else:
		_auto_battle(g, rid)


func _launch_manual(g: Dictionary, rid: String) -> void:
	state["pending"] = {"group": g["id"], "region": rid, "origin": String(g["region"])}
	_save()
	var defenders := _defenders_of(rid)
	var cfg := {
		"tutorial": false, "random_map": true,
		"seed": int(_region(rid).get("seed", 30000)) + state["turn"],
		"weather": state["weather"], "fog": true, "campaign": true,
		"barrages": 2, "ammo_mult": _ammo_mult(g),
		"player": _counts(g["units"]),
		"enemy": _counts(defenders),
	}
	GameManager.start_battle(cfg)


## 战斗场景返回：应用手动战斗结果
func _apply_pending_battle() -> void:
	var result: Dictionary = GameManager.pending_campaign_battle
	var pend: Dictionary = state.get("pending", {})
	if result.is_empty() or pend.is_empty():
		return
	GameManager.pending_campaign_battle = {}
	state.erase("pending")
	var g := _group(String(pend["group"]))
	var rid := String(pend["region"])
	if result.get("victory", false):
		if not g.is_empty():
			g["units"] = result["player_survivors"]
			g["region"] = rid
		state["regions"][rid] = 0
		state["garrisons"].erase(rid)
		for eg in _groups_at(rid, 1):
			(eg as Dictionary)["units"] = []
		_capture_region(rid)
		if not g.is_empty() and (g["units"] as Array).is_empty():
			g["units"] = []
			_log("⚔ 攻克 %s，但 %s 全军覆没" % [_region_name(rid), String(g["name"])])
		else:
			_log("⚔ 手动指挥攻克 %s！残部 %d 个单位进驻" % [_region_name(rid), (g["units"] as Array).size()])
	else:
		var surv: Array = result.get("enemy_survivors", [])
		for eg in _groups_at(rid, 1):
			(eg as Dictionary)["units"] = []
		if not surv.is_empty():
			state["garrisons"][rid] = surv
		if not g.is_empty():
			g["units"] = result["player_survivors"]
			if (g["units"] as Array).is_empty():
				_log("💀 %s 进攻失败，全军覆没" % String(g["name"]))
			else:
				_log("⚔ 进攻 %s 受挫，残部退回 %s" % [_region_name(rid), _region_name(String(g["region"]))])
	_recalc_supply()
	_check_victory()
	_save()


func _auto_battle(g: Dictionary, rid: String) -> void:
	var defenders := _defenders_of(rid)
	var result: Dictionary = AutoResolve.resolve(g["units"], defenders,
		float(g["supply"]), 1.0, float(_region(rid).get("defense_bonus", 1.0)))
	g["units"] = AutoResolve.apply_losses(g["units"], int(result["attacker_losses"]))
	var def_left: Array = AutoResolve.apply_losses(defenders, int(result["defender_losses"]))
	_fold_defenders(rid, def_left)
	if def_left.is_empty():
		state["regions"][rid] = 0
		g["region"] = rid
		_capture_region(rid)
		_log("⚡ 自动结算：攻克 %s！（损失 %d，歼敌 %d）" % [
			_region_name(rid), result["attacker_losses"], result["defender_losses"]])
	elif (g["units"] as Array).is_empty():
		_log("⚡ 自动结算：进攻 %s 失败，%s 全军覆没" % [_region_name(rid), String(g["name"])])
	else:
		_log("⚡ 自动结算：进攻 %s 受挫（损失 %d，歼敌 %d）" % [
			_region_name(rid), result["attacker_losses"], result["defender_losses"]])
	_recalc_supply()
	_check_victory()
	_save()
	_refresh_all()


## 战后守军合并回驻军
func _fold_defenders(rid: String, def_left: Array) -> void:
	for eg in _groups_at(rid, 1):
		(eg as Dictionary)["units"] = []
	if def_left.is_empty():
		state["garrisons"].erase(rid)
	else:
		state["garrisons"][rid] = def_left


# ==================== 敌方回合 ====================

func _on_end_turn() -> void:
	if _busy:
		return
	_busy = true
	end_turn_btn.disabled = true
	selected_group = ""
	_show_enemy_turn(true)
	await get_tree().create_timer(0.7).timeout
	_enemy_phase()
	await get_tree().create_timer(0.5).timeout
	_show_enemy_turn(false)
	state["turn"] = int(state["turn"]) + 1
	if state["turn"] > int(data.get("turn_limit", 20)):
		_end_campaign(false, "超过回合限制（%d 回合），攻势受挫……" % int(data.get("turn_limit", 20)))
		_busy = false
		end_turn_btn.disabled = false
		return
	state["weather"] = WeatherSys.random_weather(rng)
	_spawn_reinforcements()
	_recalc_supply()
	_starvation()
	for g in state["groups"]:
		g["mp"] = 2
	_log("── 第 %d 回合 · %s ──" % [state["turn"], WeatherSys.label(String(state["weather"]))])
	_check_victory()
	_save()
	_busy = false
	end_turn_btn.disabled = false
	_refresh_all()


func _show_enemy_turn(v: bool) -> void:
	enemy_turn_label.modulate.a = 1.0 if v else 0.0


func _enemy_phase() -> void:
	for g in _groups_of(1):
		if (g["units"] as Array).is_empty():
			continue
		_enemy_group_act(g)
	_prune_groups()


func _enemy_group_act(g: Dictionary) -> void:
	var here: String = String(g["region"])
	var adj: Array = (_adj[here] as Dictionary).keys()

	# 战略沙盘模式启用高级宏观战略 AI
	if GameManager.is_sandbox_campaign:
		var decision := StrategicAI.decide_group_action(g, state, _adj, data)
		var action := String(decision.get("action", "hold"))
		var trid := String(decision.get("target_region", here))
		if action == "attack" and trid != here and trid != "":
			_enemy_attack(g, trid)
			return
		elif (action == "move" or action == "retreat") and trid != here and trid != "":
			if _groups_at(trid, 0).is_empty():
				g["region"] = trid
				if int(state["regions"][trid]) != 1:
					state["regions"][trid] = 1
					_log("⚠ 敌军机动占领了 %s！" % _region_name(trid))
				return

	# 1. 无防守的我方区域 → 直接占领
	for rid in adj:
		if int(state["regions"][rid]) == 0 and _groups_at(rid, 0).is_empty():
			g["region"] = rid
			state["regions"][rid] = 1
			_log("⚠ 敌军占领了 %s！" % _region_name(rid))
			return
	# 2. 进攻相邻防守最弱的己方区域
	var best_rid := ""
	var best_power := INF
	for rid in adj:
		if int(state["regions"][rid]) != 0:
			continue
		var def_groups := _groups_at(rid, 0)
		if def_groups.is_empty():
			continue
		var def_units: Array = []
		for dg in def_groups:
			def_units.append_array(dg["units"])
		var power := AutoResolve.group_power(def_units, 1.0, float(_region(rid).get("defense_bonus", 1.0)))
		if power < best_power:
			best_power = power
			best_rid = rid
	if best_rid != "":
		var atk_power := AutoResolve.group_power(g["units"], float(g["supply"]))
		if atk_power > best_power * 1.1 or randf() < 0.25:
			_enemy_attack(g, best_rid)
			return
	# 3. 向最近的我方区域推进
	if int(state["turn"]) >= 2:
		var next := _bfs_step_toward(here)
		if next != "" and next != here:
			if int(state["regions"][next]) == 0:
				if _groups_at(next, 0).is_empty():
					state["regions"][next] = 1
					_log("⚠ 敌军占领了 %s！" % _region_name(next))
				else:
					_enemy_attack(g, next)
					return
			g["region"] = next


func _enemy_attack(g: Dictionary, rid: String) -> void:
	var def_groups := _groups_at(rid, 0)
	if def_groups.is_empty():
		state["regions"][rid] = 1
		g["region"] = rid
		_log("⚠ 敌军占领了 %s！" % _region_name(rid))
		return
	# 选最强防守编队应战
	var target: Dictionary = def_groups[0]
	for dg in def_groups:
		if AutoResolve.group_power(dg["units"]) > AutoResolve.group_power(target["units"]):
			target = dg
	var result: Dictionary = AutoResolve.resolve(g["units"], target["units"],
		float(g["supply"]), 1.0, float(_region(rid).get("defense_bonus", 1.0)))
	g["units"] = AutoResolve.apply_losses(g["units"], int(result["attacker_losses"]))
	target["units"] = AutoResolve.apply_losses(target["units"], int(result["defender_losses"]))
	if result["attacker_wins"] and (target["units"] as Array).is_empty() and _groups_at(rid, 0).is_empty():
		state["regions"][rid] = 1
		g["region"] = rid
		_log("💀 敌军攻陷 %s！%s 全军覆没" % [_region_name(rid), String(target["name"])])
	elif (target["units"] as Array).is_empty():
		_log("⚔ 敌军进攻 %s，%s 牺牲，阵地仍在" % [_region_name(rid), String(target["name"])])
	else:
		_log("⚔ 敌军进攻 %s 被击退（歼敌 %d）" % [_region_name(rid), result["attacker_losses"]])
	_prune_groups()


func _prune_groups() -> void:
	for i in range(state["groups"].size() - 1, -1, -1):
		if (state["groups"][i]["units"] as Array).is_empty():
			state["groups"].remove_at(i)


## BFS 第一步：从 rid 走向最近的我方区域
func _bfs_step_toward(rid: String) -> String:
	var prev := {rid: ""}
	var queue: Array = [rid]
	while not queue.is_empty():
		var cur: String = queue.pop_front()
		if cur != rid and int(state["regions"][cur]) == 0:
			var step := cur
			var back: String = prev[step]
			while back != rid:
				step = back
				back = prev[step]
			return step
		for nxt in (_adj[cur] as Dictionary).keys():
			if not prev.has(nxt) and int(state["regions"][nxt]) != 1:
				prev[nxt] = cur
				queue.append(nxt)
	return ""


# ==================== 回合结算 ====================

func _spawn_reinforcements() -> void:
	var p_list: Array = data["player"]["reinforcements"]
	for i in p_list.size():
		var key := "p%d" % i
		if state["reinforced"].has(key):
			continue
		var r: Dictionary = p_list[i]
		if state["turn"] >= int(r["turn"]):
			state["reinforced"].append(key)
			_deliver_units(0, String(r["region"]), r["units"])
			_log("🎉 增援抵达 %s：%s" % [_region_name(String(r["region"])), _units_text(r["units"])])
	var e_list: Array = data["enemy"]["reinforcements"]
	for i in e_list.size():
		var key := "e%d" % i
		if state["reinforced"].has(key):
			continue
		var r: Dictionary = e_list[i]
		if state["turn"] >= int(r["turn"]):
			state["reinforced"].append(key)
			_deliver_units(1, String(r["region"]), r["units"])
			_log("⚠ 敌军增援抵达 %s" % _region_name(String(r["region"])))


func _deliver_units(team: int, rid: String, units: Array) -> void:
	var existing := _groups_at(rid, team)
	if not existing.is_empty():
		existing[0]["units"].append_array(units)
		return
	state["group_seq"] = int(state["group_seq"]) + 1
	var prefix := "增援" if team == 0 else "敌"
	state["groups"].append({
		"id": "g%d" % state["group_seq"],
		"name": "%s第%d队" % [prefix, state["group_seq"]],
		"team": team, "region": rid,
		"units": units.duplicate(),
		"mp": 2, "supply": 1.0, "starving": 0,
	})


func _starvation() -> void:
	for g in state["groups"]:
		if float(g["supply"]) <= 0.01:
			g["starving"] = int(g["starving"]) + 1
			if int(g["starving"]) >= 2 and (g["units"] as Array).size() > 0:
				var u: String = g["units"][0]
				g["units"].remove_at(0)
				_log("📉 %s 补给切断，%s 损失" % [String(g["name"]), u])
		else:
			g["starving"] = 0


func _check_victory() -> void:
	# 胜利：占领全部目标区域
	var capture: Array = data["victory"]["capture"]
	var all_captured := true
	for rid in capture:
		if int(state["regions"][rid]) != 0:
			all_captured = false
			break
	if all_captured:
		_end_campaign(true, "")
		return
	# 胜利：敌军全灭
	var enemy_left := false
	for g in state["groups"]:
		if int(g["team"]) == 1 and (g["units"] as Array).size() > 0:
			enemy_left = true
			break
	if not enemy_left:
		for rid in (state["garrisons"] as Dictionary).keys():
			if not (state["garrisons"][rid] as Array).is_empty():
				enemy_left = true
				break
	if not enemy_left:
		_end_campaign(true, "敌军有生力量已被全歼！")
		return
	# 失败：大本营失守或无可用编队
	if int(state["regions"].get("hq", 0)) == 1:
		_end_campaign(false, String(data["defeat"].get("message", "大本营失守")))
		return
	var player_left := false
	for g in state["groups"]:
		if int(g["team"]) == 0 and (g["units"] as Array).size() > 0:
			player_left = true
			break
	if not player_left:
		_end_campaign(false, "所有编队被歼灭……")


func _end_campaign(victory: bool, msg: String) -> void:
	if not end_overlay.is_hidden():
		return
	end_title.text = "🏆 战役胜利！" if victory else "💔 战役失败"
	end_title.add_theme_color_override("font_color",
		UITheme.COL_ACCENT if victory else Color(0.85, 0.4, 0.35))
	var body := msg
	if victory:
		var result: Dictionary = GameManager.grant_reputation(400)
		body = String(data["victory"].get("message", "胜利！")) + "\n\n声望 +400（战役奖励）"
		if result.promoted_to > 0:
			body += "\n晋升：%s！技能点 +2" % GameManager.RANK_NAMES[result.promoted_to - 1]
	body += "\n\n用时 %d 回合" % int(state["turn"])
	end_body.text = body
	end_overlay.show()
	if GameManager.is_sandbox_campaign:
		GameManager.reset_sandbox()
	else:
		GameManager.reset_campaign()
	_log("🏆 战役胜利！" if victory else "💔 战役失败")


# ==================== 存档 ====================

func _save() -> void:
	if GameManager.is_sandbox_campaign:
		GameManager.sandbox_state = state
	else:
		GameManager.campaign_state = state
	GameManager.save_game()


func _open_settings() -> void:
	AudioManager.play("command", -4.0)
	if _settings_dialog == null:
		_settings_dialog = SettingsDialog.new()
		add_child(_settings_dialog)
	_settings_dialog.visible = true


func _open_help() -> void:
	AudioManager.play("command", -4.0)
	if _help_dialog == null:
		_help_dialog = HelpDialog.new()
		add_child(_help_dialog)
	_help_dialog.visible = true
