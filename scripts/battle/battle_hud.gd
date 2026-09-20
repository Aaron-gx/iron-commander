class_name BattleHUD
extends CanvasLayer
## 战斗 HUD：顶栏、小地图(迷雾)、选中面板(士气/油料/货舱)、技能栏、炮击/建造菜单、部署面板、结算覆盖层

const IsoRenderer = preload("res://scripts/battle/iso_renderer.gd")
const SpriteLoader = preload("res://scripts/battle/sprite_loader.gd")

signal pause_requested
signal retreat_requested
signal start_battle_requested
signal auto_deploy_requested
signal restart_requested
signal menu_requested
signal campaign_return_requested
signal minimap_clicked(world_pos: Vector2)
signal deploy_card_clicked(index: int)
signal unit_chip_clicked(unit: Unit)
signal skill_clicked(skill_id: String)
signal build_clicked(fort_type: String)
signal barrage_clicked
signal air_recon_clicked
signal air_strafe_clicked
signal air_bomb_clicked
signal naval_clicked
signal advisor_clicked
signal help_requested
signal settings_requested
signal rotate_cam_left_requested
signal rotate_cam_right_requested
signal reset_cam_requested
signal zoom_cam_in_requested
signal zoom_cam_out_requested
signal attack_move_requested
signal stop_requested
signal hold_requested
signal focus_cam_requested

var root: Control
var op_title_label: Label
var time_label: Label
var objective_label: Label
var force_bar: ColorRect
var force_bar_fill: ColorRect
var objective_card: Panel
var obj_item_1: Label
var obj_item_2: Label
var obj_item_3: Label
var comms_card: Panel
var comms_text_lbl: Label
var _comms_timer := 0.0
var _comms_phase := 0
var rank_label: Label
var weather_label: Label
var minimap: Minimap

var sel_panel: Panel
var portrait_rect: TextureRect
var single_box: VBoxContainer
var multi_box: HBoxContainer
var name_label: Label
var level_label: Label
var status_label: Label
var hp_bar: UITheme.StatBar
var hp_text: Label
var ammo_bar: UITheme.StatBar
var ammo_text: Label
var morale_row: HBoxContainer
var morale_bar: UITheme.StatBar
var morale_text: Label
var fuel_row: HBoxContainer
var fuel_bar: UITheme.StatBar
var fuel_text: Label
var cargo_row: HBoxContainer
var cargo_bar: UITheme.StatBar
var cargo_text: Label
var weapon_icon_rect: TextureRect
var weapon_label: Label
var sel_hint: Label

var skill_panel: Panel
var skill_box: HBoxContainer
var barrage_btn: Button
var air_strafe_btn: Button
var air_bomb_btn: Button
var air_recon_btn: Button
var naval_btn: Button
var advisor_btn: Button
var advisor_overlay: Control
var advisor_overall: Label
var advisor_body: Label
var build_panel: Panel
var build_box: HBoxContainer
var _skill_buttons := {}   # id -> Button
var _skill_meta := {}      # id -> {name, cooldown}
var _build_buttons := {}   # type -> Button

var deploy_panel: Panel
var commands_panel: Panel
var deploy_cards_box: HBoxContainer
var deploy_hint: Label
var start_btn: Button
var _deploy_cards: Array[Button] = []

var hint_label: Label
var alert_label: Label
var _alert_tween: Tween
var result_overlay: Control
var result_title: Label
var result_body: Label
var result_campaign_btn: Button
var result_mode_btn: Button
var pause_overlay: Control
var pause_campaign_btn: Button
var retreat_btn: Button

var drag_rect: Control
var _drag_rect_value: Rect2 = Rect2()

var tutorial_overlay: Control
var tutorial_card: Panel
var tutorial_title: Label
var tutorial_body: RichTextLabel
var tutorial_auto_btn: Button
var tutorial_close_btn: Button

var _sel_units: Array[Unit] = []
var _sel_timer := 0.0
var _minimap_timer := 0.0


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()


func _process(delta: float) -> void:
	_sel_timer -= delta
	if _sel_timer <= 0.0:
		_sel_timer = 0.2
		_refresh_selection()
	_minimap_timer -= delta
	if _minimap_timer <= 0.0:
		_minimap_timer = 0.12
		minimap.queue_redraw()


# ==================== 构建 ====================

func _build() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.get_theme()
	add_child(root)
	_build_top_bar()
	_build_tactical_objectives_card()
	_build_tactical_comms_feed()
	_build_minimap()
	_build_skill_bar()
	_build_build_panel()
	_build_selection_panel()
	_build_commands_panel()
	_build_deploy_panel()
	_build_hint_label()
	_build_alert_label()
	_build_drag_rect()
	_build_result_overlay()
	_build_pause_overlay()
	_build_advisor_dialog()
	_build_tutorial_dialog()


func _build_top_bar() -> void:
	var p := Panel.new()
	p.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	p.offset_bottom = 54
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(p)

	var glow_line := ColorRect.new()
	glow_line.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	glow_line.offset_bottom = 2
	glow_line.color = Color(0.22, 0.85, 1.0, 0.85)
	p.add_child(glow_line)

	var box := HBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 12
	box.offset_right = -12
	box.add_theme_constant_override("separation", 14)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(box)

	var pause_btn := UITheme.make_button("⏸ 战术暂停")
	pause_btn.tooltip_text = "空格键暂停"
	pause_btn.pressed.connect(func(): pause_requested.emit())
	box.add_child(pause_btn)

	retreat_btn = UITheme.make_button("⬅ 退出部署")
	retreat_btn.tooltip_text = "退出部署或战术撤退"
	retreat_btn.pressed.connect(func(): retreat_requested.emit())
	box.add_child(retreat_btn)

	op_title_label = UITheme.make_label("【3A 大战场 · 河谷都市攻防】", 15, Color(0.35, 0.85, 1.0))
	box.add_child(op_title_label)

	time_label = UITheme.make_label("00:00", 17, UITheme.COL_TEXT)
	time_label.custom_minimum_size = Vector2(60, 0)
	box.add_child(time_label)

	var force_box := HBoxContainer.new()
	force_box.add_theme_constant_override("separation", 6)
	force_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(force_box)

	var fb_lbl := UITheme.make_label("红蓝战力", 12, UITheme.COL_TEXT_DIM)
	force_box.add_child(fb_lbl)

	force_bar = ColorRect.new()
	force_bar.custom_minimum_size = Vector2(90, 8)
	force_bar.color = Color(0.85, 0.32, 0.28, 0.9)
	force_box.add_child(force_bar)

	force_bar_fill = ColorRect.new()
	force_bar_fill.custom_minimum_size = Vector2(45, 8)
	force_bar_fill.color = Color(0.22, 0.85, 1.0, 0.95)
	force_bar.add_child(force_bar_fill)

	objective_label = UITheme.make_label("目标：夺取三桥，突破东岸要塞都市", 15, UITheme.COL_ACCENT)
	objective_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	objective_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(objective_label)

	rank_label = UITheme.make_label("🎖 排长 ⭐0", 15)
	box.add_child(rank_label)
	weather_label = UITheme.make_label("☀ 晴", 15, UITheme.COL_TEXT_DIM)
	box.add_child(weather_label)

	var cam_sep := VSeparator.new()
	box.add_child(cam_sep)

	var rot_l_btn := UITheme.make_button("↶", 14)
	rot_l_btn.tooltip_text = "向左快速巡视战区 (Q键)"
	rot_l_btn.pressed.connect(func(): rotate_cam_left_requested.emit())
	box.add_child(rot_l_btn)

	var rot_reset_btn := UITheme.make_button("⊙", 14)
	rot_reset_btn.tooltip_text = "重置视野到交火中心 (Home/R键)"
	rot_reset_btn.pressed.connect(func(): reset_cam_requested.emit())
	box.add_child(rot_reset_btn)

	var rot_r_btn := UITheme.make_button("↷", 14)
	rot_r_btn.tooltip_text = "向右快速巡视战区 (E键)"
	rot_r_btn.pressed.connect(func(): rotate_cam_right_requested.emit())
	box.add_child(rot_r_btn)

	var zoom_in_btn := UITheme.make_button("🔍+", 13)
	zoom_in_btn.tooltip_text = "视角放大 (滚轮上)"
	zoom_in_btn.pressed.connect(func(): zoom_cam_in_requested.emit())
	box.add_child(zoom_in_btn)

	var zoom_out_btn := UITheme.make_button("🔍-", 13)
	zoom_out_btn.tooltip_text = "视角缩小 (滚轮下)"
	zoom_out_btn.pressed.connect(func(): zoom_cam_out_requested.emit())
	box.add_child(zoom_out_btn)

	var help_sep := VSeparator.new()
	box.add_child(help_sep)

	var help_btn := UITheme.make_button("❓ 指南 [H]", 13)
	help_btn.tooltip_text = "随时查阅按键操作与高级战法 [H]"
	help_btn.modulate = Color(1.2, 1.15, 0.7)
	help_btn.pressed.connect(func(): help_requested.emit())
	box.add_child(help_btn)


