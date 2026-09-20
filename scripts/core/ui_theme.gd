class_name UITheme
extends RefCounted
## 军事风格 UI 主题（含中文字体），全部代码构建

const COL_BG := Color(0.05, 0.08, 0.13, 0.85)
const COL_BG_LIGHT := Color(0.09, 0.15, 0.22, 0.90)
const COL_BORDER := Color(0.24, 0.44, 0.62, 0.85)
const COL_ACCENT := Color(0.22, 0.85, 1.0) # 战术电光青蓝
const COL_TEXT := Color(0.96, 0.98, 1.0)
const COL_TEXT_DIM := Color(0.55, 0.68, 0.80)
const COL_FRIENDLY := Color(0.24, 0.72, 1.0)
const COL_ENEMY := Color(0.95, 0.32, 0.28)
const COL_HP_HIGH := Color(0.32, 0.82, 0.35)
const COL_HP_MID := Color(0.95, 0.78, 0.22)
const COL_HP_LOW := Color(0.92, 0.30, 0.25)
const COL_AMMO := Color(0.28, 0.75, 0.95)
const COL_SUPPRESS := Color(0.96, 0.58, 0.20)

static var _theme: Theme
static var _font: SystemFont


static func get_font() -> SystemFont:
	if _font == null:
		_font = SystemFont.new()
		_font.font_names = PackedStringArray([
			"Microsoft YaHei UI", "Microsoft YaHei", "SimHei", "Noto Sans CJK SC", "sans-serif",
		])
	return _font


static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	var f := get_font()
	t.default_font = f
	t.default_font_size = 15

	var tex_btn_normal := _load_ui_tex("btn_normal.png")
	var tex_btn_hover := _load_ui_tex("btn_hover.png")
	var tex_btn_pressed := _load_ui_tex("btn_pressed.png")
	var tex_btn_disabled := _load_ui_tex("btn_disabled.png")
	var tex_panel := _load_ui_tex("panel_tactical.png")

	if tex_btn_normal:
		t.set_stylebox("normal", "Button", _make_texture_style(tex_btn_normal, 8, 8, 8, 8, 14, 14, 8, 8))
	else:
		t.set_stylebox("normal", "Button", _make_style(COL_BG, COL_BORDER))

	if tex_btn_hover:
		t.set_stylebox("hover", "Button", _make_texture_style(tex_btn_hover, 8, 8, 8, 8, 14, 14, 8, 8))
	else:
		t.set_stylebox("hover", "Button", _make_style(COL_BG_LIGHT, COL_ACCENT))

	if tex_btn_pressed:
		t.set_stylebox("pressed", "Button", _make_texture_style(tex_btn_pressed, 8, 8, 8, 8, 14, 14, 8, 8))
	else:
		t.set_stylebox("pressed", "Button", _make_style(Color(0.04, 0.07, 0.11), Color(0.15, 0.5, 0.7)))

	if tex_btn_disabled:
		t.set_stylebox("disabled", "Button", _make_texture_style(tex_btn_disabled, 8, 8, 8, 8, 14, 14, 8, 8))
	else:
		t.set_stylebox("disabled", "Button", _make_style(Color(0.08, 0.12, 0.16, 0.6), Color(0.2, 0.28, 0.35, 0.6)))

	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", COL_TEXT)
	t.set_color("font_hover_color", "Button", Color(0.4, 0.92, 1.0))
	t.set_color("font_pressed_color", "Button", Color(0.2, 0.75, 0.95))
	t.set_color("font_disabled_color", "Button", COL_TEXT_DIM)

	if tex_panel:
		var sb_p := _make_texture_style(tex_panel, 8, 8, 8, 8, 14, 14, 12, 12)
		t.set_stylebox("panel", "Panel", sb_p)
		t.set_stylebox("panel", "PanelContainer", sb_p)
	else:
		var sb_panel := _make_style(COL_BG, COL_BORDER)
		t.set_stylebox("panel", "Panel", sb_panel)
		t.set_stylebox("panel", "PanelContainer", sb_panel)

	t.set_color("font_color", "Label", COL_TEXT)
	t.set_stylebox("normal", "LineEdit", _make_style(Color(0.06, 0.10, 0.16), COL_BORDER))
	t.set_color("font_color", "LineEdit", COL_TEXT)

	_theme = t
	return t


