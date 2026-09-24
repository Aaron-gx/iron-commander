extends Node
## 训练产物进游戏的验收。
##
## 这一套的存在理由很具体：档案例外曾经沉默地失效过**整整两轮** ——
## `command_ai.profile` 一直是出厂默认、`config/*.json` 只有训练器在读，
## 训练成果对玩家零影响，而当时**所有其它验收都是绿的**。
## 原因不复杂：那些验收测的是机制（LOD、地形、战区 AI），而且后来被刻意
## 与训练产物解耦（`use_trained_profiles=false`）。解耦是对的 ——
## 但等于把唯一的见证人也请走了。所以必须有这么一套，专门守着「接上了没有」。
##
## 它刻意走**正式关卡的场景文件**（`res://scenes/demo/grand_battlefield_3d.tscn`），
## 而不是像其它测试那样 `Battle.new()`：训练产物要生效的是玩家点开的那条路径，
## 测一条自己搭的旁路没有意义。
##
## 运行：
##   Godot_v4.7.2-stable_win64_console.exe --headless --path <项目> res://tests/test_shipped_profiles.tscn

const Battle = preload("res://scripts/demo/regiment_battle.gd")
const Profile = preload("res://scripts/demo/ai_profile.gd")
const SHIPPED_SCENE := "res://scenes/demo/grand_battlefield_3d.tscn"

var passed := 0
var failed := 0


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS %s" % label)
	else:
		failed += 1
		print("FAIL %s" % label)


func _ready() -> void:
	await _run()
	print("SHIPPEDPROFILE RESULT passed=%d failed=%d" % [passed, failed])
	get_tree().quit(0)


func _run() -> void:
	_check_file_contents()
	await _check_shipped_scene()
	await _check_opt_out()
	_check_fallback()


# ══════════════════════════════════════════════════════════════════
# 1. 档案文件本身：必须真的带着训练差异，而且防御战术库是开的
# ══════════════════════════════════════════════════════════════════

func _check_file_contents() -> void:
	check(FileAccess.file_exists(Profile.DEFAULT_PATH),
		"我方档案存在：%s" % Profile.DEFAULT_PATH)
	check(FileAccess.file_exists(Profile.ENEMY_PATH),
		"敌方档案存在：%s" % Profile.ENEMY_PATH)
	var ally: RefCounted = Profile.load_or_default(Profile.DEFAULT_PATH)
	var foe: RefCounted = Profile.load_or_default(Profile.ENEMY_PATH)
	print("[档案内容] 我方 %s" % ally.describe_diff())
	print("[档案内容] 敌方 %s" % foe.describe_diff())
	check(not ally.diff_from_defaults().is_empty(),
		"我方档案带着训练差异（不是一份出厂默认的拷贝）")
	check(not foe.diff_from_defaults().is_empty(),
		"敌方档案带着训练差异（不是一份出厂默认的拷贝）")

	# 敌方的防御战术库必须真的打开 —— 这就是本轮「让玩家觉得 AI 强」的落地形式。
	# 三项各自对应玩家能直接看到的行为：分层布防、丢阵地有秩序、丢了会反扑。
	check(float(foe.get_value("defense_echelon")) > 1.0,
		"敌方开启纵深梯次布防：defense_echelon=%.2f" % foe.get_value("defense_echelon"))
	check(float(foe.get_value("abandon_hold")) > 0.0,
		"敌方开启迟滞有序后撤：abandon_hold=%.2f" % foe.get_value("abandon_hold"))
	check(float(foe.get_value("reserve_axis_weight")) > 0.0,
		"敌方开启预备队反冲击：reserve_axis_weight=%.2f" % foe.get_value("reserve_axis_weight"))


# ══════════════════════════════════════════════════════════════════
# 2. 正式关卡：走玩家真正点开的那条路径
# ══════════════════════════════════════════════════════════════════

