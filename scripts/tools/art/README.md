# 写实美术渲染管线

把《铁血指挥官》的美术资源从手绘色块/萌系贴图升级为**写实风格**的
预渲染等距精灵图。全部素材在本地用 Blender 渲染，贴图与天空来自
Poly Haven 的 CC0（公共领域）素材库，可自由用于商业项目。

## 一、为什么是「预渲染 2D 精灵」而不是真 3D

游戏引擎（`iso_renderer.gd` / `battle_map.gd` / `unit.gd`）是一套成熟的
2D 等距渲染系统，约 13,000 行 GDScript 的逻辑（寻路、迷雾、士气、战役层）
都建立在这套坐标体系上。改成真 3D 等于重写整个战斗层。

因此这里采用 **Blender 渲染 → 精灵图** 的方案：用 3D 建模拿到写实的
光照、材质、阴影，再以 2D 精灵的形式落回现有引擎，**零引擎改造**即可获得
写实观感。参考图那种"电影感"本身也是渲染出来的静态画面，这条路线可以做到很接近。

## 二、坐标契约（改素材前必读）

引擎的等距投影（`iso_renderer.gd`）：

```
screen_x = ORIGIN_X + (gx - gy) * 32
screen_y = ORIGIN_Y + (gx + gy) * 16
```

即 **64x32 像素的 2:1 菱形瓦片**。Blender 侧的等价配置是：

- 正交相机，旋转 `(60°, 0°, 45°)`（见 `art_lib.CAM_ROT`）
- 每世界单位 = `64/√2 ≈ 45.2548` 像素（见 `art_lib.PX_PER_UNIT`）
- 世界坐标与网格坐标的关系：`world_x = gx`，`world_y = -gy`

`setup_iso_camera()` 用 `sensor_fit = HORIZONTAL` 固定 ortho_scale 为水平跨度，
否则竖版精灵（如 64x112 的楼房）会被 Blender 按高度解释，比例会悄悄跑偏。

### 精灵图对齐约定

| 类型 | 尺寸 | 对齐方式 |
|------|------|----------|
| 地形瓦片 | 64x32 | 菱形铺满整帧，四角顶点落在四边中点 |
| 道具/建筑/工事 | 任意 WxH | **底部 32 像素 = 占地菱形**，内容向上生长 |
| 单位（步兵） | 48x56 | 脚底基准线在图片底部往上 8 像素 |
| 单位（车辆） | 96x84 | 脚底基准线在图片底部往上 14 像素 |

道具用 `setup_prop_camera(w, h, anchor_y)` 把瓦片中心投影到
`(w/2, anchor_y)`；绘制时用 `pos - Vector2(w/2.0, h - 16.0)` 即可精确落格。
单位的 8/14 像素偏移来自 `unit.gd` 的 `dest_rect`，改动素材尺寸时不要动这个值。

引擎只按 `cos(facing)` 做水平翻转，所以**每种单位只需渲染一个"朝向屏幕右方"的姿态**。
屏幕右方对应的世界方向是 `(1, 1, 0)/√2`，即把车头从 +X 绕 Z 轴转 +45°
（见 `gen_units.apply_facing`）。

## 三、目录结构

```
scripts/tools/art/
  art_lib.py        渲染底座：相机/光照/材质/几何辅助
  fetch_assets.py   下载 CC0 贴图与 HDRI（Poly Haven）
  gen_terrain.py    地形瓦片（8 种地形 + 弹坑 + 水面）
  gen_props.py      自然物 / 建筑 / 废墟 / 三种工事
  gen_units.py      12 兵种 x 2 阵营 = 24 张单位精灵
  assemble.py       降采样装配 + 生成对照图

assets/source/materials/<slug>/   CC0 PBR 贴图（diff / nor_gl / rough）
assets/source/hdri/               天空 HDRI，提供环境光与反射
build/                            Blender 超采样原图与预览对照图（中间产物）
```

## 四、运行方式

```bash
cd iron_commander

# 1) 首次：拉取 CC0 素材（约 30MB）
python scripts/tools/art/fetch_assets.py

# 2) 渲染（三选一，或全部）
"/e/Software/blender/blender.exe" --background --factory-startup --python scripts/tools/art/gen_terrain.py
"/e/Software/blender/blender.exe" --background --factory-startup --python scripts/tools/art/gen_props.py
"/e/Software/blender/blender.exe" --background --factory-startup --python scripts/tools/art/gen_units.py

# 3) 降采样装配进 assets/sprites/，并生成对照图
python scripts/tools/art/assemble.py all
```

对照图输出在 `build/preview_terrain.png`、`preview_props.png`、`preview_units.png`，
是 3~5 倍放大的检查用图，改完素材先看它再进游戏。

## 五、几个容易踩的坑

- **材质目录用 Poly Haven 的 slug**（`brown_mud_dry`），不是游戏里的地形名
  （`plain`）。映射表在 `art_lib.MATERIAL_SLUGS`。对不上会静默退化成灰模。
- **`reset_scene()` 会清空所有材质**，所以每种资源的材质必须在各自的
  builder 闭包内部创建，不能在 `main()` 里预先建好再传进去。
- **地面平面必须恰好 1x1 世界单位**。用 2x2 会填满矩形边角，
  渲染出的是方块而不是菱形。
- **降采样必须走预乘 alpha**（`assemble.downsample`）。直接缩放 straight alpha
  的 PNG 会在菱形边缘产生黑边/白边光晕。
- **微起伏用 Blender 的 Clouds 噪声位移**，不要手写正弦叠加：
  `sin(x+y)` / `cos(x-y)` 这类项会沿对角成脊，在等距投影下暴露成明显的"X"形花纹。
- **64x32 分辨率下贴图细节有限**：每瓦片的贴图重复次数要偏小（1~3 次），
  重复太多次会被降采样抹成一片糊。
- 色彩管理用 `Standard` 而非 AgX/Filmic —— 后者影调更电影化，
  但会把小尺寸精灵压成灰雾。

## 六、授权

- 贴图与 HDRI：**Poly Haven，CC0**，可商用，无需署名。
- 模型与渲染：本仓库脚本程序化生成，归项目所有。
