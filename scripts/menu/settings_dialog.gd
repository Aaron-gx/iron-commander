class_name SettingsDialog
extends Control
## 系统设置面板（音量控制、全屏切换、语言选择）

signal closed

var panel: Panel
var master_slider: HSlider
var sfx_slider: HSlider
var music_slider: HSlider
var mute_check: CheckBox
var fullscreen_check: CheckBox
var lang_opt: OptionButton
var quality_opt: OptionButton
var dynamic_check: CheckBox


func _ready() -> void:
	theme = UITheme.get_theme()
	top_level = true
	z_index = 100
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_load_settings()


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
	panel.custom_minimum_size = Vector2(600, 500)
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	box.offset_left = 32
	box.offset_right = -32
	box.offset_top = 24
	box.offset_bottom = -24
	box.add_theme_constant_override("separation", 16)
	panel.add_child(box)

	var title := UITheme.make_label("⚙ 系统设置", 26, UITheme.COL_ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	# 主音量
	var m_row := HBoxContainer.new()
	box.add_child(m_row)
	m_row.add_child(UITheme.make_label("主音量：", 16))
	master_slider = HSlider.new()
	master_slider.min_value = 0.0
	master_slider.max_value = 1.0
	master_slider.step = 0.05
	master_slider.value = 0.8
	master_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	master_slider.value_changed.connect(_on_master_volume_changed)
	m_row.add_child(master_slider)

	# 音效音量
	var sfx_row := HBoxContainer.new()
	box.add_child(sfx_row)
	sfx_row.add_child(UITheme.make_label("音效音量：", 16))
	sfx_slider = HSlider.new()
	sfx_slider.min_value = 0.0
	sfx_slider.max_value = 1.0
	sfx_slider.step = 0.05
	sfx_slider.value = 0.85
	sfx_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sfx_slider.value_changed.connect(_on_sfx_volume_changed)
	sfx_row.add_child(sfx_slider)

	# 音乐音量
	var mus_row := HBoxContainer.new()
	box.add_child(mus_row)
	mus_row.add_child(UITheme.make_label("音乐音量：", 16))
	music_slider = HSlider.new()
	music_slider.min_value = 0.0
	music_slider.max_value = 1.0
	music_slider.step = 0.05
	music_slider.value = 0.7
	music_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	music_slider.value_changed.connect(_on_music_volume_changed)
	mus_row.add_child(music_slider)

	# 静音选项
	mute_check = CheckBox.new()
	mute_check.text = "全局静音"
	mute_check.toggled.connect(_on_mute_toggled)
	box.add_child(mute_check)

	# 全屏切换
	fullscreen_check = CheckBox.new()
	fullscreen_check.text = "全屏显示"
	fullscreen_check.toggled.connect(_on_fullscreen_toggled)
	box.add_child(fullscreen_check)

	# 语言选项
	var lang_row := HBoxContainer.new()
	box.add_child(lang_row)
	lang_row.add_child(UITheme.make_label("显示语言：", 16))
	lang_opt = OptionButton.new()
	lang_opt.add_item("简体中文", 0)
	lang_opt.item_selected.connect(_on_language_selected)
	lang_row.add_child(lang_opt)

	# 画质档位
	var quality_row := HBoxContainer.new()
	box.add_child(quality_row)
	quality_row.add_child(UITheme.make_label("画质：", 16))
	quality_opt = OptionButton.new()
	quality_opt.add_item("低", PerformanceManager.Quality.LOW)
	quality_opt.add_item("中", PerformanceManager.Quality.MEDIUM)
	quality_opt.add_item("高", PerformanceManager.Quality.HIGH)
	quality_opt.item_selected.connect(_on_quality_selected)
	quality_row.add_child(quality_opt)

	# 动态分辨率（帧率自适应）
	dynamic_check = CheckBox.new()
	dynamic_check.text = "动态分辨率（自动保 60 帧）"
	dynamic_check.toggled.connect(_on_dynamic_toggled)
	box.add_child(dynamic_check)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(btn_row)
	var close_btn := UITheme.make_button("保存并关闭 (ESC)", 17)
	close_btn.custom_minimum_size = Vector2(200, 42)
	close_btn.pressed.connect(_close)
	btn_row.add_child(close_btn)


func _load_settings() -> void:
	# 检测全屏
	var mode := DisplayServer.window_get_mode()
	fullscreen_check.button_pressed = (mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
	# 检测语言
	lang_opt.selected = 0
	# 检测画质与动态分辨率
	quality_opt.select(PerformanceManager.get_quality())
	dynamic_check.button_pressed = PerformanceManager.is_dynamic_enabled()


func _on_master_volume_changed(val: float) -> void:
	var bus_idx := AudioServer.get_bus_index("Master")
	if bus_idx >= 0:
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(maxf(val, 0.0001)))


func _on_sfx_volume_changed(val: float) -> void:
	var bus_idx := AudioServer.get_bus_index("SFX")
	if bus_idx >= 0:
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(maxf(val, 0.0001)))


func _on_music_volume_changed(val: float) -> void:
	var bus_idx := AudioServer.get_bus_index("Music")
	if bus_idx >= 0:
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(maxf(val, 0.0001)))


func _on_mute_toggled(toggled: bool) -> void:
	var bus_idx := AudioServer.get_bus_index("Master")
	if bus_idx >= 0:
		AudioServer.set_bus_mute(bus_idx, toggled)


func _on_fullscreen_toggled(toggled: bool) -> void:
	if toggled:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)


func _on_language_selected(idx: int) -> void:
	if idx == 0:
		Localization.set_language(Localization.LANG_ZH)
	else:
		Localization.set_language(Localization.LANG_EN)


func _on_quality_selected(idx: int) -> void:
	var level: int = quality_opt.get_item_id(idx)
	PerformanceManager.set_quality(level)


func _on_dynamic_toggled(toggled: bool) -> void:
	PerformanceManager.set_dynamic_enabled(toggled)


func _close() -> void:
	hide()
	closed.emit()