func _build_tactical_objectives_card() -> void:
	objective_card = UITheme.make_panel()
	objective_card.offset_left = 12
	objective_card.offset_top = 60
	objective_card.offset_right = 310
	objective_card.offset_bottom = 175
	objective_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(objective_card)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 12
	box.offset_right = -12
	box.offset_top = 8
	box.offset_bottom = -8
	box.add_theme_constant_override("separation", 5)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	objective_card.add_child(box)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 6)
	box.add_child(title_row)

	var tag := UITheme.make_badge("战区主线", Color(0.12, 0.32, 0.50, 0.8), Color(0.35, 0.85, 1.0))
	title_row.add_child(tag)

	var t_lbl := UITheme.make_label("◆ 作战目标", 13, Color.WHITE)
	title_row.add_child(t_lbl)

	obj_item_1 = UITheme.make_label("1. 抢占三座跨河大桥，建立装甲通道", 12, Color(0.35, 0.85, 1.0))
	box.add_child(obj_item_1)

	obj_item_2 = UITheme.make_label("2. 摧毁东岸指挥塔、雷达站与炮台", 12, Color(0.85, 0.85, 0.85))
	box.add_child(obj_item_2)

	obj_item_3 = UITheme.make_label("3. 保全我方重型装甲突击主力 (>50%)", 12, Color(0.85, 0.85, 0.85))
	box.add_child(obj_item_3)


func _build_tactical_comms_feed() -> void:
	comms_card = UITheme.make_panel()
	comms_card.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	comms_card.offset_left = -395
	comms_card.offset_top = 60
	comms_card.offset_right = -12
	comms_card.offset_bottom = 175
	comms_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(comms_card)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 12
	box.offset_right = -12
	box.offset_top = 8
	box.offset_bottom = -8
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	comms_card.add_child(box)

	var h_row := HBoxContainer.new()
	h_row.add_theme_constant_override("separation", 8)
	box.add_child(h_row)

	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(8, 8)
	dot.color = Color(0.2, 1.0, 0.4)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h_row.add_child(dot)

	var feed_lbl := UITheme.make_label("北辰 AI 战术参谋", 13, Color(0.35, 0.85, 1.0))
	h_row.add_child(feed_lbl)

	comms_text_lbl = Label.new()
	comms_text_lbl.text = "雷达已锁定东岸要塞都市：三桥均有重装工事。建议先以炮火压制塔楼，再让装甲集群沿河谷分路穿插！"
	comms_text_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	comms_text_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	comms_text_lbl.add_theme_font_size_override("font_size", 12)
	comms_text_lbl.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))
	comms_text_lbl.add_theme_color_override("font_shadow_color", Color(0.02, 0.05, 0.1, 0.95))
	comms_text_lbl.add_theme_constant_override("shadow_offset_x", 1)
	comms_text_lbl.add_theme_constant_override("shadow_offset_y", 1)
	box.add_child(comms_text_lbl)


func _build_minimap() -> void:
	var p := Panel.new()
	p.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	p.offset_left = 12
	p.offset_top = -176
	p.offset_right = 196
	p.offset_bottom = -12
	root.add_child(p)
	minimap = Minimap.new()
	minimap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	minimap.offset_left = 6
	minimap.offset_top = 6
	minimap.offset_right = -6
	minimap.offset_bottom = -6
	p.add_child(minimap)
	minimap.clicked.connect(func(pos): minimap_clicked.emit(pos))


## 技能栏 + 炮火/空袭/参谋按钮（小地图上方）
func _build_skill_bar() -> void:
	skill_panel = Panel.new()
	skill_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	skill_panel.offset_left = 12
	skill_panel.offset_top = -226
	skill_panel.offset_right = 960
	skill_panel.offset_bottom = -182
	skill_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(skill_panel)
	skill_box = HBoxContainer.new()
	skill_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	skill_box.offset_left = 8
	skill_box.offset_right = -8
	skill_box.add_theme_constant_override("separation", 6)
	skill_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	skill_panel.add_child(skill_box)

	barrage_btn = UITheme.make_button("💥 炮火 ×0", 13)
	barrage_btn.tooltip_text = "按 B 键：标记区域，3秒后炮弹落下"
	barrage_btn.pressed.connect(func(): barrage_clicked.emit())
	skill_box.add_child(barrage_btn)

	air_strafe_btn = UITheme.make_button("🛩 扫射", 13)
	air_strafe_btn.tooltip_text = "呼叫对地攻击机俯冲扫射"
	air_strafe_btn.pressed.connect(func(): air_strafe_clicked.emit())
	skill_box.add_child(air_strafe_btn)

	air_bomb_btn = UITheme.make_button("💣 轰炸", 13)
	air_bomb_btn.tooltip_text = "呼叫重型轰炸机地毯轰炸"
	air_bomb_btn.pressed.connect(func(): air_bomb_clicked.emit())
	skill_box.add_child(air_bomb_btn)

	air_recon_btn = UITheme.make_button("✈ 侦察", 13)
	air_recon_btn.tooltip_text = "呼叫侦察机穿透迷雾"
	air_recon_btn.pressed.connect(func(): air_recon_clicked.emit())
	skill_box.add_child(air_recon_btn)

	naval_btn = UITheme.make_button("⚓ 舰炮", 13)
	naval_btn.tooltip_text = "呼叫战列舰大口径巨炮齐射"
	naval_btn.pressed.connect(func(): naval_clicked.emit())
	skill_box.add_child(naval_btn)

	advisor_btn = UITheme.make_button("💡 参谋", 13)
	advisor_btn.tooltip_text = "调阅战术参谋实时建议"
	advisor_btn.pressed.connect(func(): advisor_clicked.emit())
	skill_box.add_child(advisor_btn)

	skill_panel.hide()


