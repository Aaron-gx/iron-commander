class_name StrategicIcons
extends Node3D
## 战略缩放图标层。
##
## 为什么需要它：镜头拉到战区视野时，一个兵在屏幕上可能只剩两三个像素。继续提交它的
## 3D 网格只会换来 fill rate 与 draw call 的纯消耗，而玩家根本认不出那是什么。
## 本层把"远处的单位"降级成一枚始终面向镜头的图标 —— 整层用一次 MultiMesh 画完，
## 单位再多也不会增加 draw call。
##
## 与 soldier_lod 的分工（两者不重叠）：
##   soldier_lod —— 步兵的 impostor（贴图精灵，保留兵种外观，中距离用）
##   本层        —— 战略视图下的统一图标（圆点 + 敌我配色，只表达"此处有单位"）
##
## 不变量：写入实例的唯一入口是 place() / hide_instance()，且只由
## regiment_battle._present_unit() 调用 —— 与模型可见性在同一个决策点写完，
## 因此不存在"模型已隐藏、图标还没画上"的中间帧（那正是玩家看到的凭空消失）。
##
## 自身开销控制：cast_shadow 关闭（图标不需要投影）、整层一次 draw call、
## 每个实例只在状态**变化**时才写（hide_instance 对已隐藏实例直接返回）。

## 图标在屏幕上的世界尺寸（米）。够大到拉远也看得见，又不至于糊成一片。
const ICON_SIZE := 34.0
## 隐藏实例的位置与缩放。不用 instance_count 隐藏，因为那会打乱其它单位的实例索引。
const HIDDEN_Y := -8000.0
const HIDDEN_SCALE := 0.0001

const COLOR_ALLIED := Color(0.50, 0.86, 1.0)
const COLOR_ENEMY := Color(1.0, 0.46, 0.35)

var capacity := 0
var _multimesh: MultiMesh
## 每实例的"当前是否显示"标记，用于跳过重复写入。
var _shown := PackedByteArray()


## 建层。capacity 取单位总数（每个单位固定占一个实例槽，绝不动态增删实例）。
func build(p_capacity: int) -> void:
	capacity = maxi(0, p_capacity)
	var quad := QuadMesh.new()
	quad.size = Vector2(ICON_SIZE, ICON_SIZE)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	# 敌我配色靠每实例顶点色：一个图标层就能同时画双方，不必建两层。
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = _disc_texture()
	quad.material = mat

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	# use_colors 必须在 instance_count 之前设置，否则已分配的实例数据会被重置。
	_multimesh.use_colors = true
	_multimesh.mesh = quad
	_multimesh.instance_count = capacity

	var layer := MultiMeshInstance3D.new()
	layer.name = "StrategicIconLayer"
	layer.multimesh = _multimesh
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 图标是"最远也要看得见"的东西，不参与视距剔除。
	layer.visibility_range_end = 100000.0
	add_child(layer)

	_shown.resize(capacity)
	for id in capacity:
		_multimesh.set_instance_transform(id, _hidden_transform())


## 显示一个单位的图标。
func place(id: int, position: Vector3, allied: bool) -> void:
	if _multimesh == null or id < 0 or id >= capacity: return
	_multimesh.set_instance_transform(id, Transform3D(Basis.IDENTITY, position + Vector3.UP * 20.0))
	_multimesh.set_instance_color(id, COLOR_ALLIED if allied else COLOR_ENEMY)
	_shown[id] = 1


## 隐藏一个单位的图标。已隐藏时直接返回 —— 拖远视角时每趟都有上千个单位要隐藏，
## 这个早退省下的原生调用比循环本身更值钱。
func hide_instance(id: int) -> void:
	if _multimesh == null or id < 0 or id >= capacity: return
	if _shown[id] == 0: return
	_shown[id] = 0
	_multimesh.set_instance_transform(id, _hidden_transform())


func is_shown(id: int) -> bool:
	return _multimesh != null and id >= 0 and id < capacity and _shown[id] == 1


func shown_count() -> int:
	var total := 0
	for id in _shown.size():
		if _shown[id] == 1: total += 1
	return total


func _hidden_transform() -> Transform3D:
	return Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * HIDDEN_SCALE), Vector3(0.0, HIDDEN_Y, 0.0))


## 程序生成一枚实心圆点（外缘做一点软化）。不依赖任何美术资源，
## 因此这一层不会因为缺图而静默失效。
func _disc_texture() -> Texture2D:
	var size := 64
	var center := Vector2(size * 0.5, size * 0.5)
	var radius := size * 0.46
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var d := Vector2(float(x) + 0.5, float(y) + 0.5).distance_to(center)
			var alpha := clampf((radius - d) / 2.5, 0.0, 1.0)
			# 内圈稍暗、外圈一圈亮描边，远景里更耐看也更容易辨认。
			var value := 0.55 if d < radius * 0.6 else 1.0
			image.set_pixel(x, y, Color(value, value, value, alpha))
	return ImageTexture.create_from_image(image)
