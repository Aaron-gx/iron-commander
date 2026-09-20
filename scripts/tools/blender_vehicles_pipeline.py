"""
《铁血指挥官》Blender 3D Q版萌系军武装甲战车自动化建模与 2.5D 等距渲染流水线
风格特点：
- 类似《高级战争 Advance Wars》、《合金弹头 Metal Slug》、《Tiny Metal》
- 胖萌短宽车身、大头身比圆润炮塔、粗壮主炮、加大加圆玩具负重轮、积木厚履带
- 蓝方：高饱和度皇家玩具蓝 (#2472c8) + 米白/亮金高光装饰
- 红方：明快亮眼珊瑚橘红 (#e64c3c) + 焦糖红亮色装饰
- 支持 8 款战车贴图批量渲染与 armored_fleet.blend 场景打包
"""

import bpy
import math
import os
import mathutils

def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for mesh in list(bpy.data.meshes):
        bpy.data.meshes.remove(mesh, do_unlink=True)
    for mat in list(bpy.data.materials):
        bpy.data.materials.remove(mat, do_unlink=True)

def setup_render_engine(res_w=96, res_h=84):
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
    # 主阳光 (模拟西北方向明朗手办顶光)
    key_data = bpy.data.lights.new(name="SunKey", type='SUN')
    key_data.energy = 4.0
    key_data.color = (1.0, 0.98, 0.94)
    key_obj = bpy.data.objects.new(name="SunKey", object_data=key_data)
    bpy.context.collection.objects.link(key_obj)
    key_obj.rotation_euler = (math.radians(52), math.radians(22), math.radians(38))

    # 辅光 (冷蓝柔和漫射反光)
    fill_data = bpy.data.lights.new(name="SunFill", type='SUN')
    fill_data.energy = 2.2
    fill_data.color = (0.82, 0.92, 1.0)
    fill_obj = bpy.data.objects.new(name="SunFill", object_data=fill_data)
    bpy.context.collection.objects.link(fill_obj)
    fill_obj.rotation_euler = (math.radians(30), math.radians(-35), math.radians(-125))

    # 轮廓反射光 (勾勒 Q 坦圆润轮廓边缘)
    rim_data = bpy.data.lights.new(name="SunRim", type='SUN')
    rim_data.energy = 2.6
    rim_data.color = (1.0, 1.0, 1.0)
    rim_obj = bpy.data.objects.new(name="SunRim", object_data=rim_data)
    bpy.context.collection.objects.link(rim_obj)
    rim_obj.rotation_euler = (math.radians(65), math.radians(0), math.radians(-160))

def setup_iso_camera(ortho_scale=2.0):
    cam_data = bpy.data.cameras.new(name="IsoCamera")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = ortho_scale
    cam_obj = bpy.data.objects.new(name="IsoCamera", object_data=cam_data)
    bpy.context.collection.objects.link(cam_obj)
    bpy.context.scene.camera = cam_obj

    # 2.5D 正交等距经典视角：仰角 32°，水平角 -45°
    dist = 6.0
    elev = math.radians(32)
    azim = math.radians(-45)
    
    x = dist * math.cos(elev) * math.sin(azim)
    y = -dist * math.cos(elev) * math.cos(azim)
    z = dist * math.sin(elev)
    cam_obj.location = (x, y, z + 0.16)
    
    direction = mathutils.Vector((0, 0, 0.25)) - cam_obj.location
    rot_quat = direction.to_track_quat('-Z', 'Y')
    cam_obj.rotation_euler = rot_quat.to_euler()
    return cam_obj

# ==================== Q 版手办级装甲涂装与机械材质 ====================

def get_mat(name, base_color, metallic=0.08, roughness=0.38):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        if "Base Color" in bsdf.inputs:
            bsdf.inputs["Base Color"].default_value = base_color
        if "Metallic" in bsdf.inputs:
            bsdf.inputs["Metallic"].default_value = metallic
        if "Roughness" in bsdf.inputs:
            bsdf.inputs["Roughness"].default_value = roughness
    return mat