## 工兵建造菜单（选择面板上方）
func _build_build_panel() -> void:
	build_panel = Panel.new()
	build_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	build_panel.offset_left = 210
	build_panel.offset_top = -240
	build_panel.offset_right = 560
	build_panel.offset_bottom = -190
	root.add_child(build_panel)
	build_box = HBoxContainer.new()
	build_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	build_box.offset_left = 8
	build_box.offset_right = -8
	build_box.add_theme_constant_override("separation", 8)
	build_box.alignment = BoxContainer.ALIGNMENT_CENTER
	build_panel.add_child(build_box)
	var title := UITheme.make_label("工兵建造：", 14, UITheme.COL_TEXT_DIM)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	build_box.add_child(title)
	for ftype in ["sandbag", "trench", "mine"]:
		var info: Dictionary = BattleMap.FORT_INFO[ftype]
		var btn := UITheme.make_button(info["name"], 14)
		btn.tooltip_text = "防御 +%d" % info["defense"] if ftype != "mine" else "敌军踩上即引爆"
		var t: String = ftype
		btn.pressed.connect(func(): build_clicked.emit(t))
		build_box.add_child(btn)
		_build_buttons[ftype] = btn
	build_panel.hide()


func _build_selection_panel() -> void:
	sel_panel = Panel.new()
	sel_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	sel_panel.offset_left = 210
	sel_panel.offset_right = -330
	sel_panel.offset_top = -148
	sel_panel.offset_bottom = -10
	sel_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(sel_panel)

	# 单选单位面板：左侧肖像视窗 + 右侧军官数据
	var unit_row := HBoxContainer.new()
	unit_row.name = "UnitRow"
	unit_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	unit_row.offset_left = 12
	unit_row.offset_right = -12
	unit_row.offset_top = 8
	unit_row.offset_bottom = -8
	unit_row.add_theme_constant_override("separation", 14)
	unit_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sel_panel.add_child(unit_row)

	# 战术肖像视窗
	var port_wrap := Control.new()
	port_wrap.custom_minimum_size = Vector2(76, 76)
	port_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	port_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	unit_row.add_child(port_wrap)

	var port_frame := TextureRect.new()
	port_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	port_frame.texture = UITheme.load_ui_tex("portrait_frame.png")
	port_frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	port_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	port_wrap.add_child(port_frame)

	portrait_rect = TextureRect.new()
	portrait_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	portrait_rect.offset_left = 6
	portrait_rect.offset_right = -6
	portrait_rect.offset_top = 6
	portrait_rect.offset_bottom = -6
	portrait_rect.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	port_wrap.add_child(portrait_rect)

	single_box = VBoxContainer.new()
	single_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	single_box.add_theme_constant_override("separation", 3)
	single_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	unit_row.add_child(single_box)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 12)
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	single_box.add_child(title_row)
	name_label = UITheme.make_label("未选中单位", 17, UITheme.COL_ACCENT)
	title_row.add_child(name_label)
	level_label = UITheme.make_label("★ 新兵", 14)
	title_row.add_child(level_label)
	status_label = UITheme.make_label("待命", 14, UITheme.COL_TEXT_DIM)
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	title_row.add_child(status_label)

	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 16)
	stats_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	single_box.add_child(stats_row)

	var hp_col := VBoxContainer.new()
	hp_col.add_theme_constant_override("separation", 3)
	hp_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_row.add_child(hp_col)
	var hp_row := HBoxContainer.new()
	hp_row.add_theme_constant_override("separation", 6)
	hp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_col.add_child(hp_row)
	hp_row.add_child(UITheme.make_label("生命", 13, UITheme.COL_TEXT_DIM))
	hp_bar = UITheme.make_bar(150, 12, UITheme.COL_HP_HIGH)
	hp_row.add_child(hp_bar)
	hp_text = UITheme.make_label("100/100", 12)
	hp_row.add_child(hp_text)

	var ammo_row := HBoxContainer.new()
	ammo_row.add_theme_constant_override("separation", 6)
	ammo_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_col.add_child(ammo_row)
	ammo_row.add_child(UITheme.make_label("弹药", 13, UITheme.COL_TEXT_DIM))
	ammo_bar = UITheme.make_bar(150, 9, UITheme.COL_AMMO)
	ammo_row.add_child(ammo_bar)
	ammo_text = UITheme.make_label("100%", 12)
	ammo_row.add_child(ammo_text)

	# 士气
	var morale_col := VBoxContainer.new()
	morale_col.add_theme_constant_override("separation", 3)
	morale_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_row.add_child(morale_col)
	morale_row = HBoxContainer.new()
	morale_row.add_theme_constant_override("separation", 6)
	morale_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	morale_col.add_child(morale_row)
	morale_row.add_child(UITheme.make_label("士气", 13, UITheme.COL_TEXT_DIM))
	morale_bar = UITheme.make_bar(130, 12, Color(0.9, 0.8, 0.3))
	morale_row.add_child(morale_bar)
	morale_text = UITheme.make_label("高昂 100", 12)
	morale_row.add_child(morale_text)

	fuel_row = HBoxContainer.new()
	fuel_row.add_theme_constant_override("separation", 6)
	fuel_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	morale_col.add_child(fuel_row)
	fuel_row.add_child(UITheme.make_label("油料", 13, UITheme.COL_TEXT_DIM))
	fuel_bar = UITheme.make_bar(130, 9, Color(0.85, 0.5, 0.2))
	fuel_row.add_child(fuel_bar)
	fuel_text = UITheme.make_label("100%", 12)
	fuel_row.add_child(fuel_text)

	cargo_row = HBoxContainer.new()
	cargo_row.add_theme_constant_override("separation", 6)
	cargo_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	morale_col.add_child(cargo_row)
	cargo_row.add_child(UITheme.make_label("货舱", 13, UITheme.COL_TEXT_DIM))
	cargo_bar = UITheme.make_bar(130, 9, Color(0.4, 0.8, 0.45))
	cargo_row.add_child(cargo_bar)
	cargo_text = UITheme.make_label("100%", 12)
	cargo_row.add_child(cargo_text)

	var weapon_row := HBoxContainer.new()
	weapon_row.add_theme_constant_override("separation", 8)
	weapon_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	single_box.add_child(weapon_row)

	weapon_icon_rect = TextureRect.new()
	weapon_icon_rect.custom_minimum_size = Vector2(48, 26)
	weapon_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	weapon_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	weapon_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	weapon_row.add_child(weapon_icon_rect)

	weapon_label = UITheme.make_label("武器：—", 13, UITheme.COL_TEXT_DIM)
	weapon_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	weapon_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	weapon_row.add_child(weapon_label)

	sel_hint = UITheme.make_label(
		"[T] 攻击移动 · [H] 原地停步 · [G] 原地防御 · [F] 锁定视角 · [B] 师属炮火", 12, Color(0.8, 0.85, 0.75))
	sel_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	single_box.add_child(sel_hint)

	multi_box = HBoxContainer.new()
	multi_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	multi_box.offset_left = 12
	multi_box.offset_right = -12
	multi_box.add_theme_constant_override("separation", 8)
	multi_box.alignment = BoxContainer.ALIGNMENT_CENTER
	multi_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sel_panel.add_child(multi_box)

	sel_panel.hide()


