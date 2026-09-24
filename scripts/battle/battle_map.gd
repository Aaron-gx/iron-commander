class_name BattleMap
extends Node2D
## 40x30 战术地图：地形网格 + 程序化 2.5D 绘制

const IsoRenderer = preload("res://scripts/battle/iso_renderer.gd")
const SpriteLoader = preload("res://scripts/battle/sprite_loader.gd")

const TILE := 48
const MAP_W := 40
const MAP_H := 30

var grid: Array[int] = []
var terrains: Array[TerrainDef] = []
var terrain_index := {}
var deploy_zone := Rect2i()
var show_deploy_overlay := false
var rng := RandomNumberGenerator.new()
var scenario_id := ""

## 大战场叙事层：不参与寻路，只负责地标、火场与水面编队的动态表现。
var landmarks := {}
var fire_zones: Array[Vector2i] = []
var watercraft: Array[Vector2i] = []

## 工事系统：tile -> {"type": "sandbag"/"trench"/"mine", "team": int}
var forts := {}
var fort_clear_progress := {}

const FORT_INFO := {
	"sandbag": {"name": "沙袋工事", "defense": 25, "vehicle_cost": 2.0},
	"trench": {"name": "战壕", "defense": 40, "vehicle_cost": 6.0},
	"mine": {"name": "雷场", "defense": 0, "vehicle_cost": 1.0},
}


func _ready() -> void:
	z_index = -10
	terrains = DataLoader.get_all_terrains()
	for i in terrains.size():
		terrain_index[terrains[i].id] = i
	grid.resize(MAP_W * MAP_H)
	_fill("grass")


var _fort_redraw_timer := 0.0


func _process(delta: float) -> void:
	_fort_redraw_timer -= delta
	if _fort_redraw_timer <= 0.0:
		# 桥头堡场景需要让河面、硝烟、探照灯与空中编队持续活动。
		_fort_redraw_timer = 0.12 if scenario_id == "bridgehead" else 0.4
		queue_redraw()


func setup(seed_value: int, random_map: bool, scenario: String = "") -> void:
	rng.seed = seed_value
	scenario_id = scenario
	landmarks.clear()
	fire_zones.clear()
	watercraft.clear()
	if scenario == "bridgehead":
		_build_bridgehead()
	elif scenario == "sym_battlefield":
		_build_symmetric()
	elif random_map:
		_build_random()
	else:
		_build_training_ground()
	queue_redraw()


# ==================== 地图构建 ====================

func _fill(terrain_id: String) -> void:
	var idx: int = terrain_index.get(terrain_id, 0)
	for i in grid.size():
		grid[i] = idx


func _set_tile(x: int, y: int, terrain_id: String) -> void:
	if x < 0 or y < 0 or x >= MAP_W or y >= MAP_H:
		return
	if not terrain_index.has(terrain_id):
		return
	grid[y * MAP_W + x] = terrain_index[terrain_id]


func _get_tile(x: int, y: int) -> String:
	return terrains[grid[y * MAP_W + x]].id


func _blob(cx: float, cy: float, rx: float, ry: float, terrain_id: String, jitter := 0.35) -> void:
	for y in range(int(cy - ry) - 1, int(cy + ry) + 2):
		for x in range(int(cx - rx) - 1, int(cx + rx) + 2):
			var dx := (x - cx) / maxf(rx, 0.001)
			var dy := (y - cy) / maxf(ry, 0.001)
			var d := sqrt(dx * dx + dy * dy)
			if d <= 1.0 + rng.randf() * jitter - jitter * 0.5:
				_set_tile(x, y, terrain_id)


func _road_h(y: int, x0: int, x1: int) -> void:
	for x in range(x0, x1 + 1):
		_set_tile(x, y, "road")


func _road_v(x: int, y0: int, y1: int) -> void:
	for y in range(y0, y1 + 1):
		_set_tile(x, y, "road")


## 训练场：手工设计的 40x30 测试地图
func _build_training_ground() -> void:
	_fill("grass")
	# 平原开阔地
	_blob(14.0, 15.0, 7.0, 5.0, "plain", 0.2)
	_blob(33.0, 24.0, 6.0, 4.0, "plain", 0.2)
	_blob(5.0, 24.0, 5.0, 4.0, "plain", 0.2)
	# 公路十字
	_road_h(15, 0, MAP_W - 1)
	_road_v(20, 2, MAP_H - 3)
	# 村庄（敌军防守要点）
	for y in range(9, 14):
		for x in range(25, 30):
			if (x + y) % 3 != 0:
				_set_tile(x, y, "building")
	# 森林
	_blob(9.5, 8.5, 2.5, 2.0, "forest")
	_blob(10.5, 21.5, 2.5, 2.2, "forest")
	_blob(30.0, 21.0, 2.8, 2.0, "forest")
	_blob(28.0, 6.0, 2.0, 1.6, "forest")
	_blob(17.5, 10.5, 1.8, 1.5, "forest")
	# 高地与丘陵
	_blob(16.0, 4.5, 1.6, 1.3, "highland", 0.1)
	_blob(15.0, 24.5, 1.8, 1.4, "hill", 0.1)
	_blob(26.0, 17.0, 1.6, 1.2, "hill", 0.1)
	_blob(6.0, 15.0, 1.4, 1.2, "hill", 0.1)
	# 清理部署区
	for y in MAP_H:
		for x in range(1, 8):
			if _get_tile(x, y) != "road":
				_set_tile(x, y, "grass")


## 对称战场（PvP 专用）：以中线为轴左右镜像，红蓝两侧地形与部署区完全对称。
func _build_symmetric() -> void:
	_build_training_ground()
	# 右半区复制左半区的镜像，保证任何地形都是成对出现
	for y in MAP_H:
		for x in range(MAP_W / 2, MAP_W):
			grid[y * MAP_W + x] = grid[y * MAP_W + (MAP_W - 1 - x)]
	# 清理两侧部署区（保持对称）
	for y in MAP_H:
		for x in range(1, 7):
			if _get_tile(x, y) != "road":
				_set_tile(x, y, "grass")
			var mx := MAP_W - 1 - x
			if _get_tile(mx, y) != "road":
				_set_tile(mx, y, "grass")
	# 中央双线公路：行军主轴，本身左右对称
	_road_v(MAP_W / 2 - 1, 2, MAP_H - 3)
	_road_v(MAP_W / 2, 2, MAP_H - 3)


