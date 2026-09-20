class_name BattlefieldCamera3D
extends Camera3D
## 大战场自由镜头：WASD 平移、QE 升降、滚轮推进、按住右键环视。

var move_speed := 520.0
var fast_mult := 2.4
var look_sensitivity := 0.0032
var _looking := false
var map_half_size := Vector2(3400, 2600)


func _ready() -> void:
	current = true
	fov = 62.0
	near = 1.0
	far = 14000.0


func _process(delta: float) -> void:
	if _input_blocked(): return
	var input := Vector3.ZERO
	if Input.is_key_pressed(KEY_W): input.z -= 1.0
	if Input.is_key_pressed(KEY_S): input.z += 1.0
	if Input.is_key_pressed(KEY_A): input.x -= 1.0
	if Input.is_key_pressed(KEY_D): input.x += 1.0
	if Input.is_key_pressed(KEY_Q): input.y -= 1.0
	if Input.is_key_pressed(KEY_E): input.y += 1.0
	if input != Vector3.ZERO:
		var forward := -global_transform.basis.z
		var right := global_transform.basis.x
		forward.y = 0.0
		right.y = 0.0
		var move := (right.normalized() * input.x + forward.normalized() * -input.z + Vector3.UP * input.y).normalized()
		var speed := move_speed * (fast_mult if Input.is_key_pressed(KEY_SHIFT) else 1.0)
		global_position += move * speed * delta
	_clamp_position()


func _unhandled_input(event: InputEvent) -> void:
	if _input_blocked(): return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			_looking = event.pressed
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _looking else Input.MOUSE_MODE_VISIBLE
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			global_position += -global_transform.basis.z * 75.0
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			global_position += global_transform.basis.z * 75.0
		_clamp_position()
	elif event is InputEventMouseMotion and _looking:
		rotate_y(-event.relative.x * look_sensitivity)
		rotation.x = clampf(rotation.x - event.relative.y * look_sensitivity, deg_to_rad(-82.0), deg_to_rad(-8.0))
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if _looking:
				_looking = false
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn")


func _clamp_position() -> void:
	global_position.x = clampf(global_position.x, -map_half_size.x, map_half_size.x)
	global_position.z = clampf(global_position.z, -map_half_size.y, map_half_size.y)
	global_position.y = clampf(global_position.y, 80.0, 2800.0)
	var battlefield := get_parent()
	if battlefield.has_method("_terrain_height"):
		global_position.y = maxf(global_position.y, battlefield._terrain_height(global_position.x, global_position.z) + 65.0)


func _input_blocked() -> bool:
	var parent:=get_parent()
	if parent.get("route_planning")==true: return true
	if parent.get("ui_modal")==true:
		_looking=false
		Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
		return true
	return get_viewport().gui_get_focus_owner() is LineEdit