func _build_commands_panel() -> void:
	commands_panel = Panel.new()
	commands_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	commands_panel.offset_left = -310
	commands_panel.offset_top = -182
	commands_panel.offset_right = -12
	commands_panel.offset_bottom = -10
	commands_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(commands_panel)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 10
	box.offset_right = -10
	box.offset_top = 8
	box.offset_bottom = -6
	box.add_theme_constant_override("separation", 5)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	commands_panel.add_child(box)

	var header := UITheme.make_label("🕹 战术指挥控制台", 14, UITheme.COL_ACCENT)
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(header)

	var btn_grid := GridContainer.new()
	btn_grid.columns = 2
	btn_grid.add_theme_constant_override("h_separation", 6)
	btn_grid.add_theme_constant_override("v_separation", 4)
	box.add_child(btn_grid)

	var atk_btn := UITheme.make_button("⚔ 攻移 [T]", 13)
	atk_btn.tooltip_text = "按 T 键：沿途索敌推进并自动交战"
	atk_btn.pressed.connect(func(): attack_move_requested.emit())
	btn_grid.add_child(atk_btn)

	var stop_btn := UITheme.make_button("🛑 停步 [H]", 13)
	stop_btn.tooltip_text = "按 H 键：立即取消当前指令原地待命"
	stop_btn.pressed.connect(func(): stop_requested.emit())
	btn_grid.add_child(stop_btn)

	var def_btn := UITheme.make_button("🛡 防御 [G]", 13)
	def_btn.tooltip_text = "按 G 键：原地组织防线，受到伤害 -20%"
	def_btn.pressed.connect(func(): hold_requested.emit())
	btn_grid.add_child(def_btn)

	var focus_btn := UITheme.make_button("⌖ 聚焦 [F]", 13)
	focus_btn.tooltip_text = "按 F 键：镜头快速聚焦到选中部队"
	focus_btn.pressed.connect(func(): focus_cam_requested.emit())
	btn_grid.add_child(focus_btn)

	var tip_lbl := UITheme.make_label("视野: W A S D / 鼠标右键拖拽\n巡视: Q / E · 滚轮缩放 · F 聚焦", 12, UITheme.COL_TEXT_DIM)
	tip_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(tip_lbl)


func _build_deploy_panel() -> void:
	deploy_panel = Panel.new()
	deploy_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	deploy_panel.offset_left = 40
	deploy_panel.offset_right = -40
	deploy_panel.offset_top = -140
	deploy_panel.offset_bottom = -10
	root.add_child(deploy_panel)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 14
	box.offset_right = -14
	box.offset_top = 8
	box.offset_bottom = -8
	box.add_theme_constant_override("separation", 6)
	deploy_panel.add_child(box)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 14)
	title_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	box.add_child(title_row)

	var title := UITheme.make_label("部署阶段", 17, UITheme.COL_ACCENT)
	title_row.add_child(title)

	deploy_hint = UITheme.make_label("点击下方单位卡 → 点击蓝色部署区域放置部队", 14, UITheme.COL_TEXT_DIM)
	deploy_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(deploy_hint)

	var auto_btn := UITheme.make_button("自动部署", 13)
	auto_btn.tooltip_text = "一键将所有待部署单位配置到阵地"
	auto_btn.pressed.connect(func(): auto_deploy_requested.emit())
	title_row.add_child(auto_btn)

	start_btn = UITheme.make_button("▶ 开始战斗", 15)
	start_btn.disabled = true
	start_btn.tooltip_text = "部署全部单位后即可打响战斗"
	start_btn.pressed.connect(func(): start_battle_requested.emit())
	title_row.add_child(start_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	box.add_child(scroll)

	deploy_cards_box = HBoxContainer.new()
	deploy_cards_box.add_theme_constant_override("separation", 8)
	deploy_cards_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deploy_cards_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	deploy_cards_box.alignment = BoxContainer.ALIGNMENT_CENTER
	scroll.add_child(deploy_cards_box)


func _build_hint_label() -> void:
	hint_label = UITheme.make_label("", 16, Color(0.95, 0.9, 0.7))
	hint_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	hint_label.offset_top = 66
	hint_label.offset_left = -400
	hint_label.offset_right = 400
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_label.modulate.a = 0.0
	root.add_child(hint_label)


func _build_alert_label() -> void:
	alert_label = UITheme.make_label("", 17, Color(1.0, 0.55, 0.4))
	alert_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	alert_label.offset_top = 96
	alert_label.offset_left = -400
	alert_label.offset_right = 400
	alert_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	alert_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	alert_label.modulate.a = 0.0
	root.add_child(alert_label)


func _build_drag_rect() -> void:
	drag_rect = Control.new()
	drag_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	drag_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	drag_rect.draw.connect(_draw_drag_rect)
	root.add_child(drag_rect)


func _draw_drag_rect() -> void:
	if _drag_rect_value.size.length() > 2.0:
		drag_rect.draw_rect(_drag_rect_value, Color(0.5, 0.8, 1.0, 0.12))
		drag_rect.draw_rect(_drag_rect_value, Color(0.6, 0.9, 1.0, 0.9), false, 1.5)


func set_drag_rect(r: Rect2) -> void:
	_drag_rect_value = r
	drag_rect.queue_redraw()


func _build_result_overlay() -> void:
	result_overlay = Control.new()
	result_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	result_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	result_overlay.hide()
	root.add_child(result_overlay)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.6)
	result_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	result_overlay.add_child(center)

	var p := UITheme.make_panel()
	p.custom_minimum_size = Vector2(680, 580)
	center.add_child(p)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 28
	box.offset_right = -28
	box.offset_top = 22
	box.offset_bottom = -22
	box.add_theme_constant_override("separation", 10)
	p.add_child(box)
	result_title = UITheme.make_label("战斗胜利！", 30, UITheme.COL_ACCENT)
	result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(result_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	result_body = UITheme.make_label("", 15)
	result_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scroll.add_child(result_body)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 14)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(btn_row)
	result_campaign_btn = UITheme.make_button("🗺 返回战役地图", 16)
	result_campaign_btn.pressed.connect(func(): campaign_return_requested.emit())
	btn_row.add_child(result_campaign_btn)
	result_campaign_btn.hide()
	result_mode_btn = UITheme.make_button("📜 任务列表", 16)
	result_mode_btn.pressed.connect(func(): menu_requested.emit())
	btn_row.add_child(result_mode_btn)
	result_mode_btn.hide()
	var restart := UITheme.make_button("🔄 再来一局", 16)
	restart.pressed.connect(func(): restart_requested.emit())
	btn_row.add_child(restart)
	var menu := UITheme.make_button("🏠 返回主菜单", 16)
	menu.pressed.connect(func():
		get_tree().paused = false
		GameManager.goto_main_menu()
	)
	btn_row.add_child(menu)


