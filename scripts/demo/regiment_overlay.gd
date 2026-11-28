extends Control

var battle: Node3D
var status: Label
var objective: Label
var selection: Label
var orders: Label
var pause_button: Button
var result: Label
var mode_button: OptionButton
var guard_button: Button
var roster: VBoxContainer
var team_name: LineEdit
var roster_scroll: ScrollContainer
var tablet: PanelContainer
var tablet_text: RichTextLabel
var tablet_shade: ColorRect
var tablet_tween: Tween
var multi_select: CheckButton
var range_visible:=true
var mission: Label
var _roster_revision:=-1
var _roster_time:=0.0
var _last_status_ms:=-1000
var _team_buttons: Array[Button]=[]
var minimap := Rect2()
var _map_image: ImageTexture
var _company_buttons: Array[Button] = []
var _formation_status: Array[Dictionary]=[]
var victory_layer: ColorRect
var victory_shown:=false
var tablet_map: Control
var kind_filter: OptionButton
var filter_kinds: Array=[]
var support_menu: OptionButton
var credits: Label
var possess_button: Button
var roster_page:=0
var expanded_companies: Dictionary={}
var leader_labels: Array[Dictionary]=[]
var route_confirm: Button
var route_undo: Button
var route_cancel: Button
var resource_status: Label
var scope_label: Label
var _scope_text := ""
var roster_button: Button
# 常显的两行：谁在指挥哪支部队、三个战区的 AI 现在在哪个阶段。
var authority: Label
var phase_strip: Label
var command_button: Button
var report_button: Button
var more_button: Button
var more_panel: PanelContainer
# 指挥面板底部的"偶尔查一次"区域（战区选择、征调、资源）。
var posture_extras: VBoxContainer
var sector_bar_holder: HBoxContainer
# 基地征调菜单（遭遇战=卡组余量口径，refresh 里更新剩余份数与可用性）。
# 底栏与指挥面板各挂一份，内容与状态同步。
var _requisition_menus: Array[OptionButton]=[]
var _requisition_kinds: Array=[]
var report_panel: PanelContainer
var report_text: RichTextLabel
var report_title: Label
var report_expanded:=false
var report_revision:=-1
var minimap_batch=preload("res://scripts/demo/marker_batch.gd").new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	var markers:=preload("res://scripts/demo/unit_markers.gd").new()
	markers.name="UnitMarkers"
	markers.battle=battle
	add_child(markers)
	var theme_res:=Theme.new()
	theme_res.default_font_size=16
	for state in ["normal","hover","pressed","focus"]:
		var style:=StyleBoxFlat.new()
		style.bg_color=Color("35493f") if state=="pressed" else Color("253034")
		style.border_color=Color("668b7b")
		style.set_border_width_all(1)
		style.set_content_margin_all(6)
		theme_res.set_stylebox(state,"Button",style)
	theme=theme_res
	# ── 顶栏：一行，只放全局读数与四个入口 ──────────────────────────
	# 旧版这里和底栏一起堆了三十来个控件，"全覆盖"式的排版把战场压得只剩中间一条。
	var top:=_panel()
	top.name="CompactTop"
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom=34
	add_child(top)
	var row:=HBoxContainer.new()
	row.add_theme_constant_override("separation",16)
	top.add_child(row)
	status=_label("",17)
	status.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	status.autowrap_mode=TextServer.AUTOWRAP_OFF
	status.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(status)
	objective=_label("",16)
	objective.custom_minimum_size.x=330
	objective.autowrap_mode=TextServer.AUTOWRAP_OFF
	objective.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(objective)
	credits=_label("",16)
	credits.custom_minimum_size.x=120
	row.add_child(credits)
	command_button=_button(row,"指挥","打开 / 关闭指挥面板：三个战区的条令、阶段、兵力与指挥权",func(): _toggle_command())
	report_button=_button(row,"战报","打开 / 关闭战报",func(): _set_reports_expanded(not report_expanded))
	_button(row,"态势平板", "我军 / 敌军人数、伤亡、任务、武器与系统状态",toggle_tablet)
	pause_button=_button(row,"暂停","暂停或恢复（P）",func():battle.paused=not battle.paused)

	# ── 左上一行指挥权 + 一行战区阶段 ──────────────────────────────
	# "谁在指挥哪支部队"和"AI 现在在干什么"必须是常显信息：玩家以前只能靠猜。
	authority=_label("",16)
	authority.position=Vector2(10,40)
	authority.size=Vector2(566,24)
	authority.autowrap_mode=TextServer.AUTOWRAP_OFF
	authority.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(authority)
	phase_strip=_label("",16)
	phase_strip.position=Vector2(586,40)
	phase_strip.size=Vector2(690,24)
	phase_strip.autowrap_mode=TextServer.AUTOWRAP_OFF
	phase_strip.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(phase_strip)
	var bottom:=_panel()
	bottom.name="CompactBottom"
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top=-84
	add_child(bottom)
	var box:=VBoxContainer.new()
	bottom.add_child(box)
	var summary:=HBoxContainer.new()
	box.add_child(summary)
	selection=_label("",15)
	selection.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	selection.autowrap_mode=TextServer.AUTOWRAP_OFF
	selection.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	summary.add_child(selection)
	orders=_label("",14)
	orders.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	orders.autowrap_mode=TextServer.AUTOWRAP_OFF
	orders.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	summary.add_child(orders)
	var commands:=HFlowContainer.new()
	commands.add_theme_constant_override("h_separation",5)
	box.add_child(commands)
	# 遭遇战：购兵是最高频操作，直接放底栏第一位（断箭式的"补充部队"入口）。
	if battle.skirmish:
		_build_requisition(commands)
	# 底栏只留高频命令。低频的（路线规划、编组、装备库、说明、重开、音量、支援菜单、
	# 战术范围）全部进"更多命令"面板，需要时才占屏幕。
	_button(commands,"本战区全军","Ctrl+A 只选择当前战区的我军（含车辆）",func():battle.select_company(-1))
	_button(commands,"三军全选","Shift+Ctrl+A 选择包括车辆在内的所有我军",func():battle.select_all_sectors())
	for i in 5:
		var index: int=i
		_company_buttons.append(_button(commands,"中部%d连"%(i+1),"只选择当前战区的连队；Shift追加选择",func():battle.select_company(index,_additive())))
	_button(commands,"同班","扩选为同班",func():battle.select_organization("squad"))
	_button(commands,"同排","扩选为同排",func():battle.select_organization("platoon"))
	var formation:=OptionButton.new()
	for text in ["横队","纵队","楔形"]: formation.add_item(text)
	formation.item_selected.connect(func(index: int):battle.formation=index)
	commands.add_child(formation)
	mode_button=OptionButton.new()
	mode_button.add_item("强制移动")
	mode_button.add_item("推进并还击")
	mode_button.item_selected.connect(func(index: int):battle.set_order_mode("move" if index==0 else "attack"))
	commands.add_child(mode_button)
	guard_button=_button(commands,"警戒","原地交战",func():battle.stop_selected())
	_button(commands,"休整治疗","停止作战并脱离交火，医疗兵救治更快",func():battle.rest_selected())
	_button(commands,"撤回","返回集结地",func():battle.retreat_selected())
	_button(commands,"派侦察组","沿本战区主攻方向再向前出 400 米侦察，30 秒内不被周期命令拉回",func():
		var touched: int=battle.command_ai.recon_forward(battle.selected)
		battle.notice="已派出 %d 个侦察团"%touched)
	possess_button=_button(commands,"接管 / F","单选友军后接管。WASD移动；鼠标瞄准；左键操作武器或支援；右键瞄具；Esc/Tab返回。",func():
		if battle.selected.size()==1: battle.possession.enter(battle.selected[0]))
	# 指挥权入口放在最显眼的位置，并且给即时反馈：玩家必须一眼知道命令有没有生效。
	_button(commands,"全交 AI","所有战区由司令部代理指挥，玩家此前的手动命令立即让位",func():
		battle.command_ai.release_all()
		battle.notice="全部部队已交战区 AI 代理")
	_button(commands,"我全指挥","停用战区 AI 代理，全军归玩家亲手指挥",func():
		battle.command_ai.take_over_all()
		battle.notice="全部部队已由玩家接管，战区 AI 暂停")
	_button(commands,"交还选中","把当前选中的部队交回战区 AI 代理",func():
		var touched: int=battle.command_ai.release(battle.selected)
		battle.notice="已交还 %d 个团"%touched)
	more_button=_button(commands,"更多命令 ▾","路线规划、编组、装备库、说明与显示选项",func(): _toggle_more())
	_build_more()
	_build_roster()
	_build_tablet()
	result=_label("",23)
	result.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	result.offset_top=57
	result.offset_left=-400
	result.offset_right=400
	result.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	result.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(result)
	mission=_label("",16)
	mission.position=Vector2(10,64)
	mission.size=Vector2(690,46)
	add_child(mission)
	_build_map_image()
	_build_posture()
	# 战区选择、基地征调、资源与作用域都收进指挥面板：它们是"偶尔查一次"的东西。
	var sector_bar:=HBoxContainer.new()
	sector_bar.add_theme_constant_override("separation",4)
	posture_extras.add_child(sector_bar)
	sector_bar_holder=sector_bar
	for sector in 3:
		var index: int=sector
		_button(sector_bar,["中部部队","北部部队","南部部队"][sector],"选择并定位该战区部队",func():
			battle.select_sector(index)
			var center:=Vector3.ZERO
			for id in battle.squads.size():
				var u: Dictionary=battle.squads[id]
				if u.alive and u.allied and u.get("sector",0)==index:
					center+=u.node.position
			if not battle.selected.is_empty():
				center/=battle.selected.size()
				var camera:=get_viewport().get_camera_3d()
				camera.position=center+Vector3(0,700,800)
				camera.look_at(center)
			battle._refresh_selection())
	_build_requisition(sector_bar)
	# 作用域跟着战区按钮走：玩家得先看见"我现在能选到谁"，才不会把没选上当成 bug。
	scope_label=Label.new()
	scope_label.add_theme_font_size_override("font_size",16)
	scope_label.add_theme_color_override("font_color",Color("b9c6d3"))
	scope_label.add_theme_constant_override("margin_left",14)
	sector_bar.add_child(scope_label)
	resource_status=_label("",16)
	resource_status.autowrap_mode=TextServer.AUTOWRAP_OFF
	posture_extras.add_child(resource_status)
	_build_reports()


