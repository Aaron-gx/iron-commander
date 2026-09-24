class_name SimContext
extends RefCounted
## 一份对局的确定性上下文。
##
## 为什么不是纯全局单例：验收必须在**单进程内同时跑两份对局**做一致性对比
## （本机无法真开两台机器）。若随机流与单位注册表是全局的，两份对局会互相污染，
## 一致性验证无法成立。因此把「随机流 + 单位注册表 + 净 ID 计数」收敛到本对象，
## 每个对局实例一个；`SyncState` Autoload 持有「当前活跃 ctx」供线上会话使用。
##
## 单机路径使用 `mode = "single"`、`units_group = "units"`、随机种子由 `SyncState`
## 在开局时随机生成，行为与原全局随机等价的随机性，不对既有玩法语义做任何改动。

var rng := SyncRNG.new()
## 单调递增净 ID。各端由「命令应用顺序」保证分配顺序一致。
var net_id_counter: int = 0
## net_id -> Unit
var units: Dictionary = {}
## units_sorted() 的失效式缓存。
##
## 背景：`_apply_separation_physics` 等调用点每个单位每帧都会走 `units_sorted()`，
## 而它原先每次都 `units.values().duplicate()` + `sort_custom()` → 每帧上千次数组分配
## 与 O(n·log n) 排序，带来严重 GC 抖动（卡顿主因）。改为：注册/注销/清空（或显式
## mark_units_dirty）时置脏，脏标记复位前复用同一份已排序数组。
## 顺序恒为 net_id 升序，与 Determinism.sorted_by_net_id 完全一致（校验和/快照依赖）。
var _units_sorted_cache: Array = []
var _units_dirty := true
## 单位分组名。单机沿用 "units" 以保证零行为变化；测试内并行实例使用独立组名。
var units_group: String = "units"
## 本端可见阵营（迷雾与可见性依据）。合作战=0；PvP 红=0/蓝=1；观战者由 spectator_see_all 覆盖。
var view_team: int = 0
## single / coop / pvp / spectator
var mode: String = "single"
var seed_value: int = 0
## 观战者上帝视角：忽略迷雾。
var spectator_see_all: bool = false
## 快照重建时使用的单位工厂，签名：func(def_id: String, team: int, net_id: int, owner: int, pos: Vector2) -> Unit
var unit_factory: Callable = Callable()


func _init(p_seed: int = 0, p_mode: String = "single") -> void:
	seed_value = p_seed
	mode = p_mode
	rng.seed_rng(p_seed)


func assign_net_id() -> int:
	net_id_counter += 1
	return net_id_counter


func register_unit(u) -> void:
	if u == null:
		return
	units[u.net_id] = u
	_units_dirty = true


func unregister_unit(u) -> void:
	if u == null:
		return
	units.erase(u.net_id)
	_units_dirty = true


## 外部直接改写 `units`（如快照重建）后手动置脏，保证缓存不残留旧集合。
func mark_units_dirty() -> void:
	_units_dirty = true


func find_unit(net_id: int):
	return units.get(net_id, null)


func unit_count() -> int:
	return units.size()


func alive_count(team_filter: int = -1) -> int:
	var n := 0
	for u in units_sorted():
		if u.dead:
			continue
		if team_filter >= 0 and int(u.team) != team_filter:
			continue
		n += 1
	return n


## 固定顺序遍历源：替代 `get_tree().get_nodes_in_group("units")`。
## 返回缓存数组（net_id 升序）；调用方只应遍历，不要原地修改。
func units_sorted() -> Array:
	if _units_dirty:
		_units_sorted_cache = Determinism.sorted_by_net_id(units.values())
		_units_dirty = false
	return _units_sorted_cache


func clear() -> void:
	units.clear()
	net_id_counter = 0
	_units_sorted_cache = []
	_units_dirty = true