func _build_pause_overlay() -> void:
	pause_overlay = Control.new()
	pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_overlay.hide()
	root.add_child(pause_overlay)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.6)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pause_overlay.add_child(center)

	var p := UITheme.make_panel()
	p.custom_minimum_size = Vector2(380, 440)
	center.add_child(p)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 28
	box.offset_right = -28
	box.offset_top = 20
	box.offset_bottom = -20
	box.add_theme_constant_override("separation", 10)
	p.add_child(box)
	var title := UITheme.make_label("⏸ 战场已暂停", 24, UITheme.COL_ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var resume := UITheme.make_button("▶ 继续战斗", 16)
	resume.pressed.connect(func(): pause_requested.emit())
	box.add_child(resume)
	var handbook := UITheme.make_button("📖 军事手册", 16)
	handbook.pressed.connect(func(): help_requested.emit())
	box.add_child(handbook)
	var settings := UITheme.make_button("⚙ 系统设置", 16)
	settings.pressed.connect(func(): settings_requested.emit())
	box.add_child(settings)
	var retreat := UITheme.make_button("🏳 战术撤退/认输", 16)
	retreat.pressed.connect(func(): retreat_requested.emit())
	box.add_child(retreat)
	var restart := UITheme.make_button("🔄 重新开始", 16)
	restart.pressed.connect(func(): restart_requested.emit())
	box.add_child(restart)
	pause_campaign_btn = UITheme.make_button("🗺 返回战役地图", 16)
	pause_campaign_btn.pressed.connect(func(): campaign_return_requested.emit())
	box.add_child(pause_campaign_btn)
	pause_campaign_btn.hide()
	var menu := UITheme.make_button("🏠 返回主菜单", 16)
	menu.pressed.connect(func(): menu_requested.emit())
	box.add_child(menu)


func _build_advisor_dialog() -> void:
	advisor_overlay = Control.new()
	advisor_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	advisor_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	advisor_overlay.hide()
	root.add_child(advisor_overlay)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.55)
	advisor_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	advisor_overlay.add_child(center)

	var p := UITheme.make_panel()
	p.custom_minimum_size = Vector2(660, 520)
	center.add_child(p)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 24
	box.offset_right = -24
	box.offset_top = 20
	box.offset_bottom = -20
	box.add_theme_constant_override("separation", 10)
	p.add_child(box)

	var title := UITheme.make_label("💡 司令部战术参谋建议", 24, UITheme.COL_ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	advisor_overall = UITheme.make_label("", 16, Color(0.9, 0.85, 0.6))
	advisor_overall.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(advisor_overall)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)

	advisor_body = UITheme.make_label("", 15)
	advisor_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	advisor_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scroll.add_child(advisor_body)

	var close_btn := UITheme.make_button("知晓并返回战场 (ESC)", 16)
	close_btn.custom_minimum_size = Vector2(220, 42)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(func(): advisor_overlay.hide())
	box.add_child(close_btn)


func _build_tutorial_dialog() -> void:
	tutorial_overlay = Control.new()
	tutorial_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tutorial_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tutorial_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	root.add_child(tutorial_overlay)

	var bg_dim := ColorRect.new()
	bg_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg_dim.color = Color(0, 0, 0, 0.60)
	bg_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tutorial_overlay.add_child(bg_dim)

	tutorial_card = UITheme.make_panel()
	tutorial_card.set_anchors_preset(Control.PRESET_CENTER)
	tutorial_card.custom_minimum_size = Vector2(760, 490)
	tutorial_card.offset_left = -380
	tutorial_card.offset_right = 380
	tutorial_card.offset_top = -245
	tutorial_card.offset_bottom = 245
	tutorial_card.mouse_filter = Control.MOUSE_FILTER_STOP
	tutorial_overlay.add_child(tutorial_card)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 26
	vbox.offset_right = -26
	vbox.offset_top = 22
	vbox.offset_bottom = -22
	vbox.add_theme_constant_override("separation", 14)
	tutorial_card.add_child(vbox)

	tutorial_title = UITheme.make_label("🔰 新兵战备部署指引", 22, UITheme.COL_ACCENT)
	tutorial_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(tutorial_title)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	tutorial_body = RichTextLabel.new()
	tutorial_body.bbcode_enabled = true
	tutorial_body.fit_content = false
	tutorial_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tutorial_body.add_theme_color_override("default_color", Color(0.92, 0.90, 0.85))
	vbox.add_child(tutorial_body)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 24)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)

	tutorial_auto_btn = UITheme.make_button("⚡ 一键自动部署上阵", 16)
	tutorial_auto_btn.custom_minimum_size = Vector2(230, 46)
	tutorial_auto_btn.modulate = Color(1.2, 1.15, 0.65)
	tutorial_auto_btn.pressed.connect(func():
		auto_deploy_requested.emit()
		tutorial_overlay.hide()
	)
	btn_row.add_child(tutorial_auto_btn)

	tutorial_close_btn = UITheme.make_button("✔ 我已了解，开始部署", 16)
	tutorial_close_btn.custom_minimum_size = Vector2(230, 46)
	tutorial_close_btn.pressed.connect(func():
		tutorial_overlay.hide()
	)
	btn_row.add_child(tutorial_close_btn)

	tutorial_overlay.hide()


func show_deploy_tutorial() -> void:
	if tutorial_overlay == null:
		return
	tutorial_title.text = "🔰 新兵战备部署指南"
	tutorial_body.text = """[b][color=#f5a623]【第 1 步 · 部署我军阵地】[/color][/b]
• 屏幕左上方发光的[color=#5dade2]【蓝色网格区域】[/color]为我军指定出发阵地。
• 点击底部待命卡片，再点击蓝色网格放置部队；或者直接点击下方[color=#f5a623]【⚡ 一键自动部署上阵】[/color]，参谋部将为您迅速布阵就位！

[b][color=#f5a623]【第 2 步 · 2.5D 自由视角巡视】[/color][/b]
• [b]按住鼠标右键拖拽[/b] 或 [b]W / A / S / D / 方向键[/b]：自由漫游平移整个战场视界。
• [b]Q / E 键[/b]：向左/向右快速巡视战区；[b]鼠标滚轮[/b]：自由缩放战场视野。
• [b]F 键[/b]：镜头瞬间聚焦当前选中的部队；[b]R 键 / Home 键[/b]：重置居中交火带。

[b][color=#f5a623]【第 3 步 · 打响战斗】[/color][/b]
• 全部部队放置就位后，屏幕右下角[color=#58d68d]【▶ 开始战斗】[/color]按钮将亮起，点击即可打响进攻！"""
	tutorial_auto_btn.show()
	tutorial_close_btn.text = "✔ 我已了解，手动部署"
	tutorial_overlay.show()


func show_combat_tutorial() -> void:
	if tutorial_overlay == null:
		return
	tutorial_title.text = "⚔ 战场交火指挥作战指南"
	tutorial_body.text = """[b][color=#f5a623]【核心单兵与大兵团操控】[/color][/b]
• [b]鼠标左键[/b]：单选我方部队；按住左键拖拽拉框可[color=#f5a623]批量多选部队[/color]；Shift+左键加选。
• [b]鼠标右键[/b]：右键地面下发行军移动命令；[color=#e74c3c]右键敌军单位立刻下达集火强攻！[/color]
• [b]A 键 / T 键（攻击移动）[/b]：部队向目标搜索推进，沿途一旦发现敌人立即就地寻找掩体交火！
• [b]G 键（原地组织防御）[/b]：就地构筑警戒防线，全兵种受到伤害[color=#58d68d]直接降低 20%[/color]！
• [b]Ctrl + 0~9[/b]：为部队编组；按数字键 0~9 即可瞬间选定对应编组。

[b][color=#f5a623]【高级战术与火力协同】[/color][/b]
• [b]善用地形[/b]：树林与沙袋提供额外掩蔽；坦克在公路机动速度翻倍；反坦克组伏击坦克侧后伤害极高。
• [b]后勤与补给[/b]：补给车靠近友军会自动加注燃油弹药，切勿让补给车陷入敌火！
• [b]战术暂停[/b]：按[b]空格键[/b]随时暂停战局；点击右上角[color=#f5a623]【❓ 新手指南】[/color]可随时查阅 12 大兵种克制全谱系！"""
	tutorial_auto_btn.hide()
	tutorial_close_btn.text = "✔ 收到命令，开始指挥！"
	tutorial_overlay.show()