def get_vehicle_materials(is_blue=True):
    if is_blue:
        # 蓝方：高饱和度皇家玩具蓝 + 亮天蓝高光
        armor_col = (0.14, 0.45, 0.82, 1.0)
        armor_hi  = (0.32, 0.64, 0.98, 1.0)
    else:
        # 红方：明快亮眼珊瑚橘红 + 焦糖红高光
        armor_col = (0.88, 0.28, 0.22, 1.0)
        armor_hi  = (0.96, 0.44, 0.36, 1.0)

    return {
        "armor": get_mat("Q_Armor_" + ("B" if is_blue else "R"), armor_col, metallic=0.08, roughness=0.38),
        "armor_hi": get_mat("Q_ArmorHi_" + ("B" if is_blue else "R"), armor_hi, metallic=0.08, roughness=0.32),
        "track_dark": get_mat("Q_TreadsDark", (0.16, 0.17, 0.20, 1.0), metallic=0.60, roughness=0.55),
        "wheel_hub": get_mat("Q_WheelHub", (0.24, 0.26, 0.30, 1.0), metallic=0.50, roughness=0.45),
        "gun_steel": get_mat("Q_GunSteel", (0.16, 0.18, 0.22, 1.0), metallic=0.85, roughness=0.28),
        "accent_yellow": get_mat("Q_Yellow", (0.98, 0.82, 0.15, 1.0), metallic=0.10, roughness=0.30),
        "accent_white": get_mat("Q_White", (0.95, 0.95, 0.96, 1.0), metallic=0.05, roughness=0.35),
        "canopy": get_mat("Q_Canopy", (0.28, 0.55, 0.35, 1.0) if is_blue else (0.75, 0.58, 0.28, 1.0), metallic=0.0, roughness=0.75),
        "rubber": get_mat("Q_Rubber", (0.10, 0.10, 0.12, 1.0), metallic=0.0, roughness=0.75),
        "wood_plank": get_mat("Q_Wood", (0.52, 0.34, 0.18, 1.0), metallic=0.0, roughness=0.55),
    }

# ==================== 基础建模工具 ====================

def make_box(name, size, loc=(0,0,0), rot=(0,0,0), mat=None):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = size
    bpy.ops.object.transform_apply(scale=True)
    if mat:
        obj.data.materials.append(mat)
    return obj

def make_cylinder(name, r, h, loc=(0,0,0), rot=(0,0,0), mat=None):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=h, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    if mat:
        obj.data.materials.append(mat)
    return obj

# ==================== 1. Q 版轻型侦察坦克 (Chibi Light Tank) ====================

def build_light_tank(mats):
    # 短宽圆润小巧车体 (长1.05, 宽0.88, 高0.40)
    make_box("LT_Hull", (1.05, 0.88, 0.40), loc=(0, 0, 0.30), mat=mats["armor"])
    # 萌萌的倾斜首上装甲
    make_box("LT_Glacis", (0.32, 0.82, 0.30), loc=(0.42, 0, 0.26), rot=(0, math.radians(-32), 0), mat=mats["armor_hi"])
    # 车头大圆车灯 (明黄色)
    make_cylinder("LT_LightL", 0.06, 0.08, loc=(0.52, 0.32, 0.36), rot=(0, math.radians(90), 0), mat=mats["accent_yellow"])
    make_cylinder("LT_LightR", 0.06, 0.08, loc=(0.52, -0.32, 0.36), rot=(0, math.radians(90), 0), mat=mats["accent_yellow"])

    # 左右玩具积木粗履带
    track_y = 0.48
    make_box("LT_TrackL", (1.18, 0.20, 0.36), loc=(0, track_y, 0.20), mat=mats["track_dark"])
    make_box("LT_TrackR", (1.18, 0.20, 0.36), loc=(0, -track_y, 0.20), mat=mats["track_dark"])
    
    # 3个超大可爱负重轮 (加大直径，圆润玩具轮)
    for i in range(3):
        wx = -0.36 + i * 0.36
        make_cylinder(f"LT_WheelL_{i}", 0.16, 0.22, loc=(wx, track_y, 0.18), rot=(math.radians(90), 0, 0), mat=mats["wheel_hub"])
        make_cylinder(f"LT_WheelR_{i}", 0.16, 0.22, loc=(wx, -track_y, 0.18), rot=(math.radians(90), 0, 0), mat=mats["wheel_hub"])
        # 轮芯凸起小黄轴承
        make_cylinder(f"LT_CapL_{i}", 0.05, 0.24, loc=(wx, track_y, 0.18), rot=(math.radians(90), 0, 0), mat=mats["accent_yellow"])
        make_cylinder(f"LT_CapR_{i}", 0.05, 0.24, loc=(wx, -track_y, 0.18), rot=(math.radians(90), 0, 0), mat=mats["accent_yellow"])

    # 大头身比炮塔 (长0.68, 宽0.65, 高0.36)
    make_box("LT_Turret", (0.68, 0.65, 0.36), loc=(-0.04, 0, 0.60), mat=mats["armor"])
    # 炮塔上方圆鼓鼓车长塔
    make_cylinder("LT_Cupola", 0.18, 0.14, loc=(-0.14, 0, 0.82), mat=mats["armor_hi"])
    make_cylinder("LT_Hatch", 0.12, 0.04, loc=(-0.14, 0, 0.90), mat=mats["accent_yellow"])

    # 粗短可爱的 37mm 机关火炮 (略粗管径，前段带圆环制退器)
    make_cylinder("LT_Gun", 0.042, 0.58, loc=(0.50, 0, 0.60), rot=(0, math.radians(90), 0), mat=mats["gun_steel"])
    make_cylinder("LT_Muzzle", 0.065, 0.10, loc=(0.78, 0, 0.60), rot=(0, math.radians(90), 0), mat=mats["gun_steel"])
    make_box("LT_Mantlet", (0.14, 0.32, 0.24), loc=(0.26, 0, 0.60), mat=mats["armor_hi"])
    # 炮塔侧面白色战术条纹
    make_box("LT_StripeL", (0.35, 0.02, 0.10), loc=(-0.04, 0.33, 0.60), mat=mats["accent_white"])
    make_box("LT_StripeR", (0.35, 0.02, 0.10), loc=(-0.04, -0.33, 0.60), mat=mats["accent_white"])

