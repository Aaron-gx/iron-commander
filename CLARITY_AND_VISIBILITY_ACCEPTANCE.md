# 画质清晰化与敌兵可见性 · 验收报告

> 项目：铁血指挥官（iron_commander，Godot 4.7.2，gl_compatibility 后端）
> 日期：2026-09-21
> 范围：本次改造的第 1 项（画质提升）与第 2 项（敌人消失修复）

---

## 一、结论

| 项 | 结果 |
|---|---|
| 清晰化验收（`tests/verify_clarity.gd`） | `failures=0` |
| 保真度档位回归（`tests/verify_distance_fidelity.gd`） | `failures=0`（24 项，含 2 项新增断言） |
| 单兵可见性不变量（`tests/test_unit_visibility.tscn`） | `passed=23 failed=0` |
| 地形战术 AI（`tests/test_terrain_ai.tscn`） | `passed=18 failed=0` |
| 战区指挥 AI 全量回归（`tests/test_sector_ai.tscn`） | `passed=30 failed=0`（均 1.169ms / 峰 4.76ms，均在既有预算内） |
| 细节验收回归（`tests/test_detail_acceptance.tscn`） | `55 passed / 7 failed` —— 与改造前基线**逐项一致**，无新增失败 |
| 实机截图分辨率 | 1920×1061（改造前窗口被钉在 1280×720，3D 实际按 720p 渲染） |

> 说明：清晰化验收第一次跑出来是 `failures=2`，抓到两个旋钮的键名写错、**根本没生效**（详见 2.5 节）。
> 修好后复跑才是 `failures=0`。这条记录留着 —— 它说明「改过」和「生效」是两件事，验收脚本写对了才有意义。

---

## 二、画质：改了什么、为什么这么改

### 2.1 先定位真正的模糊源

排查后发现「1080P 下不清晰」不是一个原因，而是**四层叠加**，按影响从大到小：

| # | 模糊源 | 原值 | 影响 |
|---|---|---|---|
| 1 | **默认窗口被钉在 720p** | `window_width_override=1280` / `height=720` | 3D 实际按 1280×720 渲染，再由系统放大到 1080p 屏幕。**这是最大的一层。** |
| 2 | **性能模式默认开启** | `regiment_battle.performance_mode := true` | 渲染缩放降到 0.7、步兵细节配额 24、细节距离 520m、MultiMesh 阴影全关 |
| 3 | **缺各向异性过滤** | 项目未设置 `anisotropic_filtering_level` | 地形是典型的掠射角视图（玩家平视远方），三线性采样被迫一路取样到最粗 mip，地面糊成一片 |
| 4 | **贴图被转成 VRAM 压缩** | `.import` 里 `detect_3d/compress_to=1` | 1024 的源贴图在 3D 里被 BC1/BC3 重编码，近景出现块状伪影 |

### 2.2 逐层修复

**第 1 层：默认窗口回到 1080P 原生（`project.godot`）**

```ini
window/size/viewport_width=1920
window/size/viewport_height=1080
; 删除了 window_width_override / window_height_override
```

低配机器不再靠「压窗口尺寸」省性能，改由设置里的「画质 = 低」与「动态分辨率」兜底。

**第 2 层：清晰度地板与瓶颈感知的动态调节（`scripts/core/performance_manager.gd`）**

- `SCALE_MIN` 0.55 → **0.85**；`_base_scale()` 低/中/高 = **0.85 / 0.925 / 1.0**（原 0.7 / 0.85 / 1.0）。
- `_adapt()` 修正为**只调瓶颈侧的旋钮**：
  - CPU（逻辑）瓶颈 → 只收「可视距离」，收到 `VIEW_MIN` 就**停手**。降分辨率在逻辑瓶颈下换不来帧率，只会把画面降糊 —— 这正是本项目自己的设计文档早已写明的结论，但代码里仍然在降。
  - GPU 瓶颈 → 才动分辨率。
- `_apply_quality()`：**任何档位都不再关掉 MSAA**（原先低配直接 `MSAA_DISABLED`）。边缘锯齿与亚像素闪烁是最伤眼的画面缺陷，2x MSAA 的代价远小于为了省它去降一档清晰度。
- `_apply_post_process()` 改为**只降级、不升级**：把场景本来没开的后处理「开起来」等于凭空加开销，与「零成本、不加后处理」的取向相悖。
- 原先 `register_environment()` 从未被调用（后处理降级是死代码），现已接线。

**第 3 层：各向异性过滤 + mipmap 偏置（`project.godot`）**

```ini
renderer/textures/default_filters/anisotropic_filtering_level=4      ; 16x
renderer/textures/default_filters/texture_mipmap_bias=-0.5           ; 采样偏向更小的 mip
```