## 征调/购兵菜单（遭遇战=卡组余量口径；剧本=旧四件套）。底栏与指挥面板各挂一份。
## 买成后镜头跳到新兵落点 —— 别让玩家买了兵却不知道兵在哪。
func _build_requisition(parent: Control) -> OptionButton:
	var request:=OptionButton.new()
	request.add_item("征调 / 购兵")
	_requisition_kinds=battle.purchase_roster()
	for kind in _requisition_kinds:
		request.add_item(battle.SPECS[kind].name)
		request.set_item_tooltip(request.item_count-1,"部署点 %d"%int(battle.purchase_cost(kind)))
	request.item_selected.connect(func(index: int):
		if index>0:
			var kind: String=_requisition_kinds[index-1]
			if battle.economy.requisition(kind):
				var fresh: Dictionary=battle.squads[battle.squads.size()-1]
				var camera:=get_viewport().get_camera_3d()
				if camera!=null and fresh.node!=null:
					camera.position=fresh.node.position+Vector3(0,700,800)
					camera.look_at(fresh.node.position)
		request.select(0))
	_requisition_menus.append(request)
	parent.add_child(request)
	return request


const DOCTRINE_KEYS := ["defend", "alert", "attack"]

var posture_panel: PanelContainer
var posture_body: VBoxContainer
var posture_caption: Label
var posture_rows: Array[Dictionary] = []
var posture_cost: Label
var posture_toggle: Button


# 司令部面板：三个战区各自在干什么、用什么条令、还有多少部队在玩家手里。
# 数据只从 command_ai 的 3 军 63 团里取，一次都不遍历 squads。
# 更多命令抽屉：低频操作集中在这里，默认不占屏幕。
func _build_more() -> void:
	more_panel=_panel()
	more_panel.name="MoreCommands"
	more_panel.visible=false
	more_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	more_panel.offset_left=10
	more_panel.offset_top=-268
	more_panel.offset_bottom=-90
	more_panel.custom_minimum_size=Vector2(292,0)
	more_panel.mouse_filter=Control.MOUSE_FILTER_STOP
	add_child(more_panel)
	var column:=VBoxContainer.new()
	column.add_theme_constant_override("separation",3)
	more_panel.add_child(column)
	var head:=HBoxContainer.new()
	column.add_child(head)
	var title:=_label("更多命令",15)
	title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_button(head,"关闭","收起这个面板",func(): _toggle_more())
	var route_row:=HBoxContainer.new()
	route_row.add_theme_constant_override("separation",3)
	column.add_child(route_row)
	_button(route_row,"规划路线","连续设置路标：左键加点，右键确认，退格撤销，Esc 取消",func():battle.begin_route_plan())
	route_undo=_button(route_row,"撤销路标","去掉最后一个路标并保留其余规划",func():battle.undo_route_point())
	route_confirm=_button(route_row,"确认路线","执行已规划路线",func():battle.commit_route_plan())
	route_cancel=_button(route_row,"取消路线","放弃本次规划",func():battle.cancel_route_plan())
	var tool_row:=HBoxContainer.new()
	tool_row.add_theme_constant_override("separation",3)
	column.add_child(tool_row)
	roster_button=_button(tool_row,"编组列表","展开 / 收起分队面板",func(): _toggle_roster())
	_button(tool_row,"装备 / 弹药","离开战局进入模型库",func():get_tree().change_scene_to_file("res://scenes/demo/arsenal_showcase.tscn"))
	_button(tool_row,"说明","作战帮助",_show_briefing)
	_button(tool_row,"重开","重新开局",func():get_tree().reload_current_scene())
	var support:=OptionButton.new()
	support_menu=support
	support.add_item("火力 / 航空 / 工事")
	for key in battle.SUPPORT: support.add_item(battle.SUPPORT[key].name)
	support.item_selected.connect(func(index: int):
		if index>0: battle.arm_support(battle.SUPPORT.keys()[index-1])
		support.select(0))
	column.add_child(support)
	var opts:=HBoxContainer.new()
	opts.add_theme_constant_override("separation",6)
	column.add_child(opts)
	var performance:=CheckButton.new()
	performance.text="流畅"
	# 默认值必须与 PerformanceManager 实际落地的档位一致：写死 true 而实际跑的是
	# 高画质档，会让这个勾选框显示的和真实状态相反，玩家一碰就把画面切到低配。
	performance.button_pressed=PerformanceManager.get_quality()==PerformanceManager.Quality.LOW
	if performance.button_pressed: battle.set_performance_mode(true)
	performance.toggled.connect(func(enabled: bool):battle.set_performance_mode(enabled))
	opts.add_child(performance)
	var ranges:=CheckButton.new()
	ranges.text="战术范围"
	ranges.button_pressed=true
	ranges.tooltip_text="单位射程、据点、航空落点与作用范围"
	ranges.toggled.connect(func(enabled: bool):range_visible=enabled;queue_redraw())
	opts.add_child(ranges)
	var music:=CheckButton.new()
	music.text="音乐"
	music.button_pressed=true
	music.toggled.connect(func(enabled: bool):battle.soundscape.set_music(enabled))
	opts.add_child(music)
	var effects:=CheckButton.new()
	effects.text="音效"
	effects.button_pressed=true
	effects.toggled.connect(func(enabled: bool):battle.soundscape.set_effects(enabled))
	opts.add_child(effects)


func _toggle_more() -> void:
	if more_panel==null: return
	more_panel.visible=not more_panel.visible
	if more_button!=null: more_button.text="更多命令 ▴" if more_panel.visible else "更多命令 ▾"


# 指挥面板：默认关闭，由顶栏"指挥"按钮或底栏入口打开。
# 这里集中"需要时才查"的东西：三个战区的条令/阶段/兵力/指挥权、战区选择、基地征调、资源。
func _toggle_command() -> void:
	var shown:=not posture_panel.visible
	posture_panel.visible=shown
	posture_body.visible=shown
	if command_button!=null: command_button.text="关闭指挥" if shown else "指挥"
	_refresh_posture()


