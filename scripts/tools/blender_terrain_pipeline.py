"""
《铁血指挥官》Blender 3D Q版明快地表与自然生态环境自动化建模与 2.5D 等距渲染流水线
包含：
1. prop_tree.png (48x56 胖嘟嘟分层抹茶冰淇淋球圆润松木，Q萌高级战争风格)
2. prop_cactus.png (48x56 短胖圆润卡通荒漠仙人掌)
3. prop_shrub.png (48x56 圆球簇生多肉鲜绿低矮灌木)
4. tile_grass.png (64x32 明快鲜嫩草甸绿 2:1 菱形地表瓦片，阳光手办质感)
5. tile_sand_base.png (64x32 明亮暖沙丘波纹地表)
6. tile_sand_pebbles.png (64x32 散落圆润鹅卵石沙地)
7. tile_sand_grass.png (64x32 萌趣嫩草簇沙地)
8. tile_road.png (64x32 拿铁土色卡通履带车辙军用土路)
9. tile_crater.png (64x32 圆润战术深褐弹坑)
"""

import bpy
import math
import os
import mathutils

BASE_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
GROUND_DIR = os.path.join(BASE_DIR, "assets", "sprites", "tiles", "ground")
NATURE_DIR = os.path.join(BASE_DIR, "assets", "sprites", "tiles", "nature")
MODELS_DIR = os.path.join(BASE_DIR, "assets", "models")

for d in [GROUND_DIR, NATURE_DIR, MODELS_DIR]:
    os.makedirs(d, exist_ok=True)

def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for mesh in list(bpy.data.meshes):
        bpy.data.meshes.remove(mesh, do_unlink=True)
    for mat in list(bpy.data.materials):
        bpy.data.materials.remove(mat, do_unlink=True)

def setup_render_engine(res_w, res_h):
    scene = bpy.context.scene
    scene.render.engine = 'BLENDER_EEVEE'
    scene.render.resolution_x = res_w
    scene.render.resolution_y = res_h
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = 'PNG'
    scene.render.image_settings.color_mode = 'RGBA'
    scene.render.image_settings.color_depth = '8'

def setup_lighting():
    # 明亮暖阳光 (Q 版手办顶光)
    key_data = bpy.data.lights.new(name="SunKey", type='SUN')
    key_data.energy = 4.4
    key_data.color = (1.0, 0.98, 0.92)
    key_obj = bpy.data.objects.new(name="SunKey", object_data=key_data)
    bpy.context.collection.objects.link(key_obj)
    key_obj.rotation_euler = (math.radians(52), math.radians(20), math.radians(40))

    # 冷白天光反光
    fill_data = bpy.data.lights.new(name="SunFill", type='SUN')
    fill_data.energy = 2.0
    fill_data.color = (0.82, 0.92, 1.0)
    fill_obj = bpy.data.objects.new(name="SunFill", object_data=fill_data)
    bpy.context.collection.objects.link(fill_obj)
    fill_obj.rotation_euler = (math.radians(35), math.radians(-30), math.radians(-130))

    # 柔和轮廓光
    rim_data = bpy.data.lights.new(name="SunRim", type='SUN')
    rim_data.energy = 2.4
    rim_data.color = (1.0, 0.98, 0.90)
    rim_obj = bpy.data.objects.new(name="SunRim", object_data=rim_data)
    bpy.context.collection.objects.link(rim_obj)
    rim_obj.rotation_euler = (math.radians(65), math.radians(0), math.radians(-160))

def setup_iso_camera(ortho_scale=2.0, offset_y=0.0):
    cam_data = bpy.data.cameras.new(name="IsoCamera")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = ortho_scale
    cam_obj = bpy.data.objects.new(name="IsoCamera", object_data=cam_data)
    bpy.context.collection.objects.link(cam_obj)
    bpy.context.scene.camera = cam_obj

    # 经典 2.5D 正交等距：仰角 30°，水平角 -45°
    dist = 10.0
    elev = math.radians(30)
    azim = math.radians(-45)
    
    x = dist * math.cos(elev) * math.sin(azim)
    y = -dist * math.cos(elev) * math.cos(azim)
    z = dist * math.sin(elev) + offset_y
    
    cam_obj.location = (x, y, z)
    cam_obj.rotation_euler = (math.radians(60), 0, math.radians(-45))
    return cam_obj

