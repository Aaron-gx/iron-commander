extends Node3D
## 《铁血指挥官》3D 大战场垂直切片。
## 图片仅作为构图参考；场景中的地形、河流、道路、桥梁、建筑、植被与单位均为实时 3D。

const CameraController = preload("res://scripts/demo/battlefield_camera_3d.gd")
const TankModel = preload("res://scripts/demo/tank_model_3d.gd")
const WORLD_X := 15200.0
const WORLD_Z := 11600.0
const TERRAIN_COLS := 488
const TERRAIN_ROWS := 376
# 河道参数的唯一真相源：可见水面、地形河槽与导航阻挡必须来自同一组数字，
# 否则会出现"看不见水却过不去"或"看得见水却走得过去"的裂缝。
const BRIDGES := [-3500.0, -1450.0, -430.0, 0.0, 430.0, 1450.0, 3400.0]
const RIVER_HALF_WIDTH := 176.0
const RIVER_SURFACE_Y := -5.5
const RIVER_BED_Y := -12.0
# 桥面实际尺寸：x 方向半跨 195，z 方向半进深 33（见 _build_bridges）。
const RIVER_DECK_HALF_X := 195.0
const RIVER_DECK_HALF_Z := 33.0
const TRIBUTARY_HALF_WIDTH := 48.0
const TRIBUTARY_SURFACE_Y := 34.0
const TRIBUTARY_BED_Y := 25.0

var terrain_noise := FastNoiseLite.new()
var detail_noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()
var materials := {}
var _convoys: Array[Dictionary] = []
var _aircraft: Array[Dictionary] = []
var _time := 0.0
var _command_unit: Node3D
var _command_target := Vector3.ZERO
var _has_command := false
var _selection_ring: MeshInstance3D
var forest_positions: Array[Vector3] = []


## 构建完成时发出。分帧构建下必须等它，不能假设 add_child() 返回即就绪。
signal build_finished

## 整体构建进度 0~1，由分帧构建过程持续更新。
var build_progress := 0.0
## 构建是否全部完成。
var build_done := false
## 是否分帧构建。由加载流程在进入战场前置位（Loading.enter_scene_and_wait），
## 场景在 _prepare_build() 里消费。
## 置位后每完成一段就让出一帧：窗口保持响应、进度条真实走动。
## 自动化测试直接 add_child() 时不置位，保持"add_child 返回即就绪"的同步契约不变。
var staged_build := false
## 单次切片的时间预算（毫秒）。超过就让出一帧，把长阻塞切成短阻塞。
const BUILD_SLICE_MS := 120

## 对局随机种子。0 = 用出厂固定种子（保证单机每次开局的地形、植被与单位抖动一致）。
## 训练器会给每一局注入不同种子，否则「N 局」其实是同一局的 N 次重放，胜率没有统计意义。
## 注意只换单位侧的抖动，地形噪声种子是常量：训练要比较的是 AI，不是地图。
var match_seed := 0
## 跳过纯视觉构建（地形网格、远景山体）。headless 训练用：
## 它们对玩法（高度场、通行性、掩体、树林）没有任何影响，但地形网格一段就要 7 秒 ——
## 在要跑成百上千局的训练里，这是最大的固定开销。
var skip_visual_build := false

var _stage_index := 0
var _stage_count := 1
## 加权进度：进度条推进量 = 阶段权重 / 总权重。见 _build_stages 的说明。
var _progress_total := 1.0
var _progress_base := 0.0
var _stage_weight := 0.0
## 分帧构建前的 vsync 设置，构建结束后原样恢复。
var _build_vsync_restore := 1
## 本次构建让出了多少帧（诊断用：分帧开销应当与它成正比）。
var _build_yields := 0
## 上次让帧的时刻，`_slice` 的时间预算以它为起点。
var _slice_clock := 0


func _ready() -> void:
	# 构建期间关掉 _process：半成品世界上的战斗/相机/单位逻辑跑起来只会报错。
	set_process(false)
	_prepare_build()
	await _run_build()


## 播种随机数与噪声。子类在这里先挂自己的子系统，再调用 super（基类最后播种）。
func _prepare_build() -> void:
	var loading := get_node_or_null("/root/Loading")
	staged_build = loading != null and loading.consume_staged_build()
	rng.seed = match_seed if match_seed != 0 else 20260918
	terrain_noise.seed = 7719
	terrain_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	terrain_noise.frequency = 0.0018
	detail_noise.seed = 1881
	detail_noise.noise_type = FastNoiseLite.TYPE_PERLIN
	detail_noise.frequency = 0.011


## 构建阶段表：[阶段名, Callable, 预算权重]。子类在 super 的基础上追加自己的阶段，
## 于是整棵"构建流水线"仍然是**同一个顺序**，只是多了一次让帧的机会。
##
## 权重只用于让进度条按真实耗时推进，不参与任何构建逻辑：
## 地形一段就要 6.7 秒、导航 2.9 秒，而多数阶段不到 0.4 秒。
## 若按段数等权推进，进度条会在最慢的那两段里停住不动 —— 那正是玩家最需要看到它在动的时刻。
func _build_stages() -> Array:
	return [
		["材质", Callable(self, "_create_materials"), 0.3],
		["环境光照", Callable(self, "_build_environment"), 0.1],
		["地形网格", Callable(self, "_build_terrain"), 6.7],
		["远景山体", Callable(self, "_build_distant_mountains"), 0.05],
		["河流", Callable(self, "_build_river"), 0.3],
		["道路网", Callable(self, "_build_road_network"), 0.5],
		["桥梁", Callable(self, "_build_bridges"), 0.1],
		["城区", Callable(self, "_build_city"), 1.5],
		["植被", Callable(self, "_build_forest"), 0.5],
		["基地与工事", Callable(self, "_build_bases_and_forts"), 0.15],
		["地面部队", Callable(self, "_build_ground_forces"), 2.0],
		["空中力量", Callable(self, "_build_air_war"), 0.1],
		["战场残骸", Callable(self, "_build_battle_damage"), 0.1],
		["摄像机", Callable(self, "_build_camera"), 0.02],
		["HUD", Callable(self, "_build_hud"), 0.4],
	]


