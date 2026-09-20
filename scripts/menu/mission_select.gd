extends Control
## 任务选择界面：章节列表（军衔门槛）+ 任务卡片（简报/完成状态/启动）

var _chapter_list: VBoxContainer
var _mission_box: VBoxContainer
var _chapter_title: Label
var _hint: Label
var _selected_chapter := -1


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_preset(PRESET_FULL_RECT)
	_build_ui()
	_select_chapter(GameManager.selected_chapter_idx)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			GameManager.goto_main_menu()
			get_viewport().set_input_as_handled()


func _draw() -> void:
	UITheme.draw_tactical_background(self)


func _build_ui() -> void:
	var title := UITheme.make_label("战役任务", 40, UITheme.COL_ACCENT)
	title.set_anchors_preset(PRESET_CENTER_TOP)
	title.offset_left = -400
	title.offset_right = 400
	title.offset_top = 26
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)

	# 左侧章节栏
	var left := UITheme.make_panel()
	left.set_anchors_preset(PRESET_CENTER_LEFT)
	left.offset_left = 60
	left.offset_right = 360
	left.offset_top = -230
	left.offset_bottom = 240
	add_child(left)
	_chapter_list = _make_box(left)
	_chapter_list.add_child(UITheme.make_label("章节", 18, UITheme.COL_TEXT_DIM))
	_build_chapter_buttons()

	# 右侧任务栏
	var right := UITheme.make_panel()
	right.set_anchors_preset(PRESET_CENTER_RIGHT)
	right.offset_left = -900
	right.offset_right = -60
	right.offset_top = -230
	right.offset_bottom = 240
	add_child(right)
	_chapter_title = UITheme.make_label("", 20, UITheme.COL_ACCENT)
	var rbox := _make_box(right)
	rbox.add_child(_chapter_title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rbox.add_child(scroll)
	_mission_box = VBoxContainer.new()
	_mission_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mission_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_mission_box)

	# 左上角返回按钮
	var back_top := UITheme.make_button("⬅ 返回主菜单", 15)
	back_top.set_anchors_preset(PRESET_TOP_LEFT)
	back_top.offset_left = 32
	back_top.offset_top = 26
	back_top.offset_right = 168
	back_top.offset_bottom = 66
	back_top.pressed.connect(func(): GameManager.goto_main_menu())
	add_child(back_top)

	_hint = UITheme.make_label("选择任务并点击【开始任务】", 14, UITheme.COL_TEXT_DIM)
	_hint.set_anchors_preset(PRESET_CENTER_BOTTOM)
	_hint.offset_left = -400
	_hint.offset_right = 400
	_hint.offset_top = -108
	_hint.offset_bottom = -78
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_hint)

	var back := UITheme.make_button("⬅ 返回主菜单 (ESC)", 16)
	back.set_anchors_preset(PRESET_CENTER_BOTTOM)
	back.offset_left = -160
	back.offset_right = 160
	back.offset_top = -68
	back.offset_bottom = -24
	back.pressed.connect(func(): GameManager.goto_main_menu())
	add_child(back)



func _make_box(parent: Control) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	box.offset_left = 14
	box.offset_right = -14
	box.offset_top = 12
	box.offset_bottom = -12
	box.add_theme_constant_override("separation", 8)
	parent.add_child(box)
	return box


func _chapters() -> Array:
	return DataLoader.get_missions().get("chapters", [])


