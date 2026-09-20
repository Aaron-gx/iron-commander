class_name AssetGenerator
extends SceneTree
## 程序化 2.5D 等距高品质像素美术资产生成器
## 运行方式: godot --headless -s res://scripts/tools/asset_generator.gd

const TILE_W: int = 64
const TILE_H: int = 32
const HALF_W: int = 32
const HALF_H: int = 16

# 鲜明阳光沙漠调色板 (参考参考截图)
const COLOR_SAND_TOP := Color(0.93, 0.80, 0.52)       # 明亮暖金沙色
const COLOR_SAND_TOP_DARK := Color(0.85, 0.71, 0.43)  # 沙纹暗部
const COLOR_SAND_TOP_HI := Color(0.97, 0.86, 0.60)    # 沙脊微高光
const COLOR_SAND_LEFT := Color(0.70, 0.54, 0.32)      # 体素左暗侧面 (SW)
const COLOR_SAND_RIGHT := Color(0.81, 0.66, 0.42)     # 体素右中光面 (SE)
const COLOR_SAND_EDGE := Color(0.50, 0.38, 0.22)      # 底部边缘棱线
const COLOR_SHADOW := Color(0.10, 0.08, 0.05, 0.35)   # 等距投影

# 体素石墙调色板 (米白沙砖)
const COLOR_WALL_TOP := Color(0.96, 0.90, 0.76)       # 顶面亮米白
const COLOR_WALL_LEFT := Color(0.68, 0.58, 0.42)      # 左暗面
const COLOR_WALL_RIGHT := Color(0.85, 0.77, 0.60)     # 右受光面
const COLOR_WALL_LINE := Color(0.52, 0.42, 0.30)      # 砖块缝隙线
const COLOR_WALL_CRENEL := Color(0.98, 0.93, 0.82)    # 垛口高光


func _init() -> void:
	print("[AssetGenerator] 开始生成 2.5D 高画质像素美术资产...")
	_ensure_dirs()
	_generate_tiles()
	_generate_walls()
	_generate_forts()
	_generate_nature()
	_generate_units()
	_generate_effects()
	print("[AssetGenerator] 全套 2.5D 美术素材重制完成！")
	quit(0)


func _ensure_dirs() -> void:
	var dirs := [
		"res://assets/sprites/tiles/ground",
		"res://assets/sprites/tiles/walls",
		"res://assets/sprites/tiles/forts",
		"res://assets/sprites/tiles/nature",
		"res://assets/sprites/units",
		"res://assets/sprites/effects"
	]
	for d in dirs:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))


# ==================== 几何绘制辅助函数 ====================

static func _fill_diamond(img: Image, cx: int, cy: int, hw: int, hh: int, col: Color) -> void:
	for y in range(-hh, hh + 1):
		var span := int(float(hw) * (1.0 - absf(float(y)) / float(hh)))
		for x in range(-span, span + 1):
			var px := cx + x
			var py := cy + y
			if px >= 0 and px < img.get_width() and py >= 0 and py < img.get_height():
				img.set_pixel(px, py, col)


static func _fill_polygon(img: Image, pts: Array[Vector2i], col: Color) -> void:
	if pts.size() < 3:
		return
	var min_y := pts[0].y
	var max_y := pts[0].y
	for p in pts:
		min_y = mini(min_y, p.y)
		max_y = maxi(max_y, p.y)
	
	for y in range(min_y, max_y + 1):
		var nodes: Array[int] = []
		var j := pts.size() - 1
		for i in pts.size():
			if (pts[i].y < y and pts[j].y >= y) or (pts[j].y < y and pts[i].y >= y):
				var node_x := int(pts[i].x + float(y - pts[i].y) / float(pts[j].y - pts[i].y) * (pts[j].x - pts[i].x))
				nodes.append(node_x)
			j = i
		nodes.sort()
		for k in range(0, nodes.size(), 2):
			if k + 1 < nodes.size():
				for x in range(nodes[k], nodes[k + 1] + 1):
					if x >= 0 and x < img.get_width() and y >= 0 and y < img.get_height():
						img.set_pixel(x, y, col)


static func _draw_line(img: Image, x0: int, y0: int, x1: int, y1: int, col: Color) -> void:
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	var x := x0
	var y := y0
	while true:
		if x >= 0 and x < img.get_width() and y >= 0 and y < img.get_height():
			img.set_pixel(x, y, col)
		if x == x1 and y == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x += sx
		if e2 <= dx:
			err += dx
			y += sy


