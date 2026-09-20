"""
《铁血指挥官》现代军事战术 UI 核心资产生成器
复刻参考图中的高品质毛玻璃面板、流光按钮、矢量战术图标与新闻缩略图
"""

import os
import math
from PIL import Image, ImageDraw, ImageFilter

BASE_DIR = "e:/Learn/MeProject/2026.9.9-Zhanzheng/iron_commander"
UI_DIR = os.path.join(BASE_DIR, "assets", "ui")
BG_PATH = os.path.join(UI_DIR, "bg.png")

os.makedirs(UI_DIR, exist_ok=True)


def create_frosted_panel(size=(64, 64), bg_color=(10, 18, 28, 215), border_color=(42, 68, 96, 230), corner_r=5):
    """生成 9-slice 战术毛玻璃底座"""
    w, h = size
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    # 填充圆角矩形
    draw.rounded_rectangle([0, 0, w - 1, h - 1], radius=corner_r, fill=bg_color, outline=border_color, width=1)
    # 顶部 1px 细微高光
    draw.line([(corner_r, 1), (w - corner_r - 1, 1)], fill=(border_color[0] + 40, border_color[1] + 50, border_color[2] + 60, 180), width=1)
    return img


def create_button(size=(64, 64), state="normal", corner_r=4):
    """生成 9-slice 现代战术按钮"""
    w, h = size
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    if state == "normal":
        bg = (15, 24, 36, 220)
        border = (40, 68, 94, 230)
        draw.rounded_rectangle([0, 0, w - 1, h - 1], radius=corner_r, fill=bg, outline=border, width=1)
        # 上边缘微亮
        draw.line([(corner_r, 1), (w - corner_r - 1, 1)], fill=(70, 110, 150, 120), width=1)
    elif state == "hover":
        bg = (24, 42, 64, 240)
        border = (56, 216, 255, 255) # 亮青色外框
        draw.rounded_rectangle([0, 0, w - 1, h - 1], radius=corner_r, fill=bg, outline=border, width=1)
        # 青色内高光线
        draw.line([(corner_r, 1), (w - corner_r - 1, 1)], fill=(120, 235, 255, 200), width=1)
    elif state == "pressed":
        bg = (8, 14, 22, 245)
        border = (28, 98, 128, 240)
        draw.rounded_rectangle([0, 0, w - 1, h - 1], radius=corner_r, fill=bg, outline=border, width=1)
        draw.line([(corner_r, 1), (w - corner_r - 1, 1)], fill=(15, 45, 60, 150), width=1)
    elif state == "disabled":
        bg = (14, 20, 28, 160)
        border = (30, 42, 54, 160)
        draw.rounded_rectangle([0, 0, w - 1, h - 1], radius=corner_r, fill=bg, outline=border, width=1)

    return img


def create_hero_button(size=(128, 64), corner_r=5):
    """生成【开始战役】大号主英雄按钮"""
    w, h = size
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    bg = (18, 32, 50, 230)
    border = (70, 185, 240, 255) # 亮青蓝外框
    draw.rounded_rectangle([0, 0, w - 1, h - 1], radius=corner_r, fill=bg, outline=border, width=2)
    # 上下高光
    draw.line([(corner_r + 2, 2), (w - corner_r - 3, 2)], fill=(160, 235, 255, 240), width=1)
    return img


# ==================== 绘制现代精细战术图标 (48x48) ====================

def make_icon_delta():
    img = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    # 外层大三角
    pts_outer = [(24, 7), (41, 39), (7, 39)]
    draw.polygon(pts_outer, fill=(240, 248, 255, 255))
    # 内层切除几何镂空三角
    pts_inner = [(24, 19), (34, 37), (14, 37)]
    draw.polygon(pts_inner, fill=(0, 0, 0, 0))
    # 中心实心小倒三角
    pts_core = [(24, 33), (20, 25), (28, 25)]
    draw.polygon(pts_core, fill=(56, 216, 255, 255))
    return img


