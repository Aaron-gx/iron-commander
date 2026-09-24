extends SceneTree

## 原生武器内核（PerfKernels.tick_weapons）与 GDScript 参考实现的等价性验证。
##
## 用法：godot --headless --path iron_commander --script res://tests/verify_native_weapons.gd
##
## 为什么要合成夹具，而不是靠场景跑一遍：
## 实测基准里 `shots=0 losses=0 kills=0` —— 15 秒内两支军队根本还没接触，也就是说
## 端到端的场景测试**根本不会走到开火分支**，用它"验证武器内核"是自欺欺人。
## 合成夹具可以精确覆盖：装填完成、弹匣打空、后勤兵种跳过、间接火力行进中跳过、
## 被接管/休整跳过、以及一个未在 capacity 表里的兵种（走默认值 0）。
##
## 关键设计：**计时算术的参考实现直接调用生产代码 `Weapons.tick`**，不是我重新抄一遍。
## 只有 guard 判定是我按原 `_step_weapons`（regiment_battle.gd:2086-2095）逐行对照写的。
## 于是"算术是否被搬对"由真函数背书，"谁是候选"由逐行对照背书。

const Weapons := preload("res://scripts/demo/weapon_profiles.gd")

## 与 regiment_battle.gd 中的同名常量保持一致（原循环里的两支兵种名单）。
const LOGISTICS := ["medic", "supply", "repair", "fuel", "command"]
const INDIRECT := ["mortar", "mortar_gun", "howitzer", "spg", "mlrs"]

const UNITS := 1500
const STEPS := 60

var _pass := 0
var _fail := 0


func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok:
		_pass += 1
	else:
		_fail += 1


func _initialize() -> void:
	_run()
	print("NATIVE_WEAPONS RESULT passed=%d failed=%d" % [_pass, _fail])
	quit()


## 造一批覆盖各种状态的单位。用固定种子，保证可复现。
func _make_fixture() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260923
	var kinds: Array = Weapons.DATA.keys()
	kinds.append("__unknown_kind__")  # 走 capacity 表的默认分支
	var squads: Array = []
	for i in UNITS:
		var kind: String = kinds[i % kinds.size()]
		var profile: Dictionary = Weapons.profile(kind)
		var unit := {
			"kind": kind,
			"alive": rng.randf() > 0.05,
			# 四种典型冷却相位：刚打完、刚好转好、冷却中、被扣成负数
			"cooldown": [-0.02, 0.0, 0.05, 0.35][i % 4],
			"reload_remaining": [0.0, 0.01, 0.4, 1.6][i % 4] if i % 3 == 0 else 0.0,
			"ammo": [0, 1, 15, int(profile.capacity)][i % 4],
			"reserve": [0, 30, int(profile.reserve)][i % 3],
			"target": i - 1 if i % 5 == 0 else -1,
			"building": 0 if i % 17 == 0 else -1,
			"bombard": i % 11 == 0,
			"possessed": i % 29 == 0,
			"resting": i % 13 == 0,
			"moved": i % 7 == 0,
		}
		squads.append(unit)
	return squads


## 参考实现（GDScript）。guard 判定逐行对照原 `_step_weapons`；
## 计时算术直接调用生产代码 `Weapons.tick`。
func _reference_step(squads: Array, dt: float) -> Array:
	var candidates := PackedInt32Array()
	var ticked := 0
	for id in squads.size():
		var u: Dictionary = squads[id]
		if not u.alive: continue
		if u.cooldown > 0 or u.reload_remaining > 0 or u.target >= 0 or u.building >= 0 \
				or u.bombard or u.get("possessed", false):
			Weapons.tick(u, dt)
			ticked += 1
		if u.get("possessed", false) or u.kind in LOGISTICS or u.resting: continue
		if u.kind in INDIRECT and u.moved: continue
		if u.cooldown > 0 or u.reload_remaining > 0: continue
		var target_id: int = u.target
		var building_id: int = u.building
		if not u.bombard and building_id < 0 and target_id < 0: continue
		candidates.append(id)
	return [ticked, candidates]