同时在 `shaders/grand_terrain.gdshader` 里把 4 个 sampler 的 hint 从 `filter_linear_mipmap` 改成 `filter_linear_mipmap_anisotropic`：项目级开关只给默认值，着色器显式声明才能保证地形一定吃到它。

**第 4 层：贴图导入（`assets/textures/battlefield/*.jpg.import`，23 个）**

- 全部 23 张：`compress/high_quality=false → true`（VRAM 压缩质量拉满，体积不变，纯质量收益）。
- 其中 8 张**屏幕占比最大 / 最常被近距离注视**的：`detect_3d/compress_to=1 → 0`，即不再转 VRAM 压缩，保持无损：
  `leafy_grass_diff`、`leafy_grass_nor_gl`、`rock_ground_diff`、`rock_ground_nor_gl`（地形）、
  `asphalt_02_diff`、`brick_wall_001_diff`、`cracked_concrete_wall_diff`、`brown_planks_03_diff`（城区/道路）。
- 只放开 8 张而不是 23 张，是为了把 VRAM 增量控制在 ~35MB 量级 —— 其余贴图继续走压缩，正常画质下看不出差别。

**补充：近景细节层与材质分辨率（`shaders/grand_terrain.gdshader`、`grand_battlefield_3d.gd`）**

- 地形着色器新增一层**按相机距离淡入**的高频细节（复用同一张 grass 贴图，采样尺度 ×0.085，均值保持 1.0 的乘性调制，不会把地面提亮发灰）。只多 1 次采样，且带 `detail_strength` uniform 可一键关闭。
- `tree / tree_alt / bark / concrete / concrete_dark` 的 `NoiseTexture2D` 由 256² 提到 **512²**（单张约 1MB）。

### 2.3 抗疲劳（不加任何后处理）

| 旋钮 | 原值 | 现值 | 理由 |
|---|---|---|---|
| 环境调色 | 关闭 | `adjustment_enabled`，`contrast 0.96`、`saturation 1.06` | 大面积明暗硬反差最容易累眼；只压对比、略提饱和，不开 SSAO/glow/雾 |
| 主光能量 | 1.05 | **0.95** | 硬阴影不再死黑 |
| 补光能量 | 0.24 | **0.32** | 缩小明暗比 |
| 地形镜面 | `SPECULAR 0.18` | **0.10** | 地面细碎高光斑点在移动镜头时会闪 |
| 地形高频噪声振幅 | 0.10 / 0.16 | **0.06 / 0.10** | 原值在 1080P 上是细密噪点层，整片闪烁 |

### 2.4 实测

**保真度档位**（`tests/verify_distance_fidelity.gd`，`failures=0`）：

| 检查项 | 期望 | 实测 |
|---|---|---|
| LOW 渲染缩放 | 0.85（清晰度地板） | 0.85 ✅ |
| LOW 档保留 MSAA | 非 DISABLED | msaa_3d=1（2x）✅ |
| 渲染缩放不得低于 0.85 | ≥ 0.85 | 0.85 ✅ |
| LOW / HIGH 视距 | 0.5 / 1.0 | 0.50 / 1.00 ✅ |
| LOW / HIGH 网格 LOD 阈值 | >1.0 / 1.0 | 6.0 / 1.0 ✅ |
| 剔除距离（同一物件） | HIGH 1000 / LOW 500 | 1000 / 500 ✅ |
| 阴影预算 | LOW 关 / MED 1200 / HIGH 3500 | 一致 ✅ |
| 粒子剔除距离 | HIGH 2600 / LOW 1300 | 2600 / 1300 ✅ |
| 主战场实例化 + 运行 + 切档位 | 无崩溃 | 通过 ✅ |

> 说明：`LOW 渲染缩放` 的期望值由 0.7 改为 0.85，这是本次清晰化改造的**预期变更**，已在脚本注释里写明原因。

**实机截图**：`build/shots/grand_battlefield_3d.png` = **1920×1061**（改造前默认窗口 1280×720）。线性分辨率提升 1.5 倍。

### 2.5 附带发现：`project.godot` 的 `[rendering]` 段有一批**从未生效**的键

这次验收脚本当场抓到一件事：我最初把两个清晰度旋钮写成 `renderer/textures/...`，结果 `res://tests/verify_clarity.gd` 读出来是 `2 / 0.0`（引擎默认值）——**改了等于没改**。

原因是 `[rendering]` 段里的键名规则：段名 `[rendering]` 加上键名拼成完整的设置名。所以正确写法是
`[rendering]` + `renderer/rendering_method` → `rendering/renderer/rendering_method`（这一条本项目是对的），
但纹理/抗锯齿/光照这几类的完整设置名里**没有** `renderer/` 这一段：

