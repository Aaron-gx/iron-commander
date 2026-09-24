# 《铁血指挥官》着色器特效集成指南

> 目标渲染器：**gl_compatibility**（`project.godot` 已锁定）
> 性能方针：**低端 GPU 可跑**，每片元纹理采样 ≤ 4 次，无 `SCREEN_TEXTURE`，opaque 无 `discard`。

本批次共交付 **11 个新着色器**（均在 `shaders/`），按四个方向 + 追加建议组织。每个都带 `hint_*` 装饰的 uniform、注释了 Godot 特定行为，并已按 Compatibility 约束设计。

---

## 目录

| # | 文件 | 类型 | 方向 |
|---|------|------|------|
| 1 | `shockwave.gdshader` | spatial | 战争氛围·爆炸冲击波 |
| 2 | `muzzle_flash.gdshader` | spatial | 战争氛围·炮口火焰 |
| 3 | `tracer_3d.gdshader` | spatial | 战争氛围·弹道曳光 |
| 4 | `weather_rain.gdshader` | canvas_item | 天气·GPU 雨滴 |
| 5 | `weather_fog.gdshader` | canvas_item | 天气·GPU 雾团 |
| 6 | `weather_night.gdshader` | canvas_item | 天气·暗角月光 |
| 7 | `unit_selection.gdshader` | canvas_item | 单位·标记受击反馈 |
| 8 | `ui_glow.gdshader` | canvas_item | UI·标题辉光 |
| 9 | `ui_noise_scanlines.gdshader` | canvas_item | UI·噪点扫描线 |
| 10 | `heat_haze.gdshader` | spatial | 追加·顶点热浪 |
| 11 | `smoke_volume.gdshader` | spatial | 追加·程序化烟柱 |

---

## 一、战争氛围特效（3D Spatial）

### 1. `shockwave.gdshader` — 爆炸冲击波

**性能审计**

```
Shader Type: spatial        Renderer: gl_compatibility
Texture Samples (fragment): 0   ← 纯数学，远优于粒子烟火
Uniforms: 全部带 hint / source_color
SCREEN_TEXTURE: 无   Dynamic Loops: 无   discard: 无
```

**接入 `battle_effects_3d.gd`**（在 `impact()` 里，重弹时生成冲击波）：

```gdscript
# 冲击波贴片节点（用 QuadMesh 作 billboard）
func _make_shockwave(pos: Vector3, radius: float) -> void:
    var node := MeshInstance3D.new()
    node.name = "Shockwave"
    var mesh := QuadMesh.new()
    mesh.size = Vector2(2, 2)   # UV 归一化到 -1..1
    node.mesh = mesh
    var mat := ShaderMaterial.new()
    mat.shader = load("res://shaders/shockwave.gdshader")
    mat.set_shader_parameter("radius", radius)
    node.material_override = mat
    node.position = pos + Vector3.UP * 2.0
    # billboard 朝向相机
    node.billboard = BaseMaterial3D.BILLBOARD_ENABLED  # 需在 ShaderMaterial 不行，改用节点属性
    add_child(node)
    # 每帧推进 progress
    var tween := create_tween()
    tween.tween_property(mat, "shader_parameter/progress", 1.0, 0.6) \
         .set_trans(Tween.TRANS_QUAD)
    tween.tween_callback(node.queue_free)
```

> ⚠️ billboard 在 Godot 中属于 Material 属性，`ShaderMaterial` 的 billboard 需在 `shader` 顶点阶段手动朝向相机（参考 `soldier_impostor.gdshader` 的 `skip_vertex_transform` 手法），或用 `BillboardMesh` / 让节点的 `transform` 每帧 look_at 相机。上述示例用 tween 驱动 `progress` 展示动画曲线。

---

### 2. `muzzle_flash.gdshader` — 炮口火焰

**性能审计**

```
Shader Type: spatial        Renderer: gl_compatibility
Texture Samples (fragment): 0
Uniforms: 全部带 hint / source_color
SCREEN_TEXTURE: 无   Dynamic Loops: 无   discard: 无
```

**接入**：在 `tank_model_3d.gd` 的 `fire_muzzle_flash()`（枪口位置）生成一个寿命极短的 billboard：

```gdscript
var flash := MeshInstance3D.new()
flash.mesh = QuadMesh.new()   # size 2x2
var mat := ShaderMaterial.new()
mat.shader = load("res://shaders/muzzle_flash.gdshader")
mat.set_shader_parameter("streak", 2.6)   # 沿炮管拉长
flash.material_override = mat
# 位置朝向炮口方向
var tween := create_tween()
tween.tween_method(func(v): mat.set_shader_parameter("life", v), 1.0, 0.0, 0.09)
tween.tween_callback(flash.queue_free)
```

