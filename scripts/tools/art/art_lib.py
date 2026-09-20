"""
铁血指挥官 — Blender 写实美术渲染底座

为游戏产出 2:1 等距（isometric）预渲染精灵图。核心是把 Blender 的正交相机
精确对齐到游戏引擎的等距投影，使渲染结果能够 1:1 落入现有精灵图契约。

引擎侧投影（见 scripts/battle/iso_renderer.gd）：
    screen_x = (gx - gy) * 32
    screen_y = (gx + gy) * 16
即 64x32 像素的 2:1 菱形瓦片。

Blender 侧等价设置：正交相机，旋转 (60°, 0°, 45°)。
在该设置下 1x1 世界单位的正方形投影为 √2 宽 x (√2/2) 高的菱形，故：
    每世界单位像素数 = 64 / √2 = 45.2548

坐标映射（重要）：世界 +X 投影到屏幕右下，世界 -Y 投影到屏幕左下，
因此网格坐标与 Blender 世界坐标的关系为：
    world_x = gx
    world_y = -gy
"""

import math
import os

import bpy
import mathutils

# ---------------------------------------------------------------- 投影常量

ISO_TILE_W = 64.0  # 游戏内一块地形的像素宽
ISO_TILE_H = 32.0  # 游戏内一块地形的像素高
SQRT2 = math.sqrt(2.0)
PX_PER_UNIT = ISO_TILE_W / SQRT2  # 45.2548 像素 / 世界单位
CAM_ROT = (math.radians(60.0), 0.0, math.radians(45.0))

BASE_DIR = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
MAT_DIR = os.path.join(BASE_DIR, "assets", "source", "materials")
HDRI_DIR = os.path.join(BASE_DIR, "assets", "source", "hdri")
SPRITE_DIR = os.path.join(BASE_DIR, "assets", "sprites")

# 游戏用途 -> Poly Haven 素材目录名（与 fetch_assets.py 保持一致）
MATERIAL_SLUGS = {
    "plain": "withered_grass",
    "dirt": "brown_mud_dry",
    "grass": "leafy_grass",
    "forest": "forest_ground_04",
    "hill": "rock_ground",
    "highland": "rocky_gravel",
    "road": "asphalt_02",
    "building": "concrete_floor_worn_001",
    "crater": "rubble",
    "sand": "aerial_sand",
    "concrete": "concrete_wall_003",
    "cracked_concrete": "cracked_concrete_wall",
    "brick": "brick_wall_001",
    "wood": "brown_planks_03",
    "metal": "metal_plate",
    "rubble": "rubble",
    "pebbles": "clean_pebbles",
}


def material_slug(mat_key):
    return MATERIAL_SLUGS.get(mat_key, mat_key)

# 网格坐标 -> Blender 世界坐标
def grid_to_world(gx, gy, z=0.0):
    return mathutils.Vector((float(gx), -float(gy), float(z)))


# ---------------------------------------------------------------- 场景管理

def reset_scene():
    """清空场景，回到空白起始状态"""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for coll in (bpy.data.objects, bpy.data.meshes, bpy.data.materials,
                 bpy.data.lights, bpy.data.cameras, bpy.data.images,
                 bpy.data.node_groups):
        for item in list(coll):
            try:
                coll.remove(item, do_unlink=True)
            except Exception:
                pass


def setup_world_hdri(strength=1.0, rotation_deg=0.0, tint=(1.0, 1.0, 1.0)):
    """用 CC0 天空 HDRI 建立环境光，提供写实反射与冷暖环境色"""
    world = bpy.data.worlds.new("ArtWorld")
    bpy.context.scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    bg.inputs["Strength"].default_value = strength

    hdr = None
    if os.path.isdir(HDRI_DIR):
        for f in sorted(os.listdir(HDRI_DIR)):
            if f.lower().endswith(".hdr"):
                hdr = os.path.join(HDRI_DIR, f)
                break

    if hdr:
        env = nt.nodes.new("ShaderNodeTexEnvironment")
        try:
            env.image = bpy.data.images.load(hdr)
        except Exception:
            env = None
        if env:
            env.location = (-600, 0)
            tex_co = nt.nodes.new("ShaderNodeTexCoord")
            mapping = nt.nodes.new("ShaderNodeMapping")
            mapping.inputs["Rotation"].default_value[2] = math.radians(rotation_deg)
            nt.links.new(tex_co.outputs["Generated"], mapping.inputs["Vector"])
            nt.links.new(mapping.outputs["Vector"], env.inputs["Vector"])
            mix = nt.nodes.new("ShaderNodeMixRGB")
            mix.blend_type = "MULTIPLY"
            mix.inputs["Fac"].default_value = 1.0
            mix.inputs["Color1"].default_value = (tint[0], tint[1], tint[2], 1.0)
            nt.links.new(env.outputs["Color"], mix.inputs["Color2"])
            nt.links.new(mix.outputs["Color"], bg.inputs["Color"])
            nt.links.new(bg.outputs["Background"], out.inputs["Surface"])
            return world

    # 无 HDRI 时的天空渐变兜底
    bg.inputs["Color"].default_value = (tint[0], tint[1], tint[2], 1.0)
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])
    return world