# ==================== 2. Q 版中型主力坦克 (Chibi Medium Tank) ====================

def build_medium_tank(mats):
    # 饱满稳重的短宽底盘 (长1.25, 宽1.05, 高0.44)
    make_box("MT_Hull", (1.25, 1.05, 0.44), loc=(0, 0, 0.32), mat=mats["armor"])
    # 大倾角圆润首上装甲
    make_box("MT_Glacis", (0.42, 1.00, 0.34), loc=(0.48, 0, 0.28), rot=(0, math.radians(-35), 0), mat=mats["armor_hi"])
    
    # 车前双圆大头灯与装甲防撞杆
    make_cylinder("MT_LightL", 0.07, 0.09, loc=(0.60, 0.38, 0.38), rot=(0, math.radians(90), 0), mat=mats["accent_yellow"])
    make_cylinder("MT_LightR", 0.07, 0.09, loc=(0.60, -0.38, 0.38), rot=(0, math.radians(90), 0), mat=mats["accent_yellow"])

    # 左右圆角履带挡泥板
    make_box("MT_FenderL", (1.35, 0.24, 0.08), loc=(0, 0.58, 0.40), mat=mats["armor_hi"])
    make_box("MT_FenderR", (1.35, 0.24, 0.08), loc=(0, -0.58, 0.40), mat=mats["armor_hi"])
    # 侧挂小工具箱与备用油桶
    make_box("MT_Toolbox", (0.28, 0.16, 0.16), loc=(-0.25, 0.58, 0.48), mat=mats["track_dark"])
    make_cylinder("MT_Canister", 0.10, 0.22, loc=(-0.25, -0.58, 0.48), rot=(0, math.radians(90), 0), mat=mats["accent_yellow"])

    # 左右重型玩具履带
    track_y = 0.58
    make_box("MT_TrackL", (1.35, 0.24, 0.42), loc=(0, track_y, 0.21), mat=mats["track_dark"])
    make_box("MT_TrackR", (1.35, 0.24, 0.42), loc=(0, -track_y, 0.21), mat=mats["track_dark"])

    # 4个圆滚滚大负重轮
    for i in range(4):
        wx = -0.48 + i * 0.32
        make_cylinder(f"MT_WheelL_{i}", 0.18, 0.26, loc=(wx, track_y, 0.19), rot=(math.radians(90), 0, 0), mat=mats["wheel_hub"])
        make_cylinder(f"MT_WheelR_{i}", 0.18, 0.26, loc=(wx, -track_y, 0.19), rot=(math.radians(90), 0, 0), mat=mats["wheel_hub"])
        make_cylinder(f"MT_CapL_{i}", 0.06, 0.28, loc=(wx, track_y, 0.19), rot=(math.radians(90), 0, 0), mat=mats["accent_yellow"])
        make_cylinder(f"MT_CapR_{i}", 0.06, 0.28, loc=(wx, -track_y, 0.19), rot=(math.radians(90), 0, 0), mat=mats["accent_yellow"])

    # 饱满圆润主力大炮塔 (长0.85, 宽0.80, 高0.42)
    make_box("MT_Turret", (0.85, 0.80, 0.42), loc=(-0.06, 0, 0.68), mat=mats["armor"])
    # 顶部车长指挥塔
    make_cylinder("MT_Cupola", 0.22, 0.16, loc=(-0.22, -0.16, 0.94), mat=mats["armor_hi"])
    make_cylinder("MT_Hatch", 0.14, 0.04, loc=(-0.22, -0.16, 1.03), mat=mats["accent_yellow"])
    
    # 75mm 粗壮威力主炮 + 粗大圆筒制退器 + 霸气弧形防盾
    make_cylinder("MT_Gun", 0.055, 0.85, loc=(0.65, 0, 0.68), rot=(0, math.radians(90), 0), mat=mats["gun_steel"])
    make_box("MT_Mantlet", (0.18, 0.42, 0.28), loc=(0.32, 0, 0.68), mat=mats["armor_hi"])
    make_cylinder("MT_MuzzleBrake", 0.088, 0.15, loc=(1.05, 0, 0.68), rot=(0, math.radians(90), 0), mat=mats["gun_steel"])
    
    # 炮塔侧面明亮白色徽标带
    make_box("MT_StripeL", (0.45, 0.02, 0.12), loc=(-0.06, 0.41, 0.68), mat=mats["accent_white"])
    make_box("MT_StripeR", (0.45, 0.02, 0.12), loc=(-0.06, -0.41, 0.68), mat=mats["accent_white"])