def create_mat(name, color, roughness=0.65, metallic=0.0):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs['Base Color'].default_value = color
        bsdf.inputs['Roughness'].default_value = roughness
        bsdf.inputs['Metallic'].default_value = metallic
    return mat

def create_box(name, size, loc, rot=(0,0,0), mat=None):
    mesh = bpy.data.meshes.new(name)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    sx, sy, sz = size[0]*0.5, size[1]*0.5, size[2]*0.5
    verts = [
        (-sx, -sy, -sz), (sx, -sy, -sz), (sx, sy, -sz), (-sx, sy, -sz),
        (-sx, -sy,  sz), (sx, -sy,  sz), (sx, sy,  sz), (-sx, sy,  sz),
    ]
    faces = [
        (0,1,2,3), (4,5,6,7), (0,1,5,4),
        (2,3,7,6), (0,4,7,3), (1,2,6,5)
    ]
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj.location = loc
    obj.rotation_euler = rot
    if mat:
        obj.data.materials.append(mat)
    return obj

def create_cylinder_mesh(name, r, h, segs=12, loc=(0,0,0), rot=(0,0,0), mat=None):
    mesh = bpy.data.meshes.new(name)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    verts = []
    faces = []
    # 底面圈
    for i in range(segs):
        ang = 2 * math.pi * i / segs
        verts.append((r * math.cos(ang), r * math.sin(ang), -h * 0.5))
    # 顶面圈
    for i in range(segs):
        ang = 2 * math.pi * i / segs
        verts.append((r * math.cos(ang), r * math.sin(ang), h * 0.5))
    # 底面中心与顶面中心
    verts.append((0, 0, -h * 0.5))
    verts.append((0, 0, h * 0.5))
    idx_bot = 2 * segs
    idx_top = 2 * segs + 1

    for i in range(segs):
        ni = (i + 1) % segs
        # 侧面四边形
        faces.append((i, ni, ni + segs, i + segs))
        # 底部扇面
        faces.append((ni, i, idx_bot))
        # 顶部扇面
        faces.append((i + segs, ni + segs, idx_top))

    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj.location = loc
    obj.rotation_euler = rot
    if mat:
        obj.data.materials.append(mat)
    return obj

# ==================== Q 版自然植被物体 (48x56) ====================

