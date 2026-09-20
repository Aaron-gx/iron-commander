"""
铁血指挥官 — 场景道具与工事渲染器（写实版）

产出被履带碾过的战场应有的立体物体：松林、灌木、巨石、仙人掌、
城镇楼房、废墟、沙袋工事、战壕、反坦克地雷。

绘制约定（由 battle_map.gd 遵循）：
    精灵图底部 32 像素 = 该物体占据地块的菱形脚印。
    因此以 pos - Vector2(w/2.0, h - 16.0) 绘制时，脚印恰好落在瓦片上。

在 Blender 内运行：
    blender --background --factory-startup --python gen_props.py
"""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import art_lib as A

import bpy

SS = 3
BUILD_DIR = os.path.join(A.BASE_DIR, "build", "props")

SUN = (50.0, 0.0, -35.0)  # 与地形一致的日照方向


# ------------------------------------------------------------------ 材质

def mat_foliage(name, color, rough=0.85):
    """针叶/灌木：高粗糙度、无金属感，避免塑料反光"""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = 0.0
    return m


def mat_solid(name, color, rough=0.75, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    return m


def mat_tex(name, key, uv=1.0, normal=1.6):
    return A.make_pbr(name, key, uv_scale=uv, normal_strength=normal)


# ------------------------------------------------------------------ 自然物

def make_conifer(mat_trunk, mat_needle, height=1.55, seed=3):
    """针叶松：树干 + 多层锥形树冠，交错旋转以打破机械感"""
    rnd = random.Random(seed)
    parts = []
    th = height * 0.30
    parts.append(A.cyl("trunk", radius=height * 0.032, depth=th,
                       loc=(0, 0, th * 0.5), verts=12, mat=mat_trunk))

    layers = 4
    for i in range(layers):
        t = i / float(layers)
        r = height * (0.235 - 0.135 * t)
        h = height * (0.30 - 0.03 * t)
        z = th * 0.55 + t * height * 0.52 + h * 0.5
        bpy.ops.mesh.primitive_cone_add(vertices=13, radius1=r, radius2=r * 0.10, depth=h,
                                        location=(0, 0, z))
        c = bpy.context.object
        c.name = "cone%d" % i
        c.rotation_euler = (0, 0, rnd.uniform(0, math.tau))
        for p in c.data.polygons:
            p.use_smooth = True
        c.data.materials.append(mat_needle)
        parts.append(c)

    obj = A.join(parts, "Conifer")
    for v in obj.data.vertices:  # 轻微倾斜，避免整片森林每棵都笔直
        v.co.x += v.co.z * rnd.uniform(-0.035, 0.035)
        v.co.y += v.co.z * rnd.uniform(-0.035, 0.035)
    obj.data.update()
    return obj


def make_shrub(mat, seed=4):
    """灌木：几团压扁的球，颜色略深"""
    rnd = random.Random(seed)
    parts = []
    for i in range(4):
        ang = rnd.uniform(0, math.tau)
        d = rnd.uniform(0.0, 0.100)
        r = rnd.uniform(0.100, 0.150)
        parts.append(A.sphere("b%d" % i, radius=r,
                              loc=(math.cos(ang) * d, math.sin(ang) * d, r * 0.72),
                              subdiv=2, mat=mat, squash=0.78))
    return A.join(parts, "Shrub")


def make_rock_cluster(mat, seed=6, radius=0.19):
    """巨石堆：主石 + 若干小石，半埋入地面"""
    rnd = random.Random(seed)
    parts = [A.rock("main", radius=radius, loc=(0, 0, radius * 0.42), seed=seed, mat=mat, squash=0.62)]
    for i in range(3):
        ang = rnd.uniform(0, math.tau)
        d = rnd.uniform(0.13, 0.22)
        r = rnd.uniform(0.055, 0.10)
        parts.append(A.rock("s%d" % i, radius=r,
                            loc=(math.cos(ang) * d, math.sin(ang) * d, r * 0.40),
                            seed=seed * 17 + i, mat=mat, squash=0.58))
    return A.join(parts, "Rocks")


def make_cactus(mat, seed=8):
    """萨瓜罗仙人掌：主干 + 两条上弯侧臂"""
    parts = [A.cyl("t0", radius=0.062, depth=0.62, loc=(0, 0, 0.31), verts=14, mat=mat)]
    for i, (sx, sz) in enumerate(((1, 0.34), (-1, 0.46))):
        parts.append(A.cyl("armv%d" % i, radius=0.042, depth=0.20,
                           loc=(sx * 0.105, 0, sz), verts=12, mat=mat))
        parts.append(A.cyl("armh%d" % i, radius=0.042, depth=0.19,
                           loc=(sx * 0.105, 0, sz + 0.10), verts=12,
                           rot=(0, math.radians(90), 0), mat=mat))
    return A.join(parts, "Cactus")


# ------------------------------------------------------------------ 建筑

def make_building(mat_wall, mat_roof, mat_glass, seed=12, floors=2):
    """城镇楼房：墙体 + 女儿墙屋顶 + 内凹窗洞 + 破损痕迹"""
    rnd = random.Random(seed)
    W = 0.62
    H = 0.30 * floors
    parts = []
    parts.append(A.box("body", size=(W, W * 0.78, H), loc=(0, 0, H * 0.5),
                       bevel=0.006, mat=mat_wall))
    # 屋顶板 + 女儿墙
    parts.append(A.box("slab", size=(W * 1.04, W * 0.82, 0.022), loc=(0, 0, H + 0.011),
                       bevel=0.004, mat=mat_roof))
    for (dx, dy, sx, sy) in ((0, W * 0.41, W * 1.04, 0.035), (0, -W * 0.41, W * 1.04, 0.035),
                             (W * 0.52, 0, 0.035, W * 0.82), (-W * 0.52, 0, 0.035, W * 0.82)):
        parts.append(A.box("par", size=(sx, sy, 0.05), loc=(dx, dy, H + 0.036), bevel=0.004,
                           mat=mat_roof))
    # 窗洞（内凹深色玻璃）
    for f in range(floors):
        z = H * (f + 0.5) / floors
        for i in range(-1, 2):
            parts.append(A.box("win", size=(0.115, 0.03, 0.105),
                               loc=(i * 0.185, W * 0.39, z), mat=mat_glass))
            parts.append(A.box("win", size=(0.03, 0.115, 0.105),
                               loc=(W * 0.50, i * 0.155, z), mat=mat_glass))
    # 弹痕：削掉一角并堆碎石
    parts.append(A.box("chip", size=(0.16, 0.14, 0.10),
                       loc=(W * 0.30, W * 0.28, H * 0.97),
                       rot=(0, math.radians(28), math.radians(14)), mat=mat_roof))
    return A.join(parts, "Building")


def make_ruin(mat_wall, mat_roof, mat_rubble, seed=14):
    """废墟：残破外墙（高低不一）+ 露出的楼板 + 瓦砾堆"""
    rnd = random.Random(seed)
    W = 0.62
    parts = []
    parts.append(A.box("floor", size=(W, W * 0.78, 0.035), loc=(0, 0, 0.018),
                       bevel=0.005, mat=mat_rubble))
    # 三段不同高度的残墙
    for i, (sx, sy, h, dx, dy) in enumerate((
        (W, 0.06, 0.20, 0, W * 0.38),
        (0.06, W * 0.78, 0.13, -W * 0.50, 0),
        (W * 0.60, 0.06, 0.075, W * 0.12, -W * 0.38),
    )):
        parts.append(A.box("w%d" % i, size=(sx, sy, h), loc=(dx, dy, 0.035 + h * 0.5),
                           bevel=0.005, mat=mat_wall))
    # 折断的楼板残块
    parts.append(A.box("slab", size=(0.26, 0.20, 0.028), loc=(-0.06, 0.05, 0.055),
                       rot=(math.radians(9), math.radians(-11), 0), mat=mat_roof))
    # 瓦砾
    for i in range(9):
        ang = rnd.uniform(0, math.tau)
        d = rnd.uniform(0.03, 0.26)
        r = rnd.uniform(0.028, 0.062)
        parts.append(A.rock("r%d" % i, radius=r,
                            loc=(math.cos(ang) * d, math.sin(ang) * d, r * 0.5),
                            seed=seed * 23 + i, mat=mat_rubble, squash=0.55))
    return A.join(parts, "Ruin")


# ------------------------------------------------------------------ 工事

def sandbag_row(mat, seed=21, rows=2, n_base=5, y=0.0, z0=0.0):
    """一排交错堆叠的沙袋（返回零件列表，便于并入其它建筑）"""
    rnd = random.Random(seed)
    out = []
    bag_len, bag_w, bag_h = 0.115, 0.070, 0.052
    for row in range(rows):
        n = max(2, n_base - row)
        z = z0 + bag_h * (row + 0.5)
        for i in range(n):
            x = (i - (n - 1) * 0.5) * bag_len * 0.96
            b = A.sphere("bag%d_%d" % (row, i), radius=1.0,
                         loc=(x, y + rnd.uniform(-0.012, 0.012), z), subdiv=2, mat=mat)
            b.scale = (bag_len * 0.55, bag_w * 0.62, bag_h * 0.52)
            b.rotation_euler = (0, 0, rnd.uniform(-0.18, 0.18))
            out.append(b)
    return out


def make_sandbags(mat, mat_post, seed=21, rows=2):
    """沙袋胸墙：交错堆叠的圆角沙袋"""
    return A.join(sandbag_row(mat, seed=seed, rows=rows), "Sandbags")


def make_trench(mat_earth, mat_bag, mat_wood, seed=23):
    """战壕：下凹的壕沟 + 翻起的土沿 + 前沿沙袋胸墙 + 木制壕底"""
    parts = []
    parts.append(A.box("cut", size=(0.78, 0.30, 0.10), loc=(0, 0, -0.045),
                       bevel=0.004, mat=mat_earth))
    parts.append(A.box("floor", size=(0.78, 0.24, 0.02), loc=(0, 0, -0.088), mat=mat_wood))
    # 两侧翻起的土沿
    for sy in (0.20, -0.20):
        parts.append(A.box("lip", size=(0.82, 0.14, 0.055), loc=(0, sy, 0.012),
                           bevel=0.012, mat=mat_earth))
    # 前沿沙袋胸墙（位于土沿之上，体现"挖出的土堆成胸墙"）
    parts.extend(sandbag_row(mat_bag, seed=seed, rows=2, n_base=5, y=0.20, z0=0.035))
    return A.join(parts, "Trench")


def make_minefield(mat_body, mat_metal, seed=25):
    """反坦克地雷：露出地表一半的圆盘雷体，散布数枚"""
    rnd = random.Random(seed)
    parts = []
    for i in range(4):
        ang = rnd.uniform(0, math.tau)
        d = rnd.uniform(0.04, 0.22)
        x, y = math.cos(ang) * d, math.sin(ang) * d
        parts.append(A.cyl("mine%d" % i, radius=0.105, depth=0.036,
                           loc=(x, y, 0.012), verts=20, bevel=0.004, mat=mat_body))
        parts.append(A.cyl("plate%d" % i, radius=0.044, depth=0.016,
                           loc=(x, y, 0.030), verts=16, bevel=0.003, mat=mat_metal))
    # 翻动的土
    for i in range(5):
        ang = rnd.uniform(0, math.tau)
        d = rnd.uniform(0.08, 0.24)
        r = rnd.uniform(0.02, 0.042)
        parts.append(A.rock("c%d" % i, radius=r,
                            loc=(math.cos(ang) * d, math.sin(ang) * d, r * 0.35),
                            seed=seed * 7 + i, mat=mat_body, squash=0.5))
    return A.join(parts, "Minefield")


# ------------------------------------------------------------------ 渲染

def render(name, final_w, final_h, builder, hdri=0.50, sun_energy=3.3, samples=64,
           anchor_y=None):
    """
    渲染一个道具到 build/props/。
    anchor_y 默认为 final_h - 16，即基座菱形贴住精灵图底部。
    """
    if anchor_y is None:
        anchor_y = final_h - 16
    A.reset_scene()
    A.setup_world_hdri(strength=hdri)
    A.setup_sun(rotation_deg=SUN, energy=sun_energy)
    A.setup_prop_camera(final_w, final_h, anchor_y, ss=SS)
    A.setup_render(final_w * SS, final_h * SS, samples=samples, transparent=True,
                   film_exposure=-0.30)
    builder()
    return A.render_to(os.path.join(BUILD_DIR, name + ".png"))


def main():
    os.makedirs(BUILD_DIR, exist_ok=True)

    # 注意：render() 会先 reset_scene() 清空整个场景（含所有材质），
    # 因此每种道具的材质必须在各自的 builder 内部创建，不能在 main 里预先建好。
    def build_tree():
        return make_conifer(mat_solid("Trunk", (0.115, 0.082, 0.055), rough=0.92),
                            mat_foliage("Needles", (0.052, 0.115, 0.052)),
                            height=1.55, seed=3)

    def build_tree2():
        return make_conifer(mat_solid("Trunk", (0.115, 0.082, 0.055), rough=0.92),
                            mat_foliage("NeedlesDark", (0.040, 0.092, 0.044)),
                            height=1.28, seed=9)

    def build_shrub():
        return make_shrub(mat_foliage("Leaf", (0.128, 0.180, 0.070)), seed=4)

    def build_rock():
        return make_rock_cluster(mat_tex("RockMat", "pebbles", uv=1.2), seed=6)

    def build_cactus():
        return make_cactus(mat_foliage("Cactus", (0.115, 0.185, 0.090), rough=0.70))

    def build_block():
        return make_building(mat_tex("WallConcrete", "concrete", uv=1.1),
                             mat_tex("RoofConc", "cracked_concrete", uv=1.2),
                             mat_solid("Glass", (0.035, 0.045, 0.055), rough=0.28),
                             seed=12, floors=2)

    def build_block_brick():
        return make_building(mat_tex("BrickM", "brick", uv=1.3),
                             mat_tex("RoofConc", "cracked_concrete", uv=1.2),
                             mat_solid("Glass", (0.035, 0.045, 0.055), rough=0.28),
                             seed=18, floors=2)

    def build_ruin():
        return make_ruin(mat_tex("WallConcrete", "concrete", uv=1.1),
                         mat_tex("RoofConc", "cracked_concrete", uv=1.2),
                         mat_tex("RubbleM", "rubble", uv=1.2), seed=14)

    def build_sandbag():
        return make_sandbags(mat_solid("Sandbag", (0.205, 0.176, 0.118), rough=0.90),
                             mat_tex("WoodM", "wood", uv=1.6), seed=21, rows=2)

    def build_trench():
        return make_trench(mat_tex("Earth", "plain", uv=2.0),
                           mat_solid("Sandbag", (0.205, 0.176, 0.118), rough=0.90),
                           mat_tex("WoodM", "wood", uv=1.6), seed=23)

    def build_mine():
        return make_minefield(mat_solid("MineBody", (0.135, 0.128, 0.105), rough=0.72),
                              mat_solid("MinePlate", (0.185, 0.175, 0.160), rough=0.45,
                                        metal=0.55), seed=25)

    specs = [
        ("prop_tree", 64, 112, build_tree),
        ("prop_tree2", 64, 96, build_tree2),
        ("prop_shrub", 48, 44, build_shrub),
        ("prop_rock", 64, 56, build_rock),
        ("prop_cactus", 48, 72, build_cactus),
        ("wall_block", 64, 112, build_block),
        ("wall_block_brick", 64, 96, build_block_brick),
        ("wall_ruin", 64, 80, build_ruin),
        ("fort_sandbag", 64, 48, build_sandbag),
        ("fort_trench", 64, 52, build_trench),
        ("fort_mine", 64, 40, build_mine),
    ]

    made = []
    for name, w, h, builder in specs:
        try:
            made.append(render(name, w, h, builder))
        except Exception as e:
            print("[FAIL] %s: %s" % (name, e))

    print("[PROPS] 完成 %d/%d 张 -> %s" % (len(made), len(specs), BUILD_DIR))
    for p in made:
        print("   ", os.path.basename(p))


if __name__ == "__main__":
    main()
