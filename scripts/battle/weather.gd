class_name WeatherSys
extends RefCounted
## 天气系统：晴/雨/雾/夜 —— 影响视野、移动、命中（03-战役系统.md 五）

const TYPES := ["clear", "rain", "fog", "night"]

const DATA := {
	"clear": {"name": "晴", "icon": "☀", "sight": 1.0, "speed": 1.0, "acc": 1.0, "tint": Color(0, 0, 0, 0)},
	"rain": {"name": "雨", "icon": "🌧", "sight": 0.7, "speed": 0.8, "acc": 0.9, "tint": Color(0.25, 0.3, 0.4, 0.16)},
	"fog": {"name": "雾", "icon": "🌫", "sight": 0.5, "speed": 1.0, "acc": 0.7, "tint": Color(0.6, 0.62, 0.6, 0.30)},
	"night": {"name": "夜", "icon": "🌙", "sight": 0.4, "speed": 1.0, "acc": 0.85, "tint": Color(0.05, 0.08, 0.2, 0.42)},
}


static func valid(type: String) -> bool:
	return DATA.has(type)


static func name_of(type: String) -> String:
	return DATA.get(type, DATA["clear"])["name"]


static func icon_of(type: String) -> String:
	return DATA.get(type, DATA["clear"])["icon"]


static func label(type: String) -> String:
	var d: Dictionary = DATA.get(type, DATA["clear"])
	return "%s %s" % [d["icon"], d["name"]]


static func sight_mult(type: String) -> float:
	return DATA.get(type, DATA["clear"])["sight"]


static func speed_mult(type: String) -> float:
	return DATA.get(type, DATA["clear"])["speed"]


static func acc_mult(type: String) -> float:
	return DATA.get(type, DATA["clear"])["acc"]


static func tint(type: String) -> Color:
	return DATA.get(type, DATA["clear"])["tint"]


static func random_weather(rng: RandomNumberGenerator, allow_night := true) -> String:
	var pool := ["clear", "clear", "rain", "fog"]
	if allow_night:
		pool.append("night")
	return pool[rng.randi() % pool.size()]
