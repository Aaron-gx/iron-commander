# 低配 GPU 也能玩：原理拆解与本项目落地方案

> 项目：铁血指挥官（iron_commander，Godot 4.7.2）
> 场景规模：2532 单位 / 三战区并发实时 AI
> 目标硬件：RX 550X 级老卡 + 低配 PC
> 日期：2026-09-21

---

## 一、结论先行

**别人家的游戏能在低配 GPU 上跑几千单位，靠的不是"把渲染优化得更快"，而是"根本不去渲染 / 不去模拟那些看不见的东西"。**

具体是四根支柱，按收益排序：

| # | 支柱 | 一句话原理 | 我们项目状态 |
|---|------|-----------|-------------|
| 1 | **模拟/渲染解耦** | 模拟按低频 tick 跑，渲染全速刷，两者队列化同步 | ❌ 未做（最大收益） |
| 2 | **战略缩放 → 图标化** | 拉远时单位从 3D 模型降级成 2D 图标 | ❌ 未做（第二收益） |
| 3 | **保真度档位** | 阴影距离/分辨率/后处理按档位整体缩放 | ✅ **本轮已做实** |
| 4 | **LOD + 距离剔除** | 看不见的物件直接不提交绘制 | ✅ **本轮已做实** |

**关键认知修正**：我们项目当前的瓶颈是 **CPU 模拟**（每帧 CPU 峰值 ~190ms，纯 CPU 上限约 14fps），不是 GPU。所以支柱 1 才是通往 60fps 的真正路径；支柱 3/4 解决的是你问的"低配 GPU 能不能玩"——它能让画面不再额外拖后腿，但**不能单独把帧率救到 60**。

---

## 二、原理详解（附来源）

### 支柱 1：模拟与渲染解耦 —— Supreme Commander 的核心秘密

Supreme Commander 在 2007 年的入门级显卡上支撑"每方上千单位"，它的引擎团队在公开分享里给出了架构：

> "Separate render/sim threads to run at different rates... Sim thread: All simulation. Render thread: Full speed, <=10 x per sim tick."
> — *THQ / Gas Powered Games, Supreme Commander 引擎分享*

翻译成人话：

```
传统做法（我们现在的做法）：
  每帧 = 全量模拟 + 渲染     → 模拟慢，帧率就被拖住

Supreme Commander 做法：
  模拟线程：每 100ms 跑一次全量逻辑（10Hz）
  渲染线程：全速刷，一帧画面可以刷 10 次才等来一次模拟更新
  → 单位再多，画面帧率依然稳
```

它的调节逻辑是**看哪边重就让哪边主导**：渲染重的地图就少刷几帧；模拟重的地图就让渲染等模拟。这样"单位多"和"帧率高"就不再是互斥的。

**对我们的意义**：我们的模拟是"绝对时间驱动"的（`_tick >= 0.25` 才跑指挥 AI），但**移动、武器、骨骼同步仍是每帧全量遍历 2532 个单位**。这块正是可以按同样思路拆开的。

### 支柱 2：战略缩放（Strategic Zoom）—— 拉远就变图标

Supreme Commander 招牌功能：可以无缝从"看清单个士兵"拉远到"看完整张 80km×80km 地图"，此时地图上每个单位不再是 3D 模型，而是一个**战略图标**。

> "Supreme Commander uses a 'strategic zoom' system that allows the player to seamlessly zoom from a detailed close up view of an individual unit all the way out to a view of the entire map, at which point it resembles a fullscreen version of the minimap denoting individual units with icons."

Godot 官方文档里的对应技术是 **Visibility ranges (HLOD)**：

> "Since visibility ranges are configured on a per-node basis, this makes it possible to use different node types as part of a LOD system. For example, you could display a MeshInstance3D representing a tree when up close, and replace it with a Sprite3D impostor in the distance to improve performance."

也可以配合"HLOD 层级化"：近处每辆车一个节点，远处整片合成**一个** MeshInstance3D —— draw call 数量直接塌缩。

### 支柱 3：保真度档位（Fidelity）

GameSpot 当年的硬件指南对 Supreme Commander 的实测结论很直白：

> "Fidelity is probably the most important game setting you can use to balance out performance and graphics. Low fidelity settings will give you enormous performance gains... Shadows take up a huge amount of processing power since the video card has to track the silhouettes of 300 units simultaneously."

Godot 里对应的运行时旋钮（**都是改了立刻生效的节点属性**）：

| 旋钮 | API | 效果 |
|------|-----|------|
| 阴影最大距离 | `DirectionalLight3D.directional_shadow_max_distance` | 单项最强。采样精度摊在整个距离范围上，收近它同时降低阴影绘制量与采样成本 |
| 网格 LOD 阈值 | `get_tree().root.mesh_lod_threshold` | 越大越早切低模，直接砍远处三角形 |
| 几何剔除距离 | `GeometryInstance3D.visibility_range_end` | 超出即完全不提交绘制 |
| 渲染缩放 | `Viewport.scaling_3d_scale` | 动态分辨率 |
| 后处理 | `Environment.ssao_enabled` / `glow_enabled` | 屏幕空间效果开关 |