def make_icon_battle():
    """双步枪交错战术图标"""
    img = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    col = (235, 245, 255, 240)
    # 交叉斜线模拟步枪
    draw.line([(10, 10), (38, 38)], fill=col, width=3)
    draw.line([(38, 10), (10, 38)], fill=col, width=3)
    draw.rectangle([7, 7, 13, 13], fill=col)
    draw.rectangle([35, 7, 41, 13], fill=col)
    draw.rectangle([7, 35, 13, 41], fill=col)
    draw.rectangle([35, 35, 41, 41], fill=col)
    draw.ellipse([20, 20, 28, 28], outline=(56, 216, 255, 255), width=2)
    return img


def make_icon_history():
    """历史战役文档清单图标"""
    img = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    col = (235, 245, 255, 240)
    draw.rounded_rectangle([12, 8, 36, 40], radius=3, outline=col, width=2)
    draw.line([(17, 16), (31, 16)], fill=(56, 216, 255, 255), width=2)
    draw.line([(17, 23), (31, 23)], fill=col, width=2)
    draw.line([(17, 30), (27, 30)], fill=col, width=2)
    return img


def make_icon_random():
    """随机战斗战术 3D 骰子图标"""
    img = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    col = (235, 245, 255, 240)
    draw.rounded_rectangle([10, 10, 38, 38], radius=5, outline=col, width=2)
    cyan = (56, 216, 255, 255)
    draw.ellipse([15, 15, 19, 19], fill=cyan)
    draw.ellipse([29, 15, 33, 19], fill=cyan)
    draw.ellipse([22, 22, 26, 26], fill=(255, 255, 255, 255))
    draw.ellipse([15, 29, 19, 33], fill=cyan)
    draw.ellipse([29, 29, 33, 33], fill=cyan)
    return img


def make_icon_sandbox():
    """沙盒模式地形山峰图标"""
    img = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    col = (235, 245, 255, 240)
    draw.polygon([(24, 12), (37, 36), (11, 36)], outline=col, fill=(15, 35, 55, 180))
    draw.polygon([(34, 18), (43, 36), (25, 36)], outline=(56, 216, 255, 220), fill=(20, 45, 70, 140))
    draw.line([(7, 37), (43, 37)], fill=col, width=2)
    return img


def make_icon_hq():
    """指挥部军用基地图标"""
    img = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    col = (235, 245, 255, 240)
    draw.polygon([(10, 38), (10, 20), (15, 20), (15, 24), (21, 24), (21, 15), (27, 15), (27, 24), (33, 24), (33, 20), (38, 20), (38, 38)], outline=col, width=2)
    draw.rectangle([21, 28, 27, 38], fill=(56, 216, 255, 255))
    return img


def make_icon_settings():
    """齿轮图标"""
    img = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    col = (235, 245, 255, 240)
    cx, cy, r1 = 24, 24, 16
    draw.ellipse([cx - r1, cy - r1, cx + r1, cy + r1], outline=col, width=3)
    for deg in range(0, 360, 45):
        rad = math.radians(deg)
        x1 = cx + math.cos(rad) * 14
        y1 = cy + math.sin(rad) * 14
        x2 = cx + math.cos(rad) * 20
        y2 = cy + math.sin(rad) * 20
        draw.line([(x1, y1), (x2, y2)], fill=col, width=3)
    draw.ellipse([cx - 5, cy - 5, cx + 5, cy + 5], fill=(56, 216, 255, 255))
    return img


def make_icon_exit():
    """退出图标"""
    img = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    col = (235, 245, 255, 240)
    draw.line([(22, 10), (12, 10), (12, 38), (22, 38)], fill=col, width=2)
    draw.line([(18, 24), (36, 24)], fill=(56, 216, 255, 255), width=3)
    draw.polygon([(33, 18), (40, 24), (33, 30)], fill=(56, 216, 255, 255))
    return img


def make_icon_bell():
    img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    col = (220, 235, 250, 220)
    draw.polygon([(16, 6), (23, 20), (9, 20)], fill=col)
    draw.line([(7, 21), (25, 21)], fill=col, width=2)
    draw.ellipse([14, 23, 18, 26], fill=(56, 216, 255, 255))
    return img


def make_icon_mail():
    img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    col = (220, 235, 250, 220)
    draw.rectangle([6, 8, 26, 24], outline=col, width=2)
    draw.line([(6, 8), (16, 17), (26, 8)], fill=col, width=2)
    return img