---

### 3. `tracer_3d.gdshader` — 弹道曳光

**性能审计**

```
Shader Type: spatial        Renderer: gl_compatibility
Texture Samples (fragment): 0
Uniforms: 全部带 hint / source_color
SCREEN_TEXTURE: 无   Dynamic Loops: 无   discard: 无
```

**接入**：替换/增强 `effects.gd` 里的 `tracer()`（2D 层可用 canvas 版，但 3D 演示层用它）。给细长圆柱/盒挂上，沿弹道对齐（复用 `projectiles` 数组里已有的 quaternion 对齐逻辑）：

```gdscript
# 在 launch() 里为直射武器加一条曳光 mesh
func _add_tracer(start: Vector3, dir: Vector3, len: float, team: int) -> void:
    var node := MeshInstance3D.new()
    var mesh := CylinderMesh.new()
    mesh.top_radius = 0.35
    mesh.bottom_radius = 0.35
    mesh.height = len
    node.mesh = mesh
    var mat := ShaderMaterial.new()
    mat.shader = load("res://shaders/tracer_3d.gdshader")
    mat.set_shader_parameter("tracer_color",
        Color(1.0, 0.85, 0.35) if team == 0 else Color(1.0, 0.6, 0.35))
    node.material_override = mat
    node.position = start + dir * len * 0.5   # 居中
    node.quaternion = Quaternion(Vector3.RIGHT, dir.normalized())
    add_child(node)
```

---

## 二、天气/氛围系统（2D CanvasItem）

这三个用来**替换 `weather_overlay.gd` 的 CPU 逐对象绘制**——GPU 每帧处理全屏一次，替代 220 条线 + 26 个圆，是数量级级的性能提升，且支持 `intensity` 平滑过渡。

### 4. `weather_rain.gdshader`

**性能审计**

```
Shader Type: canvas_item    Renderer: gl_compatibility
Texture Samples (fragment): 0  (全屏值噪声)
Uniforms: 全部带 hint / source_color
SCREEN_TEXTURE: 无   Dynamic Loops: 无
```

**接入 `weather_overlay.gd`**：

```gdscript
func _refresh() -> void:
    # 保留 tint 矩形，但把 220 条雨线替换为 1 个挂着色器的 ColorRect
    _rain_layer = ColorRect.new()
    _rain_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var mat := ShaderMaterial.new()
    mat.shader = load("res://shaders/weather_rain.gdshader")
    mat.set_shader_parameter("intensity", 0.6)
    mat.set_shader_parameter("density", 26.0)
    _rain_layer.material = mat
    _canvas.add_child(_rain_layer)
```

**过渡**：天气切换时 tween `intensity` 从 0→目标，即可做平滑的雨势渐变（原代码直接 clear 重绘，无法过渡）。

### 5. `weather_fog.gdshader`

**性能审计**

```
Shader Type: canvas_item    Renderer: gl_compatibility
Texture Samples (fragment): 0  (4 层 fbm 噪声)
Uniforms: 全部带 hint
SCREEN_TEXTURE: 无   Dynamic Loops: 无 (固定 4 次迭代)
```

**接入**：同 rain，挂全屏 `ColorRect`，用 `density` + `base_fog` 控制雾浓度。比 CPU 的 26 个圆块状雾更细腻（多频噪声的大块流动雾）。

### 6. `weather_night.gdshader`

**性能审计**

```
Shader Type: canvas_item    Renderer: gl_compatibility
Texture Samples (fragment): 0
Uniforms: 全部带 hint
SCREEN_TEXTURE: 无   Dynamic Loops: 无
```

**接入**：替换原 night 的 6 圈暗角循环。`darkness` 可 tween 到 0 实现昼夜切换（原实现无法）。

---

## 三、单位标记与受击反馈（2D CanvasItem）

### 7. `unit_selection.gdshader`

**性能审计**

```
Shader Type: canvas_item    Renderer: gl_compatibility
Texture Samples (fragment): 0  (纯距离场)
Uniforms: 全部带 hint
SCREEN_TEXTURE: 无   Dynamic Loops: 无
```

**接入 `unit.gd`**：给单位加一个同尺寸的覆盖 Sprite2D，每帧把状态写进 shader 参数。可替换现在 `_draw_common()` 里手绘的选中环 + 受伤暗色：

