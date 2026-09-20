class_name SpriteLoader
extends RefCounted
## 2.5D 美术资源加载与缓存管理器

static var _textures: Dictionary = {}

static func get_tex(path: String) -> Texture2D:
	if _textures.has(path):
		return _textures[path]
	if ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex:
			_textures[path] = tex
			return tex
	var global_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path) or FileAccess.file_exists(global_path):
		var target := global_path if FileAccess.file_exists(global_path) else path
		var img := Image.load_from_file(target)
		if img and not img.is_empty():
			var itex := ImageTexture.create_from_image(img)
			_textures[path] = itex
			return itex
	return null


## 获取地形瓦片贴图（写实 PBR 预渲染，64x32 等距菱形）
static func get_ground_tile(terrain_id: String, variant: int = 0) -> Texture2D:
	match terrain_id:
		"plain":
			return get_tex("res://assets/sprites/tiles/ground/tile_plain.png")
		"grass":
			return get_tex("res://assets/sprites/tiles/ground/tile_grass.png")
		"forest":
			return get_tex("res://assets/sprites/tiles/ground/tile_forest.png")
		"hill":
			return get_tex("res://assets/sprites/tiles/ground/tile_hill.png")
		"highland":
			return get_tex("res://assets/sprites/tiles/ground/tile_highland.png")
		"road":
			return get_tex("res://assets/sprites/tiles/ground/tile_road.png")
		"building":
			return get_tex("res://assets/sprites/tiles/ground/tile_building.png")
		"water":
			return get_tex("res://assets/sprites/tiles/ground/tile_water.png")
		"crater":
			return get_tex("res://assets/sprites/tiles/ground/tile_crater.png")
		_:
			# 旧版沙地瓦片作为兜底，保证未知地形仍有画面
			var fallback := ["tile_plain.png", "tile_sand.png", "tile_grass.png"]
			return get_tex("res://assets/sprites/tiles/ground/" + fallback[variant % 3])


## 获取建筑贴图：按坐标哈希轮换外观，避免整片城区长得一模一样
static func get_building_tile(variant: int = 0) -> Texture2D:
	var names := ["wall_block.png", "wall_block_brick.png", "wall_ruin.png"]
	return get_tex("res://assets/sprites/tiles/walls/" + names[variant % 3])


## 获取墙体 / 建筑物贴图
static func get_wall_tile(damaged: bool = false) -> Texture2D:
	if damaged:
		return get_tex("res://assets/sprites/tiles/walls/wall_ruin.png")
	return get_tex("res://assets/sprites/tiles/walls/wall_block.png")


## 获取工事掩体贴图
static func get_fort_tile(fort_type: String) -> Texture2D:
	match fort_type:
		"sandbag":
			return get_tex("res://assets/sprites/tiles/forts/fort_sandbag.png")
		"trench":
			return get_tex("res://assets/sprites/tiles/forts/fort_trench.png")
		"mine":
			return get_tex("res://assets/sprites/tiles/forts/fort_mine.png")
		_:
			return null


## 获取自然点缀物贴图 (松树 / 仙人掌 / 灌木 / 岩石)
static func get_nature_prop(prop_type: String) -> Texture2D:
	match prop_type:
		"tree", "pine":
			return get_tex("res://assets/sprites/tiles/nature/prop_tree.png")
		"tree2", "pine2":
			return get_tex("res://assets/sprites/tiles/nature/prop_tree2.png")
		"cactus":
			return get_tex("res://assets/sprites/tiles/nature/prop_cactus.png")
		"rock":
			return get_tex("res://assets/sprites/tiles/nature/prop_rock.png")
		"shrub":
			return get_tex("res://assets/sprites/tiles/nature/prop_shrub.png")
		_:
			return null


## 获取单位精灵贴图（写实预渲染：步兵 48x56 / 车辆 96x84）
static func get_unit_texture(unit_def_id: String, team: int) -> Texture2D:
	var sfx := "_blue" if team == 0 else "_red"
	var id := unit_def_id
	# 兼容旧命名
	if id == "tank":
		id = "medium_tank"
	elif id == "truck":
		id = "supply_truck"
	const KNOWN := [
		"infantry_rifle", "infantry_mg", "infantry_at", "infantry_mortar", "engineer",
		"light_tank", "medium_tank", "heavy_tank", "apc", "recon_car",
		"howitzer", "supply_truck",
	]
	if KNOWN.has(id):
		return get_tex("res://assets/sprites/units/%s%s.png" % [id, sfx])
	# 未知兵种兜底为步兵外形，避免出现空白单位
	return get_tex("res://assets/sprites/units/infantry_rifle%s.png" % sfx)


## 获取爆炸特效贴图
static func get_explosion_texture() -> Texture2D:
	return get_tex("res://assets/sprites/effects/fx_explosion.png")


## 获取弹坑地表贴图
static func get_crater_texture() -> Texture2D:
	return get_tex("res://assets/sprites/tiles/ground/tile_crater.png")


## 获取 3D 机械武器/枪炮图鉴贴图
static func get_weapon_texture(weapon_id: String) -> Texture2D:
	var wid := weapon_id.to_lower()
	if wid.begins_with("rifle"):
		return get_tex("res://assets/sprites/weapons/weapon_rifle.png")
	elif wid.contains("mg"):
		return get_tex("res://assets/sprites/weapons/weapon_hmg.png")
	elif wid.contains("rocket") or wid.contains("at_") or wid.contains("bazooka"):
		return get_tex("res://assets/sprites/weapons/weapon_at_rocket.png")
	elif wid.contains("mortar"):
		return get_tex("res://assets/sprites/weapons/weapon_mortar.png")
	elif wid.contains("howitzer") or wid.contains("artillery") or wid.contains("cannon") or wid.contains("tank_gun"):
		return get_tex("res://assets/sprites/weapons/weapon_howitzer.png")
	return null
