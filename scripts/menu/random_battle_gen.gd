extends Control
## 随机战术行动生成界面（由 AI 参谋引擎依据指挥官军衔动态生成任务）

var current_mission := {}

var name_label: Label
var weather_label: Label
var brief_label: Label
var player_units_label: Label
var enemy_units_label: Label


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_preset(PRESET_FULL_RECT)
	_build_ui()
	_generate_new_mission()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			GameManager.goto_main_menu()
			get_viewport().set_input_as_handled()


func _draw() -> void:
	UITheme.draw_tactical_background(self)


func _build_ui() -> void:
	# 标题
	var title := UITheme.make_label("🎲 随机战术行动生成器", 40, UITheme.COL_ACCENT)
	title.set_anchors_preset(PRESET_CENTER_TOP)
	title.offset_left = -400
	title.offset_right = 400
	title.offset_top = 28
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)

	var sub := UITheme.make_label("前沿参谋部实时截获敌军情报 · 依据当前军衔【%s】动态配比战力" % GameManager.rank_name(), 16, UITheme.COL_TEXT_DIM)
	sub.set_anchors_preset(PRESET_CENTER_TOP)
	sub.offset_left = -400
	sub.offset_right = 400
	sub.offset_top = 78
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(sub)

	# 左上角返回
	var back_top := UITheme.make_button("⬅ 返回主菜单", 15)
	back_top.set_anchors_preset(PRESET_TOP_LEFT)
	back_top.offset_left = 32
	back_top.offset_top = 26
	back_top.offset_right = 168
	back_top.offset_bottom = 66
	back_top.pressed.connect(func(): GameManager.goto_main_menu())
	add_child(back_top)

	# 中间主信息面板（居中对齐）
	var center_wrap := CenterContainer.new()
	center_wrap.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	center_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center_wrap)

	var panel := UITheme.make_panel()
	panel.custom_minimum_size = Vector2(800, 520)
	center_wrap.add_child(panel)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	box.offset_left = 32
	box.offset_right = -32
	box.offset_top = 24
	box.offset_bottom = -24
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)

	# 代号与天气
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 14)
	box.add_child(top_row)

	name_label = UITheme.make_label("", 24, UITheme.COL_ACCENT)
	top_row.add_child(name_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(spacer)

	weather_label = UITheme.make_label("", 16, UITheme.COL_TEXT_DIM)
	top_row.add_child(weather_label)

	# 简报内容
	var brief_panel := Panel.new()
	brief_panel.custom_minimum_size = Vector2(0, 110)
	box.add_child(brief_panel)

	brief_label = UITheme.make_label("", 15)
	brief_label.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	brief_label.offset_left = 14
	brief_label.offset_right = -14
	brief_label.offset_top = 10
	brief_label.offset_bottom = -10
	brief_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	brief_panel.add_child(brief_label)

	# 兵力对比容器
	var force_row := HBoxContainer.new()
	force_row.add_theme_constant_override("separation", 20)
	force_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(force_row)

	# 我方部署
	var p_box := VBoxContainer.new()
	p_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	force_row.add_child(p_box)
	p_box.add_child(UITheme.make_label("── 我方参战序列 ──", 16, Color(0.4, 0.8, 1.0)))
	player_units_label = UITheme.make_label("", 14)
	player_units_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p_box.add_child(player_units_label)

	# 敌方情报
	var e_box := VBoxContainer.new()
	e_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	force_row.add_child(e_box)
	e_box.add_child(UITheme.make_label("── 敌军侦悉部署 ──", 16, Color(1.0, 0.5, 0.4)))
	enemy_units_label = UITheme.make_label("", 14)
	enemy_units_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	e_box.add_child(enemy_units_label)

	# 按钮行
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 24)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(btn_row)

	var reroll_btn := UITheme.make_button("🎲 重新侦察情报", 16)
	reroll_btn.custom_minimum_size = Vector2(170, 42)
	reroll_btn.pressed.connect(_generate_new_mission)
	btn_row.add_child(reroll_btn)

	var start_btn := UITheme.make_button("⚔ 领命出征！", 18)
	start_btn.custom_minimum_size = Vector2(200, 42)
	start_btn.pressed.connect(_start_mission)
	btn_row.add_child(start_btn)

	# 底部返回按钮
	var back := UITheme.make_button("⬅ 返回主菜单 (ESC)", 16)
	back.set_anchors_preset(PRESET_CENTER_BOTTOM)
	back.offset_left = -160
	back.offset_right = 160
	back.offset_top = -54
	back.offset_bottom = -14
	back.pressed.connect(func(): GameManager.goto_main_menu())
	add_child(back)


func _generate_new_mission() -> void:
	current_mission = AIAdvisor.generate_random_mission(GameManager.rank)
	name_label.text = "🎯 " + String(current_mission.get("name", "战术行动"))
	var cfg: Dictionary = current_mission.get("config", {})
	weather_label.text = "天气：" + WeatherSys.label(String(cfg.get("weather", "clear")))
	brief_label.text = String(current_mission.get("brief", ""))

	# 格式化我军
	var p_lines: Array = []
	var p_units: Dictionary = cfg.get("player", {})
	for uid in p_units.keys():
		var udef := DataLoader.get_unit(uid)
		p_lines.append("• %s ×%d" % [udef.display_name if not udef.is_empty() else uid, p_units[uid]])
	player_units_label.text = "\n".join(p_lines)

	# 格式化敌军
	var e_lines: Array = []
	var e_units: Dictionary = cfg.get("enemy", {})
	for uid in e_units.keys():
		var udef := DataLoader.get_unit(uid)
		e_lines.append("• %s ×%d" % [udef.display_name if not udef.is_empty() else uid, e_units[uid]])
	enemy_units_label.text = "\n".join(e_lines)


func _start_mission() -> void:
	if current_mission.is_empty():
		return
	var cfg: Dictionary = (current_mission.get("config", {}) as Dictionary).duplicate(true)
	cfg["mission_id"] = String(current_mission.get("mission_id", "random"))
	cfg["from_mode"] = "random_battle"
	GameManager.start_battle(cfg)
