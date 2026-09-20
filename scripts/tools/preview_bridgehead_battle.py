"""
黑晓防线 · 桥头堡突击实战战场与现代战术战斗 HUD 1080P 高清渲染图生成器
"""

import math
import os
from PIL import Image, ImageDraw, ImageFont

BASE_DIR = "e:/Learn/MeProject/2026.9.9-Zhanzheng/iron_commander"
UI_DIR = os.path.join(BASE_DIR, "assets", "ui")
SPRITES_DIR = os.path.join(BASE_DIR, "assets", "sprites")
OUT_PATH = os.path.join(BASE_DIR, "assets", "ui", "battle_bridgehead_preview.png")


def draw_9slice(canvas, tex, box, m=8):
    bx, by, bw, bh = box
    tw, th = tex.width, tex.height
    c_tl = tex.crop((0, 0, m, m))
    c_tr = tex.crop((tw - m, 0, tw, m))
    c_bl = tex.crop((0, th - m, m, th))
    c_br = tex.crop((tw - m, th - m, tw, th))
    c_t = tex.crop((m, 0, tw - m, m)).resize((bw - 2 * m, m), Image.Resampling.BILINEAR)
    c_b = tex.crop((m, th - m, tw - m, th)).resize((bw - 2 * m, m), Image.Resampling.BILINEAR)
    c_l = tex.crop((0, m, m, th - m)).resize((m, bh - 2 * m), Image.Resampling.BILINEAR)
    c_r = tex.crop((tw - m, m, tw, th - m)).resize((m, bh - 2 * m), Image.Resampling.BILINEAR)
    c_c = tex.crop((m, m, tw - m, th - m)).resize((bw - 2 * m, bh - 2 * m), Image.Resampling.BILINEAR)

    canvas.paste(c_tl, (bx, by), c_tl)
    canvas.paste(c_tr, (bx + bw - m, by), c_tr)
    canvas.paste(c_bl, (bx, by + bh - m), c_bl)
    canvas.paste(c_br, (bx + bw - m, by + bh - m), c_br)
    canvas.paste(c_t, (bx + m, by), c_t)
    canvas.paste(c_b, (bx + m, by + bh - m), c_b)
    canvas.paste(c_l, (bx, by + m), c_l)
    canvas.paste(c_r, (bx + bw - m, by + m), c_r)
    canvas.paste(c_c, (bx + m, by + m), c_c)


def iso_to_screen(tx, ty, origin_x=960, origin_y=280, half_w=40, half_h=20):
    sx = origin_x + (tx - ty) * half_w
    sy = origin_y + (tx + ty) * half_h
    return sx, sy