# ==================== 地面瓦片 ====================

func _generate_tiles() -> void:
	var thickness := 12 # 下方体素厚度 (像素)
	var w := TILE_W
	var h := TILE_H + thickness # 64x44
	var cx := HALF_W
	var cy := HALF_H
	
	# 左体素侧面 (SW 面)
	var left_face: Array[Vector2i] = [
		Vector2i(cx - HALF_W, cy),
		Vector2i(cx, cy + HALF_H),
		Vector2i(cx, cy + HALF_H + thickness),
		Vector2i(cx - HALF_W, cy + thickness)
	]
	# 右体素侧面 (SE 面)
	var right_face: Array[Vector2i] = [
		Vector2i(cx, cy + HALF_H),
		Vector2i(cx + HALF_W - 1, cy),
		Vector2i(cx + HALF_W - 1, cy + thickness),
		Vector2i(cx, cy + HALF_H + thickness)
	]

	# 1. 基础沙地 tile_sand_base
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	_fill_polygon(img, left_face, COLOR_SAND_LEFT)
	_fill_polygon(img, right_face, COLOR_SAND_RIGHT)
	_draw_line(img, cx - HALF_W, cy + thickness, cx, cy + HALF_H + thickness, COLOR_SAND_EDGE)
	_draw_line(img, cx, cy + HALF_H + thickness, cx + HALF_W - 1, cy + thickness, COLOR_SAND_EDGE)
	_draw_line(img, cx, cy + HALF_H, cx, cy + HALF_H + thickness, COLOR_SAND_EDGE)
	
	# 顶面主菱形
	_fill_diamond(img, cx, cy, HALF_W - 1, HALF_H, COLOR_SAND_TOP)
	
	# 顶面沙丘风蚀斜纹
	for y in range(-HALF_H + 2, HALF_H - 1):
		var span := int(float(HALF_W - 2) * (1.0 - absf(float(y)) / float(HALF_H)))
		for x in range(-span, span + 1):
			# 斜向沙脊 (x - 2*y)
			var wave := (x - y * 2) % 13
			if wave == 0:
				img.set_pixel(cx + x, cy + y, COLOR_SAND_TOP_DARK)
			elif wave == 1:
				img.set_pixel(cx + x, cy + y, COLOR_SAND_TOP_HI)
	
	# 顶面北侧边缘微高光 (受光顶棱)
	_draw_line(img, cx - HALF_W + 2, cy - 1, cx, cy - HALF_H + 1, COLOR_SAND_TOP_HI)
	_draw_line(img, cx, cy - HALF_H + 1, cx + HALF_W - 2, cy - 1, COLOR_SAND_TOP_HI)
	img.save_png("res://assets/sprites/tiles/ground/tile_sand_base.png")
	
	# 2. 碎石沙地 tile_sand_pebbles
	var img_pebbles := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img_pebbles.blit_rect(img, Rect2i(0, 0, w, h), Vector2i.ZERO)
	var rock_col := Color(0.55, 0.48, 0.40)
	var rock_hi := Color(0.75, 0.70, 0.62)
	var rock_sh := Color(0.35, 0.30, 0.25)
	var rocks: Array[Vector2i] = [
		Vector2i(-12, -4), Vector2i(8, -6), Vector2i(-4, 5), Vector2i(14, 2), Vector2i(-8, 8)
	]
	for r: Vector2i in rocks:
		var rx: int = cx + r.x
		var ry: int = cy + r.y
		img_pebbles.set_pixel(rx - 1, ry, rock_col)
		img_pebbles.set_pixel(rx, ry, rock_col)
		img_pebbles.set_pixel(rx + 1, ry, rock_sh)
		img_pebbles.set_pixel(rx, ry - 1, rock_hi)
		img_pebbles.set_pixel(rx, ry + 1, rock_sh)
	img_pebbles.save_png("res://assets/sprites/tiles/ground/tile_sand_pebbles.png")
	
	# 3. 枯草沙地 tile_sand_grass
	var img_grass := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img_grass.blit_rect(img, Rect2i(0, 0, w, h), Vector2i.ZERO)
	var grass_col := Color(0.60, 0.62, 0.28)
	var grass_hi := Color(0.72, 0.76, 0.35)
	for i in 6:
		var gx := cx + (i * 15) % 24 - 12
		var gy := cy + (i * 19) % 14 - 7
		_draw_line(img_grass, gx, gy, gx - 1, gy - 5, grass_col)
		_draw_line(img_grass, gx, gy, gx + 2, gy - 4, grass_hi)
	img_grass.save_png("res://assets/sprites/tiles/ground/tile_sand_grass.png")
	
	# 4. 行军道路 tile_road (坚实沙石路，带车辙痕迹)
	var img_road := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img_road.blit_rect(img, Rect2i(0, 0, w, h), Vector2i.ZERO)
	var road_stone := Color(0.72, 0.62, 0.48)
	var track_mark := Color(0.58, 0.48, 0.35)
	# 铺设较平整的道路菱形
	_fill_diamond(img_road, cx, cy, 22, 11, road_stone)
	# 双车辙印 (斜向)
	_draw_line(img_road, cx - 14, cy - 7, cx + 14, cy + 7, track_mark)
	_draw_line(img_road, cx - 18, cy - 3, cx + 10, cy + 11, track_mark)
	img_road.save_png("res://assets/sprites/tiles/ground/tile_road.png")
	
	# 5. 弹坑破损沙地 tile_crater
	var img_crater := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img_crater.blit_rect(img, Rect2i(0, 0, w, h), Vector2i.ZERO)
	var rim_hi := Color(0.98, 0.88, 0.65)
	var hole_dark := Color(0.40, 0.30, 0.18)
	var hole_deep := Color(0.22, 0.16, 0.10)
	_fill_diamond(img_crater, cx, cy, 16, 8, rim_hi)
	_fill_diamond(img_crater, cx, cy + 1, 14, 7, hole_dark)
	_fill_diamond(img_crater, cx, cy + 2, 8, 4, hole_deep)
	img_crater.save_png("res://assets/sprites/tiles/ground/tile_crater.png")
	
	# 6. 绿洲草地 tile_grass
	var img_green := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var col_g_top := Color(0.48, 0.70, 0.30)
	var col_g_left := Color(0.32, 0.48, 0.20)
	var col_g_right := Color(0.40, 0.58, 0.25)
	_fill_polygon(img_green, left_face, col_g_left)
	_fill_polygon(img_green, right_face, col_g_right)
	_fill_diamond(img_green, cx, cy, HALF_W - 1, HALF_H, col_g_top)
	img_green.save_png("res://assets/sprites/tiles/ground/tile_grass.png")