## 随机地图
func _build_random() -> void:
	_fill("grass")
	_blob(10.0, 8.0, 6.0, 5.0, "plain", 0.3)
	_blob(30.0, 20.0, 7.0, 5.0, "plain", 0.3)
	_blob(20.0, 15.0, 8.0, 6.0, "plain", 0.3)
	# 蜿蜒公路
	var ry := 13 + rng.randi_range(-3, 3)
	_road_h(ry, 0, MAP_W - 1)
	_road_h(clampi(ry + rng.randi_range(3, 6), 8, 22), 0, MAP_W - 1)
	_road_v(rng.randi_range(17, 23), 3, MAP_H - 4)
	# 森林群
	for i in rng.randi_range(4, 6):
		_blob(rng.randf_range(12, 34), rng.randf_range(4, 26), rng.randf_range(1.8, 3.0), rng.randf_range(1.5, 2.4), "forest")
	# 高地与丘陵
	for i in rng.randi_range(2, 3):
		_blob(rng.randf_range(12, 28), rng.randf_range(4, 26), rng.randf_range(1.2, 1.8), rng.randf_range(1.0, 1.5), "highland", 0.1)
	for i in rng.randi_range(2, 4):
		_blob(rng.randf_range(8, 32), rng.randf_range(4, 26), rng.randf_range(1.4, 2.0), rng.randf_range(1.2, 1.8), "hill", 0.15)
	# 村庄（中部偏东）
	var vx := rng.randi_range(24, 31)
	var vy := rng.randi_range(7, 16)
	for y in range(vy, vy + 4):
		for x in range(vx, vx + 4):
			if (x + y) % 3 != 0:
				_set_tile(x, y, "building")
	# 清理部署区
	for y in MAP_H:
		for x in range(1, 8):
			if _get_tile(x, y) != "road":
				_set_tile(x, y, "grass")
		for x2 in range(MAP_W - 8, MAP_W - 1):
			if _get_tile(x2, y) != "road":
				_set_tile(x2, y, "grass")


## 渡河战役：以 3A 大战场构图重制。
## 西岸山地集团军 -> 河谷三桥 -> 东岸要塞都市，形成清晰的远中近三层战线。
func _build_bridgehead() -> void:
	_fill("grass")
	forts.clear()
	fort_clear_progress.clear()

	# 1. 西岸：山地集团军出击阵地与松林峡谷。
	_blob(4.5, 5.0, 5.5, 4.6, "highland", 0.08)
	_blob(5.5, 24.5, 6.2, 4.8, "highland", 0.08)
	_blob(11.0, 4.0, 4.4, 3.0, "hill", 0.12)
	_blob(11.0, 25.5, 4.5, 3.0, "hill", 0.12)
	_blob(12.0, 15.0, 5.5, 7.0, "plain", 0.16)
	_blob(8.5, 7.0, 3.5, 2.8, "forest", 0.22)
	_blob(9.0, 22.5, 3.8, 3.0, "forest", 0.22)
	_blob(14.0, 3.0, 2.5, 2.0, "forest", 0.18)
	_blob(14.0, 27.0, 2.5, 2.0, "forest", 0.18)

	# 2. 贯穿战区的三条装甲走廊与纵向补给线。
	for road_y in [6, 15, 24]:
		_road_h(road_y, 0, MAP_W - 1)
		_road_h(road_y + 1, 4, 37)
	_road_v(8, 3, 27)
	_road_v(26, 3, 27)
	_road_v(31, 4, 26)
	_road_v(36, 5, 25)

	# 3. 中部宽阔河谷：五格水面、轻微蛇形，两岸留出滩头纵深。
	for y in MAP_H:
		var x_offset := int(round(sin(float(y) * 0.34) * 1.25))
		var r_start := clampi(18 + x_offset, 17, 19)
		for x in range(r_start, r_start + 5):
			_set_tile(x, y, "water")

	# 4. 三座可通行大桥：北侧快速桥、中央重装桥、南侧保障桥。
	for bridge_band in [Vector2i(6, 7), Vector2i(14, 16), Vector2i(23, 24)]:
		for by in range(bridge_band.x, bridge_band.y + 1):
			for bx in range(16, 25):
				_set_tile(bx, by, "bridge")

	# 5. 东岸要塞都市：道路是战术走廊，建筑群形成可争夺街区。
	for city_y in range(3, 28):
		for city_x in range(24, 40):
			var is_road := city_y in [6, 7, 11, 15, 16, 20, 24, 25] or city_x in [26, 31, 36]
			var urban_density := (city_x * 7 + city_y * 11) % 5
			if not is_road and urban_density <= 2:
				_set_tile(city_x, city_y, "building")
	# 城市边缘高地、防空阵地与林带，避免整张图只剩规则街区。
	_blob(34.5, 3.2, 4.5, 2.5, "highland", 0.08)
	_blob(35.0, 26.5, 4.8, 2.6, "highland", 0.08)
	_blob(28.0, 4.0, 2.4, 1.8, "forest", 0.16)
	_blob(29.0, 26.0, 2.5, 1.8, "forest", 0.16)
	# 重铺城市主干道，保证载具始终有穿插空间。
	for road_y in [6, 15, 24]:
		_road_h(road_y, 23, MAP_W - 1)
		_road_h(road_y + 1, 23, MAP_W - 1)
	for road_x in [26, 31, 36]:
		_road_v(road_x, 3, 27)

	# 6. 具有识别度的战区地标，参考图中的塔楼、雷达站和山脊炮台。
	landmarks = {
		Vector2i(8, 12): "allied_hq",
		Vector2i(25, 12): "bridge_bunker",
		Vector2i(25, 18): "bridge_bunker",
		Vector2i(30, 9): "radar",
		Vector2i(33, 13): "city_tower",
		Vector2i(34, 17): "city_tower",
		Vector2i(37, 11): "command_tower",
		Vector2i(37, 20): "industrial",
		Vector2i(35, 3): "gun_battery",
		Vector2i(36, 26): "gun_battery",
	}
	for landmark_tile in landmarks.keys():
		if landmarks[landmark_tile] not in ["gun_battery"]:
			_set_tile(landmark_tile.x, landmark_tile.y, "building")

	# 7. 动态战争叙事：城内多点燃烧，河面有巡逻艇和登陆艇穿插。
	fire_zones = [
		Vector2i(25, 8), Vector2i(28, 13), Vector2i(31, 18),
		Vector2i(34, 9), Vector2i(37, 16), Vector2i(35, 23),
	]
	watercraft = [Vector2i(19, 2), Vector2i(21, 10), Vector2i(19, 20), Vector2i(21, 28)]

	# 8. 工事系统预设：B 桥头堡环形阵地、沙袋与反坦克雷场。
	# 桥头战壕防线
	for ty in range(11, 20):
		if ty not in [14, 15, 16]:
			forts[Vector2i(24, ty)] = {"type": "trench", "team": 1}
	# 桥头掩体沙袋
	forts[Vector2i(23, 13)] = {"type": "sandbag", "team": 1}
	forts[Vector2i(23, 17)] = {"type": "sandbag", "team": 1}
	# 两翼浅滩雷场
	forts[Vector2i(23, 9)] = {"type": "mine", "team": 1}
	forts[Vector2i(23, 10)] = {"type": "mine", "team": 1}
	forts[Vector2i(23, 20)] = {"type": "mine", "team": 1}
	forts[Vector2i(23, 21)] = {"type": "mine", "team": 1}

	# 9. 我方西岸部署区清理；保留高地轮廓，但清除阻塞物。
	for y in MAP_H:
		for x in range(1, 8):
			if _get_tile(x, y) not in ["road", "highland", "hill"]:
				_set_tile(x, y, "grass")


