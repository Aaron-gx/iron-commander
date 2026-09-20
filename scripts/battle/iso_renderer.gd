class_name IsoRenderer
extends RefCounted
## 2.5D 等距视角渲染与坐标系工具类

# 等距菱形瓦片尺寸 (2:1 经典比例)
const ISO_W: int = 64
const ISO_H: int = 32
const HALF_W: int = 32
const HALF_H: int = 16

# 地图原点偏移：确保 (0,0) 开始的所有正向坐标 screen_x >= 0
# 留出左侧和顶部边距，默认适应 40x30 地图
const ORIGIN_X: float = 32.0 * 32.0  # 约 1024 像素，确保西角不会溢出负数
const ORIGIN_Y: float = 48.0         # 顶部边距


## 网格坐标 (gx, gy) 转屏幕像素坐标 (带可选的垂直高度 elevation)
static func grid_to_screen(gx: float, gy: float, elevation: float = 0.0) -> Vector2:
	var sx: float = ORIGIN_X + (gx - gy) * float(HALF_W)
	var sy: float = ORIGIN_Y + (gx + gy) * float(HALF_H) - elevation
	return Vector2(sx, sy)


## 屏幕像素坐标转网格浮点坐标
static func screen_to_grid(screen_pos: Vector2) -> Vector2:
	var sx: float = screen_pos.x - ORIGIN_X
	var sy: float = screen_pos.y - ORIGIN_Y
	var gx: float = (sx / float(HALF_W) + sy / float(HALF_H)) * 0.5
	var gy: float = (sy / float(HALF_H) - sx / float(HALF_W)) * 0.5
	return Vector2(gx, gy)


## 屏幕像素坐标转网格瓦片坐标 (整数)
static func screen_to_grid_tile(screen_pos: Vector2) -> Vector2i:
	var g := screen_to_grid(screen_pos)
	return Vector2i(floori(g.x + 0.5), floori(g.y + 0.5))


## 获取等距菱形的4个顶点偏移向量 (以瓦片中心为原点)
static func get_iso_diamond_points(half_w: float = 32.0, half_h: float = 16.0) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0.0, -half_h),   # 北 (顶)
		Vector2(half_w, 0.0),    # 东 (右)
		Vector2(0.0, half_h),    # 南 (底)
		Vector2(-half_w, 0.0)    # 西 (左)
	])


## 计算指定地图宽高的等距像素包围盒 (用于摄像机限制)
static func calculate_map_bounds(map_w: int, map_h: int) -> Rect2:
	# 四个极端角点的屏幕坐标
	var p_north := grid_to_screen(0, 0)
	var p_east := grid_to_screen(map_w, 0)
	var p_west := grid_to_screen(0, map_h)
	var p_south := grid_to_screen(map_w, map_h)
	
	var min_x: float = minf(minf(p_north.x, p_east.x), minf(p_west.x, p_south.x)) - 64.0
	var max_x: float = maxf(maxf(p_north.x, p_east.x), maxf(p_west.x, p_south.x)) + 64.0
	var min_y: float = minf(minf(p_north.y, p_east.y), minf(p_west.y, p_south.y)) - 64.0
	var max_y: float = maxf(maxf(p_north.y, p_east.y), maxf(p_west.y, p_south.y)) + 128.0
	
	return Rect2(min_x, min_y, max_x - min_x, max_y - min_y)


## 获取渲染深度排序索引 (Y-Sort 权值：越靠南、即 gx+gy 越大，深度越深)
static func get_depth_sort(gx: int, gy: int, sub_layer: int = 0) -> int:
	return (gx + gy) * 10 + clampi(sub_layer, 0, 9)