func _build_posture() -> void:
	posture_panel=_panel()
	posture_panel.name="CommandPanel"
	posture_panel.position=Vector2(10,116)
	posture_panel.custom_minimum_size=Vector2(650,0)
	posture_panel.mouse_filter=Control.MOUSE_FILTER_STOP
	add_child(posture_panel)
	var column:=VBoxContainer.new()
	column.add_theme_constant_override("separation",3)
	posture_panel.add_child(column)
	var head:=HBoxContainer.new()
	column.add_child(head)
	var title:=_label("指挥面板 · 战区 / 条令 / 阶段 / 指挥权",16)
	title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	title.autowrap_mode=TextServer.AUTOWRAP_OFF
	title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(title)
	_button(head,"关闭","收起指挥面板",func(): _toggle_command())
	posture_body=VBoxContainer.new()
	posture_body.add_theme_constant_override("separation",1)
	column.add_child(posture_body)
	for sector in 3:
		var index: int=sector
		var row1:=HBoxContainer.new()
		row1.add_theme_constant_override("separation",4)
		posture_body.add_child(row1)
		var pick:=_button(row1,battle.SECTOR_NAMES[index]+"集团军","只选中该战区我军并把镜头带过去",func():
			battle.select_sector(index)
			_jump_to_sector(index))
		pick.custom_minimum_size.x=132
		var doctrine:=OptionButton.new()
		doctrine.custom_minimum_size.x=104
		for key in DOCTRINE_KEYS:
			doctrine.add_item(battle.command_ai.DOCTRINE[key].name)
			doctrine.set_item_tooltip(doctrine.item_count-1,"指定后不再自动切换；改条令最长约 10 秒传导到班")
		doctrine.item_selected.connect(func(item: int): battle.command_ai.set_doctrine(index, DOCTRINE_KEYS[item]))
		row1.add_child(doctrine)
		var info:=_label("",15)
		info.autowrap_mode=TextServer.AUTOWRAP_OFF
		row1.add_child(info)
		var row2:=_label("",14)
		row2.autowrap_mode=TextServer.AUTOWRAP_OFF
		row2.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
		row2.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		posture_body.add_child(row2)
		posture_rows.append({"pick": pick, "doctrine": doctrine, "info": info, "order": row2})
	var quick:=HBoxContainer.new()
	quick.add_theme_constant_override("separation",4)
	posture_body.add_child(quick)
	_button(quick,"全面交 AI 代理","所有战区由司令部代理指挥，玩家此前的手动命令立即让位",func():
		battle.command_ai.release_all()
		battle.notice="全部部队已交战区 AI 代理")
	_button(quick,"全部由我指挥","停用战区 AI 代理，全军归玩家亲手指挥",func():
		battle.command_ai.take_over_all()
		battle.notice="全部部队已由玩家接管，战区 AI 暂停")
	_button(quick,"选中部队交还","把当前选中的部队交回战区 AI 代理",func():
		var touched: int=battle.command_ai.release(battle.selected)
		battle.notice="已交还 %d 个团"%touched)
	posture_cost=_label("",13)
	posture_cost.autowrap_mode=TextServer.AUTOWRAP_OFF
	posture_cost.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	posture_body.add_child(posture_cost)
	posture_extras=VBoxContainer.new()
	posture_extras.add_theme_constant_override("separation",3)
	column.add_child(posture_extras)
	move_child(posture_panel,tablet_shade.get_index())
	# 默认关闭：这是"需要时打开"的面板，不是常驻底衬。
	posture_panel.visible=false


func _toggle_posture() -> void:
	_toggle_command()


# 全军指挥权摘要。玩家点了"全部由我指挥"或"移交指挥权"之后，界面上必须有回执 ——
# 以前这两条命令不给任何确认，玩家只能靠猜权限到底落在谁手里。
func _update_authority() -> void:
	if authority==null: return
	var ai=battle.command_ai
	var ai_units:=0
	var player_units:=0
	for key in ai.regiments:
		var r: Dictionary=ai.regiments[key]
		var size: int=(r.members as Array).size()
		if ai.is_player_pinned(r): player_units+=size
		else: ai_units+=size
	if ai_units<=0:
		authority.text="指挥权　玩家亲手指挥全部 %d 人（战区 AI 已暂停）"%player_units
	elif player_units<=0:
		authority.text="指挥权　司令部 AI 代理全部 %d 人"%ai_units
	else:
		authority.text="指挥权　司令部 AI %d 人　·　玩家 %d 人"%[ai_units,player_units]


# 选中部队归谁：直接写在底栏选中行里，带接管倒计时。
func _selection_authority() -> String:
	if battle.selected.is_empty(): return ""
	var mine:=0
	var until:=0.0
	for id in battle.selected:
		var u: Dictionary=battle.squads[id]
		if u.get("possessed",false):
			mine+=1
			continue
		var left: float=float(u.get("player_until",0.0))-float(battle.elapsed)
		if left>0.0:
			mine+=1
			if left>until: until=left
	if mine==0: return "  |  指挥权：司令部 AI"
	if mine<battle.selected.size(): return "  |  指挥权：混合（玩家 %d / 司令部 %d）"%[mine,battle.selected.size()-mine]
	if until>0.0: return "  |  指挥权：玩家（%d 人，%.0f 秒后交还）"%[mine,until]
	return "  |  指挥权：玩家（%d 人，已停止 AI 代理）"%mine


func _toggle_roster() -> void:
	var panel: Node=roster_scroll.get_parent()
	panel.visible=not panel.visible
	if roster_button!=null:
		roster_button.text="编组列表" if panel.visible else "编组列表（已收起）"


func _jump_to_sector(sector: int) -> void:
	var a: Dictionary=battle.command_ai.army(sector)
	var focus: Vector3=a.jump
	if float(a.strength)<=0.0:
		focus=Vector3.ZERO
		for id in battle.squads.size():
			var u: Dictionary=battle.squads[id]
			if u.alive and u.allied and u.get("sector",0)==sector: focus+=u.node.position
		focus/=maxf(1.0,float(battle.selected.size()))
	var camera:=get_viewport().get_camera_3d()
	camera.position=focus+Vector3(0,700,800)
	camera.look_at(focus)


func _refresh_posture() -> void:
	if posture_rows.is_empty(): return
	var ai=battle.command_ai
	# 顶栏那一行永远显示三个战区在哪个阶段：面板关着也不等于看不见 AI 在动。
	var parts: Array[String]=[]
	for sector in 3:
		var s0: Dictionary=ai.sector_summary(sector)
		parts.append("%s %s%s"%[battle.SECTOR_NAMES[sector], str(s0.phase),
			"" if bool(s0.intel) else "·敌情不明"])
	if phase_strip!=null: phase_strip.text="战区： "+"　".join(parts)
	if not posture_body.visible: return
	for sector in 3:
		var row: Dictionary=posture_rows[sector]
		var summary: Dictionary=ai.sector_summary(sector)
		var info: Label=row.info
		var pick: Button=row.pick
		var order_label: Label=row.order
		var doctrine: OptionButton=row.doctrine
		info.text="兵力 %.0fk · 敌我 %.2f · %d 团 · %s · 集结%.0f%%"%[
			float(summary.strength)/1000.0, float(summary.ratio), int(summary.regiments),
			"预备已投入" if bool(summary.reserve) else "预备未投入", float(summary.assembled)*100.0]
		var held: String="AI 代理" if int(summary.pinned)==0 else "玩家指挥中 %ds"%int(summary.seconds)
		order_label.text="%s · %s · %s · %s"%[str(summary.phase),summary.posture,held,
			"；".join(summary.orders) if summary.orders.size()>0 else "等待命令"]
		pick.text="%s集团军%s"%[battle.SECTOR_NAMES[sector],"·玩家指定" if bool(summary.locked) else ""]
		var wanted: int=DOCTRINE_KEYS.find(str(ai.army(sector).doctrine))
		if wanted>=0 and doctrine.selected!=wanted: doctrine.select(wanted)
	var costs: Dictionary=battle.frame_costs
	posture_cost.text="指挥AI 峰值 %.2f ms · 下令 %d · 计划 %d · 预算让路 %d"%[
		float(costs.get("command_ai",0.0)), int(ai.stats.orders), int(ai.stats.planned), int(ai.stats.budget_hits)]