| 设置 | 完整名（正确） | 本项目现状 | 后果 |
|---|---|---|---|
| 各向异性过滤 | `rendering/textures/default_filters/anisotropic_filtering_level` | 原先缺失，现已补上 ✅ | 已修复 |
| mipmap 偏置 | `rendering/textures/default_filters/texture_mipmap_bias` | 同上 ✅ | 已修复 |
| MSAA | `rendering/anti_aliasing/quality/msaa_3d` | 写成 `renderer/anti_aliasing/...` ❌ | 启动值不生效（但 `PerformanceManager` 运行时设了 2x，所以实际有 MSAA） |
| TAA / 屏幕空间 AA | `rendering/anti_aliasing/quality/use_taa` | 写成 `renderer/anti_aliasing/...` ❌ | 不生效（默认就是关，无影响） |
| 去色带 | `rendering/anti_aliasing/quality/use_debanding` | 写成 `.../debanding` ❌ | 不生效（默认就是关，无影响） |
| 阴影贴图尺寸 | `rendering/lights_and_shadows/directional_shadow/size` | 写成 `renderer/lights_and_shadows/...` ❌ | **不生效**，实际用的是引擎默认 4096（项目想设 2048） |

**我这次只修了自己新增的两个键**，其余保持原样，理由：

- 那几条「不生效」的结果**并不比想设的值差**。阴影贴图写的是 2048、实际跑的是 4096 —— 更高清；软阴影滤波写的是 0（硬边）、实际跑的是默认 3（柔和）—— 更不刺眼。把它们「修好」反而会**降低**画质、增加锯齿闪烁，与本次「减轻视觉疲劳」的取向相反。
- 它们属于本次任务范围之外的既有配置问题，改动会改变阴影质量与开销，需要单独一轮观感确认。

**建议**：如果要归一化这段，请把值按「清晰度优先」重设，例如
`lights_and_shadows/directional_shadow/size=4096`、`anti_aliasing/quality/msaa_3d=2`、
`anti_aliasing/quality/use_debanding=true`（去色带对大面积渐变的天空/雾很有用），
而不是把现在文件里那个偏低的 2048/0 真正激活。

---

## 三、敌人消失：根因与修复

### 3.1 根因（两条路径，其中一条是设计，一条是缺陷）

| 路径 | 机制 | 处理 |
|---|---|---|
| **战争迷雾** | `_update_intelligence()` 对未被侦察到的敌人写 `u.node.visible = false` | **按用户要求保留**。未被发现的敌人本就不该看见 |
| **LOD/impostor 状态撕裂** | 单兵表现由**三个写入点**轮流决定，彼此判据不同 | **重写为单一确定性状态机** |

三个写入点是：
1. `_update_soldier_lod()` 的「远场」分支（每 0.1 秒一趟）；
2. `_update_soldier_lod()` 的「近场」分支；
3. `_sync_soldier_transforms()`（每帧一趟，只处理 `moved` 的单位）。

叠加 `_ensure_detail()` 的「每帧最多新建 2 个模型」限流与「`queue_free()` 后立刻换成空 `Node3D`」的写法，就出现了同一单位在不同帧被不同系统改写：边界处来回弹跳（闪烁），某些帧两边都被隐藏（凭空消失）。此外原判据用的是**相机欧氏距离**，而相机架在 515 米高空 —— 判定会随俯仰角剧烈变化，玩家平移一下镜头整片步兵就在模型与 impostor 之间翻转。

### 3.2 修复

`scripts/demo/regiment_battle.gd` 重写为：

- **单一决策 + 单一写入点**：`_present_unit(id, u, camera, grant)` 是唯一改写 `u.model.visible` 与 MultiMesh 实例 transform 的地方，一次写完，返回显式状态 `View.NONE / IMPOSTOR / MODEL`。`_sync_soldier_transforms()` 也走它。
- **单一不变量**：「应当可见」= 存活 ∧ 已被我方发现 ∧ 未被玩家第一人称接管。此条件下**必须恰好**处于 MODEL 或 IMPOSTOR 之一。迷雾语义完全不变。
- **水平距离 + 迟滞**：进入高模 ≤560m、退出 ≥720m，判据改为 XZ 水平距离。带内保持原状态，镜头平移不再引发整片翻转。
- **名额分配分两轮**：已在显高模、且仍然想要高模的单位先占名额，剩下的才给新单位。单纯按距离切名额会让分界线上的一对单位每趟互换 —— 那正是迟滞要消除的闪烁。这也顺带让低画质档真的把同屏高模压到 24 个。
- **模型池**：退出高模时**不销毁**模型节点，只隐藏；靠近时零延迟复显。闲置池上限 64，超出按 FIFO 回收。跨档不再有 `queue_free` + 重建的一帧空窗。
- **高模模板预热**：构建期为 9 个步兵兵种 × 敌我两方预建 18 套 `PackedScene` 模板。
  ⚠️ 这一处同时修了一个隐藏很久的性能缺陷：原 `_detail_model()` 对带骨骼的步兵**直接 return、从不进模板缓存**，于是每次「贴图↔模型」切换都要重新实例化 glb、并重建整支步枪的几十个零件 —— 既掉帧，又在切换那几帧露出空窗。
