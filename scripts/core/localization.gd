class_name Localization
extends RefCounted
## 多语言本地化系统（中文 / English）
## 提供菜单、兵种、武器、战术与战役文本的集中词条与快速检索

const LANG_ZH := "zh"
const LANG_EN := "en"

static var current_lang := LANG_ZH

static var DICT: Dictionary = {
	"zh": {
		# 主菜单
		"game_title": "铁血指挥官",
		"game_subtitle": "铁血指挥官 · 大兵团作战",
		"btn_campaign_missions": "📖  战役任务（5章23关）",
		"btn_historical": "🎖  诺曼底登陆（历史战役）",
		"btn_sandbox": "🗺  战略沙盘（24区域大兵团推演）",
		"btn_random_battle": "🎲  随机战术行动（AI任务）",
		"btn_skill_tree": "🌟  指挥官技能树",
		"btn_custom_battle": "⚔  自定义战斗",
		"btn_handbook": "📜  军事指挥手册",
		"btn_settings": "⚙  系统设置",
		"btn_quit": "🚪  退出游戏",
		"btn_back": "⬅ 返回",
		"btn_start_battle": "▶ 开始战斗",

		# 兵种
		"infantry_rifle": "步枪班",
		"infantry_mg": "重机枪组",
		"infantry_mortar": "迫击炮组",
		"infantry_at": "反坦克火箭筒组",
		"engineer": "战斗工兵班",
		"light_tank": "轻型坦克",
		"medium_tank": "中型坦克",
		"heavy_tank": "重型坦克",
		"apc": "装甲人员输送车",
		"recon_car": "轮式装甲侦察车",
		"howitzer": "自行榴弹炮",
		"supply_truck": "野战后勤补给车",

		# 天气
		"weather_clear": "晴朗",
		"weather_rain": "阴雨",
		"weather_fog": "大雾",
		"weather_night": "夜战",

		# 支援与战术
		"support_barrage": "炮火支援",
		"support_strafe": "攻击机扫射",
		"support_bomb": "重型轰炸",
		"support_recon": "空中侦察",
		"support_naval": "舰炮支援",
		"support_advisor": "战术参谋",

		# 提示
		"victory": "战斗胜利！",
		"defeat": "战斗失败…",
		"paused": "已暂停",
	},
	"en": {
		# Main Menu
		"game_title": "Iron Commander",
		"game_subtitle": "Large-Scale Combined Arms Warfare",
		"btn_campaign_missions": "📖  Campaign Missions (5 Ch / 23 M)",
		"btn_historical": "🎖  Normandy Landings 1944",
		"btn_sandbox": "🗺  Strategic Sandbox (24 Regions)",
		"btn_random_battle": "🎲  Random Tactical Action (AI)",
		"btn_skill_tree": "🌟  Commander Skill Tree",
		"btn_custom_battle": "⚔  Custom Battle",
		"btn_handbook": "📜  Military Handbook",
		"btn_settings": "⚙  Settings",
		"btn_quit": "🚪  Exit Game",
		"btn_back": "⬅ Back",
		"btn_start_battle": "▶ Start Battle",

		# Units
		"infantry_rifle": "Rifle Squad",
		"infantry_mg": "Heavy Machine Gun Team",
		"infantry_mortar": "Mortar Crew",
		"infantry_at": "Anti-Tank Team",
		"engineer": "Combat Engineers",
		"light_tank": "Light Tank",
		"medium_tank": "Medium Tank",
		"heavy_tank": "Heavy Tank",
		"apc": "Armored Personnel Carrier",
		"recon_car": "Armored Recon Car",
		"howitzer": "Self-Propelled Howitzer",
		"supply_truck": "Field Supply Truck",

		# Weather
		"weather_clear": "Clear Skies",
		"weather_rain": "Heavy Rain",
		"weather_fog": "Dense Fog",
		"weather_night": "Night Operations",

		# Support & Tactics
		"support_barrage": "Artillery Barrage",
		"support_strafe": "Air Strafe",
		"support_bomb": "Carpet Bomb",
		"support_recon": "Air Recon",
		"support_naval": "Naval Bombardment",
		"support_advisor": "Tactical Advisor",

		# Prompts
		"victory": "Victory Achieved!",
		"defeat": "Defeat...",
		"paused": "Paused",
	}
}


static func set_language(_lang: String) -> void:
	current_lang = LANG_ZH


static func get_language() -> String:
	return current_lang


static func t(key: String, fallback := "") -> String:
	var table: Dictionary = DICT.get(current_lang, DICT[LANG_ZH])
	if table.has(key):
		return String(table[key])
	var fallback_table: Dictionary = DICT[LANG_ZH]
	if fallback_table.has(key):
		return String(fallback_table[key])
	return fallback if fallback != "" else key