func _build_reports() -> void:
	report_panel=_panel()
	report_panel.name="BattleReports"
	report_panel.anchor_left=1
	report_panel.anchor_right=1
	report_panel.anchor_bottom=1
	report_panel.offset_left=-330
	report_panel.offset_right=-12
	report_panel.offset_top=220
	report_panel.offset_bottom=-340
	report_panel.mouse_filter=Control.MOUSE_FILTER_STOP
	report_panel.mouse_force_pass_scroll_events=false
	add_child(report_panel)
	move_child(report_panel,tablet_shade.get_index())
	var column:=VBoxContainer.new()
	report_panel.add_child(column)
	var heading:=HBoxContainer.new()
	column.add_child(heading)
	report_title=_label("战报 · 最新在上",16)
	report_title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	report_title.autowrap_mode=TextServer.AUTOWRAP_OFF
	report_title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	heading.add_child(report_title)
	_button(heading,"关闭","收起战报（顶栏“战报”按钮可再打开）",func(): _set_reports_expanded(false))
	report_text=RichTextLabel.new()
	report_text.name="ReportEntries"
	report_text.size_flags_vertical=Control.SIZE_EXPAND_FILL
	report_text.add_theme_font_size_override("normal_font_size",14)
	report_text.mouse_filter=Control.MOUSE_FILTER_STOP
	report_text.mouse_force_pass_scroll_events=false
	report_text.selection_enabled=true
	column.add_child(report_text)
	# 默认收起：右侧这块 318×600 的底板会直接切掉半个战场右半边，而战报是"想起来才看"的
	# 东西。收起后只剩一行标题，标题会跟着最新一条战报滚动。
	_set_reports_expanded(false)


func _set_reports_expanded(expanded: bool) -> void:
	report_expanded=expanded
	# 关掉时整块面板一起消失，不留"半截标题条"：那条浮条既挡视野，又逼玩家去理解
	# "收起 / 展开"到底收起的是哪一半。开与关只由顶栏一个按钮表达。
	report_panel.visible=expanded
	report_text.visible=expanded
	report_panel.offset_left=-330
	if expanded:
		report_panel.anchor_bottom=1
		report_panel.offset_top=180
		report_panel.offset_bottom=-96
		report_title.text="战报 · 最新在上"
	else:
		report_panel.anchor_bottom=0
		report_panel.offset_bottom=262
	if report_button!=null: report_button.text="关闭战报" if expanded else "战报"


# 面板底衬。以前是 0.92 的近不透明黑：每个面板都是一块把战场切掉的黑板，
# 一屏六七块，玩家基本看不到中间的地形。现在只保留一层薄暗底 + 一道细边，
# 靠 _label 的文字描边保证可读性。
func _panel() -> PanelContainer:
	var panel:=PanelContainer.new()
	var style:=StyleBoxFlat.new()
	style.bg_color=Color(0.035,0.055,0.065,0.40)
	style.border_color=Color(0.60,0.78,0.72,0.26)
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.set_content_margin_all(6)
	panel.add_theme_stylebox_override("panel",style)
	return panel


func _build_roster() -> void:
	var panel:=_panel()
	panel.name="TaskRoster"
	panel.position=Vector2(10,62)
	panel.size=Vector2(212,344)
	# 默认收起：编组是偶尔才翻的东西，不该长期占着左边一块视野。
	# 底部命令栏的"编组列表"按钮把它翻出来。
	panel.visible=false
	add_child(panel)
	roster_scroll=ScrollContainer.new()
	roster_scroll.custom_minimum_size=Vector2(212,380)
	roster_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(roster_scroll)
	roster=VBoxContainer.new()
	roster.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	roster_scroll.add_child(roster)
	_rebuild_roster()


func _rebuild_roster() -> void:
	var draft:=team_name.text if is_instance_valid(team_name) else ""
	_team_buttons.clear()
	leader_labels.clear()
	_formation_status.clear()
	for child in roster.get_children():
		roster.remove_child(child)
		child.queue_free()
	var tabs:=HBoxContainer.new()
	roster.add_child(tabs)
	_button(tabs,"任务分队","自定义编组",func():roster_page=0;_rebuild_roster())
	_button(tabs,"连队编制","连、排、班与配属车辆",func():roster_page=1;_rebuild_roster())
	var multi_on:=is_instance_valid(multi_select) and multi_select.button_pressed
	multi_select=CheckButton.new()
	multi_select.text="多选分队"
	multi_select.button_pressed=multi_on
	roster.add_child(multi_select)
	var filter:=OptionButton.new()
	kind_filter=filter
	filter.add_item("按兵种选择…")
	var kinds: Array=["artillery"]+battle.SPECS.keys()
	filter_kinds=kinds
	for kind in kinds:
		var count:=0
		for unit in battle.squads:
			if unit.alive and unit.allied and (unit.kind==kind or kind=="artillery" and unit.kind in battle.INDIRECT): count+=1
		filter.add_item(("炮兵群" if kind=="artillery" else battle.SPECS[kind].name)+" · %d"%count)
	filter.item_selected.connect(func(index: int):
		if index>0: battle.select_kind(kinds[index-1],_additive())
		filter.select(0))
	roster.add_child(filter)
	team_name=LineEdit.new()
	team_name.placeholder_text="分队名称（可选）"
	team_name.max_length=16
	team_name.text=draft
	roster.add_child(team_name)
	team_name.visible=roster_page==0
	var save_group:=_button(roster,"＋ 保存当前选择","把当前士兵建立为可一键选择的分队",func():
		battle.save_task_group(team_name.text)
		_rebuild_roster())
	save_group.visible=roster_page==0
	for i in battle.task_groups.size():
		if roster_page!=0: continue
		var index: int=i
		var group: Dictionary=battle.task_groups[i]
		var alive:=0
		for id in group.members:
			if battle.squads[id].alive: alive+=1
		var row:=HBoxContainer.new()
		roster.add_child(row)
		var choose:=_button(row,"%s  %d/%d"%[group.name,alive,group.members.size()],"点击选择，队长 #%d"%(group.leader+1),func():battle.select_task_group(index,_additive()))
		choose.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		_team_buttons.append(choose)
		_formation_controls(roster,group.members)
		_button(row,"×","解散编组，不删除士兵",func():battle.dissolve_group(index);_rebuild_roster())
		var autonomy:=CheckButton.new()
		autonomy.text="队长协同 · #%d"%(group.leader+1)
		autonomy.button_pressed=group.autonomy
		autonomy.toggled.connect(func(enabled: bool):group.autonomy=enabled)
		roster.add_child(autonomy)
		autonomy.text="跟随队长" 
		autonomy.tooltip_text="下达分队命令后，掉队成员自动跟进并共享可攻击目标；休整、警戒、炮兵阵地与玩家接管优先。"
		var leader_state:=_label("",12)
		roster.add_child(leader_state)
		leader_labels.append({"label":leader_state,"group":group})
	if roster_page==1: roster.add_child(_label(battle.SECTOR_NAMES[battle.active_sector]+"编制 · 排 / 班",14))
	for company in 6:
		if roster_page!=1: continue
		var company_id:=company
		var company_row:=HBoxContainer.new()
		roster.add_child(company_row)
		var attachments:=0
		for unit in battle.squads:
			if unit.alive and unit.allied and unit.company==company and unit.get("sector",0)==battle.active_sector and not unit.kind in battle.Models.INFANTRY: attachments+=1
		_button(company_row,"%s%d连 · 车炮%d"%[battle.SECTOR_NAMES[battle.active_sector],company+1,attachments],"只选择当前战区连队，包括配属车辆",func():battle.select_company(company_id,_additive()))
		_button(company_row,"−" if expanded_companies.has(company) else "+","展开或收起排班",func():
			if expanded_companies.has(company_id): expanded_companies.erase(company_id)
			else: expanded_companies[company_id]=true
			_rebuild_roster())
		if not expanded_companies.has(company): continue
		for platoon in 4:
			var c:=company
			var p:=platoon
			var members: Array=battle.organization_members(c,p)
			if members.is_empty(): continue
			_button(roster,"%d连 · %d排"%[c+1,p+1],"选择此排的存活士兵",func():
				if not _additive(): battle.selected.clear()
				for id in battle.squads.size():
					var u: Dictionary=battle.squads[id]
					if u.alive and u.allied and u.company==c and u.platoon==p and u.get("sector",0)==battle.active_sector and not battle.selected.has(id): battle.selected.append(id)
				battle._refresh_selection())
			_formation_controls(roster,members)
			var squad_row:=HBoxContainer.new()
			roster.add_child(squad_row)
			for squad_index in (5 if company==5 and platoon==0 else 3):
				var s: int=squad_index
				var squad_members: Array=battle.organization_members(c,p,s)
				if squad_members.is_empty(): continue
				var squad_box:=VBoxContainer.new()
				squad_row.add_child(squad_box)
				_button(squad_box,"%d班"%(s+1),"选择此班的独立士兵",func():_select_roster_squad(c,p,s))
				_button(squad_box,"休整","只休整本班",func():battle.order_members(squad_members,true))
				_button(squad_box,"恢复","只恢复本班",func():battle.order_members(squad_members,false))
				var squad_status:=_label("",11)
				squad_box.add_child(squad_status)
				_formation_status.append({"label":squad_status,"members":squad_members,"compact":true,"org":battle.squads[squad_members[0]].org})
	_roster_revision=battle.groups_revision


