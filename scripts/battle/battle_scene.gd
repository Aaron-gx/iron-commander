extends Node2D
## 战斗场景管理：部署阶段 → 即时战斗 → 结算
## Phase 2/3：战争迷雾、天气、士气、后勤、工兵工事、炮火支援、指挥官技能

const IsoRenderer = preload("res://scripts/battle/iso_renderer.gd")
const SpriteLoader = preload("res://scripts/battle/sprite_loader.gd")

const HINTS := [
	"左键点击选择单位，拖动鼠标框选多个单位",
	"右键移动 · 右键点击敌军单位直接攻击",
	"按 A 再右键：攻击移动（途中遇敌自动交战）",
	"Ctrl+数字键 编组，数字键 快速选择编组",
	"D 键原地防御（受伤 -20%）· S 键停止",
	"机枪和迫击炮需要架设时间，移动后会收起重新架设",
	"森林 +30 防御 · 公路移动 ×2 · 高地命中 +15%，善用地形！",
	"士气低落的部队会拒绝命令甚至溃逃，注意补弹与掩蔽",
	"补给车靠近友军会自动补充弹药和油料",
	"选中工兵后可建造沙袋 / 壕沟 / 雷场（F1/F2/F3）",
	"按 B 呼叫炮火支援：标记区域，数秒后炮弹落下",
	"指挥官技能在左下角技能栏，随军衔逐步解锁",
]

enum Phase { DEPLOY, COMBAT, RESULT }

var config := {}
var phase := Phase.DEPLOY
var map: BattleMap
var fx: Effects
var cam: BattleCamera
var hud: BattleHUD
var ai: EnemyAI
var fog: Fog
var units_root: Node2D
var weather := "clear"
var weather_overlay: WeatherOverlay

## 本端指挥的单位（单机=玩家全部；多人=本端玩家自己的单位，与 player_units_by_peer 共享引用）
var player_units: Array = []
var enemy_units: Array[Unit] = []
var selected: Array[Unit] = []
var groups := {}
var pending_defs: Array = []
var placing_index := -1
var battle_total := 0
var elapsed := 0.0

# ==================== 多人 / 确定性 ====================
## 逻辑帧率：10Hz。多人模式下模拟严格按固定 tick 推进，渲染在 tick 之间插值。
const TICK_RATE := 10.0
const TICK_DELTA := 1.0 / TICK_RATE
## 本对局确定性上下文（单机同样创建，统一随机源与遍历顺序）
var ctx: SimContext = null
## 是否走固定 tick 驱动（多人模式为 true；单机保持真实 delta，行为不变）
var _mp_active := false
## 无头验收用：为 true 时 _process 不再自动推进 tick，改由测试显式调用 mp_debug_step()
var mp_manual_drive := false
var _current_tick := 0
var _tick_accum := 0.0
## 对局录像（多人模式启用；命令流即天然录像）
var _replay: ReplayRecorder = null

# ---- 多人对局状态 ----
var mp := "single"                       # single / coop / pvp
var _mp_is_pvp := false
var _mp_local_peer := 1
var _mp_spectator := false
var mp_players: Dictionary = {}          # peer_id -> {name, side, team, ready, spectator}
var player_units_by_peer: Dictionary = {}  # peer_id -> Array[Unit]（谁放置谁指挥）
var player_pending: Dictionary = {}      # peer_id -> Array[{def_id,name,placed}]
var _mp_combat_start_tick := 0
var _mp_ended := false
var _mp_out_peers: Dictionary = {}       # 已出局/转观战的 peer
var skill_cooldowns_by_peer: Dictionary = {}   # peer_id -> {skill_id: 剩余秒}
var barrage_charges_by_peer: Dictionary = {}   # peer_id -> 通用炮击次数
var _mp_overlay: CanvasLayer = null
var _mp_status_label: Label = null
var _mp_roster_label: Label = null
var _mp_banner: Label = null
var _mp_follow_peer := 0

var _hint_index := 0
var _hint_timer := 2.0
var _tutorial := true
var _drag_start := Vector2.ZERO
var _dragging := false
var _rmb_down := false
var _rmb_start := Vector2.ZERO
var _rmb_dragged := false
var _attack_move_armed := false
var _alert_cooldown := 0.0

# 炮火与空军支援
var air_support: AirSupport
var barrage_charges := 0
var _barrage_armed := false
var _barrage_skill_id := ""  # 技能炮击（不耗通用次数）
var _air_strafe_armed := false
var _air_bomb_armed := false
var _naval_armed := false
const BARRAGE_DELAY := 3.0

# 建造模式
var _build_armed := ""
# 空中侦察模式
# 弹窗与手册
var _recon_armed := false
var _settings_dialog: SettingsDialog
var _help_dialog: HelpDialog

# 指挥官技能
var skill_cooldowns := {}  # id -> 剩余秒
var _active_buffs: Array = []  # {kind:"factor"/"value", prop, ...}
var _barrage_cd_mult := 1.0

# 增援
var _reinforcements: Array = []
var _barrage_pending: Array = []  # {at, center, weapon_id, count, radius, interval, next_index, shooter_team}


func _ready() -> void:
	config = GameManager.pending_battle
	if config.is_empty():
		config = _default_config()
	_tutorial = config.get("tutorial", true)
	weather = config.get("weather", "clear")
	barrage_charges = int(config.get("barrages", 2))
	_reinforcements = (config.get("reinforcements", []) as Array).duplicate()

	# 确定性上下文：单机 mode="single"；多人由大厅广播的配置下发 mode/seed/players。
	mp = String(config.get("mode", "single"))
	if config.has("map_id"):
		config["scenario"] = String(config["map_id"])
	_mp_active = MpMatch.is_mp(mp)
	_mp_is_pvp = MpMatch.is_pvp(mp)
	# 无头验收：允许用 local_peer_override 在同一进程内模拟不同端
	_mp_local_peer = int(config.get("local_peer_override", NetworkManager.my_peer_id)) if _mp_active else 1
	mp_players = (config.get("players", {}) as Dictionary).duplicate(true)
	ctx = SimContext.new(int(config.get("seed", 20260910)), mp)
	if _mp_active:
		ctx.view_team = MpMatch.team_of(mp_players, _mp_local_peer)
		_mp_spectator = MpMatch.is_spectator(mp_players, _mp_local_peer)
		ctx.spectator_see_all = _mp_spectator or bool(config.get("spectator_see_all", false))
		SyncState.begin_session(ctx)
		CommandBus.reset()
		CommandBus.spectator = _mp_spectator
		ctx.unit_factory = Callable(self, "_mp_create_unit_from_snapshot")

	map = BattleMap.new()
	add_child(map)
	map.setup(int(config.get("seed", 20260910)), bool(config.get("random_map", false)), String(config.get("scenario", "")))
	map.deploy_zone = MpMatch.deploy_zone(ctx.view_team, mp) if _mp_active else Rect2i(1, 2, 6, BattleMap.MAP_H - 4)
	map.show_deploy_overlay = true
	map.queue_redraw()

	fx = Effects.new()
	add_child(fx)
	fx.sim_driven = _mp_active
	units_root = Node2D.new()
	add_child(units_root)

	air_support = AirSupport.new()
	add_child(air_support)
	air_support.setup(map, fx, fog)
	air_support.air_available = bool(config.get("air_support", true))
	air_support.naval_available = bool(config.get("naval_support", false))
	air_support.ctx = ctx
	air_support.rng = ctx.rng
	air_support.call_team = ctx.view_team
	air_support.sim_driven = _mp_active
	air_support.air_mission_started.connect(func(msg): hud.show_alert(msg))

	# 战争迷雾
	var fog_on := bool(config.get("fog", true))
	fog = Fog.new()
	add_child(fog)
	fog.setup(map)
	fog.enabled = fog_on
	fog.ctx = ctx
	fog.view_team = ctx.view_team
	fog.spectator_see_all = ctx.spectator_see_all
	fog.sim_driven = _mp_active
	# PvP：每端只算己方迷雾，索敌不能依赖它（否则两端判断不一致 → 漂移）
	fog.target_filter_team = -1 if (_mp_active and _mp_is_pvp) else ctx.view_team

	# 天气覆盖层
	weather_overlay = WeatherOverlay.new()
	weather_overlay.weather = weather
	add_child(weather_overlay)

	cam = BattleCamera.new()
	add_child(cam)
	if String(config.get("scenario", "")) == "bridgehead":
		# 大战场默认以全景建立空间关系：西岸出击阵地、三座桥和东岸城市同时入镜。
		cam.setup(map, map.tile_center(Vector2i(20, 15)))
		cam.zoom = Vector2(0.72, 0.72)
	else:
		cam.setup(map, map.tile_center(Vector2i(3, 14)))
	hud = BattleHUD.new()
	add_child(hud)
	hud.setup_minimap(map, cam, fog)
	# 帧率/瓶颈诊断覆盖层（F3 开关）。与 3D 大战场共用同一份实现。
	PerformanceManager.attach_overlay(self)
	fx.shake_requested.connect(cam.shake)
	ai = EnemyAI.new()
	add_child(ai)
	ai.setup(map)
	ai.ctx = ctx
	ai.sim_driven = _mp_active

	if _mp_active:
		_mp_setup_rules()
	else:
		_apply_global_skill_effects()
	_setup_skill_bar()

	_connect_signals()
	_spawn_enemies()
	_build_pending_units()
	hud.set_phase_deploying()
	hud.update_rank(GameManager.rank_name(), GameManager.reputation, GameManager.next_rank_reputation())
	hud.update_weather(weather)
	hud.update_barrage(barrage_charges, _barrage_armed)
	hud.show_hint("部署阶段：点击下方单位卡，再点击蓝色区域放置部队", 8.0)


func _default_config() -> Dictionary:
	return {
		"tutorial": true,
		"random_map": false,
		"scenario": "bridgehead",
		"seed": 20260910,
		"weather": "clear",
		"player": {"infantry_rifle": 3, "infantry_mg": 1, "infantry_mortar": 1},
		"enemy": {"infantry_rifle": 2, "infantry_mg": 1},
	}


## 全局被动技能效果（单位出生前生效）
func _apply_global_skill_effects() -> void:
	var skills: Array = GameManager.unlocked_skills
	if skills.has("recon_instinct"):
		fog.sight_bonus = 1.0
	if skills.has("trench_expert"):
		map.fort_def_bonus = 10
	if skills.has("air_supremacy"):
		_barrage_cd_mult = 0.5
	fog.sight_mult = WeatherSys.sight_mult(weather)


## 单位级被动技能
func _apply_unit_passives(u: Unit) -> void:
	if u.team != Unit.Team.PLAYER:
		return
	var skills: Array = GameManager.unlocked_skills
	if skills.has("flank_tactics"):
		u.flank_bonus = 0.25
	if skills.has("counterattack"):
		u.defend_dmg_mult = 1.2
	if skills.has("fortress_mindset"):
		u.fort_morale_floor = 50.0
	if skills.has("trench_expert"):
		u.build_speed_mult = 1.5
	if skills.has("supply_master"):
		u.cargo_mult = 1.5
		u.resupply_mult = 1.2
		if u.def.id == "supply_truck":
			u.cargo = int(u.def.cargo_capacity * u.cargo_mult)
	if skills.has("iron_wall") and not u.is_vehicle():
		u.armor += 10
	if skills.has("recon_instinct"):
		u.def.sight += 1.0
	if u.is_vehicle() and u.def.id != "supply_truck":
		if skills.has("armor_assault"):
			u.speed_mult = 1.2
			u.first_shot_bonus = 0.3


func _setup_skill_bar() -> void:
	var actives: Array = []
	for id in GameManager.unlocked_skills:
		var s: Dictionary = DataLoader.get_skill(id)
		if s.is_empty() or s.get("is_passive", true):
			continue
		actives.append({
			"id": id,
			"name": s.get("name", id),
			"cooldown": float(s.get("cooldown", 60)),
			"desc": s.get("description", ""),
		})
	hud.setup_skill_bar(actives)


