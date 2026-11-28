extends Control
## 《铁血指挥官》主菜单
##
## 设计取向：安静、克制。整屏由实拍摄影背景承担画面，UI 只做细线、留白与
## 低饱和文字，不使用霓虹发光、重边框、漂浮粒子等装饰。
## 左侧为主导航，右上为指挥官身份，右侧竖排箴言，右下为战役入口卡片。

const LEFT_MARGIN := 88.0
const MENU_TOP := 250.0
const MENU_ITEM_H := 70.0
const MENU_WIDTH := 500.0
const MENU_ITEM_MIN_H := 46.0
const MENU_TOP_MIN := 196.0     # 标题区（含箴言口号）底部约在 y=190，菜单不得高过这里
const QUOTE_H := 84.0           # 左下三行箴言的高度
const QUOTE_GAP := 24.0         # 菜单与箴言的间距
const FOOTER_RESERVE := 56.0    # 底部留给版本标识的安全区

const COL_TEXT := Color(0.968, 0.960, 0.945)
const COL_TEXT_SUB := Color(0.760, 0.745, 0.715, 0.86)
const COL_TEXT_DIM := Color(0.640, 0.628, 0.600, 0.80)
const COL_ACCENT := Color(0.902, 0.843, 0.678)

const UNIT_META := {
	"infantry_rifle": "步枪班",
	"infantry_mg": "机枪组",
	"infantry_mortar": "迫击炮组",
	"infantry_at": "反坦克组",
	"engineer": "工兵班",
	"light_tank": "轻型坦克",
	"medium_tank": "中型坦克",
	"heavy_tank": "重型坦克",
	"apc": "装甲人员输送车",
	"recon_car": "轮式侦察车",
	"howitzer": "自行榴弹炮",
	"supply_truck": "补给车",
}
const WEATHERS := [
	["clear", "☀ 晴朗"],
	["rain", "🌧 雨天（视野-2 移速-20%）"],
	["fog", "🌫 浓雾（视野减半）"],
	["night", "🌙 夜间（视野-4）"],
]

var _bg_tex: Texture2D
var _custom_panel: Panel
var _hq_dialog: Panel
var _steppers := {}
var _weather_opt: OptionButton
var _fog_cb: CheckBox
var _random_map_cb: CheckBox
var _settings_dialog: SettingsDialog
var _help_dialog: HelpDialog
var _save_dialog: SaveLoadDialog

var _menu_items: Array = []      # [{button, icon, title, chevron, sub}] 用于选中态切换与重排
var _selected := 0
var _menu_dock: Control
var _seps: Array = []
var _quote_box: Control
var _item_h := MENU_ITEM_H


func _ready() -> void:
	theme = UITheme.get_theme()
	set_anchors_preset(PRESET_FULL_RECT)
	_bg_tex = UITheme.load_ui_tex("bg.png")
	_build_scrim()
	_build_title()
	_build_menu()
	_build_top_right()
	_build_right_motto()
	_build_bottom_quote()
	_build_campaign_card()
	_build_footer()
	_build_custom_panel()
	_build_hq_dialog()
	_set_selected(0)
	_relayout()
	resized.connect(_relayout)
	_prewarm_battlefield()