func _run_build() -> void:
	var stages := _build_stages()
	_stage_count = maxi(1, stages.size())
	# 累计权重换算成"这一段占整体进度的多少"，让进度条按真实耗时推进。
	_progress_total = 0.0
	for entry in stages:
		_progress_total += _stage_weight_of(entry)
	if _progress_total <= 0.0:
		_progress_total = 1.0
	_progress_base = 0.0
	if staged_build:
		# 构建期间不渲染半成品世界。加载界面是不透明的全屏层，遮住下面的一切；
		# 而每让出一帧都去画一遍正在长大的 2 万节点场景，纯属白烧时间。
		visible = false
		# 更重要的是关掉 vsync：开着时每个 `await process_frame` 都要等一个完整刷新
		# 周期（实测每帧约 17ms；1100 余次让帧就是 19 秒纯等待）。
		# 关掉之后让帧只花零点几毫秒，分帧几乎不额外花钱。收尾时原样恢复。
		_build_vsync_restore = DisplayServer.window_get_vsync_mode()
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	for i in stages.size():
		_stage_index = i
		_stage_weight = _stage_weight_of(stages[i])
		var stage_name := String(stages[i][0])
		var step: Callable = stages[i][1]
		var started := Time.get_ticks_msec()
		await step.call()
		var elapsed := Time.get_ticks_msec() - started
		if elapsed >= 250:
			# 分帧构建下这段日志就是"哪一段在拖时间"的第一手证据。
			print("BUILD_STAGE ", stage_name, " ", elapsed, "ms")
		_progress_base += _stage_weight
		build_progress = clampf(_progress_base / _progress_total, 0.0, 1.0)
		_report_build(stage_name)
		if staged_build:
			await get_tree().process_frame
	if staged_build:
		# 恢复可见后渲染器要真正编译材质/着色器并画第一帧。这一步必须留在
		# 加载界面还盖着的时候做，否则玩家看到的是"进场后又莫名卡一下"。
		visible = true
		_report_build("编译着色器")
		await get_tree().process_frame
		await get_tree().process_frame
		DisplayServer.window_set_vsync_mode(_build_vsync_restore)
	if staged_build:
		print("BUILD 分帧完成 yields=", _build_yields, " stages=", _stage_count)
	build_done = true
	build_progress = 1.0
	_report_build("完成")
	set_process(true)
	build_finished.emit()


## 阶段权重：表项第三列，缺省为 1.0。
func _stage_weight_of(entry: Array) -> float:
	return float(entry[2]) if entry.size() > 2 else 1.0


## 把当前阶段与进度回报给加载界面。没有加载界面（或同步构建）时静默跳过。
func _report_build(stage_name: String) -> void:
	if not staged_build:
		return
	var loading := get_node_or_null("/root/Loading")
	if loading != null:
		loading.report_scene_progress(build_progress, stage_name)


## 时间切片：长循环内部调用，距上次让帧超过预算就让出一帧。
## 调用方必须写成 `await _slice(...)`（函数本身因此成为协程）。
## 同步构建模式下它立即返回，行为与改造前完全一致。
##
## 预算以"上次让帧的时刻"为起点（成员 _slice_clock），不能以循环开始时刻为起点：
## 那样第一次让帧之后就永远超预算，每个检查点都会让帧 —— 实测会从应有的约 100 次
## 暴涨到 1113 次，额外多花 4 秒。
func _slice(done: float = 0.0, total: float = 0.0, stage_name := "") -> void:
	if not staged_build:
		return
	var now := Time.get_ticks_msec()
	if now - _slice_clock < BUILD_SLICE_MS:
		return
	_slice_clock = now
	if total > 0.0:
		var within := clampf(float(done) / total, 0.0, 1.0)
		var next := clampf((_progress_base + _stage_weight * within) / _progress_total, 0.0, 1.0)
		# 同一个阶段内部可能扫不止一遍（地形先建网格、再铺高度场），
		# 后一遍的局部进度会从 0 重新开始。单调钳制保证进度条只前进不后退。
		build_progress = maxf(build_progress, next)
		_report_build(stage_name)
	_build_yields += 1
	await get_tree().process_frame


func _process(delta: float) -> void:
	_time += delta
	for item in _convoys:
		var node: Node3D = item["node"]
		if not is_instance_valid(node):
			continue
		var base: Vector3 = item["base"]
		var phase: float = item["phase"]
		var travel := sin(_time * float(item["speed"]) + phase) * float(item["range"])
		node.position.x = base.x + travel
		node.position.y = _terrain_height(node.position.x, base.z) + 5.5
		node.rotation.y = 0.0 if cos(_time * float(item["speed"]) + phase) >= 0.0 else PI
	for item in _aircraft:
		var node: Node3D = item["node"]
		if not is_instance_valid(node):
			continue
		var radius: float = item["radius"]
		var speed: float = item["speed"]
		var a := _time * speed + float(item["phase"])
		node.position = Vector3(cos(a) * radius, float(item["height"]) + sin(a * 1.7) * 18.0, sin(a) * radius * 0.62)
		node.rotation.y = -a + PI * 0.5
	for rotor in get_tree().get_nodes_in_group("demo_rotor"):
		if rotor is Node3D:
			rotor.rotate_y(delta * 18.0)
	if _has_command and is_instance_valid(_command_unit):
		var flat_target := _command_target
		var direction := flat_target - _command_unit.position
		direction.y = 0.0
		if direction.length() < 8.0:
			_has_command = false
		else:
			_command_unit.position += direction.normalized() * 48.0 * delta
			_command_unit.position.y = _terrain_height(_command_unit.position.x, _command_unit.position.z) + 5.5
			_command_unit.rotation.y = atan2(-direction.z, direction.x)
		if is_instance_valid(_selection_ring):
			_selection_ring.position = _command_unit.position + Vector3.UP * 0.7
		var controlled_tank := _command_unit as TankModel
		if controlled_tank:
			controlled_tank.aim_at(_command_target + Vector3.UP * 18.0, delta)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var camera := get_viewport().get_camera_3d()
		if camera == null:
			return
		var origin := camera.project_ray_origin(event.position)
		var direction := camera.project_ray_normal(event.position)
		var hit = Plane(Vector3.UP, 0.0).intersects_ray(origin, direction)
		if hit != null:
			_command_target = Vector3(hit.x, _terrain_height(hit.x, hit.z), hit.z)
			_has_command = true
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F:
		if _has_command:
			var controlled_tank := _command_unit as TankModel
			if controlled_tank:
				controlled_tank.fire_muzzle_flash()
			_make_fire_and_smoke(_command_target + Vector3.UP * 4.0)


