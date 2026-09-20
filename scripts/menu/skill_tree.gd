extends Control
## 技能树界面：进攻/防御/支援三分支，链式解锁，技能点分配

const BRANCHES := [
	{"id": "offense", "name": "⚔ 进攻", "color": Color(0.80, 0.42, 0.28)},
	{"id": "defense", "name": "🛡 防御", "color": Color(0.38, 0.58, 0.82)},
	{"id": "support", "name": "🎯 支援", "color": Color(0.60, 0.75, 0.40)},
]

var _hint_label: Label
var _columns := {}
var _node_rows := {}  # skill_id -> Panel


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_preset(PRESET_FULL_RECT)
	_build_ui()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			GameManager.goto_main_menu()
			get_viewport().set_input_as_handled()


func _draw() -> void:
	UITheme.draw_tactical_background(self)


func _build_ui() -> void:
	var gm: Node = get_node("/root/GameManager")

	var title := UITheme.make_label("指挥官技能树", 42, UITheme.COL_ACCENT)
	title.set_anchors_preset(PRESET_CENTER_TOP)
	title.offset_left = -400
	title.offset_right = 400
	title.offset_top = 26
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)

	var info := UITheme.make_label(
		"🎖 %s   ⭐声望 %d / %d   💡技能点 %d" % [
			gm.rank_name(), gm.reputation, gm.next_rank_reputation(), gm.skill_points],
		17, UITheme.COL_TEXT)
	info.set_anchors_preset(PRESET_CENTER_TOP)
	info.offset_left = -400
	info.offset_right = 400
	info.offset_top = 84
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(info)

	# 左上角返回按钮
	var back_top := UITheme.make_button("⬅ 返回主菜单", 15)
	back_top.set_anchors_preset(PRESET_TOP_LEFT)
	back_top.offset_left = 32
	back_top.offset_top = 26
	back_top.offset_right = 168
	back_top.offset_bottom = 66
	back_top.pressed.connect(func(): GameManager.goto_main_menu())
	add_child(back_top)

	_hint_label = UITheme.make_label("点击【可学习】技能解锁（消耗1个技能点）", 14, UITheme.COL_TEXT_DIM)
	_hint_label.set_anchors_preset(PRESET_CENTER_BOTTOM)
	_hint_label.offset_left = -400
	_hint_label.offset_right = 400
	_hint_label.offset_top = -108
	_hint_label.offset_bottom = -78
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_hint_label)

	var back_bottom := UITheme.make_button("⬅ 返回主菜单 (ESC)", 16)
	back_bottom.set_anchors_preset(PRESET_CENTER_BOTTOM)
	back_bottom.offset_left = -160
	back_bottom.offset_right = 160
	back_bottom.offset_top = -68
	back_bottom.offset_bottom = -24
	back_bottom.pressed.connect(func(): GameManager.goto_main_menu())
	add_child(back_bottom)

	# 三分支列
	var row := HBoxContainer.new()
	row.set_anchors_preset(PRESET_CENTER)
	row.offset_left = -560
	row.offset_right = 560
	row.offset_top = -220
	row.offset_bottom = 200
	row.add_theme_constant_override("separation", 18)
	add_child(row)

	var skills: Dictionary = DataLoader.get_all_skills()
	for b in BRANCHES:
		var panel := UITheme.make_panel()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(panel)
		var box := VBoxContainer.new()
		box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		box.offset_left = 14
		box.offset_right = -14
		box.offset_top = 12
		box.offset_bottom = -12
		box.add_theme_constant_override("separation", 6)
		panel.add_child(box)

		var head := UITheme.make_label(String(b["name"]), 20, b["color"])
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(head)

		var chain: Array = []
		for sid in skills.keys():
			if String(skills[sid].get("branch", "")) == String(b["id"]):
				chain.append(sid)
		chain.sort_custom(func(a, b2): return int(skills[a]["rank_required"]) < int(skills[b2]["rank_required"]))

		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		box.add_child(scroll)
		var list := VBoxContainer.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_theme_constant_override("separation", 8)
		scroll.add_child(list)
		_columns[String(b["id"])] = list

		var first := true
		for sid in chain:
			if not first:
				var arrow := UITheme.make_label("↓", 14, UITheme.COL_TEXT_DIM)
				arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				list.add_child(arrow)
			first = false
			list.add_child(_make_node(skills[sid]))

	var back := UITheme.make_button("⬅ 返回主菜单 (ESC)", 16)
	back.set_anchors_preset(PRESET_CENTER_BOTTOM)
	back.offset_left = -160
	back.offset_right = 160
	back.offset_top = -68
	back.offset_bottom = -24
	back.pressed.connect(func(): GameManager.goto_main_menu())
	add_child(back)

	_refresh_states()