## 左列（标题 → 菜单 → 箴言）按窗口实际高度自适应排布。
## 旧版把 MENU_TOP=250、70px 行高和箴言的贴底位置全写死：11 项菜单需要
## 250+11×70=1020px，再算上箴言至少要 ~1110px，比 1080p 还高——所以窗口只要
## 不到 1080 高（甚至 1080 无边框时），"设置/退出游戏"就会压到箴言文字上。
## 现在的取舍顺序：行高在 46–70px 内均分并保留箴言 → 放不下先隐藏箴言
## （它是装饰性文案，菜单才是主导航）→ 极矮窗口连 46px 都放不下时才压缩行高，
## 任何窗口尺寸下菜单本身都不越界、不与箴言重叠。
func _relayout() -> void:
	# 本控件是 FULL_RECT 锚定，size 即逻辑视口高度（canvas_items 拉伸下的基准坐标）。
	var vh := maxf(size.y, 480.0)
	var n := _menu_items.size()

	# 1) 菜单顶部：默认 250，窗口变矮先向上长（标题区底部约 190）。
	var top := clampf(vh * 0.23, MENU_TOP_MIN, MENU_TOP)
	# 2) 第一选择：箴言贴底保留，菜单行高在剩余空间里均分（46–70px）。
	var quote_bottom := vh - 12.0
	var item_h := clampf((quote_bottom - QUOTE_GAP - QUOTE_H - top) / float(n),
			MENU_ITEM_MIN_H, MENU_ITEM_H)
	var menu_bottom := top + item_h * n
	var quote_top := menu_bottom + QUOTE_GAP
	var show_quote := quote_top + QUOTE_H <= quote_bottom
	if not show_quote:
		# 3) 第二选择：隐藏箴言，行高下限仍是 46。
		item_h = clampf((vh - FOOTER_RESERVE - top) / float(n), MENU_ITEM_MIN_H, MENU_ITEM_H)
		menu_bottom = top + item_h * n
		quote_top = menu_bottom + QUOTE_GAP
		if menu_bottom > vh - FOOTER_RESERVE:
			# 4) 第三选择：极矮窗口连 46px 都放不下——均分可用高度，保菜单完整。
			item_h = (vh - FOOTER_RESERVE - top) / float(n)
			menu_bottom = top + item_h * n

	_menu_dock.offset_top = top
	_menu_dock.custom_minimum_size = Vector2(MENU_WIDTH, item_h * n)
	# 5) 行内排版随行高分档（按中文字号实测行高：25px≈30、14px≈17）：
	#    ≥58 全尺寸两行（原 70px 版式）；44–58 缩字号两行；<44 只留主标题单行。
	var title_fs := 25
	var sub_fs := 14
	var title_dy := -22.0
	var sub_dy := 10.0
	var compact := item_h < 44.0
	if not compact and item_h < 58.0:
		title_fs = 21
		sub_fs = 12
		title_dy = -20.0
		sub_dy = 5.0
	elif compact:
		title_fs = 22
		title_dy = -13.0
	var icon_px := clampi(int(item_h) - 12, 24, 42)
	for i in n:
		var it: Dictionary = _menu_items[i]
		var btn: Button = it["button"]
		btn.position = Vector2(0, i * item_h)
		btn.size = Vector2(MENU_WIDTH, item_h)
		var icon: Control = it["icon"]
		icon.custom_minimum_size = Vector2(icon_px, icon_px)
		icon.size = Vector2(icon_px, icon_px)
		icon.position = Vector2(20, (item_h - icon_px) * 0.5)
		var title: Label = it["title"]
		title.add_theme_font_size_override("font_size", title_fs)
		title.position = Vector2(82, item_h * 0.5 + title_dy)
		var sub: Label = it["sub"]
		if sub != null:
			sub.visible = not compact
			if not compact:
				sub.add_theme_font_size_override("font_size", sub_fs)
				sub.position = Vector2(82, item_h * 0.5 + sub_dy)
		it["chevron"].position = Vector2(MENU_WIDTH - 44, item_h * 0.5 - 13)
	for j in _seps.size():
		var sep: ColorRect = _seps[j]
		sep.position = Vector2(0, (j + 1) * item_h - 1)
	_item_h = item_h

	_quote_box.position = Vector2(LEFT_MARGIN, quote_top)
	_quote_box.size = Vector2(MENU_WIDTH, QUOTE_H)
	_quote_box.visible = show_quote


## 在玩家还停留在主菜单的"空闲期"后台预热大战场 **资源**（线程加载，不阻塞主菜单）。
##
## 注意：这里只加载、不实例化。旧版在主菜单里 add_child 一个预热实例来"提前编译着色器"，
## 但该场景 _ready() 是一次 13 秒量级的主线程同步构建（实测 add_child_ready_ms=13718），
## 结果是刚进主菜单就被冻住十几秒；而这个实例随即被释放，玩家点"开始游戏"时还得从头再算。
## 现在构建交由 Loading.enter_scene_and_wait() 触发的分帧流程，只做一次。
func _prewarm_battlefield() -> void:
	if not get_node_or_null("/root/Loading"):
		return
	Loading.prewarm_scene("res://scenes/demo/grand_battlefield_3d.tscn")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode != KEY_ESCAPE:
			return
		if _hq_dialog != null and _hq_dialog.visible:
			_hq_dialog.visible = false
			get_viewport().set_input_as_handled()
		elif _custom_panel != null and _custom_panel.visible:
			_custom_panel.visible = false
			get_viewport().set_input_as_handled()
		elif _settings_dialog != null and _settings_dialog.visible:
			_settings_dialog.visible = false
			get_viewport().set_input_as_handled()
		elif _help_dialog != null and _help_dialog.visible:
			_help_dialog.visible = false
			get_viewport().set_input_as_handled()
		elif _save_dialog != null and _save_dialog.visible:
			_save_dialog.visible = false
			get_viewport().set_input_as_handled()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	if _bg_tex != null:
		draw_texture_rect(_bg_tex, rect, false)
	else:
		draw_rect(rect, Color(0.06, 0.06, 0.07))