func _create_materials() -> void:
	materials["road"] = _mat(Color("252a2b"), 0.92)
	materials["road_edge"] = _mat(Color("565a56"), 0.96)
	materials["concrete"] = _mat(Color("70736d"), 0.88)
	materials["concrete_dark"] = _mat(Color("464c4d"), 0.94)
	materials["steel"] = _mat(Color("38434a"), 0.48, 0.52)
	materials["glass"] = _emissive_mat(Color("5591aa"), Color("23556d"), 0.65)
	materials["red"] = _mat(Color("7d2522"), 0.74)
	materials["blue"] = _mat(Color("214d6c"), 0.74)
	materials["army"] = _mat(Color("38483b"), 0.86)
	materials["army_dark"] = _mat(Color("202a25"), 0.90)
	materials["tree"] = _mat(Color("183a27"), 1.0)
	materials["tree_alt"] = _mat(Color("244c31"), 1.0)
	materials["bark"] = _mat(Color("392d22"), 1.0)
	materials["snow"] = _mat(Color("d8e0e2"), 0.96)
	materials["fire"] = _emissive_mat(Color("ff6a13"), Color("ff2d00"), 3.5)
	materials["smoke"] = _transparent_mat(Color(0.08, 0.09, 0.09, 0.42))
	materials["window_warm"] = _emissive_mat(Color("c28a47"), Color("d87d22"), 0.75)
	for key in ["tree", "tree_alt", "bark", "concrete", "concrete_dark"]:
		var texture := NoiseTexture2D.new()
		var noise := FastNoiseLite.new()
		noise.seed = 812 + key.length()
		noise.frequency = 0.055
		# 256→512：树皮/混凝土这类近距离可看清的表面，原来 256 的噪点贴图
		# 在 1080P 近景是一块块糊斑。512 只多 4 倍像素、单张约 1MB，代价可忽略。
		texture.width = 512
		texture.height = 512
		texture.noise = noise
		var ramp := Gradient.new()
		ramp.set_color(0, Color(0.42, 0.46, 0.38))
		ramp.set_color(1, Color(1.0, 1.0, 0.92))
		texture.color_ramp = ramp
		materials[key].albedo_texture = texture
		materials[key].uv1_triplanar = true
		materials[key].uv1_world_triplanar = true
		materials[key].uv1_scale = Vector3.ONE * 0.035


func _build_environment() -> void:
	var world := WorldEnvironment.new()
	world.name = "BattlefieldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("54718d")
	sky_mat.sky_horizon_color = Color("b4c3cc")
	sky_mat.ground_bottom_color = Color("1b2528")
	sky_mat.ground_horizon_color = Color("64736e")
	sky_mat.sun_angle_max = 18.0
	sky_mat.sun_curve = 0.09
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	# 抗疲劳调色：只压对比与亮度曲线、略提饱和，不做任何屏幕空间后处理。
	# 大面积明暗硬反差（雪坡 vs 谷地阴影）是长时间盯屏最容易累眼的因素，
	# adjustment 属于 tonemap 之后的逐像素曲线，在兼容后端同样生效且几乎零成本。
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 0.96
	env.adjustment_saturation = 1.06
	env.fog_enabled = true
	env.fog_light_color = Color("90a3ae")
	env.fog_light_energy = 0.72
	env.fog_density = 0.00010
	env.fog_sky_affect = 0.35
	world.environment = env
	add_child(world)
	# 把环境登记给性能管理器，让低档位能关掉屏幕空间后处理（它只降级、不升级）。
	var performance := get_node_or_null("/root/PerformanceManager")
	if performance != null: performance.register_environment(env)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color("fff2dc")
	# 主光降到 0.95、补光抬到 0.32：缩小明暗比，硬阴影不再死黑。
	# 这是「减轻视觉疲劳」里最直接的一项 —— 反差越大，瞳孔越累。
	sun.light_energy = 0.95
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 3500.0
	sun.rotation_degrees = Vector3(-48.0, -34.0, 0.0)
	add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.light_color = Color("91b8d2")
	fill.light_energy = 0.32
	fill.rotation_degrees = Vector3(-24.0, 145.0, 0.0)
	add_child(fill)


func _build_terrain() -> void:
	if skip_visual_build:
		# 高度场是纯函数（_terrain_height），仿真完全不需要这张网格。
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dx := WORLD_X / float(TERRAIN_COLS)
	var dz := WORLD_Z / float(TERRAIN_ROWS)
	for iz in TERRAIN_ROWS:
		for ix in TERRAIN_COLS:
			var x0 := -WORLD_X * 0.5 + ix * dx
			var x1 := x0 + dx
			var z0 := -WORLD_Z * 0.5 + iz * dz
			var z1 := z0 + dz
			_add_terrain_vertex(st, Vector3(x0, _terrain_height(x0, z0), z0))
			_add_terrain_vertex(st, Vector3(x1, _terrain_height(x1, z0), z0))
			_add_terrain_vertex(st, Vector3(x1, _terrain_height(x1, z1), z1))
			_add_terrain_vertex(st, Vector3(x0, _terrain_height(x0, z0), z0))
			_add_terrain_vertex(st, Vector3(x1, _terrain_height(x1, z1), z1))
			_add_terrain_vertex(st, Vector3(x0, _terrain_height(x0, z1), z1))
		# 一行 488 格、每格 6 个顶点，逐行让帧。整段是全场景最贵的一步（百万级顶点）。
		# 地形要扫两遍（这里建网格、团级子类再铺一遍高度场），所以本遍只占该段权重的
		# 前一半，后半段由子类的第二遍填满 —— 否则进度条会在第二遍上停住不动。
		await _slice(float(iz + 1), float(TERRAIN_ROWS) * 2.0, "地形网格")
	st.index()
	st.generate_normals()
	var mesh := st.commit()
	var terrain := MeshInstance3D.new()
	terrain.name = "ContinuousTerrain"
	terrain.mesh = mesh
	var shader_mat := ShaderMaterial.new()
	shader_mat.shader = load("res://shaders/grand_terrain.gdshader")
	shader_mat.set_shader_parameter("grass_tex", load("res://assets/textures/battlefield/leafy_grass_diff.jpg"))
	shader_mat.set_shader_parameter("rock_tex", load("res://assets/textures/battlefield/rock_ground_diff.jpg"))
	shader_mat.set_shader_parameter("grass_normal",load("res://assets/textures/battlefield/leafy_grass_nor_gl.jpg"))
	shader_mat.set_shader_parameter("rock_normal",load("res://assets/textures/battlefield/rock_ground_nor_gl.jpg"))
	terrain.material_override = shader_mat
	terrain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(terrain)


func _build_distant_mountains() -> void:
	# Mountains now belong to the continuous height field, with no floating cone caps.
	pass


func _add_terrain_vertex(st: SurfaceTool, p: Vector3) -> void:
	st.set_uv(Vector2((p.x / WORLD_X) + 0.5, (p.z / WORLD_Z) + 0.5))
	st.add_vertex(p)