func _connect_signals() -> void:
	hud.pause_requested.connect(_toggle_pause)
	hud.retreat_requested.connect(_on_retreat)
	hud.start_battle_requested.connect(_start_combat)
	hud.auto_deploy_requested.connect(_auto_deploy)
	hud.deploy_card_clicked.connect(_on_deploy_card)
	hud.unit_chip_clicked.connect(func(u): set_selection([u]))
	hud.minimap_clicked.connect(func(pos): cam.focus_world(pos))
	hud.restart_requested.connect(_restart)
	hud.menu_requested.connect(_goto_menu)
	hud.settings_requested.connect(_open_settings)
	hud.help_requested.connect(_open_help)
	hud.skill_clicked.connect(_on_skill_clicked)
	hud.build_clicked.connect(_on_build_clicked)
	hud.barrage_clicked.connect(_toggle_barrage_mode)
	hud.air_recon_clicked.connect(_toggle_air_recon)
	hud.air_strafe_clicked.connect(_toggle_air_strafe)
	hud.air_bomb_clicked.connect(_toggle_air_bomb)
	hud.naval_clicked.connect(_toggle_naval)
	hud.advisor_clicked.connect(_on_advisor_clicked)
	hud.campaign_return_requested.connect(_goto_campaign)
	hud.rotate_cam_left_requested.connect(func(): cam.rotate_view(-BattleCamera.ROTATION_STEP))
	hud.rotate_cam_right_requested.connect(func(): cam.rotate_view(BattleCamera.ROTATION_STEP))
	hud.reset_cam_requested.connect(func(): cam.reset_view())
	hud.zoom_cam_in_requested.connect(func(): cam.zoom_by(1.18))
	hud.zoom_cam_out_requested.connect(func(): cam.zoom_by(0.85))
	hud.attack_move_requested.connect(_on_order_attack_move)
	hud.stop_requested.connect(_on_order_stop)
	hud.hold_requested.connect(_on_order_hold)
	hud.focus_cam_requested.connect(_on_order_focus_cam)
	if _tutorial:
		hud.show_deploy_tutorial()



# ==================== 单位生成 ====================

const ALL_UNIT_IDS := [
	"infantry_rifle", "infantry_mg", "infantry_mortar", "infantry_at", "engineer",
	"light_tank", "medium_tank", "heavy_tank", "apc", "recon_car", "howitzer", "supply_truck",
]


func _spawn_unit(def_id: String, team: int, tile: Vector2i, owner_peer: int = -1) -> Unit:
	if owner_peer < 0:
		# 单机 / 本地放置：己方单位归本端，其余（AI）无主
		if team != ctx.view_team:
			owner_peer = 0
		else:
			owner_peer = NetworkManager.my_peer_id if _mp_active else 1
	var u := Unit.create(DataLoader.get_unit(def_id), team, "", map.tile_center(tile), map, fx,
		Callable(self, "_apply_splash"), ctx, owner_peer)
	u.add_to_group("units")
	units_root.add_child(u)
	ctx.register_unit(u)
	u.sim_driven = _mp_active
	u.died.connect(_on_unit_died)
	u.ammo_empty.connect(_on_ammo_empty)
	u.order_refused.connect(_on_order_refused)
	u.build_completed.connect(_on_build_completed)
	u.fog = fog
	u.weather = weather
	# 补给线惩罚：战役中未补给部队弹药 -20%
	var ammo_mult := float(config.get("ammo_mult", 1.0))
	if team == Unit.Team.PLAYER and ammo_mult < 1.0 and u.def.ammo_capacity > 0:
		u.ammo = int(u.def.ammo_capacity * ammo_mult)
	if not _mp_active:
		_apply_unit_passives(u)
	# 载具不能出生在建筑格：向四周搜索可通行格
	if u.is_vehicle() and map.terrain_at(tile).move_cost_vehicle > 100.0:
		var fixed := _nearest_open_tile(tile)
		if fixed != tile:
			u.position = map.tile_center(fixed)
	if _mp_active:
		# 按归属玩家分组：谁放置谁指挥（AI 单位 owner=0，不属于任何玩家的指挥列表）
		if owner_peer > 0 and player_units_by_peer.has(owner_peer):
			var owner_arr: Array = player_units_by_peer[owner_peer]
			owner_arr.append(u)
			player_units_by_peer[owner_peer] = owner_arr
			if owner_peer == _mp_local_peer:
				player_units = owner_arr
		if int(team) == Unit.Team.ENEMY:
			enemy_units.append(u)
			if phase == Phase.COMBAT:
				ai.units.append(u)
		return u
	if team == Unit.Team.PLAYER:
		u.unit_name = "第%d%s" % [_count_of(player_units, def_id) + 1, u.def.display_name]
		player_units.append(u)
	else:
		u.unit_name = "%s" % u.def.display_name
		enemy_units.append(u)
		if phase == Phase.COMBAT:
			ai.units.append(u)
	return u


func _nearest_open_tile(tile: Vector2i) -> Vector2i:
	for r in range(1, 6):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var c := tile + Vector2i(dx, dy)
				if map.in_bounds(c) and map.terrain_at(c).move_cost_vehicle < 100.0:
					return c
	return tile


func _count_of(list: Array, def_id: String) -> int:
	var n := 0
	for u in list:
		if u != null and is_instance_valid(u) and u.def.id == def_id:
			n += 1
	return n


const VILLAGE_LAYOUT := {
	"infantry_rifle": [Vector2i(26, 10), Vector2i(28, 13), Vector2i(25, 12), Vector2i(31, 16), Vector2i(33, 13), Vector2i(24, 16)],
	"infantry_mg": [Vector2i(27, 17), Vector2i(24, 11)],
	"infantry_mortar": [Vector2i(31, 11), Vector2i(30, 9)],
	"infantry_at": [Vector2i(29, 15), Vector2i(26, 19)],
	"engineer": [Vector2i(27, 12)],
	"light_tank": [Vector2i(34, 9), Vector2i(34, 21)],
	"medium_tank": [Vector2i(35, 15)],
	"heavy_tank": [Vector2i(36, 14)],
	"apc": [Vector2i(30, 14), Vector2i(32, 18)],
	"recon_car": [Vector2i(22, 14), Vector2i(25, 8)],
	"howitzer": [Vector2i(37, 8), Vector2i(37, 20)],
	"supply_truck": [Vector2i(37, 25)],
}
const EAST_LAYOUT := {
	"infantry_rifle": [Vector2i(33, 12), Vector2i(34, 16), Vector2i(32, 20), Vector2i(31, 10), Vector2i(33, 23), Vector2i(35, 18)],
	"infantry_mg": [Vector2i(31, 15), Vector2i(34, 14)],
	"infantry_mortar": [Vector2i(35, 14), Vector2i(36, 17)],
	"infantry_at": [Vector2i(34, 10), Vector2i(33, 19)],
	"engineer": [Vector2i(34, 22)],
	"light_tank": [Vector2i(36, 12), Vector2i(36, 18)],
	"medium_tank": [Vector2i(37, 15)],
	"heavy_tank": [Vector2i(37, 16)],
	"apc": [Vector2i(33, 14), Vector2i(35, 20)],
	"recon_car": [Vector2i(25, 12), Vector2i(26, 22)],
	"howitzer": [Vector2i(38, 8), Vector2i(38, 22)],
	"supply_truck": [Vector2i(37, 25)],
}
const BRIDGEHEAD_LAYOUT := {
	"infantry_rifle": [Vector2i(25, 11), Vector2i(25, 19), Vector2i(27, 14), Vector2i(27, 16), Vector2i(30, 13), Vector2i(30, 17)],
	"infantry_mg": [Vector2i(24, 13), Vector2i(24, 17), Vector2i(26, 7), Vector2i(26, 23)],
	"infantry_mortar": [Vector2i(34, 13), Vector2i(34, 17)],
	"infantry_at": [Vector2i(26, 12), Vector2i(26, 18), Vector2i(28, 8), Vector2i(28, 22)],
	"engineer": [Vector2i(28, 15)],
	"light_tank": [Vector2i(31, 10), Vector2i(31, 20)],
	"medium_tank": [Vector2i(28, 15), Vector2i(32, 11), Vector2i(32, 19)],
	"heavy_tank": [Vector2i(35, 15)],
	"apc": [Vector2i(29, 14), Vector2i(29, 16)],
	"recon_car": [Vector2i(23, 7), Vector2i(23, 23)],
	"howitzer": [Vector2i(37, 12), Vector2i(37, 18)],
	"supply_truck": [Vector2i(37, 22)],
}


func _spawn_enemies() -> void:
	var layout: Dictionary
	if config.get("scenario", "") == "bridgehead":
		layout = BRIDGEHEAD_LAYOUT
	elif config.get("random_map", false):
		layout = EAST_LAYOUT
	else:
		layout = VILLAGE_LAYOUT
	var enemy_cfg: Dictionary = config.get("enemy", {})
	var counters := {}
	for def_id in ALL_UNIT_IDS:
		var count := int(enemy_cfg.get(def_id, 0))
		for i in count:
			var spots: Array = layout.get(def_id, [])
			var tile: Vector2i
			if i < spots.size():
				tile = spots[i]
			else:
				var col := (counters.get("col", 0) as int)
				tile = Vector2i(clampi(32 + col % 6, 20, 37), 5 + (col * 3 + i * 2) % 20)
				counters["col"] = col + 1
			_spawn_unit(def_id, Unit.Team.ENEMY, tile)


func _build_pending_units() -> void:
	if _mp_active:
		_mp_build_pending()
		return
	var player_cfg: Dictionary = config.get("player", {})
	pending_defs.clear()
	var names := {}
	for def_id in ALL_UNIT_IDS:
		var count := int(player_cfg.get(def_id, 0))
		for i in count:
			var def := DataLoader.get_unit(def_id)
			names[def_id] = names.get(def_id, 0) + 1
			pending_defs.append({
				"def_id": def_id,
				"name": "第%d%s" % [names[def_id], def.display_name],
				"placed": false,
			})
	hud.setup_deploy_cards(pending_defs)



# ==================== 部署阶段 ====================

func _on_deploy_card(index: int) -> void:
	if phase != Phase.DEPLOY:
		return
	if index < 0 or index >= pending_defs.size():
		return
	if pending_defs[index]["placed"]:
		return
	if placing_index >= 0:
		hud.clear_deploy_card_highlight(placing_index)
	placing_index = index
	hud.mark_deploy_card(index, false)
	AudioManager.play("select", -4.0)


func _try_place_at(world_pos: Vector2) -> bool:
	if placing_index < 0 or placing_index >= pending_defs.size():
		return false
	var tile := map.world_to_tile(world_pos)
	if not map.deploy_zone.has_point(tile):
		hud.show_alert("只能在蓝色区域内部署！")
		return false
	for u in _units():
		if u != null and not (u as Unit).dead and map.world_to_tile((u as Unit).position) == tile:
			hud.show_alert("该位置已有单位")
			return false
	if _mp_active:
		# 只上报意图；实际生成在锁步命令应用时于各端同步发生
		CommandBus.push_local(CommandBus.Cmd.DEPLOY_UNIT, {
			"slot": placing_index,
			"def_id": String(pending_defs[placing_index]["def_id"]),
			"tile": [tile.x, tile.y],
		})
		hud.show_alert("已上报部署指令…")
		return true
	var entry: Dictionary = pending_defs[placing_index]
	entry["placed"] = true
	var u := _spawn_unit(entry["def_id"], Unit.Team.PLAYER, tile)
	u.unit_name = entry["name"]
	hud.mark_deploy_card(placing_index, true)
	hud.clear_deploy_card_highlight(placing_index)
	placing_index = -1
	AudioManager.play("command", -6.0)
	if _all_placed():
		hud.set_start_enabled(true)
	return true


func _all_placed() -> bool:
	for p in pending_defs:
		if not p["placed"]:
			return false
	return true


