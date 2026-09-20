"""
《铁血指挥官》Blender 3D Q版萌系军械图鉴与战术枪炮渲染管线 (精准装配·手办模型版)
风格：保留二战经典兵器构造（枪栓、防盾、双轮、驻锄、弹药箱），但比例更加圆润扎实、色彩生动明亮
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

def setup_render_engine(resolution=256):
    scene = bpy.context.scene
    scene.render.engine = 'BLENDER_EEVEE'
    scene.render.resolution_x = resolution
    scene.render.resolution_y = resolution
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = 'PNG'
    scene.render.image_settings.color_mode = 'RGBA'
    scene.render.image_settings.color_depth = '8'

def setup_studio_lighting():
    # 主阳光顶光 (模型摄影棚照明)
    key_data = bpy.data.lights.new(name="KeyLight", type='SUN')
    key_data.energy = 4.2
    key_data.color = (1.0, 0.98, 0.94)
    key_obj = bpy.data.objects.new(name="KeyLight", object_data=key_data)
    bpy.context.collection.objects.link(key_obj)
    key_obj.rotation_euler = (math.radians(50), math.radians(15), math.radians(45))

    # 冷白柔光反光
    fill_data = bpy.data.lights.new(name="FillLight", type='SUN')
    fill_data.energy = 2.4
    fill_data.color = (0.85, 0.92, 1.0)
    fill_obj = bpy.data.objects.new(name="FillLight", object_data=fill_data)
    bpy.context.collection.objects.link(fill_obj)
    fill_obj.rotation_euler = (math.radians(35), math.radians(-30), math.radians(-120))

    # 勾边轮廓高光
    rim_data = bpy.data.lights.new(name="RimLight", type='SUN')
    rim_data.energy = 3.2
    rim_data.color = (1.0, 1.0, 1.0)
    rim_obj = bpy.data.objects.new(name="RimLight", object_data=rim_data)
    bpy.context.collection.objects.link(rim_obj)
    rim_obj.rotation_euler = (math.radians(65), math.radians(0), math.radians(-165))

def setup_camera(cam_loc=(1.8, -2.5, 1.5), ortho_scale=1.5):
    cam_data = bpy.data.cameras.new(name="WeaponCamera")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = ortho_scale
    cam_obj = bpy.data.objects.new(name="WeaponCamera", object_data=cam_data)
    bpy.context.collection.objects.link(cam_obj)
    bpy.context.scene.camera = cam_obj
    
    cam_obj.location = cam_loc
    direction = mathutils.Vector((0, 0, 0.05)) - cam_obj.location
    rot_quat = direction.to_track_quat('-Z', 'Y')
    cam_obj.rotation_euler = rot_quat.to_euler()
    return cam_obj

def get_or_create_material(name, base_color, metallic=0.0, roughness=0.5):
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

def get_materials():
    return {
        "steel": get_or_create_material("Q_GunSteel", (0.24, 0.26, 0.30, 1.0), metallic=0.85, roughness=0.28),
        "dark_metal": get_or_create_material("Q_DarkMetal", (0.16, 0.17, 0.20, 1.0), metallic=0.75, roughness=0.38),
        "wood": get_or_create_material("Q_GunWood", (0.48, 0.26, 0.14, 1.0), metallic=0.0, roughness=0.45),
        "brass": get_or_create_material("Q_BrassGold", (0.98, 0.82, 0.18, 1.0), metallic=0.90, roughness=0.18),
        "camo_green": get_or_create_material("Q_CamoGreen", (0.28, 0.52, 0.28, 1.0), metallic=0.10, roughness=0.50),
        "rubber": get_or_create_material("Q_TireRubber", (0.12, 0.12, 0.14, 1.0), metallic=0.0, roughness=0.75),
    }

def make_cylinder(name, r, h, loc=(0,0,0), rot=(0,0,0), mat=None, parent=None):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=h, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    if mat:
        obj.data.materials.append(mat)
    if parent:
        obj.parent = parent
        obj.matrix_parent_inverse = parent.matrix_world.inverted()
    return obj

def make_box(name, size, loc=(0,0,0), rot=(0,0,0), mat=None, parent=None):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = size
    bpy.ops.object.transform_apply(scale=True)
    if mat:
        obj.data.materials.append(mat)
    if parent:
        obj.parent = parent
        obj.matrix_parent_inverse = parent.matrix_world.inverted()
    return obj

def make_cone(name, r1, r2, h, loc=(0,0,0), rot=(0,0,0), mat=None, parent=None):
    bpy.ops.mesh.primitive_cone_add(radius1=r1, radius2=r2, depth=h, location=loc, rotation=rot)
    obj = bpy.context.active_object
    obj.name = name
    if mat:
        obj.data.materials.append(mat)
    if parent:
        obj.parent = parent
        obj.matrix_parent_inverse = parent.matrix_world.inverted()
    return obj

# ==================== 1. Q 版栓动步枪 (Rifle) ====================

def build_rifle(mats):
    # 饱满圆润实木枪托
    make_box("Stock", (0.85, 0.055, 0.12), loc=(-0.12, 0, -0.01), mat=mats["wood"])
    make_box("ButtGrip", (0.30, 0.050, 0.15), loc=(-0.48, 0, -0.07), rot=(0, math.radians(14), 0), mat=mats["wood"])
    make_box("ButtPlate", (0.024, 0.052, 0.16), loc=(-0.62, 0, -0.11), rot=(0, math.radians(14), 0), mat=mats["brass"])

    # 钛钢机匣与拉机柄
    make_box("Receiver", (0.26, 0.058, 0.08), loc=(-0.04, 0, 0.05), mat=mats["steel"])
    make_cylinder("Bolt", 0.022, 0.20, loc=(-0.05, 0, 0.06), rot=(0, math.radians(90), 0), mat=mats["steel"])
    # 醒目可爱的圆球拉机柄
    make_cylinder("BoltStem", 0.009, 0.06, loc=(-0.09, 0.04, 0.06), rot=(math.radians(70), 0, 0), mat=mats["steel"])
    make_cylinder("BoltKnob", 0.020, 0.025, loc=(-0.09, 0.075, 0.04), mat=mats["brass"])

    # 粗壮枪管与刺刀卡榫准星
    make_cylinder("Barrel", 0.018, 0.82, loc=(0.46, 0, 0.06), rot=(0, math.radians(90), 0), mat=mats["steel"])
    make_cylinder("FrontBand", 0.024, 0.05, loc=(0.82, 0, 0.06), rot=(0, math.radians(90), 0), mat=mats["brass"])
    make_box("FrontSight", (0.016, 0.008, 0.03), loc=(0.84, 0, 0.09), mat=mats["steel"])
    make_box("RearSight", (0.07, 0.020, 0.025), loc=(0.08, 0, 0.10), mat=mats["steel"])

    # 扳机
    make_box("TriggerGuard", (0.09, 0.015, 0.05), loc=(-0.12, 0, -0.04), mat=mats["dark_metal"])
    make_box("Trigger", (0.010, 0.008, 0.03), loc=(-0.11, 0, -0.03), rot=(0, math.radians(-22), 0), mat=mats["brass"])

# ==================== 2. Q 版阵地重机枪 (HMG) ====================

def build_hmg(mats):
    zm = 0.22
    
    # 粗壮机匣与开孔散热套筒
    make_box("Receiver", (0.40, 0.13, 0.16), loc=(-0.06, 0, zm), mat=mats["steel"])
    make_box("Cover", (0.26, 0.14, 0.04), loc=(-0.02, 0, zm + 0.09), mat=mats["dark_metal"])
    make_cylinder("BarrelShroud", 0.055, 0.75, loc=(0.36, 0, zm), rot=(0, math.radians(90), 0), mat=mats["dark_metal"])
    make_cone("MuzzleCone", 0.062, 0.035, 0.11, loc=(0.76, 0, zm), rot=(0, math.radians(90), 0), mat=mats["brass"])

    # 双手木握把
    make_cylinder("GripL", 0.018, 0.15, loc=(-0.30, 0.08, zm), rot=(math.radians(90), 0, 0), mat=mats["wood"])
    make_cylinder("GripR", 0.018, 0.15, loc=(-0.30, -0.08, zm), rot=(math.radians(90), 0, 0), mat=mats["wood"])
    make_box("GripFrame", (0.030, 0.18, 0.04), loc=(-0.29, 0, zm), mat=mats["steel"])

    # 稳固云台立轴与三脚架
    hub_z = zm - 0.08
    make_cylinder("PivotHub", 0.045, 0.12, loc=(-0.04, 0, hub_z), mat=mats["steel"])
    apex = mathutils.Vector((-0.04, 0, hub_z - 0.04))
    
    foot_front = mathutils.Vector((0.34, 0, -0.10))
    dir_f = foot_front - apex
    make_cylinder("LegFront", 0.022, dir_f.length, loc=(apex + foot_front)*0.5, rot=dir_f.to_track_quat('Z', 'Y').to_euler(), mat=mats["dark_metal"])

    foot_l = mathutils.Vector((-0.28, 0.28, -0.10))
    dir_l = foot_l - apex
    make_cylinder("LegL", 0.022, dir_l.length, loc=(apex + foot_l)*0.5, rot=dir_l.to_track_quat('Z', 'Y').to_euler(), mat=mats["dark_metal"])

    foot_r = mathutils.Vector((-0.28, -0.28, -0.10))
    dir_r = foot_r - apex
    make_cylinder("LegR", 0.022, dir_r.length, loc=(apex + foot_r)*0.5, rot=dir_r.to_track_quat('Z', 'Y').to_euler(), mat=mats["dark_metal"])

    # 军绿弹药箱与金光闪闪弹链
    make_box("AmmoBox", (0.20, 0.13, 0.18), loc=(-0.04, 0.18, zm - 0.02), mat=mats["camo_green"])
    make_box("BrassBelt", (0.09, 0.10, 0.04), loc=(-0.04, 0.09, zm + 0.03), mat=mats["brass"])

# ==================== 3. Q 版反坦克火箭筒 (AT Rocket) ====================

def build_at_rocket(mats):
    # 短粗筒身与尾喇叭
    make_cylinder("Tube", 0.052, 0.95, loc=(0, 0, 0), rot=(0, math.radians(90), 0), mat=mats["camo_green"])
    make_cone("Exhaust", 0.082, 0.052, 0.15, loc=(-0.50, 0, 0), rot=(0, math.radians(-90), 0), mat=mats["dark_metal"])

    # 胖嘟嘟的超口径圆锥破甲弹头
    make_cylinder("WarheadNeck", 0.048, 0.10, loc=(0.50, 0, 0), rot=(0, math.radians(90), 0), mat=mats["dark_metal"])
    make_cylinder("WarheadBase", 0.095, 0.14, loc=(0.60, 0, 0), rot=(0, math.radians(90), 0), mat=mats["steel"])
    make_cone("WarheadNose", 0.095, 0.012, 0.18, loc=(0.74, 0, 0), rot=(0, math.radians(90), 0), mat=mats["dark_metal"])
    make_cylinder("WarheadFuze", 0.014, 0.05, loc=(0.85, 0, 0), rot=(0, math.radians(90), 0), mat=mats["brass"])

    # 双握把与肩垫
    make_box("PistolGrip", (0.040, 0.030, 0.13), loc=(0.08, 0, -0.09), rot=(0, math.radians(-14), 0), mat=mats["wood"])
    make_box("FrontGrip", (0.034, 0.028, 0.11), loc=(0.28, 0, -0.08), mat=mats["wood"])
    make_box("ShoulderPad", (0.18, 0.065, 0.04), loc=(-0.14, 0, -0.04), mat=mats["steel"])
    make_box("SightPost", (0.06, 0.030, 0.06), loc=(0.14, 0.045, 0.07), mat=mats["brass"])

# ==================== 4. Q 版中型迫击炮 (Mortar) ====================

def build_mortar(mats):
    elev = math.radians(48)
    tube_len = 0.80
    
    breech_pos = mathutils.Vector((-0.18, 0, 0.03))
    tube_dir = mathutils.Vector((math.cos(elev), 0, math.sin(elev)))
    tube_center = breech_pos + tube_dir * (tube_len * 0.5)
    muzzle_pos = breech_pos + tube_dir * tube_len
    rot_tube = (0, math.radians(90) - elev, 0)

    # 粗壮炮管
    make_cylinder("Tube", 0.062, tube_len, loc=tube_center, rot=rot_tube, mat=mats["dark_metal"])
    make_cylinder("MuzzleRing", 0.075, 0.07, loc=muzzle_pos, rot=rot_tube, mat=mats["steel"])
    make_cylinder("BreechCap", 0.078, 0.09, loc=breech_pos, rot=rot_tube, mat=mats["steel"])

    # 圆形座钣
    baseplate_loc = breech_pos + mathutils.Vector((-0.06, 0, -0.06))
    make_cylinder("Baseplate", 0.32, 0.06, loc=baseplate_loc, rot=(0, math.radians(15), 0), mat=mats["steel"])

    # 双脚架与高低机
    collar_pos = breech_pos + tube_dir * 0.40
    make_cylinder("Collar", 0.072, 0.07, loc=collar_pos, rot=rot_tube, mat=mats["steel"])
    screw_bottom = collar_pos - mathutils.Vector((0, 0, 0.16))
    make_cylinder("ElevScrew", 0.020, 0.18, loc=(collar_pos + screw_bottom)*0.5, mat=mats["brass"])

    foot_l = mathutils.Vector((screw_bottom.x + 0.02, 0.24, -0.08))
    foot_r = mathutils.Vector((screw_bottom.x + 0.02, -0.24, -0.08))
    dir_l = foot_l - screw_bottom
    dir_r = foot_r - screw_bottom
    make_cylinder("LegL", 0.020, dir_l.length, loc=(screw_bottom + foot_l)*0.5, rot=dir_l.to_track_quat('Z', 'Y').to_euler(), mat=mats["dark_metal"])
    make_cylinder("LegR", 0.020, dir_r.length, loc=(screw_bottom + foot_r)*0.5, rot=dir_r.to_track_quat('Z', 'Y').to_euler(), mat=mats["dark_metal"])

    # 旁边展示一颗可爱的胖炮弹
    shell_loc = mathutils.Vector((0.08, 0.30, -0.06))
    make_cylinder("ShellBody", 0.042, 0.16, loc=shell_loc, rot=(math.radians(90), 0, 0), mat=mats["camo_green"])
    make_cone("ShellNose", 0.042, 0.008, 0.09, loc=shell_loc + mathutils.Vector((0, -0.12, 0)), rot=(math.radians(-90), 0, 0), mat=mats["brass"])

# ==================== 5. Q 版野战重型榴弹炮 (Howitzer) ====================

def build_howitzer(mats):
    elev = math.radians(14)
    barrel_len = 1.15
    axle_pos = mathutils.Vector((0, 0, 0.16))
    
    breech_pos = axle_pos + mathutils.Vector((-0.16, 0, 0.08))
    make_box("Breech", (0.26, 0.18, 0.20), loc=breech_pos, rot=(0, -elev, 0), mat=mats["steel"])
    
    barrel_dir = mathutils.Vector((math.cos(elev), 0, math.sin(elev)))
    barrel_center = breech_pos + barrel_dir * (barrel_len * 0.5 + 0.08)
    muzzle_pos = breech_pos + barrel_dir * (barrel_len + 0.08)
    rot_barrel = (0, math.radians(90) - elev, 0)
    
    # 粗壮身管与大双室制退器
    make_cylinder("Barrel", 0.065, barrel_len, loc=barrel_center, rot=rot_barrel, mat=mats["dark_metal"])
    make_cylinder("MuzzleBrake", 0.098, 0.20, loc=muzzle_pos, rot=rot_barrel, mat=mats["steel"])
    
    # 紧贴身管下方的后坐机
    recoil_loc = breech_pos + barrel_dir * 0.35 - mathutils.Vector((0, 0, 0.065))
    make_cylinder("RecoilCylinder", 0.046, 0.55, loc=recoil_loc, rot=rot_barrel, mat=mats["steel"])

    # 萌系玩具防盾
    shield_pos = axle_pos + mathutils.Vector((-0.02, 0, 0.18))
    make_box("ShieldL", (0.032, 0.28, 0.44), loc=shield_pos + mathutils.Vector((0, 0.25, 0)), rot=(0, math.radians(-10), math.radians(8)), mat=mats["camo_green"])
    make_box("ShieldR", (0.032, 0.28, 0.44), loc=shield_pos + mathutils.Vector((0, -0.25, 0)), rot=(0, math.radians(-10), math.radians(-8)), mat=mats["camo_green"])
    make_box("ShieldTop", (0.032, 0.18, 0.15), loc=shield_pos + mathutils.Vector((-0.02, 0, 0.21)), mat=mats["camo_green"])

    # 大轮毂玩具巨轮 (带金黄轮芯)
    wheel_y = 0.42
    make_cylinder("Axle", 0.038, wheel_y * 2 + 0.12, loc=axle_pos, rot=(math.radians(90), 0, 0), mat=mats["steel"])
    make_cylinder("WheelL", 0.26, 0.11, loc=axle_pos + mathutils.Vector((0, wheel_y, 0)), rot=(math.radians(90), 0, 0), mat=mats["rubber"])
    make_cylinder("HubL", 0.14, 0.12, loc=axle_pos + mathutils.Vector((0, wheel_y, 0)), rot=(math.radians(90), 0, 0), mat=mats["brass"])
    make_cylinder("WheelR", 0.26, 0.11, loc=axle_pos + mathutils.Vector((0, -wheel_y, 0)), rot=(math.radians(90), 0, 0), mat=mats["rubber"])
    make_cylinder("HubR", 0.14, 0.12, loc=axle_pos + mathutils.Vector((0, -wheel_y, 0)), rot=(math.radians(90), 0, 0), mat=mats["brass"])

    # 双开箱型驻锄大架
    trail_origin = axle_pos + mathutils.Vector((-0.08, 0, -0.02))
    spade_l = mathutils.Vector((-0.82, 0.35, -0.06))
    spade_r = mathutils.Vector((-0.82, -0.35, -0.06))
    dir_tl = spade_l - trail_origin
    dir_tr = spade_r - trail_origin
    make_cylinder("TrailL", 0.040, dir_tl.length, loc=(trail_origin + spade_l)*0.5, rot=dir_tl.to_track_quat('Z', 'Y').to_euler(), mat=mats["camo_green"])
    make_cylinder("TrailR", 0.040, dir_tr.length, loc=(trail_origin + spade_r)*0.5, rot=dir_tr.to_track_quat('Z', 'Y').to_euler(), mat=mats["camo_green"])
    make_box("SpadeL", (0.12, 0.08, 0.05), loc=spade_l, mat=mats["dark_metal"])
    make_box("SpadeR", (0.12, 0.08, 0.05), loc=spade_r, mat=mats["dark_metal"])

# ==================== 执行全套批量渲染 ====================

def main():
    print("[PIPELINE] Starting Chibi Arsenal Generation...")
    
    output_dir = "e:/Learn/MeProject/2026.9.9-Zhanzheng/iron_commander/assets/sprites/weapons"
    model_dir = "e:/Learn/MeProject/2026.9.9-Zhanzheng/iron_commander/assets/models"
    os.makedirs(output_dir, exist_ok=True)
    os.makedirs(model_dir, exist_ok=True)

    weapons = [
        {"name": "weapon_rifle", "builder": build_rifle, "cam_loc": (0.1, -2.4, 0.8), "ortho": 1.95},
        {"name": "weapon_hmg", "builder": build_hmg, "cam_loc": (1.6, -2.2, 1.3), "ortho": 1.55},
        {"name": "weapon_at_rocket", "builder": build_at_rocket, "cam_loc": (0.15, -2.4, 0.8), "ortho": 1.90},
        {"name": "weapon_mortar", "builder": build_mortar, "cam_loc": (1.5, -2.2, 1.2), "ortho": 1.45},
        {"name": "weapon_howitzer", "builder": build_howitzer, "cam_loc": (1.8, -2.4, 1.3), "ortho": 1.95},
    ]

    for item in weapons:
        clear_scene()
        setup_render_engine(resolution=256)
        setup_studio_lighting()
        setup_camera(cam_loc=item["cam_loc"], ortho_scale=item["ortho"])
        mats = get_materials()
        
        print(f"[PIPELINE] Assembling & Rendering: {item['name']}...")
        item["builder"](mats)
        
        bpy.context.view_layer.update()
        
        file_path = os.path.join(output_dir, f"{item['name']}.png").replace('\\', '/')
        bpy.context.scene.render.filepath = file_path
        bpy.ops.render.render(write_still=True)
        print(f"[PIPELINE] Successfully Rendered => {file_path}")

    # 保存完整的 3D 兵工厂场景
    clear_scene()
    setup_studio_lighting()
    mats = get_materials()
    cam_data = bpy.data.cameras.new(name="SceneCam")
    cam_data.type = 'ORTHO'
    cam_data.ortho_scale = 3.6
    cam_obj = bpy.data.objects.new(name="SceneCam", object_data=cam_data)
    bpy.context.collection.objects.link(cam_obj)
    bpy.context.scene.camera = cam_obj
    cam_obj.location = (2.2, -3.8, 2.5)
    cam_obj.rotation_euler = (mathutils.Vector((0, 0, 0.1)) - cam_obj.location).to_track_quat('-Z', 'Y').to_euler()

    build_rifle(mats)
    build_hmg(mats)
    build_at_rocket(mats)
    build_mortar(mats)
    build_howitzer(mats)

    blend_path = os.path.join(model_dir, "weapons_arsenal.blend").replace('\\', '/')
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print(f"[PIPELINE] Saved Full 3D Arsenal to: {blend_path}")
    print("[PIPELINE] ALL 5 WEAPONS ASSEMBLED AND RENDERED!")

if __name__ == "__main__":
    main()