func _terrain_height(x: float, z: float) -> float:
	var broad := terrain_noise.get_noise_2d(x, z) * 72.0
	var detail := detail_noise.get_noise_2d(x, z) * 12.0
	var west_ridge := pow(clampf((-x - 360.0) / 850.0, 0.0, 1.0), 2.1) * 260.0
	var east_ridge := pow(clampf((x - 880.0) / 420.0, 0.0, 1.0), 2.0) * 210.0
	var height := 30.0 + broad + detail + west_ridge + east_ridge
	var outer := smoothstep(3500.0, 5700.0, absf(z))
	height += outer * (320.0 + absf(terrain_noise.get_noise_2d(x * 1.6, z)) * 580.0)
	# 东岸城区被工程化平整，但仍保留缓坡和自然起伏。
	if x > 280.0 and x < 960.0:
		var flat := 20.0 + detail_noise.get_noise_2d(x * 0.7, z * 0.7) * 7.0
		height = lerpf(height, flat, 0.78)
	# 河道是绝对高程的河槽：水面宽度与地形交界处严格重合。
	height = _channel_height(x, z, absf(x - _river_x(z)), _river_width(z),
			RIVER_SURFACE_Y, RIVER_BED_Y, height)
	return height


func _river_x(z: float) -> float:
	return 40.0 + sin(z * 0.0035) * 105.0 + sin(z * 0.008) * 28.0


# 恒定宽度的河道看起来像人工运河，这里让岸线沿程呼吸 ±10%。
# 上限 193.6 仍小于桥面半跨 195，所以任何一座桥都能完整跨过最宽处。
func _river_width(z: float) -> float:
	return RIVER_HALF_WIDTH * (1.0 + sin(z * 0.0021) * 0.062 + sin(z * 0.0067 + 1.9) * 0.038)


func _tributary_z(x: float) -> float:
	return 2300.0 + sin(absf(x) * 0.0015) * 340.0


## 支流桥的 |x| 中心线。写成常量，而不是就地数组字面量：
## 后者每次调用都要新建一个 Array 并逐个装箱，而这里是被
## surface_height 每步调用上千次的路径。
const TRIBUTARY_BRIDGE_X := [1600.0, 3200.0, 4800.0, 6200.0]
## 支流桥判定关于 z 的**必要条件**范围。
##
## 推导：_tributary_z(x) = 2300.0 + sin(...) * 340.0，由 |sin| <= 1 得
## 值域 [1960.0, 2640.0]；判定阈值是 110.0，所以 |z - _tributary_z(x)| <= 110
## 蕴含 z ∈ [1850.0, 2750.0]。落在该区间外时**必然**返回 false。
##
## 原实现先算 _tributary_z(x)（一次 sin），再对新数组字面量遍历 4 次。
## 把必要条件提到最前面之后，绝大多数点只花两次比较就返回 —— 既省掉 sin 的代价，
## 也省掉每次调用的数组分配。这是纯短路重排：三个分支都是无副作用的 AND，行为完全等价。
const TRIBUTARY_BRIDGE_Z_MIN := 2300.0 - 340.0 - 110.0
const TRIBUTARY_BRIDGE_Z_MAX := 2300.0 + 340.0 + 110.0


func _tributary_bridge(x: float, z: float) -> bool:
	if z < TRIBUTARY_BRIDGE_Z_MIN or z > TRIBUTARY_BRIDGE_Z_MAX: return false
	if absf(z - _tributary_z(x)) > 110.0: return false
	for bx in TRIBUTARY_BRIDGE_X:
		if absf(absf(x) - bx) < 26.0: return true
	return false


func _tributary_water(x: float, z: float) -> bool:
	return absf(x) > 900.0 and absf(x) < 6500.0 \
			and absf(z - _tributary_z(x)) < TRIBUTARY_HALF_WIDTH \
			and not _tributary_bridge(x, z)


# 主河与支流合并在一起的可通行判定，导航、路段检查与直射判定共用。
func river_block(x: float, z: float) -> bool:
	if _tributary_water(x, z): return true
	if absf(x - _river_x(z)) >= _river_width(z): return false
	for bz in BRIDGES:
		if absf(z - bz) <= RIVER_DECK_HALF_Z: return false
	return true


# 把河道外的自然地形改写成一条断面连续的河槽：谷底到岸边线性抬到水面，
# 岸边之外再平滑回自然高程，并且绝不允许堆出高于自然地面的堤。
func _channel_height(x: float, z: float, distance: float, half_width: float,
		surface_y: float, bed_y: float, natural: float) -> float:
	var t := distance / half_width
	if t < 1.0:
		var bed := bed_y + detail_noise.get_noise_2d(x * 0.5, z * 0.5) * 3.2
		return lerpf(bed, surface_y, pow(t, 1.4))
	return minf(natural, lerpf(surface_y, natural, smoothstep(1.0, 1.8, t)))


func _build_river() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stations := 260
	var lanes := 10
	# 主河：沿 z 推进，横断面沿 x 分成若干道，横向参数才能写进顶点色。
	for i in stations:
		var z0 := -WORLD_Z * 0.5 + WORLD_Z * float(i) / stations
		var z1 := -WORLD_Z * 0.5 + WORLD_Z * float(i + 1) / stations
		var x0 := _river_x(z0)
		var x1 := _river_x(z1)
		var w0 := _river_width(z0)
		var w1 := _river_width(z1)
		for lane in lanes:
			var t0 := -1.0 + 2.0 * lane / lanes
			var t1 := -1.0 + 2.0 * (lane + 1) / lanes
			_water_quad(st,
					Vector3(x0 + w0 * t0, RIVER_SURFACE_Y, z0),
					Vector3(x0 + w0 * t1, RIVER_SURFACE_Y, z0),
					Vector3(x1 + w1 * t1, RIVER_SURFACE_Y, z1),
					Vector3(x1 + w1 * t0, RIVER_SURFACE_Y, z1), t0, t1, 1.0, 1.0)
	# 两条支流：沿 x 推进、向主河汇流，所以流速系数更大来表现落差。
	for side in [-1.0, 1.0]:
		for i in 140:
			var a0: float = (900.0 + i * 40.0) * side
			var a1: float = (940.0 + i * 40.0) * side
			var c0 := _tributary_z(a0)
			var c1 := _tributary_z(a1)
			for lane in 4:
				var t0 := -1.0 + lane * 0.5
				var t1 := -1.0 + (lane + 1) * 0.5
				_water_quad(st,
						Vector3(a0, TRIBUTARY_SURFACE_Y, c0 + TRIBUTARY_HALF_WIDTH * t0),
						Vector3(a0, TRIBUTARY_SURFACE_Y, c0 + TRIBUTARY_HALF_WIDTH * t1),
						Vector3(a1, TRIBUTARY_SURFACE_Y, c0 + TRIBUTARY_HALF_WIDTH * t1),
						Vector3(a1, TRIBUTARY_SURFACE_Y, c0 + TRIBUTARY_HALF_WIDTH * t0), t0, t1, 0.0, 1.65)
	var river := MeshInstance3D.new()
	river.name = "River"
	river.mesh = st.commit()
	river.material_override = _water_material()
	add_child(river)