# ==================== 建筑与体素石墙 ====================

func _generate_walls() -> void:
	var w := 64
	var h := 64
	var cx := 32
	var base_y := 44     # 底部地表原点
	var wall_height := 28 # 双层体素墙高
	
	# 1. 完整体素石墙 wall_block.png (带垛口方块与砖缝，同参考截图)
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	
	# 底部等距深暗投影
	_fill_diamond(img, cx + 4, base_y + 3, 28, 14, COLOR_SHADOW)
	
	# 左侧暗面 (SW)
	var left_pts: Array[Vector2i] = [
		Vector2i(cx - HALF_W, base_y),
		Vector2i(cx, base_y + HALF_H),
		Vector2i(cx, base_y + HALF_H - wall_height),
		Vector2i(cx - HALF_W, base_y - wall_height)
	]
	_fill_polygon(img, left_pts, COLOR_WALL_LEFT)
	
	# 右侧受光面 (SE)
	var right_pts: Array[Vector2i] = [
		Vector2i(cx, base_y + HALF_H),
		Vector2i(cx + HALF_W - 1, base_y),
		Vector2i(cx + HALF_W - 1, base_y - wall_height),
		Vector2i(cx, base_y + HALF_H - wall_height)
	]
	_fill_polygon(img, right_pts, COLOR_WALL_RIGHT)
	
	# 顶面菱形 (明亮米白)
	_fill_diamond(img, cx, base_y - wall_height, HALF_W - 1, HALF_H, COLOR_WALL_TOP)
	
	# 水平砖缝 (双层砖块)
	var mid_h: int = wall_height / 2
	_draw_line(img, cx - HALF_W, base_y - mid_h, cx, base_y + HALF_H - mid_h, COLOR_WALL_LINE)
	_draw_line(img, cx, base_y + HALF_H - mid_h, cx + HALF_W - 1, base_y - mid_h, COLOR_WALL_LINE)
	
	# 垂直砖缝 (交错体素砖)
	_draw_line(img, cx - 16, base_y + 8, cx - 16, base_y + 8 - mid_h, COLOR_WALL_LINE)
	_draw_line(img, cx - 8, base_y + 4 - mid_h, cx - 8, base_y + 4 - wall_height, COLOR_WALL_LINE)
	_draw_line(img, cx + 16, base_y + 8, cx + 16, base_y + 8 - mid_h, COLOR_WALL_LINE)
	_draw_line(img, cx + 8, base_y + 4 - mid_h, cx + 8, base_y + 4 - wall_height, COLOR_WALL_LINE)
	
	# 墙顶中脊线与受光高光
	_draw_line(img, cx, base_y - wall_height - HALF_H + 1, cx, base_y + HALF_H - wall_height, COLOR_WALL_CRENEL)
	
	# 墙顶 3 个体素小垛口 (增强乐高/体素立体感)
	for dx in [-12, 0, 12]:
		var crenel_y := base_y - wall_height - 3 + absi(dx) / 2
		_fill_diamond(img, cx + dx, crenel_y, 4, 2, COLOR_WALL_CRENEL)
	
	img.save_png("res://assets/sprites/tiles/walls/wall_block.png")
	
	# 2. 残破废墟墙 wall_ruin.png (一边坍塌，有掉落在地的体素石砖)
	var img_ruin := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var ruin_h := 16
	_fill_diamond(img_ruin, cx + 3, base_y + 2, 26, 13, COLOR_SHADOW)
	
	var r_left: Array[Vector2i] = [
		Vector2i(cx - HALF_W, base_y),
		Vector2i(cx, base_y + HALF_H),
		Vector2i(cx, base_y + HALF_H - ruin_h),
		Vector2i(cx - HALF_W, base_y - ruin_h + 6)
	]
	_fill_polygon(img_ruin, r_left, COLOR_WALL_LEFT)
	
	var r_right: Array[Vector2i] = [
		Vector2i(cx, base_y + HALF_H),
		Vector2i(cx + HALF_W - 1, base_y),
		Vector2i(cx + HALF_W - 1, base_y - ruin_h - 4),
		Vector2i(cx, base_y + HALF_H - ruin_h)
	]
	_fill_polygon(img_ruin, r_right, COLOR_WALL_RIGHT)
	_fill_diamond(img_ruin, cx, base_y - ruin_h, HALF_W - 5, HALF_H - 2, COLOR_WALL_TOP)
	
	# 掉落在地上的散落体素方砖 (同参考图中的地面碎砖)
	_fill_diamond(img_ruin, cx + 18, base_y + 4, 4, 2, COLOR_WALL_TOP)
	_fill_diamond(img_ruin, cx - 18, base_y + 2, 5, 2, COLOR_WALL_TOP)
	_fill_diamond(img_ruin, cx + 6, base_y + 12, 4, 2, COLOR_WALL_RIGHT)
	img_ruin.save_png("res://assets/sprites/tiles/walls/wall_ruin.png")