def setup_sun(rotation_deg=(50.0, 8.0, 35.0), energy=3.2, angle_deg=1.5, color=(1.0, 0.97, 0.92)):
    """主阳光：产生方向性投影与明暗对比，是写实感的主要来源"""
    ld = bpy.data.lights.new("KeySun", type="SUN")
    ld.energy = energy
    ld.color = color
    ld.angle = math.radians(angle_deg)
    lo = bpy.data.objects.new("KeySun", ld)
    bpy.context.collection.objects.link(lo)
    lo.rotation_euler = tuple(math.radians(a) for a in rotation_deg)
    return lo


# ---------------------------------------------------------------- 相机与渲染

def camera_view_dir():
    """
    由欧拉角 (60°, 0, 45°) 推出的相机视线方向（相机局部 -Z 在世界空间中的方向）。

    view_dir = Rz(rz) · Rx(rx) · (0, 0, -1)
             = (-sin(rz)·sin(rx), cos(rz)·sin(rx), -cos(rx))
    代入 rx=60°, rz=45° 得 (-0.61237, 0.61237, -0.5)。
    """
    rx, _, rz = CAM_ROT
    return mathutils.Vector((
        -math.sin(rz) * math.sin(rx),
        math.cos(rz) * math.sin(rx),
        -math.cos(rx),
    ))


def screen_up():
    """屏幕"上"方向对应的世界向量：u = (-sin rz·cos rx, cos rz·cos rx, sin rx)"""
    rx, _, rz = CAM_ROT
    return mathutils.Vector((
        -math.sin(rz) * math.cos(rx),
        math.cos(rz) * math.cos(rx),
        math.sin(rx),
    ))


def setup_prop_camera(final_w, final_h, anchor_y, ss=4, margin=0.0):
    """
    道具/单位专用相机：让瓦片中心（世界原点）投影到精灵图的 (final_w/2, anchor_y) 处。

    约定：精灵图底部 32 像素为"基座菱形"（即该物体所占的地块脚印）。
    想让脚印正落在瓦片上，取 anchor_y = final_h - 16 并以
    pos - Vector2(final_w/2, final_h - 16) 绘制即可。
    """
    d = float(anchor_y) - float(final_h) * 0.5
    center = screen_up() * (d / PX_PER_UNIT)
    return setup_iso_camera(center=tuple(center), span_w=final_w / PX_PER_UNIT, ss=ss)


def setup_iso_camera(center=(0.0, 0.0, 0.0), span_w=1.0, height_units=None,
                     ss=4, aspect=2.0, distance=60.0):
    """
    建立与游戏等距投影完全一致的正交相机。

    center     : 画面中心对应的世界坐标（通常为地块中心）
    span_w     : 画面水平方向覆盖的世界单位数
    ss         : 超采样倍率（渲染像素 = 目标像素 * ss）
    aspect     : 宽高比（2.0 = 经典 2:1 等距地块）
    """
    cd = bpy.data.cameras.new("IsoCam")
    cd.type = "ORTHO"
    # 固定按水平方向解释 ortho_scale。Blender 默认 AUTO 会在竖版
    # （如 64x96 的道具）渲染时改用高度，导致横向比例被悄悄改掉。
    cd.sensor_fit = "HORIZONTAL"
    cd.ortho_scale = span_w  # 水平方向覆盖的世界单位数
    cd.clip_start = 0.01
    cd.clip_end = 500.0
    cam = bpy.data.objects.new("IsoCam", cd)
    bpy.context.collection.objects.link(cam)
    cam.rotation_euler = CAM_ROT

    # 沿视线反方向后退，保证目标点位于画面正中。
    # 正交相机的取景只取决于垂直于视线的偏移，故沿视线任意距离均可。
    view_dir = camera_view_dir()
    cam.location = mathutils.Vector(center) - view_dir * distance
    bpy.context.scene.camera = cam
    return cam