### 支柱 4：LOD 与距离剔除

Godot 官方 3D 优化文档给出的性价比排序：

> "Small clutter with a 30–60 m visibility range is one of the highest ratio wins in dense scenes — players never notice, and the Monitors do."

另外文档明确了一个我们**必须知道的坑**：

> "Use automatic instancing. **This is only implemented in the Forward+ renderer, not Mobile or Compatibility.**"

> ⚠️ 我们为了老卡回退到了 `gl_compatibility`，所以**拿不到 Godot 的自动实例化合批**。代价补偿靠项目里已有的手动 `MultiMeshInstance3D`（soldier_lod 那套 impostor 方案）——这条路是对的，且和支柱 2 天然契合。

还有个容易漏的细节：

> "**Common Mistakes That Kill LOD Gains**: Forgetting shadow casters. LOD switching only affects the main camera pass. Shadows still use the full LOD0 mesh by default."

也就是说：**光设 LOD 不够，还得把远处 LOD 的 `cast_shadow` 关掉**，否则阴影 pass 依然在画全精度模型。

---

## 三、我们项目实测数据对照

### 之前的 headless CPU 基准（2532 单位，默认规模）

| 环节 | 耗时 | 说明 |
|------|------|------|
| movement | 54 ms | 每帧全量遍历 |
| combat_peak | 45 ms | 已做时间片轮转（原 291ms，-84%） |
| hud | 35 ms | 每 0.2s 刷新 |
| routes | 22 ms | 路径队列 |
| lod | 18 ms | 每 0.1s 刷新 |
| effects | 15 ms | 粒子步进 |
| **每帧 CPU 峰值合计** | **~190 ms** | 16ms 预算的 12 倍 |

→ 纯 CPU 上限约 **14 fps**。这就是为什么"只升级渲染系统"到不了 60。

### 本轮改动的性质

**发现的真实 bug**：原来的画质档位代码是这样写的：

```gdscript
ProjectSettings.set_setting("rendering/lights_and_shadows/directional_shadow/size", 1024)
```

`ProjectSettings.set_setting()` 在**运行时不会生效**——引擎只在启动时读一次渲染配置。所以之前的"低/中/高画质档位"实际上**只是改了个数字，画面没有任何变化**。

**本轮修复**：全部改为调度真正能立即生效的节点属性，并新增"可视距离"这个统一预算旋钮。

---

## 四、本轮已落地的改造

### 1. `scripts/core/performance_manager.gd` —— 重写为瓶颈感知调度器

核心创新：**先判断这一帧是被 CPU 还是被 GPU 拖住的，再决定往哪一侧加减预算。**

```
CPU 占比 ≥ 60%  →  逻辑瓶颈：降分辨率救不了帧率（画面白糊、帧率不动）
                    ⇒ 改为收窄"可视距离"（不牺牲清晰度）
CPU 占比 < 60%  →  GPU 瓶颈：分辨率、后处理才是正确的旋钮
```

这解决了一个长期存在的隐性浪费：**动态分辨率在 CPU 瓶颈时一直在白白降低画面清晰度却换不来帧率**。

新增能力：

- `get_view_distance()` —— 可视距离系数（0.35~1.0），所有距离型开销的统一乘数
- `apply_shadow_budget(sun)` —— 阴影预算交给管理器统一决策
- `apply_distance_cull(gi, base_end)` —— 一行给任意物件套距离剔除
- `register_environment(env)` —— 后处理降级
- `is_cpu_bound()` / `get_timing_ms()` —— 诊断接口

### 2. `scripts/demo/regiment_battle.gd` —— 接入统一调度

- 删掉场景内硬编码的 `1600 / 3500` 阴影距离，改由管理器按档位 + 视距计算
- 新增 `_on_view_distance_changed` 响应，视距动态变化时自动跟随
- 修正信号连接顺序（先接线再应用，避免错过 `_ready` 期间的广播）

### 3. `scripts/demo/battle_effects_3d.gd` —— 粒子距离剔除

粒子池每次取用都刷新 `visibility_range_end`：

```
HIGH 档：烟尘 2600 米外不画
LOW  档：烟尘 1300 米外不画
```

远处的烟尘在屏幕上只剩几个像素，却仍要付透明混合的 fill rate 和 draw call 开销——收掉是纯赚。

---

## 五、验收结果

**验收脚本**：`iron_commander/tests/verify_distance_fidelity.gd`
**运行方式**：

```bash
Godot_v4.7.2-stable_win64_console.exe --headless \
  --path iron_commander \
  --script res://tests/verify_distance_fidelity.gd
```

> 注意：必须用 `_console.exe`。GUI 版 exe 是 Windows GUI 子系统程序，不写 stdout，外部拿不到任何输出。

**结果：`failures=0`，22 项检查全通过。**