func _build_tablet() -> void:
	tablet_shade=ColorRect.new()
	tablet_shade.name="TabletModalShade"
	tablet_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tablet_shade.color=Color(0.01,0.015,0.02,0.14)
	tablet_shade.mouse_filter=Control.MOUSE_FILTER_STOP
	tablet_shade.mouse_force_pass_scroll_events=false
	add_child(tablet_shade)
	tablet=_panel()
	tablet.name="SituationTablet"
	tablet.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	tablet.offset_left=-600
	tablet.offset_right=600
	tablet.offset_top=-400
	tablet.offset_bottom=400
	tablet.mouse_force_pass_scroll_events=false
	var frame:=StyleBoxTexture.new()
	frame.texture=load("res://assets/ui/rugged_tablet_render.png")
	frame.set_content_margin(SIDE_LEFT,110)
	frame.set_content_margin(SIDE_RIGHT,110)
	frame.set_content_margin(SIDE_TOP,110)
	frame.set_content_margin(SIDE_BOTTOM,110)
	tablet.add_theme_stylebox_override("panel",frame)
	tablet_shade.add_child(tablet)
	var box:=VBoxContainer.new()
	tablet.add_child(box)
	var head:=HBoxContainer.new()
	box.add_child(head)
	var label:=_label("全息指挥",23)
	label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	head.add_child(label)
	_button(head,"关闭","Esc 返回战场",close_tablet)
	var status_bar:=_label("战术链路 / 实时可见目标",16)
	status_bar.modulate=Color("8bb6a9")
	box.add_child(status_bar)
	var body:=HBoxContainer.new()
	body.size_flags_vertical=Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation",22)
	box.add_child(body)
	tablet_map=preload("res://scripts/demo/holographic_map_3d.gd").new()
	tablet_map.battle=battle
	tablet_map.custom_minimum_size=Vector2(530,440)
	tablet_map.size_flags_vertical=Control.SIZE_EXPAND_FILL
	body.add_child(tablet_map)
	tablet_text=RichTextLabel.new()
	tablet_text.bbcode_enabled=true
	tablet_text.add_theme_constant_override("table_h_separation",48)
	tablet_text.size_flags_vertical=Control.SIZE_EXPAND_FILL
	tablet_text.custom_minimum_size=Vector2(415,440)
	tablet_text.mouse_force_pass_scroll_events=false
	body.add_child(tablet_text)
	var home:=_label("安全连接 / 战地指挥系统 / 实时态势",16)
	home.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(home)
	tablet_shade.hide()
	tablet.hide()