# ==================== 查询接口 ====================

func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < MAP_W and c.y < MAP_H


func is_walkable(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	return terrain_at(c).move_cost < 100.0


func is_walkable_for(c: Vector2i, vehicle: bool) -> bool:
	if not in_bounds(c):
		return false
	var t := terrain_at(c)
	if vehicle:
		return t.move_cost_vehicle < 100.0
	return t.move_cost < 100.0


# ==================== 工事接口 ====================

func fort_at(c: Vector2i) -> String:
	var f: Dictionary = forts.get(c, {})
	return f.get("type", "")


func fort_data(c: Vector2i) -> Dictionary:
	return forts.get(c, {})


func fort_team(c: Vector2i) -> int:
	return int(forts.get(c, {}).get("team", -1))


func is_friendly_fort(c: Vector2i, team: int) -> bool:
	return fort_team(c) == team


func add_fort(c: Vector2i, fort_type: String, team: int) -> void:
	if not in_bounds(c) or not FORT_INFO.has(fort_type):
		return
	forts[c] = {"type": fort_type, "team": team}
	fort_clear_progress.erase(c)
	queue_redraw()


func remove_fort(c: Vector2i) -> void:
	forts.erase(c)
	fort_clear_progress.erase(c)
	queue_redraw()


## 工事防御加成（战壕专家技能可提升）
var fort_def_bonus := 0


func fort_defense(c: Vector2i) -> int:
	if not forts.has(c):
		return 0
	return int(FORT_INFO[forts[c]["type"]]["defense"]) + fort_def_bonus


func world_to_tile(p: Vector2) -> Vector2i:
	return IsoRenderer.screen_to_grid_tile(p)


func tile_center(c: Vector2i) -> Vector2:
	return IsoRenderer.grid_to_screen(c.x, c.y)


func terrain_at(c: Vector2i) -> TerrainDef:
	if not in_bounds(c):
		return terrains[0]
	return terrains[grid[c.y * MAP_W + c.x]]


func terrain_at_world(p: Vector2) -> TerrainDef:
	return terrain_at(world_to_tile(p))


func move_cost(c: Vector2i) -> float:
	return terrain_at(c).move_cost


func move_cost_for(c: Vector2i, vehicle: bool) -> float:
	var t := terrain_at(c)
	var cost: float = t.move_cost_vehicle if vehicle else t.move_cost
	if vehicle and forts.has(c):
		cost *= float(FORT_INFO[forts[c]["type"]]["vehicle_cost"])
	return cost


func move_cost_world(p: Vector2) -> float:
	return terrain_at_world(p).move_cost


func height_at(c: Vector2i) -> int:
	return terrain_at(c).height


func defense_at(c: Vector2i) -> int:
	return terrain_at(c).defense_bonus + fort_defense(c)


func map_pixel_size() -> Vector2:
	return IsoRenderer.calculate_map_bounds(MAP_W, MAP_H).size


func get_map_bounds() -> Rect2:
	return IsoRenderer.calculate_map_bounds(MAP_W, MAP_H)


func find_path_world(from: Vector2, to: Vector2, vehicle := false) -> Array[Vector2]:
	var tiles := PathFinder.find_path_tiles(self, world_to_tile(from), world_to_tile(to), vehicle)
	var waypoints: Array[Vector2] = []
	for t in tiles:
		waypoints.append(tile_center(t))
	if waypoints.size() > 0:
		waypoints[0] = from
		waypoints[-1] = to
	return waypoints


# ==================== 2.5D 等距绘制 ====================

static func _hash2(x: int, y: int) -> float:
	var h := (x * 73856093) ^ (y * 19349663)
	h = (h ^ (h >> 13)) * 1274126177
	return float(absi(h) % 10000) / 10000.0


func _draw() -> void:
	if scenario_id == "bridgehead":
		_draw_grand_battlefield_backdrop()
		_draw_reference_world_details()
		if show_deploy_overlay:
			_draw_deploy_overlay()
		_draw_battlefield_atmosphere()
		return

	# 按照 Y-Sort 深度顺序（从北到南、x+y 递增）遍历并绘制每个网格
	var max_d := MAP_W + MAP_H - 1
	for d in max_d:
		var min_x := maxi(0, d - (MAP_H - 1))
		var max_x := mini(MAP_W - 1, d)
		for x in range(min_x, max_x + 1):
			var y := d - x
			_draw_iso_cell(x, y)

	# 第二遍：崖壁立面。必须在全部地面绘制完成之后再画，
	# 否则会被南侧相邻瓦片覆盖，高地就会"塌"成平地。
	for d in max_d:
		var cmin_x := maxi(0, d - (MAP_H - 1))
		var cmax_x := mini(MAP_W - 1, d)
		for x in range(cmin_x, cmax_x + 1):
			var y := d - x
			var th := terrains[grid[y * MAP_W + x]].height
			if th > 0:
				_draw_cliff_edges(Vector2i(x, y), th)

	# 部署区高亮
	if show_deploy_overlay:
		_draw_deploy_overlay()

	# 工事掩体（再次确保上层显示）
	for c in forts.keys():
		_draw_fort_iso(c, forts[c])

	if scenario_id == "bridgehead":
		_draw_battlefield_atmosphere()


func _draw_iso_cell(x: int, y: int) -> void:
	var c := Vector2i(x, y)
	var pos := tile_center(c)
	var t := terrains[grid[y * MAP_W + x]]
	# 地面、河流、道路已经由连续战区底图统一绘制；这里仅保留可交互场景物。
	match t.id:
		"building":
			if landmarks.has(c):
				_draw_landmark(pos, String(landmarks[c]), x, y)
			else:
				_draw_building_voxel(pos, x, y)
		"forest":
			_draw_nature_prop(pos, x, y)
		"highland", "hill":
			_draw_nature_prop(pos, x, y)
		"bridge":
			_draw_bridge_support(pos, x, y)

	# 山脊炮台不占据建筑格，仍然叠加在高地之上。
	if landmarks.has(c) and String(landmarks[c]) == "gun_battery":
		_draw_landmark(pos, "gun_battery", x, y)


func _draw_continuous_battlefield() -> void:
	## 连续地表层：没有可见格线，只有自然地形、道路、河谷与城区。
	var nw := tile_center(Vector2i(0, 0))
	var ne := tile_center(Vector2i(MAP_W, 0))
	var se := tile_center(Vector2i(MAP_W, MAP_H))
	var sw := tile_center(Vector2i(0, MAP_H))
	draw_colored_polygon(PackedVector2Array([
		nw - Vector2(90, 0), ne + Vector2(90, 0), se + Vector2(90, 40), sw - Vector2(90, 40)
	]), Color("405d43"))

	# 西岸山地与河谷开阔地，使用多边形色块而不是逐格贴图。
	_draw_terrain_patch([Vector2(280, 220), Vector2(720, 180), Vector2(920, 330), Vector2(730, 520), Vector2(320, 470)], Color("536b4a"))
	_draw_terrain_patch([Vector2(250, 650), Vector2(650, 590), Vector2(900, 780), Vector2(670, 1010), Vector2(290, 930)], Color("4a6745"))
	_draw_terrain_patch([Vector2(720, 380), Vector2(1160, 280), Vector2(1350, 520), Vector2(1120, 760), Vector2(760, 680)], Color("6d814e"))
	_draw_terrain_patch([Vector2(1460, 190), Vector2(1870, 260), Vector2(2070, 460), Vector2(1820, 610), Vector2(1490, 490)], Color("516747"))
	_draw_terrain_patch([Vector2(1530, 720), Vector2(1950, 610), Vector2(2190, 800), Vector2(1980, 1050), Vector2(1570, 980)], Color("4d6345"))

	# 河谷主河道，平滑曲线贯穿战区；桥和道路稍后绘制在水面上方。
	var river: PackedVector2Array = []
	var river_shadow: PackedVector2Array = []
	for y in range(-2, MAP_H + 3, 2):
		var gx := 19.5 + sin(float(y) * 0.34) * 1.25
		var p := tile_center(Vector2(gx, y))
		river.append(p + Vector2(82, 0))
		river_shadow.append(p - Vector2(82, 0))
	river_shadow.reverse()
	river.append_array(river_shadow)
	draw_colored_polygon(river, Color("285f78"))
	# 水面反光带与流向线，保持自然宽面而非蓝色格子。
	for i in 7:
		var wave: PackedVector2Array = []
		for y in range(0, MAP_H + 1, 3):
			var gx := 19.5 + sin(float(y) * 0.34) * 1.25
			var p := tile_center(Vector2(gx, y)) + Vector2(-54 + i * 18, 0)
			wave.append(p + Vector2(sin(float(y) * 0.8 + i) * 8.0, 0))
		draw_polyline(wave, Color(0.42, 0.76, 0.84, 0.27), 2.0, true)

	# 城市基底：连续灰褐地面，建筑物从地表“长出来”。
	var city := PackedVector2Array([
		tile_center(Vector2i(23, 1)), tile_center(Vector2i(40, 1)),
		tile_center(Vector2i(40, 29)), tile_center(Vector2i(23, 29))
	])
	draw_colored_polygon(city, Color(0.24, 0.28, 0.28, 0.78))
	# 道路网：宽路肩 + 深色沥青，不再沿每格描边。
	for road_y in [6, 15, 24]:
		_draw_world_road(tile_center(Vector2i(0, road_y)), tile_center(Vector2i(MAP_W, road_y)), 34.0)
		_draw_world_road(tile_center(Vector2i(0, road_y + 1)), tile_center(Vector2i(MAP_W, road_y + 1)), 20.0)
	for road_x in [8, 26, 31, 36]:
		_draw_world_road(tile_center(Vector2i(road_x, 2)), tile_center(Vector2i(road_x, 28)), 24.0)
	# 三座大桥作为连续工程结构，桥墩由局部节点补上。
	for bridge_y in [6, 15, 24]:
		_draw_world_road(tile_center(Vector2i(16, bridge_y)), tile_center(Vector2i(24, bridge_y)), 42.0, Color("3e4b50"))
		_draw_world_road(tile_center(Vector2i(16, bridge_y)), tile_center(Vector2i(24, bridge_y)), 3.0, Color("d5b652"))

	# 自然边界线、土坡和少量战损，增加真实地表细节。
	for i in 28:
		var gx := 2 + (i * 17) % 36
		var gy := 2 + (i * 11) % 26
		var p := tile_center(Vector2i(gx, gy))
		draw_line(p + Vector2(-10, 4), p + Vector2(12, -3), Color(0.16, 0.24, 0.16, 0.26), 2.0)
		if i % 4 == 0:
			draw_circle(p + Vector2(8, 2), 3.0, Color(0.15, 0.12, 0.09, 0.28))


func _draw_terrain_patch(points: Array, col: Color) -> void:
	var poly := PackedVector2Array()
	for p in points:
		poly.append(p)
	draw_colored_polygon(poly, col)


func _draw_world_road(a: Vector2, b: Vector2, width: float, col := Color("4c5555")) -> void:
	draw_line(a, b, Color(0.16, 0.18, 0.17, 0.72), width + 8.0, true)
	draw_line(a, b, col, width, true)
	# 路肩虚线让玩家读出道路方向，但不恢复棋盘格。
	var dir := (b - a).normalized()
	var normal := Vector2(-dir.y, dir.x)
	for i in range(1, 12):
		var p := a.lerp(b, float(i) / 12.0)
		draw_line(p - normal * 2.0, p + normal * 2.0, Color(0.82, 0.68, 0.24, 0.80), 2.0)


## 大地图北侧的战略纵深：天空、雪山与雾谷只负责构图，不遮挡可玩区域。
func _draw_grand_battlefield_backdrop() -> void:
	# 多层色带模拟冷色天空渐变，覆盖镜头拉远后原本裸露的灰色背景。
	draw_rect(Rect2(-1800, -1200, 6400, 3000), Color("101b24"))
	var sky_rect := Rect2(-1800, -1200, 6400, 1320)
	draw_rect(sky_rect, Color("172d42"))
	for i in 8:
		var band := Rect2(-1800, -1200 + i * 165, 6400, 166)
		var col := Color(0.19 + i * 0.018, 0.32 + i * 0.018, 0.44 + i * 0.015, 1.0)
		draw_rect(band, col)

	# 远山与雪线，峰顶错落形成参考图中的超宽山脉天际线。
	# 山体向下偏移到镜头视域内，山脚由地图本体自然遮挡。
	draw_set_transform(Vector2(0, 180), 0.0, Vector2.ONE)
	var ridge_back := PackedVector2Array([
		Vector2(-1600, 118), Vector2(-1600, -80), Vector2(-1150, -350),
		Vector2(-760, -120), Vector2(-330, -430), Vector2(40, -130),
		Vector2(430, -510), Vector2(780, -170), Vector2(1120, -560),
		Vector2(1430, -210), Vector2(1810, -470), Vector2(2190, -140),
		Vector2(2600, -420), Vector2(3100, -90), Vector2(3600, -330),
		Vector2(4200, -80), Vector2(4600, 118)
	])
	draw_colored_polygon(ridge_back, Color("52677a"))
	var ridge_front := PackedVector2Array([
		Vector2(-1600, 128), Vector2(-1600, 42), Vector2(-1120, -110),
		Vector2(-760, 12), Vector2(-380, -170), Vector2(40, 20),
		Vector2(420, -215), Vector2(720, -15), Vector2(1080, -265),
		Vector2(1390, -30), Vector2(1740, -195), Vector2(2070, 5),
		Vector2(2460, -175), Vector2(2830, 15), Vector2(3300, -150),
		Vector2(3820, 12), Vector2(4300, -105), Vector2(4600, 128)
	])
	draw_colored_polygon(ridge_front, Color("2d4558"))
	# 雪冠使用简洁折面，远景不抢夺单位识别度。
	for peak in [Vector2(-330, -430), Vector2(430, -510), Vector2(1120, -560), Vector2(1810, -470), Vector2(2600, -420)]:
		draw_colored_polygon(PackedVector2Array([
			peak, peak + Vector2(-105, 94), peak + Vector2(-28, 65),
			peak + Vector2(8, 96), peak + Vector2(54, 58), peak + Vector2(122, 112)
		]), Color(0.86, 0.91, 0.94, 0.82))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 山脚雾带和远处城市剪影，补足战场纵深。
	draw_colored_polygon(PackedVector2Array([
		Vector2(-1600, 58), Vector2(-1100, 14), Vector2(-620, 50), Vector2(-120, 20),
		Vector2(390, 62), Vector2(920, 18), Vector2(1480, 55), Vector2(2040, 22),
		Vector2(2600, 64), Vector2(3200, 20), Vector2(3820, 58), Vector2(4600, 30),
		Vector2(4600, 115), Vector2(-1600, 115)
	]), Color(0.74, 0.82, 0.87, 0.10))
	for i in 24:
		var bx := -500.0 + float(i) * 190.0
		var bh := 22.0 + float((i * 17) % 52)
		draw_rect(Rect2(bx, 92.0 - bh, 74.0, bh), Color(0.10, 0.18, 0.23, 0.68))


func _draw_reference_world_details() -> void:
	## 世界本身来自连续战场画面；这里只添加不暴露导航网格的动态战术信息。
	# 三座桥头的非网格化控制区标识。
	for bridge_y in [6, 15, 24]:
		var p := tile_center(Vector2i(23, bridge_y))
		draw_circle(p, 22.0, Color(0.95, 0.35, 0.20, 0.10))
		draw_arc(p, 22.0, 0.0, TAU, 40, Color(0.95, 0.42, 0.26, 0.55), 2.0)
		draw_line(p + Vector2(-7, 0), p + Vector2(7, 0), Color(1.0, 0.74, 0.42, 0.75), 2.0)
		draw_line(p + Vector2(0, -7), p + Vector2(0, 7), Color(1.0, 0.74, 0.42, 0.75), 2.0)

	# 关键目标只绘制轻量旗帜/信标；建筑、土地、山体、道路都属于真实背景场景。
	for c in [Vector2i(30, 9), Vector2i(37, 11), Vector2i(37, 20)]:
		var p := tile_center(c)
		draw_line(p, p + Vector2(0, -36), Color(0.78, 0.84, 0.86, 0.88), 2.0)
		draw_colored_polygon(PackedVector2Array([
			p + Vector2(2, -35), p + Vector2(22, -28), p + Vector2(2, -20)
		]), Color(0.82, 0.16, 0.12, 0.85))
		draw_circle(p, 5.0, Color(1.0, 0.42, 0.22, 0.55))


func _draw_landmark(pos: Vector2, kind: String, x: int, y: int) -> void:
	match kind:
		"command_tower":
			_draw_iso_block(pos, 25.0, 88.0, Color("394957"), Color("536777"), Color("718394"))
			_draw_iso_block(pos - Vector2(0, 72), 18.0, 24.0, Color("3f5060"), Color("607486"), Color("8394a2"))
			draw_line(pos + Vector2(0, -106), pos + Vector2(0, -143), Color("c7d5de"), 3.0)
			draw_line(pos + Vector2(-11, -128), pos + Vector2(11, -128), Color("c7d5de"), 2.0)
			draw_colored_polygon(PackedVector2Array([
				pos + Vector2(3, -121), pos + Vector2(27, -114), pos + Vector2(3, -104)
			]), Color("d64a3d"))
			_draw_window_rows(pos, 4, 78.0)
		"city_tower":
			var h := 58.0 + float((x * 13 + y * 7) % 24)
			_draw_iso_block(pos, 24.0, h, Color("4b555c"), Color("68737a"), Color("879096"))
			_draw_window_rows(pos, 3, h - 8.0)
		"radar":
			_draw_iso_block(pos, 22.0, 28.0, Color("46525a"), Color("64737d"), Color("87949a"))
			draw_line(pos + Vector2(0, -28), pos + Vector2(0, -54), Color("c4d0d5"), 2.0)
			draw_arc(pos + Vector2(0, -58), 17.0, PI * 0.05, PI * 0.95, 16, Color("d6e2e7"), 4.0)
			draw_line(pos + Vector2(-16, -63), pos + Vector2(13, -53), Color("849ba7"), 2.0)
		"industrial":
			_draw_iso_block(pos, 27.0, 38.0, Color("544a43"), Color("6f6257"), Color("897a6c"))
			for off_x in [-12.0, 12.0]:
				draw_rect(Rect2(pos + Vector2(off_x - 5, -86), Vector2(10, 55)), Color("3d4549"))
				draw_rect(Rect2(pos + Vector2(off_x - 7, -90), Vector2(14, 7)), Color("77848a"))
		"allied_hq":
			_draw_iso_block(pos, 28.0, 38.0, Color("2d4857"), Color("416475"), Color("628295"))
			draw_line(pos + Vector2(0, -39), pos + Vector2(0, -75), Color("a9c8d7"), 2.0)
			draw_colored_polygon(PackedVector2Array([
				pos + Vector2(2, -73), pos + Vector2(28, -63), pos + Vector2(2, -54)
			]), Color("3aaee8"))
		"bridge_bunker":
			_draw_iso_block(pos, 27.0, 23.0, Color("47483f"), Color("68695c"), Color("838575"))
			draw_rect(Rect2(pos.x - 15, pos.y - 20, 30, 5), Color("171b1c"))
		"gun_battery":
			draw_circle(pos + Vector2(0, -4), 17.0, Color(0.18, 0.20, 0.19, 0.75))
			draw_circle(pos + Vector2(0, -8), 10.0, Color("4d5955"))
			draw_line(pos + Vector2(-3, -10), pos + Vector2(-28, -25), Color("20282a"), 6.0)


func _draw_iso_block(pos: Vector2, half_width: float, height: float, left: Color, right: Color, roof: Color) -> void:
	var half_depth := half_width * 0.45
	var top := pos - Vector2(0, height)
	draw_colored_polygon(PackedVector2Array([
		pos + Vector2(-half_width, 0), pos + Vector2(0, half_depth),
		top + Vector2(0, half_depth), top + Vector2(-half_width, 0)
	]), left)
	draw_colored_polygon(PackedVector2Array([
		pos + Vector2(0, half_depth), pos + Vector2(half_width, 0),
		top + Vector2(half_width, 0), top + Vector2(0, half_depth)
	]), right)
	draw_colored_polygon(PackedVector2Array([
		top + Vector2(0, -half_depth), top + Vector2(half_width, 0),
		top + Vector2(0, half_depth), top + Vector2(-half_width, 0)
	]), roof)


func _draw_window_rows(pos: Vector2, rows: int, max_height: float) -> void:
	for row in rows:
		var wy := pos.y - 18.0 - float(row) * (max_height / maxf(float(rows), 1.0))
		draw_line(Vector2(pos.x - 18, wy), Vector2(pos.x - 5, wy + 5), Color(0.45, 0.77, 0.91, 0.72), 2.0)
		draw_line(Vector2(pos.x + 5, wy + 5), Vector2(pos.x + 18, wy), Color(0.45, 0.77, 0.91, 0.58), 2.0)


func _draw_battlefield_atmosphere() -> void:
	var t := Time.get_ticks_msec() / 1000.0

	# 水面编队：巡逻艇、登陆艇与尾流。
	for i in watercraft.size():
		var base := tile_center(watercraft[i])
		var drift := Vector2(sin(t * 0.35 + i) * 7.0, cos(t * 0.28 + i) * 3.0)
		var p := base + drift
		draw_line(p + Vector2(-34, 9), p + Vector2(-8, 3), Color(0.78, 0.91, 0.97, 0.42), 2.0)
		draw_line(p + Vector2(-29, 13), p + Vector2(-4, 5), Color(0.78, 0.91, 0.97, 0.24), 1.0)
		draw_colored_polygon(PackedVector2Array([
			p + Vector2(-14, -2), p + Vector2(13, -6), p + Vector2(19, 1), p + Vector2(-9, 8)
		]), Color("26343d"))
		draw_rect(Rect2(p + Vector2(-1, -13), Vector2(10, 8)), Color("5e7078"))
		draw_line(p + Vector2(5, -13), p + Vector2(5, -23), Color("b8c6cb"), 1.5)

	# 城区火场和浓烟。多层半透明烟团随时间轻微摆动。
	for i in fire_zones.size():
		var p := tile_center(fire_zones[i])
		var pulse := 0.78 + sin(t * 5.0 + i * 1.9) * 0.22
		draw_circle(p + Vector2(0, -9), 8.0 * pulse, Color(1.0, 0.28, 0.04, 0.78))
		draw_circle(p + Vector2(2, -15), 5.0 * pulse, Color(1.0, 0.72, 0.16, 0.92))
		for s in 5:
			var sway := sin(t * 0.9 + i * 2.1 + s) * (4.0 + s * 1.4)
			var smoke_p := p + Vector2(sway, -25.0 - s * 13.0)
			var smoke_col := Color(0.08, 0.10, 0.11, 0.30 - s * 0.035)
			draw_circle(smoke_p, 12.0 + s * 3.5, smoke_col)

	# 空中编队和导弹航迹，强化“海陆空同时交战”的大战场叙事。
	for i in 3:
		var phase := fmod(t * (34.0 + i * 4.0) + i * 610.0, 2500.0)
		var jet := Vector2(-160.0 + phase, 150.0 + i * 58.0)
		draw_line(jet - Vector2(165, 42), jet - Vector2(18, 5), Color(0.88, 0.94, 0.98, 0.24), 2.0)
		draw_colored_polygon(PackedVector2Array([
			jet + Vector2(-18, 1), jet + Vector2(-5, -4), jet + Vector2(0, -14),
			jet + Vector2(5, -4), jet + Vector2(20, 1), jet + Vector2(4, 4),
			jet + Vector2(0, 12), jet + Vector2(-4, 4)
		]), Color(0.09, 0.13, 0.16, 0.92))
	for i in 4:
		var origin := tile_center(Vector2i(29 + i * 2, 5 + i * 5))
		var streak := 30.0 + fmod(t * 24.0 + i * 31.0, 70.0)
		draw_line(origin - Vector2(streak * 2.2, streak * 0.72), origin, Color(0.96, 0.82, 0.60, 0.48), 2.0)
		draw_circle(origin, 2.5, Color(1.0, 0.55, 0.16, 0.9))


## 弹坑散布规则：公路/城镇/水面不留弹坑，其余地形按坐标哈希稀疏分布
func _should_scorch(c: Vector2i, terrain_id: String) -> bool:
	if terrain_id == "road" or terrain_id == "building" or terrain_id == "water" or terrain_id == "bridge":
		return false
	if c.x < 1 or c.y < 1 or c.x >= MAP_W - 1 or c.y >= MAP_H - 1:
		return false
	var h := int((c.x * 73856093) ^ (c.y * 19349663))
	return absi(h) % 23 == 0


func _draw_water(pos: Vector2, x: int, y: int) -> void:
	var hw := float(IsoRenderer.HALF_W)
	var hh := float(IsoRenderer.HALF_H)

	# 写实水面贴图（含太阳镜面反射）
	var wtex := SpriteLoader.get_ground_tile("water", 0)
	if wtex:
		draw_texture(wtex, pos - Vector2(32, 16))

	# 叠加动态波光：贴图是静态的，这一层让它"活"起来
	var t := Time.get_ticks_msec() / 1000.0
	var wave_phase := sin(t * 1.8 + float(x * 1.2 + y * 2.1))
	var pts := IsoRenderer.get_iso_diamond_points(hw, hh)
	for i in pts.size():
		pts[i] += pos
	if not wtex:
		draw_colored_polygon(pts, Color(0.14, 0.35, 0.48, 0.95))
	var clip := pts
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var wave_col := Color(0.62, 0.86, 0.96, 0.22 + 0.12 * wave_phase)
	draw_line(pos + Vector2(-13, -3 + wave_phase * 1.5),
		pos + Vector2(11, 3 + wave_phase * 1.5), wave_col, 1.4)
	draw_line(pos + Vector2(-6, 5), pos + Vector2(9, 8),
		Color(0.70, 0.90, 1.0, 0.16), 1.0)


func _draw_bridge(pos: Vector2, _x: int, _y: int) -> void:
	var hw := float(IsoRenderer.HALF_W)
	var hh := float(IsoRenderer.HALF_H)
	# 1. 桥墩（向下延伸的混凝土支撑立柱）
	draw_colored_polygon(PackedVector2Array([
		pos + Vector2(-hw * 0.45, hh * 0.5),
		pos + Vector2(hw * 0.45, hh * 0.5),
		pos + Vector2(hw * 0.45, hh * 0.5 + 14.0),
		pos + Vector2(-hw * 0.45, hh * 0.5 + 14.0)
	]), Color(0.18, 0.20, 0.24, 0.88))
	# 2. 桥面柏油/钢板甲板
	var pts := IsoRenderer.get_iso_diamond_points(hw, hh)
	for i in pts.size():
		pts[i] += pos
	draw_colored_polygon(pts, Color(0.32, 0.36, 0.42))
	# 3. 桥面战备警示黄黑虚线 / 钢栏边框
	draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0.55, 0.60, 0.68), 1.5)
	draw_line(pos + Vector2(-8, -4), pos + Vector2(8, 4), Color(0.92, 0.78, 0.25, 0.85), 2.0)