def setup_render(res_x, res_y, samples=96, transparent=True, film_exposure=1.0,
                 view_transform="Standard", look=""):
    """配置 EEVEE 渲染参数与色彩管理。

    精灵图使用 Standard 视图变换：AgX/Filmic 虽然影调更"电影化"，
    但会把 64x32 这种极小尺寸的贴图细节压成灰雾，Standard 的对比度和
    饱和度更接近手工绘制的游戏美术。
    """
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x = int(res_x)
    sc.render.resolution_y = int(res_y)
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = transparent
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.render.image_settings.color_depth = "8"
    sc.render.image_settings.compression = 100
    sc.render.film_transparent = transparent
    try:
        sc.view_settings.view_transform = view_transform
        if look:
            sc.view_settings.look = look
    except Exception:
        sc.view_settings.view_transform = "Standard"
    sc.view_settings.exposure = film_exposure
    sc.display_settings.display_device = "sRGB"

    ee = sc.eevee
    for attr, val in (
        ("taa_render_samples", samples),
        ("use_shadows", True),
        ("use_raytracing", True),
        ("use_volumetric_shadows", False),
        ("shadow_ray_count", 2),
        ("shadow_step_count", 6),
        ("use_gtao", True),
        ("use_bloom", False),
        ("use_shadow_jitter_viewport", False),
    ):
        if hasattr(ee, attr):
            try:
                setattr(ee, attr, val)
            except Exception:
                pass
    return sc


def render_to(path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    return path


# ---------------------------------------------------------------- 材质

def _load_img(path):
    if os.path.exists(path):
        try:
            return bpy.data.images.load(path)
        except Exception:
            return None
    return None


def make_pbr(name, mat_key=None, base_color=(0.5, 0.5, 0.5), roughness=0.7,
             metallic=0.0, uv_scale=1.0, normal_strength=1.0, specular=0.5):
    """
    从下载的 CC0 贴图构建 PBR 材质；缺贴图时退化为纯色。
    mat_key 对应 assets/source/materials/<slug>/ 目录。
    """
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = (base_color[0], base_color[1], base_color[2], 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    for key in ("IOR", "Specular IOR Level"):
        if key in bsdf.inputs:
            bsdf.inputs[key].default_value = 1.45 if key == "IOR" else specular
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    if not mat_key:
        return mat

    slug_dir = os.path.join(MAT_DIR, material_slug(mat_key))
    if not os.path.isdir(slug_dir):
        print("[WARN] 材质目录缺失: %s (mat_key=%s) -> 使用纯色" % (slug_dir, mat_key))
        return mat

    files = os.listdir(slug_dir)
    diff = nor = rough = None
    for f in files:
        low = f.lower()
        if low.endswith("_diff.jpg"):
            diff = os.path.join(slug_dir, f)
        elif low.endswith("_nor_gl.jpg"):
            nor = os.path.join(slug_dir, f)
        elif low.endswith("_rough.jpg"):
            rough = os.path.join(slug_dir, f)

    tex_co = nt.nodes.new("ShaderNodeTexCoord")
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (uv_scale, uv_scale, uv_scale)
    nt.links.new(tex_co.outputs["UV"], mapping.inputs["Vector"])

    if diff:
        img = _load_img(diff)
        if img:
            t = nt.nodes.new("ShaderNodeTexImage")
            t.image = img
            t.interpolation = "Smart"
            nt.links.new(mapping.outputs["Vector"], t.inputs["Vector"])
            nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])

    if rough:
        img = _load_img(rough)
        if img:
            t = nt.nodes.new("ShaderNodeTexImage")
            t.image = img
            t.image.colorspace_settings.name = "Non-Color"
            nt.links.new(mapping.outputs["Vector"], t.inputs["Vector"])
            nt.links.new(t.outputs["Color"], bsdf.inputs["Roughness"])

    if nor:
        img = _load_img(nor)
        if img:
            t = nt.nodes.new("ShaderNodeTexImage")
            t.image = img
            t.image.colorspace_settings.name = "Non-Color"
            nt.links.new(mapping.outputs["Vector"], t.inputs["Vector"])
            nmap = nt.nodes.new("ShaderNodeNormalMap")
            nmap.inputs["Strength"].default_value = normal_strength
            nt.links.new(t.outputs["Color"], nmap.inputs["Color"])
            nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def add_grunge(mat, scale=8.0, amount=0.35, tint=(0.35, 0.30, 0.24)):
    """叠加程序化污渍/风化，打破贴图过于干净的感觉"""
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        return mat
    src = bsdf.inputs["Base Color"].links
    prev = src[0].from_socket if src else None

    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = scale
    noise.inputs["Detail"].default_value = 6.0
    noise.inputs["Roughness"].default_value = 0.6

    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.45
    ramp.color_ramp.elements[1].position = 0.72
    nt.links.new(noise.outputs["Fac"], ramp.inputs["Fac"])

    mix = nt.nodes.new("ShaderNodeMixRGB")
    mix.blend_type = "MIX"
    nt.links.new(ramp.outputs["Color"], mix.inputs["Fac"])
    mix.inputs["Color1"].default_value = (1.0, 1.0, 1.0, 1.0)
    mix.inputs["Color2"].default_value = (tint[0], tint[1], tint[2], 1.0)
    if prev:
        nt.links.new(prev, mix.inputs["Color1"])
    else:
        mix.inputs["Color1"].default_value = bsdf.inputs["Base Color"].default_value

    # Fac 越小越保留原色，乘以 amount 控制强度
    mult = nt.nodes.new("ShaderNodeMath")
    mult.operation = "MULTIPLY"
    mult.inputs[1].default_value = amount
    nt.links.new(ramp.outputs["Color"], mult.inputs[0])
    nt.links.new(mult.outputs["Value"], mix.inputs["Fac"])
    nt.links.new(mix.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


# ---------------------------------------------------------------- 几何辅助

def _new_obj(mesh, name):
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def box(name, size=(1.0, 1.0, 1.0), loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0),
        bevel=0.0, bevel_segments=2, mat=None, shade_smooth=False):
    """带倒角的立方体 —— 倒角是硬表面写实感的关键（真实物体没有绝对锐边）"""
    bpy.ops.mesh.primitive_cube_add(size=1.0)
    obj = bpy.context.object
    obj.name = name
    obj.scale = (size[0], size[1], size[2])
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.location = loc
    obj.rotation_euler = rot
    if bevel > 0.0:
        m = obj.modifiers.new("Bevel", "BEVEL")
        m.width = bevel
        m.segments = bevel_segments
        m.limit_method = "ANGLE"
        m.angle_limit = math.radians(40.0)
    if shade_smooth:
        for p in obj.data.polygons:
            p.use_smooth = True
        try:
            obj.data.set_sharp_from_angle(angle=math.radians(35.0))
        except Exception:
            pass
    if mat:
        obj.data.materials.append(mat)
    return obj


