extends Control
## 断箭式组卡器（army builder）：按类别浏览单位、受点数/类别/份数三层约束、
## 多套卡组存档（GameManager.decks）、选难度后出击进 3D 遭遇战。
## UI 全程序化构建 —— 与项目其他界面（overlay/lobby）同一做法，场景文件只挂根脚本。

const CATEGORY_ORDER := ["INF", "REC", "TK", "IFV", "ART", "AA", "LOG", "HEL", "AIR"]
const DIFFICULTIES := ["简单", "标准", "困难"]

var deck_selector: OptionButton
var name_edit: LineEdit
var cost_label: Label
var error_label: Label
var difficulty_selector: OptionButton
var rows: Dictionary = {}          # kind -> {count: Label, minus: Button, plus: Button}
var cards: Dictionary = {}         # 当前编辑中的 kind -> count
var current_index := 0


func _ready() -> void:
	GameManager.ensure_default_deck()
	_build_ui()
	_load_deck(0)


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.08, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 60.0
	root.offset_right = -60.0
	root.offset_top = 40.0
	root.offset_bottom = -40.0
	root.add_theme_constant_override("separation", 12)
	add_child(root)

	# 顶栏：卡组选择 + 命名 + 新建
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	root.add_child(top)
	_label(top, "遭遇战 · 组卡", 30)
	deck_selector = OptionButton.new()
	deck_selector.custom_minimum_size = Vector2(200, 40)
	top.add_child(deck_selector)
	deck_selector.item_selected.connect(func(_i: int): _save_current(); _load_deck(deck_selector.selected))
	var new_button := _button(top, "新建卡组", func(): _save_current(); GameManager.decks.append({"name": "新卡组 %d" % (GameManager.decks.size() + 1), "cards": {}}); _rebuild_selector(GameManager.decks.size() - 1))
	name_edit = LineEdit.new()
	name_edit.custom_minimum_size = Vector2(240, 40)
	name_edit.placeholder_text = "卡组名称"
	top.add_child(name_edit)
	name_edit.text_changed.connect(func(_t: String): _mark_dirty_name())

	# 状态行：总点数 + 错误提示
	var status := HBoxContainer.new()
	root.add_child(status)
	cost_label = _label(status, "", 20)
	error_label = _label(status, "", 18)
	error_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4))

	# 单位区（滚动）
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	var catalog := Deck.catalog()
	var categories: Dictionary = catalog.get("categories", {})
	var units: Dictionary = catalog.get("units", {})
	var by_category: Dictionary = {}
	for kind in units:
		var category := str(units[kind].get("category", ""))
		if not by_category.has(category):
			by_category[category] = []
		by_category[category].append(kind)
	for category in CATEGORY_ORDER:
		if not by_category.has(category):
			continue
		var cap := int(categories.get(category, {}).get("cap", 0))
		_label(list, "%s（上限 %d 张）" % [str(categories.get(category, {}).get("name", category)), cap], 22)
		var kinds: Array = by_category[category]
		kinds.sort_custom(func(a, b): return int(units[a].get("cost", 0)) < int(units[b].get("cost", 0)))
		for kind in kinds:
			list.add_child(_unit_row(str(kind), units[kind]))

	# 底栏：难度 + 保存 + 出击 + 返回
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	root.add_child(bottom)
	difficulty_selector = OptionButton.new()
	for d in DIFFICULTIES:
		difficulty_selector.add_item(d)
	difficulty_selector.select(1)
	difficulty_selector.custom_minimum_size = Vector2(160, 44)
	bottom.add_child(difficulty_selector)
	_button(bottom, "保存卡组", func(): _save_current())
	_button(bottom, "出击（进遭遇战）", func(): _launch())
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer)
	_button(bottom, "返回主菜单", func(): GameManager.goto_main_menu())


func _unit_row(kind: String, entry: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var lock_note := "" if not Deck.is_locked(kind, GameManager.rank) else "　🔒（军衔 %d 解锁）" % int(entry.get("rank", 1))
	_label(row, "%s　%d点 · 最多%d份%s" % [str(entry.get("name", kind)), int(entry.get("cost", 0)), int(entry.get("availability", 0)), lock_note], 18)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var minus := _button(row, "－", func(): _adjust(kind, -1))
	var count := _label(row, "0", 20)
	count.custom_minimum_size = Vector2(48, 0)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var plus := _button(row, "＋", func(): _adjust(kind, 1))
	rows[kind] = {"count": count, "minus": minus, "plus": plus}
	return row


func _adjust(kind: String, delta: int) -> void:
	var entry := Deck.unit_entry(kind)
	if delta > 0 and Deck.is_locked(kind, GameManager.rank):
		return
	var current := int(cards.get(kind, 0))
	var next := clampi(current + delta, 0, int(entry.get("availability", 0)))
	cards[kind] = next
	_refresh_state()


func _refresh_state() -> void:
	for kind in rows:
		rows[kind].count.text = str(int(cards.get(kind, 0)))
		rows[kind].minus.disabled = int(cards.get(kind, 0)) <= 0
	var deck := Deck.from_dict({"name": name_edit.text, "cards": cards})
	cost_label.text = "总点数 %.0f / %.0f" % [deck.total_cost(), Deck.deck_limit()]
	var errors := deck.validate()
	error_label.text = "；".join(errors) if not errors.is_empty() else "卡组合法"


func _mark_dirty_name() -> void:
	_refresh_state()


func _rebuild_selector(select_index := -1) -> void:
	deck_selector.clear()
	for d in GameManager.decks:
		deck_selector.add_item(str(Dictionary(d).get("name", "未命名")))
	if select_index >= 0:
		deck_selector.select(clampi(select_index, 0, GameManager.decks.size() - 1))
		_load_deck(deck_selector.selected)


func _load_deck(index: int) -> void:
	current_index = clampi(index, 0, GameManager.decks.size() - 1)
	var deck := Deck.from_dict(Dictionary(GameManager.decks[current_index]))
	cards = deck.cards.duplicate(true)
	name_edit.text = deck.deck_name
	_refresh_state()


func _save_current() -> void:
	if GameManager.decks.is_empty():
		return
	GameManager.decks[current_index] = Deck.from_dict({"name": name_edit.text, "cards": cards}).to_dict()
	GameManager.save_game()
	_rebuild_selector(current_index)


func _launch() -> void:
	_save_current()
	var deck := Deck.from_dict(Dictionary(GameManager.decks[current_index]))
	var errors := deck.validate(Deck.unlocked_kinds(GameManager.rank))
	if not errors.is_empty():
		error_label.text = "无法出击：" + "；".join(errors)
		return
	GameManager.start_skirmish(deck.to_dict(), DIFFICULTIES[difficulty_selector.selected])


func _label(parent: Control, text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	parent.add_child(label)
	return label


func _button(parent: Control, text: String, handler: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 44)
	button.pressed.connect(handler)
	parent.add_child(button)
	return button
