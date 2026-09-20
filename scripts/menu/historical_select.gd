extends Control
## 历史战役界面：诺曼底登陆 · 霸王行动（1944年夏季）
## 支持战役史实简报、4关专属历史任务卡片、海军舰炮/空袭配置与启动

var campaign_data: Dictionary
var mission_list: VBoxContainer
var info_label: Label


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_preset(PRESET_FULL_RECT)
	campaign_data = DataLoader.get_historical()
	_build_ui()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			GameManager.goto_main_menu()
			get_viewport().set_input_as_handled()


func _draw() -> void:
	UITheme.draw_tactical_background(self)


func _build_ui() -> void:
	# 顶部标题栏
	var title := UITheme.make_label("🎖 诺曼底登陆 · 霸王行动", 40, UITheme.COL_ACCENT)
	title.set_anchors_preset(PRESET_CENTER_TOP)
	title.offset_left = -400
	title.offset_right = 400
	title.offset_top = 22
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)

	var era := UITheme.make_label(String(campaign_data.get("era", "1944年夏季 · 二战西线战场")), 16, UITheme.COL_TEXT_DIM)
	era.set_anchors_preset(PRESET_CENTER_TOP)
	era.offset_left = -300
	era.offset_right = 300
	era.offset_top = 74
	era.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(era)

	# 左上角返回主菜单按钮
	var back_top := UITheme.make_button("⬅ 返回主菜单", 15)
	back_top.set_anchors_preset(PRESET_TOP_LEFT)
	back_top.offset_left = 32
	back_top.offset_top = 24
	back_top.offset_right = 170
	back_top.offset_bottom = 64
	back_top.pressed.connect(func(): GameManager.goto_main_menu())
	add_child(back_top)

	# 战役综述面板（上方横条）
	var desc_panel := UITheme.make_panel()
	desc_panel.set_anchors_preset(PRESET_CENTER_TOP)
	desc_panel.offset_left = -580
	desc_panel.offset_right = 580
	desc_panel.offset_top = 106
	desc_panel.offset_bottom = 186
	add_child(desc_panel)

	var desc_l := UITheme.make_label(String(campaign_data.get("description", "")), 15, UITheme.COL_TEXT)
	desc_l.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	desc_l.offset_left = 18
	desc_l.offset_right = -18
	desc_l.offset_top = 10
	desc_l.offset_bottom = -10
	desc_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_panel.add_child(desc_l)

	# 任务卡片滚动列表（中间区域）
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(PRESET_CENTER)
	scroll.offset_left = -600
	scroll.offset_right = 600
	scroll.offset_top = -320
	scroll.offset_bottom = 440
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	mission_list = VBoxContainer.new()
	mission_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mission_list.add_theme_constant_override("separation", 16)
	scroll.add_child(mission_list)

	for m in campaign_data.get("missions", []):
		mission_list.add_child(_make_mission_card(m))

	# 底部返回按钮
	var back := UITheme.make_button("⬅ 返回主菜单 (ESC)", 16)
	back.set_anchors_preset(PRESET_CENTER_BOTTOM)
	back.offset_left = -160
	back.offset_right = 160
	back.offset_top = -64
	back.offset_bottom = -20
	back.pressed.connect(func(): GameManager.goto_main_menu())
	add_child(back)


func _make_mission_card(m: Dictionary) -> Panel:
	var p := UITheme.make_panel()
	p.custom_minimum_size = Vector2(0, 160)

	var mid: String = String(m.get("id", ""))
	var is_completed: bool = GameManager.completed_missions.has(mid)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	box.offset_left = 20
	box.offset_right = -20
	box.offset_top = 14
	box.offset_bottom = -14
	box.add_theme_constant_override("separation", 8)
	p.add_child(box)

	# 标题行
	var head_row := HBoxContainer.new()
	head_row.add_theme_constant_override("separation", 12)
	box.add_child(head_row)

	var name_l := UITheme.make_label(String(m.get("name", "")), 20, UITheme.COL_ACCENT)
	head_row.add_child(name_l)

	var cfg: Dictionary = m.get("config", {})
	if bool(cfg.get("naval_support", false)):
		var badge := UITheme.make_label("⚓ 舰炮支援", 14, Color(0.4, 0.85, 1.0))
		head_row.add_child(badge)
	if bool(cfg.get("air_support", false)):
		var badge := UITheme.make_label("✈ 空中支援", 14, Color(0.9, 0.8, 0.4))
		head_row.add_child(badge)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(spacer)

	if is_completed:
		var done_l := UITheme.make_label("✔ 已通关", 16, Color(0.4, 0.9, 0.4))
		head_row.add_child(done_l)

	# 战术简报
	var brief_l := UITheme.make_label(String(m.get("brief", "")), 15, UITheme.COL_TEXT)
	brief_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(brief_l)

	# 史实背景
	var note_l := UITheme.make_label("【史实录】" + String(m.get("historical_note", "")), 13, UITheme.COL_TEXT_DIM)
	note_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note_l)

	# 启动按钮行
	var act_row := HBoxContainer.new()
	act_row.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(act_row)

	var start_btn := UITheme.make_button("⚔ 开始行动", 16)
	start_btn.custom_minimum_size = Vector2(160, 36)
	start_btn.pressed.connect(func():
		var battle_cfg: Dictionary = (m.get("config", {}) as Dictionary).duplicate(true)
		battle_cfg["mission_id"] = mid
		battle_cfg["from_mode"] = "historical_select"
		GameManager.start_battle(battle_cfg)
	)
	act_row.add_child(start_btn)

	return p
