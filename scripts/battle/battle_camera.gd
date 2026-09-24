class_name BattleCamera
extends Camera2D
## 战术自由摄像机：平移（方向键/右键拖拽/中键拖拽/边缘移动）、缩放（滚轮）、视角旋转（Q/E/罗盘）、震屏与弹性边界

const MIN_ZOOM := 0.45
const MAX_ZOOM := 2.8
const EDGE := 14.0
const PAN_SPEED := 950.0
const ROTATION_STEP := PI / 4.0 # 每次旋转 45 度 (8 向全视角)

var map: BattleMap
var _shake_time := 0.0
var _shake_strength := 0.0
var _middle_dragging := false
var _target_rotation := 0.0
var _initial_focus := Vector2.ZERO
## 地图包围盒缓存：地图尺寸不变，避免每次 _clamp_to_map（拖拽/边缘推屏/缩放时高频）重算。
var _bounds_cache := Rect2()
var _bounds_ready := false

## 表现层私有随机源（震屏抖动不参与锁步一致性）
var _vrng := RandomNumberGenerator.new()


func _ready() -> void:
	_vrng.randomize()
	process_mode = Node.PROCESS_MODE_ALWAYS
	position_smoothing_enabled = true
	# 22.0：低帧（10Hz 逻辑 / 15~30fps）下 10.0 的平滑会带来明显拖影延迟。
	# 提高响应速度（衰减时间常数 ≈ 1/22 ≈ 45ms）以消除拖影；仍保留轻插值手感。
	position_smoothing_speed = 22.0
	rotation_smoothing_enabled = false
	ignore_rotation = true
	rotation = 0.0
	zoom = Vector2.ONE


func setup(p_map: BattleMap, focus: Vector2) -> void:
	map = p_map
	_bounds_ready = false  # 换了地图：包围盒缓存失效
	_initial_focus = focus
	position = focus
	rotation = 0.0
	_target_rotation = 0.0
	_clamp_to_map()


func _process(delta: float) -> void:
	# 物理等距锁定：重力永远竖直向下，画布绝不倾斜
	rotation = 0.0
	_target_rotation = 0.0

	# 平移控制：全量支持 W/A/S/D 与 方向键（↑ ↓ ← →）
	var pan := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		pan.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		pan.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		pan.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		pan.x += 1.0

	# 边缘推屏（仅在未悬停任何 UI 控件时）
	if pan == Vector2.ZERO and get_viewport().gui_get_hovered_control() == null:
		var m := get_viewport().get_mouse_position()
		var s := get_viewport().get_visible_rect().size
		if m.x >= 0 and m.y >= 0 and m.x <= s.x and m.y <= s.y:
			if m.x < EDGE:
				pan.x -= 1.0
			elif m.x > s.x - EDGE:
				pan.x += 1.0
			if m.y < EDGE:
				pan.y -= 1.0
			elif m.y > s.y - EDGE:
				pan.y += 1.0

	if pan != Vector2.ZERO:
		position += pan.normalized() * PAN_SPEED * delta / zoom.x
		_clamp_to_map()

	if _shake_time > 0.0:
		_shake_time -= delta
		var falloff := _shake_time / 0.25
		offset = Vector2(_vrng.randf_range(-1, 1), _vrng.randf_range(-1, 1)) * _shake_strength * falloff
		if _shake_time <= 0.0:
			offset = Vector2.ZERO
			_shake_strength = 0.0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_at(1.12)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_at(0.89)
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			_middle_dragging = event.pressed
	elif event is InputEventMouseMotion and _middle_dragging:
		position -= event.relative / zoom.x
		_clamp_to_map()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Q:
			quick_pan_left()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_E:
			quick_pan_right()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_HOME or event.keycode == KEY_R:
			reset_view()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_PAGEUP or event.keycode == KEY_BRACKETLEFT:
			zoom_by(1.15)
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_PAGEDOWN or event.keycode == KEY_BRACKETRIGHT:
			zoom_by(0.85)
			get_viewport().set_input_as_handled()


func _zoom_at(factor: float) -> void:
	var before := get_global_mouse_position()
	zoom = (zoom * factor).clamp(Vector2(MIN_ZOOM, MIN_ZOOM), Vector2(MAX_ZOOM, MAX_ZOOM))
	var after := get_global_mouse_position()
	position += before - after
	_clamp_to_map()


## 战术视野：向左翼快速巡检 (Q键)
func quick_pan_left() -> void:
	position.x -= 380.0 / zoom.x
	_clamp_to_map()


## 战术视野：向右翼快速巡检 (E键)
func quick_pan_right() -> void:
	position.x += 380.0 / zoom.x
	_clamp_to_map()


## 兼容接口：战术视野快速巡检（记录朝向参数，但锁定画布不倾斜）
func rotate_view(delta_rad: float) -> void:
	_target_rotation = wrapf(_target_rotation + delta_rad, -PI, PI)
	if delta_rad < 0:
		quick_pan_left()
	else:
		quick_pan_right()


## 重置视角到正交 0° 与 1.0 缩放
func reset_view() -> void:
	_target_rotation = 0.0
	rotation = 0.0
	zoom = Vector2.ONE
	if _initial_focus != Vector2.ZERO:
		position = _initial_focus
	_clamp_to_map()


## 缩放增量 (给 HUD 按钮使用)
func zoom_by(delta_factor: float) -> void:
	zoom = (zoom * delta_factor).clamp(Vector2(MIN_ZOOM, MIN_ZOOM), Vector2(MAX_ZOOM, MAX_ZOOM))
	_clamp_to_map()


func shake(strength: float) -> void:
	_shake_strength = maxf(_shake_strength, strength)
	_shake_time = 0.25


func focus_world(pos: Vector2) -> void:
	position = pos
	_clamp_to_map()


## 地图包围盒（缓存；地图尺寸在 setup 后不变）。
func _map_bounds() -> Rect2:
	if not _bounds_ready:
		if map.has_method("get_map_bounds"):
			_bounds_cache = map.get_map_bounds()
		else:
			_bounds_cache = Rect2(Vector2.ZERO, map.map_pixel_size())
		_bounds_ready = true
	return _bounds_cache


## 解除死锁，留足余量允许自由拖动视角
func _clamp_to_map() -> void:
	if map == null:
		return
	var bounds := _map_bounds()
	var margin := 550.0
	position.x = clampf(position.x, bounds.position.x - margin, bounds.end.x + margin)
	position.y = clampf(position.y, bounds.position.y - margin, bounds.end.y + margin)
