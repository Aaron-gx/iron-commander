"""
铁血指挥官 — 写实军事单位渲染器

产出 12 种兵种 x 2 阵营的等距精灵图：
    步兵：步枪班 / 机枪组 / 迫击炮组 / 反坦克组 / 工兵班
    车辆：轻型坦克 / 中型坦克 / 重型坦克 / 装甲输送车 / 轮式侦察车 / 自行榴弹炮 / 补给车

朝向约定（与 unit.gd 的绘制方式一致）：
    引擎只按 cos(facing) 做水平翻转，所以每种单位只需渲染一个"朝向屏幕右方"的
    姿态。屏幕右方对应的世界方向是 (1, 1, 0)/√2，即把车头从 +X 绕 Z 轴转 +45°。

对齐约定：
    精灵图底部 = 单位原点（所在瓦片中心）下方 offset 像素处
    （步兵 offset=8，车辆 offset=14，见 unit.gd 的 dest_rect）。
    故 anchor_y = final_h - offset，由 setup_prop_camera 保证脚印中心落在原点。

在 Blender 内运行：
    blender --background --factory-startup --python gen_units.py
"""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import art_lib as A

import bpy

SS = 3
BUILD_DIR = os.path.join(A.BASE_DIR, "build", "units")
SUN = (50.0, 0.0, -35.0)

INF_W, INF_H, INF_OFF = 48, 56, 8      # 步兵精灵尺寸与基线偏移
VEH_W, VEH_H, VEH_OFF = 96, 84, 14     # 车辆精灵尺寸与基线偏移

# 单兵实际身高约 1.75 米（≈0.12 世界单位 ≈ 5 像素），按真实比例渲染在
# 64x32 的瓦片上完全无法辨识。RTS 惯例是对步兵适度夸张，这里统一放大到
# 约 23 像素高：既能看出兵种差异，又不会喧宾夺主压过车辆。
INF_SCALE = 2.6


# ------------------------------------------------------------------ 材质

