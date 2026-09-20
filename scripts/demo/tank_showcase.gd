extends Node3D
## 独立模型验收场：真实 3D 模型、近景镜头、炮塔与炮管手动控制、可导出 GLB。

const Tank = preload("res://scripts/demo/tank_model_3d.gd")
var tank: Tank
var camera: Camera3D
var automatic := true
var time := 0.0
var azimuth := -0.96
var elevation := 0.37
var distance := 14.5
var dragging := false
var info: Label


func _ready() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("1a232c")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("9aadc0")
	env.ambient_light_energy = 0.68
	world.environment = env
	add_child(world)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, -35, 0)
	light.light_energy = 1.05
	light.light_color = Color("ffebcd")
	light.shadow_enabled = true
	light.directional_shadow_max_distance = 80
	add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-25, 135, 0)
	fill.light_energy = 0.55
	fill.light_color = Color("a5c6df")
	add_child(fill)
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(200, 200)
	var floor_node := MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("343b3e")
	mat.roughness = 0.93
	floor_node.material_override = mat
	floor_node.position.y = -0.15
	add_child(floor_node)
	tank = Tank.create(true)
	tank.name = "ReferenceMediumTank"
	tank.scale = Vector3(0.15, 0.07, 0.085)
	add_child(tank)
	camera = Camera3D.new()
	camera.fov = 44
	camera.near = 0.1
	camera.current = true
	add_child(camera)
	_update_camera()
	_build_hud()
	if "--export" in OS.get_cmdline_user_args():
		_export_model()
	if "--capture" in OS.get_cmdline_user_args():
		_capture()


func _process(delta: float) -> void:
	time += delta
	if automatic:
		tank.turret.rotation.y = sin(time * 0.42) * 0.75
		tank.gun_pitch.rotation.z = deg_to_rad(4.0 + sin(time * 0.6) * 6.0)
	else:
		var yaw := float(Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_LEFT))
		var pitch := float(Input.is_key_pressed(KEY_UP)) - float(Input.is_key_pressed(KEY_DOWN))
		tank.set_turret_speed(yaw * 0.8)
		tank.set_gun_speed(pitch * 0.35)
	if info:
		info.text = "独立炮塔 360°  |  俯仰 −8° ～ +16°\n当前炮塔 %.1f°   炮管 %.1f°\n%s" % [rad_to_deg(tank.turret.rotation.y), rad_to_deg(tank.gun_pitch.rotation.z), "自动炮控演示" if automatic else "手动炮控"]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(8.0, distance - 1.0)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(26.0, distance + 1.0)
		_update_camera()
	elif event is InputEventMouseMotion and dragging:
		azimuth -= event.relative.x * 0.006
		elevation = clampf(elevation + event.relative.y * 0.004, 0.05, 1.15)
		_update_camera()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			automatic = not automatic
			tank.set_turret_speed(0)
			tank.set_gun_speed(0)
		elif event.keycode == KEY_F:
			tank.fire_muzzle_flash()
		elif event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			automatic = false
		elif event.keycode == KEY_ESCAPE:
			get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn")


func _update_camera() -> void:
	var target := Vector3(0.9, 1.65, 0)
	camera.position = target + Vector3(cos(azimuth) * cos(elevation), sin(elevation), sin(azimuth) * cos(elevation)) * distance
	camera.look_at(target)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var title := Label.new()
	title.text = "铁血指挥官 / 主战坦克模型 · 炮控演示"
	title.position = Vector2(32, 26)
	title.add_theme_font_size_override("font_size", 26)
	layer.add_child(title)
	info = Label.new()
	info.position = Vector2(32, 86)
	info.add_theme_font_size_override("font_size", 17)
	info.add_theme_color_override("font_color", Color("9eafb5"))
	layer.add_child(info)
	var help := Label.new()
	help.text = "右键拖动环视  ·  滚轮缩放  ·  ←/→ 转炮塔  ·  ↑/↓ 炮管俯仰  ·  空格 自动/手动  ·  F 炮口闪光  ·  Esc 返回"
	help.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	help.offset_top = -50
	help.offset_bottom = -18
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.add_theme_font_size_override("font_size", 18)
	layer.add_child(help)


func _export_model() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/models/tank"))
	# GLB 保留分离层级，可在 Blender / Godot 中再次编辑；迷彩纹理嵌入文件。
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var err := document.append_from_scene(tank, state)
	if err == OK:
		err = document.write_to_filesystem(state, "res://assets/models/tank/iron_medium_tank.glb")
	print("[TANK_EXPORT] GLB err=%d" % err)
	# 保存原生场景，结构与炮控脚本一起交付。
	_assign_owner(tank, tank)
	var packed := PackedScene.new()
	if packed.pack(tank) == OK:
		print("[TANK_EXPORT] TSCN err=%d" % ResourceSaver.save(packed, "res://assets/models/tank/iron_medium_tank.tscn"))


func _assign_owner(node: Node, root: Node) -> void:
	for child in node.get_children():
		child.owner = root
		_assign_owner(child, root)


func _capture() -> void:
	automatic = false
	tank.turret.rotation.y = -0.18
	tank.gun_pitch.rotation.z = deg_to_rad(3.5)
	await get_tree().create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/shots"))
	var img := get_viewport().get_texture().get_image()
	print("[TANK_CAPTURE] err=%d" % img.save_png("res://build/shots/tank_showcase.png"))
	get_tree().quit()
