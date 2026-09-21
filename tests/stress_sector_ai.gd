extends Node
## 指挥 AI 的开销对照，三段跑：
##   关   —— AI 完全不做（战场静止的基线）
##   手动 —— AI 不做决策，由测试自己下同样数量、同样规模的命令
##   全开 —— AI 自主决策并下令
## 只比"关 vs 全开"会把"军队开拔本身的开销"算到 AI 头上，所以中间那段才是公平对照：
## AI 的净成本 = 全开 - 手动。

const SIM_TICKS := 1200
const DELTA := 1.0 / 60.0
const SCENE := "res://scenes/demo/grand_battlefield_3d.tscn"
const ORDERS_PER_RUN := 100

var passed := 0
var failed := 0
var manual_orders := 0
var _ai_ms_per_second := 0.0


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if ok: passed += 1
	else: failed += 1


func _ready() -> void:
	var quiet: int = await _phase("关　", false, false)
	var manual: int = await _phase("手动", true, false)
	var live: int = await _phase("全开", true, true)
	var span := float(live - quiet) / maxf(1.0, float(quiet)) * 100.0
	var net := float(live - manual) / maxf(1.0, float(manual)) * 100.0
	print("STRESS 关=%d ms 手动=%d ms 全开=%d ms ｜ 开战总增幅 %.1f%% ，AI 决策净增幅 %.1f%%" % [quiet, manual, live, span, net])
	check(net < 12.0, "相对同等人工命令，AI 决策层净增幅 %.1f%% < 12%%" % net)
	check(_ai_ms_per_second < 12.0, "决策层自身每模拟秒 %.2f ms < 12 ms" % _ai_ms_per_second)
	get_tree().quit()


func _phase(label: String, ai_on: bool, autonomous := true) -> int:
	var b = load(SCENE).instantiate()
	add_child(b)
	b.set_process(false)
	b.command_ai.enabled = ai_on
	b.command_ai.autonomy = autonomous
	manual_orders = 0
	await get_tree().process_frame
	var start := Time.get_ticks_msec()
	for i in SIM_TICKS:
		b._process(DELTA)
		if ai_on and not autonomous and manual_orders < ORDERS_PER_RUN and i % 4 == 0:
			_issue_like_ai(b, i)
		if i % 60 == 0:
			await get_tree().process_frame
	var runtime: int = Time.get_ticks_msec() - start
	var ai = b.command_ai
	var blocks: float = maxf(1.0, float(SIM_TICKS) * DELTA * 4.0)
	print("STRESS 对照[%s] runtime_ms=%d 下令=%d 人工下令=%d 计划=%d 预算让路=%d 排队让路=%d 单步峰值=%.2fms 单步平均=%.3fms 每模拟秒=%.2fms" % [
		label, runtime, int(ai.stats.orders), manual_orders, int(ai.stats.planned), int(ai.stats.budget_hits),
		int(ai.stats.backlog_yields), float(ai.stats.ms_max), float(ai.stats.ms_avg),
		float(ai.stats.ms_avg) * blocks / float(SIM_TICKS * DELTA)])
	if autonomous: _ai_ms_per_second = float(ai.stats.ms_avg) * blocks / float(SIM_TICKS * DELTA)
	if autonomous:
		check(int(ai.stats.orders) > 20, "全开时 AI 自主下了 %d 条命令" % int(ai.stats.orders))
		check(float(ai.stats.ms_avg) < 2.5, "决策单步平均 %.3f ms（每 0.25 秒一次）" % float(ai.stats.ms_avg))
		check(float(ai.stats.ms_max) < 12.0, "决策单步峰值 %.2f ms" % float(ai.stats.ms_max))
		check(int(ai.stats.budget_hits) < SIM_TICKS * 0.05, "预算让路 %d 次 < 5%% 帧数" % int(ai.stats.budget_hits))
	elif ai_on:
		check(int(ai.stats.orders) == 0, "手动对照里 AI 一条命令也不下")
		check(manual_orders >= ORDERS_PER_RUN * 0.9, "人工补了 %d 条同等规模的命令" % manual_orders)
	else:
		check(int(ai.stats.orders) == 0, "关闭时 AI 一条命令也不下")
	b.free()
	return runtime


# 复刻 AI 下令的规模：二十多人的团、异步算路、目标在战场上推进，用来当公平基线。
func _issue_like_ai(b: Node3D, tick: int) -> void:
	var ids: Array[int] = []
	var first: int = (tick * 7) % b.squads.size()
	for k in 72:
		if ids.size() >= 24: break
		var index: int = (first + k * 3) % b.squads.size()
		if b.squads[index].alive and b.squads[index].allied: ids.append(index)
	if ids.size() < 8: return
	b.selected.assign(ids)
	# 目标也取真实据点：否则人工段只是"往空地里走"，AI 段却打起来了，比的就不是决策层。
	var site: Dictionary = b.objectives[int(tick / 12) % b.objectives.size()]
	b.issue_order(site.pos, false, -1, -1, true)
	manual_orders += 1
