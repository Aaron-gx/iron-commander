class_name SaveLoadDialog extends Control
## 存档与读档管理对话框（支持自动存档 + 5个手动存档槽位）

signal closed

var panel: Panel
var list_box: VBoxContainer
var status_label: Label


func _ready() -> void:
	theme = UITheme.get_theme()
	top_level = true
	z_index = 100
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	refresh_slots()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_close()
			get_viewport().set_input_as_handled()


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.75)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	panel = Panel.new()
	panel.custom_minimum_size = Vector2(800, 600)
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	box.offset_left = 28
	box.offset_right = -28
	box.offset_top = 20
	box.offset_bottom = -20
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	var title := UITheme.make_label("💾 作战档案与进度管理", 24, UITheme.COL_ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	status_label = UITheme.make_label("可在此保存当前进度，或加载以往历史战绩", 14, UITheme.COL_TEXT_DIM)
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(status_label)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	list_box = VBoxContainer.new()
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 8)
	scroll.add_child(list_box)

	var close_btn := UITheme.make_button("关闭 (ESC)", 15)
	close_btn.custom_minimum_size = Vector2(160, 36)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(_close)
	box.add_child(close_btn)


func refresh_slots() -> void:
	for child in list_box.get_children():
		child.queue_free()

	var slots: Array[Dictionary] = SaveSystem.list_all_slots()
	for info in slots:
		var slot_id: int = int(info.get("slot", 0))
		var row := PanelContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.custom_minimum_size = Vector2(0, 64)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 14)
		row.add_child(hbox)

		var tag := "【自动存档】" if slot_id == 0 else "【档案槽 %d】" % slot_id
		var title_lbl := UITheme.make_label(tag, 16, UITheme.COL_ACCENT)
		title_lbl.custom_minimum_size = Vector2(110, 0)
		hbox.add_child(title_lbl)

		var desc_lbl: Label
		if bool(info.get("exists", false)):
			var desc := "%s · %s  ⭐%d  战绩 %d胜/%d战  时间：%s" % [
				info.get("commander_name", "指挥官"),
				info.get("rank_name", "排长"),
				info.get("reputation", 0),
				info.get("victories", 0),
				info.get("total_battles", 0),
				info.get("save_time", ""),
			]
			desc_lbl = UITheme.make_label(desc, 14, UITheme.COL_TEXT)
		else:
			desc_lbl = UITheme.make_label("< 空白作战档案 >", 14, UITheme.COL_TEXT_DIM)
		desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(desc_lbl)

		# 操作按钮
		var btn_box := HBoxContainer.new()
		btn_box.add_theme_constant_override("separation", 6)
		hbox.add_child(btn_box)

		# 保存按钮（自动存档槽位不允许手动覆盖）
		if slot_id != 0:
			var save_btn := UITheme.make_button("保存", 13)
			save_btn.custom_minimum_size = Vector2(64, 30)
			save_btn.pressed.connect(func(): _on_save(slot_id))
			btn_box.add_child(save_btn)

		if bool(info.get("exists", false)):
			var load_btn := UITheme.make_button("读取", 13)
			load_btn.custom_minimum_size = Vector2(64, 30)
			load_btn.pressed.connect(func(): _on_load(slot_id))
			btn_box.add_child(load_btn)

			if slot_id != 0:
				var del_btn := UITheme.make_button("删除", 13)
				del_btn.custom_minimum_size = Vector2(64, 30)
				del_btn.pressed.connect(func(): _on_delete(slot_id))
				btn_box.add_child(del_btn)

		list_box.add_child(row)


func _on_save(slot: int) -> void:
	var ok := GameManager.save_to_slot(slot)
	if ok:
		status_label.text = "✓ 成功保存至档案槽 %d" % slot
		status_label.add_theme_color_override("font_color", UITheme.COL_ACCENT)
		refresh_slots()
	else:
		status_label.text = "✗ 保存档案失败！"
		status_label.add_theme_color_override("font_color", Color(0.9, 0.3, 0.3))


func _on_load(slot: int) -> void:
	var ok := GameManager.load_from_slot(slot)
	if ok:
		status_label.text = "✓ 成功载入档案槽 %d！当前军衔：%s" % [slot, GameManager.rank_name()]
		status_label.add_theme_color_override("font_color", UITheme.COL_ACCENT)
		refresh_slots()
		var p = get_parent()
		if p != null and p.has_method("_refresh_ui"):
			p._refresh_ui()
	else:
		status_label.text = "✗ 载入档案失败！"
		status_label.add_theme_color_override("font_color", Color(0.9, 0.3, 0.3))


func _on_delete(slot: int) -> void:
	var ok := SaveSystem.delete_slot(slot)
	if ok:
		status_label.text = "档案槽 %d 已清空" % slot
		status_label.add_theme_color_override("font_color", UITheme.COL_TEXT_DIM)
		refresh_slots()


func _close() -> void:
	visible = false
	emit_signal("closed")
