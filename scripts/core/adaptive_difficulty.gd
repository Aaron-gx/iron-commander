class_name AdaptiveDifficulty
extends RefCounted
## 自适应难度系统（符合 05-AI系统.md 1.4）
## 统计玩家最近胜率，动态微调敌方 AI 命中率与反应强度

const HISTORY_MAX := 10

static var recent_results: Array[bool] = []
static var difficulty_modifier := 1.0


static func record_battle(player_won: bool) -> float:
	recent_results.append(player_won)
	if recent_results.size() > HISTORY_MAX:
		recent_results.pop_front()

	var win_count := 0
	for w in recent_results:
		if w:
			win_count += 1

	var win_rate := float(win_count) / float(recent_results.size())

	# 动态调节 AI 强度系数（基准 1.0，范围 0.75 ~ 1.3）
	if win_rate >= 0.75:
		difficulty_modifier = clampf(difficulty_modifier + 0.08, 0.75, 1.30)
	elif win_rate <= 0.35:
		difficulty_modifier = clampf(difficulty_modifier - 0.08, 0.75, 1.30)

	return difficulty_modifier


static func get_ai_accuracy_modifier() -> float:
	return difficulty_modifier


static func get_win_rate_text() -> String:
	if recent_results.is_empty():
		return "暂无战绩记录"
	var win_count := 0
	for w in recent_results:
		if w:
			win_count += 1
	var rate := int(round(float(win_count) / float(recent_results.size()) * 100.0))
	var diff_desc := "普通"
	if difficulty_modifier > 1.1:
		diff_desc = "强劲（动态加成）"
	elif difficulty_modifier < 0.9:
		diff_desc = "温和（动态补偿）"
	return "近%d战胜率 %d%% · AI难度: %s" % [recent_results.size(), rate, diff_desc]