func _auto_deploy() -> void:
	if phase != Phase.DEPLOY:
		return
	var lanes := {
		"infantry_rifle": {"x": 6, "y": 8, "step": 3},
		"infantry_mg": {"x": 5, "y": 12, "step": 4},
		"infantry_mortar": {"x": 4, "y": 16, "step": 4},
		"infantry_at": {"x": 5, "y": 20, "step": 4},
		"engineer": {"x": 4, "y": 10, "step": 4},
		"light_tank": {"x": 3, "y": 8, "step": 5},
		"medium_tank": {"x": 2, "y": 14, "step": 5},
		"heavy_tank": {"x": 2, "y": 8, "step": 6},
		"apc": {"x": 4, "y": 14, "step": 4},
		"recon_car": {"x": 6, "y": 5, "step": 4},
		"howitzer": {"x": 1, "y": 16, "step": 5},
		"supply_truck": {"x": 2, "y": 22, "step": 3},
	}
	var cursors := {}
	for i in pending_defs.size():
		var e: Dictionary = pending_defs[i]
		if e["placed"]:
			continue
		var lane: Dictionary = lanes.get(e["def_id"], {"x": 6, "y": 8, "step": 3})
		var key: String = e["def_id"]
		if not cursors.has(key):
			cursors[key] = lane["y"]
		var y: int = cursors[key]
		cursors[key] = y + lane["step"]
		_place_at_tile(i, Vector2i(lane["x"], clampi(y, 3, BattleMap.MAP_H - 4)))
	hud.set_start_enabled(true)


func _place_at_tile(pending_index: int, tile: Vector2i) -> void:
	if pending_index < 0 or pending_index >= pending_defs.size():
		return
	if _mp_active:
		CommandBus.push_local(CommandBus.Cmd.DEPLOY_UNIT, {
			"slot": pending_index,
			"def_id": String(pending_defs[pending_index]["def_id"]),
			"tile": [tile.x, tile.y],
		})
		return
	var entry: Dictionary = pending_defs[pending_index]
	entry["placed"] = true
	var u := _spawn_unit(entry["def_id"], Unit.Team.PLAYER, tile)
	u.unit_name = entry["name"]
	hud.mark_deploy_card(pending_index, true)


func _start_combat() -> void:
	if _mp_active:
		# 多人：开战时机由主机在固定 tick 上统一定时广播，避免各端错帧
		if not NetworkManager.is_online() or NetworkManager.is_host:
			_mp_host_try_start()
		return
	if phase != Phase.DEPLOY or not _all_placed():
		return
	_enter_combat()


## 部署 → 战斗的唯一入口（单机与多人均走这里，保证状态迁移一致）。
func _enter_combat() -> void:
	if phase != Phase.DEPLOY:
		return
	phase = Phase.COMBAT
	map.show_deploy_overlay = false
	map.queue_redraw()
	if _mp_active:
		battle_total = 0
		for pid in player_units_by_peer.keys():
			battle_total += (player_units_by_peer[pid] as Array).size()
	else:
		battle_total = player_units.size()
	ai.activate(enemy_units.duplicate())
	if fog != null and fog.enabled:
		fog.refresh()
		# 部署阶段 _draw 提前返回；进入战斗后必须立即画一次迷雾，
		# 即使可见性快照恰好没变（fog 只在变化时重绘）。
		fog.queue_redraw()
	hud.set_phase_combat()
	hud.show_alert("战斗开始！")
	AudioManager.play("command", -4.0)
	_hint_timer = 3.0
	if not _mp_active and _tutorial:
		hud.show_combat_tutorial()
	if _mp_active and _replay == null:
		_replay = ReplayRecorder.new()
		_replay.start(config, ctx.seed_value, mp)


# ==================== 战斗主循环 ====================

func _process(delta: float) -> void:
	if _mp_active:
		if mp_manual_drive:
			# 无头验收：tick 完全由测试显式驱动，_process 不得插步
			return
		# 多人：固定 10Hz 逻辑帧，渲染层在 tick 之间插值（输入在 begin_tick 应用，先命令后模拟）
		_tick_accum += delta
		var guard := 0
		while _tick_accum >= TICK_DELTA and guard < 8:
			guard += 1
			_tick_accum -= TICK_DELTA
			_current_tick += 1
			if phase == Phase.DEPLOY:
				# 开战时机由主机统一定时广播（同一 tick 全端切换），避免 AI 起步错帧
				if _mp_combat_start_tick > 0 and _current_tick >= _mp_combat_start_tick:
					_enter_combat()
				elif _mp_combat_start_tick == 0 and (NetworkManager.is_host or not NetworkManager.is_online()):
					_mp_host_try_start()
			CommandBus.begin_tick(_current_tick)
			_sim_step(TICK_DELTA)
			CommandBus.flush_tick(_current_tick)
			_update_mp_overlay()
			if SyncState.should_check(_current_tick):
				var cs := SyncState.tick_checksum(_current_tick, ctx)
				if _replay != null:
					_replay.record_checksum(_current_tick, cs)
		return
	_sim_step(delta)


## 推进一帧逻辑（单机 = 真实 delta；多人 = 固定 TICK_DELTA）。
## 多人下额外的单位/AI/迷雾/空援推进集中在 _drive_sim，且顺序固定。
func _sim_step(dt: float) -> void:
	if phase == Phase.COMBAT:
		elapsed += dt
		hud.update_top(elapsed, _alive_count(enemy_units))
		if _tutorial:
			_update_hints(dt)
		_update_skill_cooldowns(dt)
		_update_buffs()
		_update_barrages()
		_update_reinforcements()
		if air_support != null:
			var armed_name := ""
			if _air_strafe_armed: armed_name = "strafe"
			elif _air_bomb_armed: armed_name = "bomb"
			elif _recon_armed: armed_name = "recon"
			elif _naval_armed: armed_name = "naval"
			hud.update_air_support(
				air_support.recon_cooldown, air_support.strafe_cooldown,
				air_support.bomb_cooldown, air_support.naval_cooldown,
				air_support.naval_available, air_support.air_available,
				armed_name
			)
	if _mp_active:
		_drive_sim(dt)
	_alert_cooldown = maxf(0.0, _alert_cooldown - dt)


## 固定顺序推进确定性模拟：AI 决策 → 弹道 → 各单位 → 迷雾 → 空中支援。
## 顺序一旦固定，所有端在同一 tick 的随机消耗与伤害结算顺序完全一致。
func _drive_sim(dt: float) -> void:
	if ai != null:
		ai.sim_step(dt)
	if fx != null:
		fx.sim_step(dt)
	if ctx == null:
		return
	for u in ctx.units_sorted():
		if u != null and is_instance_valid(u):
			u.sim_step(dt)
	if fog != null:
		fog.sim_step(dt)
	if air_support != null:
		air_support.sim_step(dt)


func _update_skill_cooldowns(delta: float) -> void:
	if skill_cooldowns.is_empty():
		return
	var changed := false
	for id in skill_cooldowns.keys():
		var left: float = skill_cooldowns[id] - delta
		if left <= 0.0:
			skill_cooldowns.erase(id)
		else:
			skill_cooldowns[id] = left
		changed = true
	if changed:
		hud.update_skill_cooldowns(skill_cooldowns)


## 乘算型增益：到期后除回系数
func _apply_factor_buff(units: Array, prop: String, factor: float, duration: float) -> void:
	var valid: Array = []
	for u in units:
		if u != null and is_instance_valid(u) and not u.dead:
			u.set(prop, u.get(prop) * factor)
			valid.append(u)
	if valid.is_empty():
		return
	_active_buffs.append({"kind": "factor", "units": valid, "prop": prop,
		"factor": factor, "until": elapsed + duration})


## 赋值型增益：到期后恢复默认值
func _apply_value_buff(units: Array, prop: String, value, revert, duration: float) -> void:
	var valid: Array = []
	for u in units:
		if u != null and is_instance_valid(u) and not u.dead:
			u.set(prop, value)
			valid.append(u)
	if valid.is_empty():
		return
	_active_buffs.append({"kind": "value", "units": valid, "prop": prop,
		"revert": revert, "until": elapsed + duration})


func _update_buffs() -> void:
	if _active_buffs.is_empty():
		return
	for i in range(_active_buffs.size() - 1, -1, -1):
		var b: Dictionary = _active_buffs[i]
		if elapsed < float(b["until"]):
			continue
		for u in b["units"]:
			if u == null or not is_instance_valid(u) or u.dead:
				continue
			if b["kind"] == "factor":
				u.set(b["prop"], u.get(b["prop"]) / float(b["factor"]))
			else:
				u.set(b["prop"], b["revert"])
		_active_buffs.remove_at(i)


## 炮火支援调度：延迟落弹，炮弹间隔落下
func _update_barrages() -> void:
	if _barrage_pending.is_empty():
		return
	for i in range(_barrage_pending.size() - 1, -1, -1):
		var b: Dictionary = _barrage_pending[i]
		if elapsed < float(b["at"]):
			continue
		# 首发提示
		if not b.get("announced", false):
			b["announced"] = true
			hud.show_alert("炮火覆盖！")
		var next_i: int = b["next_index"]
		if next_i < int(b["count"]):
			if elapsed >= float(b["next_at"]):
				_drop_barrage_shell(b)
				b["next_index"] = next_i + 1
				b["next_at"] = elapsed + float(b["interval"])
		if int(b["next_index"]) >= int(b["count"]) and elapsed >= float(b["next_at"]):
			_barrage_pending.remove_at(i)


func _drop_barrage_shell(b: Dictionary) -> void:
	var weapon: WeaponDef = DataLoader.get_weapon(b["weapon_id"])
	if weapon == null:
		return
	var center: Vector2 = b["center"]
	var radius: float = float(b["radius"]) * BattleMap.TILE
	var impact := center + Vector2.from_angle(ctx.rng.randf() * TAU) * ctx.rng.randf() * radius
	var from := impact + Vector2(ctx.rng.randf_range(-200, 200), -320)
	fx.mortar_shell(from, impact, weapon, null, Callable(self, "_apply_barrage_splash"))


## 玩家炮击溅射：只伤敌军
func _apply_barrage_splash(impact: Vector2, weapon: WeaponDef, shooter) -> void:
	fx.explosion(impact, weapon.splash_radius * BattleMap.TILE)
	AudioManager.play("explosion", -8.0)
	for n in _units():
		var u := n as Unit
		if u == null or u.dead or u.team != Unit.Team.ENEMY:
			continue
		var d := u.position.distance_to(impact)
		var radius: float = weapon.splash_radius * BattleMap.TILE
		if d > radius:
			continue
		var falloff := 1.0 - d / maxf(radius, 1.0)
		var dmg: int = weapon.damage_hard if u.armor > 0 else weapon.damage_soft
		u.add_suppression(weapon.suppression * 40.0 * falloff)
		u.take_damage(maxi(2, int(dmg * falloff)), null)


## 增援调度
func _update_reinforcements() -> void:
	if _reinforcements.is_empty():
		return
	for i in range(_reinforcements.size() - 1, -1, -1):
		var r: Dictionary = _reinforcements[i]
		if elapsed < float(r.get("at", 0.0)):
			continue
		var units_cfg: Dictionary = r.get("units", {})
		var tile_arr: Array = r.get("tile", [34, 14])
		var base_tile := Vector2i(int(tile_arr[0]), int(tile_arr[1]))
		var team := int(r.get("team", 1))
		var spawned := 0
		for def_id in ALL_UNIT_IDS:
			var count := int(units_cfg.get(def_id, 0))
			for j in count:
				var t := base_tile + Vector2i((spawned % 4) - 1, (spawned / 4) * 2)
				_spawn_unit(def_id, team, t)
				spawned += 1
		if spawned > 0:
			hud.show_alert("敌军增援抵达！" if team == Unit.Team.ENEMY else "我方增援抵达！")
			AudioManager.play("alert", -6.0)
		_reinforcements.remove_at(i)


