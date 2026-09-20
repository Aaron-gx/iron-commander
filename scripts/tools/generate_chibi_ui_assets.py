"""
《铁血指挥官》Q版游戏级 UI 美术资产自动生成脚本
生成：
1. bg_chibi_hq.png (1920x1080 阳光明媚战地沙盘大厅全景壁纸)
2. btn_normal.png, btn_hover.png, btn_pressed.png, btn_disabled.png (64x64 九宫格高质感圆角立体游戏按钮)
3. panel_tactical.png (64x64 九宫格圆角半透明游戏底板)
"""

import os
import math
from PIL import Image, ImageDraw, ImageFilter

BASE_DIR = "e:/Learn/MeProject/2026.9.9-Zhanzheng/iron_commander"
UI_DIR = os.path.join(BASE_DIR, "assets", "ui")
SPRITES_DIR = os.path.join(BASE_DIR, "assets", "sprites")
os.makedirs(UI_DIR, exist_ok=True)

def create_rounded_rect_mask(w, h, radius):
    mask = Image.new("L", (w * 4, h * 4), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle([(0, 0), (w * 4 - 1, h * 4 - 1)], radius=radius * 4, fill=255)
    mask = mask.resize((w, h), Image.Resampling.LANCZOS)
    return mask

def generate_chibi_buttons():
    print("[UI-GEN] Generating Chibi Game Buttons...")
    w, h = 64, 64
    r = 10

    # 1. btn_normal: 皇家玩具蓝底 + 金黄立体边缘 + 顶层高光
    btn_normal = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    for y in range(h):
        factor = y / h
        # 渐变从皇家蓝到深海蓝
        cr = int(32 * (1 - factor) + 18 * factor)
        cg = int(95 * (1 - factor) + 52 * factor)
        cb = int(178 * (1 - factor) + 108 * factor)
        # 顶部高光
        if y < 4:
            cr = min(255, cr + 45)
            cg = min(255, cg + 45)
            cb = min(255, cb + 55)
        # 底部按压边缘
        elif y >= h - 4:
            cr = max(0, cr - 15)
            cg = max(0, cg - 15)
            cb = max(0, cb - 20)
        for x in range(w):
            btn_normal.putpixel((x, y), (cr, cg, cb, 255))

    mask = create_rounded_rect_mask(w, h, r)
    btn_normal.putalpha(mask)

    draw = ImageDraw.Draw(btn_normal)
    # 双层立体外框: 金黄边
    draw.rounded_rectangle([(1, 1), (w - 2, h - 2)], radius=r - 1, outline=(240, 195, 60, 255), width=2)
    draw.rounded_rectangle([(3, 3), (w - 4, h - 4)], radius=r - 3, outline=(80, 155, 240, 160), width=1)
    btn_normal.save(os.path.join(UI_DIR, "btn_normal.png"))

    # 2. btn_hover: 明亮天蓝 + 金光璀璨边框
    btn_hover = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    for y in range(h):
        factor = y / h
        cr = int(45 * (1 - factor) + 25 * factor)
        cg = int(120 * (1 - factor) + 68 * factor)
        cb = int(215 * (1 - factor) + 140 * factor)
        if y < 5:
            cr = min(255, cr + 55)
            cg = min(255, cg + 55)
            cb = min(255, cb + 40)
        for x in range(w):
            btn_hover.putpixel((x, y), (cr, cg, cb, 255))
    btn_hover.putalpha(mask)
    draw = ImageDraw.Draw(btn_hover)
    draw.rounded_rectangle([(1, 1), (w - 2, h - 2)], radius=r - 1, outline=(255, 225, 90, 255), width=2)
    draw.rounded_rectangle([(3, 3), (w - 4, h - 4)], radius=r - 3, outline=(120, 190, 255, 200), width=1)
    btn_hover.save(os.path.join(UI_DIR, "btn_hover.png"))

    # 3. btn_pressed: 凹陷深蓝 + 橙金内收边
    btn_pressed = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    for y in range(h):
        factor = y / h
        cr = int(18 * (1 - factor) + 26 * factor)
        cg = int(48 * (1 - factor) + 72 * factor)
        cb = int(95 * (1 - factor) + 130 * factor)
        if y < 4:
            cr = max(0, cr - 10)
            cg = max(0, cg - 10)
            cb = max(0, cb - 10)
        for x in range(w):
            btn_pressed.putpixel((x, y), (cr, cg, cb, 255))
    btn_pressed.putalpha(mask)
    draw = ImageDraw.Draw(btn_pressed)
    draw.rounded_rectangle([(1, 1), (w - 2, h - 2)], radius=r - 1, outline=(210, 160, 45, 255), width=2)
    btn_pressed.save(os.path.join(UI_DIR, "btn_pressed.png"))

    # 4. btn_disabled: 柔和圆角灰
    btn_disabled = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    for y in range(h):
        factor = y / h
        c = int(55 * (1 - factor) + 40 * factor)
        for x in range(w):
            btn_disabled.putpixel((x, y), (c, c, c + 5, 200))
    btn_disabled.putalpha(mask)
    draw = ImageDraw.Draw(btn_disabled)
    draw.rounded_rectangle([(1, 1), (w - 2, h - 2)], radius=r - 1, outline=(90, 95, 105, 180), width=1)
    btn_disabled.save(os.path.join(UI_DIR, "btn_disabled.png"))

    # 5. panel_tactical: 圆角半透明深蓝磨砂底座 + 暖金微细边
    panel = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    for y in range(h):
        factor = y / h
        cr = int(16 * (1 - factor) + 12 * factor)
        cg = int(26 * (1 - factor) + 20 * factor)
        cb = int(42 * (1 - factor) + 32 * factor)
        for x in range(w):
            panel.putpixel((x, y), (cr, cg, cb, 235))
    mask_panel = create_rounded_rect_mask(w, h, 12)
    panel.putalpha(mask_panel)
    draw = ImageDraw.Draw(panel)
    draw.rounded_rectangle([(1, 1), (w - 2, h - 2)], radius=11, outline=(195, 165, 95, 200), width=2)
    draw.rounded_rectangle([(3, 3), (w - 4, h - 4)], radius=9, outline=(45, 75, 115, 120), width=1)
    panel.save(os.path.join(UI_DIR, "panel_tactical.png"))

    print("[UI-GEN] Button and Panel assets generated successfully!")

def generate_chibi_hq_background():
    print("[UI-GEN] Generating 1920x1080 Chibi HQ Sandbox Wallpaper...")
    bw, bh = 1920, 1080
    bg = Image.new("RGBA", (bw, bh), (0, 0, 0, 255))
    draw = ImageDraw.Draw(bg)

    # 1. 顶部蔚蓝晴空向暖阳天光渐变
    for y in range(bh):
        factor = y / bh
        r = int(120 * (1 - factor) + 215 * factor)
        g = int(175 * (1 - factor) + 235 * factor)
        b = int(235 * (1 - factor) + 250 * factor)
        draw.line([(0, y), (bw, y)], fill=(r, g, b, 255))

    # 2. 远景温暖连绵小山脉剪影 (萌系圆润)
    hill1 = [
        (0, 520), (250, 470), (520, 510), (840, 460), (1160, 500),
        (1480, 450), (1760, 490), (bw, 470), (bw, bh), (0, bh)
    ]
    draw.polygon(hill1, fill=(160, 195, 215, 180))

    hill2 = [
        (0, 580), (320, 540), (680, 570), (1050, 530), (1420, 560),
        (1750, 525), (bw, 560), (bw, bh), (0, bh)
    ]
    draw.polygon(hill2, fill=(135, 175, 195, 220))

    # 3. 室内木纹战役指挥大沙盘桌台 (底部大梯形)
    table = [
        (100, 480), (bw - 100, 480), (bw + 200, bh), (-200, bh)
    ]
    draw.polygon(table, fill=(115, 82, 52, 255))
    # 木桌厚度与边框
    draw.line([(100, 480), (bw - 100, 480)], fill=(165, 125, 85, 255), width=6)

    # 4. 沙盘表面：铺设 Q 版等距草地网格
    tile_grass_p = os.path.join(SPRITES_DIR, "tiles", "ground", "tile_grass.png")
    tile_road_p  = os.path.join(SPRITES_DIR, "tiles", "ground", "tile_road.png")
    if os.path.exists(tile_grass_p) and os.path.exists(tile_road_p):
        tile_grass = Image.open(tile_grass_p).convert("RGBA")
        tile_road  = Image.open(tile_road_p).convert("RGBA")
        
        # 放大为 1.5 倍使沙盘更饱满
        gw, gh = int(64 * 1.6), int(32 * 1.6)
        tile_grass = tile_grass.resize((gw, gh), Image.Resampling.LANCZOS)
        tile_road  = tile_road.resize((gw, gh), Image.Resampling.LANCZOS)
        
        cols, rows = 14, 14
        origin_x = bw // 2 + 180 # 偏右侧，左侧留给主菜单大按钮
        origin_y = 440
        
        for r in range(rows):
            for c in range(cols):
                sx = origin_x + (c - r) * (gw // 2)
                sy = origin_y + (c + r) * (gh // 2)
                tile = tile_road if c == 6 or c == 7 else tile_grass
                bg.paste(tile, (sx - gw // 2, sy), tile)

    # 5. 在沙盘上摆放 Q 版战车与萌系松树
    tank_b_p = os.path.join(SPRITES_DIR, "units", "tank_blue.png")
    truck_b_p = os.path.join(SPRITES_DIR, "units", "truck_blue.png")
    ht_r_p = os.path.join(SPRITES_DIR, "units", "heavy_tank_red.png")
    tree_p = os.path.join(SPRITES_DIR, "tiles", "nature", "prop_tree.png")
    sandbag_p = os.path.join(SPRITES_DIR, "tiles", "forts", "fort_sandbag.png")

    def paste_sprite(path, scale, px, py):
        if os.path.exists(path):
            img = Image.open(path).convert("RGBA")
            iw, ih = int(img.width * scale), int(img.height * scale)
            img = img.resize((iw, ih), Image.Resampling.LANCZOS)
            bg.paste(img, (px - iw // 2, py - ih), img)

    # 蓝军方阵 (左中)
    paste_sprite(tank_b_p, 1.8, bw // 2 + 120, 680)
    paste_sprite(truck_b_p, 1.7, bw // 2 + 60, 640)
    paste_sprite(sandbag_p, 1.8, bw // 2 + 210, 710)

    # 树木林带 (后景与右侧)
    paste_sprite(tree_p, 1.8, bw // 2 + 190, 560)
    paste_sprite(tree_p, 1.7, bw // 2 + 250, 580)
    paste_sprite(tree_p, 1.9, bw // 2 + 320, 610)
    paste_sprite(tree_p, 1.8, bw - 280, 720)

    # 红方战车 (右前方对峙)
    paste_sprite(ht_r_p, 1.9, bw - 380, 790)

    # 6. 左侧主菜单区域加柔和的半透明暗角/蒙版，保证文字和按钮 100% 鲜明清晰
    menu_shade = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
    s_draw = ImageDraw.Draw(menu_shade)
    # 左侧向右渐变暗角
    for x in range(950):
        alpha = int(140 * (1 - x / 950) ** 1.5)
        s_draw.line([(x, 0), (x, bh)], fill=(12, 18, 28, alpha))
    bg = Image.alpha_composite(bg, menu_shade)

    out_bg = os.path.join(UI_DIR, "bg_chibi_hq.png")
    bg.save(out_bg)
    print(f"[UI-GEN] Generated 1920x1080 Chibi Wallpaper => {out_bg}")

if __name__ == "__main__":
    generate_chibi_buttons()
    generate_chibi_hq_background()