def build_tree():
    """Q 版胖嘟嘟分层圆润抹茶松木 (高级战争/动森萌系沙盘风)"""
    grp = bpy.data.objects.new("PropTree", None)
    bpy.context.collection.objects.link(grp)

    mat_trunk = create_mat("Q_MatTrunk", (0.42, 0.26, 0.15, 1.0), roughness=0.8)
    mat_foliage_dark = create_mat("Q_MatFoliageDark", (0.24, 0.60, 0.22, 1.0), roughness=0.6)
    mat_foliage_mid  = create_mat("Q_MatFoliageMid",  (0.32, 0.72, 0.28, 1.0), roughness=0.55)
    mat_foliage_hi   = create_mat("Q_MatFoliageHi",   (0.44, 0.84, 0.36, 1.0), roughness=0.5)
    mat_soil = create_mat("Q_MatSoil", (0.48, 0.36, 0.22, 1.0), roughness=0.9)
    mat_tip_star = create_mat("Q_MatTip", (0.98, 0.86, 0.25, 1.0), roughness=0.4)

    # 1. 树下圆滚滚小泥土底座
    root = create_cylinder_mesh("TreeRoot", 0.28, 0.06, segs=10, loc=(0, 0, 0.03), mat=mat_soil)
    root.parent = grp

    # 2. 粗壮短胖的树干 (圆柱)
    trunk = create_cylinder_mesh("TreeTrunk", 0.12, 0.45, segs=10, loc=(0, 0, 0.24), mat=mat_trunk)
    trunk.parent = grp

    # 3. 三层胖乎乎的圆润多边形松木球冠 (渐缩，圆润饱满)
    tiers = [
        ("Tier1", 0.46, 0.36, 0.46, 0, mat_foliage_dark),
        ("Tier2", 0.36, 0.32, 0.72, 22, mat_foliage_mid),
        ("Tier3", 0.24, 0.28, 0.95, 45, mat_foliage_hi),
    ]
    for name, r, h, z, rz, mat in tiers:
        # 构建 8 棱饱满圆台
        mesh = bpy.data.meshes.new(name)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)

        segs = 8
        verts = []
        faces = []
        r_top = r * 0.45 # 顶部收拢但不尖，呈圆胖倒梯形
        for i in range(segs):
            ang = 2 * math.pi * i / segs
            verts.append((r * math.cos(ang), r * math.sin(ang), -h * 0.5))
        for i in range(segs):
            ang = 2 * math.pi * i / segs
            verts.append((r_top * math.cos(ang), r_top * math.sin(ang), h * 0.5))
        verts.append((0, 0, -h * 0.5))
        verts.append((0, 0, h * 0.5))
        idx_bot = 2 * segs
        idx_top = 2 * segs + 1

        for i in range(segs):
            ni = (i + 1) % segs
            faces.append((i, ni, ni + segs, i + segs))
            faces.append((ni, i, idx_bot))
            faces.append((i + segs, ni + segs, idx_top))

        mesh.from_pydata(verts, [], faces)
        mesh.update()
        obj.location = (0, 0, z)
        obj.rotation_euler = (0, 0, math.radians(rz))
        obj.data.materials.append(mat)
        obj.parent = grp

    # 树顶阳光高光小金球 (点睛之笔)
    tip = create_cylinder_mesh("TreeTip", 0.08, 0.12, segs=8, loc=(0, 0, 1.12), mat=mat_tip_star)
    tip.parent = grp

    return grp

def build_cactus():
    """Q 版短胖圆润卡通仙人掌"""
    grp = bpy.data.objects.new("PropCactus", None)
    bpy.context.collection.objects.link(grp)

    mat_stem = create_mat("Q_CactusGreen", (0.35, 0.75, 0.32, 1.0), roughness=0.55)
    mat_hi   = create_mat("Q_CactusHi",    (0.48, 0.88, 0.42, 1.0), roughness=0.50)
    mat_flower = create_mat("Q_CactusFlower", (0.95, 0.35, 0.50, 1.0), roughness=0.4)
    mat_dirt = create_mat("Q_CactusDirt",  (0.68, 0.55, 0.35, 1.0), roughness=0.9)

    # 泥土底座
    base = create_cylinder_mesh("CactusBase", 0.28, 0.06, segs=8, loc=(0, 0, 0.03), mat=mat_dirt)
    base.parent = grp

    # 胖圆主柱 (直径 0.32, 高 0.92)
    trunk = create_cylinder_mesh("CactusTrunk", 0.16, 0.85, segs=10, loc=(0, 0, 0.48), mat=mat_stem)
    trunk.parent = grp
    # 主干高光凸起棱
    rib = create_cylinder_mesh("CactusRib", 0.17, 0.80, segs=6, loc=(0, 0, 0.48), mat=mat_hi)
    rib.parent = grp

    # 左侧粗短小手臂
    arm_l1 = create_cylinder_mesh("ArmL1", 0.10, 0.24, segs=8, loc=(-0.18, 0, 0.42), rot=(0, math.radians(90), 0), mat=mat_stem)
    arm_l1.parent = grp
    arm_l2 = create_cylinder_mesh("ArmL2", 0.10, 0.32, segs=8, loc=(-0.26, 0, 0.56), mat=mat_hi)
    arm_l2.parent = grp

    # 右侧稍高小手臂
    arm_r1 = create_cylinder_mesh("ArmR1", 0.09, 0.22, segs=8, loc=(0.17, 0, 0.54), rot=(0, math.radians(90), 0), mat=mat_stem)
    arm_r1.parent = grp
    arm_r2 = create_cylinder_mesh("ArmR2", 0.09, 0.28, segs=8, loc=(0.24, 0, 0.66), mat=mat_hi)
    arm_r2.parent = grp

    # 顶部可爱的粉红小多肉花朵
    flower = create_cylinder_mesh("Flower", 0.08, 0.08, segs=8, loc=(0, 0, 0.94), mat=mat_flower)
    flower.parent = grp

    return grp

