"""
《铁血指挥官》Blender 3D Q版萌系阵地工事与掩体建筑自动化建模与 2.5D 等距渲染流水线
包含：
1. fort_sandbag.png (圆滚滚小面包双层饱满沙袋掩体 + 军绿玩具弹药箱)
2. fort_trench.png (整洁暖木板跳台与小沙袋护坡战壕)
3. fort_mine.png (马卡龙圆盘造型 + 醒目明黄压发引信反坦克地雷)
4. wall_block.png (圆角玩具要塞混凝土掩体墙)
5. wall_ruin.png (积木断壁残垣与可爱小瓦砾)
"""

import bpy
import math
import os
import mathutils

BASE_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
FORTS_DIR = os.path.join(BASE_DIR, "assets", "sprites", "tiles", "forts")
WALLS_DIR = os.path.join(BASE_DIR, "assets", "sprites", "tiles", "walls")
MODELS_DIR = os.path.join(BASE_DIR, "assets", "models")

for d in [FORTS_DIR, WALLS_DIR, MODELS_DIR]:
    os.makedirs(d, exist_ok=True)

def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for mesh in list(bpy.data.meshes):
        bpy.data.meshes.remove(mesh, do_unlink=True)
    for mat in list(bpy.data.materials):
        bpy.data.materials.remove(mat, do_unlink=True)

def setup_render_engine(res_w=64, res_h=48):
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
    # 明亮暖日光 (模拟手办顶光)
    key_data = bpy.data.lights.new(name="SunKey", type='SUN')
    key_data.energy = 4.2
    key_data.color = (1.0, 0.98, 0.94)
    key_obj = bpy.data.objects.new(name="SunKey", object_data=key_data)
    bpy.context.collection.objects.link(key_obj)
    key_obj.rotation_euler = (math.radians(50), math.radians(20), math.radians(40))

    # 冷白天光，提亮暗部细节
    fill_data = bpy.data.lights.new(name="SunFill", type='SUN')
    fill_data.energy = 2.0
    fill_data.color = (0.82, 0.90, 1.0)
    fill_obj = bpy.data.objects.new(name="SunFill", object_data=fill_data)
    bpy.context.collection.objects.link(fill_obj)
    fill_obj.rotation_euler = (math.radians(35), math.radians(-30), math.radians(-130))

    # 轮廓勾勒高光
    rim_data = bpy.data.lights.new(name="SunRim", type='SUN')
    rim_data.energy = 2.4
    rim_data.color = (1.0, 0.98, 0.90)
    rim_obj = bpy.data.objects.new(name="SunRim", object_data=rim_data)
    bpy.context.collection.objects.link(rim_obj)
    rim_obj.rotation_euler = (math.radians(60), math.radians(0), math.radians(-160))

def setup_iso_camera(ortho_scale=2.0, offset_y=0.0):
    cam_data = bpy.data.cameras.new(name="IsoCamera")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = ortho_scale
    cam_obj = bpy.data.objects.new(name="IsoCamera", object_data=cam_data)
    bpy.context.collection.objects.link(cam_obj)
    bpy.context.scene.camera = cam_obj

    # 2.5D 经典等距角度：30° 俯视与 -45° 方位角
    dist = 10.0
    elev = math.radians(30)
    azim = math.radians(-45)
    
    x = dist * math.cos(elev) * math.sin(azim)
    y = -dist * math.cos(elev) * math.cos(azim)
    z = dist * math.sin(elev) + offset_y
    
    cam_obj.location = (x, y, z)
    cam_obj.rotation_euler = (math.radians(60), 0, math.radians(-45))
    return cam_obj

def create_mat(name, color, roughness=0.6, metallic=0.0):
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
    for i in range(segs):
        ang = 2 * math.pi * i / segs
        verts.append((r * math.cos(ang), r * math.sin(ang), -h * 0.5))
    for i in range(segs):
        ang = 2 * math.pi * i / segs
        verts.append((r * math.cos(ang), r * math.sin(ang), h * 0.5))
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
    obj.location = loc
    obj.rotation_euler = rot
    if mat:
        obj.data.materials.append(mat)
    return obj