# lateral0/lateral1: 该横断道两侧的离岸归一化参数，写进顶点色 R 来驱动泡沫带与流速衰减。
# flow_axis: 顶点色 A，1 表示沿 +z 流动，0 表示朝主河汇流。
func _water_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		lateral0: float, lateral1: float, flow_axis: float, flow_rate: float) -> void:
	for pair in [[a, lateral0], [b, lateral1], [c, lateral1], [a, lateral0], [c, lateral1], [d, lateral0]]:
		var p: Vector3 = pair[0]
		var lateral: float = pair[1]
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(p.x * 0.015, p.z * 0.015))
		var edge := absf(lateral)
		st.set_color(Color(lateral, clampf(1.0 - edge * edge, 0.0, 1.0), flow_rate, flow_axis))
		st.add_vertex(p)


func _water_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/river.gdshader")
	var sun := get_node_or_null("Sun") as DirectionalLight3D
	if sun != null:
		mat.set_shader_parameter("sun_direction", -sun.global_transform.basis.z)
	var deck: Array[Vector3] = []
	for bz in BRIDGES:
		deck.append(Vector3(_river_x(bz), bz, RIVER_DECK_HALF_Z))
	mat.set_shader_parameter("bridges", deck)
	return mat


func _build_road_network() -> void:
	# 三条跨河装甲走廊。
	for z in [-1450.0, -430.0, 0.0, 430.0, 1450.0]:
		var pts: Array[Vector3] = []
		for i in 111:
			var x := -2860.0 + i * 52.0
			pts.append(Vector3(x, _terrain_height(x, z) + 1.7, z))
		_make_ribbon("StrategicRoad", pts, 42.0, materials["road_edge"])
		_make_ribbon("StrategicRoadAsphalt", pts, 34.0, materials["road"])
		_make_road_markings(pts)
	# 东岸城市纵向道路。
	for x in [390.0, 610.0, 830.0, 1030.0]:
		var pts: Array[Vector3] = []
		for i in 33:
			var z := -760.0 + i * 47.0
			pts.append(Vector3(x, _terrain_height(x, z) + 1.9, z))
		_make_ribbon("UrbanAvenue", pts, 31.0, materials["road"])