def build_shrub():
    """Q 版圆滚滚多肉鲜绿灌木丛"""
    grp = bpy.data.objects.new("PropShrub", None)
    bpy.context.collection.objects.link(grp)

    mat_g1 = create_mat("Q_Shrub1", (0.36, 0.72, 0.30, 1.0), roughness=0.55)
    mat_g2 = create_mat("Q_Shrub2", (0.48, 0.82, 0.38, 1.0), roughness=0.50)
    mat_g3 = create_mat("Q_Shrub3", (0.28, 0.60, 0.24, 1.0), roughness=0.60)
    mat_berry = create_mat("Q_Berry", (0.95, 0.28, 0.28, 1.0), roughness=0.35)

    # 几个互相重叠的圆润球台形成可爱灌木
    spheres = [
        ("Core",  0.26, 0.34, (0, 0, 0.22), mat_g1),
        ("Left",  0.20, 0.26, (-0.16, 0.05, 0.18), mat_g2),
        ("Right", 0.22, 0.28, (0.15, -0.04, 0.19), mat_g3),
        ("Top",   0.18, 0.24, (-0.02, 0.02, 0.36), mat_g2),
        ("Front", 0.17, 0.22, (0.04, -0.14, 0.16), mat_g1),
    ]
    for name, r, h, loc, mat in spheres:
        ball = create_cylinder_mesh(name, r, h, segs=8, loc=loc, mat=mat)
        ball.parent = grp

    # 两颗可爱的小浆果
    b1 = create_cylinder_mesh("Berry1", 0.04, 0.05, segs=6, loc=(-0.08, -0.12, 0.32), mat=mat_berry)
    b1.parent = grp
    b2 = create_cylinder_mesh("Berry2", 0.04, 0.05, segs=6, loc=(0.10, -0.10, 0.30), mat=mat_berry)
    b2.parent = grp

    return grp

# ==================== 等距地表纯净瓦片网格 (精确 2:1 菱形) ====================

def create_iso_tile_mesh(name, z_func=None, subdivisions=12):
    mesh = bpy.data.meshes.new(name)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    verts = []
    faces = []
    N = subdivisions
    L = 1.0 / math.sqrt(2.0)

    for i in range(N + 1):
        x = -L + 2.0 * L * i / N
        for j in range(N + 1):
            y = -L + 2.0 * L * j / N
            z = z_func(x, y) if z_func else 0.0
            verts.append((x, y, z))

    for i in range(N):
        for j in range(N):
            p00 = i * (N + 1) + j
            p01 = i * (N + 1) + (j + 1)
            p11 = (i + 1) * (N + 1) + (j + 1)
            p10 = (i + 1) * (N + 1) + j
            faces.append((p00, p10, p11, p01))

    mesh.from_pydata(verts, [], faces)
    mesh.update()
    return obj

def build_tile_grass():
    """纯净温带战场鲜嫩草甸绿 (明朗活泼、充满阳光，无缝拼接)"""
    grp = bpy.data.objects.new("TileGrass", None)
    bpy.context.collection.objects.link(grp)

    def grass_wave(x, y):
        # 微波起伏，营造柔和手办光影
        return (math.sin(x * 5.0) * math.cos(y * 5.0)) * 0.010

    # 阳光鲜草甸绿：明快、充满生机
    mat_green = create_mat("Q_MeadowGrass", (0.36, 0.72, 0.28, 1.0), roughness=0.78)
    tile_obj = create_iso_tile_mesh("GrassMesh", grass_wave, subdivisions=12)
    tile_obj.data.materials.append(mat_green)
    tile_obj.parent = grp
    return grp