def create_chibi_sandbag(name, loc, rot_z, mat):
    """构建饱满圆润、如小面包般可爱的 Q 版沙袋"""
    mesh = bpy.data.meshes.new(name)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    length = 0.32
    width = 0.22
    thick = 0.15
    
    segments = 8
    verts = []
    faces = []
    
    # 3层膨胀环
    for ring in range(3):
        z = (ring - 1) * thick * 0.48
        scale_xy = 1.0 if ring == 1 else 0.78
        for i in range(segments):
            ang = 2.0 * math.pi * i / segments
            x = math.cos(ang) * length * 0.5 * scale_xy
            y = math.sin(ang) * width * 0.5 * scale_xy
            verts.append((x, y, z))
            
    bot_center = len(verts)
    verts.append((0, 0, -thick * 0.5))
    top_center = len(verts)
    verts.append((0, 0, thick * 0.5))
    
    for ring in range(2):
        r0 = ring * segments
        r1 = (ring + 1) * segments
        for i in range(segments):
            next_i = (i + 1) % segments
            faces.append((r0 + i, r0 + next_i, r1 + next_i, r1 + i))
            
    for i in range(segments):
        next_i = (i + 1) % segments
        faces.append((i, bot_center, next_i))
        faces.append((segments * 2 + i, segments * 2 + next_i, top_center))
        
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    
    obj.location = loc
    obj.rotation_euler = (0, 0, rot_z)
    if mat:
        obj.data.materials.append(mat)
    return obj

# ==================== 1. Q 版沙袋掩体 (Fort Sandbag) ====================

def build_sandbag_fort():
    grp = bpy.data.objects.new("FortSandbag", None)
    bpy.context.collection.objects.link(grp)
    
    # 暖米黄浅燕麦色小面包沙袋
    mat_sandbag = create_mat("Q_SandbagMid", (0.86, 0.80, 0.65, 1.0), roughness=0.65)
    mat_sandbag_top = create_mat("Q_SandbagHi", (0.95, 0.90, 0.76, 1.0), roughness=0.55)
    mat_crate = create_mat("Q_AmmoCrate", (0.28, 0.48, 0.28, 1.0), roughness=0.45) # 可爱橄榄绿小弹药箱
    mat_star = create_mat("Q_StarYellow", (0.98, 0.85, 0.18, 1.0), roughness=0.25)

    # 下层弧形饱满小沙袋 (6个，以原点为中心向后弯曲)
    angles_lower = [-60, -36, -12, 12, 36, 60]
    radius_arc = 0.52
    for idx, ang_deg in enumerate(angles_lower):
        rad = math.radians(ang_deg)
        x = radius_arc * math.sin(rad)
        y = radius_arc * math.cos(rad) - 0.42
        sb = create_chibi_sandbag(f"SBL_{idx}", (x, y, 0.08), -rad, mat_sandbag)
        sb.parent = grp

    # 上层交错咬合沙袋 (5个，高光层)
    angles_upper = [-48, -24, 0, 24, 48]
    for idx, ang_deg in enumerate(angles_upper):
        rad = math.radians(ang_deg)
        x = radius_arc * math.sin(rad)
        y = radius_arc * math.cos(rad) - 0.42
        sb = create_chibi_sandbag(f"SBU_{idx}", (x, y, 0.21), -rad, mat_sandbag_top)
        sb.parent = grp

    # 内侧居中的军绿小弹药箱
    ammo_box = create_box("AmmoBox", (0.26, 0.18, 0.16), (0.0, -0.16, 0.08), rot=(0, 0, math.radians(8)), mat=mat_crate)
    ammo_box.parent = grp
    star_badge = create_box("StarBadge", (0.08, 0.08, 0.02), (0.0, -0.16, 0.17), rot=(0, 0, math.radians(8)), mat=mat_star)
    star_badge.parent = grp

    return grp

# ==================== 2. Q 版战壕工事 (Fort Trench) ====================