# ==================== 工事掩体 ====================

func _generate_forts() -> void:
	var w := 64
	var h := 48
	var cx := 32
	var cy := 24
	
	# 1. 双层饱满沙袋工事 fort_sandbag.png
	var img_sb := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var bag_col := Color(0.85, 0.76, 0.52)
	var bag_hi := Color(0.95, 0.88, 0.65)
	var bag_dark := Color(0.60, 0.52, 0.35)
	var bag_line := Color(0.45, 0.38, 0.25)
	
	_fill_diamond(img_sb, cx + 2, cy + 6, 24, 11, COLOR_SHADOW)
	
	# 下层 4 个沙袋
	for i in range(-2, 2):
		var bx := cx + i * 11 + 5
		var by := cy + 4
		_fill_diamond(img_sb, bx, by + 1, 9, 5, bag_dark)
		_fill_diamond(img_sb, bx, by - 2, 9, 5, bag_col)
		_draw_line(img_sb, bx - 6, by - 2, bx + 6, by - 2, bag_line)
	# 上层 3 个交错沙袋 (受光高光)
	for i in range(-1, 2):
		var bx := cx + i * 11
		var by := cy - 4
		_fill_diamond(img_sb, bx, by + 1, 9, 5, bag_dark)
		_fill_diamond(img_sb, bx, by - 2, 9, 5, bag_hi)
		_draw_line(img_sb, bx - 6, by - 2, bx + 6, by - 2, bag_line)
	img_sb.save_png("res://assets/sprites/tiles/forts/fort_sandbag.png")
	
	# 2. 下沉战壕 fort_trench.png (带木桩板)
	var img_tr := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var trench_edge := Color(0.52, 0.44, 0.30)
	var trench_deep := Color(0.16, 0.12, 0.08)
	var trench_wood := Color(0.48, 0.38, 0.24)
	_fill_diamond(img_tr, cx, cy, 26, 13, trench_edge)
	_fill_diamond(img_tr, cx, cy + 2, 22, 10, trench_deep)
	# 战壕木桩支架
	_draw_line(img_tr, cx - 14, cy - 2, cx - 14, cy + 5, trench_wood)
	_draw_line(img_tr, cx + 14, cy - 2, cx + 14, cy + 5, trench_wood)
	_draw_line(img_tr, cx - 5, cy + 4, cx - 5, cy + 9, trench_wood)
	_draw_line(img_tr, cx + 5, cy + 4, cx + 5, cy + 9, trench_wood)
	img_tr.save_png("res://assets/sprites/tiles/forts/fort_trench.png")