# ==================== 3. Q 版重型突破坦克 (Chibi Heavy Tank) ====================

def build_heavy_tank(mats):
    # 胖虎式超厚重方形车体 (长1.40, 宽1.25, 高0.50)
    make_box("HT_Hull", (1.40, 1.25, 0.50), loc=(0, 0, 0.36), mat=mats["armor"])
    # 超厚首上防护斜甲
    make_box("HT_Glacis", (0.45, 1.20, 0.38), loc=(0.54, 0, 0.32), rot=(0, math.radians(-28), 0), mat=mats["armor_hi"])
    # 驾驶员防护视窗与同轴机枪孔
    make_box("HT_Visor", (0.08, 0.24, 0.10), loc=(0.68, -0.22, 0.44), mat=mats["gun_steel"])
    make_cylinder("HT_BowGun", 0.022, 0.16, loc=(0.68, 0.24, 0.44), rot=(0, math.radians(90), 0), mat=mats["gun_steel"])

    # 左右超宽积木装甲履带与重防护侧裙
    track_y = 0.68
    make_box("HT_TrackL", (1.52, 0.30, 0.46), loc=(0, track_y, 0.23), mat=mats["track_dark"])
    make_box("HT_TrackR", (1.52, 0.30, 0.46), loc=(0, -track_y, 0.23), mat=mats["track_dark"])
    make_box("HT_SkirtL", (1.38, 0.06, 0.32), loc=(0, track_y + 0.16, 0.32), mat=mats["armor"])
    make_box("HT_SkirtR", (1.38, 0.06, 0.32), loc=(0, -track_y - 0.16, 0.32), mat=mats["armor"])

    # 5个密集重型双排大负重轮
    for i in range(5):
        wx = -0.56 + i * 0.28
        make_cylinder(f"HT_WheelL_{i}", 0.19, 0.32, loc=(wx, track_y, 0.20), rot=(math.radians(90), 0, 0), mat=mats["wheel_hub"])
        make_cylinder(f"HT_WheelR_{i}", 0.19, 0.32, loc=(wx, -track_y, 0.20), rot=(math.radians(90), 0, 0), mat=mats["wheel_hub"])
        make_cylinder(f"HT_CapL_{i}", 0.07, 0.34, loc=(wx, track_y, 0.20), rot=(math.radians(90), 0, 0), mat=mats["accent_yellow"])
        make_cylinder(f"HT_CapR_{i}", 0.07, 0.34, loc=(wx, -track_y, 0.20), rot=(math.radians(90), 0, 0), mat=mats["accent_yellow"])

    # 超大威武胖炮塔 (长1.05, 宽0.98, 高0.46)
    make_box("HT_Turret", (1.05, 0.98, 0.46), loc=(-0.06, 0, 0.76), mat=mats["armor"])
    make_cylinder("HT_Cupola", 0.24, 0.18, loc=(-0.25, -0.22, 1.04), mat=mats["armor_hi"])
    # 炮塔后方圆角杂物大储藏箱
    make_box("HT_Bustle", (0.32, 0.78, 0.32), loc=(-0.60, 0, 0.74), mat=mats["armor"])

    # 88mm 粗壮巨炮 + 夸张的双室圆筒重炮口制退器
    make_cylinder("HT_Gun", 0.072, 1.05, loc=(0.80, 0, 0.76), rot=(0, math.radians(90), 0), mat=mats["gun_steel"])
    make_box("HT_Mantlet", (0.24, 0.52, 0.34), loc=(0.42, 0, 0.76), mat=mats["armor_hi"])
    # 巨大的双室圆柱制退器 (萌化夸张)
    make_cylinder("HT_Brake", 0.115, 0.22, loc=(1.30, 0, 0.76), rot=(0, math.radians(90), 0), mat=mats["gun_steel"])
    
    # 炮塔双侧白色战术粗条纹
    make_box("HT_StripeL", (0.50, 0.02, 0.15), loc=(-0.06, 0.50, 0.76), mat=mats["accent_white"])
    make_box("HT_StripeR", (0.50, 0.02, 0.15), loc=(-0.06, -0.50, 0.76), mat=mats["accent_white"])

    # 车尾双联可爱圆胖排气管
    make_cylinder("HT_ExhaustL", 0.07, 0.36, loc=(-0.72, 0.32, 0.50), rot=(0, 0, 0), mat=mats["track_dark"])
    make_cylinder("HT_ExhaustR", 0.07, 0.36, loc=(-0.72, -0.32, 0.50), rot=(0, 0, 0), mat=mats["track_dark"])