def main():
    W, H = 1920, 1080
    canvas = Image.new("RGBA", (W, H), (14, 22, 32, 255))
    draw = ImageDraw.Draw(canvas)

    # 载入 UI 切片
    panel_tex = Image.open(os.path.join(UI_DIR, "panel_tactical.png")).convert("RGBA")
    card_tex = Image.open(os.path.join(UI_DIR, "panel_card.png")).convert("RGBA")
    btn_tex = Image.open(os.path.join(UI_DIR, "btn_normal.png")).convert("RGBA")
    btn_hover_tex = Image.open(os.path.join(UI_DIR, "btn_hover.png")).convert("RGBA")
    btn_hero_tex = Image.open(os.path.join(UI_DIR, "btn_hero.png")).convert("RGBA")

    # 字体
    f_title = ImageFont.truetype("C:/Windows/Fonts/msyhbd.ttc", 20)
    f_bold = ImageFont.truetype("C:/Windows/Fonts/msyhbd.ttc", 15)
    f_reg = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 13)
    f_sm = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 11)
    f_xs = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 10)
    f_time = ImageFont.truetype("C:/Windows/Fonts/msyhbd.ttc", 18)

    # ==================== 1. 绘制 2.5D 等距渡河战场 ====================
    # 渐变天空与远景山脉
    for y in range(400):
        t = y / 400.0
        r = int(18 * (1 - t) + 26 * t)
        g = int(32 * (1 - t) + 48 * t)
        b = int(48 * (1 - t) + 68 * t)
        draw.line([(0, y), (W, y)], fill=(r, g, b, 255))

    # 远山轮廓
    mountains = [
        [(0, 320), (280, 240), (520, 290), (780, 220), (1050, 280), (1350, 210), (1680, 270), (1920, 230), (1920, 420), (0, 420)],
        [(0, 350), (320, 290), (640, 340), (960, 270), (1280, 330), (1600, 280), (1920, 320), (1920, 440), (0, 440)],
    ]
    draw.polygon(mountains[0], fill=(22, 38, 54, 255))
    draw.polygon(mountains[1], fill=(28, 48, 66, 255))

    # 绘制网格地面瓦片 (从北到南)
    hw, hh = 38, 19
    ox, oy = 960, 210
    map_w, map_h = 28, 22

    # 地形类型判定
    for d in range(map_w + map_h - 1):
        min_x = max(0, d - (map_h - 1))
        max_x = min(map_w - 1, d)
        for tx in range(min_x, max_x + 1):
            ty = d - tx
            sx, sy = iso_to_screen(tx, ty, ox, oy, hw, hh)

            is_river = (13 <= tx <= 15)
            is_main_bridge = (12 <= tx <= 16 and 9 <= ty <= 11)
            is_north_bridge = (13 <= tx <= 16 and 4 <= ty <= 5)
            is_south_bridge = (13 <= tx <= 16 and 16 <= ty <= 17)
            is_bridge = is_main_bridge or is_north_bridge or is_south_bridge
            is_road = (ty == 10) or (ty == 5 and tx >= 6) or (ty == 16 and tx >= 6) or (tx == 6 and 4 <= ty <= 18) or (tx == 20 and 4 <= ty <= 18)
            is_west = (tx < 13)
            is_east = (tx > 15)

            # 瓦片菱形顶点
            diamond = [
                (sx, sy - hh),
                (sx + hw, sy),
                (sx, sy + hh),
                (sx - hw, sy),
            ]

            if is_bridge:
                # 桥墩
                pier = [
                    (sx - hw * 0.4, sy + hh * 0.5),
                    (sx + hw * 0.4, sy + hh * 0.5),
                    (sx + hw * 0.4, sy + hh * 0.5 + 14),
                    (sx - hw * 0.4, sy + hh * 0.5 + 14),
                ]
                draw.polygon(pier, fill=(35, 42, 52, 255))
                # 桥面
                draw.polygon(diamond, fill=(58, 68, 80, 255))
                draw.polygon(diamond, outline=(85, 98, 115, 255))
                # 道路标线
                draw.line([(sx - 8, sy - 4), (sx + 8, sy + 4)], fill=(235, 195, 60, 230), width=2)
            elif is_river:
                # 河流水面
                wave_shift = int(math.sin(tx * 2.1 + ty * 1.4) * 3)
                draw.polygon(diamond, fill=(28, 76, 108, 255))
                draw.polygon(diamond, outline=(36, 92, 128, 120))
                # 水面波纹
                draw.line([(sx - 10, sy + wave_shift), (sx + 8, sy + wave_shift + 2)], fill=(75, 160, 205, 160), width=1)
            elif is_road:
                draw.polygon(diamond, fill=(88, 82, 74, 255))
                draw.polygon(diamond, outline=(110, 102, 92, 140))
            elif is_west:
                # 西岸开阔地与高地
                if (tx + ty) % 5 == 0:
                    draw.polygon(diamond, fill=(68, 105, 54, 255))  # 草地
                elif (tx + ty) % 7 == 0:
                    draw.polygon(diamond, fill=(82, 118, 65, 255))  # 高地
                else:
                    draw.polygon(diamond, fill=(60, 95, 48, 255))
                draw.polygon(diamond, outline=(48, 76, 38, 80))
            else:
                # 东岸要塞群地面 (灰褐色战备工事地表)
                if (tx + ty) % 4 == 0:
                    draw.polygon(diamond, fill=(72, 76, 68, 255))
                else:
                    draw.polygon(diamond, fill=(62, 66, 58, 255))
                draw.polygon(diamond, outline=(45, 48, 42, 100))

            # 东岸战壕与工事
            if is_east and tx == 17 and (8 <= ty <= 13):
                # 战壕深槽
                trench_box = [
                    (sx - 14, sy - 6), (sx + 14, sy - 6),
                    (sx + 10, sy + 6), (sx - 10, sy + 6)
                ]
                draw.polygon(trench_box, fill=(24, 22, 18, 255))
                draw.polygon(trench_box, outline=(90, 80, 65, 255))

            # 东岸 B 桥头堡永备混凝土碉堡
            if tx == 19 and ty == 10:
                b_pts = [
                    (sx - 24, sy - 10), (sx, sy - 24), (sx + 24, sy - 10),
                    (sx + 24, sy + 14), (sx, sy + 28), (sx - 24, sy + 14)
                ]
                draw.polygon(b_pts, fill=(95, 102, 112, 255))
                draw.polygon(b_pts, outline=(140, 150, 165, 255), width=2)
                # 射击孔
                draw.rectangle([sx - 12, sy, sx + 12, sy + 6], fill=(18, 20, 24, 255))
                # 雷达天线
                draw.line([(sx, sy - 24), (sx, sy - 42)], fill=(180, 195, 210, 255), width=2)
                draw.ellipse([sx - 6, sy - 48, sx + 6, sy - 36], outline=(200, 215, 230, 255), width=1)

    # ==================== 2. 绘制战役单位与战术标记 ====================
    # 蓝方突击集群
    units_blue = [
        {"name": "先锋中坦", "tx": 14.8, "ty": 10.0, "type": "tank", "hp": 0.95},
        {"name": "2号中坦", "tx": 11.5, "ty": 10.0, "type": "tank", "hp": 1.0},
        {"name": "步兵战车", "tx": 10.2, "ty": 9.2, "type": "apc", "hp": 0.88},
        {"name": "步枪尖刀班", "tx": 13.6, "ty": 10.8, "type": "inf", "hp": 0.90},
        {"name": "反坦克班", "tx": 11.8, "ty": 11.2, "type": "inf", "hp": 1.0},
    ]
    # 红方要塞守军
    units_red = [
        {"name": "要塞守备中坦", "tx": 18.2, "ty": 10.0, "type": "tank", "hp": 0.82},
        {"name": "巡逻轻型战车", "tx": 21.0, "ty": 8.0, "type": "tank", "hp": 1.0},
        {"name": "桥头重机枪组", "tx": 17.0, "ty": 9.0, "type": "mg", "hp": 0.75},
        {"name": "要塞反坦克组", "tx": 17.0, "ty": 11.2, "type": "at", "hp": 0.90},
        {"name": "核心机枪堡垒", "tx": 20.0, "ty": 12.0, "type": "mg", "hp": 1.0},
    ]

    # 绘制行军战术虚线 (从 2号中坦指向桥头堡)
    p1 = iso_to_screen(14.8, 10.0, ox, oy, hw, hh)
    p2 = iso_to_screen(18.2, 10.0, ox, oy, hw, hh)
    for step in range(0, 100, 8):
        t0 = step / 100.0
        t1 = min(1.0, (step + 4) / 100.0)
        x0 = p1[0] + (p2[0] - p1[0]) * t0
        y0 = p1[1] + (p2[1] - p1[1]) * t0
        x1 = p1[0] + (p2[0] - p1[0]) * t1
        y1 = p1[1] + (p2[1] - p1[1]) * t1
        draw.line([(x0, y0), (x1, y1)], fill=(56, 216, 255, 180), width=2)
    # 目标落点圈
    draw.ellipse([p2[0] - 14, p2[1] - 7, p2[0] + 14, p2[1] + 7], outline=(56, 216, 255, 230), width=2)

    # 绘制友军单位
    for u in units_blue:
        ux, uy = iso_to_screen(u["tx"], u["ty"], ox, oy, hw, hh)
        # 脚底阴影
        draw.ellipse([ux - 20, uy - 4, ux + 20, uy + 8], fill=(12, 16, 20, 110))
        # 坦克/载具剪影体素
        if u["type"] == "tank":
            draw.rounded_rectangle([ux - 18, uy - 18, ux + 18, uy + 2], radius=4, fill=(54, 98, 142, 255), outline=(120, 180, 235, 255), width=2)
            draw.rectangle([ux - 8, uy - 24, ux + 8, uy - 14], fill=(70, 120, 170, 255))
            draw.line([(ux + 4, uy - 19), (ux + 26, uy - 19)], fill=(160, 210, 255, 255), width=3)  # 主炮
        elif u["type"] == "apc":
            draw.rounded_rectangle([ux - 16, uy - 15, ux + 16, uy + 2], radius=4, fill=(48, 88, 128, 255), outline=(100, 160, 215, 255), width=2)
        else:
            # 步兵班组
            draw.circle((ux, uy - 10), 7, fill=(70, 130, 185, 255), outline=(140, 195, 245, 255))
            draw.rectangle([ux - 5, uy - 3, ux + 5, uy + 4], fill=(45, 85, 125, 255))

        # 头顶现代战术倒三角指示 (电光青蓝)
        ty = uy - 34
        tri = [(ux - 6, ty - 6), (ux + 6, ty - 6), (ux, ty)]
        draw.polygon(tri, fill=(56, 216, 255, 240))
        draw.polygon(tri, outline=(15, 35, 55, 255), width=1)

        # 选中高亮光环 (对先锋中坦)
        if u["name"] == "先锋中坦":
            halo = [(ux - 8, ty - 8), (ux + 8, ty - 8), (ux, ty + 2), (ux - 8, ty - 8)]
            draw.line(halo, fill=(255, 255, 255, 240), width=1)
            # 地面选中等距环
            sel_ring = [(ux, uy - 14), (ux + 28, uy), (ux, uy + 14), (ux - 28, uy), (ux, uy - 14)]
            draw.line(sel_ring, fill=(56, 216, 255, 220), width=2)

        # 血条
        draw.rectangle([ux - 16, uy - 26, ux + 16, uy - 23], fill=(20, 24, 28, 200))
        draw.rectangle([ux - 16, uy - 26, ux - 16 + int(32 * u["hp"]), uy - 23], fill=(56, 216, 255, 255))

    # 绘制敌军单位
    for u in units_red:
        ux, uy = iso_to_screen(u["tx"], u["ty"], ox, oy, hw, hh)
        draw.ellipse([ux - 20, uy - 4, ux + 20, uy + 8], fill=(12, 16, 20, 110))
        if u["type"] == "tank":
            draw.rounded_rectangle([ux - 18, uy - 18, ux + 18, uy + 2], radius=4, fill=(135, 52, 45, 255), outline=(225, 110, 95, 255), width=2)
            draw.rectangle([ux - 8, uy - 24, ux + 8, uy - 14], fill=(160, 65, 55, 255))
            draw.line([(ux - 4, uy - 19), (ux - 24, uy - 19)], fill=(245, 140, 125, 255), width=3)  # 面向西开炮
        elif u["type"] == "mg":
            draw.circle((ux, uy - 8), 6, fill=(145, 55, 45, 255), outline=(235, 125, 110, 255))
            draw.line([(ux, uy - 8), (ux - 12, uy - 6)], fill=(220, 220, 220, 255), width=2)
        else:
            draw.circle((ux, uy - 8), 6, fill=(145, 55, 45, 255), outline=(235, 125, 110, 255))

        # 头顶现代战术倒三角指示 (战术赤红)
        ty = uy - 32
        tri = [(ux - 6, ty - 6), (ux + 6, ty - 6), (ux, ty)]
        draw.polygon(tri, fill=(255, 77, 77, 240))
        draw.polygon(tri, outline=(45, 15, 15, 255), width=1)

        # 敌军血条
        draw.rectangle([ux - 16, uy - 24, ux + 16, uy - 21], fill=(20, 24, 28, 200))
        draw.rectangle([ux - 16, uy - 24, ux - 16 + int(32 * u["hp"]), uy - 21], fill=(255, 77, 77, 255))

    # ==================== 3. 绘制现代战术 HUD ====================

    # --- A. 顶部长条战术状态坞 ---
    draw_9slice(canvas, panel_tex, (0, 0, W, 54), m=8)
    draw.line([(0, 0), (W, 0)], fill=(56, 216, 255, 240), width=2)

    # 暂停与撤退按钮
    draw_9slice(canvas, btn_tex, (14, 10, 110, 34), m=6)
    draw.text((26, 18), "|| 战术暂停", font=f_bold, fill=(240, 245, 250, 255))

    draw_9slice(canvas, btn_tex, (132, 10, 110, 34), m=6)
    draw.text((144, 18), "< 退出部署", font=f_bold, fill=(240, 245, 250, 255))

    # 战役大标题
    draw.text((258, 17), "[黑晓防线 · 桥头堡突击实战]", font=f_title, fill=(56, 216, 255, 255))

    # 作战时间
    draw.text((640, 17), "03:42", font=f_time, fill=(255, 255, 255, 255))

    # 红蓝战力对比条
    draw.text((720, 20), "战力态势", font=f_sm, fill=(160, 185, 210, 255))
    draw.rectangle([780, 22, 900, 32], fill=(235, 75, 75, 230))  # 红方
    draw.rectangle([780, 22, 852, 32], fill=(56, 216, 255, 255))  # 蓝方 60%

    # 核心目标提示
    draw.text((925, 18), "目标：强渡大河，攻克东岸 B 桥头堡 (敌军剩余 7)", font=f_bold, fill=(245, 195, 65, 255))

    # 军衔与天候
    draw.text((1380, 18), "军衔: 连长 ★240/300", font=f_reg, fill=(230, 240, 250, 255))
    draw.text((1540, 18), "天候: 晴朗 (全视距)", font=f_reg, fill=(170, 200, 225, 255))

    # 视角控制组
    draw_9slice(canvas, btn_tex, (1680, 10, 38, 34), m=6)
    draw.text((1692, 18), "<-", font=f_bold, fill=(220, 235, 250, 255))
    draw_9slice(canvas, btn_tex, (1724, 10, 38, 34), m=6)
    draw.text((1736, 18), "O", font=f_bold, fill=(220, 235, 250, 255))
    draw_9slice(canvas, btn_tex, (1768, 10, 38, 34), m=6)
    draw.text((1780, 18), "->", font=f_bold, fill=(220, 235, 250, 255))

    draw_9slice(canvas, btn_hover_tex, (1816, 10, 92, 34), m=6)
    draw.text((1826, 18), "指南 [H]", font=f_bold, fill=(255, 235, 140, 255))

    # --- B. 左上角：战区作战目标卡片 ---
    draw_9slice(canvas, card_tex, (14, 66, 310, 120), m=8)
    draw.rectangle([24, 76, 78, 94], fill=(22, 54, 85, 230), outline=(56, 216, 255, 200))
    draw.text((29, 78), "战区主线", font=f_xs, fill=(56, 216, 255, 255))
    draw.text((86, 77), "◆ 作战目标 (OBJECTIVES)", font=f_bold, fill=(255, 255, 255, 255))

    draw.text((24, 102), "1. 突破大河天堑，强渡东岸 B 桥头堡 [突破成功]", font=f_sm, fill=(65, 225, 120, 255))
    draw.text((24, 122), "2. 摧毁敌桥头堡碉堡防线与巡逻集群 (剩余 7)", font=f_sm, fill=(225, 235, 245, 255))
    draw.text((24, 142), "3. 保全我方重型装甲突击主力 (>50%)", font=f_sm, fill=(225, 235, 245, 255))

    # --- C. 右上角：北辰 AI 战术参谋通讯舱 ---
    draw_9slice(canvas, card_tex, (W - 400, 66, 386, 120), m=8)
    draw.ellipse([W - 388, 79, W - 380, 87], fill=(50, 235, 100, 255))
    draw.text((W - 372, 76), "北辰 AI 战术参谋 (LIVE COMMS)", font=f_bold, fill=(56, 216, 255, 255))
    comm_msg = "“雷达锁定：东岸 B 桥头堡构筑有反坦克地堡与深壕！\n中路大桥已铺设战备通道，指挥突击集群快速穿插，\n引导重型炮火 [W] 实施区域轰炸！”"
    draw.text((W - 388, 98), comm_msg, font=f_sm, fill=(215, 235, 255, 255))

    # --- D. 左下角：小地图战术雷达 ---
    draw_9slice(canvas, panel_tex, (14, H - 200, 200, 186), m=8)
    draw.rectangle([22, H - 192, 206, H - 22], fill=(16, 26, 36, 255), outline=(56, 216, 255, 120))
    # 小地图河流与大桥
    draw.line([(100, H - 192), (114, H - 22)], fill=(32, 85, 120, 255), width=14)
    draw.line([(96, H - 107), (118, H - 107)], fill=(85, 95, 110, 255), width=6)  # 中央大桥
    # 蓝红单位点
    draw.ellipse([88, H - 110, 94, H - 104], fill=(56, 216, 255, 255))
    draw.ellipse([105, H - 110, 111, H - 104], fill=(56, 216, 255, 255))
    draw.ellipse([128, H - 110, 134, H - 104], fill=(255, 77, 77, 255))
    draw.ellipse([145, H - 130, 151, H - 124], fill=(255, 77, 77, 255))
    draw.text((30, H - 186), "RADAR 战术雷达", font=f_xs, fill=(56, 216, 255, 200))

    # --- E. 中下部：选中单位名片与 F1~F5 快速命令栏 ---
    draw_9slice(canvas, panel_tex, (226, H - 146, 920, 132), m=8)
    # 头像框
    draw.rectangle([240, H - 134, 330, H - 26], fill=(20, 35, 52, 255), outline=(56, 216, 255, 180), width=2)
    draw.text((254, H - 85), "MEDIUM\n TANK", font=f_bold, fill=(120, 180, 240, 255))

    # 单位信息
    draw.text((345, H - 134), "中型坦克 · 1号装甲先锋", font=f_title, fill=(255, 255, 255, 255))
    draw.text((540, H - 132), "★ 精锐 Lv.2", font=f_bold, fill=(255, 205, 60, 255))
    draw.text((640, H - 132), "状态：交火突击中", font=f_reg, fill=(65, 225, 120, 255))

    # 四大属性条 (生命 / 弹药 / 士气 / 油料)
    draw.text((345, H - 106), "装甲生命", font=f_xs, fill=(160, 185, 210, 255))
    draw.rectangle([400, H - 104, 550, H - 94], fill=(20, 25, 30, 255))
    draw.rectangle([400, H - 104, 538, H - 94], fill=(56, 216, 255, 255))  # 92%
    draw.text((558, H - 106), "230/250", font=f_xs, fill=(220, 235, 250, 255))

    draw.text((345, H - 88), "备用弹药", font=f_xs, fill=(160, 185, 210, 255))
    draw.rectangle([400, H - 86, 550, H - 76], fill=(20, 25, 30, 255))
    draw.rectangle([400, H - 86, 526, H - 76], fill=(245, 185, 65, 255))  # 84%
    draw.text((558, H - 88), "42/50", font=f_xs, fill=(220, 235, 250, 255))

    draw.text((630, H - 106), "部队士气", font=f_xs, fill=(160, 185, 210, 255))
    draw.rectangle([685, H - 104, 800, H - 94], fill=(20, 25, 30, 255))
    draw.rectangle([685, H - 104, 798, H - 94], fill=(65, 225, 120, 255))  # 98%
    draw.text((808, H - 106), "高昂 98", font=f_xs, fill=(220, 235, 250, 255))

    draw.text((630, H - 88), "战车油料", font=f_xs, fill=(160, 185, 210, 255))
    draw.rectangle([685, H - 86, 800, H - 76], fill=(20, 25, 30, 255))
    draw.rectangle([685, H - 86, 775, H - 76], fill=(235, 130, 50, 255))  # 78%
    draw.text((808, H - 88), "140/180", font=f_xs, fill=(220, 235, 250, 255))

    draw.text((345, H - 66), "武装：75mm 战车加农炮 (射程 6 格) · 并列重机枪 (射程 4 格)", font=f_sm, fill=(200, 220, 240, 255))

    # F1~F5 快速战术指令按钮行
    cmd_btns = [
        ("[F1] 战术机动", btn_tex),
        ("[F2] 突击交火", btn_hero_tex),
        ("[F3] 原地固守", btn_tex),
        ("[F4] 掩护撤退", btn_tex),
        ("[F5] 工事架设", btn_tex),
    ]
    bx = 345
    for c_name, c_tex in cmd_btns:
        draw_9slice(canvas, c_tex, (bx, H - 46, 146, 32), m=6)
        draw.text((bx + 18, H - 38), c_name, font=f_bold, fill=(255, 255, 255, 255))
        bx += 154

    # --- F. 右下角：特权战法与呼叫支援坞 ---
    draw_9slice(canvas, panel_tex, (1158, H - 146, W - 1172, 132), m=8)
    draw.text((1174, H - 134), "◆ 战区战法协同与火力支援 [SUPPORT]", font=f_bold, fill=(56, 216, 255, 255))

    support_btns = [
        ("[Q] 参谋测算", "北辰实时解算战术弱点"),
        ("[W] 炮火支援 ×2", "呼叫师属重炮覆盖"),
        ("[E] 空中侦察", "无人侦察机破除迷雾"),
        ("[R] 战机扫射", "攻击机俯冲压制"),
    ]
    sx = 1174
    for s_name, s_tip in support_btns:
        draw_9slice(canvas, btn_tex, (sx, H - 102, 172, 42), m=6)
        draw.text((sx + 14, H - 94), s_name, font=f_bold, fill=(245, 248, 255, 255))
        draw.text((sx + 14, H - 76), s_tip, font=f_xs, fill=(150, 175, 200, 255))
        sx += 182

    # 底栏快捷键指示
    draw.text((1174, H - 46), "交战姿态：[Z] 自由交火  ·  [X] 停火隐蔽  ·  [C] 原地警戒  ·  [Tab] 快速切兵", font=f_sm, fill=(160, 185, 210, 255))

    canvas.save(OUT_PATH)
    print(f"[PREVIEW] 1080P 桥头堡突击实战战场与现代化战斗 HUD 渲染图已生成: {OUT_PATH}")


if __name__ == "__main__":
    main()