def build_tile_sand_base():
    """明亮暖沙丘微波地表"""
    grp = bpy.data.objects.new("TileSandBase", None)
    bpy.context.collection.objects.link(grp)

    def sand_wave(x, y):
        w1 = math.sin((x * 2.5 + y * 1.8) * math.pi) * 0.020
        w2 = math.cos((x * 4.0 - y * 2.5) * math.pi) * 0.012
        return w1 + w2

    # 温暖明快的奶油沙黄色
    mat_sand = create_mat("Q_SandBase", (0.90, 0.78, 0.54, 1.0), roughness=0.82)
    tile_obj = create_iso_tile_mesh("SandBaseMesh", sand_wave, subdivisions=12)
    tile_obj.data.materials.append(mat_sand)
    tile_obj.parent = grp
    return grp

def build_tile_sand_pebbles():
    """荒漠圆润小鹅卵石地表"""
    grp = build_tile_sand_base()
    grp.name = "TileSandPebbles"

    mat_stone = create_mat("Q_MatStone", (0.62, 0.58, 0.52, 1.0), roughness=0.65)
    mat_stone_hi = create_mat("Q_MatStoneHi", (0.75, 0.70, 0.62, 1.0), roughness=0.6)

    pebbles = [
        ((-0.24, 0.10), 0.08, 0.05, mat_stone),
        ((0.18, -0.14), 0.07, 0.05, mat_stone_hi),
        ((0.08, 0.18),  0.06, 0.04, mat_stone),
        ((-0.10, -0.20),0.09, 0.06, mat_stone_hi),
    ]
    for idx, ((px, py), r, h, mat) in enumerate(pebbles):
        p_obj = create_cylinder_mesh(f"Pebble_{idx}", r, h, segs=8, loc=(px, py, h*0.5), mat=mat)
        p_obj.parent = grp
    return grp

def build_tile_sand_grass():
    """荒漠鲜嫩小绿草簇地表"""
    grp = build_tile_sand_base()
    grp.name = "TileSandGrass"

    mat_grass = create_mat("Q_AridGrass", (0.44, 0.76, 0.32, 1.0), roughness=0.7)
    mat_grass_tip = create_mat("Q_GrassTip", (0.62, 0.88, 0.38, 1.0), roughness=0.65)

    tufts = [(-0.18, 0.08), (0.15, 0.10), (-0.05, -0.15)]
    for idx, (tx, ty) in enumerate(tufts):
        for b in range(3):
            ang = math.radians(idx * 40 + b * 50)
            sz = (0.04, 0.11, 0.14)
            loc = (tx + math.cos(ang)*0.03, ty + math.sin(ang)*0.03, 0.07)
            blade = create_box(f"Blade_{idx}_{b}", sz, loc, rot=(math.radians(15), math.radians(10), ang), mat=mat_grass if b % 2 == 0 else mat_grass_tip)
            blade.parent = grp
    return grp

def build_tile_road():
    """Q 版拿铁土色卡通履带车辙军用路"""
    grp = bpy.data.objects.new("TileRoad", None)
    bpy.context.collection.objects.link(grp)

    def road_wave(x, y):
        d = (x - y) * 0.7071
        rut1 = math.exp(-((d - 0.20) ** 2) / 0.015) * 0.030
        rut2 = math.exp(-((d + 0.20) ** 2) / 0.015) * 0.030
        return -(rut1 + rut2)

    # 温暖拿铁土色
    mat_road = create_mat("Q_RoadEarth", (0.68, 0.56, 0.40, 1.0), roughness=0.88)
    tile_obj = create_iso_tile_mesh("RoadMesh", road_wave, subdivisions=14)
    tile_obj.data.materials.append(mat_road)
    tile_obj.parent = grp
    return grp