## 左侧压暗：背景左half本是暗色舱内，这里再叠一层极淡的渐变，
## 保证不同背景图上菜单文字都稳定可读（幅度很小，肉眼几乎看不出）。
func _build_scrim() -> void:
	var grad := Gradient.new()
	grad.set_color(0, Color(0.03, 0.03, 0.035, 0.50))
	grad.set_color(1, Color(0.03, 0.03, 0.035, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 256
	gt.height = 4
	gt.fill_from = Vector2(0.0, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)

	var scrim := TextureRect.new()
	scrim.texture = gt
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.set_anchors_preset(PRESET_LEFT_WIDE)
	scrim.offset_right = 980
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)

	# 底栏再压一点，托住右下角的战役卡片
	var bgrad := Gradient.new()
	bgrad.set_color(0, Color(0.03, 0.03, 0.035, 0.0))
	bgrad.set_color(1, Color(0.03, 0.03, 0.035, 0.42))
	var bgt := GradientTexture2D.new()
	bgt.gradient = bgrad
	bgt.width = 4
	bgt.height = 256
	bgt.fill_from = Vector2(0.5, 0.0)
	bgt.fill_to = Vector2(0.5, 1.0)
	var bscrim := TextureRect.new()
	bscrim.texture = bgt
	bscrim.stretch_mode = TextureRect.STRETCH_SCALE
	bscrim.set_anchors_preset(PRESET_BOTTOM_WIDE)
	bscrim.offset_top = -240
	bscrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bscrim)


# ==================== 左侧：标题 ====================

func _build_title() -> void:
	var box := Control.new()
	box.offset_left = LEFT_MARGIN
	box.offset_top = 56
	add_child(box)

	var title := TextureRect.new()
	title.texture = UITheme.load_ui_tex("title_iron_commander.png")
	title.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	title.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	title.custom_minimum_size = Vector2(432, 99)
	title.size = Vector2(432, 99)
	box.add_child(title)

	# 英文副题用空格撑开字距，模拟排版里的 letter-spacing
	var sub := _label("I R O N   C O M M A N D E R", 13, Color(0.898, 0.878, 0.843, 0.72))
	sub.position = Vector2(6, 108)
	box.add_child(sub)

	var rule := ColorRect.new()
	rule.color = Color(0.92, 0.88, 0.80, 0.26)
	rule.position = Vector2(6, 142)
	rule.size = Vector2(300, 1)
	box.add_child(rule)

	var slogan := _label("战场从不等待犹豫，唯有判断创造可能。", 16, Color(0.912, 0.898, 0.872, 0.90))
	slogan.position = Vector2(6, 156)
	box.add_child(slogan)


# ==================== 左侧：主导航 ====================

func _menu_entries() -> Array:
	return [
		["mi_skirmish.png", "开始游戏", "河谷攻坚战", _goto_bridgehead_demo],
		["mi_skirmish.png", "遭遇战", "断箭式：组卡出击，部署点购兵，抢占据点", func(): GameManager.goto_army_builder()],
		["mi_campaign.png", "战役模式", "从一名基层指挥官，走向更大的战场", _goto_campaign],
		["mi_skirmish.png", "独立战斗", "自选兵力，快速开战", func(): _custom_panel.show()],
		["mi_skirmish.png", "多人模式", "合作 / 对抗 / 观战 / 天梯", _goto_multiplayer],
		["mi_history.png", "历史战役", "重温改变世界的战役", _goto_historical],
		["mi_random.png", "随机战斗", "每一次都是新的战场", _goto_random],
		["mi_hazard.png", "沙盒模式", "自由指挥，无限可能", _goto_sandbox],
		["mi_hq.png", "指挥部", "管理部队与指挥官", _open_hq_dialog],
		["mi_settings.png", "设置", "画面 / 音效 / 其他", _open_settings],
		["mi_exit.png", "退出游戏", "", func(): get_tree().quit()],
	]