func _update_hints(delta: float) -> void:
	_hint_timer -= delta
	if _hint_timer <= 0.0 and _hint_index < HINTS.size():
		hud.show_hint(HINTS[_hint_index], 6.0)
		_hint_index += 1
		_hint_timer = 8.0


func _alive_count(list: Array) -> int:
	var n := 0
	for u in list:
		if u != null and is_instance_valid(u) and not u.dead:
			n += 1
	return n


## 固定顺序的单位遍历源：多人下按 net_id 升序（各端一致），单机沿用原分组遍历。
func _units() -> Array:
	if ctx != null:
		return ctx.units_sorted()
	return get_tree().get_nodes_in_group("units")


func _apply_splash(impact: Vector2, weapon: WeaponDef, shooter: Unit) -> void:
	var radius: float = weapon.splash_radius * BattleMap.TILE
	for n in _units():
		var u := n as Unit
		if u == null or u.dead:
			continue
		if shooter != null and u.team == shooter.team:
			continue  # 不误伤己方
		var d := u.position.distance_to(impact)
		if d > radius:
			continue
		var falloff: float = 1.0 - d / radius
		var dmg := maxi(1, int(weapon.damage_soft * falloff))
		u.add_suppression(weapon.suppression * 30.0 * falloff)
		u.take_damage(dmg, shooter)


func _on_unit_died(unit: Unit) -> void:
	selected.erase(unit)
	for g in groups.keys():
		groups[g].erase(unit)
	if ctx != null:
		ctx.unregister_unit(unit)
	if _mp_active:
		_mp_check_outcome()
		return
	if phase != Phase.COMBAT:
		return
	if unit.team == Unit.Team.ENEMY:
		AudioManager.play("alert", -8.0)
	if _alive_count(enemy_units) == 0:
		_end_battle(true)
	elif _alive_count(player_units) == 0:
		_end_battle(false)


func _on_ammo_empty(unit: Unit) -> void:
	if _alert_cooldown <= 0.0:
		_alert_cooldown = 3.0
		hud.show_alert("%s 弹药耗尽！" % unit.unit_name)
		AudioManager.play("alert", -6.0)


func _on_order_refused(unit: Unit, reason: String) -> void:
	if _alert_cooldown <= 0.0:
		_alert_cooldown = 1.5
		hud.show_alert(reason)


func _on_build_completed(unit: Unit, tile: Vector2i, fort_type: String) -> void:
	map.add_fort(tile, fort_type, unit.team)
	fx.text_popup(map.tile_center(tile), "%s建成" % BattleMap.FORT_INFO[fort_type]["name"],
		Color(0.4, 0.85, 0.5))
	AudioManager.play("levelup", -10.0)
	unit.add_exp(8.0)


# ==================== 炮火支援 ====================

func _toggle_barrage_mode() -> void:
	if phase != Phase.COMBAT:
		return
	if _barrage_skill_id != "":
		hud.show_alert("技能炮击模式已激活，点击目标区域")
		return
	if barrage_charges <= 0:
		hud.show_alert("炮火支援次数耗尽！")
		return
	_barrage_armed = not _barrage_armed
	_build_armed = ""
	_recon_armed = false
	hud.update_barrage(barrage_charges, _barrage_armed)
	if _barrage_armed:
		hud.show_alert("炮火支援：点击目标区域")


func _order_barrage(center: Vector2, skill_id := "") -> void:
	if _mp_active:
		CommandBus.push_local(CommandBus.Cmd.CALL_BARRAGE,
			{"center": [center.x, center.y], "skill_id": skill_id})
		fx.order_marker(center, Color(1.0, 0.6, 0.25))
		hud.show_alert("炮火支援已呼叫，弹幕即将抵达")
		AudioManager.play("command", -6.0)
		return
	_queue_barrage(center, skill_id)


## 实际把弹幕入队（单机直接调用；多人由命令应用回调调用，保证各端一致）。
func _queue_barrage(center: Vector2, skill_id := "") -> void:
	var weapon_id := "barrage_105mm"
	var count := 6
	var radius := 2.2
	var interval := 0.35
	if skill_id != "":
		var s := DataLoader.get_skill(skill_id)
		if skill_id == "precision_barrage":
			count = 5
			radius = 1.2
		elif skill_id == "fire_coverage":
			count = 8
			radius = 3.0
			interval = 0.3
	else:
		barrage_charges -= 1
		hud.update_barrage(barrage_charges, false)
	fx.order_marker(center, Color(1.0, 0.3, 0.25))
	fx.text_popup(center, "炮火来袭！", Color(1.0, 0.5, 0.3))
	AudioManager.play("command", -4.0)
	_barrage_pending.append({
		"at": elapsed + BARRAGE_DELAY,
		"next_at": elapsed + BARRAGE_DELAY,
		"next_index": 0,
		"center": center,
		"weapon_id": weapon_id,
		"count": count,
		"radius": radius,
		"interval": interval,
	})


func _toggle_air_recon() -> void:
	if phase != Phase.COMBAT: return
	if not air_support.can_call_recon():
		hud.show_alert("侦察机冷却中或不可用")
		return
	_recon_armed = not _recon_armed
	_air_strafe_armed = false
	_air_bomb_armed = false
	_naval_armed = false
	_barrage_armed = false
	_build_armed = ""
	hud.show_alert("空中侦察：点击目标侦察区域" if _recon_armed else "已取消侦察")


func _toggle_air_strafe() -> void:
	if phase != Phase.COMBAT: return
	if not air_support.can_call_strafe():
		hud.show_alert("攻击机扫射冷却中或不可用")
		return
	_air_strafe_armed = not _air_strafe_armed
	_air_bomb_armed = false
	_recon_armed = false
	_naval_armed = false
	_barrage_armed = false
	_build_armed = ""
	hud.show_alert("攻击机扫射：点击目标扫荡区域" if _air_strafe_armed else "已取消扫射")


func _toggle_air_bomb() -> void:
	if phase != Phase.COMBAT: return
	if not air_support.can_call_bomb():
		hud.show_alert("轰炸机冷却中或不可用")
		return
	_air_bomb_armed = not _air_bomb_armed
	_air_strafe_armed = false
	_recon_armed = false
	_naval_armed = false
	_barrage_armed = false
	_build_armed = ""
	hud.show_alert("地毯轰炸：点击轰炸中心区域" if _air_bomb_armed else "已取消轰炸")


func _toggle_naval() -> void:
	if phase != Phase.COMBAT: return
	if not air_support.can_call_naval():
		hud.show_alert("舰炮支援冷却中或不可用")
		return
	_naval_armed = not _naval_armed
	_air_strafe_armed = false
	_air_bomb_armed = false
	_recon_armed = false
	_barrage_armed = false
	_build_armed = ""
	hud.show_alert("舰炮支援：点击炮击落弹区域" if _naval_armed else "已取消舰炮")


func _on_advisor_clicked() -> void:
	var my_alive := 0
	var enemy_alive := 0
	var my_tanks := 0
	var enemy_tanks := 0
	var enemy_mortars := 0
	var low_ammo := false
	var suppressed := 0
	for u in player_units:
		if u != null and is_instance_valid(u) and not u.dead:
			my_alive += 1
			if u.is_vehicle() and u.def.id != "supply_truck":
				my_tanks += 1
			if u.ammo_ratio() < 0.25 and u.def.ammo_capacity > 0:
				low_ammo = true
			if u.is_suppressed():
				suppressed += 1
	for u in enemy_units:
		if u != null and is_instance_valid(u) and not u.dead:
			enemy_alive += 1
			if u.is_vehicle():
				enemy_tanks += 1
			if u.def.id == "infantry_mortar":
				enemy_mortars += 1
	var advice := AIAdvisor.get_tactical_advice({
		"my_alive": my_alive,
		"enemy_alive": enemy_alive,
		"my_tanks": my_tanks,
		"enemy_tanks": enemy_tanks,
		"enemy_mortars": enemy_mortars,
		"weather": weather,
		"low_ammo": low_ammo,
		"suppressed": suppressed,
	})
	hud.show_advisor_dialog(advice)


# ==================== 工兵建造 ====================

func _on_build_clicked(fort_type: String) -> void:
	if phase != Phase.COMBAT or not _has_engineer_selected():
		return
	if _build_armed == fort_type:
		_build_armed = ""
	else:
		_build_armed = fort_type
		_barrage_armed = false
		_recon_armed = false
		hud.update_barrage(barrage_charges, false)
	hud.set_build_armed(_build_armed)


func _has_engineer_selected() -> bool:
	for u in selected:
		if u != null and is_instance_valid(u) and not u.dead and u.def.can_build:
			return true
	return false


func _order_build_at(world_pos: Vector2) -> void:
	var tile := map.world_to_tile(world_pos)
	if not map.in_bounds(tile):
		return
	if map.fort_at(tile) != "":
		hud.show_alert("该位置已有工事！")
		return
	var any := false
	var builders: Array[Unit] = []
	for u in selected:
		if u != null and is_instance_valid(u) and not u.dead and u.def.can_build:
			builders.append(u)
	if _mp_active:
		if builders.is_empty():
			return
		CommandBus.push_local(CommandBus.Cmd.BUILD_FORT, {
			"unit_ids": _mp_net_ids(builders),
			"tile": [tile.x, tile.y],
			"fort_type": _build_armed,
		})
		fx.order_marker(map.tile_center(tile), Color(0.4, 0.85, 0.5))
		AudioManager.play("command", -8.0)
		_build_armed = ""
		hud.set_build_armed("")
		return
	for u in builders:
		u.order_build(tile, _build_armed)
		any = true
	if any:
		fx.order_marker(map.tile_center(tile), Color(0.4, 0.85, 0.5))
		AudioManager.play("command", -8.0)
		_build_armed = ""
		hud.set_build_armed("")


# ==================== 指挥官技能 ====================

func _on_skill_clicked(skill_id: String) -> void:
	if phase != Phase.COMBAT:
		return
	if skill_cooldowns.has(skill_id):
		hud.show_alert("技能冷却中…")
		return
	var s := DataLoader.get_skill(skill_id)
	if s.is_empty():
		return
	if _mp_active:
		# 多人：目标区域类技能只在本端「进入待选态」，落点随后由 CALL_BARRAGE / RECON 下发
		if skill_id in ["precision_barrage", "fire_coverage", "air_recon"]:
			_activate_skill(skill_id, s)
			return
		var tgt_mode := String(s.get("effects", {}).get("target", "selected"))
		var targets := _skill_targets(tgt_mode)
		if targets.is_empty():
			hud.show_alert("没有可用目标")
			return
		CommandBus.push_local(CommandBus.Cmd.CALL_SKILL,
			{"skill_id": skill_id, "target_net_ids": _mp_net_ids(targets)})
		return
	if int(s.get("rank_required", 1)) > GameManager.rank:
		hud.show_alert("军衔不足，无法使用该技能")
		return
	if _activate_skill(skill_id, s):
		var cd := float(s.get("cooldown", 60)) * _barrage_cd_mult
		if cd > 0.0:
			skill_cooldowns[skill_id] = cd
		hud.update_skill_cooldowns(skill_cooldowns)