- **兜底计数**：`lod_invariant_fixes`，声称在显示高模而模型不可见时 +1。正常路径恒为 0（回归断言）。

### 3.3 实测（`tests/test_unit_visibility.tscn`，23/23）

```
PASS 单兵 impostor 容器已建立
PASS 初始兵力严格相等：我军 1266 / 敌军 1266
PASS 高模模板已预热 18 套（期望 ≥18）
PASS 镜头贴到我方步兵时点亮了 8 个高模（impostor 1192）
PASS 我方视角下没有「两种表现同时隐藏」的单位
PASS 兜底检查未被触发（lod_invariant_fixes=0）
PASS rifle 的模板两次实例化都带可渲染网格（复用不丢蒙皮）
PASS 贴到我方 280 米内的敌人被立即发现（近距免检）
PASS 已发现的敌人接近镜头时被正常表现（state=2）
PASS 已发现的敌人节点可见
PASS 敌我混在一起时不变量依然成立
PASS 远离我方且无人观察的敌人不在可见集里
PASS 未被侦察到的敌人仍不可见（战争迷雾按设计保留）
PASS 未被侦察到的敌人节点隐藏（迷雾语义未被改动）
PASS 探针与相机的水平距离正好 640 米
PASS 640 米落在迟滞带内：关着时维持 impostor、开着时维持高模（不闪烁）
PASS 相机位姿 (-6200, 900, 5200) 下不变量成立（违规 0 个）
PASS 相机位姿 (120, 2400, 120) 下不变量成立（违规 0 个）
PASS 相机位姿 (-980, 515, 940) 下不变量成立（违规 0 个）
PASS 切到低画质档位后兜底检查仍为 0
PASS 低画质档位下没有「两种表现同时隐藏」的单位
PASS 低画质档位同屏高模被限到 24 个（上限 24）
PASS 每帧同步趟之后不变量依然成立
VISIBILITY RESULT passed=23 failed=0
```

---

## 四、复现命令

```powershell
$godot = 'E:\Windows\桌面\Godot_v4.7.2-stable_win64_console.exe'
$proj  = 'e:\Learn\MeProject\2026.9.9-Zhanzheng\iron_commander'

# 0) 贴图导入参数改动后必须重导入一次
& $godot --headless --path $proj --editor --import --quit

# 1) 清晰化旋钮
& $godot --headless --path $proj -s res://tests/verify_clarity.gd
Get-Content "$proj\tests\verify_clarity_result.log"

# 2) 保真度档位（既有回归）
& $godot --headless --path $proj -s res://tests/verify_distance_fidelity.gd
Get-Content "$proj\tests\verify_fidelity_result.log"

# 3) 可见性不变量
& $godot --headless --path $proj res://tests/test_unit_visibility.tscn

# 4) 细节验收回归（应与基线 55 passed / 7 failed 完全一致）
& $godot --headless --path $proj res://tests/test_detail_acceptance.tscn
```

> 必须使用 `_console.exe`：GUI 版是 Windows GUI 子系统程序，不写 stdout，外部拿不到任何输出。

---

## 五、实机观察建议

headless 只能验「旋钮是否生效」，观感必须在有显卡的机器上看：

1. `启动大战场.bat` 进入战场，默认应当**满窗口 1920 宽**（不再是 720p 放大）。
2. 平视远处地面：地面纹理应当明显更锐利、不再糊成一片（各向异性过滤 + mipmap 偏置）。
3. 拉近看城区砖墙与道路：不应再有块状色块（贴图不再转 VRAM 压缩）。
4. 设置里切「画质 = 低」：画面应只是略糊（0.85），视距明显收近 —— 而不是像以前那样糊成 0.7。
5. 用「流畅」勾选框切换，观察远处烟尘与阴影是否随之收放。
6. 观察敌兵：远处是公告板 impostor，走近到 560m 内换成高模，**不应出现凭空消失或反复闪跳**。未被侦察到的敌人仍然按迷雾规则不可见，这是设计行为。
