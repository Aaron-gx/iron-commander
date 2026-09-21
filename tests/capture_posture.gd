extends Node
## 把战区态势面板截一张图，确认它在 1280x720 与放大窗口下都排得开、文字没被裁。
## 只用于人工核对，不写断言。


func _ready() -> void:
	var b = load("res://scenes/demo/grand_battlefield_3d.tscn").instantiate()
	add_child(b)
	b.set_process_unhandled_input(false)
	await get_tree().create_timer(14.0).timeout
	var ai = b.command_ai
	var pinned := 0
	var ready_to_think := 0
	var decisions := {}
	for key in ai.regiments:
		var r: Dictionary = ai.regiments[key]
		if ai.is_player_pinned(r): pinned += 1
		if float(r.next_think) <= b.elapsed: ready_to_think += 1
		decisions[str(r.decision)] = int(decisions.get(str(r.decision), 0)) + 1
	var untilled := 0
	var held := 0
	var possessed := 0
	var sample := -1
	for u in b.squads:
		if not u.alive or not u.allied: continue
		if float(u.get("player_until", 0.0)) > b.elapsed:
			untilled += 1
			if sample < 0: sample = b.squads.find(u)
		if u.get("possessed", false): possessed += 1
	held = b.selected.size()
	print("PINNED 玩家时标单位=", untilled, " 接管中=", possessed, " 当前选择=", held, " 样例id=", sample,
		" 样例until=", float(b.squads[sample].get("player_until", 0.0)) if sample >= 0 else -1.0)
	print("AIDIAG elapsed=", b.elapsed, " fps=", Engine.get_frames_per_second(),
		" 团=", ai.regiments.size(), " 师=", ai.divisions.size(), " 队列=", ai.pending.size(),
		" 钉住=", pinned, " 到期未想=", ready_to_think, " 决策=", decisions,
		" planned=", ai.stats.planned, " orders=", ai.stats.orders,
		" 重扫游标=", ai._reconcile_cursor, " 下次重扫=", ai._reconcile_next,
		" 主攻=", [ai.army(0).main_objective, ai.army(1).main_objective, ai.army(2).main_objective])
	b.paused = true
	b.notice = "战区态势面板核对"
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png("res://build/posture_full.png")
	# 面板局部放大裁一份，看清每一行的实际内容
	var panel: Control = b.hud.get_node("SectorPosture")
	var region := Rect2i(Vector2i(panel.global_position), Vector2i(panel.size))
	region = Rect2i(maxi(0, region.position.x - 6), maxi(0, region.position.y - 6),
		mini(image.get_width() - region.position.x + 6, region.size.x + 12),
		mini(image.get_height() - region.position.y + 6, region.size.y + 12))
	var crop := image.get_region(region)
	crop.save_png("res://build/posture_crop.png")
	print("CAPTURE ok region=", region, " size=", image.get_size())
	get_tree().quit()