# ==================== 自然物体 (仙人掌/灌木) ====================

func _generate_nature() -> void:
	var w := 48
	var h := 56
	var cx := 24
	var cy := 42
	
	# 1. 鲜明立体仙人掌 prop_cactus.png (深浅绿条纹与折角多肉分支，参考截图)
	var img_cac := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var cac_green := Color(0.32, 0.65, 0.24)
	var cac_hi := Color(0.48, 0.82, 0.35)
	var cac_dark := Color(0.18, 0.42, 0.14)
	
	# 脚下小椭圆投影
	_fill_diamond(img_cac, cx + 3, cy + 3, 9, 5, COLOR_SHADOW)
	
	# 仙人掌主干 (高 30px，宽 7px)
	for y in range(cy - 30, cy + 2):
		for x in range(cx - 3, cx + 4):
			var col := cac_green
			if x == cx - 3: col = cac_dark
			elif x >= cx + 2: col = cac_hi
			img_cac.set_pixel(x, y, col)
	
	# 主干顶端圆弧
	img_cac.set_pixel(cx - 2, cy - 31, cac_dark)
	img_cac.set_pixel(cx - 1, cy - 31, cac_green)
	img_cac.set_pixel(cx, cy - 31, cac_green)
	img_cac.set_pixel(cx + 1, cy - 31, cac_hi)
	
	# 左分支 (横向伸出后向上弯折)
	for x in range(cx - 11, cx - 2):
		img_cac.set_pixel(x, cy - 14, cac_green)
		img_cac.set_pixel(x, cy - 13, cac_dark)
	for y in range(cy - 24, cy - 13):
		img_cac.set_pixel(cx - 11, y, cac_dark)
		img_cac.set_pixel(cx - 10, y, cac_green)
		img_cac.set_pixel(cx - 9, y, cac_hi)
	img_cac.set_pixel(cx - 10, cy - 25, cac_hi)
	
	# 右分支 (在更高位置伸出)
	for x in range(cx + 3, cx + 12):
		img_cac.set_pixel(x, cy - 18, cac_green)
		img_cac.set_pixel(x, cy - 17, cac_dark)
	for y in range(cy - 28, cy - 17):
		img_cac.set_pixel(cx + 9, y, cac_dark)
		img_cac.set_pixel(cx + 10, y, cac_green)
		img_cac.set_pixel(cx + 11, y, cac_hi)
	img_cac.set_pixel(cx + 10, cy - 29, cac_hi)
	
	img_cac.save_png("res://assets/sprites/tiles/nature/prop_cactus.png")
	
	# 2. 沙漠干枯灌木 prop_shrub.png
	var img_shrub := Image.create(40, 36, false, Image.FORMAT_RGBA8)
	var scx := 20
	var scy := 28
	_fill_diamond(img_shrub, scx + 2, scy + 1, 12, 6, COLOR_SHADOW)
	var shrub_col := Color(0.72, 0.62, 0.38)
	var shrub_dark := Color(0.48, 0.40, 0.24)
	_draw_line(img_shrub, scx, scy, scx - 9, scy - 13, shrub_col)
	_draw_line(img_shrub, scx, scy, scx + 10, scy - 15, shrub_col)
	_draw_line(img_shrub, scx, scy, scx - 2, scy - 18, shrub_dark)
	_draw_line(img_shrub, scx, scy, scx + 4, scy - 17, shrub_col.lightened(0.15))
	_draw_line(img_shrub, scx - 4, scy - 6, scx - 13, scy - 10, shrub_dark)
	_draw_line(img_shrub, scx + 3, scy - 7, scx + 12, scy - 11, shrub_col)
	img_shrub.save_png("res://assets/sprites/tiles/nature/prop_shrub.png")


