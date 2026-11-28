extends Node
## 主菜单左列自适应排布的纯几何检查（不建战场，秒级完成）：
##   Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tests/check_menu_layout.tscn
## 断言：任意测试高度下菜单完整在视口内、不与标题打架、菜单与箴言互不重叠。

var failed := 0

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failed += 1

func _ready() -> void:
	var menu: Control = load("res://scenes/main_menu/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	get_tree().current_scene = menu
	for vh in [600, 720, 900, 1080, 1440]:
		menu.size = Vector2(1280, vh)
		menu._relayout()
		var last_bottom := 0.0
		for item in menu._menu_items:
			var rect: Rect2 = item.button.get_global_rect()
			last_bottom = maxf(last_bottom, rect.end.y)
			check(rect.position.y >= 190.0 and rect.end.y <= float(vh), "row in bounds vh=%d y=%.0f..%.0f" % [vh, rect.position.y, rect.end.y])
		var quote: Control = menu.get("_quote_box")
		if quote.visible:
			var q := Rect2(quote.position, quote.size)
			check(last_bottom <= q.position.y + 1.0, "menu above quote vh=%d (%.0f vs %.0f)" % [vh, last_bottom, q.position.y])
			check(q.end.y <= float(vh) - 8.0, "quote above footer vh=%d" % vh)
		else:
			check(last_bottom <= float(vh) - 8.0, "quote hidden, menu fits vh=%d" % vh)
		print("RESULT vh=%d item_h=%.1f quote_visible=%s" % [vh, menu.get("_item_h"), str(quote.visible)])
	print("MENU LAYOUT failures=", failed)
	get_tree().quit(0 if failed == 0 else 1)