func _draw_fallback_ground(pos: Vector2, base_col: Color) -> void:
	var pts := IsoRenderer.get_iso_diamond_points(IsoRenderer.HALF_W, IsoRenderer.HALF_H)
	for i in pts.size():
		pts[i] += pos
	draw_colored_polygon(pts, base_col)


func _draw_building_voxel(pos: Vector2, x: int = 0, y: int = 0) -> void:
	# 3A 城市使用连续体块，不再绘制旧版方形墙体贴图。
	if scenario_id == "bridgehead":
		var tower_h := 26.0 + float((x * 13 + y * 5) % 32)
		var width := 16.0 + float((x * 5 + y * 3) % 8)
		_draw_iso_block(pos, width, tower_h, Color("4a514f"), Color("68706b"), Color("8a8c7c"))
		_draw_window_rows(pos, 2 + ((x + y) % 2), tower_h - 6.0)
		if (x * 3 + y) % 7 == 0:
			draw_line(pos + Vector2(0, -tower_h - 5), pos + Vector2(0, -tower_h - 20), Color("bac5bf"), 1.5)
		return
	# 写实建筑精灵：底部 32 像素即该建筑占地的菱形脚印
	var variant := int((x * 5 + y * 11) % 3)
	var tex := SpriteLoader.get_building_tile(variant)
	if tex:
		draw_texture(tex, pos - Vector2(tex.get_width() * 0.5, tex.get_height() - 16.0))
		return

	# 贴图缺失时的体素兜底
	var h := 22.0
	var hw := float(IsoRenderer.HALF_W)
	var hh := float(IsoRenderer.HALF_H)
	draw_colored_polygon(PackedVector2Array([
		pos + Vector2(-hw, 0), pos + Vector2(0, hh),
		pos + Vector2(hw + 8, 0), pos + Vector2(4, -hh)
	]), Color(0.1, 0.08, 0.05, 0.3))
	draw_colored_polygon(PackedVector2Array([
		pos + Vector2(-hw, 0), pos + Vector2(0, hh),
		pos + Vector2(0, hh - h), pos + Vector2(-hw, -h)
	]), Color(0.65, 0.52, 0.36))
	draw_colored_polygon(PackedVector2Array([
		pos + Vector2(0, hh), pos + Vector2(hw, 0),
		pos + Vector2(hw, -h), pos + Vector2(0, hh - h)
	]), Color(0.78, 0.66, 0.48))
	draw_colored_polygon(PackedVector2Array([
		pos + Vector2(0, -hh - h), pos + Vector2(hw, -h),
		pos + Vector2(0, hh - h), pos + Vector2(-hw, -h)
	]), Color(0.92, 0.82, 0.62))


