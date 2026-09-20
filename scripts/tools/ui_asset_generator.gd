class_name UIAssetGenerator
extends SceneTree
## 程序化高品质军用 UI 美术资产生成器
## 生成金属倒角九宫格按钮、重装甲机密终端面板、战术肖像视窗、LED能量条与1080P战区作战大厅壁纸
## 运行方式: godot --headless -s res://scripts/tools/ui_asset_generator.gd

const OUT_DIR := "res://assets/ui"


func _init() -> void:
	print("[UIAssetGenerator] 开始生成 Steam 级军用 UI 美术资产...")
	var global_dir: String = ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(global_dir)

	_generate_menu_wallpaper()
	_generate_button_textures()
	_generate_panel_textures()
	_generate_statbar_textures()
	_generate_portrait_frame()

	print("[UIAssetGenerator] 全部军用 UI 美术资产已成功生成并写入 " + OUT_DIR)
	quit(0)


# ==================== 1. 主菜单战区大厅 1080P 史诗壁纸 ====================

func _generate_menu_wallpaper() -> void:
	var w := 1920
	var h := 1080
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)

	var col_steel_dark := Color(0.045, 0.055, 0.05)
	var col_steel_mid := Color(0.08, 0.10, 0.09)
	var col_steel_light := Color(0.12, 0.15, 0.13)
	var col_amber_lamp := Color(0.9, 0.75, 0.45)
	var col_radar_green := Color(0.25, 0.65, 0.35)

	# 1.1 总体环境渐变与工业机库暗部
	for y in h:
		var ty := float(y) / float(h)
		var base := col_steel_dark.lerp(col_steel_mid, ty * 0.7)
		for x in w:
			var tx := float(x) / float(w)
			# 微弱暗角渐变
			var dist_center := Vector2(tx - 0.5, ty - 0.45).length() * 1.3
			var pixel_col := base.darkened(clampf(dist_center * 0.45, 0.0, 0.7))
			img.set_pixel(x, y, pixel_col)

	# 1.2 顶部工业钢梁与重型桁架
	for x in w:
		for y in range(0, 110):
			var t := float(y) / 110.0
			var c := Color(0.03, 0.035, 0.03).lerp(Color(0.06, 0.07, 0.06), t)
			if y % 32 < 3 or x % 160 < 6:
				c = Color(0.02, 0.025, 0.02)
			img.set_pixel(x, y, c)

	# 1.3 吊顶战术射灯与光锥 (聚光灯打在中央沙盘)
	var lamp_center := Vector2(960.0, 100.0)
	for y in range(100, 850):
		var dy := float(y - 100) / 750.0
		var cone_width := 240.0 + dy * 880.0
		for x in range(int(lamp_center.x - cone_width * 0.5), int(lamp_center.x + cone_width * 0.5)):
			if x >= 0 and x < w:
				var dx := absf(float(x) - lamp_center.x) / (cone_width * 0.5)
				var alpha := (1.0 - dx) * (1.0 - dy * 0.65) * 0.14
				var cur := img.get_pixel(x, y)
				img.set_pixel(x, y, cur.lerp(col_amber_lamp, alpha))

	# 1.4 中央立体全息战略沙盘台 (Holographic Sand Table)
	var table_cx := 960.0
	var table_cy := 640.0
	var rx := 640.0
	var ry := 220.0
	# 沙盘台底座与金属外框
	for y in range(int(table_cy - ry - 40), int(table_cy + ry + 160)):
		for x in range(int(table_cx - rx - 40), int(table_cx + rx + 40)):
			if x >= 0 and x < w and y >= 0 and y < h:
				var nx := (float(x) - table_cx) / rx
				var ny := (float(y) - table_cy) / ry
				var d := nx * nx + ny * ny
				if d <= 1.15 and d >= 0.96:
					# 台面金属装甲边框
					var rim_col := Color(0.18, 0.22, 0.19)
					if (x % 30 < 2) or (y % 20 < 2):
						rim_col = Color(0.35, 0.45, 0.35) # 铆钉标线
					img.set_pixel(x, y, rim_col)
				elif d < 0.96:
					# 全息沙盘投射面
					var sand_base := Color(0.05, 0.08, 0.06)
					# 等高线波纹与网格
					var grid_dist := sin(float(x) * 0.1) * cos(float(y) * 0.15)
					var contour := sin(sqrt(float(x - 960) * float(x - 960) + float(y - 640) * float(y - 640) * 4.0) * 0.08)
					if absf(contour) > 0.92:
						sand_base = sand_base.lerp(col_radar_green, 0.4)
					elif absf(grid_dist) > 0.88:
						sand_base = sand_base.lerp(Color(0.2, 0.5, 0.3), 0.25)
					img.set_pixel(x, y, sand_base)

	# 1.5 远景暗部战地观察窗 (窗外有暮色硝烟地平线与火光)
	for x in range(60, 420):
		for y in range(240, 520):
			var tx := float(x - 60) / 360.0
			var ty := float(y - 240) / 280.0
			var win_col := Color(0.08, 0.06, 0.05).lerp(Color(0.25, 0.14, 0.08), 1.0 - ty)
			if ty > 0.65:
				# 远方战线山脉
				var hill_h := 0.65 + sin(tx * 8.0) * 0.08 + sin(tx * 22.0) * 0.03
				if ty > hill_h:
					win_col = Color(0.02, 0.02, 0.02)
			# 窗框百叶
			if x < 66 or x > 414 or y < 246 or y > 514 or x % 120 < 6 or y % 90 < 5:
				win_col = Color(0.04, 0.045, 0.04)
			img.set_pixel(x, y, win_col)

	# 1.6 右侧大型雷达监视终端机柜
	for x in range(1500, 1860):
		for y in range(220, 780):
			var rack_col := Color(0.05, 0.06, 0.05)
			# 荧光管与监视屏
			if x >= 1530 and x <= 1830 and y >= 250 and y <= 450:
				var crt_x := float(x - 1680)
				var crt_y := float(y - 350)
				var crt_d := sqrt(crt_x * crt_x + crt_y * crt_y)
				rack_col = Color(0.03, 0.08, 0.05)
				if crt_d < 85.0:
					if absf(crt_d - 40.0) < 1.5 or absf(crt_d - 75.0) < 1.5:
						rack_col = Color(0.2, 0.8, 0.4)
					if absf(crt_x) < 1.0 or absf(crt_y) < 1.0:
						rack_col = Color(0.2, 0.6, 0.3)
				if y % 3 == 0:
					rack_col = rack_col.darkened(0.2) # CRT 扫描线
			elif y % 40 < 3 or x % 60 < 3:
				rack_col = Color(0.03, 0.035, 0.03) # 机柜格架
			img.set_pixel(x, y, rack_col)

	# 1.7 整体微妙军工 CRT 扫描线与暗角
	for y in h:
		if y % 3 == 0:
			for x in w:
				var cur := img.get_pixel(x, y)
				img.set_pixel(x, y, cur.darkened(0.12))

	img.save_png(ProjectSettings.globalize_path(OUT_DIR + "/bg_terminal.png"))
	print("[UIAssetGenerator] bg_terminal.png 生成完成")