func _make_ribbon(name: String, points: Array[Vector3], width: float, material: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var dir := (b - a).normalized()
		var side := Vector3(-dir.z, 0.0, dir.x) * width * 0.5
		for p in [a - side, b + side, a + side, a - side, b - side, b + side]:
			st.set_normal(Vector3.UP)
			st.add_vertex(p)
	var node := MeshInstance3D.new()
	node.name = name
	node.mesh = st.commit()
	node.material_override = material
	add_child(node)
	return node


func _make_road_markings(points: Array[Vector3]) -> void:
	for i in range(2, points.size() - 2, 3):
		var a := points[i]
		var b := points[i + 1]
		var p := (a + b) * 0.5 + Vector3.UP * 0.35
		var mark := _box("LaneMark", p, Vector3(20.0, 0.35, 1.3), Color("d8b83e"))
		mark.rotation.y = atan2(b.x - a.x, b.z - a.z) + PI * 0.5


func _build_bridges() -> void:
	for z in BRIDGES:
		var cx := _river_x(z)
		var deck_y := 14.0
		_box("BridgeDeck", Vector3(cx, deck_y, z), Vector3(390.0, 10.0, 66.0), materials["steel"])
		_box("BridgeAsphalt", Vector3(cx, deck_y + 5.5, z), Vector3(390.0, 1.2, 54.0), materials["road"])
		for side_z in [-31.0, 31.0]:
			_box("BridgeRail", Vector3(cx, deck_y + 10.5, z + side_z), Vector3(390.0, 4.0, 2.4), materials["concrete"])
		for pier_x in [-110.0, 0.0, 110.0]:
			_box("BridgePier", Vector3(cx + pier_x, 1.0, z), Vector3(18.0, 30.0, 40.0), materials["concrete_dark"])


func _build_city() -> void:
	for gz in range(-6, 7):
		for gx in range(0, 7):
			var x := 330.0 + gx * 118.0 + rng.randf_range(-15.0, 15.0)
			var z := gz * 105.0 + rng.randf_range(-14.0, 14.0)
			if _near_main_road(x, z, 50.0):
				continue
			var footprint := Vector2(rng.randf_range(54.0, 88.0), rng.randf_range(48.0, 82.0))
			var height := rng.randf_range(42.0, 150.0)
			if rng.randf() < 0.22:
				height *= 1.55
			_make_building(Vector3(x, _terrain_height(x, z), z), footprint, height, (gx + gz) % 3)
	# 标志性的中央指挥塔。
	_make_command_tower(Vector3(815.0, _terrain_height(815.0, -115.0), -115.0))


func _near_main_road(x: float, z: float, margin: float) -> bool:
	for road_z in [-3500.0,-1450.0,-430.0, 0.0, 430.0,1450.0,3400.0]:
		if absf(z - road_z) < margin:
			return true
	for road_x in [390.0, 610.0, 830.0, 1030.0]:
		if absf(x - road_x) < margin:
			return true
	return false


func _make_building(base: Vector3, footprint: Vector2, height: float, style: int) -> void:
	var body_col: Color = [Color("62645f"), Color("777267"), Color("545c5f")][style]
	var body := _box("CityBuilding", base + Vector3.UP * height * 0.5, Vector3(footprint.x, height, footprint.y), body_col)
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_box("Roof", base + Vector3.UP * (height + 2.0), Vector3(footprint.x + 3.0, 4.0, footprint.y + 3.0), materials["concrete_dark"])
	# 窗带让建筑在远景里仍有真实尺度。
	var rows := clampi(int(height / 24.0), 2, 6)
	for row in rows:
		var wy := base.y + 15.0 + row * (height - 24.0) / rows
		_box("WindowBand", Vector3(base.x, wy, base.z - footprint.y * 0.5 - 0.5), Vector3(footprint.x * 0.72, 3.2, 1.0), materials["glass"])
		if row % 2 == 0:
			_box("WindowBand", Vector3(base.x - footprint.x * 0.5 - 0.5, wy, base.z), Vector3(1.0, 3.2, footprint.y * 0.64), materials["window_warm"])


func _make_command_tower(base: Vector3) -> void:
	_box("CommandTower", base + Vector3.UP * 120.0, Vector3(78.0, 240.0, 78.0), Color("4d5456"))
	_box("CommandCrown", base + Vector3.UP * 249.0, Vector3(106.0, 18.0, 106.0), materials["steel"])
	for y in range(32, 232, 24):
		_box("TowerWindows", base + Vector3(0, y, -39.7), Vector3(58.0, 5.0, 1.2), materials["glass"])
	var mast := _cylinder("RadioMast", base + Vector3.UP * 305.0, 4.0, 120.0, materials["steel"], 8)
	mast.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_make_flag(base + Vector3(5.0, 326.0, 0.0), Color("a92f28"))


func _build_forest() -> void:
	var transforms: Array[Transform3D] = []
	var slender: Array[Transform3D]=[]
	var scrub: Array[Transform3D]=[]
	for i in 18000:
		var x := rng.randf_range(-WORLD_X*0.48, WORLD_X*0.48)
		var z := rng.randf_range(-WORLD_Z*0.48, WORLD_Z*0.48)
		if absf(absf(x)-5300)<1250 and absf(z+2700)<700: continue
		if has_method("_tributary_z") and absf(x)>850 and absf(x)<6550 and absf(z-call("_tributary_z",x))<140: continue
		if has_method("_near_structures"):
			var occupied:=false
			for b in get("structures"):
				if absf(x-b.pos.x)<b.size.x*0.5+25 and absf(z-b.pos.z)<b.size.y*0.5+25: occupied=true; break
			if occupied: continue
		if absf(x - _river_x(z)) < _river_width(z) + 16.0 or _near_main_road(x, z, 58.0):
			continue
		if absf(absf(z) - 1450.0) < 65.0:
			continue
		if x > 260.0 and x < 1080.0 and absf(z) < 720.0:
			continue
		if detail_noise.get_noise_2d(x * 0.22, z * 0.22) < -0.1:
			continue
		var p := Vector3(x, _terrain_height(x, z), z)
		forest_positions.append(p)
		var scale := rng.randf_range(0.8, 1.6)
		var basis:=Basis(Vector3.UP,rng.randf()*TAU)
		if p.y>360:
			slender.append(Transform3D(basis.scaled(Vector3(scale*0.55,scale*1.3,scale*0.55)),p))
		elif rng.randf()<0.22:
			scrub.append(Transform3D(basis.scaled(Vector3(scale*0.55,scale*0.22,scale*0.55)),p))
		else:
			transforms.append(Transform3D(basis.scaled(Vector3(scale,scale*rng.randf_range(0.85,1.1),scale)),p))
		if i % 400 == 0:
			await _slice(float(i), 18000.0, "植被")
	var trunk := CylinderMesh.new()
	trunk.top_radius = 1.4
	trunk.bottom_radius = 2.8
	trunk.height = 25.0
	trunk.radial_segments = 7
	trunk.material = materials["bark"]
	trunk.material.albedo_texture=load("res://assets/textures/battlefield/pine_bark_diff.jpg")
	trunk.material.albedo_color=Color(0.75,0.75,0.75)
	await _forest_layer("ForestTrunks", trunk, transforms, Vector3(0, 12.5, 0))
	await _forest_layer("ForestHighlandTrunks",trunk,slender,Vector3(0,12.5,0))
	var foliage:=ShaderMaterial.new()
	foliage.shader=load("res://shaders/foliage.gdshader")
	foliage.set_shader_parameter("diffuse_map",load("res://assets/textures/battlefield/tree_leaves_diff.jpg"))
	foliage.set_shader_parameter("alpha_map",load("res://assets/textures/battlefield/tree_leaves_alpha.png"))
	foliage.set_shader_parameter("normal_map",load("res://assets/textures/battlefield/tree_leaves_nor_gl.jpg"))
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for layer in 5:
		var layer_angle:=float(layer)*2.399
		var offset:=Vector3(cos(layer_angle)*7,23+(layer%3)*7,sin(layer_angle)*7)
		for branch_index in 16:
			var angle:=branch_index*2.399+layer
			var direction:=Vector3(cos(angle),0.25+0.3*(branch_index%3),sin(angle)).normalized()
			var across:=Vector3(-sin(angle),0,cos(angle))*3.5
			var origin:=direction*(2+branch_index%3)
			var tip:=origin+direction*(9+branch_index%4)
			var corners: Array[Vector3]=[origin-across,origin+across,tip+across,tip-across]
			var uvs: Array[Vector2]=[Vector2(0.53,0.68),Vector2(0.83,0.68),Vector2(0.83,0.06),Vector2(0.53,0.06)]
			for index in [0,1,2,0,2,3]:
				st.set_uv(uvs[index])
				st.add_vertex(corners[index]+offset)
	st.generate_normals()
	st.generate_tangents()
	var full_crown:=st.commit()
	var arrays:=full_crown.surface_get_arrays(0)
	var lods: Dictionary={}
	for stride in [4,10]:
		var indices:=PackedInt32Array()
		for card in range(0,80,stride):
			for vertex in 6: indices.append(card*6+vertex)
		lods[8.0 if stride==4 else 24.0]=indices
	var crown:=ArrayMesh.new()
	crown.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],lods)
	crown.surface_set_material(0,foliage)
	await _forest_layer("BranchCanopy",crown,transforms,Vector3.ZERO)
	await _forest_layer("ForestUnderstory",crown,scrub,Vector3.ZERO)
	# Narrow mountain crowns use fewer ascending whorls and a pointed silhouette.
	var pine:=SurfaceTool.new()
	pine.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tier in 7:
		var radius:=12.0-tier*1.45
		for branch in 8:
			var angle:=branch*TAU/8+tier*0.45
			var axis:=Vector3(cos(angle),0,sin(angle))
			var across:=Vector3(-sin(angle),0,cos(angle))*radius*0.55
			var center:=Vector3(0,14+tier*4,0)
			var points: Array[Vector3]=[center+axis*radius-across,center+axis*radius+across,center+Vector3.UP*7]
			for index in 3:
				pine.set_uv([Vector2(0.53,0.68),Vector2(0.83,0.68),Vector2(0.68,0.06)][index])
				pine.add_vertex(points[index])
	pine.generate_normals()
	pine.generate_tangents()
	var pine_mesh:=pine.commit()
	pine_mesh.surface_set_material(0,foliage)
	await _forest_layer("ForestHighlandCanopy",pine_mesh,slender,Vector3.ZERO)