static var _ui_textures: Dictionary = {}

static func load_ui_tex(filename: String) -> Texture2D:
	var p := "res://assets/ui/" + filename
	if _ui_textures.has(p):
		return _ui_textures[p]
	if ResourceLoader.exists(p):
		var tex := load(p) as Texture2D
		if tex != null:
			_ui_textures[p] = tex
			return tex
	var global_path := ProjectSettings.globalize_path(p)
	if FileAccess.file_exists(p) or FileAccess.file_exists(global_path):
		var target := global_path if FileAccess.file_exists(global_path) else p
		var img := Image.load_from_file(target)
		if img and not img.is_empty():
			var itex := ImageTexture.create_from_image(img)
			_ui_textures[p] = itex
			return itex
	return null

static func _load_ui_tex(filename: String) -> Texture2D:
	return load_ui_tex(filename)



static func _make_texture_style(tex: Texture2D, ml: float, mr: float, mt: float, mb: float,
		cml: float, cmr: float, cmt: float, cmb: float) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.texture_margin_left = ml
	sb.texture_margin_right = mr
	sb.texture_margin_top = mt
	sb.texture_margin_bottom = mb
	sb.content_margin_left = cml
	sb.content_margin_right = cmr
	sb.content_margin_top = cmt
	sb.content_margin_bottom = cmb
	return sb


static func _make_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.border_blend = true
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


## 绘制战地大厅通用背景（全屏高画质现代指挥中心 bg.png）
static func draw_tactical_background(control: Control, bg_tex: Texture2D = null) -> void:
	var s := control.size
	var rect := Rect2(Vector2.ZERO, s)
	if bg_tex == null:
		bg_tex = load_ui_tex("bg.png")
	if bg_tex != null:
		control.draw_texture_rect(bg_tex, rect, false)
	else:
		control.draw_rect(rect, Color(0.06, 0.09, 0.14))



static func make_label(text: String, size := 15, color := COL_TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func make_button(text: String, size := 15) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(0, 38)
	return b


static func make_hero_button(text: String, size := 18, is_gold := false) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(0, 48 if size >= 18 else 40)
	if is_gold:
		b.add_theme_color_override("font_color", Color(1.0, 0.92, 0.4))
		b.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 0.8))
	return b


static func make_panel() -> Panel:
	var p := Panel.new()
	return p


static func make_card_panel() -> Panel:
	var p := Panel.new()
	var tex := load_ui_tex("panel_card.png")
	if tex != null:
		var sb := _make_texture_style(tex, 8, 8, 8, 8, 14, 14, 12, 12)
		p.add_theme_stylebox_override("panel", sb)
	return p


static func make_badge(badge_text: String, bg_color := Color(0.12, 0.35, 0.55, 0.9), text_color := Color.WHITE) -> PanelContainer:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_color
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	pc.add_theme_stylebox_override("panel", sb)

	var l := Label.new()
	l.text = badge_text
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", text_color)
	pc.add_child(l)
	return pc


static func make_nav_button(icon_file: String, title_text: String, subtitle_text: String) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(330, 52)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT

	var hbox := HBoxContainer.new()
	hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hbox.offset_left = 12
	hbox.offset_right = -12
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 14)
	btn.add_child(hbox)

	# 左侧独立图标框 (34x34 带微弱科技框)
	var icon_box := PanelContainer.new()
	icon_box.custom_minimum_size = Vector2(34, 34)
	icon_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ibox_style := StyleBoxFlat.new()
	ibox_style.bg_color = Color(0.08, 0.14, 0.22, 0.6)
	ibox_style.border_color = Color(0.25, 0.45, 0.65, 0.6)
	ibox_style.set_border_width_all(1)
	ibox_style.set_corner_radius_all(3)
	icon_box.add_theme_stylebox_override("panel", ibox_style)
	hbox.add_child(icon_box)

	var icon_rect := TextureRect.new()
	icon_rect.texture = load_ui_tex(icon_file)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_box.add_child(icon_rect)

	# 右侧标题与副标题
	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vbox.add_theme_constant_override("separation", 1)
	hbox.add_child(vbox)

	var title_lbl := make_label(title_text, 15, COL_TEXT)
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(title_lbl)

	var sub_lbl := make_label(subtitle_text, 11, COL_TEXT_DIM)
	sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(sub_lbl)

	return btn