def build_trench():
    grp = bpy.data.objects.new("FortTrench", None)
    bpy.context.collection.objects.link(grp)

    mat_dirt_rim = create_mat("Q_TrenchRim", (0.62, 0.50, 0.35, 1.0), roughness=0.85)
    mat_trench_deep = create_mat("Q_TrenchDeep", (0.28, 0.20, 0.14, 1.0), roughness=0.92)
    mat_wood_plank = create_mat("Q_TrenchPlank", (0.60, 0.40, 0.24, 1.0), roughness=0.60)
    mat_sandbag = create_mat("Q_SandbagMid", (0.86, 0.80, 0.65, 1.0), roughness=0.65)

    # 1. 壕底平整步道
    floor = create_box("TrenchFloor", (1.25, 0.28, 0.04), (0.0, 0.0, 0.02), rot=(0, 0, math.radians(-25)), mat=mat_trench_deep)
    floor.parent = grp

    # 2. 壕沟两沿圆润护土坎
    rim_front = create_box("RimFront", (1.25, 0.16, 0.10), (0.04, 0.18, 0.06), rot=(0, 0, math.radians(-25)), mat=mat_dirt_rim)
    rim_front.parent = grp
    rim_back = create_box("RimBack", (1.25, 0.16, 0.08), (-0.04, -0.18, 0.04), rot=(0, 0, math.radians(-25)), mat=mat_dirt_rim)
    rim_back.parent = grp

    # 3. 整齐暖木跳板 (Duckboards)
    for i in range(-2, 3):
        offset = i * 0.22
        px = offset * math.cos(math.radians(-25))
        py = offset * math.sin(math.radians(-25))
        plank = create_box(f"Plank_{i}", (0.08, 0.24, 0.03), (px, py, 0.04), rot=(0, 0, math.radians(-25)), mat=mat_wood_plank)
        plank.parent = grp

    # 4. 前沿 3 个胖圆沙袋
    for idx, i in enumerate([-1, 0, 1]):
        offset = i * 0.32
        px = offset * math.cos(math.radians(-25)) - 0.14 * math.sin(math.radians(-25))
        py = offset * math.sin(math.radians(-25)) + 0.14 * math.cos(math.radians(-25))
        sb = create_chibi_sandbag(f"TrenchSB_{idx}", (px, py, 0.14), math.radians(-25), mat_sandbag)
        sb.parent = grp

    return grp

# ==================== 3. Q 版反坦克地雷 (Fort Mine) ====================

def build_mine():
    grp = bpy.data.objects.new("FortMine", None)
    bpy.context.collection.objects.link(grp)

    mat_metal = create_mat("Q_MineBody", (0.24, 0.38, 0.26, 1.0), roughness=0.45, metallic=0.4)
    mat_fuse = create_mat("Q_MineFuse", (0.98, 0.82, 0.15, 1.0), roughness=0.25, metallic=0.3)
    mat_dirt = create_mat("Q_MineDirt", (0.62, 0.52, 0.36, 1.0), roughness=0.90)

    # 1. 浅土盘基座
    pit = create_cylinder_mesh("PitDirt", 0.40, 0.04, segs=10, loc=(0, 0, 0.02), mat=mat_dirt)
    pit.parent = grp

    # 2. 圆润马卡龙厚圆盘雷体
    body = create_cylinder_mesh("MineBody", 0.28, 0.12, segs=12, loc=(0, 0, 0.08), mat=mat_metal)
    body.parent = grp

    # 3. 中心凸起大圆引信 (明黄色)
    fuse = create_cylinder_mesh("MineFuse", 0.12, 0.06, segs=10, loc=(0, 0, 0.16), mat=mat_fuse)
    fuse.parent = grp

    # 4. 侧面可爱小提手
    handle = create_box("Handle", (0.05, 0.18, 0.03), (0.25, 0.0, 0.08), mat=mat_metal)
    handle.parent = grp

    return grp

# ==================== 4. Q 版要塞混凝土掩体墙 (Wall Block) ====================

def build_wall_block():
    grp = bpy.data.objects.new("WallBlock", None)
    bpy.context.collection.objects.link(grp)

    # 玩具要塞城墙：圆润浅灰蓝混凝土 + 深色观察窗
    mat_concrete = create_mat("Q_Concrete", (0.72, 0.76, 0.80, 1.0), roughness=0.55)
    mat_cap = create_mat("Q_ConcreteCap", (0.86, 0.88, 0.92, 1.0), roughness=0.48)
    mat_slit = create_mat("Q_Slit", (0.18, 0.20, 0.24, 1.0), roughness=0.6)

    rot_angle = math.radians(-22)

    # 主墙体 (长1.10, 宽0.38, 高0.62)
    main_wall = create_box("MainWall", (1.10, 0.38, 0.62), (0.0, 0.0, 0.31), rot=(0, 0, rot_angle), mat=mat_concrete)
    main_wall.parent = grp

    # 顶部加宽护檐 (要塞积木感)
    roof = create_box("RoofCap", (1.18, 0.44, 0.10), (0.0, 0.0, 0.67), rot=(0, 0, rot_angle), mat=mat_cap)
    roof.parent = grp

    # 左右双侧加固小扶垛
    buttress_l = create_box("ButtressL", (0.18, 0.44, 0.42), (-0.48, -0.05, 0.21), rot=(0, 0, rot_angle), mat=mat_concrete)
    buttress_l.parent = grp
    buttress_r = create_box("ButtressR", (0.18, 0.44, 0.42), (0.48, 0.05, 0.21), rot=(0, 0, rot_angle), mat=mat_concrete)
    buttress_r.parent = grp

    # 正面深色射击观察孔 (清晰可见)
    slit = create_box("Embrasure", (0.34, 0.05, 0.12), (0.0, 0.20, 0.38), rot=(0, 0, rot_angle), mat=mat_slit)
    slit.parent = grp

    return grp