func _forest_layer(label: String, mesh: Mesh, transforms: Array[Transform3D], offset: Vector3) -> void:
	var chunks: Dictionary={}
	for transform in transforms:
		var key:=Vector2i(floori(transform.origin.x/1000),floori(transform.origin.z/1000))
		if not chunks.has(key): chunks[key]=[]
		chunks[key].append(transform)
	for key in chunks:
		_forest_chunk(label+str(key),mesh,chunks[key],offset)
		await _slice(0.0, 0.0, "植被")

func _forest_chunk(label: String,mesh: Mesh,transforms: Array,offset: Vector3) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		var t: Transform3D = transforms[i]
		t.origin += t.basis * offset
		mm.set_instance_transform(i, t)
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.multimesh = mm
	node.visibility_range_end=5500
	node.visibility_range_end_margin=250
	add_child(node)


func _build_bases_and_forts() -> void:
	# 西岸我方基地。
	for i in 7:
		var x := -950.0 + (i % 4) * 95.0
		var z := -150.0 + (i / 4) * 120.0
		var y := _terrain_height(x, z)
		_box("AlliedBunker", Vector3(x, y + 18.0, z), Vector3(70.0, 36.0, 62.0), materials["concrete_dark"])
	_make_flag(Vector3(-885.0, _terrain_height(-885.0, -205.0) + 64.0, -205.0), Color("287bb0"))
	# 东岸炮台与雷达站。
	for p in [Vector3(300, 0, -540), Vector3(300, 0, 540), Vector3(1040, 0, -620), Vector3(1040, 0, 610)]:
		p.y = _terrain_height(p.x, p.z)
		_make_gun_battery(p)
	_make_radar(Vector3(470.0, _terrain_height(470.0, -610.0), -610.0))


func _make_gun_battery(base: Vector3) -> void:
	_cylinder("GunEmplacement", base + Vector3.UP * 5.0, 25.0, 10.0, materials["concrete_dark"], 12)
	_cylinder("GunTurret", base + Vector3.UP * 14.0, 15.0, 10.0, materials["army_dark"], 10)
	var barrel := _cylinder("HeavyGun", base + Vector3(-26.0, 22.0, 0.0), 3.8, 58.0, materials["steel"], 8)
	barrel.rotation.z = PI * 0.5


func _make_radar(base: Vector3) -> void:
	_box("RadarBase", base + Vector3.UP * 15.0, Vector3(65, 30, 65), materials["concrete_dark"])
	_cylinder("RadarMast", base + Vector3.UP * 65.0, 4.0, 70.0, materials["steel"], 8)
	var dish := _box("RadarDish", base + Vector3(0, 106, 0), Vector3(55, 5, 32), materials["concrete"])
	dish.rotation_degrees = Vector3(0, -20, 24)


func _build_ground_forces() -> void:
	for i in 16:
		var side := -1.0 if i < 8 else 1.0
		var z: float = float([-430.0, 0.0, 430.0][i % 3])
		var x := (-820.0 + (i % 8) * 72.0) if side < 0 else (360.0 + (i % 8) * 78.0)
		var tank := _make_tank(Vector3(x, _terrain_height(x, z) + 5.5, z + rng.randf_range(-18, 18)), side < 0)
		if side < 0 and _command_unit == null:
			_command_unit = tank
			_make_selection_ring(tank.position)
		else:
			_convoys.append({"node": tank, "base": tank.position, "phase": rng.randf_range(0, TAU), "speed": rng.randf_range(0.10, 0.18), "range": rng.randf_range(80.0, 190.0)})
	# 步兵集群，强调地图尺度。
	for i in 54:
		var x := rng.randf_range(-900.0, 930.0)
		var z := rng.randf_range(-650.0, 650.0)
		if absf(x - _river_x(z)) < 120.0:
			continue
		_make_soldier(Vector3(x, _terrain_height(x, z), z), x < 120.0)


func _make_tank(pos: Vector3, allied: bool) -> Node3D:
	var root := TankModel.create(allied)
	root.scale = Vector3(1.0, 0.467, 0.567)
	root.name = "AlliedDetailedTank" if allied else "EnemyDetailedTank"
	root.position = pos
	add_child(root)
	return root


func _make_selection_ring(pos: Vector3) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 22.0
	torus.outer_radius = 25.0
	torus.rings = 32
	torus.ring_segments = 8
	torus.material = _emissive_mat(Color("36c8ff"), Color("28bfff"), 2.1)
	_selection_ring = MeshInstance3D.new()
	_selection_ring.name = "CommandUnitSelection"
	_selection_ring.mesh = torus
	_selection_ring.position = pos + Vector3.UP * 0.7
	add_child(_selection_ring)


func _make_soldier(pos: Vector3, allied: bool) -> void:
	var root := Node3D.new()
	root.position = pos
	add_child(root)
	var team_mat: Material = materials["blue"] if allied else materials["red"]
	_cylinder("Soldier", Vector3(0, 6, 0), 2.2, 11.0, materials["army"], 8, root)
	var head := SphereMesh.new()
	head.radius = 2.4
	head.height = 4.8
	var hnode := MeshInstance3D.new()
	hnode.mesh = head
	hnode.material_override = team_mat
	hnode.position = Vector3(0, 13, 0)
	root.add_child(hnode)
	_box("Rifle", Vector3(3.5, 7.5, 0), Vector3(8, 1, 1), materials["steel"], root)


func _build_air_war() -> void:
	for i in 5:
		var heli := _make_helicopter(i < 3)
		_aircraft.append({"node": heli, "radius": 520.0 + i * 95.0, "height": 260.0 + i * 42.0, "speed": 0.055 + i * 0.006, "phase": i * 1.15})
	for i in 3:
		var jet := _make_jet(i == 0)
		_aircraft.append({"node": jet, "radius": 900.0 + i * 120.0, "height": 520.0 + i * 70.0, "speed": 0.10 + i * 0.012, "phase": i * 2.0})