func _select_chapter(idx: int) -> void:
	var chapters: Array = _chapters()
	if idx < 0 or idx >= chapters.size():
		return
	var gm: Node = get_node("/root/GameManager")
	var chapter: Dictionary = chapters[idx]
	var rank_req := int(chapter.get("rank_required", 1))
	if gm.rank < rank_req:
		_hint.text = "🔒 该章节需要军衔：%s（当前 %s）" % [
			GameManager.RANK_NAMES[mini(rank_req - 1, GameManager.RANK_NAMES.size() - 1)], gm.rank_name()]
		return
	_selected_chapter = idx
	_hint.text = "选择任务并点击【开始任务】"

	# 刷新章节按钮高亮
	for c in _chapter_list.get_children():
		if c is Button:
			c.modulate = Color(0.7, 0.7, 0.7)
	var btns: Array = []
	for c in _chapter_list.get_children():
		if c is Button:
			btns.append(c)
	if idx < btns.size():
		btns[idx].modulate = Color(1.25, 1.2, 0.95)

	_chapter_title.text = "📖 %s" % String(chapter.get("name", ""))
	for m in _mission_box.get_children():
		m.queue_free()
	for m in chapter.get("missions", []):
		_mission_box.add_child(_make_mission_card(m))


func _build_chapter_buttons() -> void:
	var gm: Node = get_node("/root/GameManager")
	var chapters: Array = _chapters()
	for i in chapters.size():
		var c: Dictionary = chapters[i]
		var rank_req := int(c.get("rank_required", 1))
		var locked: bool = gm.rank < rank_req
		var label := String(c.get("name", ""))
		if locked:
			label += " 🔒%s" % GameManager.RANK_NAMES[mini(rank_req - 1, GameManager.RANK_NAMES.size() - 1)]
		var done: int = 0
		for m in c.get("missions", []):
			if gm.completed_missions.has(String(m["id"])):
				done += 1
		label += "\n%d/%d 完成" % [done, (c.get("missions", []) as Array).size()]
		var btn := UITheme.make_button(label, 15)
		btn.custom_minimum_size = Vector2(0, 56)
		var idx := i
		btn.pressed.connect(func(): _select_chapter(idx))
		if locked:
			btn.modulate = Color(0.5, 0.5, 0.5)
		_chapter_list.add_child(btn)


func _make_mission_card(m: Dictionary) -> Panel:
	var gm: Node = get_node("/root/GameManager")
	var mid := String(m["id"])
	var done: bool = gm.completed_missions.has(mid)

	var panel := Panel.new()
	panel.custom_minimum_size = Vector2(0, 96)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	box.offset_left = 12
	box.offset_right = -12
	box.offset_top = 8
	box.offset_bottom = -8
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	box.add_child(head)
	head.add_child(UITheme.make_label(String(m.get("name", mid)), 17, UITheme.COL_TEXT))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var status := UITheme.make_label("✔ 已完成" if done else "未完成", 13,
		Color(0.45, 0.8, 0.45) if done else UITheme.COL_TEXT_DIM)
	head.add_child(status)

	var brief := UITheme.make_label(String(m.get("brief", "")), 13, UITheme.COL_TEXT_DIM)
	brief.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	brief.custom_minimum_size = Vector2(0, 34)
	box.add_child(brief)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	box.add_child(foot)
	var cfg: Dictionary = m.get("config", {})
	foot.add_child(UITheme.make_label(
		"我方 %d 支 · 敌方 %d 支 · %s" % [
			_unit_count(cfg.get("player", {})), _unit_count(cfg.get("enemy", {})),
			{"clear": "☀晴朗", "rain": "🌧雨天", "fog": "🌫浓雾", "night": "🌙夜间"}.get(String(cfg.get("weather", "clear")), "☀晴朗")],
		12, UITheme.COL_TEXT_DIM))
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp2)
	var start := UITheme.make_button("▶ 开始任务" if not done else "↻ 重新挑战", 14)
	start.pressed.connect(func(): _launch(m))
	foot.add_child(start)

	if done:
		panel.modulate = Color(0.92, 1.0, 0.92)
	return panel


func _launch(m: Dictionary) -> void:
	var cfg: Dictionary = (m.get("config", {}) as Dictionary).duplicate()
	cfg["mission_id"] = String(m["id"])
	cfg["mission_name"] = String(m.get("name", ""))
	cfg["from_mode"] = "mission_select"
	AudioManager.play("command", -4.0)
	GameManager.start_battle(cfg)


func _unit_count(group: Dictionary) -> int:
	var total := 0
	for k in group.keys():
		total += int(group[k])
	return total