# ==================== 对外接口 ====================

func setup_minimap(p_map: BattleMap, p_camera: BattleCamera, p_fog: Fog = null) -> void:
	minimap.setup(p_map, p_camera, p_fog)


func update_top(elapsed: float, enemy_left: int) -> void:
	var m := int(elapsed) / 60
	var s := int(elapsed) % 60
	time_label.text = "%02d:%02d" % [m, s]
	objective_label.text = "目标：突击占领 B 桥头堡（敌军剩余 %d）" % enemy_left

	# 动态刷新红蓝战力对比条
	var p_count := 0
	var tree := get_tree()
	if tree != null:
		for n in tree.get_nodes_in_group("units"):
			var u := n as Unit
			if u != null and not u.dead and u.team == Unit.Team.PLAYER:
				p_count += 1
	var total_forces := maxf(float(p_count + enemy_left), 1.0)
	var p_ratio := clampf(float(p_count) / total_forces, 0.0, 1.0)
	if force_bar_fill != null:
		force_bar_fill.custom_minimum_size.x = 90.0 * p_ratio

	# 动态作战目标状态更新
	if obj_item_2 != null:
		if enemy_left == 0:
			obj_item_2.text = "2. 摧毁敌桥头堡碉堡防线与巡逻集群 [已达成]"
			obj_item_2.add_theme_color_override("font_color", Color(0.4, 0.95, 0.5))
		else:
			obj_item_2.text = "2. 摧毁敌桥头堡碉堡防线与巡逻集群（剩余 %d）" % enemy_left

	if obj_item_1 != null and p_count > 0:
		var reached_east := false
		if tree != null:
			for n in tree.get_nodes_in_group("units"):
				var u := n as Unit
				if u != null and not u.dead and u.team == Unit.Team.PLAYER and u.map != null:
					if u.map.world_to_tile(u.position).x >= 22:
						reached_east = true
						break
		if reached_east:
			obj_item_1.text = "1. 突破大河天堑，强渡东岸 B 桥头堡 [突破成功]"
			obj_item_1.add_theme_color_override("font_color", Color(0.4, 0.95, 0.5))

	# 参谋动态语音情报通信轮换
	_comms_timer -= 0.05
	if _comms_timer <= 0.0 and comms_text_lbl != null:
		_comms_timer = 14.0
		_comms_phase = (_comms_phase + 1) % 4
		match _comms_phase:
			0:
				comms_text_lbl.text = "雷达锁定：东岸 B 桥头堡构筑有反坦克地堡，建议呼叫重炮 [W] 实施区域覆盖！"
			1:
				comms_text_lbl.text = "战术提示：渡河桥面狭窄易受集火，使用步战车或轻坦前出侦察，中坦梯次跟进！"
			2:
				comms_text_lbl.text = "北辰参谋：如遇装甲交火，按 [G] 键原地防御减免 20% 伤害，工兵可就地构筑沙袋！"
			3:
				comms_text_lbl.text = "后勤简报：补给车已就位，靠近受损或少弹部队即可自动补给弹药与油料！"


func update_rank(rank_name: String, reputation: int, next_rep: int) -> void:
	rank_label.text = "🎖 %s ⭐%d/%d" % [rank_name, reputation, next_rep]


func update_weather(type: String) -> void:
	weather_label.text = WeatherSys.label(type)
	var effects := ""
	match type:
		"rain":
			effects = "移动-20% 视野-30% 命中-10%"
		"fog":
			effects = "视野-50% 命中-30%"
		"night":
			effects = "视野-60% 命中-15%"
	weather_label.tooltip_text = "天气效果：" + effects if effects != "" else "无天气修正"


func update_barrage(charges: int, armed: bool) -> void:
	barrage_btn.text = "💥 炮火支援 ×%d" % charges
	barrage_btn.disabled = charges <= 0 and not armed
	barrage_btn.modulate = Color(1.4, 1.0, 0.5) if armed else Color(1, 1, 1)


## 技能栏：actives = [{id, name, cooldown, desc}]
func setup_skill_bar(actives: Array) -> void:
	var fixed_buttons := [barrage_btn, air_strafe_btn, air_bomb_btn, air_recon_btn, naval_btn, advisor_btn]
	for child in skill_box.get_children():
		if not fixed_buttons.has(child):
			child.queue_free()
	_skill_buttons.clear()
	_skill_meta.clear()
	skill_panel.show()
	for s in actives:
		var id: String = s["id"]
		var btn := UITheme.make_button(String(s["name"]), 13)
		btn.tooltip_text = String(s.get("desc", ""))
		btn.custom_minimum_size = Vector2(104, 36)
		btn.pressed.connect(func(): skill_clicked.emit(id))
		skill_box.add_child(btn)
		_skill_buttons[id] = btn
		_skill_meta[id] = s


func update_air_support(recon_cd: float, strafe_cd: float, bomb_cd: float, naval_cd: float, naval_avail: bool, air_avail: bool, armed_type: String) -> void:
	air_strafe_btn.visible = air_avail
	air_bomb_btn.visible = air_avail
	air_recon_btn.visible = air_avail
	naval_btn.visible = naval_avail

	if strafe_cd > 0.0:
		air_strafe_btn.disabled = true
		air_strafe_btn.text = "🛩 %d秒" % ceili(strafe_cd)
	else:
		air_strafe_btn.disabled = not air_avail
		air_strafe_btn.text = "🛩 扫射"

	if bomb_cd > 0.0:
		air_bomb_btn.disabled = true
		air_bomb_btn.text = "💣 %d秒" % ceili(bomb_cd)
	else:
		air_bomb_btn.disabled = not air_avail
		air_bomb_btn.text = "💣 轰炸"

	if recon_cd > 0.0:
		air_recon_btn.disabled = true
		air_recon_btn.text = "✈ %d秒" % ceili(recon_cd)
	else:
		air_recon_btn.disabled = not air_avail
		air_recon_btn.text = "✈ 侦察"

	if naval_cd > 0.0:
		naval_btn.disabled = true
		naval_btn.text = "⚓ %d秒" % ceili(naval_cd)
	else:
		naval_btn.disabled = not naval_avail
		naval_btn.text = "⚓ 舰炮"

	air_strafe_btn.modulate = Color(1.4, 1.0, 0.5) if armed_type == "strafe" else Color.WHITE
	air_bomb_btn.modulate = Color(1.4, 1.0, 0.5) if armed_type == "bomb" else Color.WHITE
	air_recon_btn.modulate = Color(1.4, 1.0, 0.5) if armed_type == "recon" else Color.WHITE
	naval_btn.modulate = Color(1.4, 1.0, 0.5) if armed_type == "naval" else Color.WHITE