| 检查项 | 期望 | 实测 |
|--------|------|------|
| LOW 视距 | 0.5 | 0.50 ✅ |
| LOW 渲染缩放 | 0.7 | 0.70 ✅ |
| LOW 网格 LOD 阈值 | > 1.0 | 6.0 ✅ |
| HIGH 视距 / 缩放 / LOD | 1.0 / 1.0 / 1.0 | 1.00 / 1.00 / 1.0 ✅ |
| `root.mesh_lod_threshold` 同步 | 6.0 | 6.0 ✅ |
| 剔除距离（同一物件） | HIGH 1000 / LOW 500 | 1000 / 500 ✅ |
| 硬切换模式关闭淡出 | 是 | 是 ✅ |
| LOW 太阳阴影 | 关闭 | 关闭 ✅ |
| MEDIUM 阴影距离 | 1200 | 1200 ✅ |
| HIGH 阴影距离 | 3500 | 3500 ✅ |
| 动态调度关闭后回到档位预算 | 0.5 | 0.50 ✅ |
| 主战场实例化 + 运行 6 帧 | 无崩溃 | 通过 ✅ |
| 运行中切档位 | 不报错 | 通过 ✅ |
| 粒子剔除距离 | HIGH 2600 / LOW 1300 | 2600 / 1300 ✅ |

---

## 六、实机验证方法（需要你在有显卡的机器上做）

headless 只能验逻辑，**GPU 收益必须实机看帧率**。步骤：

1. 启动游戏（`启动游戏.bat`），进主菜单 → 设置
2. 记录 HIGH 档位下的帧率
3. 切到 LOW 档位，观察帧率变化
4. 特别观察：**切到 LOW 后远处烟尘与阴影是否消失**

如果你想让我加一个实时的帧率/瓶颈诊断覆盖层（显示 FPS、CPU/GPU 瓶颈判定、当前视距），告诉我，我可以接在现有 HUD 上——这样你自己就能一眼看出瓶颈在哪一侧，不用猜。

---

## 七、还没做、但真正能到 60fps 的（需要你拍板）

按收益排序，这些是**玩法级**改动，我不能替你决定：

### 方案 A：模拟 LOD（推荐，收益最大）
远处/非战斗单位降频或休眠，只有**可视参战**单位跑全精度模拟。
- 预期：CPU 从 190ms → 40~60ms，配合渲染侧可望稳 60
- 代价：屏幕外部队的行为精度下降（RTS 里通常玩家无感）
- 依据：Supreme Commander 的 sim tick 本身就是 10Hz 级别，而不是 60Hz

### 方案 B：战略缩放图标化
拉远到战区视野时，单位从 3D 模型降级为 `Sprite3D` 图标（复用已有的 soldier_lod atlas 思路）。
- 预期：拉远视角 GPU 负载大幅下降，且**更符合 RTS 阅读习惯**（Supreme Commander / 最高指挥官系列都是这么做的）
- 代价：美术工作量（每个兵种要一张图标）

### 方案 C：砍默认单位规模
2532 → 800 左右。最粗暴，最有效，但直接改变游戏观感。

### 方案 D：多线程模拟
用 Godot 的 `WorkerThreadPool.add_group_task` 把单位数组分给多个工作线程。
- 注意：GDScript 数组跨线程**读写已有元素**安全，但 resize 需要 Mutex；**场景树只能在主线程改**
- 代价：并发 bug 风险高，调试成本大

**我的建议**：先做 A（改模拟频率，风险可控、收益最大），把 B 作为视觉升级同步推进，C 作为应急后备。

---

## 八、参考来源

- [Godot 官方 · Optimizing 3D performance](https://docs.godotengine.org/en/stable/tutorials/performance/optimizing_3d_performance.html) —— LOD / 遮挡剔除 / 自动实例化限制
- [Godot 官方 · Mesh level of detail (LOD)](https://docs.godotengine.org/en/stable/tutorials/3d/mesh_lod.html) —— `mesh_lod_threshold` 运行时调节
- [Godot 官方 · Visibility ranges (HLOD)](https://docs.godotengine.org/en/stable/tutorials/3d/visibility_ranges.html) —— impostor / Sprite3D 替换
- [Godot 官方 · WorkerThreadPool](https://docs.godotengine.org/en/stable/classes/class_workerthreadpool.html) —— `add_group_task` 批量并行
- [Supreme Commander 引擎分享（THQ / Gas Powered Games）](https://slidetodoc.com/thqgas-powered-games-supreme-commander-and-supreme-commander/) —— sim/render 解耦线程架构
- [GameSpot · Supreme Commander 硬件性能指南](http://gamespot.com/articles/supreme-commander-hardware-performance-guide/1100-6166198/) —— Fidelity 档位实测
- [Godot 3D Optimization Guide (2026)](https://www.strayspark.studio/blog/godot-3d-optimization-guide-2026) —— 阴影预算、clutter 剔除性价比
- [Mobile LOD Streaming in Godot 4](https://bitsoulhosting.com/marketplace/blog/mobile-lod-streaming-unity-urp-godot-4-gpu-optimization) —— **阴影 pass 仍用 LOD0** 这个坑