func _draw_bridge_support(pos: Vector2, _x: int, _y: int) -> void:
	# 连续桥面已经在世界道路层绘制，这里只补充桥墩与护栏。
	draw_rect(Rect2(pos.x - 7, pos.y + 8, 14, 24), Color(0.14, 0.18, 0.19, 0.72))
	draw_line(pos + Vector2(-22, -4), pos + Vector2(22, -4), Color(0.72, 0.77, 0.74, 0.55), 2.0)


func _draw_nature_prop(pos: Vector2, x: int, y: int) -> void:
	# 按地形选择植被：林地是密集针叶林，丘陵/高地是岩石与稀疏灌木
	var t := terrains[grid[y * MAP_W + x]]
	var is_desert := t.id.begins_with("sand")
	var h := int((x * 73856093) ^ (y * 19349663))
	h = absi(h)

	var props: Array = []
	if is_desert:
		props = ["cactus"] if h % 3 == 0 else (["shrub"] if h % 3 == 1 else [])
	elif t.id == "forest":
		# 每格 1~2 棵树，混入少量灌木与岩石，避免整齐划一
		props = ["tree"] if h % 2 == 0 else ["tree2"]
		props.append(["tree2", "shrub", "tree", "rock"][h % 4])
		if h % 5 == 0:
			props.append("shrub")
	elif t.id == "hill" or t.id == "highland":
		props = ["rock"] if h % 2 == 0 else (["rock", "shrub"] if h % 5 == 0 else [])
	else:
		return

	for i in props.size():
		var prop_name: String = props[i]
		var tex := SpriteLoader.get_nature_prop(prop_name)
		if tex == null:
			continue
		# 同格多个物件时在瓦片内做小幅错位，读起来像自然群落
		var off := Vector2.ZERO
		if i > 0:
			off = Vector2(sin(float(h + i * 37)) * 13.0, cos(float(h + i * 53)) * 5.0)
		# 底部 32 像素为占地脚印，据此对齐到瓦片
		var base := pos + off - Vector2(tex.get_width() * 0.5, tex.get_height() - 16.0)
		draw_texture(tex, base)