func _build_menu() -> void:
	var dock := Control.new()
	dock.offset_left = LEFT_MARGIN
	dock.offset_top = MENU_TOP
	dock.custom_minimum_size = Vector2(MENU_WIDTH, MENU_ITEM_H * _menu_entries().size())
	add_child(dock)
	_menu_dock = dock

	var entries := _menu_entries()
	for i in entries.size():
		var e: Array = entries[i]
		var y := i * MENU_ITEM_H

		var btn := Button.new()
		if i == 0: btn.name = "StartGame"
		btn.tooltip_text = String(e[1])
		btn.flat = false
		btn.focus_mode = Control.FOCUS_NONE
		btn.position = Vector2(0, y)
		btn.size = Vector2(MENU_WIDTH, MENU_ITEM_H)
		btn.add_theme_stylebox_override("normal", _item_sb(false))
		btn.add_theme_stylebox_override("hover", _item_sb(false, true))
		btn.add_theme_stylebox_override("pressed", _item_sb(true))
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		btn.pressed.connect(e[3])
		btn.mouse_entered.connect(_set_selected.bind(i))
		dock.add_child(btn)

		var icon := _icon_with_shadow(String(e[0]), 42)
		icon.position = Vector2(20, (MENU_ITEM_H - 42) * 0.5)
		icon.size = Vector2(42, 42)
		btn.add_child(icon)

		var title := _label(String(e[1]), 25, COL_TEXT)
		title.position = Vector2(82, 13)
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(title)

		var sub_text := String(e[2])
		var sub: Label = null
		if sub_text != "":
			sub = _label(sub_text, 14, COL_TEXT_SUB)
			sub.position = Vector2(82, 45)
			sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
			btn.add_child(sub)

		var chevron := _label("›", 26, COL_ACCENT)
		chevron.position = Vector2(MENU_WIDTH - 44, 22)
		chevron.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chevron.visible = false
		btn.add_child(chevron)

		# 分隔细线（最后一项之后不加）
		var sep: ColorRect = null
		if i < entries.size() - 1:
			sep = ColorRect.new()
			sep.color = Color(0.90, 0.88, 0.84, 0.10)
			sep.position = Vector2(0, y + MENU_ITEM_H - 1)
			sep.size = Vector2(MENU_WIDTH, 1)
			sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
			dock.add_child(sep)
			_seps.append(sep)

		_menu_items.append({"button": btn, "icon": icon, "title": title, "chevron": chevron, "sub": sub})


func _item_sb(selected: bool, hover := false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(3)
	if selected:
		sb.bg_color = Color(0.88, 0.80, 0.62, 0.13)
		sb.border_width_left = 2
		sb.border_color = Color(0.92, 0.85, 0.68, 0.80)
	elif hover:
		sb.bg_color = Color(1.0, 1.0, 1.0, 0.045)
	else:
		sb.bg_color = Color(0, 0, 0, 0)
	return sb


func _set_selected(idx: int) -> void:
	if idx < 0 or idx >= _menu_items.size():
		return
	_selected = idx
	for i in _menu_items.size():
		var it: Dictionary = _menu_items[i]
		var on := i == idx
		var btn: Button = it["button"]
		btn.add_theme_stylebox_override("normal", _item_sb(on))
		it["chevron"].visible = on
		if it["sub"] != null:
			it["sub"].modulate = Color(1, 1, 1, 1.0 if on else 0.82)


# ==================== 右上：指挥官身份与快捷入口 ====================

func _build_top_right() -> void:
	var gm: Node = get_node("/root/GameManager")
	var rank_name: String = gm.rank_name()

	var row := HBoxContainer.new()
	row.set_anchors_preset(PRESET_TOP_RIGHT)
	row.offset_left = -560
	row.offset_right = -LEFT_MARGIN
	row.offset_top = 46
	row.add_theme_constant_override("separation", 18)
	row.alignment = BoxContainer.ALIGNMENT_END
	add_child(row)

	# 头像（细边框，不用发光）
	var portrait := Panel.new()
	portrait.custom_minimum_size = Vector2(56, 56)
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.05, 0.05, 0.06, 0.55)
	psb.border_color = Color(0.92, 0.90, 0.85, 0.42)
	psb.set_border_width_all(1)
	portrait.add_theme_stylebox_override("panel", psb)
	row.add_child(portrait)

	var avatar := TextureRect.new()
	avatar.texture = UITheme.load_ui_tex("avatar_commander.png")
	avatar.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	avatar.offset_left = 2
	avatar.offset_top = 2
	avatar.offset_right = -2
	avatar.offset_bottom = -2
	avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.add_child(avatar)

	var meta := VBoxContainer.new()
	meta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meta.add_theme_constant_override("separation", 3)
	row.add_child(meta)

	meta.add_child(_label("指挥官_001", 17, COL_TEXT))
	meta.add_child(_label("%s  Lv.%d" % [rank_name, int(gm.rank)], 12, COL_TEXT_DIM))

	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(96, 3)
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = _rank_progress(gm)
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(1, 1, 1, 0.16)
	bar.add_theme_stylebox_override("background", bg_sb)
	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = Color(0.90, 0.86, 0.76, 0.85)
	bar.add_theme_stylebox_override("fill", fill_sb)
	meta.add_child(bar)

	# 快捷入口：通讯 / 设置 / 名册
	for spec in [["mi_mail.png", "战报通讯", func(): _open_handbook()],
			["mi_settings.png", "快速设置", _open_settings],
			["mi_people.png", "军官名册", _open_save_dialog]]:
		row.add_child(_top_icon_button(String(spec[0]), String(spec[1]), spec[2]))