func show_advisor_dialog(data: Dictionary) -> void:
	advisor_overall.text = "【当前态势】：%s" % String(data.get("overall", "战局平稳"))
	var lines: Array = []
	var sugs: Array = data.get("suggestions", [])
	for i in sugs.size():
		var s: Dictionary = sugs[i]
		lines.append("【建议 %d】%s" % [i + 1, s.get("action", "")])
		lines.append("   ▸ 战术意图：%s" % s.get("reason", ""))
		lines.append("   ▸ 实施风险：%s" % s.get("risk", ""))
		lines.append("")
	advisor_body.text = "\n".join(lines)
	advisor_overlay.show()


func update_skill_cooldowns(cds: Dictionary) -> void:
	for id in _skill_buttons.keys():
		var btn: Button = _skill_buttons[id]
		var meta: Dictionary = _skill_meta.get(id, {})
		if cds.has(id):
			btn.disabled = true
			btn.text = "%s\n%d秒" % [meta.get("name", id), ceili(float(cds[id]))]
		else:
			btn.disabled = false
			btn.text = String(meta.get("name", id))


func set_build_armed(fort_type: String) -> void:
	for t in _build_buttons.keys():
		var btn: Button = _build_buttons[t]
		btn.modulate = Color(1.4, 1.0, 0.5) if t == fort_type else Color(1, 1, 1)


func set_selection(units: Array) -> void:
	_sel_units.clear()
	for u in units:
		if u != null and is_instance_valid(u):
			_sel_units.append(u)
	if _sel_units.is_empty():
		sel_panel.hide()
		build_panel.hide()
		return
	sel_panel.show()
	if _sel_units.size() == 1:
		single_box.show()
		multi_box.hide()
	else:
		single_box.hide()
		_build_chips()
	_refresh_selection()


func _refresh_selection() -> void:
	var valid: Array[Unit] = []
	for u in _sel_units:
		if u != null and is_instance_valid(u) and not u.dead:
			valid.append(u)
	_sel_units = valid
	if _sel_units.is_empty():
		sel_panel.hide()
		build_panel.hide()
		return
	# 工兵建造菜单
	var has_builder := false
	for u in _sel_units:
		if u.def.can_build:
			has_builder = true
			break
	build_panel.visible = has_builder and not deploy_panel.visible
	if _sel_units.size() == 1:
		var u := _sel_units[0]
		if portrait_rect != null and u.def != null:
			portrait_rect.texture = SpriteLoader.get_unit_texture(u.def.id, u.team)
		name_label.text = u.unit_name
		level_label.text = "★ %s" % Combat.level_name(u.exp_level)
		status_label.text = "状态：%s" % u.status_text()
		hp_bar.set_ratio(u.hp_ratio())
		hp_bar.fill_color = u._hp_color()
		hp_text.text = "%d/%d" % [maxi(u.hp, 0), u.def.max_hp]
		ammo_bar.set_ratio(u.ammo_ratio())
		ammo_text.text = "%d%%" % int(u.ammo_ratio() * 100)
		morale_bar.set_ratio(u.morale / 100.0)
		var mcol := Color(0.35, 0.8, 0.35)
		if u.morale < 50.0:
			mcol = Color(0.95, 0.55, 0.2)
		if u.morale < 30.0:
			mcol = Color(0.95, 0.3, 0.2)
		morale_bar.fill_color = mcol
		morale_text.text = "%s %d" % [u.morale_text(), int(u.morale)]
		fuel_row.visible = u.is_vehicle() and u.def.fuel_capacity > 0
		if fuel_row.visible:
			fuel_bar.set_ratio(u.fuel_ratio())
			fuel_text.text = "%d%%" % int(u.fuel_ratio() * 100)
		cargo_row.visible = u.def.cargo_capacity > 0
		if cargo_row.visible:
			cargo_bar.set_ratio(u.cargo_ratio())
			cargo_text.text = "%d/%d" % [u.cargo, int(u.def.cargo_capacity * u.cargo_mult)]
		weapon_label.text = "武器：%s" % u.weapon_text()
		if weapon_icon_rect != null and u.def != null:
			var wid := ""
			if not u.def.weapon_ids.is_empty():
				wid = String(u.def.weapon_ids[0])
			var w_tex := SpriteLoader.get_weapon_texture(wid)
			weapon_icon_rect.texture = w_tex
			weapon_icon_rect.visible = (w_tex != null)
	else:
		var i := 0
		for child in multi_box.get_children():
			if i < _sel_units.size():
				var u := _sel_units[i]
				var chip := child as UnitChip
				if chip != null:
					chip.refresh(u)
			i += 1


func _build_chips() -> void:
	for c in multi_box.get_children():
		c.queue_free()
	for u in _sel_units:
		var chip := UnitChip.new()
		chip.unit = u
		chip.pressed_unit.connect(func(unit): unit_chip_clicked.emit(unit))
		multi_box.add_child(chip)


func set_phase_deploying() -> void:
	deploy_panel.show()
	sel_panel.hide()
	build_panel.hide()
	if commands_panel != null:
		commands_panel.hide()
	if skill_panel != null:
		skill_panel.hide()


func set_phase_combat() -> void:
	deploy_panel.hide()
	if commands_panel != null:
		commands_panel.show()
	if skill_panel != null:
		skill_panel.show()
	if retreat_btn != null:
		retreat_btn.text = "🏳 撤退"


func setup_deploy_cards(cards: Array) -> void:
	_deploy_cards.clear()
	for c in deploy_cards_box.get_children():
		c.queue_free()
	for i in cards.size():
		var item = cards[i]
		var label_text := ""
		var def_id := ""
		if item is Dictionary:
			label_text = String(item.get("name", ""))
			def_id = String(item.get("def_id", ""))
		else:
			label_text = String(item)
		var btn := UITheme.make_button(label_text, 14)
		if def_id != "":
			var tex := SpriteLoader.get_unit_texture(def_id, 0)
			if tex != null:
				btn.icon = tex
				btn.expand_icon = true
				btn.custom_minimum_size = Vector2(136, 42)
				btn.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var index := i
		btn.pressed.connect(func(): deploy_card_clicked.emit(index))
		deploy_cards_box.add_child(btn)
		_deploy_cards.append(btn)


func mark_deploy_card(index: int, placed: bool) -> void:
	if index < 0 or index >= _deploy_cards.size():
		return
	_deploy_cards[index].disabled = placed
	if not placed:
		_deploy_cards[index].modulate = Color(1.2, 1.1, 0.7)
	else:
		_deploy_cards[index].modulate = Color(0.6, 0.6, 0.6)


func clear_deploy_card_highlight(index: int) -> void:
	if index >= 0 and index < _deploy_cards.size():
		_deploy_cards[index].modulate = Color(1, 1, 1)


func set_start_enabled(enabled: bool) -> void:
	start_btn.disabled = not enabled


func show_alert(text: String) -> void:
	alert_label.text = text
	alert_label.modulate.a = 1.0
	if _alert_tween:
		_alert_tween.kill()
	_alert_tween = create_tween()
	_alert_tween.tween_interval(1.6)
	_alert_tween.tween_property(alert_label, "modulate:a", 0.0, 0.8)


func show_hint(text: String, duration := 5.5) -> void:
	hint_label.text = text
	var tween := create_tween()
	tween.tween_property(hint_label, "modulate:a", 1.0, 0.3)
	tween.tween_interval(duration)
	tween.tween_property(hint_label, "modulate:a", 0.0, 0.6)