def make_icon_screen():
    img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    col = (220, 235, 250, 220)
    draw.line([(6, 12), (6, 6), (12, 6)], fill=col, width=2)
    draw.line([(20, 6), (26, 6), (26, 12)], fill=col, width=2)
    draw.line([(6, 20), (6, 26), (12, 26)], fill=col, width=2)
    draw.line([(20, 26), (26, 26), (26, 20)], fill=col, width=2)
    return img


# ==================== 裁剪并处理实机微缩图 ====================

def crop_thumbnails(bg_img):
    w, h = bg_img.size
    # 1. 战役快速恢复缩略图 (第三章 · 黑晓防线) => 山地城堡与前线河道
    t_camp = bg_img.crop((int(w * 0.50), int(h * 0.15), int(w * 0.68), int(h * 0.42)))
    t_camp = t_camp.resize((220, 120), Image.Resampling.LANCZOS)
    t_camp.save(os.path.join(UI_DIR, "thumb_campaign.png"))

    # 2. 1.2 破晓行动更新 => 天空运输战机群
    t_upd = bg_img.crop((int(w * 0.48), int(h * 0.01), int(w * 0.62), int(h * 0.15)))
    t_upd = t_upd.resize((120, 75), Image.Resampling.LANCZOS)
    t_upd.save(os.path.join(UI_DIR, "thumb_update.png"))

    # 3. 联合演训行动 => 河滩步战装甲车
    t_evt = bg_img.crop((int(w * 0.55), int(h * 0.58), int(w * 0.68), int(h * 0.75)))
    t_evt = t_evt.resize((120, 75), Image.Resampling.LANCZOS)
    t_evt.save(os.path.join(UI_DIR, "thumb_event.png"))

    # 4. 制作团队一封信 => 远景要塞
    t_dev = bg_img.crop((int(w * 0.52), int(h * 0.22), int(w * 0.65), int(h * 0.38)))
    t_dev = t_dev.resize((120, 75), Image.Resampling.LANCZOS)
    t_dev.save(os.path.join(UI_DIR, "thumb_dev.png"))


def main():
    print("[UI ASSET GEN] Starting Generation of Modern Tactical Cyber UI Assets...")

    # 1. 面板与按钮切片
    create_frosted_panel(size=(64, 64), bg_color=(10, 18, 28, 215), border_color=(42, 68, 96, 230)).save(os.path.join(UI_DIR, "panel_tactical.png"))
    create_frosted_panel(size=(64, 64), bg_color=(12, 20, 32, 220), border_color=(36, 58, 80, 210)).save(os.path.join(UI_DIR, "panel_card.png"))

    create_button(state="normal").save(os.path.join(UI_DIR, "btn_normal.png"))
    create_button(state="hover").save(os.path.join(UI_DIR, "btn_hover.png"))
    create_button(state="pressed").save(os.path.join(UI_DIR, "btn_pressed.png"))
    create_button(state="disabled").save(os.path.join(UI_DIR, "btn_disabled.png"))
    create_hero_button().save(os.path.join(UI_DIR, "btn_hero.png"))

    # 2. 战术矢量图标
    make_icon_delta().save(os.path.join(UI_DIR, "icon_delta.png"))
    make_icon_battle().save(os.path.join(UI_DIR, "icon_battle.png"))
    make_icon_history().save(os.path.join(UI_DIR, "icon_history.png"))
    make_icon_random().save(os.path.join(UI_DIR, "icon_random.png"))
    make_icon_sandbox().save(os.path.join(UI_DIR, "icon_sandbox.png"))
    make_icon_hq().save(os.path.join(UI_DIR, "icon_hq.png"))
    make_icon_settings().save(os.path.join(UI_DIR, "icon_settings.png"))
    make_icon_exit().save(os.path.join(UI_DIR, "icon_exit.png"))

    make_icon_bell().save(os.path.join(UI_DIR, "icon_bell.png"))
    make_icon_mail().save(os.path.join(UI_DIR, "icon_mail.png"))
    make_icon_screen().save(os.path.join(UI_DIR, "icon_screen.png"))

    # 3. 缩略图
    if os.path.exists(BG_PATH):
        bg = Image.open(BG_PATH)
        crop_thumbnails(bg)
        print("[UI ASSET GEN] Thumbnails successfully cropped from bg.png")

    print("[UI ASSET GEN] All Modern Tactical UI Assets generated successfully!")


if __name__ == "__main__":
    main()