func _activate_skill(skill_id: String, s: Dictionary) -> bool:
	var effects: Dictionary = s.get("effects", {})
	var duration := float(s.get("duration", 0.0))
	var skill_name := String(s.get("name", skill_id))
	var targets: Array = []
	match skill_id:
		"inspire_charge", "focus_fire", "all_out_attack":
			targets = _skill_targets(String(effects.get("target", "selected")))
			if targets.is_empty():
				hud.show_alert("没有可用目标")
				return false
			_apply_factor_buff(targets, "dmg_mult", float(effects.get("dmg_mult", 1.0)), duration)
			if effects.has("speed_mult"):
				_apply_factor_buff(targets, "speed_mult", float(effects["speed_mult"]), duration)
			_fx_skill_used(skill_name, targets)
		"hold_position", "steel_torrent":
			targets = _skill_targets(String(effects.get("target", "selected")))
			if targets.is_empty():
				hud.show_alert("没有可用目标")
				return false
			_apply_factor_buff(targets, "dmg_taken_mult", float(effects.get("dmg_taken", 1.0)), duration)
			_fx_skill_used(skill_name, targets)
		"elastic_defense":
			targets = _skill_targets("all")
			_apply_value_buff(targets, "no_rout", true, false, duration)
			_fx_skill_used(skill_name, targets)
		"never_retreat":
			targets = _skill_targets("all")
			_apply_value_buff(targets, "morale_lock", 80.0, -1.0, duration)
			_fx_skill_used(skill_name, targets)
		"precision_barrage", "fire_coverage":
			_barrage_skill_id = skill_id
			_barrage_armed = true
			_build_armed = ""
			hud.show_alert("%s：点击目标区域" % skill_name)
		"air_recon":
			_recon_armed = true
			_barrage_armed = false
			hud.show_alert("空中侦察：点击侦察中心")
		"full_support":
			var resupplied := 0
			for u in player_units:
				if u != null and is_instance_valid(u) and not u.dead and u.def.ammo_capacity > 0:
					u.ammo = u.def.ammo_capacity
					resupplied += 1
			hud.show_alert("空投补给！%d 个单位弹药补满" % resupplied)
			for u in player_units:
				if u != null and is_instance_valid(u) and not u.dead:
					fx.text_popup(u.position, "补满", Color(0.4, 0.85, 0.5))
			_barrage_skill_id = skill_id
			_barrage_armed = true
			hud.show_alert("精确炮击：点击目标区域")
		_:
			return false
	return true


func _skill_targets(target: String) -> Array:
	var list: Array = []
	match target:
		"selected":
			for u in selected:
				if u != null and is_instance_valid(u) and not u.dead and int(u.team) == ctx.view_team:
					list.append(u)
		"vehicles":
			for u in player_units:
				if u != null and is_instance_valid(u) and not u.dead and u.is_vehicle() and u.def.id != "supply_truck":
					list.append(u)
		_:
			for u in player_units:
				if u != null and is_instance_valid(u) and not u.dead:
					list.append(u)
	return list


func _fx_skill_used(name: String, targets: Array) -> void:
	hud.show_alert("技能：%s 生效！" % name)
	AudioManager.play("levelup", -6.0)
	for u in targets:
		if u != null and is_instance_valid(u) and not u.dead:
			fx.text_popup(u.position, name, Color(1.0, 0.85, 0.3))


func _order_recon(center: Vector2) -> void:
	if _mp_active:
		CommandBus.push_local(CommandBus.Cmd.RECON, {"center": [center.x, center.y]})
		fx.order_marker(center, Color(0.5, 0.8, 1.0))
		hud.show_alert("侦察机已出发，区域已揭示 30 秒")
		AudioManager.play("command", -4.0)
		return
	if air_support != null and air_support.call_recon(center):
		return
	var radius := 10.0
	var s := DataLoader.get_skill("air_recon")
	if not s.is_empty():
		radius = float(s.get("effects", {}).get("reveal_radius", 10.0))
	fog.reveal_area(center, radius, 30.0)
	fx.order_marker(center, Color(0.5, 0.8, 1.0))
	hud.show_alert("侦察机已出发，区域已揭示 30 秒")
	AudioManager.play("command", -4.0)


func _on_retreat() -> void:
	get_tree().paused = false
	if phase == Phase.COMBAT:
		_end_battle(false, true)
	elif phase == Phase.DEPLOY:
		if config.get("campaign", false):
			_goto_campaign()
		else:
			_goto_menu()


func _goto_campaign() -> void:
	get_tree().paused = false
	GameManager.start_campaign()


func _end_battle(victory: bool, retreated := false) -> void:
	if phase == Phase.RESULT:
		return
	phase = Phase.RESULT
	ai.active = false
	var kills: int = enemy_units.size() - _alive_count(enemy_units)
	var losses := 0
	var growth_lines: Array = []
	for u in player_units:
		if u == null or not is_instance_valid(u):
			losses += 1
			continue
		if u.dead:
			losses += 1
		else:
			u.add_exp(10.0)
			if u.exp_level > u.start_level:
				growth_lines.append("%s：%s → %s ⬆" % [
					u.unit_name, Combat.level_name(u.start_level), Combat.level_name(u.exp_level)])
			else:
				growth_lines.append("%s：%s（经验 %d）" % [u.unit_name, Combat.level_name(u.exp_level), u.exp_points])
	if growth_lines.is_empty():
		growth_lines.append("无幸存单位")
	# 战役手动战斗：收集幸存单位供战役层结算
	if config.get("campaign", false):
		var player_survivors: Array = []
		for u in player_units:
			if u != null and is_instance_valid(u) and not u.dead:
				player_survivors.append(u.def.id)
		var enemy_survivors: Array = []
		for u in enemy_units:
			if u != null and is_instance_valid(u) and not u.dead:
				enemy_survivors.append(u.def.id)
		GameManager.pending_campaign_battle = {
			"victory": victory,
			"retreated": retreated,
			"player_survivors": player_survivors,
			"enemy_survivors": enemy_survivors,
		}
	var losses_pct := float(losses) / maxf(battle_total, 1.0)
	var rating := "F"
	if victory:
		if losses_pct < 0.1:
			rating = "S"
		elif losses_pct < 0.3:
			rating = "A"
		elif losses_pct < 0.5:
			rating = "B"
		else:
			rating = "C"
	var result: Dictionary = GameManager.report_battle_result(victory, rating, kills, losses)
	AdaptiveDifficulty.record_battle(victory)
	if victory and config.has("mission_id"):
		GameManager.complete_mission(String(config["mission_id"]))
	AudioManager.play("victory" if victory else "defeat", -4.0)
	hud.show_result({
		"victory": victory,
		"rating": rating,
		"rep_gained": result.rep_gained,
		"promoted_to": result.promoted_to,
		"reputation": GameManager.reputation,
		"next_rep": GameManager.next_rank_reputation(),
		"kills": kills,
		"losses": losses,
		"total": battle_total,
		"time": int(elapsed),
		"growth_text": "\n".join(growth_lines),
		"skill_points": result.skill_points,
		"from_campaign": bool(config.get("campaign", false)),
		"from_mode": String(config.get("from_mode", "")),
	})


# ==================== 暂停/重开 ====================

func _toggle_pause() -> void:
	if phase == Phase.RESULT:
		return
	var pausing := not get_tree().paused
	get_tree().paused = pausing
	hud.show_pause_menu(pausing, bool(config.get("campaign", false)))


func _open_settings() -> void:
	if _settings_dialog == null:
		_settings_dialog = SettingsDialog.new()
		_settings_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_settings_dialog)
	_settings_dialog.visible = true


func _open_help() -> void:
	if _help_dialog == null:
		_help_dialog = HelpDialog.new()
		_help_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_help_dialog)
	_help_dialog.visible = true


func _restart() -> void:
	get_tree().paused = false
	GameManager.start_battle(config)


func _goto_menu() -> void:
	get_tree().paused = false
	var from: String = String(config.get("from_mode", ""))
	match from:
		"mission_select":
			GameManager.goto_mission_select()
		"historical_select":
			GameManager.goto_historical()
		"random_battle":
			GameManager.goto_random_battle()
		_:
			GameManager.goto_main_menu()


# ==================== 选择与指令 ====================

func set_selection(units: Array) -> void:
	for u in selected:
		if u != null and is_instance_valid(u):
			u.selected = false
	selected.clear()
	for u in units:
		if u != null and is_instance_valid(u) and not u.dead:
			u.selected = true
			selected.append(u)
	hud.set_selection(selected)
	if not selected.is_empty():
		AudioManager.play("select", -10.0)


func _unit_at(world_pos: Vector2) -> Unit:
	var best: Unit = null
	var best_d := 24.0
	for n in _units():
		var u := n as Unit
		if u == null or u.dead:
			continue
		var d := u.position.distance_to(world_pos)
		if d < best_d:
			best_d = d
			best = u
	return best


func _issue_move(world_pos: Vector2, attack_move: bool) -> void:
	var actors: Array[Unit] = []
	for u in selected:
		if int(u.team) == ctx.view_team:
			actors.append(u)
	if actors.is_empty():
		return
	if _mp_active:
		CommandBus.push_local(
			CommandBus.Cmd.ORDER_ATTACK_MOVE if attack_move else CommandBus.Cmd.ORDER_MOVE,
			{"unit_ids": _mp_net_ids(actors), "dest": [world_pos.x, world_pos.y], "attack_move": attack_move})
		fx.order_marker(world_pos, Color(0.4, 0.9, 0.5) if not attack_move else Color(1.0, 0.6, 0.25))
		AudioManager.play("move" if not attack_move else "command", -8.0)
		return
	actors.sort_custom(func(a, b): return a.position.y < b.position.y)
	var offsets := _formation_offsets(actors.size())
	for i in actors.size():
		actors[i].order_move(world_pos + offsets[i], attack_move)
	fx.order_marker(world_pos, Color(0.4, 0.9, 0.5) if not attack_move else Color(1.0, 0.6, 0.25))
	AudioManager.play("move" if not attack_move else "command", -8.0)


func _issue_attack(target: Unit) -> void:
	var actors: Array[Unit] = []
	for u in selected:
		if int(u.team) == ctx.view_team and u != target:
			actors.append(u)
	if actors.is_empty():
		return
	if _mp_active:
		CommandBus.push_local(CommandBus.Cmd.ORDER_ATTACK,
			{"unit_ids": _mp_net_ids(actors), "target_net_id": target.net_id})
		fx.order_marker(target.position, Color(1.0, 0.35, 0.3))
		AudioManager.play("command", -8.0)
		return
	for u in actors:
		u.order_attack(target)
	fx.order_marker(target.position, Color(1.0, 0.35, 0.3))
	AudioManager.play("command", -8.0)


func _formation_offsets(n: int) -> Array[Vector2]:
	var offs: Array[Vector2] = []
	var cols := ceili(sqrt(float(n)))
	var rows := ceili(float(n) / cols)
	for i in n:
		var cx := float(i % cols) - (cols - 1) / 2.0
		var cy := float(floori(i / cols)) - (rows - 1) / 2.0
		offs.append(Vector2((cx - cy) * float(IsoRenderer.HALF_W), (cx + cy) * float(IsoRenderer.HALF_H)) * 0.85)
	return offs


func _on_order_attack_move() -> void:
	if phase != Phase.COMBAT:
		return
	_attack_move_armed = not _attack_move_armed
	hud.show_alert("攻击移动 [T]：右键点击目标推进交战" if _attack_move_armed else "已取消攻击移动")


func _on_order_stop() -> void:
	if phase != Phase.COMBAT:
		return
	var actors := _mp_local_actors()
	if _mp_active:
		CommandBus.push_local(CommandBus.Cmd.ORDER_STOP, {"unit_ids": _mp_net_ids(actors)})
	else:
		for u in actors:
			u.order_stop()
	hud.show_alert("已下达原地停步待命 [H]")


func _on_order_hold() -> void:
	if phase != Phase.COMBAT:
		return
	var actors := _mp_local_actors()
	if _mp_active:
		CommandBus.push_local(CommandBus.Cmd.ORDER_HOLD, {"unit_ids": _mp_net_ids(actors)})
	else:
		for u in actors:
			u.order_hold()
	hud.show_alert("已下达阵地警戒防御 [G]：减伤 20%")


func _on_order_focus_cam() -> void:
	if not selected.is_empty() and is_instance_valid(selected[0]):
		cam.focus_world(selected[0].position)
	elif map != null:
		cam.focus_world(map.tile_center(Vector2i(int(BattleMap.MAP_W / 2), int(BattleMap.MAP_H / 2))))