func _make_helicopter(allied: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Helicopter"
	add_child(root)
	var mat: Material = materials["blue"] if allied else materials["red"]
	_box("Fuselage", Vector3.ZERO, Vector3(34, 11, 12), mat, root)
	_box("Tail", Vector3(-25, 2, 0), Vector3(32, 4, 4), materials["steel"], root)
	var rotor := Node3D.new()
	rotor.name = "MainRotor"
	rotor.position = Vector3(0, 9, 0)
	rotor.add_to_group("demo_rotor")
	root.add_child(rotor)
	_box("BladeA", Vector3.ZERO, Vector3(78, 1.2, 3), materials["steel"], rotor)
	_box("BladeB", Vector3.ZERO, Vector3(3, 1.2, 78), materials["steel"], rotor)
	return root


func _make_jet(allied: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "StrikeAircraft"
	add_child(root)
	var mat: Material = materials["blue"] if allied else materials["red"]
	_box("JetBody", Vector3.ZERO, Vector3(48, 5, 9), mat, root)
	_box("Wings", Vector3(-2, 0, 0), Vector3(18, 2, 55), materials["steel"], root)
	_box("TailWing", Vector3(-18, 4, 0), Vector3(10, 8, 22), mat, root)
	return root


func _build_battle_damage() -> void:
	for p in [Vector3(360, 0, -310), Vector3(520, 0, 250), Vector3(760, 0, 360), Vector3(920, 0, -470), Vector3(1040, 0, 120)]:
		p.y = _terrain_height(p.x, p.z) + 8.0
		_make_fire_and_smoke(p)
	# 远处爆炸火光。
	for p in [Vector3(-80, 0, -420), Vector3(160, 0, 30), Vector3(240, 0, 430)]:
		p.y = _terrain_height(p.x, p.z) + 12.0
		var light := OmniLight3D.new()
		light.position = p
		light.light_color = Color("ff6b22")
		light.light_energy = 7.0
		light.omni_range = 95.0
		add_child(light)


func _make_fire_and_smoke(pos: Vector3) -> void:
	var fire := GPUParticles3D.new()
	fire.name = "Fire"
	fire.position = pos
	fire.amount = 42
	fire.lifetime = 1.1
	fire.randomness = 0.55
	var fp := ParticleProcessMaterial.new()
	fp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	fp.emission_sphere_radius = 7.0
	fp.direction = Vector3.UP
	fp.spread = 22.0
	fp.initial_velocity_min = 12.0
	fp.initial_velocity_max = 28.0
	fp.gravity = Vector3(0, 7, 0)
	fp.scale_min = 0.35
	fp.scale_max = 1.2
	fire.process_material = fp
	var fire_mesh := SphereMesh.new()
	fire_mesh.radius = 3.8
	fire_mesh.height = 7.6
	fire_mesh.material = materials["fire"]
	fire.draw_pass_1 = fire_mesh
	add_child(fire)

	var smoke := GPUParticles3D.new()
	smoke.name = "SmokeColumn"
	smoke.position = pos + Vector3.UP * 14.0
	smoke.amount = 100
	smoke.lifetime = 6.5
	smoke.randomness = 0.72
	smoke.visibility_aabb = AABB(Vector3(-80, -20, -80), Vector3(160, 360, 160))
	var sp := ParticleProcessMaterial.new()
	sp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	sp.emission_sphere_radius = 9.0
	sp.direction = Vector3.UP
	sp.spread = 20.0
	sp.initial_velocity_min = 18.0
	sp.initial_velocity_max = 38.0
	sp.gravity = Vector3(2.5, 8.0, 1.0)
	sp.scale_min = 1.0
	sp.scale_max = 3.8
	smoke.process_material = sp
	var smoke_mesh := SphereMesh.new()
	smoke_mesh.radius = 6.5
	smoke_mesh.height = 13.0
	smoke_mesh.material = materials["smoke"]
	smoke.draw_pass_1 = smoke_mesh
	add_child(smoke)


func _build_camera() -> void:
	var camera := CameraController.new()
	camera.name = "BattlefieldCamera"
	camera.position = Vector3(-980.0, 515.0, 940.0)
	add_child(camera)
	camera.look_at(Vector3(210.0, 48.0, -45.0), Vector3.UP)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "DemoHUD"
	add_child(layer)
	var top := ColorRect.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 64.0
	top.color = Color(0.025, 0.055, 0.075, 0.91)
	layer.add_child(top)
	var title := Label.new()
	title.text = "3D 大战场垂直切片  |  河谷都市联合进攻"
	title.position = Vector2(24, 14)
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color("d7edf7"))
	top.add_child(title)
	var status := Label.new()
	status.text = "实时 3D 地形  ·  三桥装甲走廊  ·  城市攻防  ·  陆空协同"
	status.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	status.offset_left = -620
	status.offset_top = 19
	status.offset_right = -24
	status.offset_bottom = 48
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status.add_theme_font_size_override("font_size", 16)
	status.add_theme_color_override("font_color", Color("77cbed"))
	top.add_child(status)
	var help := Label.new()
	help.text = "左键指挥蓝方先锋坦克  ·  F 火力打击  ·  WASD 移动  ·  Q/E 升降  ·  中键环视  ·  滚轮推进  ·  Esc 返回"
	help.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	help.offset_left = 22
	help.offset_top = -48
	help.offset_right = -22
	help.offset_bottom = -14
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.add_theme_font_size_override("font_size", 17)
	help.add_theme_color_override("font_color", Color("eef5f7"))
	help.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
	help.add_theme_constant_override("shadow_offset_x", 2)
	help.add_theme_constant_override("shadow_offset_y", 2)
	layer.add_child(help)


func _make_flag(base: Vector3, color: Color) -> void:
	_cylinder("FlagPole", base + Vector3.UP * 30.0, 1.5, 60.0, materials["steel"], 8)
	_box("Flag", base + Vector3(14.0, 49.0, 0.0), Vector3(28.0, 18.0, 1.0), color)


func _box(name: String, pos: Vector3, size: Vector3, material_or_color, parent: Node = self) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var node := MeshInstance3D.new()
	node.name = name
	node.mesh = mesh
	node.position = pos
	node.material_override = material_or_color if material_or_color is Material else _mat(material_or_color, 0.88)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(node)
	return node


func _cylinder(name: String, pos: Vector3, radius: float, height: float, material: Material, sides := 12, parent: Node = self) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = sides
	var node := MeshInstance3D.new()
	node.name = name
	node.mesh = mesh
	node.position = pos
	node.material_override = material
	parent.add_child(node)
	return node


func _mat(color: Color, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	return mat


func _emissive_mat(color: Color, emission: Color, energy: float) -> StandardMaterial3D:
	var mat := _mat(color, 0.46, 0.08)
	mat.emission_enabled = true
	mat.emission = emission
	mat.emission_energy_multiplier = energy
	return mat


func _transparent_mat(color: Color) -> StandardMaterial3D:
	var mat := _mat(color, 0.82)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	return mat