# ==================== 5. Q 版掩体废墟残垣 (Wall Ruin) ====================

def build_wall_ruin():
    grp = bpy.data.objects.new("WallRuin", None)
    bpy.context.collection.objects.link(grp)

    mat_concrete = create_mat("Q_Concrete", (0.72, 0.76, 0.80, 1.0), roughness=0.55)
    mat_rubble = create_mat("Q_Rubble", (0.66, 0.70, 0.74, 1.0), roughness=0.60)
    mat_rebar = create_mat("Q_Rebar", (0.85, 0.45, 0.25, 1.0), roughness=0.35, metallic=0.7)

    rot_angle = math.radians(-22)

    # 主断壁
    stump_main = create_box("StumpMain", (0.54, 0.38, 0.54), (-0.24, -0.08, 0.27), rot=(0, 0, rot_angle), mat=mat_concrete)
    stump_main.parent = grp

    # 台阶状半截石垛
    step_chunk = create_box("StepChunk", (0.30, 0.34, 0.30), (0.10, 0.04, 0.15), rot=(0, 0, rot_angle), mat=mat_concrete)
    step_chunk.parent = grp

    # 2根可爱的小铜红钢筋
    rebar1 = create_cylinder_mesh("Rebar1", 0.018, 0.24, segs=6, loc=(0.14, 0.02, 0.32), rot=(math.radians(15), math.radians(-20), 0), mat=mat_rebar)
    rebar1.parent = grp
    rebar2 = create_cylinder_mesh("Rebar2", 0.018, 0.20, segs=6, loc=(0.10, -0.08, 0.26), rot=(math.radians(-10), math.radians(25), 0), mat=mat_rebar)
    rebar2.parent = grp

    # 散落的圆角小石块
    rubble_data = [
        (0.09, 0.06, (0.22, 0.08, 0.04)),
        (0.08, 0.05, (0.28, -0.10, 0.03)),
        (0.09, 0.07, (-0.04, 0.20, 0.04)),
    ]
    for idx, (r, h, loc) in enumerate(rubble_data):
        rb = create_cylinder_mesh(f"Rubble_{idx}", r, h, segs=8, loc=loc, mat=mat_rubble)
        rb.parent = grp

    return grp

# ==================== 自动化隔离渲染流水线 ====================

def render_targets():
    targets = [
        # (func, filename, res_w, res_h, ortho_scale, offset_z)
        (build_sandbag_fort, os.path.join(FORTS_DIR, "fort_sandbag.png"), 64, 48, 1.8, 0.0),
        (build_trench,       os.path.join(FORTS_DIR, "fort_trench.png"),  64, 48, 1.8, 0.0),
        (build_mine,         os.path.join(FORTS_DIR, "fort_mine.png"),    64, 48, 1.5, 0.0),
        (build_wall_block,   os.path.join(WALLS_DIR, "wall_block.png"),   64, 64, 1.9, 0.16),
        (build_wall_ruin,    os.path.join(WALLS_DIR, "wall_ruin.png"),    64, 64, 1.9, 0.16),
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
        print(f"[FORT-PIPELINE] Successfully rendered isolated: {out_path} ({w}x{h})")

    # 单独构建并保存完整的 Q 版 3D 掩体建筑工程文件
    clear_scene()
    setup_lighting()
    cam_data = bpy.data.cameras.new(name="MasterCam")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = 8.0
    cam_obj = bpy.data.objects.new(name="MasterCam", object_data=cam_data)
    bpy.context.collection.objects.link(cam_obj)
    bpy.context.scene.camera = cam_obj
    cam_obj.location = (10, -10, 10)
    cam_obj.rotation_euler = (math.radians(54.7), 0, math.radians(45))

    builders = [build_sandbag_fort, build_trench, build_mine, build_wall_block, build_wall_ruin]
    for idx, b_func in enumerate(builders):
        grp = b_func()
        offset_x = (idx - 2) * 2.2
        grp.location.x = offset_x
        for child in grp.children:
            child.location.x += offset_x

    blend_path = os.path.join(MODELS_DIR, "fortifications_and_walls.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print(f"[FORT-PIPELINE] Saved 3D scene to {blend_path}")

if __name__ == "__main__":
    render_targets()
