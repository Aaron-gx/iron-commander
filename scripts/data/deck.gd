class_name Deck
extends RefCounted
## 断箭式卡组（army builder 的数据层）。
##
## 卡组 = {kind: count} 的清单，受三层约束（与《断箭》同构）：
##   1. 总点数 ≤ deck_limit（目录 data/unit_categories.json 顶部）；
##   2. 每类别的卡片数 ≤ 类别 cap；
##   3. 每种单位的份数 ≤ 该单位 availability。
## rank 解锁（可选）：传入 unlocked 数组时，不在表里的 kind 拒绝入组。
## 存档走 GameManager.decks（to_dict/from_dict 往返），旧档缺 decks 字段时
## 用 default_deck() 补一份入门卡组，保证菜单永远有卡可带。

const CATALOG_PATH := "res://data/unit_categories.json"

static var _catalog_cache: Dictionary = {}


## 目录：{deck_limit, categories:{cat:{name,cap}}, units:{kind:{name,category,cost,availability}}}。
## 文件缺失/损坏时返回空目录 —— validate 会把「目录不可用」当作错误报出来，
## 而不是让 UI 静默展示一份没有约束的空清单。
static func catalog() -> Dictionary:
	if not _catalog_cache.is_empty():
		return _catalog_cache
	if not FileAccess.file_exists(CATALOG_PATH):
		return {}
	var file := FileAccess.open(CATALOG_PATH, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		return {}
	_catalog_cache = parsed
	return _catalog_cache


static func deck_limit() -> float:
	return float(catalog().get("deck_limit", 5000.0))


static func unit_entry(kind: String) -> Dictionary:
	var units: Dictionary = catalog().get("units", {})
	return units.get(kind, {})


static func cost_of(kind: String) -> float:
	return float(unit_entry(kind).get("cost", 0.0))


## 3D 遭遇战的解锁口径：单位目录里的 rank 字段（缺省 1 = 全开）。
## 刻意**不**借用 2.5D 战役的 RankSystem.RANK_NEW_UNITS —— 那套 id（infantry_rifle 等）
## 与 3D kind 不同名，混用的结果就是所有单位被判未解锁（上线首日实测 bug）。
## 以后要做成长解锁：给目录里的单位加 "rank": N，这里自动生效。
static func unlocked_kinds(rank: int) -> Array:
	var out: Array = []
	var units: Dictionary = catalog().get("units", {})
	for kind in units:
		if int(units[kind].get("rank", 1)) <= rank:
			out.append(str(kind))
	return out


static func is_locked(kind: String, rank: int) -> bool:
	return int(unit_entry(kind).get("rank", 1)) > rank


var deck_name: String = "新卡组"
var cards: Dictionary = {}


static func from_dict(d: Dictionary) -> Deck:
	var deck := Deck.new()
	deck.deck_name = str(d.get("name", "新卡组"))
	var raw: Dictionary = d.get("cards", {})
	for kind in raw:
		var count := int(raw[kind])
		if count > 0:
			deck.cards[str(kind)] = count
	return deck


static func default_deck() -> Deck:
	return from_dict({
		"name": "均衡入门",
		"cards": {
			"rifle": 6, "mg": 4, "antitank": 4, "engineer": 2, "mortar": 2,
			"sniper": 2, "recon": 2,
			"light_tank": 2, "apc": 2, "tank": 1,
			"mortar_gun": 2, "howitzer": 1,
			"aa": 1,
			"medic": 2, "supply": 2, "repair": 1, "fuel": 1
		},
	})


func to_dict() -> Dictionary:
	return {"name": deck_name, "cards": cards.duplicate(true)}


func total_cost() -> float:
	var total := 0.0
	for kind in cards:
		total += cost_of(str(kind)) * int(cards[kind])
	return total


func category_count(category: String) -> int:
	var count := 0
	for kind in cards:
		if str(unit_entry(str(kind)).get("category", "")) == category:
			count += int(cards[kind])
	return count


## 校验：返回错误列表（空 = 合法）。unlocked 非空时启用解锁门控。
func validate(unlocked: Array = []) -> Array[String]:
	var errors: Array[String] = []
	var cat: Dictionary = catalog()
	if cat.is_empty():
		errors.append("单位目录不可用（%s）" % CATALOG_PATH)
		return errors
	var categories: Dictionary = cat.get("categories", {})
	for kind in cards:
		var entry := unit_entry(str(kind))
		if entry.is_empty():
			errors.append("未知单位：%s" % str(kind))
			continue
		if not unlocked.is_empty() and not unlocked.has(str(kind)):
			errors.append("单位未解锁：%s（%s）" % [str(kind), str(entry.get("name", kind))])
		if int(cards[kind]) > int(entry.get("availability", 0)):
			errors.append("%s 超出可用份数（%d/%d）" % [str(entry.get("name", kind)), int(cards[kind]), int(entry.get("availability", 0))])
		var category := str(entry.get("category", ""))
		var cap := int(categories.get(category, {}).get("cap", 0))
		if category_count(category) > cap:
			errors.append("%s 类超出卡组上限（%d/%d）" % [str(categories.get(category, {}).get("name", category)), category_count(category), cap])
	var limit := deck_limit()
	if total_cost() > limit:
		errors.append("总点数超限（%.0f/%.0f）" % [total_cost(), limit])
	return errors