# ==================== 作战单位 (步兵 / 战车) ====================

func _generate_units() -> void:
	# 蓝方与红方步枪兵 (鲜明阵营头盔颜色)
	_generate_infantry("infantry_blue", Color(0.28, 0.65, 1.0), Color(0.22, 0.50, 0.85))
	_generate_infantry("infantry_red", Color(0.95, 0.28, 0.22), Color(0.75, 0.18, 0.14))
	
	# 特种步兵
	_generate_infantry_heavy("infantry_mg_blue", Color(0.28, 0.65, 1.0), "mg")
	_generate_infantry_heavy("infantry_mg_red", Color(0.95, 0.28, 0.22), "mg")
	_generate_infantry_heavy("infantry_at_blue", Color(0.28, 0.65, 1.0), "at")
	_generate_infantry_heavy("infantry_at_red", Color(0.95, 0.28, 0.22), "at")
	_generate_infantry_heavy("engineer_blue", Color(0.35, 0.70, 1.0), "eng")
	_generate_infantry_heavy("engineer_red", Color(0.95, 0.35, 0.25), "eng")
	
	# 坦克与卡车
	_generate_tank("tank_blue", Color(0.30, 0.55, 0.85))
	_generate_tank("tank_red", Color(0.85, 0.32, 0.24))
	_generate_truck("truck_blue", Color(0.30, 0.55, 0.85))
	_generate_truck("truck_red", Color(0.85, 0.32, 0.24))


func _generate_infantry(file_prefix: String, col_helmet: Color, col_uniform: Color) -> void:
	var w := 40
	var h := 48
	var cx := 20
	var cy := 38
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	
	# 脚下等距阴影
	_fill_diamond(img, cx + 2, cy + 2, 11, 5, COLOR_SHADOW)
	
	var skin := Color(0.95, 0.80, 0.66)
	var boots := Color(0.18, 0.18, 0.18)
	var gun_metal := Color(0.15, 0.16, 0.18)
	var vest_tan := Color(0.75, 0.65, 0.48) # 荒漠战术背心
	
	# 战术靴
	_draw_line(img, cx - 3, cy - 6, cx - 4, cy, boots)
	_draw_line(img, cx + 2, cy - 6, cx + 3, cy, boots)
	
	# 战术胸甲 / 制服身躯 (宽 10px，高 11px)
	for y in range(cy - 17, cy - 6):
		for x in range(cx - 5, cx + 5):
			img.set_pixel(x, y, vest_tan)
	# 侧面微阴影
	for y in range(cy - 17, cy - 6):
		img.set_pixel(cx - 5, y, vest_tan.darkened(0.25))
		img.set_pixel(cx + 4, y, vest_tan.lightened(0.12))
	
	# 脸部
	for y in range(cy - 22, cy - 17):
		for x in range(cx - 3, cx + 3):
			img.set_pixel(x, y, skin)
	
	# 阵营战术钢盔 (立体圆顶拱形，带顶部高光，极其醒目)
	for y in range(cy - 29, cy - 21):
		var span := 4 if y > cy - 27 else 3
		for x in range(cx - span, cx + span + 1):
			var c := col_helmet
			if x > cx + 1: c = col_helmet.lightened(0.22)
			elif x < cx - 1: c = col_helmet.darkened(0.25)
			img.set_pixel(x, y, c)
	# 头盔顶高光点
	img.set_pixel(cx + 1, cy - 28, Color.WHITE)
	
	# 手持突击步枪 (斜向前下方)
	_draw_line(img, cx + 2, cy - 13, cx + 13, cy - 7, gun_metal)
	_draw_line(img, cx + 2, cy - 12, cx + 8, cy - 9, Color(0.45, 0.30, 0.18)) # 枪托
	
	img.save_png("res://assets/sprites/units/%s.png" % file_prefix)