# ==================== 4. Q 版野战后勤补给卡车 (Chibi Supply Truck) ====================

def build_supply_truck(mats):
    # 敦厚紧凑车架 (长1.40, 宽0.70)
    make_box("Truck_Chassis", (1.40, 0.65, 0.18), loc=(0, 0, 0.24), mat=mats["track_dark"])

    # 萌系圆头卡车驾驶室
    make_box("Truck_Cab", (0.55, 0.85, 0.56), loc=(0.32, 0, 0.56), mat=mats["armor"])
    make_box("Truck_Hood", (0.35, 0.68, 0.38), loc=(0.68, 0, 0.46), mat=mats["armor_hi"])
    # 进气格栅与金属厚防撞保险杠
    make_box("Truck_Grille", (0.04, 0.52, 0.28), loc=(0.86, 0, 0.45), mat=mats["track_dark"])
    make_box("Truck_Bumper", (0.08, 0.92, 0.10), loc=(0.89, 0, 0.22), mat=mats["gun_steel"])
    # 两个大圆金黄车头灯 (超醒目可爱)
    make_cylinder("Truck_LightL", 0.08, 0.08, loc=(0.86, 0.32, 0.45), rot=(0, math.radians(90), 0), mat=mats["accent_yellow"])
    make_cylinder("Truck_LightR", 0.08, 0.08, loc=(0.86, -0.32, 0.45), rot=(0, math.radians(90), 0), mat=mats["accent_yellow"])
    # 前倾挡风玻璃
    make_box("Truck_Windshield", (0.04, 0.72, 0.24), loc=(0.58, 0, 0.68), rot=(0, math.radians(-14), 0), mat=mats["gun_steel"])

    # 后方木质货斗
    make_box("Truck_Bed", (0.85, 0.90, 0.08), loc=(-0.35, 0, 0.38), mat=mats["wood_plank"])
    make_box("Truck_GateL", (0.85, 0.05, 0.28), loc=(-0.35, 0.43, 0.52), mat=mats["wood_plank"])
    make_box("Truck_GateR", (0.85, 0.05, 0.28), loc=(-0.35, -0.43, 0.52), mat=mats["wood_plank"])
    make_box("Truck_GateBack", (0.05, 0.90, 0.28), loc=(-0.78, 0, 0.52), mat=mats["wood_plank"])

    # 饱满鼓起的气囊式货厢雨篷
    make_box("Truck_Canopy", (0.82, 0.88, 0.42), loc=(-0.35, 0, 0.72), mat=mats["canopy"])

    # 4个胖嘟嘟橡胶越野轮胎 (轮毂带明黄轴盖)
    wheel_y = 0.45
    for wx, name in [(0.52, "Front"), (-0.45, "Rear")]:
        make_cylinder(f"WheelL_{name}", 0.22, 0.16, loc=(wx, wheel_y, 0.22), rot=(math.radians(90), 0, 0), mat=mats["rubber"])
        make_cylinder(f"WheelR_{name}", 0.22, 0.16, loc=(wx, -wheel_y, 0.22), rot=(math.radians(90), 0, 0), mat=mats["rubber"])
        make_cylinder(f"CapL_{name}", 0.07, 0.18, loc=(wx, wheel_y, 0.22), rot=(math.radians(90), 0, 0), mat=mats["accent_yellow"])
        make_cylinder(f"CapR_{name}", 0.07, 0.18, loc=(wx, -wheel_y, 0.22), rot=(math.radians(90), 0, 0), mat=mats["accent_yellow"])

    # 货厢侧面挂载的可爱圆鼓鼓备胎
    make_cylinder("SpareTire", 0.20, 0.12, loc=(-0.35, 0.51, 0.50), rot=(0, math.radians(90), 0), mat=mats["rubber"])