func toggle_tablet() -> void:
	if battle.ui_modal:
		close_tablet()
		return
	battle.ui_modal=true
	battle.dragging=false
	tablet_shade.show()
	tablet.show()
	tablet.pivot_offset=tablet.size*0.5
	tablet.scale=Vector2(0.88,0.88)
	tablet.modulate.a=0
	if tablet_tween: tablet_tween.kill()
	tablet_tween=create_tween().set_parallel(true)
	tablet_tween.tween_property(tablet,"scale",Vector2.ONE,0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tablet_tween.tween_property(tablet,"modulate:a",1.0,0.2)
	_update_tablet()


func close_tablet() -> void:
	if tablet_tween: tablet_tween.kill()
	tablet_tween=create_tween().set_parallel(true)
	tablet_tween.tween_property(tablet,"scale",Vector2(0.94,0.94),0.16)
	tablet_tween.tween_property(tablet,"modulate:a",0.0,0.16)
	tablet_tween.finished.connect(func():
		tablet.hide()
		tablet_shade.hide()
		battle.ui_modal=false)


func _update_tablet() -> void:
	if tablet==null or not tablet.visible: return
	tablet_map.queue_redraw()
	var allies: Dictionary=battle.force_stats(true)
	var text:="[color=#75eadb][b]我军兵力[/b][/color]\n"
	text+="步兵 %d    车辆 %d\n伤员 %d    损失 %d\n\n"%[allies.infantry,allies.vehicles,allies.wounded,allies.lost]
	text+="[color=#ffb47f][b]敌军情报[/b][/color]\n实时目标 %d\n敌军总兵力 未知\n\n"%battle.visible_contacts.size()
	text+="[b]无人机侦察[/b] %s\n"%("剩余 %.0f 秒"%maxf(0,battle.recon_until-battle.elapsed) if battle.recon_until>battle.elapsed else "待命")
	text+="[b]部署点[/b] %.0f（收入 %.1f/秒）\n\n"%[battle.support_points,battle.deployment.income_rate()]
	text+="[b]据点[/b]\n"
	for point in battle.objectives: text+="%s %02d/30 秒 %s\n"%[point.name,point.progress,"已控制" if point.owner else "争夺中" if point.contested else "未控制"]
	text+="\n[b]支援网络[/b]\n"
	for key in ["uav","fighter","bomber","helicopter"]:
		var spec: Dictionary=battle.SUPPORT[key]
		var cooldown:=maxf(0,float(battle.support_cooldowns.get(key,0))-battle.elapsed)
		text+="%s %d点 %s\n"%[spec.name,int(battle.support_cost(key)),"就绪" if cooldown<=0 else "%.0f秒"%cooldown]
	tablet_text.text=text


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	# 面板改成半透明之后，文字会压在地形和天空上。加一层暗描边保证任何底色下都读得清，
	# 这样才敢把面板压薄 —— 否则只能靠把底衬拍成不透明黑，视野就又被挡住了。
	label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.72))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _button(parent: Control, text: String, tip: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func refresh() -> void:
	if status == null: return
	if report_text and report_revision!=battle.reports_revision:
		report_revision=battle.reports_revision
		var lines: Array=battle.battle_reports.duplicate()
		lines.reverse()
		report_text.text="\n\n".join(lines)
	if resource_status:
		var stock: Dictionary=battle.economy.stock
		resource_status.text="粮食 %d   弹药 %d   零件 %d   燃料 %d"%[stock.food,stock.ammo,stock.parts,stock.fuel]
	var planning=battle.route_planning and not battle.planned_points.is_empty()
	route_confirm.disabled=not planning
	route_undo.disabled=not planning
	route_cancel.disabled=not battle.route_planning
	# 确认按钮直接把断点说清楚，玩家不用点了才知道为什么不能确认。
	var blocked: int=battle.route_segment_ok.find(false)
	route_confirm.text="确认路线" if blocked<0 else "先撤销第 %d 段"%(blocked+1)
	if battle.outcome!="" and not victory_shown: _show_battle_result()
	if roster!=null and _roster_revision!=battle.groups_revision: _rebuild_roster()
	if Time.get_ticks_msec()-_last_status_ms>=200:
		_last_status_ms=Time.get_ticks_msec()
		_update_tablet()
		_update_authority()
		for entry in leader_labels:
			var group: Dictionary=entry.group
			entry.label.text="独立执行命令" if not group.autonomy else "队长 #%d · %s"%[group.leader+1,"待命" if not group.active else "协同 %d 人"%int(group.get("coordinating",0))]
		var counts: Dictionary={"artillery":0}
		for unit in battle.squads:
			if unit.alive and unit.allied:
				counts[unit.kind]=int(counts.get(unit.kind,0))+1
				if unit.kind in battle.INDIRECT: counts.artillery+=1
		if is_instance_valid(kind_filter):
			for i in filter_kinds.size():
				var kind: String=filter_kinds[i]
				kind_filter.set_item_text(i+1,("炮兵群" if kind=="artillery" else battle.SPECS[kind].name)+" · %d"%int(counts.get(kind,0)))
		for entry in _formation_status:
			if entry.get("compact",false):
				var rest:=0
				var heal:=0
				for id in entry.members:
					if battle.squads[id].alive:
						rest+=1 if battle.squads[id].resting else 0
						heal+=1 if battle.squads[id].heal_flash>0 else 0
				entry.label.text="休%d\n治%d"%[rest,heal]
				var org: Dictionary=battle.organizations[entry.org]
				if org.has("leader"): entry.label.text="长#%d\n休%d 治%d"%[org.leader+1,rest,heal]
				entry.label.tooltip_text=battle.members_status(entry.members)
			else: entry.label.text=battle.members_status(entry.members)
	# 用一次 O(selected) 建集合，替代每个分队按钮里反复调 selected.has()：
	# Array.has 是线性查找，而"全选三战区"时 selected 可达数千，
	# 原来的写法等于 12 个按钮 × 每班 8 人 × 数千次比较，是 refresh 里最贵的一段。
	var selected_lookup := {}
	for id in battle.selected: selected_lookup[id]=true
	for i in mini(_team_buttons.size(),battle.task_groups.size()):
		var group: Dictionary=battle.task_groups[i]
		var alive:=0
		for id in group.members:
			if battle.squads[id].alive: alive+=1
		var full:=true
		for id in group.members:
			if battle.squads[id].alive and not selected_lookup.has(id): full=false
		_team_buttons[i].modulate=Color("8cf4ba") if full and alive>0 else Color.WHITE
		_team_buttons[i].text="%s  %d/%d"%[group.name,alive,group.members.size()]
	status.text = "%02d:%02d  |  我军 %d  |  已侦获 %d · 敌总数未知" % [int(battle.elapsed)/60,int(battle.elapsed)%60,battle.allied_initial-battle.losses,battle.visible_contacts.size()]
	credits.text="部署点 %.0f（%.1f/秒）"%[battle.support_points,battle.deployment.income_rate()]
	# 遭遇战：征调菜单按卡组余量实时更新（买空的那种当场禁用）。
	if not _requisition_menus.is_empty() and battle.skirmish:
		for menu in _requisition_menus:
			for i in mini(_requisition_kinds.size(), menu.item_count - 1):
				var rk: String = _requisition_kinds[i]
				var left := int(battle.skirmish_deck.get(rk, 0))
				menu.set_item_text(i + 1, "%s ×%d" % [battle.SPECS[rk].name, left])
				menu.set_item_disabled(i + 1, left <= 0)
	possess_button.disabled=battle.selected.size()!=1
	for i in battle.SUPPORT.size():
		var key: String=battle.SUPPORT.keys()[i]
		var spec: Dictionary=battle.SUPPORT[key]
		var cooldown:=maxf(0,float(battle.support_cooldowns.get(key,0))-battle.elapsed)
		support_menu.set_item_text(i+1,"%s · %d点 · %s"%[spec.name,int(battle.support_cost(key)),"可用" if cooldown<=0 else "%.0f秒"%cooldown])
		support_menu.set_item_disabled(i+1,battle.support_points<battle.support_cost(key) or cooldown>0)
	objective.text = ("胜利点 %d / %d · 敌军 %d" % [int(battle.victory_points), int(battle.VICTORY_THRESHOLD), int(battle.victory_points_foe)]) if battle.skirmish else "唯一胜利目标：连续控制指挥旗 %02d / 30 秒" % int(battle.capture_seconds)
	var hp := 0.0
	var max_hp := 0.0
	var suppression := 0.0
	for id in battle.selected:
		var u: Dictionary = battle.squads[id]
		hp += u.hp
		max_hp += u.max_hp
		suppression += u.suppression
	# selection_scope() 内部要遍历整个选中集合，这里只调一次、两处复用。
	# 注意：battle 是无类型引用，不能用 `:=` 让它去推断返回值类型。
	var scope_name: String = battle.selection_scope()
	selection.text = "%s · 已选 %d    战力 %d%%    压制 %d%%" % [scope_name,battle.selected.size(), int(hp / maxf(1, max_hp) * 100), int(suppression / maxi(1, battle.selected.size()) * 100)]
	# "能选到谁"要在动手前就看得见，而不是选完才发现少了一半。文字没变就不重设，省掉每
	# 200ms 一次的控件重排。
	var scope:="作用域 %s · 全选只圈本战区，框选跨区按住 Alt"%battle.SECTOR_NAMES[battle.active_sector]
	if scope_name=="跨战区编组": scope="作用域 跨战区编组 · 来自三军全选或 Alt 框选"
	if scope!=_scope_text:
		_scope_text=scope
		scope_label.text=scope
	_refresh_posture()
	var states := {}
	var holding := 0
	for id in battle.selected:
		var unit: Dictionary=battle.squads[id]
		states[unit.state]=int(states.get(unit.state,0))+1
		if unit.hold: holding+=1
	var state_text := ""
	for state in states: state_text += "%s %d  " % [state,states[state]]
	if battle.selected.size()==1:
		var unit: Dictionary=battle.squads[battle.selected[0]]
		selection.text += ("  |  %d连 · 配属装甲" % [unit.company+1]) if unit.kind=="tank" else ("  |  %d连 %d排 %d班 · %s" % [unit.company+1,unit.platoon+1,(unit.org%3)+1,battle.SPECS[unit.kind].name])
	selection.text += _selection_authority()
	orders.text = battle.notice+" · "+state_text
	orders.tooltip_text=orders.text
	if mission!=null:
		if battle.skirmish:
			mission.text="遭遇战 · 部署点 %.0f（%.1f/秒）｜买兵：指挥面板 → 基地征调｜胜利：占区产胜利点，先到 %d 胜"%[battle.support_points,battle.deployment.income_rate(),int(battle.VICTORY_THRESHOLD)]
		else:
			mission.text=["建议① 兵种筛选组建炮兵群 → 无人机侦察 → 远程压制", "建议② 清除南桥守军 → 步兵占领30秒 → 建立休整点", "建议③ 南桥休整与补给 → 火力协同夺取指挥旗"][battle.mission_stage]+"\n部署点 %.0f · %s"%[battle.support_points,battle.notice]
	guard_button.text="警戒中 ✓" if holding>0 and holding==battle.selected.size() else "警戒"
	guard_button.modulate=Color("8cf4ba") if holding>0 else Color.WHITE
	mode_button.select(0 if battle.order_mode=="move" else 1)
	pause_button.text = "继续" if battle.paused else "暂停"
	result.text = battle.outcome if battle.outcome != "" else "战术暂停" if battle.paused else ""
	for i in _company_buttons.size():
		_company_buttons[i].text="%s%d连"%[battle.SECTOR_NAMES[battle.active_sector],i+1]
		var count := 0
		for id in battle.selected:
			if battle.squads[id].company == i and battle.squads[id].get("sector",0)==battle.active_sector: count += 1
		_company_buttons[i].modulate = Color("91e5b6") if count > 0 else Color.WHITE


func _build_map_image() -> void:
	var image := Image.create(240, 180, false, Image.FORMAT_RGB8)
	for y in 180:
		for x in 240:
			var wx: float = (float(x) / 240 - 0.5) * battle.WORLD_X
			var wz: float = (float(y) / 180 - 0.5) * battle.WORLD_Z
			var height: float = battle._terrain_height(wx, wz)
			var color := Color("54674b").lerp(Color("b4b9a2"), clampf(height / 800, 0, 1))
			if absf(wx - battle._river_x(wz)) < battle._river_width(wz) or battle._tributary_water(wx, wz): color = Color("498393")
			for z in battle.BRIDGES:
				if absf(wz - z) < battle.RIVER_DECK_HALF_Z: color = Color("bbb9a6")
			image.set_pixel(x, y, color)
	_map_image = ImageTexture.create_from_image(image)


func _map_point(p: Vector3) -> Vector2:
	return minimap.position + Vector2(p.x / battle.WORLD_X + 0.5, p.z / battle.WORLD_Z + 0.5) * minimap.size


func _draw() -> void:
	if battle == null: return
	minimap = Rect2(size.x - 217, size.y - 278, 204, 156)
	draw_rect(Rect2(minimap.position - Vector2(7, 7), minimap.size + Vector2(14, 26)), Color(0.06, 0.09, 0.08, 0.96))
	if _map_image != null: draw_texture_rect(_map_image, minimap, false)
	draw_rect(minimap, Color("879b8d"), false, 1)
	var camera := get_viewport().get_camera_3d()
	var font := ThemeDB.fallback_font
	if battle.route_planning:
		var previous:=Vector2.ZERO
		var valid:=false
		for point in battle.route_preview:
			if camera.is_position_behind(point):
				valid=false
				continue
			var screen:=camera.unproject_position(point+Vector3.UP*6)
			if valid: draw_line(previous,screen,Color("f5d96b"),2,true)
			previous=screen
			valid=true
		for i in battle.planned_points.size():
			var point: Vector3=battle.planned_points[i]
			var broken: bool=i<battle.route_segment_ok.size() and not battle.route_segment_ok[i]
			var tint:=Color("ff6b5a") if broken else Color("f5d96b")
			draw_circle(_map_point(point),4,tint)
			if not camera.is_position_behind(point):
				var screen:=camera.unproject_position(point+Vector3.UP*8)
				draw_circle(screen,7,tint,false,2)
				draw_string(font,screen+Vector2(10,-10),str(i+1),HORIZONTAL_ALIGNMENT_LEFT,-1,18)
	if range_visible and battle.support_target_mode=="": _draw_ranges(camera)
	if range_visible: _draw_support_preview(camera)
	minimap_batch.begin(battle.squads.size())
	for id in battle.squads.size():
		var u: Dictionary = battle.squads[id]
		if not u.alive or not battle.is_visible_to_player(u): continue
		var color := Color("65d7e6") if u.allied else Color("f68c77")
		minimap_batch.rect(_map_point(u.node.position),Vector2.ONE*(5 if battle._selection_lookup.has(id) else 3),color)
		if camera.is_position_behind(u.node.position): continue
		var p := camera.unproject_position(u.node.position + Vector3.UP * 22)
		if p.x < 20 or p.x > size.x - 20 or p.y < 50 or p.y > size.y - 112: continue
		if battle.selected.size()<=12 and battle._selection_lookup.has(id):
			if u.waypoint < u.path.size():
				var previous := p
				for index in range(u.waypoint, u.path.size(), 4):
					var target: Vector3 = u.path[index]
					if camera.is_position_behind(target): break
					var point := camera.unproject_position(target + Vector3.UP * 4)
					draw_line(previous, point, Color(0.5, 0.94, 0.7, 0.35), 1.0, true)
					previous = point
	minimap_batch.draw_to(self)
	for o in battle.objectives:
		var point := _map_point(o.pos)
		draw_rect(Rect2(point - Vector2(4, 4), Vector2(8, 8)), Color("8af3b2") if o.owner else Color("ffcc72"))
	var camera_point := _map_point(camera.position)
	draw_circle(camera_point, 7, Color.WHITE, false, 1.0)
	draw_string(font, minimap.position + Vector2(0, 171), "%.1f × %.1f 千米"%[battle.WORLD_X/1000,battle.WORLD_Z/1000], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("d0ded5"))
	if battle.dragging:
		var rect := Rect2(battle._drag_start, battle.drag_end - battle._drag_start).abs()
		draw_rect(rect, Color(0.3, 0.9, 0.65, 0.10))
		draw_rect(rect, Color("8cf4ba"), false, 1.0)


func _input(event: InputEvent) -> void:
	if battle.possession!=null and battle.possession.active: return
	if victory_shown: return
	if battle.ui_modal:
		if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
			close_tablet()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed and minimap.has_point(event.position):
		var uv: Vector2 = (event.position - minimap.position) / minimap.size
		var p := Vector3((uv.x - 0.5) * battle.WORLD_X, 0, (uv.y - 0.5) * battle.WORLD_Z)
		p.y = battle.surface_height(p.x, p.z)
		if battle.route_planning:
			if event.button_index==MOUSE_BUTTON_LEFT: battle.add_route_point(p)
			elif event.button_index==MOUSE_BUTTON_RIGHT: battle.commit_route_plan()
			get_viewport().set_input_as_handled()
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			if battle.support_target_mode!="":
				battle.execute_support(p)
				get_viewport().set_input_as_handled()
				return
			var camera := get_viewport().get_camera_3d()
			camera.position = p + Vector3(-600, 900, 800)
			camera.look_at(p)
			camera._clamp_position()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			battle.issue_order(p, event.shift_pressed,-1,-1,true)
		get_viewport().set_input_as_handled()


func _show_briefing() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "河谷夺旗战 · 作战简报"
	dialog.dialog_text = "双方各1266个单位：1200名步兵、66件装备，分布于北、中、南三个战区。\n12处据点：粮食恢复、弹药补充、零件维修、燃料补给；控制军事基地后可用库存征调装备。争夺期间停止产出。\n\n胜利：步兵在指挥旗165米圈内，清除争夺守军后连续控制30秒。中断会重新计时；击溃守军不会提前结束。\n\n默认推进并还击：保持指定目标，受袭时短暂停步反击再继续。姿态自动调整。炮兵停车展开后射击。右键敌人则前往射击位置。\n\n左侧预置迫击炮、重迫击炮、精确射手和医疗分队；兵种菜单显示数量。Shift/Ctrl或多选开关组合编组。本战区全军按钮与 Ctrl+A 选择当前战区含车辆在内的所有我军，三军全选才跨区。\n每个编组、排和班均可独立休整或恢复，不受当前全军选择影响。休整、治疗、行军和伤员数持续更新。\n\n航空与工事：选支援后，移动鼠标查看作用圈和十字落点，左键确认。已确认位置保留标记，右下角战术范围开关控制这些显示。\n\n医疗兵治疗150米内脱离伤害的伤员：交战中3秒、休整时5秒即可被救，重伤的 AI 代理部队会自行退向后侧掩体且途中继续射击，阵亡不可复活。南桥提供休整补给，观察哨提供炮兵观察。\n\n视野按兵种分档：侦察车 1800 米、指挥与通信车 1400 米、狙击手 1300 米、机枪 1000 米、普通步兵 900 米、坦克 800 米，炮兵只观察 500 米；站得高看得远，树林里的和卧倒的敌人更难被发现。不在场的战区会自动派一个团前出 400 米警戒，玩家也可用\"派侦察组\"手动派出。\n\nWASD平移、QE升降、中键环视、滚轮缩放、P键暂停，接管步兵时空格跳跃、C蹲伏、R换弹。飞机鼠标只瞄准，A/D转向、W/S油门、Q/E升降，自动保持安全高度。平板隔离镜头输入。\n本关参考现代合成部队分工进行缩编，不对应某国真实完整编制。"
	dialog.dialog_text+="\n\n指挥层级：不在场的战区由司令部代理指挥，按集团军（战区）→师（连）→团（排）逐级授权，班与兵仍由班长自行展开。司令部每 8 秒定主攻与助攻方向，师每 5 秒分派目标，团每 3.5 秒决定突击、推进、火力、警戒或后撤休整；打残的团自行后撤休整，预备队（第 6 师，固守时含第 5 师）在战线告急时投入。命令经逐级下达，最长约 10 秒才传导到班，这段时间内没动不是卡顿。玩家一下令，该团即归玩家指挥，20 秒无新命令自动交还；选中而不命令不算接管。左上\"战区态势\"面板可看每个战区在做什么，并能指定条令（指定后不再自动切换）。"
	dialog.dialog_text+="\n\n各班按独立阵位展开，班长协调快慢、阵亡后由存活队员接替。桥梁等狭窄地带缩成纵列，过桥后恢复阵位。占点只派一个突击班进入，其余外围警戒。东侧纵深司令部由预备排守卫。\n右侧战报记录命令、据点争夺与得失、队长接替及每5秒交战汇总，可滚动查阅或收起；带\"司令部\"前缀的是 AI 代理下达的命令。"
	dialog.dialog_text+="\n\n通行规则：主河只有 7 座桥能通过，桥面是唯一允许徒步穿越主河的地点；东、西两侧各有一条支流，每条 4 处桥渡口，其余河段一律过不去。建筑、雷区与已完工事会封住周边，桥墩本身不阻挡桥面。地图边缘山体与坡度超过 1.5 的陡岸不可攀登。布雷、炸毁建筑或修筑工事都会即时改道。\n路线规划：左键连续落点、右键或回车确认、退格撤销上一个路标、Esc 取消。某一段走不通时其余路标仍然保留，提示会指出第几段、卡在哪种阻挡、距起点多少米；只需撤销那一个路标重落，不必从头再来。"
	dialog.min_size = Vector2i(700, 600)
	add_child(dialog)
	dialog.confirmed.connect(func(): dialog.queue_free())
	dialog.canceled.connect(func(): dialog.queue_free())
	dialog.popup_centered()


func _select_roster_squad(company: int,platoon: int,squad_index: int) -> void:
	if not _additive(): battle.selected.clear()
	for id in battle.organization_members(company,platoon,squad_index):
		if not battle.selected.has(id): battle.selected.append(id)
	battle._refresh_selection()


func _additive() -> bool:
	return Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL) or (is_instance_valid(multi_select) and multi_select.button_pressed)