def build_tile_crater():
    """Q 版深褐圆润战术弹坑"""
    grp = bpy.data.objects.new("TileCrater", None)
    bpy.context.collection.objects.link(grp)

    def crater_func(x, y):
        r = math.sqrt(x*x + y*y)
        if r < 0.35:
            return -math.cos(r / 0.35 * math.pi * 0.5) * 0.10
        elif r < 0.52:
            return math.sin((r - 0.35) / 0.17 * math.pi) * 0.035
        return 0.0

    mat_crater = create_mat("Q_CraterEarth", (0.48, 0.38, 0.26, 1.0), roughness=0.90)
    tile_obj = create_iso_tile_mesh("CraterMesh", crater_func, subdivisions=14)
    tile_obj.data.materials.append(mat_crater)
    tile_obj.parent = grp

    mat_scorched = create_mat("Q_CenterScorch", (0.24, 0.20, 0.18, 1.0), roughness=0.92)
    scorch = create_cylinder_mesh("ScorchCore", 0.18, 0.02, segs=8, loc=(0, 0, -0.09), mat=mat_scorched)
    scorch.parent = grp
    return grp

# ==================== 自动化隔离渲染流水线 ====================

def render_targets():
    targets = [
        # 自然植被 (48x56)
        (build_tree,            os.path.join(NATURE_DIR, "prop_tree.png"),         48, 56, 1.9, 0.12),
        (build_cactus,          os.path.join(NATURE_DIR, "prop_cactus.png"),       48, 56, 1.9, 0.14),
        (build_shrub,           os.path.join(NATURE_DIR, "prop_shrub.png"),        48, 56, 1.9, 0.08),
        # 纯净等距地表瓦片 (64x32)
        (build_tile_grass,       os.path.join(GROUND_DIR, "tile_grass.png"),        64, 32, 2.0, 0.0),
        (build_tile_sand_base,   os.path.join(GROUND_DIR, "tile_sand_base.png"),    64, 32, 2.0, 0.0),
        (build_tile_sand_pebbles,os.path.join(GROUND_DIR, "tile_sand_pebbles.png"), 64, 32, 2.0, 0.0),
        (build_tile_sand_grass,  os.path.join(GROUND_DIR, "tile_sand_grass.png"),   64, 32, 2.0, 0.0),
        (build_tile_road,        os.path.join(GROUND_DIR, "tile_road.png"),         64, 32, 2.0, 0.0),
        (build_tile_crater,      os.path.join(GROUND_DIR, "tile_crater.png"),       64, 32, 2.0, 0.0),
    ]

    for builder_func, out_path, w, h, o_scale, off_z in targets:
        clear_scene()
        setup_render_engine(w, h)
        setup_lighting()
        setup_iso_camera(ortho_scale=o_scale, offset_y=off_z)
        
        builder_func()
        
        bpy.context.view_layer.update()
        bpy.context.scene.render.filepath = out_path
        bpy.ops.render.render(write_still=True)
        print(f"[TERRAIN-PIPELINE] Successfully rendered isolated: {out_path} ({w}x{h})")

    # 单独构建并保存完整的 Q 版 3D 场景工程文件
    clear_scene()
    setup_lighting()
    cam_data = bpy.data.cameras.new(name="MasterCam")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = 10.0
    cam_obj = bpy.data.objects.new(name="MasterCam", object_data=cam_data)
    bpy.context.collection.objects.link(cam_obj)
    bpy.context.scene.camera = cam_obj
    cam_obj.location = (12, -12, 12)
    cam_obj.rotation_euler = (math.radians(54.7), 0, math.radians(45))

    builders = [build_tree, build_cactus, build_shrub, build_tile_grass, build_tile_sand_base, build_tile_road, build_tile_crater]
    for idx, b_func in enumerate(builders):
        grp = b_func()
        offset_x = (idx - 3) * 2.2
        grp.location.x = offset_x
        for child in grp.children:
            child.location.x += offset_x

    blend_path = os.path.join(MODELS_DIR, "terrain_and_environment.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print(f"[TERRAIN-PIPELINE] Saved 3D scene to {blend_path}")

if __name__ == "__main__":
    render_targets()