# ==================== 执行全量批量渲染 ====================

def main():
    print("[VEHICLES-PIPELINE] Starting Chibi Armored Fleet 3D Modeling & Rendering...")

    output_dir = "e:/Learn/MeProject/2026.9.9-Zhanzheng/iron_commander/assets/sprites/units"
    model_dir = "e:/Learn/MeProject/2026.9.9-Zhanzheng/iron_commander/assets/models"
    os.makedirs(output_dir, exist_ok=True)
    os.makedirs(model_dir, exist_ok=True)

    vehicles = [
        {"name_prefix": "light_tank", "builder": build_light_tank, "ortho": 1.95},
        {"name_prefix": "tank", "builder": build_medium_tank, "ortho": 2.25},
        {"name_prefix": "heavy_tank", "builder": build_heavy_tank, "ortho": 2.55},
        {"name_prefix": "truck", "builder": build_supply_truck, "ortho": 2.25},
    ]

    for v in vehicles:
        for is_blue in [True, False]:
            team_suffix = "_blue" if is_blue else "_red"
            file_name = f"{v['name_prefix']}{team_suffix}.png"
            file_path = os.path.join(output_dir, file_name).replace('\\', '/')

            clear_scene()
            setup_render_engine(res_w=96, res_h=84)
            setup_lighting()
            setup_iso_camera(ortho_scale=v["ortho"])
            mats = get_vehicle_materials(is_blue=is_blue)

            print(f"[VEHICLES-PIPELINE] Building & Rendering Chibi {file_name}...")
            v["builder"](mats)

            bpy.context.view_layer.update()
            bpy.context.scene.render.filepath = file_path
            bpy.ops.render.render(write_still=True)
            print(f"[VEHICLES-PIPELINE] Output => {file_path}")

    # 保存完整的 Q 版机械化装甲编队 3D 工程文件
    clear_scene()
    setup_lighting()
    mats_blue = get_vehicle_materials(is_blue=True)
    
    cam_data = bpy.data.cameras.new(name="FleetCam")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = 5.2
    cam_obj = bpy.data.objects.new(name="FleetCam", object_data=cam_data)
    bpy.context.collection.objects.link(cam_obj)
    bpy.context.scene.camera = cam_obj
    cam_obj.location = (-4.0, -4.0, 3.8)
    cam_obj.rotation_euler = (mathutils.Vector((0, 0, 0.2)) - cam_obj.location).to_track_quat('-Z', 'Y').to_euler()

    build_light_tank(mats_blue)
    build_medium_tank(mats_blue)
    build_heavy_tank(mats_blue)
    build_supply_truck(mats_blue)

    blend_path = os.path.join(model_dir, "armored_fleet.blend").replace('\\', '/')
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print(f"[VEHICLES-PIPELINE] Saved Chibi Armored Fleet 3D Project to: {blend_path}")
    print("[VEHICLES-PIPELINE] ALL CHIBI VEHICLES SUCCESSFULLY GENERATED & RENDERED!")

if __name__ == "__main__":
    main()