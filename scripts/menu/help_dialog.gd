class_name HelpDialog
extends Control
## 军事指挥官作战手册与战术指南（含操作、兵种克制、空地协同、战役沙盘要则）

signal closed

var panel: Panel
var content_label: RichTextLabel
var tab_buttons: Array[Button] = []

const SECTIONS := [
	{
		"title": "🎮 基础作战操作",
		"text": """[b][color=#f5a623]【战术视角操控】[/color][/b]
• [b]W / A / S / D 或 方向键 (↑ ← ↓ →)[/b]：全自由平移战场视角，顺畅漫游战区！
• [b]按住鼠标右键拖拽[/b]：直接抓取拖动视角，松开时未移动则下达作战指令。
• [b]Q / E 键[/b]：向左/向右快速巡视战区，战线巡查一键到位。
• [b]R 键 / Home 键[/b]：一键重置视角回到战区交火中央，恢复 1.0x 战术标准缩放。
• [b]F 键[/b]：镜头瞬间聚焦至当前选中的部队！
• [b]鼠标滚轮 / PageUp / PageDown[/b]：超大范围视野缩放 (0.45x ~ 2.8x)。

[b][color=#f5a623]【作战指挥指令快捷键】[/color][/b]
• [b]鼠标左键[/b]：单选部队；按住左键拖拽拉框可批量框选。
• [b]Shift + 左键[/b]：加选 / 反选单位。
• [b]鼠标右键[/b]：下达行军指令；右键敌军下达集火强攻指令。
• [b]T 键 / Ctrl + 右键[/b]（攻击移动）：沿途搜索推进，一旦发现敌军立刻就地接火压制。
• [b]H 键[/b]（停步）：取消行军与攻击指令，原地停步待命。
• [b]G 键[/b]（原地防御）：就地组织警戒线，受到全武器伤害[b]直接降低 20%[/b]！
• [b]Z / X / C 键[/b]：工兵快速建造沙袋掩体 / 战壕 / 反步兵地雷。
• [b]B 键[/b]：呼叫师属大口径火炮集群覆盖轰炸。
• [b]Ctrl + 0~9[/b]：快速编组部队；按 [b]0~9 数字键[/b] 快速选中编组。
• [b]Ctrl + A[/b]：全选战场所有我方存活部队。
• [b]空格键[/b]：随时暂停战局，冷静运筹帷幄。"""
	},
	{
		"title": "🛡 诸兵种特性与克制关系",
		"text": """[b][color=#f5a623]【兵种作战定位与克制闭环】[/color][/b]
1. [b]步枪班[/b]：全能突击基石，士气韧性高，占领阵地核心。克制反坦克组与无掩护迫击炮。
2. [b]重机枪组[/b]：步兵噩梦！架设后具有极高的压制威慑与中距离封锁力，能令开阔地步兵瞬间瘫痪。弱点：无法穿透坦克装甲，侧后脆弱。
3. [b]迫击炮组[/b]：超视距曲射支援武器，能无视地形阻隔轰击战壕与沙袋后方的掩蔽敌军，附带大范围士气打击。需步兵贴身防卫。
4. [b]反坦克组[/b]：携带火箭筒的高威慑伏击分队，对坦克侧翼与后部发动机具有毁灭穿透力。弱点：生命值低，畏惧机枪扫射。
5. [b]战斗工兵班[/b]：阵地工兵，可在前沿阵地快速建造沙袋掩体（防御+15）、壕沟（防御+30）与致命反步兵/装甲雷场。
6. [b]轻型坦克[/b]：高机动突击战车，利用速度穿插撕裂敌机枪防线。
7. [b]中型坦克[/b]：钢铁主力，装甲与75毫米火炮平衡，正面正面推进坚实屏障。
8. [b]重型坦克[/b]：前线突破怪兽，88毫米巨炮与超重装甲，能够正面硬抗反坦克火力并击碎坚固堡垒。
9. [b]装甲输送车[/b]：防弹高速载具，搭载机枪伴随步兵冲锋，提供前沿火力支援。
10. [b]装甲侦察车[/b]：拥有极远视野与高速侦察能力，用于大范围驱散战场迷雾。
11. [b]自行榴弹炮[/b]：重型陆战火炮，毁灭级大范围杀伤，定点清除要塞群。
12. [b]野战后勤补给车[/b]：战场生命线！靠近友军单位时会自动补充弹药与油料，避免部队哑火或趴窝。"""
	},
	{
		"title": "🎯 高级战术战法指南",
		"text": """[b][color=#f5a623]【胜战铁律 · 军事原则】[/color][/b]
• [b]高地优势[/b]：占领高地的单位享有额外的射程感官与 +15% 命中率加成，同时对低处仰攻单位获得反向射击削弱。
• [b]地形与掩体[/b]：森林提供 +30 防御与隐蔽加成；公路使机动车速倍增；建筑物能有效吸收轻武器破片。
• [b]侧翼迂回与背刺[/b]：从敌军正面 ±60° 以外接火命中率显著上升；背刺攻击伤害倍增并造成敌军士气断崖式下跌。
• [b]步坦协同[/b]：千万不要让装甲坦克孤军深入开阔地！隐藏在侧翼灌木中的步兵火箭筒只需两发即可击毁昂贵的战车。
• [b]压制与机动[/b]：机枪或迫击炮先对敌阵地倾泻弹药施加持续压制，待敌低头瘫痪后，步兵从侧翼跃进歼灭。"""
	},
	{
		"title": "✈ 空海协同火力网",
		"text": """[b][color=#f5a623]【空降与舰炮大兵团协同】[/color][/b]
• [b]空中侦察[/b]：呼叫战术侦察机沿选定航线超低空飞掠，瞬间揭开沿途大片战争迷雾，让潜伏的敌军无所遁形。
• [b]对地扫射[/b]：轻型攻击机快速俯冲，以大口径机炮沿走廊扫荡敌军散兵线，造成极大恐慌与压制。
• [b]地毯轰炸[/b]：重型轰炸机编队掷下高爆炸弹串，彻底夷平集结在开阔地或城镇中的敌军装甲连队。
• [b]战列舰巨炮[/b]：诺曼底滩头登陆特权！战列舰406毫米超重舰炮齐射，任何工事要塞瞬间化为齑粉。"""
	},
	{
		"title": "🗺 战役与沙盘战略要诀",
		"text": """[b][color=#f5a623]【大沙盘推演 · 后勤与战略】[/color][/b]
• [b]补给走廊[/b]：每个区域必须经由畅通的公路或铁路连接回你的总大本营。
• [b]切断包围[/b]：战略AI会主动寻找你薄弱的连接走廊。一旦某个兵团所在区域被截断，该兵团下回合将陷入断粮挨饿状态，战斗力锐减！
• [b]战略预备队[/b]：在后方大本营与关键交通枢纽保持预备部队，根据前线战损随时机动填补缺口。
• [b]要塞防守[/b]：要塞与工业城具备极高防御加成（1.3x~1.5x），以少量部队据守要塞可牵制数倍之敌。"""
	}
]