static func make_hero_card(title_text: String, subtitle_text: String) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(350, 72)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var tex_hero := load_ui_tex("btn_hero.png")
	if tex_hero != null:
		var sb_hero := _make_texture_style(tex_hero, 8, 8, 8, 8, 14, 14, 8, 8)
		btn.add_theme_stylebox_override("normal", sb_hero)
		btn.add_theme_stylebox_override("hover", sb_hero)
		btn.add_theme_stylebox_override("pressed", sb_hero)

	var hbox := HBoxContainer.new()
	hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hbox.offset_left = 16
	hbox.offset_right = -16
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 16)
	btn.add_child(hbox)

	# 左侧 Delta 勋章
	var icon_rect := TextureRect.new()
	icon_rect.texture = load_ui_tex("icon_delta.png")
	icon_rect.custom_minimum_size = Vector2(38, 38)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(icon_rect)

	# 中间文字
	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vbox.add_theme_constant_override("separation", 2)
	hbox.add_child(vbox)

	var t_lbl := make_label(title_text, 20, Color.WHITE)
	t_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(t_lbl)

	var s_lbl := make_label(subtitle_text, 12, Color(0.4, 0.85, 1.0))
	s_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(s_lbl)

	# 右侧箭头
	var arrow := make_label(">", 22, Color(0.7, 0.88, 1.0))
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(arrow)

	return btn


## 水平/垂直高质感分段数值条（血条、弹药条、士气、油料等）
static func make_bar(width: float, height: float, fill_color: Color, bg := Color(0.04, 0.05, 0.04, 0.85)) -> StatBar:
	var bar := StatBar.new()
	bar.custom_minimum_size = Vector2(width, height)
	bar.size = Vector2(width, height)
	bar.fill_color = fill_color
	bar.bg_color = bg
	return bar


class StatBar extends Control:
	var ratio := 1.0
	var fill_color := Color.GREEN:
		set(v):
			fill_color = v
			queue_redraw()
	var bg_color := Color(0.04, 0.05, 0.04, 0.85)

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_ratio(r: float) -> void:
		ratio = clampf(r, 0.0, 1.0)
		queue_redraw()

	func _draw() -> void:
		var s := size
		# 1. 重型金属凹槽底座
		draw_rect(Rect2(Vector2.ZERO, s), bg_color)
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.02, 0.03, 0.02), false, 1.5)
		draw_line(Vector2(0, 0), Vector2(s.x, 0), Color(0.01, 0.02, 0.01), 1.0) # 内阴影

		# 2. 战术分段式 LED 发光柱 (带有高光与段落格栅)
		if ratio > 0.0:
			var fill_w := s.x * ratio
			var bar_rect := Rect2(Vector2(1, 1), Vector2(maxf(1.0, fill_w - 2), s.y - 2))
			draw_rect(bar_rect, fill_color)
			# 顶部光亮细线
			draw_line(Vector2(1, 2), Vector2(maxf(1.0, fill_w - 2), 2), fill_color.lightened(0.5), 1.0)
			# 工业刻度分段黑线 (每 8px 一个分段)
			var step := 8.0
			var cur_x := step
			while cur_x < fill_w - 2:
				draw_line(Vector2(cur_x, 1), Vector2(cur_x, s.y - 1), Color(0, 0, 0, 0.65), 1.5)
				cur_x += step

		# 3. 外层金属边框
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.28, 0.35, 0.28), false, 1.0)