func _check_shipped_scene() -> void:
	var scene: PackedScene = load(SHIPPED_SCENE)
	check(scene != null, "正式关卡场景可加载：%s" % SHIPPED_SCENE)
	if scene == null: return
	var b: Node3D = scene.instantiate()
	add_child(b)
	b.set_process(false)
	await get_tree().process_frame

	check(bool(b.use_trained_profiles),
		"正式玩法默认开启训练档案加载（use_trained_profiles=true）")
	check(_same_as_file(b.command_ai.profile, Profile.DEFAULT_PATH),
		"我方指挥 AI 的运行时档案与 %s 逐键一致" % Profile.DEFAULT_PATH)
	check(_same_as_file(b.command_ai_enemy.profile, Profile.ENEMY_PATH),
		"敌方指挥 AI 的运行时档案与 %s 逐键一致" % Profile.ENEMY_PATH)

	# 玩家能看到的那一侧：敌方的关键旋钮必须是训练值，而不是出厂默认。
	check(float(b.command_ai_enemy.profile.get_value("defense_echelon")) > 1.0,
		"正式关卡里敌方确实在纵深梯次布防（defense_echelon=%.2f）"
			% b.command_ai_enemy.profile.get_value("defense_echelon"))
	check(str(b.command_ai_enemy.doctrine_lock) == "defend",
		"正式关卡里敌方锁定守方条令（防御战术库才会被用到）")

	# 启动痕迹：这三行就是排查「档案到底有没有生效」时第一个该看的东西。
	var wiring: Dictionary = b.profile_wiring
	check(not wiring.is_empty(), "启动时留下了档案接线摘要（profile_wiring 非空）")
	check(bool(wiring.get("loaded", false)), "接线摘要记录了「加载开关=开」")
	check(bool(wiring.get("enemy_exists", false)), "接线摘要记录了敌方档案文件存在")
	print("[接线摘要] 我方差异 %d 项，敌方差异 %d 项" % [
		(wiring.get("ally_diff", {}) as Dictionary).size(),
		(wiring.get("enemy_diff", {}) as Dictionary).size()])

	b.queue_free()
	await get_tree().process_frame


# ══════════════════════════════════════════════════════════════════
# 3. 解耦开关：关掉之后必须回到出厂默认（回归与训练产物解耦的前提）
# ══════════════════════════════════════════════════════════════════

func _check_opt_out() -> void:
	var b: Node3D = Battle.new()
	b.use_trained_profiles = false
	b.skip_visual_build = true
	b.headless_simulation = true
	add_child(b)
	b.set_process(false)
	await get_tree().process_frame
	check(b.command_ai.profile.diff_from_defaults().is_empty(),
		"关掉加载开关后我方档案 = 出厂默认（验收与训练产物解耦）")
	check(b.command_ai_enemy.profile.diff_from_defaults().is_empty(),
		"关掉加载开关后敌方档案 = 出厂默认")
	b.queue_free()
	await get_tree().process_frame


# ══════════════════════════════════════════════════════════════════
# 4. 缺文件回退：训练产物丢了也不能让 AI 失效
# ══════════════════════════════════════════════════════════════════

func _check_fallback() -> void:
	var missing := Profile.load_or_default("res://config/definitely_not_here.json")
	check(missing.diff_from_defaults().is_empty(),
		"档案缺失时回退到出厂默认（AI 不会因为少一个文件就失效）")
	var broken := Profile.from_dict({"defense_echelon": 999.0, "hurt_limit": "垃圾"})
	check(is_equal_approx(float(broken.get_value("defense_echelon")), 4.0),
		"越界值被 clamp 到区间上界（999 → %.1f）" % broken.get_value("defense_echelon"))
	# 非数字的坏值必须回落到**出厂默认**，而不是被 float() 变成 0.0 再 clamp 到区间下界 ——
	# 后者等于给 AI 塞一个极端值（hurt_limit=0.18 意味着"掉两成血就撤"），
	# 与「损坏的档案不会让 AI 失效」的承诺不符。
	check(is_equal_approx(float(broken.get_value("hurt_limit")), 0.45),
		"坏字段回落到出厂默认（hurt_limit → %.2f）" % broken.get_value("hurt_limit"))


## 运行时档案是否与文件逐键一致。逐键而不是比字符串：这样失败信息能指出是哪个键。
func _same_as_file(profile: RefCounted, path: String) -> bool:
	var expect: RefCounted = Profile.load_or_default(path)
	for key in Profile.DEFAULTS:
		var name := str(key)
		if absf(profile.get_value(name) - expect.get_value(name)) > 1e-6:
			print("    差异键 %s：运行时 %.4f vs 文件 %.4f" % [
				name, profile.get_value(name), expect.get_value(name)])
			return false
	return true