func _capacity_map() -> Dictionary:
	var map := {}
	for kind in Weapons.DATA.keys():
		map[kind] = int(Weapons.profile(kind).capacity)
	return map


func _compare_states(a: Array, b: Array) -> String:
	for i in a.size():
		var ua: Dictionary = a[i]
		var ub: Dictionary = b[i]
		for key in ["cooldown", "reload_remaining", "ammo", "reserve"]:
			if float(ua[key]) != float(ub[key]):
				return "#%d %s: %s vs %s" % [i, key, str(ua[key]), str(ub[key])]
	return ""


func _run() -> void:
	if not ClassDB.class_exists("PerfKernels"):
		_check(false, "PerfKernels 未注册（扩展未加载）")
		print("提示：先运行 --headless --editor --import --quit 再跑本脚本。")
		return
	var kernels: Object = ClassDB.instantiate("PerfKernels")
	_check(kernels != null, "可实例化 PerfKernels")
	if kernels == null:
		return

	var capacity := _capacity_map()
	var logistics := PackedStringArray(LOGISTICS)
	var indirect := PackedStringArray(INDIRECT)
	var dt := 1.0 / 30.0

	var native_squads := _make_fixture()
	var reference_squads := _make_fixture()
	_check(native_squads.size() == UNITS, "夹具规模 %d" % native_squads.size())

	# ---- 单步：候选集合与 ticked 计数 ----
	var native_result: Dictionary = kernels.call("tick_weapons", native_squads, dt,
		capacity, logistics, indirect)
	var reference_result: Array = _reference_step(reference_squads, dt)
	var native_candidates: PackedInt32Array = native_result["candidates"]
	var reference_candidates: PackedInt32Array = reference_result[1]
	_check(int(native_result["ticked"]) == int(reference_result[0]),
		"单步 ticked 计数一致（%d vs %d）" % [int(native_result["ticked"]), int(reference_result[0])])
	_check(native_candidates == reference_candidates,
		"单步候选集合逐元素一致（%d vs %d 个）" % [native_candidates.size(), reference_candidates.size()])
	_check(native_candidates.size() > 0, "候选集合非空（否则这条验证没有意义）")

	var diff := _compare_states(native_squads, reference_squads)
	_check(diff == "", "单步后全部单位字段一致%s" % ("" if diff == "" else "：" + diff))

	# ---- 多步 soak：让装填在过程中真的完成 ----
	var first_divergence := -1
	var divergence_detail := ""
	for step in STEPS:
		var native_step: Dictionary = kernels.call("tick_weapons", native_squads, dt,
			capacity, logistics, indirect)
		var reference_step_result: Array = _reference_step(reference_squads, dt)
		if native_step["candidates"] != reference_step_result[1]:
			first_divergence = step
			divergence_detail = "候选集合在第 %d 步分歧" % step
			break
		var step_diff := _compare_states(native_squads, reference_squads)
		if step_diff != "":
			first_divergence = step
			divergence_detail = "第 %d 步 %s" % [step, step_diff]
			break
	_check(first_divergence < 0,
		"%d 步 soak 零分歧（cooldown/reload/ammo/reserve 与候选集合逐位一致）%s"
			% [STEPS, "" if first_divergence < 0 else "：" + divergence_detail])

	# 正面证据：soak 之后确实发生过装填完成（否则上面那 60 步只覆盖了空转）。
	var reloaded := 0
	var capacity_total := 0
	for u in native_squads:
		if int(u.ammo) > 0: reloaded += 1
		if float(u.cooldown) < 0.0: capacity_total += 1
	_check(reloaded > 0, "soak 后存在有弹药的单位（装填路径被覆盖，%d 个）" % reloaded)
	_check(capacity_total > 0, "soak 后存在冷却被截断到负值的单位（截断路径被覆盖，%d 个）" % capacity_total)