func _make_node(s: Dictionary) -> Panel:
	var panel := Panel.new()
	panel.custom_minimum_size = Vector2(330, 74)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	box.offset_left = 10
	box.offset_right = -10
	box.offset_top = 6
	box.offset_bottom = -6
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)

	var head := HBoxContainer.new()
	box.add_child(head)
	var name_l := UITheme.make_label(String(s["name"]), 16, UITheme.COL_TEXT)
	head.add_child(name_l)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var tag_l := UITheme.make_label("", 13)
	head.add_child(tag_l)

	var desc := UITheme.make_label(String(s["description"]), 12, UITheme.COL_TEXT_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(desc)

	var meta := UITheme.make_label("", 11, UITheme.COL_TEXT_DIM)
	box.add_child(meta)

	var sid := String(s["id"])
	_node_rows[sid] = panel
	panel.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_try_learn(sid))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.set_meta("name", name_l)
	panel.set_meta("tag", tag_l)
	panel.set_meta("meta", meta)
	return panel


func _refresh_states() -> void:
	var gm: Node = get_node("/root/GameManager")
	var skills: Dictionary = DataLoader.get_all_skills()
	for sid in _node_rows.keys():
		var panel: Panel = _node_rows[sid]
		var s: Dictionary = skills[sid]
		var status: String = gm.skill_status(sid)
		var tag: Label = panel.get_meta("tag")
		var meta: Label = panel.get_meta("meta")
		var passive := bool(s.get("is_passive", false))
		var rank_req := int(s.get("rank_required", 1))
		meta.text = "%s · 需要军衔 %d（%s）" % [
			"被动" if passive else "主动·冷却 %ds" % int(s.get("cooldown", 0)),
			rank_req, GameManager.RANK_NAMES[mini(rank_req - 1, GameManager.RANK_NAMES.size() - 1)]]
		match status:
			"learned":
				tag.text = "✔ 已掌握"
				tag.add_theme_color_override("font_color", Color(0.45, 0.80, 0.45))
				panel.modulate = Color(1.0, 1.08, 1.0)
			"available":
				tag.text = "可学习 ▸"
				tag.add_theme_color_override("font_color", UITheme.COL_ACCENT)
				panel.modulate = Color(1.15, 1.12, 0.95)
			_:
				tag.text = "🔒 未解锁"
				tag.add_theme_color_override("font_color", Color(0.45, 0.45, 0.45))
				panel.modulate = Color(0.55, 0.55, 0.55)


func _try_learn(sid: String) -> void:
	var gm: Node = get_node("/root/GameManager")
	if gm.skill_status(sid) != "available":
		return
	AudioManager.play("command", -6.0)
	var err: String = gm.learn_skill(sid)
	if err != "":
		_hint_label.text = "❌ %s" % err
		_hint_label.add_theme_color_override("font_color", Color(0.9, 0.4, 0.35))
	else:
		var s: Dictionary = DataLoader.get_skill(sid)
		_hint_label.text = "✅ 已学习【%s】！剩余技能点 %d" % [s["name"], gm.skill_points]
		_hint_label.add_theme_color_override("font_color", Color(0.55, 0.85, 0.5))
	_refresh_states()