func _draw_ranges(camera: Camera3D) -> void:
	var shown: Dictionary={}
	for id in battle.selected:
		var u: Dictionary=battle.squads[id]
		if battle.selected.size()>12: break
		if shown.has(u.kind) or not u.alive: continue
		shown[u.kind]=true
		var radius: float=150 if u.kind=="medic" else battle.weapon_range(u)
		if radius<=0: continue
		_draw_world_circle(camera,u.node.position,radius,Color(0.4,0.9,0.8,0.55))
		if u.kind in battle.INDIRECT: _draw_world_circle(camera,u.node.position,70,Color(1,0.5,0.25,0.6))
		if not camera.is_position_behind(u.node.position):
			var at:=camera.unproject_position(u.node.position+Vector3.UP*32)
			var count:=0
			for member in battle.selected:
				if battle.squads[member].kind==u.kind: count+=1
			draw_string(ThemeDB.fallback_font,at,"%s %d米 · 已选%d%s"%[battle.SPECS[u.kind].name,int(radius),count,"（代表圈）" if count>1 else ""],HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("a6ffe0"))
	for objective in battle.objectives:
		_draw_world_circle(camera,objective.pos,165,Color(0.3,0.8,1,0.45) if objective.owner else Color(1,0.75,0.3,0.55))