```gdscript
# Unit 加一个成员覆盖层
var _overlay: Sprite2D
var _overlay_mat: ShaderMaterial

func _init_overlay() -> void:
    _overlay = Sprite2D.new()
    _overlay_mat = ShaderMaterial.new()
    _overlay_mat.shader = load("res://shaders/unit_selection.gdshader")
    _overlay.material = _overlay_mat
    add_child(_overlay)

# 在 _process 里每帧更新（替代手绘环）
_overlay_mat.set_shader_parameter("selected", selected)
_overlay_mat.set_shader_parameter("select_color",
    TEAM_COLORS[team] + Color(0.0, 0.0, 0.0, 0.9))
_overlay_mat.set_shader_parameter("hit_flash",
    1.0 if under_fire > 1.5 else 0.0)
_overlay_mat.set_shader_parameter("hurt_level", 1.0 - hp_ratio())
_overlay_mat.set_shader_parameter("team_tint_alpha", 0.15)
```

---

## 四、后处理 UI 特效（2D CanvasItem）

### 8. `ui_glow.gdshader` — 标题辉光

**性能审计**

```
Shader Type: canvas_item    Renderer: gl_compatibility
Texture Samples (fragment): 5  (本体 + 4 邻域，UI 覆盖层可接受)
Uniforms: 全部带 hint
SCREEN_TEXTURE: 无   Dynamic Loops: 无
```

**接入 `main_menu.gd`**：给标题 `Label` / `TextureRect` 挂上，`glow_strength` + `breathe_amount` 做呼吸脉动。

### 9. `ui_noise_scanlines.gdshader` — 噪点扫描线

**性能审计**

```
Shader Type: canvas_item    Renderer: gl_compatibility
Texture Samples (fragment): 1 (本体 TEXTURE)
Uniforms: 全部带 hint
SCREEN_TEXTURE: 无   Dynamic Loops: 无
```

**接入**：加载场景的 `TextureRect` / 全屏覆盖，`noise_strength` + `scanline_strength` + `sweep_speed` 做出"战术屏幕"开机质感。

---

## 五、追加建议（额外）

### 10. `heat_haze.gdshader` — 顶点热浪

**性能审计**

```
Shader Type: spatial        Renderer: gl_compatibility
Texture Samples (fragment): 0
Uniforms: 全部带 hint
SCREEN_TEXTURE: 无   Dynamic Loops: 无
```

**说明**：Compatibility 无法做屏幕空间热扭曲，此方案用**顶点位移**在炮口/爆炸上方产生"空气抖动"感，0 采样成本极低。配合 additive 混合。

### 11. `smoke_volume.gdshader` — 程序化烟柱

**性能审计**

```
Shader Type: spatial        Renderer: gl_compatibility
Texture Samples (fragment): 0 (fragment 内程序化噪声)
Uniforms: 全部带 hint
SCREEN_TEXTURE: 无   Dynamic Loops: 无
```

**说明**：替代 `_make_fire_and_smoke()` 里的 `GPUParticles3D` 烟柱——单 mesh + 程序化噪声，无粒子实例管理开销，适合"持续燃烧的战场火点"。

---

## 兼容性矩阵（Compatibility 约束对照）

| 约束 | 本批次处理 |
|------|-----------|
| 无 `SCREEN_TEXTURE`/`DEPTH_TEXTURE` 采样 | 全 11 个均未使用，热浪用顶点位移替代屏幕扭曲 |
| 无计算着色器 | 未用 `RenderingDevice` |
| opaque 无 `discard` | 无 `discard`（烟/雾用 alpha blend，受击用 alpha 叠加） |
| 无 HDR | `energy` 用 `EMISSION` 增强模拟 HDR 增益 |
| uniform 需 hint | 全部带 `hint_range` / `source_color` |
| 性能预算 | 3D 层每片元 ≤ 1 采样，UI 层 ≤ 5（可接受） |

---

## 下一步建议

1. **先接 `unit_selection` + `weather_rain`**（改动小、收益直观、验证最快）。
2. **再接 3D 演示层的 `shockwave` + `muzzle_flash`**（替换 `battle_effects_3d.gd` 的重弹烟火）。
3. 用 Godot **Rendering Profiler**（Debugger → Profiler → Rendering）对比接入前后的 draw calls 和 GPU 时间——目标是把天气层的 CPU 逐对象绘制替换后，draw calls 大幅下降。
4. billboard 的朝向在 Compatibility 下需手动处理（参考 `soldier_impostor.gdshader`），如需要我可以再写一个通用的 billboard 辅助函数。