def cyl(name, radius=0.2, depth=1.0, loc=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0),
        verts=24, bevel=0.0, mat=None, shade_smooth=True):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth)
    obj = bpy.context.object
    obj.name = name
    obj.location = loc
    obj.rotation_euler = rot
    if bevel > 0.0:
        m = obj.modifiers.new("Bevel", "BEVEL")
        m.width = bevel
        m.segments = 2
        m.limit_method = "ANGLE"
        m.angle_limit = math.radians(40.0)
    if shade_smooth:
        for p in obj.data.polygons:
            p.use_smooth = True
        try:
            obj.data.set_sharp_from_angle(angle=math.radians(35.0))
        except Exception:
            pass
    if mat:
        obj.data.materials.append(mat)
    return obj


def sphere(name, radius=0.3, loc=(0.0, 0.0, 0.0), subdiv=3, mat=None, squash=1.0):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=subdiv, radius=radius)
    obj = bpy.context.object
    obj.name = name
    obj.location = loc
    if squash != 1.0:
        obj.scale = (1.0, 1.0, squash)
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    for p in obj.data.polygons:
        p.use_smooth = True
    if mat:
        obj.data.materials.append(mat)
    return obj


def rock(name, radius=0.35, loc=(0.0, 0.0, 0.0), seed=0, mat=None, squash=0.62):
    """不规则岩石：对低模球体做确定性随机顶点扰动，避免'塑料球'感"""
    obj = sphere(name, radius=radius, loc=loc, subdiv=2, mat=mat, squash=squash)
    import random
    rnd = random.Random(seed)
    for v in obj.data.vertices:
        f = 1.0 + rnd.uniform(-0.30, 0.30)
        v.co.x *= f
        v.co.y *= f
        v.co.z *= 1.0 + rnd.uniform(-0.18, 0.18)
    obj.data.update()
    return obj


def plane(name, size=1.0, loc=(0.0, 0.0, 0.0), mat=None):
    bpy.ops.mesh.primitive_plane_add(size=size, location=loc)
    obj = bpy.context.object
    obj.name = name
    if mat:
        obj.data.materials.append(mat)
    return obj


def join(objs, name):
    """合并为一对象，便于统一变换与导出"""
    objs = [o for o in objs if o is not None]
    if not objs:
        return None
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = name
    return obj