func show_result(data: Dictionary) -> void:
	result_title.text = "战斗胜利！" if data.victory else "战斗失败…"
	result_title.add_theme_color_override("font_color",
		UITheme.COL_ACCENT if data.victory else Color(0.85, 0.4, 0.35))
	var rep_line := "声望 %+d（当前 %d/%d）" % [data.rep_gained, data.reputation, data.next_rep]
	if data.promoted_to > 0:
		rep_line += "  ⬆ 晋升：%s！" % GameManager.RANK_NAMES[data.promoted_to - 1]
	var lines: Array = [
		"评价：%s 级" % data.rating,
		rep_line,
		"",
		"── 战斗统计 ──",
		"击毁敌方：%d 个单位" % data.kills,
		"己方损失：%d / %d 个单位" % [data.losses, data.total],
		"用时：%02d:%02d" % [data.time / 60, data.time % 60],
		"",
		"── 单位成长 ──",
		data.growth_text,
	]
	if data.get("skill_points", 0) > 0:
		lines.append("")
		lines.append("🎖 获得技能点：%d（主菜单 → 技能树 分配）" % data.skill_points)

	# AI 教官战后复盘
	var review: Dictionary = AIAdvisor.get_battle_review(
		bool(data.victory), String(data.rating), int(data.kills), int(data.losses), int(data.time))
	lines.append("")
	lines.append("── 教官复盘点评 ──")
	lines.append(review["headline"])
	for s in review["strengths"]:
		lines.append("  • " + s)
	for imp in review["improvements"]:
		lines.append("  • " + imp)
	lines.append("")
	lines.append(review["doctrine"])
	lines.append("")
	lines.append("── 动态战场评级 ──")
	lines.append(AdaptiveDifficulty.get_win_rate_text())

	result_body.text = "\n".join(lines)
	result_campaign_btn.visible = bool(data.get("from_campaign", false))
	var from_mode: String = String(data.get("from_mode", ""))
	if from_mode == "mission_select":
		result_mode_btn.text = "📜 任务列表"
		result_mode_btn.show()
	elif from_mode == "historical_select":
		result_mode_btn.text = "🎖 诺曼底战役"
		result_mode_btn.show()
	elif from_mode == "random_battle":
		result_mode_btn.text = "🎲 战术生成器"
		result_mode_btn.show()
	else:
		result_mode_btn.hide()
	result_overlay.show()


func show_pause_menu(v: bool, from_campaign: bool = false) -> void:
	if pause_campaign_btn != null:
		pause_campaign_btn.visible = from_campaign
	pause_overlay.visible = v


# ==================== 内部控件 ====================

class UnitChip extends PanelContainer:
	signal pressed_unit(unit: Unit)

	var unit: Unit
	var icon_rect: TextureRect
	var name_l: Label
	var hp_bar: UITheme.StatBar
	var ammo_bar: UITheme.StatBar
	var status_l: Label

	func _init() -> void:
		custom_minimum_size = Vector2(130, 108)
		mouse_filter = Control.MOUSE_FILTER_STOP
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 3)
		add_child(box)

		var top_row := HBoxContainer.new()
		top_row.add_theme_constant_override("separation", 6)
		box.add_child(top_row)

		icon_rect = TextureRect.new()
		icon_rect.custom_minimum_size = Vector2(28, 28)
		icon_rect.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		top_row.add_child(icon_rect)

		name_l = UITheme.make_label("单位", 13, UITheme.COL_ACCENT)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_row.add_child(name_l)

		hp_bar = UITheme.make_bar(114, 9, UITheme.COL_HP_HIGH)
		box.add_child(hp_bar)
		ammo_bar = UITheme.make_bar(114, 6, UITheme.COL_AMMO)
		box.add_child(ammo_bar)
		status_l = UITheme.make_label("待命", 11, UITheme.COL_TEXT_DIM)
		status_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(status_l)

	func refresh(u: Unit) -> void:
		unit = u
		name_l.text = u.unit_name
		if icon_rect != null and u.def != null:
			icon_rect.texture = SpriteLoader.get_unit_texture(u.def.id, u.team)
		hp_bar.set_ratio(u.hp_ratio())
		hp_bar.fill_color = u._hp_color()
		ammo_bar.set_ratio(u.ammo_ratio())
		status_l.text = u.status_text()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			pressed_unit.emit(unit)


class Minimap extends Control:
	signal clicked(world_pos: Vector2)

	var map: BattleMap
	var camera: BattleCamera
	var fog: Fog
	var _scale := 4.0

	func setup(p_map: BattleMap, p_camera: BattleCamera, p_fog: Fog = null) -> void:
		map = p_map
		camera = p_camera
		fog = p_fog
		_scale = minf(size.x / BattleMap.MAP_W, size.y / BattleMap.MAP_H)
		queue_redraw()

	func _draw() -> void:
		if map == null:
			return
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.07, 0.06))
		var s := minf(size.x / BattleMap.MAP_W, size.y / BattleMap.MAP_H)
		for y in BattleMap.MAP_H:
			for x in BattleMap.MAP_W:
				var tile := Vector2i(x, y)
				var fog_dark := false
				var fog_grey := false
				if fog != null and fog.enabled:
					if not fog.is_explored_tile(tile):
						continue
					fog_grey = not fog.is_visible_tile(tile)
				var t: TerrainDef = map.terrains[map.grid[y * BattleMap.MAP_W + x]]
				var c := t.color
				if t.id == "building":
					c = Color(0.8, 0.5, 0.35)
				elif t.id == "road":
					c = Color(0.45, 0.45, 0.44)
				if fog_grey:
					c = c.darkened(0.55)
				draw_rect(Rect2(Vector2(x, y) * s, Vector2(s, s)), c)
		# 己方雷场标记
		if fog != null:
			for fpos in map.forts.keys():
				var fdata: Dictionary = map.forts[fpos]
				if String(fdata.get("type", "")) != "mine" or int(fdata.get("team", -1)) != Unit.Team.PLAYER:
					continue
				draw_circle(Vector2(fpos.x + 0.5, fpos.y + 0.5) * s, 1.5, Color(0.4, 0.9, 0.4))
		# 单位点
		for n in get_tree().get_nodes_in_group("units"):
			var u := n as Unit
			if u == null or u.dead:
				continue
			if u.team == Unit.Team.ENEMY and fog != null and fog.enabled:
				if not fog.is_visible_world(u.position):
					continue
			var tile := map.world_to_tile(u.position)
			var p := Vector2(float(tile.x) + 0.5, float(tile.y) + 0.5) * s
			var col := Color(0.4, 0.7, 1.0) if u.team == Unit.Team.PLAYER else Color(1.0, 0.45, 0.25)
			draw_circle(p, 2.4, col)
			if u.selected:
				draw_arc(p, 4.0, 0, TAU, 12, Color.WHITE, 1.0)
		# 摄像机视野指示
		if camera != null:
			var cam_grid := IsoRenderer.screen_to_grid(camera.position)
			var cam_p := cam_grid * s
			draw_circle(cam_p, 3.5, Color(1, 1, 1, 0.8))

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_emit_nav(event.position)
		elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_emit_nav(event.position)

	func _emit_nav(local_pos: Vector2) -> void:
		var s := minf(size.x / float(BattleMap.MAP_W), size.y / float(BattleMap.MAP_H))
		var gx := clampi(int(local_pos.x / s), 0, BattleMap.MAP_W - 1)
		var gy := clampi(int(local_pos.y / s), 0, BattleMap.MAP_H - 1)
		var world := map.tile_center(Vector2i(gx, gy))
		clicked.emit(world)