func _rank_progress(gm: Node) -> float:
	var cur: int = int(gm.reputation)
	var nxt: int = int(gm.next_rank_reputation())
	if nxt <= 0:
		return 1.0
	return clampf(float(cur) / float(nxt), 0.0, 1.0)


func _top_icon_button(icon_name: String, tip: String, cb: Callable) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(40, 40)
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.tooltip_text = tip
	btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	var hov := StyleBoxFlat.new()
	hov.bg_color = Color(1, 1, 1, 0.08)
	hov.set_corner_radius_all(3)
	btn.add_theme_stylebox_override("hover", hov)
	btn.add_theme_stylebox_override("pressed", hov)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.pressed.connect(cb)

	btn.add_child(_icon_with_shadow(icon_name, 24))
	return btn


## 细线图标在明亮天空上会糊掉，因此在底下垫一层向右下偏移的深色描影。
## 这是把浅色线稿压在照片上的通用做法，比加发光克制得多。
func _icon_with_shadow(icon_name: String, px: int) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(px, px)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex := UITheme.load_ui_tex(icon_name)
	for i in 2:
		var t := TextureRect.new()
		t.texture = tex
		t.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		if i == 0:
			t.offset_left = 1
			t.offset_top = 1
			t.offset_right = 1
			t.offset_bottom = 1
			t.modulate = Color(0.02, 0.02, 0.03, 0.70)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(t)
	return holder


# ==================== 右侧：竖排箴言 ====================

func _vertical_label(text: String, font_size: int, color: Color, sep := 4) -> Label:
	var lbl := _label("\n".join(text.split("")), font_size, color)
	lbl.add_theme_constant_override("line_spacing", sep)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return lbl


func _build_right_motto() -> void:
	var box := HBoxContainer.new()
	box.set_anchors_preset(PRESET_TOP_RIGHT)
	box.offset_left = -258
	box.offset_right = -LEFT_MARGIN
	box.offset_top = 236
	box.add_theme_constant_override("separation", 14)
	add_child(box)

	box.add_child(_vertical_label("运筹于方寸之间", 34, Color(0.960, 0.945, 0.918, 0.95), 6))
	box.add_child(_vertical_label("决胜于千里之外", 34, Color(0.960, 0.945, 0.918, 0.95), 6))

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	box.add_child(col)

	var dash := _label("———", 13, Color(0.88, 0.85, 0.78, 0.55))
	dash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(dash)

	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", 6)
	col.add_child(words)
	for w in ["观察", "判断", "部署", "执行"]:
		var l := _label(w, 20, Color(0.905, 0.888, 0.858, 0.82))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		words.add_child(l)


# ==================== 左下：指挥箴言 ====================

func _build_bottom_quote() -> void:
	# 外层用普通 Control（位置由 _relayout 计算），内层 HBox 铺满它，
	# 这样箴言可以跟随菜单底部走，而不是钉死在窗口底边。
	_quote_box = Control.new()
	_quote_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_quote_box)

	var box := HBoxContainer.new()
	box.set_anchors_preset(PRESET_FULL_RECT)
	box.add_theme_constant_override("separation", 14)
	_quote_box.add_child(box)

	var bar := ColorRect.new()
	bar.color = Color(0.90, 0.86, 0.76, 0.55)
	bar.custom_minimum_size = Vector2(2, 0)
	bar.size_flags_vertical = Control.SIZE_SHRINK_END
	box.add_child(bar)

	var text_box := VBoxContainer.new()
	text_box.size_flags_vertical = Control.SIZE_SHRINK_END
	text_box.add_theme_constant_override("separation", 5)
	box.add_child(text_box)

	for line in ["好的指挥官，", "不是赢下每一场战斗，", "而是带着更多的人回到明天。"]:
		text_box.add_child(_label(line, 17, Color(0.925, 0.912, 0.888, 0.90)))


# ==================== 右下：战役入口卡片 ====================