func _draw_road_mark(pos: Vector2) -> void:
	# 道路细石子点缀
	draw_circle(pos + Vector2(-4, -2), 1.5, Color(0.55, 0.45, 0.35))
	draw_circle(pos + Vector2(5, 3), 1.8, Color(0.50, 0.42, 0.32))


func _draw_cliff_band(pos: Vector2, height: int) -> void:
	## 高地/丘陵的崖壁立面。drop 越大台阶感越强。
	var drop := float(height) * 7.0
	var hw := float(IsoRenderer.HALF_W)
	var hh := float(IsoRenderer.HALF_H)
	var w := pos + Vector2(-hw, 0.0)
	var s := pos + Vector2(0.0, hh)
	var e := pos + Vector2(hw, 0.0)

	# 西南立面（背光）
	draw_colored_polygon(PackedVector2Array([
		w, s, s + Vector2(0.0, drop), w + Vector2(0.0, drop)
	]), Color(0.20, 0.16, 0.12))
	# 东南立面（受光）
	draw_colored_polygon(PackedVector2Array([
		s, e, e + Vector2(0.0, drop), s + Vector2(0.0, drop)
	]), Color(0.29, 0.24, 0.18))
	# 崖底接地暗线，强化高度层次
	draw_line(w + Vector2(0.0, drop), s + Vector2(0.0, drop), Color(0, 0, 0, 0.24), 2.5)
	draw_line(s + Vector2(0.0, drop), e + Vector2(0.0, drop), Color(0, 0, 0, 0.18), 2.5)