def m_solid(name, color, rough=0.78, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    return m


def m_tex(name, key, uv=1.0, normal=1.6):
    return A.make_pbr(name, key, uv_scale=uv, normal_strength=normal)


# ------------------------------------------------------------------ 阵营配色
# 走"写实车体 + 醒目的识别标记"路线：既保留军事观感，又保证 RTS 里的敌我识别。

def srgb(r, g, b):
    """sRGB -> 线性。Blender 的 Base Color 是线性空间，直接填 sRGB 值会显著偏暗。"""
    def c(v):
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return (c(r), c(g), c(b))


def team_palette(team):
    """
    走"写实车体 + 醒目识别标识"路线：车体是符合实战的橄榄绿/土黄，
    靠高饱和的敌我识别标板区分阵营（真实部队同样会挂识别板），
    既保住军事观感，又满足 RTS 的即时识别需求。
    """
    if team == 0:
        return {
            "hull": srgb(0.30, 0.35, 0.29),
            "hull_dark": srgb(0.19, 0.23, 0.19),
            "panel": srgb(0.16, 0.44, 0.88),
            "uniform": srgb(0.28, 0.32, 0.27),
            "gear": srgb(0.20, 0.22, 0.19),
            "skin": srgb(0.52, 0.40, 0.32),
        }
    return {
        "hull": srgb(0.37, 0.31, 0.24),
        "hull_dark": srgb(0.24, 0.20, 0.15),
        "panel": srgb(0.86, 0.21, 0.14),
        "uniform": srgb(0.35, 0.29, 0.23),
        "gear": srgb(0.22, 0.19, 0.15),
        "skin": srgb(0.52, 0.40, 0.32),
    }


def build_mats(p, prefix=""):
    """每个 render 内部调用（reset_scene 会清空材质）"""
    return {
        "hull": m_tex(prefix + "Hull", "metal", uv=0.9, normal=1.4),
        "hull_tint": m_solid(prefix + "HullTint", p["hull"], rough=0.74, metal=0.0),
        "hull_dark": m_solid(prefix + "HullDark", p["hull_dark"], rough=0.82, metal=0.0),
        "panel": m_solid(prefix + "Panel", p["panel"], rough=0.55),
        "rubber": m_solid(prefix + "Rubber", srgb(0.13, 0.13, 0.14), rough=0.92),
        "steel": m_solid(prefix + "Steel", srgb(0.30, 0.31, 0.33), rough=0.45, metal=0.55),
        "glass": m_solid(prefix + "Glass", srgb(0.16, 0.20, 0.26), rough=0.22),
        "uniform": m_solid(prefix + "Uniform", p["uniform"], rough=0.90),
        "gear": m_solid(prefix + "Gear", p["gear"], rough=0.88),
        "skin": m_solid(prefix + "Skin", p["skin"], rough=0.72),
        "wood": m_tex(prefix + "Wood", "wood", uv=1.5),
    }


def apply_facing(obj, extra_yaw=0.0):
    """把模型从 +X 朝向转为"朝向屏幕右方"，并烘焙到几何上"""
    obj.rotation_euler = (0.0, 0.0, math.radians(45.0) + extra_yaw)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    return obj


# ------------------------------------------------------------------ 步兵

def make_soldier(mats, pose="stand", yaw=0.0, seed=0):
    """单兵：头盔 / 躯干 / 四肢 / 步枪，用简化比例在小尺寸下保持可读性"""
    rnd = random.Random(seed)
    parts = []
    u, g, sk = mats["uniform"], mats["gear"], mats["skin"]

    crouch = 1.0 if pose == "stand" else 0.62
    leg_h = 0.070 * crouch
    torso_h = 0.075

    # 双腿
    for sx in (-1, 1):
        parts.append(A.box("leg", size=(0.028, 0.026, leg_h),
                           loc=(0.0, sx * 0.016, leg_h * 0.5), bevel=0.005, mat=u))
    # 躯干 + 战术背心
    z0 = leg_h
    parts.append(A.box("torso", size=(0.042, 0.050, torso_h),
                       loc=(0, 0, z0 + torso_h * 0.5), bevel=0.008, mat=u))
    parts.append(A.box("vest", size=(0.046, 0.054, torso_h * 0.62),
                       loc=(0, 0, z0 + torso_h * 0.52), bevel=0.006, mat=g))
    # 头盔
    hz = z0 + torso_h + 0.020
    parts.append(A.sphere("helmet", radius=0.030, loc=(0, 0, hz), subdiv=2,
                          mat=g, squash=0.80))
    # 手臂 + 步枪（双手持枪前伸）
    parts.append(A.box("arm", size=(0.048, 0.022, 0.020),
                       loc=(0.024, -0.026, z0 + torso_h * 0.62), bevel=0.005, mat=u))
    parts.append(A.box("arm", size=(0.048, 0.022, 0.020),
                       loc=(0.030, 0.026, z0 + torso_h * 0.58), bevel=0.005, mat=u))
    gz = z0 + torso_h * 0.66
    parts.append(A.box("gun", size=(0.115, 0.010, 0.012), loc=(0.055, 0, gz), mat=g))
    parts.append(A.box("mag", size=(0.016, 0.014, 0.026), loc=(0.052, 0, gz - 0.018), mat=g))

    obj = A.join(parts, "Soldier")
    if yaw:
        obj.rotation_euler = (0, 0, yaw)
    return obj


def make_squad(kind, mats, seed=0):
    """一个班组：3~4 名士兵 + 武器组，合成一张精灵图"""
    rnd = random.Random(seed)
    parts = []

    if kind == "infantry_rifle":
        for i, (x, y, yaw) in enumerate(((-0.085, -0.055, 0.15),
                                         (0.010, 0.010, -0.10),
                                         (0.090, 0.070, 0.28))):
            parts.append(make_soldier(mats, "stand", yaw, seed=seed + i))
            parts[-1].location = (x, y, 0)

    elif kind == "infantry_mg":
        # 射手 + 副射手 + 架在三脚架上的通用机枪
        parts.append(make_soldier(mats, "crouch", 0.2, seed=seed))
        parts[-1].location = (-0.045, -0.045, 0)
        s = make_soldier(mats, "crouch", -0.3, seed=seed + 1)
        s.location = (0.055, 0.075, 0)
        parts.append(s)

    elif kind == "infantry_at":
        # 反坦克小组：一人肩扛火箭筒，一人装填
        s = make_soldier(mats, "stand", 0.0, seed=seed)
        s.location = (-0.03, -0.02, 0)
        parts.append(s)
        # 发射管
        parts.append(A.cyl("tube", radius=0.016, depth=0.145,
                           loc=(0.055, -0.02, 0.085), rot=(0, math.radians(90), 0),
                           verts=14, mat=mats["gear"]))
        parts.append(A.cyl("tube2", radius=0.020, depth=0.030,
                           loc=(0.020, -0.02, 0.085), rot=(0, math.radians(90), 0),
                           verts=14, mat=mats["gear"]))
        s2 = make_soldier(mats, "crouch", -0.4, seed=seed + 2)
        s2.location = (0.075, 0.085, 0)
        parts.append(s2)

    elif kind == "infantry_mortar":
        # 迫击炮组：炮管（仰角）+ 底座 + 弹药箱 + 两名炮手
        parts.append(A.cyl("tube", radius=0.014, depth=0.135,
                           loc=(0.0, 0.0, 0.075), rot=(math.radians(-68), 0, 0),
                           verts=14, mat=mats["gear"]))
        parts.append(A.cyl("base", radius=0.042, depth=0.016, loc=(0.012, 0, 0.008),
                           verts=18, mat=mats["steel"]))
        parts.append(A.cyl("bipod", radius=0.006, depth=0.055,
                           loc=(-0.020, -0.030, 0.028), rot=(math.radians(18), 0, 0),
                           verts=8, mat=mats["steel"]))
        parts.append(A.box("ammo", size=(0.060, 0.042, 0.030),
                           loc=(-0.085, 0.060, 0.015), bevel=0.004, mat=mats["gear"]))
        s = make_soldier(mats, "crouch", 0.5, seed=seed + 3)
        s.location = (0.070, 0.060, 0)
        parts.append(s)

    elif kind == "engineer":
        # 工兵班：背负器材 + 面前一段卷起的铁丝网
        for i, (x, y) in enumerate(((-0.075, -0.050), (0.020, 0.020), (0.095, 0.075))):
            s = make_soldier(mats, "crouch", rnd.uniform(-0.3, 0.3), seed=seed + i)
            s.location = (x, y, 0)
            parts.append(s)
        for i, (x, y) in enumerate(((-0.10, 0.055), (-0.02, 0.105))):
            parts.append(A.cyl("wire", radius=0.022, depth=0.020,
                               loc=(x, y, 0.012), rot=(0, math.radians(90), 0),
                               verts=12, mat=mats["steel"]))

    obj = A.join(parts, "Squad")
    obj.scale = (INF_SCALE, INF_SCALE, INF_SCALE)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return obj


# ------------------------------------------------------------------ 车辆通用件

def add_wheels(parts, mats, n, x0, x1, r, y, z=None):
    """一排负重轮"""
    if z is None:
        z = r
    for i in range(n):
        t = 0.0 if n == 1 else i / float(n - 1)
        x = x0 + (x1 - x0) * t
        parts.append(A.cyl("wheel", radius=r, depth=0.036,
                           loc=(x, y, z), rot=(0, math.radians(90), 0),
                           verts=18, bevel=0.004, mat=mats["rubber"]))


def add_tracks(parts, mats, length, width_y, height, x_off=0.0):
    """橡胶履带带体 + 上下缘负重轮，替换裸露的圆轮"""
    for sy in (-1, 1):
        parts.append(A.box("track", size=(length, width_y, height),
                           loc=(x_off, sy * 0.105, height * 0.5),
                           bevel=0.008, mat=mats["hull_dark"]))


def add_barrel(parts, mats, x0, z, length, radius=0.016, brake=True):
    """炮管 + 炮口制退器"""
    parts.append(A.cyl("barrel", radius=radius, depth=length,
                       loc=(x0 + length * 0.5, 0, z), rot=(0, math.radians(90), 0),
                       verts=16, mat=mats["steel"]))
    if brake:
        parts.append(A.cyl("brake", radius=radius * 1.55, depth=radius * 2.4,
                           loc=(x0 + length - radius * 1.4, 0, z),
                           rot=(0, math.radians(90), 0), verts=14, mat=mats["steel"]))


def add_team_panel(parts, mats, x, y, z, sx=0.105, sz=0.046):
    """敌我识别标板：贴在车体侧面，是 RTS 里区分阵营的关键"""
    for sy in (-1, 1):
        parts.append(A.box("panel", size=(sx, 0.006, sz),
                           loc=(x, y if sy > 0 else -y, z), mat=mats["panel"]))


# ------------------------------------------------------------------ 坦克 / 装甲车

TANK_SPECS = {
    "light_tank":  dict(L=0.62, W=0.28, hull_h=0.085, turret=(0.20, 0.20, 0.085),
                        gun=0.30, gun_r=0.012, wheels=5, wheel_r=0.038, heavy=False),
    "medium_tank": dict(L=0.76, W=0.32, hull_h=0.100, turret=(0.25, 0.24, 0.100),
                        gun=0.40, gun_r=0.015, wheels=6, wheel_r=0.045, heavy=False),
    "heavy_tank":  dict(L=0.88, W=0.38, hull_h=0.115, turret=(0.30, 0.28, 0.115),
                        gun=0.48, gun_r=0.018, wheels=7, wheel_r=0.050, heavy=True),
}


def make_tank(kind, mats):
    """主战坦克：车体 + 炮塔 + 炮管 + 履带负重轮 + 车长塔/机枪/储物箱"""
    s = TANK_SPECS[kind]
    L, W, hh = s["L"], s["W"], s["hull_h"]
    parts = []

    # 下车体（带前倾首上装甲）
    parts.append(A.box("lower", size=(L * 0.94, W, hh), loc=(0, 0, hh * 0.5 + 0.030),
                       bevel=0.008, mat=mats["hull_tint"]))
    # 首上装甲：斜面
    parts.append(A.box("glacis", size=(L * 0.26, W * 0.98, hh * 0.80),
                       loc=(L * 0.40, 0, hh * 0.62 + 0.030),
                       rot=(0, math.radians(-34), 0), bevel=0.006, mat=mats["hull_tint"]))
    # 车体上部/侧裙
    parts.append(A.box("upper", size=(L * 0.80, W * 1.04, hh * 0.55),
                       loc=(-L * 0.02, 0, hh * 0.95 + 0.030),
                       bevel=0.006, mat=mats["hull_tint"]))

    # 履带与负重轮
    add_tracks(parts, mats, L * 0.98, 0.085, 0.062, x_off=0.0)
    add_wheels(parts, mats, s["wheels"], -L * 0.36, L * 0.34, s["wheel_r"], 0.105)
    # 主动轮（前）与诱导轮（后）
    for x, r in ((L * 0.44, s["wheel_r"] * 1.15), (-L * 0.44, s["wheel_r"] * 0.95)):
        for sy in (-1, 1):
            parts.append(A.cyl("sprocket", radius=r, depth=0.034,
                               loc=(x, sy * 0.105, r), rot=(0, math.radians(90), 0),
                               verts=16, mat=mats["steel"]))

    # 炮塔
    tw, tl, th = s["turret"]
    tz = hh * 1.22 + 0.030
    parts.append(A.box("turret", size=(tl, tw, th), loc=(-tl * 0.08, 0, tz + th * 0.5),
                       bevel=0.012, mat=mats["hull_tint"]))
    # 炮盾
    parts.append(A.box("mantlet", size=(0.055, tw * 0.68, th * 0.72),
                       loc=(tl * 0.44, 0, tz + th * 0.46), bevel=0.006, mat=mats["hull_dark"]))
    add_barrel(parts, mats, tl * 0.50, tz + th * 0.46, s["gun"], s["gun_r"])

    # 车长塔 + 舱盖
    parts.append(A.cyl("cupola", radius=0.042, depth=0.030,
                       loc=(-tl * 0.30, tw * 0.22, tz + th + 0.014), verts=16,
                       bevel=0.004, mat=mats["hull_dark"]))
    parts.append(A.cyl("hatch", radius=0.030, depth=0.014,
                       loc=(-tl * 0.22, -tw * 0.24, tz + th + 0.006), verts=14,
                       mat=mats["hull_dark"]))
    # 高射机枪
    parts.append(A.cyl("mg", radius=0.007, depth=0.115,
                       loc=(-tl * 0.30, tw * 0.22, tz + th + 0.045),
                       rot=(0, math.radians(90), 0), verts=10, mat=mats["steel"]))
    # 车体储物箱 / 备用履带
    parts.append(A.box("stow", size=(0.10, W * 0.38, 0.036),
                       loc=(-L * 0.42, 0, hh * 1.14), bevel=0.004, mat=mats["hull_dark"]))
    # 天线
    parts.append(A.cyl("ant", radius=0.0035, depth=0.20,
                       loc=(-tl * 0.38, -tw * 0.30, tz + th + 0.10), verts=6,
                       mat=mats["steel"]))

    add_team_panel(parts, mats, -tl * 0.06, tw * 0.52, tz + th * 0.55)

    obj = A.join(parts, "Tank")
    return apply_facing(obj)


def make_apc(mats):
    """装甲人员输送车：箱型车体 + 倾斜首上 + 车顶机枪，无炮塔"""
    L, W, hh = 0.72, 0.32, 0.145
    parts = []
    parts.append(A.box("hull", size=(L, W, hh), loc=(0, 0, hh * 0.5 + 0.032),
                       bevel=0.010, mat=mats["hull_tint"]))
    parts.append(A.box("glacis", size=(L * 0.30, W * 0.96, hh * 0.72),
                       loc=(L * 0.38, 0, hh * 0.58 + 0.032),
                       rot=(0, math.radians(-38), 0), bevel=0.008, mat=mats["hull_tint"]))
    add_tracks(parts, mats, L * 0.96, 0.088, 0.060)
    add_wheels(parts, mats, 5, -L * 0.34, L * 0.32, 0.042, 0.105)
    # 车顶舱口 + 机枪护盾
    parts.append(A.box("roof", size=(0.16, 0.16, 0.020), loc=(0.02, 0.0, hh + 0.042),
                       bevel=0.004, mat=mats["hull_dark"]))
    parts.append(A.box("shield", size=(0.014, 0.072, 0.040), loc=(0.12, 0.03, hh + 0.070),
                       mat=mats["hull_dark"]))
    parts.append(A.cyl("mg", radius=0.007, depth=0.10, loc=(0.16, 0.03, hh + 0.078),
                       rot=(0, math.radians(90), 0), verts=10, mat=mats["steel"]))
    add_team_panel(parts, mats, -L * 0.12, W * 0.52, hh * 0.62)
    return apply_facing(A.join(parts, "APC"))


def make_recon(mats):
    """轮式侦察车：4 轮 + 小型炮塔"""
    L, W, hh = 0.60, 0.26, 0.105
    parts = []
    parts.append(A.box("hull", size=(L, W, hh), loc=(0, 0, hh * 0.5 + 0.048),
                       bevel=0.010, mat=mats["hull_tint"]))
    parts.append(A.box("glacis", size=(L * 0.34, W * 0.94, hh * 0.80),
                       loc=(L * 0.36, 0, hh * 0.62 + 0.048),
                       rot=(0, math.radians(-40), 0), bevel=0.006, mat=mats["hull_tint"]))
    for x in (L * 0.30, -L * 0.30):
        add_wheels(parts, mats, 1, x, x, 0.052, 0.105, z=0.052)
        add_wheels(parts, mats, 1, x, x, 0.052, -0.105, z=0.052)
    # 小炮塔
    tz = hh + 0.048
    parts.append(A.box("turret", size=(0.17, 0.17, 0.070), loc=(-0.02, 0, tz + 0.035),
                       bevel=0.010, mat=mats["hull_tint"]))
    add_barrel(parts, mats, 0.075, tz + 0.032, 0.24, 0.010)
    parts.append(A.cyl("ant", radius=0.0035, depth=0.18, loc=(-0.10, -0.06, tz + 0.12),
                       verts=6, mat=mats["steel"]))
    add_team_panel(parts, mats, -0.05, W * 0.53, tz + 0.030)
    return apply_facing(A.join(parts, "Recon"))


def make_howitzer(mats):
    """自行榴弹炮：履带底盘 + 敞开式战斗室 + 大仰角长身管"""
    L, W, hh = 0.74, 0.34, 0.140
    parts = []
    parts.append(A.box("hull", size=(L, W, hh), loc=(0, 0, hh * 0.5 + 0.032),
                       bevel=0.010, mat=mats["hull_tint"]))
    parts.append(A.box("glacis", size=(L * 0.30, W * 0.96, hh * 0.70),
                       loc=(L * 0.38, 0, hh * 0.58 + 0.032),
                       rot=(0, math.radians(-38), 0), bevel=0.008, mat=mats["hull_tint"]))
    add_tracks(parts, mats, L * 0.96, 0.092, 0.062)
    add_wheels(parts, mats, 6, -L * 0.34, L * 0.32, 0.043, 0.105)
    # 敞开式战斗室（三面装甲板，后部敞开）
    bz = hh + 0.032
    parts.append(A.box("wall_l", size=(L * 0.52, 0.016, 0.115), loc=(-0.06, W * 0.46, bz + 0.058),
                       mat=mats["hull_tint"]))
    parts.append(A.box("wall_r", size=(L * 0.52, 0.016, 0.115), loc=(-0.06, -W * 0.46, bz + 0.058),
                       mat=mats["hull_tint"]))
    parts.append(A.box("wall_f", size=(0.016, W * 0.92, 0.115), loc=(L * 0.20, 0, bz + 0.058),
                       mat=mats["hull_tint"]))
    # 大仰角身管
    parts.append(A.cyl("barrel", radius=0.020, depth=0.44,
                       loc=(0.18, 0, bz + 0.150), rot=(0, math.radians(66), 0),
                       verts=16, mat=mats["steel"]))
    parts.append(A.cyl("brake", radius=0.030, depth=0.05,
                       loc=(0.36, 0, bz + 0.230), rot=(0, math.radians(66), 0),
                       verts=14, mat=mats["steel"]))
    parts.append(A.box("breech", size=(0.09, 0.10, 0.08), loc=(0.05, 0, bz + 0.080),
                       bevel=0.006, mat=mats["hull_dark"]))
    add_team_panel(parts, mats, -0.20, W * 0.53, bz + 0.060)
    return apply_facing(A.join(parts, "Howitzer"))


def make_truck(mats):
    """补给车：驾驶室 + 帆布篷货厢 + 6 轮"""
    L, W = 0.70, 0.26
    parts = []
    parts.append(A.box("chassis", size=(L, W * 0.86, 0.030), loc=(0, 0, 0.070), mat=mats["hull_dark"]))
    # 驾驶室
    parts.append(A.box("cab", size=(0.20, W, 0.115), loc=(L * 0.36, 0, 0.143),
                       bevel=0.010, mat=mats["hull_tint"]))
    parts.append(A.box("windshield", size=(0.020, W * 0.80, 0.048), loc=(L * 0.455, 0, 0.168),
                       rot=(0, math.radians(-12), 0), mat=mats["glass"]))
    # 货厢帆布篷
    parts.append(A.box("bed", size=(L * 0.54, W * 1.02, 0.088), loc=(-L * 0.15, 0, 0.130),
                       bevel=0.006, mat=mats["uniform"]))
    for i in range(4):
        x = -L * 0.36 + i * (L * 0.54 / 3.0)
        parts.append(A.box("rib", size=(0.014, W * 1.04, 0.092), loc=(x, 0, 0.131),
                           mat=mats["gear"]))
    for x in (L * 0.34, -L * 0.14, -L * 0.34):
        add_wheels(parts, mats, 1, x, x, 0.056, 0.105, z=0.056)
        add_wheels(parts, mats, 1, x, x, 0.056, -0.105, z=0.056)
    add_team_panel(parts, mats, -L * 0.15, W * 0.52, 0.095)
    return apply_facing(A.join(parts, "Truck"))


# ------------------------------------------------------------------ 渲染

def render(name, final_w, final_h, offset, builder, hdri=0.50, sun=3.3, samples=64):
    anchor_y = final_h - offset
    A.reset_scene()
    A.setup_world_hdri(strength=hdri)
    A.setup_sun(rotation_deg=SUN, energy=sun)
    A.setup_prop_camera(final_w, final_h, anchor_y, ss=SS)
    A.setup_render(final_w * SS, final_h * SS, samples=samples, transparent=True,
                   film_exposure=-0.30)
    builder()
    return A.render_to(os.path.join(BUILD_DIR, name + ".png"))


INFANTRY = ["infantry_rifle", "infantry_mg", "infantry_at", "infantry_mortar", "engineer"]
VEHICLES = ["light_tank", "medium_tank", "heavy_tank", "apc", "recon_car",
            "howitzer", "supply_truck"]
TEAM_SUFFIX = ["_blue", "_red"]


def build_vehicle(kind, mats):
    if kind in TANK_SPECS:
        return make_tank(kind, mats)
    if kind == "apc":
        return make_apc(mats)
    if kind == "recon_car":
        return make_recon(mats)
    if kind == "howitzer":
        return make_howitzer(mats)
    if kind == "supply_truck":
        return make_truck(mats)
    raise ValueError(kind)


def main():
    os.makedirs(BUILD_DIR, exist_ok=True)
    jobs = []
    for team in (0, 1):
        for k in INFANTRY:
            jobs.append((k + TEAM_SUFFIX[team], INF_W, INF_H, INF_OFF, k, team, "inf"))
        for k in VEHICLES:
            jobs.append((k + TEAM_SUFFIX[team], VEH_W, VEH_H, VEH_OFF, k, team, "veh"))

    ok = 0
    for name, w, h, off, kind, team, cls in jobs:
        p = team_palette(team)
        try:
            if cls == "inf":
                render(name, w, h, off,
                       lambda p=p, kind=kind, team=team: make_squad(
                           kind, build_mats(p, "T%d" % team), seed=team * 13 + 5))
            else:
                render(name, w, h, off,
                       lambda p=p, kind=kind, team=team: build_vehicle(
                           kind, build_mats(p, "T%d" % team)))
            ok += 1
            print("[UNIT] %s" % name)
        except Exception as e:
            print("[FAIL] %s: %s" % (name, e))

    print("\n[UNITS] 完成 %d/%d -> %s" % (ok, len(jobs), BUILD_DIR))


if __name__ == "__main__":
    main()
