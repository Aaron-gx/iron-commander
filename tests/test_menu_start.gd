extends Node

var failed := 0

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failed += 1

func _ready() -> void:
	var menu: Control = load("res://scenes/main_menu/main_menu.tscn").instantiate()
	get_tree().root.add_child.call_deferred(menu)
	await get_tree().process_frame
	get_tree().current_scene = menu
	var start: Button = menu.find_child("StartGame", true, false)
	check(start != null and start.is_visible_in_tree(), "start game entry visible")
	check(menu._menu_entries()[0][1] == "开始游戏", "start game is first entry")
	check(menu._menu_items.size() == menu._menu_entries().size(), "all menu entries built")
	# 自适应排布的核心不变量：任意窗口高度下，菜单不与左下箴言重叠。
	# 旧版 250+11×70=1020 的定高布局在矮窗口里让"设置/退出游戏"压住箴言文字。
	for dimensions in [Vector2i(1280,720), Vector2i(1920,1080), Vector2i(1600,900)]:
		get_window().size = dimensions
		await get_tree().create_timer(0.3).timeout
		var last_bottom := 0.0
		for item in menu._menu_items:
			var rect: Rect2 = item.button.get_global_rect()
			check(menu.get_global_rect().encloses(rect), "menu fits in viewport " + str(dimensions))
			last_bottom = maxf(last_bottom, rect.end.y)
		var quote: Control = menu.get("_quote_box")
		if quote.visible:
			check(last_bottom <= quote.position.y + 1.0, "menu ends above quote " + str(dimensions))
		else:
			check(last_bottom <= menu.size.y - 8.0, "quote hidden, menu above footer " + str(dimensions))
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://build/shots/menu_start_%d.png" % dimensions.y)
	get_window().size = Vector2i(1280,720)
	await get_tree().create_timer(0.2).timeout
	var position := start.get_global_rect().get_center()
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.pressed = pressed
		get_viewport().push_input(event,true)
	# 战场改为分帧构建后，"点完等固定 10 帧"不再等于"场景已就绪"。
	# 必须等场景自报 build_done，否则会读到只建了一半的战场。
	var battle: Node = null
	for frame in 1800:
		await get_tree().process_frame
		var current := get_tree().current_scene
		if current != null and current.scene_file_path == "res://scenes/demo/grand_battlefield_3d.tscn" \
				and bool(current.get("build_done")):
			battle = current
			break
	if battle == null:
		battle = get_tree().current_scene
	check(battle != null and battle.scene_file_path == "res://scenes/demo/grand_battlefield_3d.tscn", "mouse click loads playable battlefield")
	if battle.has_method("force_stats"):
		battle.paused = true
		check(battle.squads.size() == 2532 and battle.allied_initial == battle.enemy_initial and battle.hud.is_visible_in_tree(), "balanced battlefield units and HUD initialized")
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://build/shots/menu_start_battle.png")
	print("MENU START failures=",failed)
	battle.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if failed == 0 else 1)