# ==================== 2. 九宫格高质感军工金属按钮 ====================

func _generate_button_textures() -> void:
	var sz := 64
	var states := ["normal", "hover", "pressed", "disabled"]

	for st in states:
		var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
		var col_body := Color(0.12, 0.15, 0.13)
		var col_border_hi := Color(0.55, 0.68, 0.52)
		var col_border_lo := Color(0.06, 0.08, 0.06)
		var col_accent := Color(0.35, 0.45, 0.32)
		var col_rivet := Color(0.7, 0.8, 0.7)

		match st:
			"hover":
				col_body = Color(0.18, 0.22, 0.17)
				col_border_hi = Color(0.95, 0.82, 0.38) # 金色战术高亮
				col_border_lo = Color(0.15, 0.18, 0.12)
				col_accent = Color(0.85, 0.72, 0.25)
				col_rivet = Color(1.0, 0.9, 0.6)
			"pressed":
				col_body = Color(0.08, 0.10, 0.09)
				col_border_hi = Color(0.06, 0.07, 0.06) # 反向倒角 (下陷)
				col_border_lo = Color(0.40, 0.50, 0.38)
				col_accent = Color(0.5, 0.4, 0.2)
				col_rivet = Color(0.4, 0.5, 0.4)
			"disabled":
				col_body = Color(0.09, 0.10, 0.09)
				col_border_hi = Color(0.22, 0.25, 0.22)
				col_border_lo = Color(0.05, 0.06, 0.05)
				col_accent = Color(0.2, 0.22, 0.2)
				col_rivet = Color(0.25, 0.28, 0.25)

		# 填充底色与拉丝金属微纹
		for y in sz:
			var ty := float(y) / float(sz)
			var grad := col_body.lerp(col_body.darkened(0.25), ty)
			for x in sz:
				var noise := ((x * 37 + y * 17) % 11) * 0.003
				img.set_pixel(x, y, grad.lightened(noise))

		# 倒角金属边框 (Beveled Edge)
		for x in sz:
			# 顶边亮光
			img.set_pixel(x, 0, col_border_hi)
			img.set_pixel(x, 1, col_border_hi.lightened(0.1))
			img.set_pixel(x, 2, col_border_hi.darkened(0.2))
			# 底边暗阴影
			img.set_pixel(x, sz - 1, col_border_lo)
			img.set_pixel(x, sz - 2, col_border_lo)
			img.set_pixel(x, sz - 3, col_border_lo.lightened(0.1))

		for y in sz:
			# 左边受光
			img.set_pixel(0, y, col_border_hi)
			img.set_pixel(1, y, col_border_hi.lightened(0.1))
			img.set_pixel(2, y, col_border_hi.darkened(0.2))
			# 右边背光
			img.set_pixel(sz - 1, y, col_border_lo)
			img.set_pixel(sz - 2, y, col_border_lo)
			img.set_pixel(sz - 3, y, col_border_lo.lightened(0.1))

		# 左侧装甲握柄卡槽 (Tactical Grip Strip)
		for y in range(8, sz - 8):
			img.set_pixel(5, y, col_accent)
			img.set_pixel(6, y, col_accent.darkened(0.3))

		# 四角金属铆钉/内六角螺栓 (4-Corner Rivets)
		var rivets := [Vector2i(5, 5), Vector2i(sz - 6, 5), Vector2i(5, sz - 6), Vector2i(sz - 6, sz - 6)]
		for r in rivets:
			img.set_pixel(r.x, r.y, col_rivet)
			img.set_pixel(r.x + 1, r.y, col_rivet.darkened(0.4))
			img.set_pixel(r.x, r.y + 1, col_rivet.darkened(0.4))
			img.set_pixel(r.x - 1, r.y, col_border_lo)

		img.save_png(ProjectSettings.globalize_path("%s/btn_%s.png" % [OUT_DIR, st]))
	print("[UIAssetGenerator] 军用按键 9-slice 材质已生成")