func _screen_to_world(screen_pos: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * screen_pos


# ==================== 输入 ====================

func _unhandled_input(event: InputEvent) -> void:
	if phase == Phase.RESULT:
		return
	if event is InputEventMouseButton:
		_handle_mouse(event)
	elif event is InputEventMouseMotion:
		if _rmb_down:
			if event.position.distance_to(_rmb_start) > 6.0:
				_rmb_dragged = true
			if _rmb_dragged and cam != null:
				cam.position -= event.relative / cam.zoom.x
				cam._clamp_to_map()
		if _dragging:
			var r := Rect2(_drag_start, event.position - _drag_start).abs()
			hud.set_drag_rect(r)
	elif event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event)


func _handle_mouse(event: InputEventMouseButton) -> void:
	var world := _screen_to_world(event.position)
	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if phase == Phase.DEPLOY:
				if placing_index >= 0:
					_try_place_at(world)
				return
			# 模式点击：炮击 / 建造 / 侦察
			if phase == Phase.COMBAT and _barrage_armed:
				var sid := _barrage_skill_id
				_barrage_armed = false
				_barrage_skill_id = ""
				_order_barrage(world, sid)
				return
			if phase == Phase.COMBAT and _build_armed != "":
				_order_build_at(world)
				return
			if phase == Phase.COMBAT and _recon_armed:
				_recon_armed = false
				_order_recon(world)
				return
			if phase == Phase.COMBAT and _air_strafe_armed:
				_air_strafe_armed = false
				_mp_call_air("strafe", world)
				return
			if phase == Phase.COMBAT and _air_bomb_armed:
				_air_bomb_armed = false
				_mp_call_air("bomb", world)
				return
			if phase == Phase.COMBAT and _naval_armed:
				_naval_armed = false
				_mp_call_air("naval", world)
				return
			_drag_start = event.position
			_dragging = true
		elif _dragging:
			_dragging = false
			hud.set_drag_rect(Rect2())
			var dist := event.position.distance_to(_drag_start)
			if dist < 7.0:
				var u := _unit_at(world)
				if u != null:
					if event.shift_pressed and u.team == Unit.Team.PLAYER:
						if u in selected:
							u.selected = false
							selected.erase(u)
							hud.set_selection(selected)
						else:
							selected.append(u)
							u.selected = true
							hud.set_selection(selected)
					else:
						set_selection([u])
				elif not event.shift_pressed:
					set_selection([])
			else:
				_box_select(_drag_start, event.position, event.shift_pressed)
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			_rmb_down = true
			_rmb_start = event.position
			_rmb_dragged = false
		else:
			if _rmb_down:
				_rmb_down = false
				if not _rmb_dragged:
					if phase == Phase.DEPLOY:
						if placing_index >= 0:
							hud.clear_deploy_card_highlight(placing_index)
							placing_index = -1
						return
					var u := _unit_at(world)
					if u != null and u.team == Unit.Team.ENEMY:
						_issue_attack(u)
					else:
						var attack_move := _attack_move_armed or Input.is_key_pressed(KEY_T) or event.ctrl_pressed
						_issue_move(world, attack_move)
						_attack_move_armed = false


func _box_select(start: Vector2, end: Vector2, additive: bool) -> void:
	var r := Rect2(start, end - start).abs()
	var r_world := Rect2(_screen_to_world(r.position), _screen_to_world(r.end) - _screen_to_world(r.position))
	var picked: Array[Unit] = []
	if additive:
		picked.assign(selected)
	for n in _units():
		var u := n as Unit
		if u == null or u.dead or u.team != Unit.Team.PLAYER:
			continue
		if r_world.has_point(u.position) and not picked.has(u):
			picked.append(u)
	set_selection(picked)


func _handle_key(event: InputEventKey) -> void:
	var keycode := event.keycode
	if keycode == KEY_ESCAPE:
		if _settings_dialog != null and _settings_dialog.visible:
			_settings_dialog.visible = false
			return
		if _help_dialog != null and _help_dialog.visible:
			_help_dialog.visible = false
			return
		if hud.advisor_overlay != null and hud.advisor_overlay.visible:
			hud.advisor_overlay.hide()
			return
		if hud.pause_overlay != null and hud.pause_overlay.visible:
			_toggle_pause()
			return
		if _air_strafe_armed or _air_bomb_armed or _naval_armed or _recon_armed or _barrage_armed or _build_armed != "":
			_air_strafe_armed = false
			_air_bomb_armed = false
			_naval_armed = false
			_recon_armed = false
			_barrage_armed = false
			_build_armed = ""
			hud.update_barrage(barrage_charges, false)
			hud.set_build_armed("")
			hud.show_alert("已取消操作")
			return
		if phase == Phase.DEPLOY and placing_index >= 0:
			hud.clear_deploy_card_highlight(placing_index)
			placing_index = -1
		elif not selected.is_empty():
			set_selection([])
		else:
			_toggle_pause()
		return

	# 相机控制（部署阶段与战斗阶段均可用）
	match keycode:
		KEY_Q:
			if cam != null:
				cam.quick_pan_left()
				if hud != null:
					hud.show_alert("战术视野：向左快速巡视 (Q)")
			return
		KEY_E:
			if cam != null:
				cam.quick_pan_right()
				if hud != null:
					hud.show_alert("战术视野：向右快速巡视 (E)")
			return
		KEY_R, KEY_HOME:
			if cam != null:
				cam.reset_view()
				if hud != null:
					hud.show_alert("战术视野：重置居中交火带 (缩放 1.0x)")
			return
		KEY_PAGEUP, KEY_BRACKETLEFT:
			if cam != null:
				cam.zoom_by(1.15)
			return
		KEY_PAGEDOWN, KEY_BRACKETRIGHT:
			if cam != null:
				cam.zoom_by(0.85)
			return
		KEY_F1:
			_open_help()
			return

	if phase == Phase.DEPLOY:
		if keycode == KEY_H:
			_open_help()
			return
		return
	match keycode:
		KEY_A:
			if event.ctrl_pressed:
				var all: Array[Unit] = []
				for n in _units():
					var u := n as Unit
					if u != null and not u.dead and u.team == Unit.Team.PLAYER:
						all.append(u)
				set_selection(all)
				hud.show_alert("全选我军存活部队 (Ctrl+A)")
		KEY_T:
			_on_order_attack_move()
		KEY_H:
			_on_order_stop()
		KEY_G:
			_on_order_hold()
		KEY_F:
			_on_order_focus_cam()
		KEY_B:
			_toggle_barrage_mode()
		KEY_Z, KEY_F1:
			_on_build_clicked("sandbag")
		KEY_X, KEY_F2:
			_on_build_clicked("trench")
		KEY_C, KEY_F3:
			_on_build_clicked("mine")
		KEY_V:
			if _mp_active and _mp_spectator:
				_mp_cycle_follow()
			return
		KEY_SPACE:
			_toggle_pause()
		_:
			if keycode >= KEY_0 and keycode <= KEY_9:
				var num := keycode - KEY_0
				if event.ctrl_pressed:
					var members: Array[Unit] = []
					for u in selected:
						if int(u.team) == ctx.view_team:
							members.append(u)
					if not members.is_empty():
						groups[num] = members
						if _mp_active:
							CommandBus.push_local(CommandBus.Cmd.SET_GROUP,
								{"index": num, "unit_ids": _mp_net_ids(members)})
						hud.show_alert("编组 %d 已创建（%d 个单位）" % [num, members.size()])
				else:
					var g: Array = groups.get(num, [])
					var valid: Array[Unit] = []
					for u in g:
						if u != null and is_instance_valid(u) and not u.dead:
							valid.append(u)
					if not valid.is_empty():
						set_selection(valid)


# ==================== 多人对局（合作战 / PvP / 观战） ====================

func _mp_net_ids(units: Array) -> Array:
	var ids: Array = []
	for u in units:
		if u != null and is_instance_valid(u) and not u.dead:
			ids.append(int(u.net_id))
	ids.sort()
	return ids


func _mp_resolve(ids: Array) -> Array[Unit]:
	var out: Array[Unit] = []
	for nid in ids:
		var u = ctx.find_unit(int(nid))
		if u != null and is_instance_valid(u) and not u.dead:
			out.append(u)
	out.sort_custom(func(a, b): return a.net_id < b.net_id)
	return out


func _mp_local_actors() -> Array[Unit]:
	var out: Array[Unit] = []
	for u in selected:
		if u != null and is_instance_valid(u) and not u.dead and int(u.team) == ctx.view_team:
			out.append(u)
	return out


func _mp_peer_units(peer_id: int) -> Array:
	if player_units_by_peer.has(peer_id):
		return player_units_by_peer[peer_id]
	return []


func _mp_call_air(kind: String, center: Vector2) -> void:
	if _mp_active:
		CommandBus.push_local(CommandBus.Cmd.CALL_AIR, {"kind": kind, "center": [center.x, center.y]})
		return
	match kind:
		"strafe":
			air_support.call_strafe(center)
		"bomb":
			air_support.call_bomb(center)
		"naval":
			air_support.call_naval(center)


# ---- 规则装配 ----

func _mp_setup_rules() -> void:
	if not _mp_is_pvp:
		var cnt := MpMatch.combatants(mp_players, mp).size()
		config["enemy"] = MpMatch.enemy_force(maxi(cnt, 2), int(config.get("difficulty", 3)))
	skill_cooldowns_by_peer.clear()
	barrage_charges_by_peer.clear()
	var barrages := int(config.get("barrages", 2))
	for pid in MpMatch.combatants(mp_players, mp):
		skill_cooldowns_by_peer[int(pid)] = {}
		barrage_charges_by_peer[int(pid)] = barrages
	CommandBus.validator = Callable(self, "_mp_validate")
	CommandBus.applier = Callable(self, "_mp_apply")
	CommandBus.spectator_check = func(pid: int) -> bool: return MpMatch.is_spectator(mp_players, pid)
	CommandBus.batch_applied.connect(_mp_on_batch_applied)
	_build_mp_overlay()
	if _mp_spectator:
		hud.show_alert("观战模式：只读，可自由观览全场")
		if NetworkManager.is_online() and not NetworkManager.is_host:
			SyncState.request_snapshot.rpc_id(1, "mid-join")


func _mp_build_pending() -> void:
	player_pending.clear()
	player_units_by_peer.clear()
	for pid in MpMatch.combatants(mp_players, mp):
		var lo := MpMatch.loadout(mp, MpMatch.team_of(mp_players, int(pid)))
		var list: Array = []
		var names := {}
		for def_id in ALL_UNIT_IDS:
			var count := int(lo.get(def_id, 0))
			for i in count:
				var def := DataLoader.get_unit(def_id)
				if def == null:
					continue
				names[def_id] = int(names.get(def_id, 0)) + 1
				list.append({
					"def_id": def_id,
					"name": "第%d%s" % [names[def_id], def.display_name],
					"placed": false,
				})
		player_pending[int(pid)] = list
		var arr: Array = []
		player_units_by_peer[int(pid)] = arr
	if player_units_by_peer.has(_mp_local_peer):
		player_units = player_units_by_peer[_mp_local_peer]
		pending_defs = player_pending[_mp_local_peer]
	else:
		player_units = []
		pending_defs = []
	hud.setup_deploy_cards(pending_defs)


func _mp_all_placed(peer_id: int) -> bool:
	var list: Array = player_pending.get(peer_id, [])
	if list.is_empty():
		return false
	for e in list:
		if not bool(e["placed"]):
			return false
	return true


func _mp_all_players_deployed() -> bool:
	var ids := MpMatch.combatants(mp_players, mp)
	if ids.is_empty():
		return false
	for pid in ids:
		if not _mp_all_placed(int(pid)):
			return false
	return true


func _mp_host_try_start() -> void:
	if phase != Phase.DEPLOY or _mp_combat_start_tick > 0:
		return
	if not _mp_all_players_deployed():
		return
	if NetworkManager.is_online():
		if not NetworkManager.is_host:
			return
		if not NetworkManager.all_ready():
			return
		mp_schedule_combat.rpc(_current_tick + CommandBus.INPUT_DELAY_TICKS)
	else:
		_mp_combat_start_tick = _current_tick + 1


@rpc("authority", "reliable", "call_local")
func mp_schedule_combat(tick: int) -> void:
	_mp_combat_start_tick = maxi(tick, _current_tick + 1)