func _generate_infantry_heavy(file_prefix: String, col_helmet: Color, type_tag: String) -> void:
	var w := 44
	var h := 48
	var cx := 22
	var cy := 38
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	
	_fill_diamond(img, cx + 2, cy + 2, 12, 6, COLOR_SHADOW)
	
	var vest_tan := Color(0.75, 0.65, 0.48)
	for y in range(cy - 17, cy - 6):
		for x in range(cx - 5, cx + 5):
			img.set_pixel(x, y, vest_tan)
	
	for y in range(cy - 29, cy - 21):
		for x in range(cx - 4, cx + 5):
			img.set_pixel(x, y, col_helmet)
	img.set_pixel(cx + 1, cy - 28, Color.WHITE)
	
	var metal := Color(0.15, 0.16, 0.18)
	match type_tag:
		"mg":
			# 重机枪支架与枪管
			_draw_line(img, cx - 2, cy - 11, cx + 15, cy - 5, metal)
			_draw_line(img, cx + 12, cy - 5, cx + 14, cy + 2, metal)
			_draw_line(img, cx + 12, cy - 5, cx + 10, cy + 2, metal)
		"at":
			# 肩扛火箭筒 (墨绿筒身+金色弹头)
			_draw_line(img, cx - 8, cy - 21, cx + 16, cy - 13, Color(0.28, 0.40, 0.22))
			_draw_line(img, cx + 15, cy - 14, cx + 17, cy - 12, Color(1.0, 0.80, 0.20))
		"eng":
			# 背负工兵铲与背包
			_fill_diamond(img, cx - 7, cy - 13, 5, 3, Color(0.58, 0.46, 0.28))
			_draw_line(img, cx - 9, cy - 23, cx - 6, cy - 9, Color(0.75, 0.75, 0.75))
	
	img.save_png("res://assets/sprites/units/%s.png" % file_prefix)


func _generate_tank(file_prefix: String, col_armor: Color) -> void:
	var w := 64
	var h := 56
	var cx := 32
	var cy := 36
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	
	_fill_diamond(img, cx + 4, cy + 6, 28, 14, COLOR_SHADOW)
	
	# 1. 履带部分 (深黑灰色, 双侧)
	var track_col := Color(0.18, 0.19, 0.20)
	var track_rim := Color(0.35, 0.38, 0.40)
	var l_track: Array[Vector2i] = [
		Vector2i(cx - 24, cy - 2), Vector2i(cx - 8, cy + 6),
		Vector2i(cx - 8, cy + 12), Vector2i(cx - 24, cy + 4)
	]
	_fill_polygon(img, l_track, track_col)
	var r_track: Array[Vector2i] = [
		Vector2i(cx + 8, cy + 6), Vector2i(cx + 24, cy - 2),
		Vector2i(cx + 24, cy + 4), Vector2i(cx + 8, cy + 12)
	]
	_fill_polygon(img, r_track, track_col)
	
	# 2. 车体甲板 (斜向等距棱角)
	var hull: Array[Vector2i] = [
		Vector2i(cx, cy - 12), Vector2i(cx + 20, cy - 2),
		Vector2i(cx, cy + 8), Vector2i(cx - 20, cy - 2)
	]
	_fill_polygon(img, hull, col_armor)
	var nose: Array[Vector2i] = [
		Vector2i(cx - 20, cy - 2), Vector2i(cx, cy + 8),
		Vector2i(cx, cy + 12), Vector2i(cx - 20, cy + 2)
	]
	_fill_polygon(img, nose, col_armor.darkened(0.28))
	
	# 3. 炮塔 (带顶舱盖的立方体)
	var turret_y := cy - 9
	_fill_diamond(img, cx, turret_y, 12, 6, col_armor.lightened(0.20))
	var turret_side: Array[Vector2i] = [
		Vector2i(cx - 12, turret_y), Vector2i(cx, turret_y + 6),
		Vector2i(cx, turret_y + 11), Vector2i(cx - 12, turret_y + 5)
	]
	_fill_polygon(img, turret_side, col_armor.darkened(0.22))
	
	# 4. 主炮长炮管 (斜向前右)
	var barrel_col := Color(0.14, 0.15, 0.16)
	_draw_line(img, cx + 6, turret_y + 2, cx + 25, turret_y + 11, barrel_col)
	_draw_line(img, cx + 6, turret_y + 3, cx + 25, turret_y + 12, barrel_col)
	img.set_pixel(cx + 25, turret_y + 10, Color.WHITE)
	img.set_pixel(cx + 26, turret_y + 11, Color.WHITE)
	
	img.save_png("res://assets/sprites/units/%s.png" % file_prefix)