func _build_campaign_card() -> void:
	var card := Button.new()
	card.set_anchors_preset(PRESET_BOTTOM_RIGHT)
	card.offset_left = -448
	card.offset_right = -LEFT_MARGIN
	card.offset_top = -186
	card.offset_bottom = -92
	card.focus_mode = Control.FOCUS_NONE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.055, 0.062, 0.62)
	sb.border_color = Color(0.92, 0.89, 0.83, 0.22)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	card.add_theme_stylebox_override("normal", sb)
	var sbh := sb.duplicate() as StyleBoxFlat
	sbh.bg_color = Color(0.085, 0.085, 0.095, 0.70)
	sbh.border_color = Color(0.92, 0.89, 0.83, 0.42)
	card.add_theme_stylebox_override("hover", sbh)
	card.add_theme_stylebox_override("pressed", sbh)
	card.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	card.pressed.connect(_goto_campaign)
	add_child(card)

	var badge := _label("最新", 10, Color(0.945, 0.925, 0.885, 0.95))
	badge.position = Vector2(18, 14)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(badge)

	var badge_line := ColorRect.new()
	badge_line.color = Color(0.90, 0.86, 0.76, 0.55)
	badge_line.position = Vector2(18, 30)
	badge_line.size = Vector2(26, 1)
	badge_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(badge_line)

	var title := _label("第一章：山河防线", 19, COL_TEXT)
	title.position = Vector2(18, 38)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(title)

	var sub := _label("从这里，开始你的指挥官之路。", 13, COL_TEXT_SUB)
	sub.position = Vector2(18, 65)
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(sub)

	var thumb := TextureRect.new()
	thumb.texture = UITheme.load_ui_tex("thumb_campaign.png")
	thumb.position = Vector2(206, 16)
	thumb.size = Vector2(104, 62)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(thumb)

	var chevron := _label("›", 26, COL_ACCENT)
	chevron.position = Vector2(322, 34)
	chevron.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(chevron)


# ==================== 右下角：版本标识 ====================

func _build_footer() -> void:
	var lbl := _label("I R O N   C O M M A N D E R        v1.0.0", 11,
		Color(0.880, 0.865, 0.840, 0.55))
	lbl.set_anchors_preset(PRESET_BOTTOM_RIGHT)
	lbl.offset_left = -420
	lbl.offset_right = -LEFT_MARGIN
	lbl.offset_top = -44
	lbl.offset_bottom = -22
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(lbl)


# ==================== 通用小工具 ====================

func _label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0.02, 0.02, 0.025, 0.75))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l


## 弹窗统一风格：近乎全黑的底 + 极细边框，避免与实拍背景打架
func _modal_panel(min_size: Vector2) -> Panel:
	var p := Panel.new()
	p.custom_minimum_size = min_size
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.075, 0.075, 0.082, 0.96)
	sb.border_color = Color(0.92, 0.89, 0.83, 0.26)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 22
	sb.content_margin_bottom = 22
	p.add_theme_stylebox_override("panel", sb)
	return p