# ==================== 3. 重装甲军工机密面板 ====================

func _generate_panel_textures() -> void:
	var sz := 96
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var col_base := Color(0.08, 0.10, 0.09, 0.96)
	var col_outer := Color(0.04, 0.05, 0.04, 1.0)
	var col_inner := Color(0.35, 0.44, 0.33, 0.9)
	var col_bracket := Color(0.76, 0.65, 0.30, 0.95)

	# 填充重型装甲碳素底色
	for y in sz:
		for x in sz:
			var n := ((x * 19 + y * 43) % 7) * 0.005
			img.set_pixel(x, y, col_base.lightened(n))

	# 最外层深铁实木护板 (3px)
	for x in sz:
		img.set_pixel(x, 0, col_outer)
		img.set_pixel(x, 1, col_outer)
		img.set_pixel(x, 2, col_outer)
		img.set_pixel(x, sz - 1, col_outer)
		img.set_pixel(x, sz - 2, col_outer)
		img.set_pixel(x, sz - 3, col_outer)
	for y in sz:
		img.set_pixel(0, y, col_outer)
		img.set_pixel(1, y, col_outer)
		img.set_pixel(2, y, col_outer)
		img.set_pixel(sz - 1, y, col_outer)
		img.set_pixel(sz - 2, y, col_outer)
		img.set_pixel(sz - 3, y, col_outer)

	# 内层战术钢线框 (偏移 5px)
	for x in range(5, sz - 5):
		img.set_pixel(x, 5, col_inner)
		img.set_pixel(x, sz - 6, col_inner)
	for y in range(5, sz - 5):
		img.set_pixel(5, y, col_inner)
		img.set_pixel(sz - 6, y, col_inner)

	# 四角金属装甲角片 (Corner Brackets)
	var corner_len := 12
	# 左上
	for i in corner_len:
		img.set_pixel(3 + i, 3, col_bracket)
		img.set_pixel(3 + i, 4, col_bracket)
		img.set_pixel(3, 3 + i, col_bracket)
		img.set_pixel(4, 3 + i, col_bracket)
	# 右上
	for i in corner_len:
		img.set_pixel(sz - 4 - i, 3, col_bracket)
		img.set_pixel(sz - 4 - i, 4, col_bracket)
		img.set_pixel(sz - 4, 3 + i, col_bracket)
		img.set_pixel(sz - 5, 3 + i, col_bracket)
	# 左下
	for i in corner_len:
		img.set_pixel(3 + i, sz - 4, col_bracket)
		img.set_pixel(3 + i, sz - 5, col_bracket)
		img.set_pixel(3, sz - 4 - i, col_bracket)
		img.set_pixel(4, sz - 4 - i, col_bracket)
	# 右下
	for i in corner_len:
		img.set_pixel(sz - 4 - i, sz - 4, col_bracket)
		img.set_pixel(sz - 4 - i, sz - 5, col_bracket)
		img.set_pixel(sz - 4, sz - 4 - i, col_bracket)
		img.set_pixel(sz - 5, sz - 4 - i, col_bracket)

	img.save_png(ProjectSettings.globalize_path(OUT_DIR + "/panel_tactical.png"))
	print("[UIAssetGenerator] panel_tactical.png 生成完成")