## 只在高低地交界处绘制崖壁，避免整片高地出现“层层纸盒”的重复立面。
func _draw_cliff_edges(c: Vector2i, height: int) -> void:
	var pos := tile_center(c)
	var hw := float(IsoRenderer.HALF_W)
	var hh := float(IsoRenderer.HALF_H)
	var south_x_height := height_at(c + Vector2i(1, 0)) if in_bounds(c + Vector2i(1, 0)) else 0
	var south_y_height := height_at(c + Vector2i(0, 1)) if in_bounds(c + Vector2i(0, 1)) else 0
	if south_y_height < height:
		var drop_y := float(height - south_y_height) * 7.0
		var w := pos + Vector2(-hw, 0)
		var s := pos + Vector2(0, hh)
		draw_colored_polygon(PackedVector2Array([
			w, s, s + Vector2(0, drop_y), w + Vector2(0, drop_y)
		]), Color("4b4034"))
		draw_line(w + Vector2(0, drop_y), s + Vector2(0, drop_y), Color(0, 0, 0, 0.20), 2.0)
	if south_x_height < height:
		var drop_x := float(height - south_x_height) * 7.0
		var s2 := pos + Vector2(0, hh)
		var e := pos + Vector2(hw, 0)
		draw_colored_polygon(PackedVector2Array([
			s2, e, e + Vector2(0, drop_x), s2 + Vector2(0, drop_x)
		]), Color("675848"))
		draw_line(s2 + Vector2(0, drop_x), e + Vector2(0, drop_x), Color(0, 0, 0, 0.16), 2.0)