func _ready() -> void:
	theme = UITheme.get_theme()
	top_level = true
	z_index = 100
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_select_tab(0)


func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_close()
			get_viewport().set_input_as_handled()


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.75)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	panel = Panel.new()
	panel.custom_minimum_size = Vector2(960, 660)
	center.add_child(panel)

	var main_box := VBoxContainer.new()
	main_box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	main_box.offset_left = 28
	main_box.offset_right = -28
	main_box.offset_top = 20
	main_box.offset_bottom = -20
	main_box.add_theme_constant_override("separation", 14)
	panel.add_child(main_box)

	var title := UITheme.make_label("📜 铁血指挥官 · 军事作战手册", 26, UITheme.COL_ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main_box.add_child(title)

	# 顶部标签栏
	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 8)
	tab_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	main_box.add_child(tab_bar)

	tab_buttons.clear()
	for i in SECTIONS.size():
		var sec: Dictionary = SECTIONS[i]
		var btn := UITheme.make_button(sec["title"], 14)
		var idx := i
		btn.pressed.connect(func(): _select_tab(idx))
		tab_bar.add_child(btn)
		tab_buttons.append(btn)

	# 正文内容框
	var content_panel := Panel.new()
	content_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_box.add_child(content_panel)

	content_label = RichTextLabel.new()
	content_label.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	content_label.offset_left = 20
	content_label.offset_right = -20
	content_label.offset_top = 16
	content_label.offset_bottom = -16
	content_label.bbcode_enabled = true
	content_label.scroll_following = false
	content_panel.add_child(content_label)

	# 底部按钮
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	main_box.add_child(btn_row)
	var close_btn := UITheme.make_button("知悉手册 · 返回 (ESC)", 16)
	close_btn.custom_minimum_size = Vector2(220, 42)
	close_btn.pressed.connect(_close)
	btn_row.add_child(close_btn)


func _select_tab(idx: int) -> void:
	if idx < 0 or idx >= SECTIONS.size():
		return
	for i in tab_buttons.size():
		tab_buttons[i].modulate = Color(1.3, 1.2, 0.8) if i == idx else Color(0.75, 0.75, 0.75)
	content_label.text = SECTIONS[idx]["text"]


func _close() -> void:
	hide()
	closed.emit()