# ---- 主机校验（权威铁律：越权/重放/非法目标一律拒绝） ----

func _mp_validate(cmd_type: int, payload: Dictionary, sender: int) -> bool:
	if not _mp_active:
		return true
	if sender <= 0 or MpMatch.is_spectator(mp_players, sender):
		return false
	match cmd_type:
		CommandBus.Cmd.DEPLOY_UNIT:
			var list: Array = player_pending.get(sender, [])
			var slot := int(payload.get("slot", -1))
			if slot < 0 or slot >= list.size() or bool(list[slot]["placed"]):
				return false
			var t: Array = payload.get("tile", [])
			if t.size() < 2:
				return false
			var tile := Vector2i(int(t[0]), int(t[1]))
			if not map.in_bounds(tile):
				return false
			return MpMatch.tile_in_deploy_zone(tile, MpMatch.team_of(mp_players, sender), mp)
		CommandBus.Cmd.ORDER_MOVE, CommandBus.Cmd.ORDER_ATTACK_MOVE:
			var d: Array = payload.get("dest", [])
			if d.size() < 2:
				return false
			return _mp_owns_all(Array(payload.get("unit_ids", [])), sender)
		CommandBus.Cmd.ORDER_ATTACK:
			var tgt = ctx.find_unit(int(payload.get("target_net_id", -1)))
			if tgt == null or tgt.dead:
				return false
			return _mp_owns_all(Array(payload.get("unit_ids", [])), sender)
		CommandBus.Cmd.ORDER_STOP, CommandBus.Cmd.ORDER_HOLD, CommandBus.Cmd.SET_GROUP:
			return _mp_owns_all(Array(payload.get("unit_ids", [])), sender)
		CommandBus.Cmd.BUILD_FORT:
			if not _mp_owns_all(Array(payload.get("unit_ids", [])), sender):
				return false
			var t2: Array = payload.get("tile", [])
			if t2.size() < 2:
				return false
			var tile2 := Vector2i(int(t2[0]), int(t2[1]))
			return map.in_bounds(tile2) and map.fort_at(tile2) == ""
		CommandBus.Cmd.CALL_SKILL:
			var sid := String(payload.get("skill_id", ""))
			if sid == "" or DataLoader.get_skill(sid).is_empty():
				return false
			return not (skill_cooldowns_by_peer.get(sender, {}) as Dictionary).has(sid)
		CommandBus.Cmd.CALL_BARRAGE:
			var sid2 := String(payload.get("skill_id", ""))
			if sid2 != "":
				if (skill_cooldowns_by_peer.get(sender, {}) as Dictionary).has(sid2):
					return false
			elif int(barrage_charges_by_peer.get(sender, 0)) <= 0:
				return false
			return (payload.get("center", []) as Array).size() >= 2
		CommandBus.Cmd.RECON, CommandBus.Cmd.CALL_AIR:
			return (payload.get("center", []) as Array).size() >= 2
	return true


func _mp_owns_all(ids: Array, sender: int) -> bool:
	if ids.is_empty():
		return false
	for nid in ids:
		var u = ctx.find_unit(int(nid))
		if u == null or u.dead or not MpMatch.owns_unit(u, sender):
			return false
	return true


# ---- 命令应用（各端执行同一份逻辑，保证一致） ----

func _mp_apply(cmd_type: int, payload: Dictionary, sender: int) -> void:
	match cmd_type:
		CommandBus.Cmd.DEPLOY_UNIT:
			_mp_apply_deploy(payload, sender)
		CommandBus.Cmd.ORDER_MOVE, CommandBus.Cmd.ORDER_ATTACK_MOVE:
			var d: Array = payload.get("dest", [0.0, 0.0])
			var am := bool(payload.get("attack_move", cmd_type == CommandBus.Cmd.ORDER_ATTACK_MOVE))
			_mp_apply_move(Array(payload.get("unit_ids", [])), Vector2(float(d[0]), float(d[1])), am)
		CommandBus.Cmd.ORDER_ATTACK:
			var tgt = ctx.find_unit(int(payload.get("target_net_id", -1)))
			if tgt != null:
				for u in _mp_resolve(Array(payload.get("unit_ids", []))):
					u.order_attack(tgt)
		CommandBus.Cmd.ORDER_STOP:
			for u in _mp_resolve(Array(payload.get("unit_ids", []))):
				u.order_stop()
		CommandBus.Cmd.ORDER_HOLD:
			for u in _mp_resolve(Array(payload.get("unit_ids", []))):
				u.order_hold()
		CommandBus.Cmd.BUILD_FORT:
			var t: Array = payload.get("tile", [0, 0])
			var tile := Vector2i(int(t[0]), int(t[1]))
			var ft := String(payload.get("fort_type", ""))
			var builders := _mp_resolve(Array(payload.get("unit_ids", [])))
			for u in builders:
				if u.def.can_build:
					u.order_build(tile, ft)
			if not builders.is_empty():
				fx.order_marker(map.tile_center(tile), Color(0.4, 0.85, 0.5))
		CommandBus.Cmd.CALL_BARRAGE:
			_mp_apply_barrage(payload, sender)
		CommandBus.Cmd.CALL_SKILL:
			_mp_apply_skill(String(payload.get("skill_id", "")), Array(payload.get("target_net_ids", [])), sender)
		CommandBus.Cmd.RECON:
			_mp_apply_recon(payload, sender)
		CommandBus.Cmd.CALL_AIR:
			_mp_apply_air(payload, sender)
		CommandBus.Cmd.SET_GROUP:
			groups[int(payload.get("index", 0))] = _mp_resolve(Array(payload.get("unit_ids", [])))


func _mp_apply_move(ids: Array, dest: Vector2, attack_move: bool) -> void:
	var units := _mp_resolve(ids)
	if units.is_empty():
		return
	var offs := _formation_offsets(units.size())
	for i in units.size():
		units[i].order_move(dest + offs[i], attack_move)
	fx.order_marker(dest, Color(0.4, 0.9, 0.5) if not attack_move else Color(1.0, 0.6, 0.25))


func _mp_apply_deploy(payload: Dictionary, sender: int) -> void:
	var list: Array = player_pending.get(sender, [])
	var slot := int(payload.get("slot", -1))
	if slot < 0 or slot >= list.size():
		return
	var e: Dictionary = list[slot]
	if bool(e["placed"]):
		return
	e["placed"] = true
	var t: Array = payload.get("tile", [0, 0])
	var tile := Vector2i(int(t[0]), int(t[1]))
	var u := _spawn_unit(String(e["def_id"]), MpMatch.team_of(mp_players, sender), tile, sender)
	if u != null:
		u.unit_name = String(e["name"])
	if sender == _mp_local_peer:
		hud.mark_deploy_card(slot, true)
	if _mp_all_placed(sender):
		if NetworkManager.is_online():
			NetworkManager.set_player_ready(true)
		if sender == _mp_local_peer:
			hud.set_start_enabled(true)
			hud.show_alert("本端部署完成，等待全队就绪")


func _mp_apply_barrage(payload: Dictionary, sender: int) -> void:
	var c: Array = payload.get("center", [0.0, 0.0])
	var center := Vector2(float(c[0]), float(c[1]))
	var sid := String(payload.get("skill_id", ""))
	if sid == "":
		var charges := int(barrage_charges_by_peer.get(sender, 0))
		if charges <= 0:
			return
		barrage_charges_by_peer[sender] = charges - 1
		if sender == _mp_local_peer:
			barrage_charges = charges - 1
			hud.update_barrage(barrage_charges, false)
	_queue_barrage(center, sid)


func _mp_apply_recon(payload: Dictionary, sender: int) -> void:
	var c: Array = payload.get("center", [0.0, 0.0])
	var center := Vector2(float(c[0]), float(c[1]))
	if air_support != null and air_support.call_recon(center):
		return
	fog.reveal_area(center, 10.0, 30.0)
	fx.order_marker(center, Color(0.5, 0.8, 1.0))


func _mp_apply_air(payload: Dictionary, sender: int) -> void:
	var c: Array = payload.get("center", [0.0, 0.0])
	var center := Vector2(float(c[0]), float(c[1]))
	if air_support == null:
		return
	air_support.call_team = MpMatch.team_of(mp_players, sender)
	match String(payload.get("kind", "")):
		"strafe":
			air_support.call_strafe(center)
		"bomb":
			air_support.call_bomb(center)
		"naval":
			air_support.call_naval(center)


func _mp_apply_skill(skill_id: String, target_ids: Array, sender: int) -> void:
	var s := DataLoader.get_skill(skill_id)
	if s.is_empty():
		return
	var per: Dictionary = skill_cooldowns_by_peer.get(sender, {})
	if per.has(skill_id):
		return
	var cd := float(s.get("cooldown", 60)) * _barrage_cd_mult
	if cd > 0.0:
		per[skill_id] = cd
		skill_cooldowns_by_peer[sender] = per
	if skill_id == "full_support":
		for u in _mp_peer_units(sender):
			if u != null and is_instance_valid(u) and not u.dead and u.def.ammo_capacity > 0:
				u.ammo = u.def.ammo_capacity
		_mp_sync_local_cooldowns()
		return
	var targets: Array[Unit] = []
	for nid in target_ids:
		var u = ctx.find_unit(int(nid))
		if u != null and is_instance_valid(u):
			targets.append(u as Unit)
	# 临时把「本端视角」切到施放者，复用既有技能实现（公式不变，各端结果一致）
	var saved_sel := selected
	var saved_pl := player_units
	selected = targets
	player_units = _mp_peer_units(sender)
	_activate_skill(skill_id, s)
	selected = saved_sel
	player_units = saved_pl
	_mp_sync_local_cooldowns()


func _mp_sync_local_cooldowns() -> void:
	skill_cooldowns = (skill_cooldowns_by_peer.get(_mp_local_peer, {}) as Dictionary).duplicate()
	hud.update_skill_cooldowns(skill_cooldowns)


func _mp_on_batch_applied(tick: int, batch: Array) -> void:
	if _replay != null:
		_replay.record_tick(tick, batch)


# ---- 胜负判定与出局 ----

func _mp_alive_by_peer() -> Dictionary:
	var out := {}
	for pid in mp_players.keys():
		if MpMatch.is_spectator(mp_players, int(pid)):
			continue
		out[int(pid)] = 0
	for u in ctx.units_sorted():
		if u.dead:
			continue
		if int(u.team) == Unit.Team.ENEMY:
			continue
		var owner := int(u.owner_peer)
		if out.has(owner):
			out[owner] = int(out[owner]) + 1
	return out


func _mp_alive_by_team() -> Dictionary:
	var out := {MpMatch.TEAM_RED: 0, MpMatch.TEAM_BLUE: 0}
	for u in ctx.units_sorted():
		if u.dead:
			continue
		var t := int(u.team)
		if out.has(t):
			out[t] = int(out[t]) + 1
	return out


func _mp_check_outcome() -> void:
	if phase != Phase.COMBAT or _mp_ended:
		return
	if _mp_is_pvp:
		var w := MpMatch.pvp_winner(_mp_alive_by_team())
		if w == -2:
			_mp_end(-2, "双方同时全灭")
		elif w >= 0:
			_mp_end(w, "敌方被全歼")
	else:
		var by_peer := _mp_alive_by_peer()
		var oc := MpMatch.coop_outcome(_alive_count(enemy_units), by_peer)
		if oc == 1:
			_mp_end(ctx.view_team, "敌军被全歼")
		elif oc == 2:
			_mp_end(-1, "全队阵亡")
		else:
			_mp_handle_eliminations(by_peer)


## 某玩家全灭 → 标记出局；若出局的是本端，则切换为观战视角（只读 + 上帝视角）。
func _mp_handle_eliminations(by_peer: Dictionary) -> void:
	for pid in by_peer.keys():
		if int(by_peer[pid]) > 0 or _mp_out_peers.has(pid):
			continue
		_mp_out_peers[int(pid)] = true
		var nm := _mp_peer_name(int(pid))
		hud.show_alert("%s 已全军覆没，转入观战" % nm)
		if int(pid) == _mp_local_peer:
			_enter_spectator_view()