# ==================== 4. 战术 LED 分段式指示条 ====================

func _generate_statbar_textures() -> void:
	var w := 120
	var h := 16
	var img_frame := Image.create(w, h, false, Image.FORMAT_RGBA8)

	for y in h:
		for x in w:
			var c := Color(0.05, 0.06, 0.05, 0.9)
			# 金属槽深阴影
			if y == 0 or y == h - 1 or x == 0 or x == w - 1:
				c = Color(0.02, 0.03, 0.02, 1.0)
			elif y == 1 or x == 1:
				c = Color(0.04, 0.05, 0.04, 1.0)
			img_frame.set_pixel(x, y, c)

	img_frame.save_png(ProjectSettings.globalize_path(OUT_DIR + "/bar_frame.png"))

	var bar_types := {
		"hp_high": Color(0.35, 0.85, 0.35),
		"hp_mid": Color(0.95, 0.82, 0.25),
		"hp_low": Color(0.95, 0.28, 0.22),
		"ammo": Color(0.28, 0.78, 0.95),
		"morale": Color(1.0, 0.85, 0.30),
		"fuel": Color(0.95, 0.55, 0.20),
	}

	for bname in bar_types.keys():
		var col: Color = bar_types[bname]
		var img_bar := Image.create(w, h, false, Image.FORMAT_RGBA8)
		for y in h:
			var ty := float(y) / float(h)
			var light_factor := 1.2 - absf(ty - 0.35) * 0.7
			var lit_col := col * light_factor
			for x in w:
				if x % 8 == 7:
					img_bar.set_pixel(x, y, Color(0, 0, 0, 0.65))
				else:
					img_bar.set_pixel(x, y, lit_col)
		img_bar.save_png(ProjectSettings.globalize_path("%s/bar_%s.png" % [OUT_DIR, bname]))

	print("[UIAssetGenerator] 分段式 LED 状态条纹理已生成")


# ==================== 5. 战术肖像视窗框 ====================

func _generate_portrait_frame() -> void:
	var sz := 80
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)

	for y in sz:
		for x in sz:
			var c := Color(0.06, 0.08, 0.07, 0.85)
			if x < 4 or x >= sz - 4 or y < 4 or y >= sz - 4:
				c = Color(0.25, 0.32, 0.26)
			elif x < 6 or x >= sz - 6 or y < 6 or y >= sz - 6:
				c = Color(0.12, 0.15, 0.13)
			if y % 4 == 0 and x > 6 and x < sz - 6 and y > 6 and y < sz - 6:
				c = c.lightened(0.04)
			img.set_pixel(x, y, c)

	for i in 8:
		img.set_pixel(2 + i, 2, Color(0.76, 0.65, 0.30))
		img.set_pixel(2, 2 + i, Color(0.76, 0.65, 0.30))
		img.set_pixel(sz - 3 - i, 2, Color(0.76, 0.65, 0.30))
		img.set_pixel(sz - 3, 2 + i, Color(0.76, 0.65, 0.30))
		img.set_pixel(2 + i, sz - 3, Color(0.76, 0.65, 0.30))
		img.set_pixel(2, sz - 3 - i, Color(0.76, 0.65, 0.30))
		img.set_pixel(sz - 3 - i, sz - 3, Color(0.76, 0.65, 0.30))
		img.set_pixel(sz - 3, sz - 3 - i, Color(0.76, 0.65, 0.30))

	img.save_png(ProjectSettings.globalize_path(OUT_DIR + "/portrait_frame.png"))
	print("[UIAssetGenerator] portrait_frame.png 视窗框生成完成")