func _modal_root() -> Panel:
	var root := Panel.new()
	root.set_anchors_preset(PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.visible = false
	add_child(root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.02, 0.025, 0.78)
	root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	root.add_child(center)
	return root


func _close_button(cb: Callable) -> Button:
	var b := Button.new()
	b.text = "✕"
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(34, 30)
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_color_override("font_color", COL_TEXT_DIM)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(cb)
	return b


# ==================== 指挥部弹窗 ====================

func _build_hq_dialog() -> void:
	_hq_dialog = _modal_root()
	var center := _hq_dialog.get_child(1) as CenterContainer
	var modal := _modal_panel(Vector2(800, 500))
	center.add_child(modal)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	box.offset_left = 28
	box.offset_right = -28
	box.offset_top = 22
	box.offset_bottom = -22
	box.add_theme_constant_override("separation", 16)
	modal.add_child(box)

	var header := HBoxContainer.new()
	box.add_child(header)
	var title := _label("指挥部", 22, COL_TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(_close_button(func(): _hq_dialog.hide()))

	box.add_child(_label("部队编制、科技研习、训练教程与档案管理集中于此。", 13, COL_TEXT_DIM))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(grid)

	var items := [
		["mi_hq.png", "军事学院", "研习战场科技特技，解锁兵种增幅", func(): _hq_dialog.hide(); _goto_skills()],
		["mi_history.png", "新兵训练营", "从零上手：移动、掩体、步坦协同与火力支援", func(): _hq_dialog.hide(); _goto_tutorial()],
		["mi_random.png", "战役存档", "管理历史存档、恢复战局", func(): _hq_dialog.hide(); _open_save_dialog()],
		["mi_campaign.png", "作战手册", "兵种参数、工事属性与气候指南", func(): _hq_dialog.hide(); _open_handbook()],
		["mi_skirmish.png", "3D 战场演示", "进入三维战场演示场景", func(): _hq_dialog.hide(); _goto_bridgehead_demo()],
		["mi_sandbox.png", "战术沙盒", "自选兵力地形天候，自由推演", func(): _hq_dialog.hide(); _custom_panel.show()],
	]

	for it in items:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(345, 84)
		btn.focus_mode = Control.FOCUS_NONE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.035)
		sb.border_color = Color(0.92, 0.89, 0.83, 0.18)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(3)
		btn.add_theme_stylebox_override("normal", sb)
		var sbh := sb.duplicate() as StyleBoxFlat
		sbh.bg_color = Color(1, 1, 1, 0.085)
		sbh.border_color = Color(0.92, 0.89, 0.83, 0.40)
		btn.add_theme_stylebox_override("hover", sbh)
		btn.add_theme_stylebox_override("pressed", sbh)
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		btn.pressed.connect(it[3])
		grid.add_child(btn)

		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		row.offset_left = 16
		row.offset_right = -16
		row.add_theme_constant_override("separation", 14)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(row)

		var ic := TextureRect.new()
		ic.texture = UITheme.load_ui_tex(String(it[0]))
		ic.custom_minimum_size = Vector2(34, 34)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(ic)

		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		col.add_theme_constant_override("separation", 3)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(col)

		var t := _label(String(it[1]), 15, COL_TEXT)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(t)
		var s := _label(String(it[2]), 11, COL_TEXT_DIM)
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(s)


func _open_hq_dialog() -> void:
	AudioManager.play("command", -4.0)
	_hq_dialog.show()


# ==================== 自定义战斗面板 ====================

func _build_custom_panel() -> void:
	_custom_panel = _modal_root()
	var center := _custom_panel.get_child(1) as CenterContainer
	var modal := _modal_panel(Vector2(900, 620))
	center.add_child(modal)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	box.offset_left = 28
	box.offset_right = -28
	box.offset_top = 22
	box.offset_bottom = -22
	box.add_theme_constant_override("separation", 12)
	modal.add_child(box)

	var header := HBoxContainer.new()
	box.add_child(header)
	var title := _label("独立战斗", 22, COL_TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(_close_button(func(): _custom_panel.hide()))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)

	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 14)
	scroll.add_child(content)

	var gm: Node = get_node("/root/GameManager")
	var unlocked: Array = GameManager.units_for_rank(gm.rank)

	var forces := HBoxContainer.new()
	forces.add_theme_constant_override("separation", 24)
	content.add_child(forces)

	var p_col := VBoxContainer.new()
	p_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	forces.add_child(p_col)
	p_col.add_child(_label("我方参战序列", 15, Color(0.72, 0.82, 0.95)))
	_add_unit_grid(p_col, "p", unlocked, {"infantry_rifle": 3, "infantry_mg": 1, "infantry_mortar": 1})

	var e_col := VBoxContainer.new()
	e_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	forces.add_child(e_col)
	e_col.add_child(_label("敌方预设部署", 15, Color(0.95, 0.72, 0.66)))
	_add_unit_grid(e_col, "e", unlocked, {"infantry_rifle": 3, "infantry_mg": 1, "infantry_mortar": 1})

	var env := HBoxContainer.new()
	env.add_theme_constant_override("separation", 18)
	content.add_child(env)
	env.add_child(_label("战场天候", 15, COL_TEXT))

	_weather_opt = OptionButton.new()
	for w in WEATHERS:
		_weather_opt.add_item(String(w[1]))
	_weather_opt.selected = 0
	_weather_opt.custom_minimum_size = Vector2(250, 34)
	env.add_child(_weather_opt)

	_fog_cb = CheckBox.new()
	_fog_cb.text = "战争迷雾"
	_fog_cb.button_pressed = true
	env.add_child(_fog_cb)

	_random_map_cb = CheckBox.new()
	_random_map_cb.text = "随机地形"
	_random_map_cb.button_pressed = false
	env.add_child(_random_map_cb)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 20)
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(btns)

	var start := _primary_button("开始战斗", _start_custom)
	btns.add_child(start)
	var cancel := _ghost_button("返回", func(): _custom_panel.hide())
	btns.add_child(cancel)


func _primary_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(200, 44)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.80, 0.74, 0.58, 0.92)
	sb.set_corner_radius_all(3)
	b.add_theme_stylebox_override("normal", sb)
	var sbh := sb.duplicate() as StyleBoxFlat
	sbh.bg_color = Color(0.88, 0.82, 0.66, 1.0)
	b.add_theme_stylebox_override("hover", sbh)
	b.add_theme_stylebox_override("pressed", sbh)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", Color(0.09, 0.08, 0.07))
	b.add_theme_font_size_override("font_size", 16)
	b.pressed.connect(cb)
	return b


func _ghost_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(140, 44)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.05)
	sb.border_color = Color(0.92, 0.89, 0.83, 0.30)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	b.add_theme_stylebox_override("normal", sb)
	var sbh := sb.duplicate() as StyleBoxFlat
	sbh.bg_color = Color(1, 1, 1, 0.11)
	b.add_theme_stylebox_override("hover", sbh)
	b.add_theme_stylebox_override("pressed", sbh)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", COL_TEXT)
	b.add_theme_font_size_override("font_size", 15)
	b.pressed.connect(cb)
	return b