func _enter_spectator_view() -> void:
	_mp_spectator = true
	CommandBus.spectator = true
	ctx.spectator_see_all = true
	if fog != null:
		fog.spectator_see_all = true
		fog.refresh()
	set_selection([])
	if _mp_banner != null:
		_mp_banner.visible = true


func _mp_end(winner_team: int, reason: String) -> void:
	if _mp_ended:
		return
	_mp_ended = true
	if NetworkManager.is_online() and NetworkManager.is_host:
		mp_publish_result.rpc(winner_team, reason)
	_mp_finish(winner_team, reason)


@rpc("authority", "reliable", "call_local")
func mp_publish_result(winner_team: int, reason: String) -> void:
	if _mp_ended:
		return
	_mp_ended = true
	_mp_finish(winner_team, reason)


func _mp_finish(winner_team: int, reason: String) -> void:
	var victory := winner_team == ctx.view_team
	if _replay != null:
		_replay.finish(SyncState.last_local_checksum, _current_tick)
		var path := _replay.save()
		if path != "":
			print("[MP] 对局录像已保存：%s" % path)
	hud.show_alert("%s：%s" % ["胜利" if victory else "战败", reason])
	_end_battle(victory)


# ---- 无头验收钩子（仅供测试驱动，不影响正常运行路径） ----

## 直接应用一批命令（等价于 CommandBus 的本地应用，但不依赖 Autoload 单例）。
func mp_debug_apply_commands(cmds: Array) -> void:
	for c in cmds:
		if typeof(c) != TYPE_DICTIONARY:
			continue
		_mp_apply(int(c.get("type", 0)), Dictionary(c.get("payload", {})), int(c.get("sender", 1)))


## 推进一个确定性逻辑 tick（不广播、不读写网络）。
func mp_debug_step() -> void:
	_current_tick += 1
	if phase == Phase.DEPLOY:
		if _mp_combat_start_tick > 0 and _current_tick >= _mp_combat_start_tick:
			_enter_combat()
		elif _mp_combat_start_tick == 0:
			_mp_host_try_start()
	_sim_step(TICK_DELTA)


func mp_debug_checksum() -> int:
	return SyncState.compute_checksum(ctx)


## 直接进入战斗（跳过就绪等待），用于验收用例。
func mp_debug_force_combat() -> void:
	_mp_combat_start_tick = -1
	_enter_combat()


## 按 DEF 槽位直接部署（测试用：绕过 HUD 交互，走真实命令语义）。
func mp_debug_deploy_all(peer_id: int, zone_tiles: Array) -> Array:
	var cmds: Array = []
	var list: Array = player_pending.get(peer_id, [])
	for i in list.size():
		var t: Vector2i = zone_tiles[i % zone_tiles.size()]
		cmds.append({
			"type": CommandBus.Cmd.DEPLOY_UNIT,
			"seq": i,
			"payload": {"slot": i, "def_id": String(list[i]["def_id"]), "tile": [t.x, t.y]},
			"sender": peer_id,
		})
	return cmds


# ---- 观战快照重建 ----

func mp_send_snapshot_to(peer_id: int) -> void:
	if not NetworkManager.is_online() or not NetworkManager.is_host:
		return
	var snap := SyncState.build_snapshot(ctx, _current_tick)
	snap["battle"] = mp_export_battle_state()
	SyncState.send_snapshot.rpc_id(peer_id, snap)


func mp_apply_snapshot(snap: Dictionary) -> bool:
	if snap.is_empty():
		return false
	var ok := SyncState.apply_snapshot(ctx, snap)
	if ok:
		mp_apply_battle_state(snap.get("battle", {}))
		hud.show_alert("已重建战场态势（快照同步完成）")
	return ok


## 对局级仿真状态。缺了它们，观战端/重连端会在「开火节奏 / AI 节拍 / 弹幕排程」
## 上与原局分叉 —— 校验和要过一段时间才暴露，但那时已经漂移。
func mp_export_battle_state() -> Dictionary:
	return {
		"tick": _current_tick,
		"elapsed": elapsed,
		"fog_elapsed": fog._elapsed if fog != null else 0.0,
		"ai_think": ai._think_timer if ai != null else 0.0,
		"ai_alerted": ai.alerted if ai != null else false,
		"ai_last_pos": [ai.last_known_player_pos.x, ai.last_known_player_pos.y] if ai != null else [0.0, 0.0],
		"air_cd": [air_support.recon_cooldown, air_support.strafe_cooldown,
			air_support.bomb_cooldown, air_support.naval_cooldown] if air_support != null else [0.0, 0.0, 0.0, 0.0],
		"skill_cd": skill_cooldowns_by_peer.duplicate(true),
		"barrages_by_peer": barrage_charges_by_peer.duplicate(true),
		"barrage_pending": _barrage_pending.duplicate(true),
		"out_peers": _mp_out_peers.duplicate(),
	}


func mp_apply_battle_state(st: Dictionary) -> void:
	if st.is_empty():
		return
	_current_tick = int(st.get("tick", _current_tick))
	elapsed = float(st.get("elapsed", elapsed))
	if fog != null:
		fog._elapsed = float(st.get("fog_elapsed", fog._elapsed))
	if ai != null:
		ai._think_timer = float(st.get("ai_think", ai._think_timer))
		ai.alerted = bool(st.get("ai_alerted", ai.alerted))
		var lp: Array = st.get("ai_last_pos", [])
		if lp.size() >= 2:
			ai.last_known_player_pos = Vector2(float(lp[0]), float(lp[1]))
	if air_support != null:
		var acd: Array = st.get("air_cd", [])
		if acd.size() >= 4:
			air_support.recon_cooldown = float(acd[0])
			air_support.strafe_cooldown = float(acd[1])
			air_support.bomb_cooldown = float(acd[2])
			air_support.naval_cooldown = float(acd[3])
	skill_cooldowns_by_peer = (st.get("skill_cd", {}) as Dictionary).duplicate(true)
	barrage_charges_by_peer = (st.get("barrages_by_peer", {}) as Dictionary).duplicate(true)
	_barrage_pending = (st.get("barrage_pending", []) as Array).duplicate(true)
	_mp_out_peers = (st.get("out_peers", {}) as Dictionary).duplicate()
	_mp_sync_local_cooldowns()


## 快照重建时的单位工厂：不复用 net_id 分配（净 ID 来自快照）。
func _mp_create_unit_from_snapshot(def_id: String, team: int, net_id: int, owner_peer: int, pos: Vector2):
	var def := DataLoader.get_unit(def_id)
	if def == null:
		return null
	var u := Unit.create(def, team, "", pos, map, fx, Callable(self, "_apply_splash"), null, owner_peer)
	u.net_id = net_id
	u.ctx = ctx
	u.rng = ctx.rng
	u.sim_driven = _mp_active
	u.add_to_group("units")
	units_root.add_child(u)
	u.died.connect(_on_unit_died)
	u.ammo_empty.connect(_on_ammo_empty)
	u.order_refused.connect(_on_order_refused)
	u.build_completed.connect(_on_build_completed)
	u.fog = fog
	u.weather = weather
	if owner_peer > 0 and player_units_by_peer.has(owner_peer):
		var arr: Array = player_units_by_peer[owner_peer]
		arr.append(u)
		player_units_by_peer[owner_peer] = arr
		if owner_peer == _mp_local_peer:
			player_units = arr
	elif int(team) == Unit.Team.ENEMY:
		enemy_units.append(u)
	return u


# ---- 多人 HUD 覆盖层 ----

func _build_mp_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	_mp_overlay = layer

	var panel := Panel.new()
	panel.position = Vector2(24, 96)
	panel.size = Vector2(420, 84)
	panel.add_theme_stylebox_override("panel", _mp_style(Color(0.05, 0.09, 0.14, 0.88), UITheme.COL_BORDER))
	layer.add_child(panel)

	_mp_status_label = UITheme.make_label("", 12, UITheme.COL_ACCENT)
	_mp_status_label.position = Vector2(12, 8)
	_mp_status_label.size = Vector2(396, 68)
	_mp_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_mp_status_label)

	_mp_roster_label = UITheme.make_label("", 13, UITheme.COL_TEXT)
	_mp_roster_label.anchor_left = 1.0
	_mp_roster_label.anchor_right = 1.0
	_mp_roster_label.offset_left = -380
	_mp_roster_label.offset_right = -24
	_mp_roster_label.offset_top = 96
	_mp_roster_label.size = Vector2(356, 140)
	_mp_roster_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_mp_roster_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layer.add_child(_mp_roster_label)

	_mp_banner = UITheme.make_label("观战模式 · 只读（上帝视角）  [V] 切换跟随", 15, Color(0.95, 0.78, 0.22))
	_mp_banner.anchor_left = 0.5
	_mp_banner.anchor_right = 0.5
	_mp_banner.offset_left = -260
	_mp_banner.offset_right = 260
	_mp_banner.offset_top = 16
	_mp_banner.size = Vector2(520, 30)
	_mp_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(_mp_banner)
	_mp_banner.visible = _mp_spectator
	_update_mp_overlay()


func _mp_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.border_blend = true
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _mp_peer_name(peer_id: int) -> String:
	var p: Dictionary = mp_players.get(peer_id, {})
	return String(p.get("name", "玩家%d" % peer_id))


func _update_mp_overlay() -> void:
	if _mp_status_label == null:
		return
	var mode_txt := "合作战 PvE" if not _mp_is_pvp else "PvP 对抗"
	var cs := SyncState.last_local_checksum
	_mp_status_label.text = "模式 %s · tick %d · 种子 %d\n本端 Peer %d · 阵营 %s · 校验和 %d · 漂移 %d" % [
		mode_txt, _current_tick, ctx.seed_value, _mp_local_peer,
		("红" if ctx.view_team == MpMatch.TEAM_RED else "蓝"),
		cs, SyncState.drift_count,
	]
	var lines: Array = []
	if _mp_is_pvp:
		var by_team := _mp_alive_by_team()
		lines.append("红方存活 %d" % int(by_team[MpMatch.TEAM_RED]))
		lines.append("蓝方存活 %d" % int(by_team[MpMatch.TEAM_BLUE]))
	else:
		var by_peer := _mp_alive_by_peer()
		var ids: Array = by_peer.keys()
		ids.sort()
		for pid in ids:
			var tag := ""
			if _mp_out_peers.has(pid):
				tag = "（观战）"
			elif int(pid) == _mp_local_peer:
				tag = "（本端）"
			lines.append("%s%s  %d" % [_mp_peer_name(int(pid)), tag, int(by_peer[pid])])
		lines.append("敌军 %d" % _alive_count(enemy_units))
	lines.append("观战席 %d/%d" % [MpMatch.spectators(mp_players).size(), MpMatch.MAX_SPECTATORS])
	_mp_roster_label.text = "\n".join(lines)
	# 观战跟随视角：相机锁定目标玩家单位群中心
	if _mp_spectator and _mp_follow_peer > 0 and cam != null:
		var units := _mp_peer_units(_mp_follow_peer)
		var center := Vector2.ZERO
		var n := 0
		for u in units:
			if u != null and is_instance_valid(u) and not u.dead:
				center += u.position
				n += 1
		if n > 0:
			cam.position = center / float(n)


## 观战视角轮换：上帝视角 ↔ 逐个跟随参战玩家。
func _mp_cycle_follow() -> void:
	var ids := MpMatch.combatants(mp_players, mp)
	if ids.is_empty():
		return
	var idx := ids.find(_mp_follow_peer)
	_mp_follow_peer = 0 if idx + 1 >= ids.size() else int(ids[idx + 1])
	if _mp_follow_peer == 0:
		hud.show_alert("观战视角：上帝视角（全场可见）")
	else:
		hud.show_alert("观战视角：跟随 %s" % _mp_peer_name(_mp_follow_peer))