func _draw_world_circle(camera: Camera3D,center: Vector3,radius: float,color: Color) -> void:
	var previous:=Vector2.ZERO
	var valid:=false
	for i in 65:
		var angle:=float(i)*TAU/64
		var point:=center+Vector3(cos(angle)*radius,0,sin(angle)*radius)
		point.y=battle.surface_height(point.x,point.z)+4
		if camera.is_position_behind(point):
			valid=false
			continue
		var screen:=camera.unproject_position(point)
		if valid and screen.distance_to(previous)<size.x: draw_line(previous,screen,color,1.5,true)
		previous=screen
		valid=true


func _formation_controls(parent: Control,members: Array) -> void:
	var label:=_label(battle.members_status(members),12)
	parent.add_child(label)
	_formation_status.append({"label":label,"members":members})
	var row:=HBoxContainer.new()
	parent.add_child(row)
	_button(row,"休整","仅命令此编制休整",func():battle.order_members(members,true))
	_button(row,"恢复","仅结束此编制休整，恢复警戒",func():battle.order_members(members,false))


func _draw_tablet_map() -> void:
	if _map_image==null: return
	var rect:=Rect2(0,0,410,330)
	tablet_map.draw_texture_rect(_map_image,rect,false)
	for unit in battle.squads:
		if not unit.alive or not battle.is_visible_to_player(unit): continue
		var uv:=Vector2(unit.node.position.x/battle.WORLD_X+0.5,unit.node.position.z/battle.WORLD_Z+0.5)
		tablet_map.draw_circle(uv*rect.size,2,Color("79e6ea") if unit.allied else Color("ff8c76"))
	for point in battle.objectives:
		var uv:=Vector2(point.pos.x/battle.WORLD_X+0.5,point.pos.z/battle.WORLD_Z+0.5)
		tablet_map.draw_circle(uv*rect.size,6,Color("f4d682"),false,2)
	tablet_map.draw_string(ThemeDB.fallback_font,Vector2(0,360),"河谷战区   %.1f × %.1f 千米"%[battle.WORLD_X/1000,battle.WORLD_Z/1000],HORIZONTAL_ALIGNMENT_LEFT,-1,18)
	tablet_map.draw_string(ThemeDB.fallback_font,Vector2(0,390),"青：我军    红：守军    金：据点",HORIZONTAL_ALIGNMENT_LEFT,-1,16)
	tablet_map.draw_string(ThemeDB.fallback_font,Vector2(0,425),"指挥旗连续控制：%02d / 30 秒"%battle.capture_seconds,HORIZONTAL_ALIGNMENT_LEFT,-1,18)


func _draw_support_preview(camera: Camera3D) -> void:
	var markers: Array=battle.support_markers.duplicate()
	if battle.support_target_mode!="" and battle.support_hover!=null:
		markers.append({"kind":battle.support_target_mode,"target":battle.support_hover})
	for marker in markers:
		var color:=Color(1,0.73,0.25,0.85)
		var radius: float=battle.support_radius(marker.kind)
		var impacts: Array=battle.support_impacts(marker.kind,marker.target)
		for impact in impacts:
			_draw_world_circle(camera,impact,radius,color)
			if not camera.is_position_behind(impact):
				var p:=camera.unproject_position(impact)
				draw_line(p-Vector2(8,0),p+Vector2(8,0),color,2)
				draw_line(p-Vector2(0,8),p+Vector2(0,8),color,2)
		if not camera.is_position_behind(marker.target):
			var p:=camera.unproject_position(marker.target)+Vector2(14,-24)
			draw_string(ThemeDB.fallback_font,p,"%s · 半径%d米 · 落点%d"%[battle.SUPPORT[marker.kind].name,int(radius),impacts.size()],HORIZONTAL_ALIGNMENT_LEFT,-1,18,color)


func _show_battle_result() -> void:
	victory_shown=true
	battle.ui_modal=true
	if tablet_tween: tablet_tween.kill()
	tablet.hide()
	tablet_shade.hide()
	victory_layer=ColorRect.new()
	victory_layer.name="BattleResult"
	victory_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	victory_layer.color=Color(0.02,0.04,0.035,0.82)
	victory_layer.mouse_filter=Control.MOUSE_FILTER_STOP
	add_child(victory_layer)
	var center:=CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	victory_layer.add_child(center)
	var box:=VBoxContainer.new()
	box.custom_minimum_size=Vector2(760,300)
	box.add_theme_constant_override("separation",24)
	center.add_child(box)
	var title:=_label("作 战 胜 利" if battle.capture_seconds>=30 else "作 战 结 束",58)
	title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	title.modulate=Color("e7d58a")
	box.add_child(title)
	var reason:=_label(battle.outcome+"\n用时 %02d:%02d    我军损失 %d    敌军损失 %d"%[int(battle.elapsed)/60,int(battle.elapsed)%60,battle.losses,battle.kills],24)
	reason.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(reason)
	var buttons:=HBoxContainer.new()
	buttons.alignment=BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation",24)
	box.add_child(buttons)
	_button(buttons,"重新作战","开始新战局",func():get_tree().reload_current_scene())
	_button(buttons,"返回主菜单","返回主菜单",func():get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn"))
	victory_layer.modulate.a=0
	var tween:=create_tween()
	tween.tween_property(victory_layer,"modulate:a",1.0,0.65)
	tween.tween_property(title,"modulate",Color.WHITE,0.6)