func _add_unit_grid(parent: Control, side: String, unlocked: Array, defaults: Dictionary) -> void:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	parent.add_child(grid)

	for uid in UNIT_META.keys():
		var is_unlocked := unlocked.has(uid)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		grid.add_child(row)

		var name_lbl := _label(UNIT_META[uid], 13, COL_TEXT if is_unlocked else COL_TEXT_DIM)
		name_lbl.custom_minimum_size = Vector2(100, 0)
		row.add_child(name_lbl)

		var val_lbl := _label(str(defaults.get(uid, 0) if is_unlocked else 0), 13, COL_TEXT)
		val_lbl.custom_minimum_size = Vector2(24, 0)
		val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

		var sub_btn := _ghost_button("-", func():
			var cur := int(val_lbl.text)
			if cur > 0:
				val_lbl.text = str(cur - 1)
		)
		sub_btn.custom_minimum_size = Vector2(28, 28)
		sub_btn.disabled = not is_unlocked
		row.add_child(sub_btn)
		row.add_child(val_lbl)

		var add_btn := _ghost_button("+", func():
			var cur := int(val_lbl.text)
			if cur < 10:
				val_lbl.text = str(cur + 1)
		)
		add_btn.custom_minimum_size = Vector2(28, 28)
		add_btn.disabled = not is_unlocked
		row.add_child(add_btn)

		_steppers[side + "_" + uid] = {"label": val_lbl, "available": is_unlocked}


# ==================== 界面跳转 ====================

func _goto_campaign() -> void:
	AudioManager.play("command", -4.0)
	GameManager.start_campaign()


func _goto_historical() -> void:
	AudioManager.play("command", -4.0)
	GameManager.goto_historical()


func _goto_random() -> void:
	AudioManager.play("command", -4.0)
	GameManager.goto_random_battle()


func _goto_sandbox() -> void:
	AudioManager.play("command", -4.0)
	GameManager.start_sandbox()


func _goto_multiplayer() -> void:
	AudioManager.play("command", -4.0)
	GameManager.goto_multiplayer()


func _goto_skills() -> void:
	AudioManager.play("command", -4.0)
	GameManager.goto_skill_tree()


## 新兵训练营是 missions.json 的第 0 章，走既有的关卡选择流程。
## （原先调用的 GameManager.start_tutorial() 并不存在，是个会报错的死按钮）
func _goto_tutorial() -> void:
	AudioManager.play("command", -4.0)
	GameManager.goto_mission_select(0)


func _goto_bridgehead_demo() -> void:
	AudioManager.play("command", -4.0)
	# 加载界面先画出来，再由 Loading 分帧推进场景构建并等待它完成。
	# 旧版在这里直接 change_scene，13 秒的主线程同步构建会把画面连同进度条一起冻住，
	# 而进度条又被写死在 6%，看起来就是"卡在 6% 进不去"。
	if get_node_or_null("/root/Loading"):
		await Loading.goto_scene("res://scenes/demo/grand_battlefield_3d.tscn")
	else:
		get_tree().change_scene_to_file("res://scenes/demo/grand_battlefield_3d.tscn")


func _open_settings() -> void:
	AudioManager.play("command", -4.0)
	if _settings_dialog == null:
		_settings_dialog = SettingsDialog.new()
		add_child(_settings_dialog)
	_settings_dialog.show()


func _open_handbook() -> void:
	AudioManager.play("command", -4.0)
	if _help_dialog == null:
		_help_dialog = HelpDialog.new()
		add_child(_help_dialog)
	_help_dialog.show()


func _open_save_dialog() -> void:
	if _save_dialog == null:
		_save_dialog = SaveLoadDialog.new()
		_save_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_save_dialog)
	_save_dialog.refresh_slots()
	_save_dialog.show()


func _start_custom() -> void:
	var player: Dictionary = {}
	var enemy: Dictionary = {}
	for id in _steppers.keys():
		if not bool(_steppers[id]["available"]):
			continue
		var n := int(_steppers[id]["label"].text)
		if n <= 0:
			continue
		var parts := String(id).split("_")
		var side := parts[0]
		var uid := String(id).substr(side.length() + 1)
		if side == "p":
			player[uid] = n
		else:
			enemy[uid] = n
	if player.is_empty() or enemy.is_empty():
		return
	AudioManager.play("command", -4.0)
	GameManager.start_battle({
		"tutorial": false,
		"random_map": _random_map_cb.button_pressed,
		"seed": randi() % 100000,
		"weather": String(WEATHERS[_weather_opt.selected][0]),
		"fog": _fog_cb.button_pressed,
		"barrages": 2,
		"player": player,
		"enemy": enemy,
	})
