"""
铁血指挥官 — 地形瓦片渲染器（写实 PBR 版）

产出 64x32 的 2:1 等距菱形地面瓦片，直接替换 assets/sprites/tiles/ground/。
渲染使用 CC0 真实材质贴图 + 天空 HDRI 环境光 + 太阳阴影 + 表面微起伏，
取代原先的手绘色块瓦片。

在 Blender 内运行：
    blender --background --factory-startup --python gen_terrain.py
渲染结果（超采样大图）写入 build/terrain/，再由 assemble.py 降采样到 assets/。
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import art_lib as A

import bpy
import mathutils

SS = 4  # 超采样倍率：256x128 -> 64x32

BUILD_DIR = os.path.join(A.BASE_DIR, "build", "terrain")

# 地形 -> (材质目录, 每瓦片的贴图重复次数, 微起伏强度)
# 重复次数决定贴图在游戏尺度下的真实感：一块瓦片约等于 12~20 米地面
TERRAINS = {
    "plain":    ("plain", 1.9, 0.006),
    "grass":    ("grass", 2.2, 0.007),
    "forest":   ("forest", 1.8, 0.008),
    "hill":     ("hill", 2.0, 0.007),
    "highland": ("highland", 2.1, 0.008),
    "road":     ("road", 1.1, 0.002),
    "building": ("building", 1.4, 0.0025),
    "sand":     ("sand", 2.3, 0.0025),
}


def make_ground(mat_key, uv_scale, relief, size=1.0, subdiv=28, seed=7, scorch=0.0):
    """
    生成一块带微起伏的地面。平面尺寸必须恰为 1x1 世界单位，
    这样经等距投影后正好是一块 64x32 菱形瓦片（多出来的部分会填满矩形边角）。
    边缘一圈顶点的 Z 归零，保证与相邻瓦片无缝拼接。
    relief 控制起伏幅度（世界单位）：过大会在瓦片边界产生裂缝。
    """
    bpy.ops.mesh.primitive_grid_add(x_subdivisions=subdiv, y_subdivisions=subdiv, size=size)
    obj = bpy.context.object
    obj.name = "Ground"

    mat = A.make_pbr("G_" + mat_key, mat_key, uv_scale=uv_scale, normal_strength=1.7)
    if scorch > 0.0:
        A.add_grunge(mat, scale=3.0, amount=scorch, tint=(0.16, 0.14, 0.12))
    obj.data.materials.append(mat)

    # 各向同性微起伏：用 Blender 的 Clouds 噪声位移，避免手写正弦叠加产生的
    # 对角"X"形花纹（正弦项沿 x+y / x-y 成脊，在等距投影下会暴露成明显交叉）。
    # 位移后把最外圈顶点重新压回 0，保证相邻瓦片拼接处没有裂缝。
    if relief > 0.0:
        tex = bpy.data.textures.new("relief_%s" % mat_key, type="CLOUDS")
        tex.noise_scale = 0.30
        tex.noise_depth = 2
        mod = obj.modifiers.new("Relief", "DISPLACE")
        mod.texture = tex
        mod.strength = relief
        mod.mid_level = 0.5
        mod.texture_coords = "LOCAL"
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)

        half = size * 0.5
        eps = size / float(subdiv) * 1.5
        for v in obj.data.vertices:
            if abs(abs(v.co.x) - half) < eps or abs(abs(v.co.y) - half) < eps:
                v.co.z = 0.0
        obj.data.update()
    return obj


def render_tile(name, mat_key, uv_scale, relief, scorch=0.0, seed=7, roll_deg=0.0,
                sun_rot=(50.0, 0.0, -35.0), exposure=1.0):
    """渲染单块地面瓦片：正交相机恰好框住 1x1 世界单位 = 1 块菱形瓦片"""
    A.reset_scene()
    A.setup_world_hdri(strength=0.55, rotation_deg=roll_deg)
    A.setup_sun(rotation_deg=sun_rot, energy=4.2)
    A.setup_iso_camera(center=(0.0, 0.0, 0.0), span_w=A.SQRT2)
    A.setup_render(A.ISO_TILE_W * SS, A.ISO_TILE_H * SS, samples=64,
                   transparent=True, film_exposure=exposure)
    make_ground(mat_key, uv_scale, relief, seed=seed, scorch=scorch)
    return A.render_to(os.path.join(BUILD_DIR, name + ".png"))


def render_crater(name="crater", seed=11):
    """弹坑：凹陷的地面 + 焦土 + 翻出的碎石，作为战场景观点缀"""
    A.reset_scene()
    A.setup_world_hdri(strength=0.55)
    A.setup_sun(rotation_deg=(50.0, 0.0, -35.0), energy=4.2)
    A.setup_iso_camera(center=(0.0, 0.0, 0.0), span_w=A.SQRT2)
    A.setup_render(A.ISO_TILE_W * SS, A.ISO_TILE_H * SS, samples=64, transparent=True)

    # 基础地面
    mat = A.make_pbr("CraterGround", "crater", uv_scale=3.0, normal_strength=1.8)
    A.add_grunge(mat, scale=5.0, amount=0.5, tint=(0.13, 0.11, 0.10))
    bpy.ops.mesh.primitive_grid_add(x_subdivisions=30, y_subdivisions=30, size=1.0)
    g = bpy.context.object
    g.name = "CraterGround"
    g.data.materials.append(mat)
    half, eps = 0.5, 0.05
    for v in g.data.vertices:
        x, y = v.co.x, v.co.y
        if abs(abs(x) - half) < eps or abs(abs(y) - half) < eps:
            v.co.z = 0.0
            continue
        d = math.hypot(x, y)
        # 碗状凹陷 + 边缘隆起（抛土）
        bowl = -0.085 * math.exp(-(d * d) / 0.030)
        rim = 0.030 * math.exp(-((d - 0.22) ** 2) / 0.006)
        v.co.z = bowl + rim
    g.data.update()

    # 焦土：坑底的碎石
    import random
    rnd = random.Random(seed)
    mat_peb = A.make_pbr("CraterPebbles", "pebbles", uv_scale=2.0)
    bits = []
    for i in range(16):
        ang = rnd.uniform(0, math.tau)
        r = rnd.uniform(0.02, 0.30)
        bits.append(A.rock("bit%d" % i, radius=rnd.uniform(0.022, 0.055),
                           loc=(math.cos(ang) * r, math.sin(ang) * r,
                                -0.085 * math.exp(-(r * r) / 0.030) + 0.007),
                           seed=seed * 31 + i, mat=mat_peb, squash=0.6))
    return A.render_to(os.path.join(BUILD_DIR, name + ".png"))


def render_water(name="water", seed=5):
    """水面：深色水体 + 太阳镜面高光，游戏内仍会叠加动态波纹"""
    A.reset_scene()
    A.setup_world_hdri(strength=0.55)
    A.setup_sun(rotation_deg=(50.0, 0.0, -35.0), energy=4.6)
    A.setup_iso_camera(center=(0.0, 0.0, 0.0), span_w=A.SQRT2)
    A.setup_render(A.ISO_TILE_W * SS, A.ISO_TILE_H * SS, samples=96, transparent=True)

    # 水：低粗糙度 + 轻微法线扰动 -> 写实镜面反射
    mat = bpy.data.materials.new("Water")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = (0.045, 0.115, 0.145, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.06
    bsdf.inputs["Metallic"].default_value = 0.0
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 6.0
    noise.inputs["Detail"].default_value = 8.0
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.14
    nt.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])

    bpy.ops.mesh.primitive_grid_add(x_subdivisions=40, y_subdivisions=40, size=1.0)
    w = bpy.context.object
    w.name = "Water"
    w.data.materials.append(mat)
    half, eps = 0.5, 0.04
    for v in w.data.vertices:
        x, y = v.co.x, v.co.y
        if abs(abs(x) - half) < eps or abs(abs(y) - half) < eps:
            v.co.z = 0.0
            continue
        v.co.z = 0.0
    w.data.update()
    return A.render_to(os.path.join(BUILD_DIR, name + ".png"))


def main():
    os.makedirs(BUILD_DIR, exist_ok=True)
    made = []

    for key, (mat_key, uv, relief) in TERRAINS.items():
        # 道路与混凝土地面不该有明显起伏
        scorch = 0.10 if key in ("plain", "sand", "hill", "highland") else 0.0
        p = render_tile("tile_" + key, mat_key, uv, relief, scorch=scorch,
                        seed=hash(key) % 97)
        made.append(p)
        print("[TERRAIN] %s -> %s" % (key, p))

    made.append(render_crater())
    made.append(render_water())
    print("\n[TERRAIN] 完成 %d 张，输出目录 %s" % (len(made), BUILD_DIR))


if __name__ == "__main__":
    main()