func _generate_truck(file_prefix: String, col_cab: Color) -> void:
	var w := 64
	var h := 56
	var cx := 32
	var cy := 36
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	
	_fill_diamond(img, cx + 3, cy + 5, 26, 13, COLOR_SHADOW)
	
	# 后方货厢 (堆满绿色/木质弹药补给箱)
	var box_col := Color(0.60, 0.52, 0.38)
	var box_pts: Array[Vector2i] = [
		Vector2i(cx - 18, cy - 14), Vector2i(cx + 2, cy - 4),
		Vector2i(cx + 2, cy + 4), Vector2i(cx - 18, cy - 6)
	]
	_fill_polygon(img, box_pts, box_col)
	_fill_diamond(img, cx - 8, cy - 12, 12, 6, box_col.lightened(0.22))
	
	# 前方驾驶室 (挡风玻璃高光)
	var cab_pts: Array[Vector2i] = [
		Vector2i(cx, cy - 8), Vector2i(cx + 18, cy + 1),
		Vector2i(cx + 18, cy + 9), Vector2i(cx, cy)
	]
	_fill_polygon(img, cab_pts, col_cab)
	_fill_diamond(img, cx + 8, cy - 6, 9, 5, col_cab.lightened(0.25))
	# 挡风玻璃天蓝色
	img.set_pixel(cx + 6, cy - 5, Color(0.6, 0.85, 1.0))
	img.set_pixel(cx + 7, cy - 5, Color(0.6, 0.85, 1.0))
	
	img.save_png("res://assets/sprites/units/%s.png" % file_prefix)


# ==================== 特效 (体素蘑菇云 / 扬尘) ====================

func _generate_effects() -> void:
	# 1. 蘑菇云大爆炸 fx_explosion.png (参考截图同款体素球烟云+火光)
	var w := 64
	var h := 64
	var cx := 32
	var cy := 38
	var img_exp := Image.create(w, h, false, Image.FORMAT_RGBA8)
	
	var col_smoke_dark := Color(0.32, 0.30, 0.28, 0.95)
	var col_smoke_mid := Color(0.60, 0.55, 0.50, 0.9)
	var col_smoke_light := Color(0.92, 0.88, 0.82, 0.95)
	var col_fire := Color(1.0, 0.65, 0.15, 0.98)
	var col_fire_core := Color(1.0, 0.98, 0.70)
	
	# 地面爆风冲击环
	_fill_diamond(img_exp, cx, cy + 10, 24, 11, Color(0.85, 0.65, 0.35, 0.5))
	_fill_diamond(img_exp, cx, cy + 10, 18, 8, Color(0.95, 0.75, 0.25, 0.7))
	
	# 底部初生火球
	_fill_diamond(img_exp, cx, cy, 15, 10, col_fire)
	_fill_diamond(img_exp, cx, cy - 2, 9, 6, col_fire_core)
	
	# 翻滚上升的三个体素蘑菇烟球
	_fill_diamond(img_exp, cx - 9, cy - 14, 13, 11, col_smoke_dark)
	_fill_diamond(img_exp, cx + 9, cy - 15, 14, 12, col_smoke_mid)
	_fill_diamond(img_exp, cx, cy - 24, 16, 13, col_smoke_light)
	_fill_diamond(img_exp, cx, cy - 27, 11, 8, Color.WHITE)
	
	img_exp.save_png("res://assets/sprites/effects/fx_explosion.png")
	
	# 2. 地面沙尘环 fx_dust.png
	var img_dust := Image.create(48, 32, false, Image.FORMAT_RGBA8)
	var dust_col := Color(0.85, 0.75, 0.55, 0.65)
	_fill_diamond(img_dust, 24, 16, 22, 11, dust_col)
	_fill_diamond(img_dust, 24, 16, 14, 7, Color(0, 0, 0, 0))
	img_dust.save_png("res://assets/sprites/effects/fx_dust.png")