func _draw_deploy_overlay() -> void:
	var pulse := 0.30 + sin(Time.get_ticks_msec() / 200.0) * 0.10
	var blue_overlay := Color(0.20, 0.55, 1.0, pulse)
	var blue_border := Color(0.40, 0.80, 1.0, 0.9)
	if scenario_id == "bridgehead":
		# 自由部署区：连续战术区域，不显示单元格。
		var zone := PackedVector2Array([
			tile_center(Vector2i(1, 2)) + Vector2(-80, -34),
			tile_center(Vector2i(7, 2)) + Vector2(36, -18),
			tile_center(Vector2i(7, 27)) + Vector2(70, 30),
			tile_center(Vector2i(1, 27)) + Vector2(-54, 38),
		])
		draw_colored_polygon(zone, Color(0.08, 0.48, 0.72, 0.08 + pulse * 0.14))
		draw_polyline(zone + PackedVector2Array([zone[0]]), Color(0.34, 0.82, 1.0, 0.62), 2.5, true)
		return
	for y in range(deploy_zone.position.y, deploy_zone.end.y):
		for x in range(deploy_zone.position.x, deploy_zone.end.x):
			var pos := tile_center(Vector2i(x, y))
			var pts := IsoRenderer.get_iso_diamond_points(float(IsoRenderer.HALF_W) - 1.0, float(IsoRenderer.HALF_H) - 1.0)
			for i in pts.size():
				pts[i] += pos
			draw_colored_polygon(pts, blue_overlay)
			draw_polyline(pts + PackedVector2Array([pts[0]]), blue_border, 1.5)
			# 格子中心战术部署标记
			draw_line(pos + Vector2(-4, 0), pos + Vector2(4, 0), Color(1, 1, 1, 0.65), 1.2)
			draw_line(pos + Vector2(0, -2), pos + Vector2(0, 2), Color(1, 1, 1, 0.65), 1.2)


func _draw_fort_iso(c: Vector2i, data: Dictionary) -> void:
	var pos := tile_center(c)
	var ftype: String = data["type"]
	var fteam: int = int(data["team"])
	var team_col := Color(0.36, 0.55, 0.78) if fteam == 0 else Color(0.76, 0.56, 0.26)
	
	# 敌方地雷未探明时保持隐蔽
	if ftype == "mine" and fteam != Unit.Team.PLAYER and not _enemy_mine_revealed(c):
		return
	
	var tex := SpriteLoader.get_fort_tile(ftype)
	if tex:
		# 底部 32 像素为工事占地脚印，与地形瓦片精确对齐
		draw_texture(tex, pos - Vector2(tex.get_width() * 0.5, tex.get_height() - 16.0))
	else:
		match ftype:
			"sandbag":
				draw_arc(pos, 16.0, 0, PI, 10, Color(0.75, 0.65, 0.45), 4.0)
			"trench":
				draw_rect(Rect2(pos.x - 14, pos.y - 6, 28, 12), Color(0.2, 0.16, 0.12))
			"mine":
				if fteam == Unit.Team.PLAYER or _enemy_mine_revealed(c):
					draw_circle(pos, 3.5, Color(0.85, 0.25, 0.2, 0.9))


func _enemy_mine_revealed(c: Vector2i) -> bool:
	for n in get_tree().get_nodes_in_group("units"):
		var u := n as Unit
		if u == null or u.dead or u.team != Unit.Team.PLAYER:
			continue
		if u.position.distance_to(tile_center(c)) <= IsoRenderer.ISO_W * 1.2:
			return true
	return false
