"""
《铁血指挥官》全新 Q 萌游戏大厅实机布局合成预览生成器
"""

import os
from PIL import Image, ImageDraw, ImageFont

BASE_DIR = "e:/Learn/MeProject/2026.9.9-Zhanzheng/iron_commander"
UI_DIR = os.path.join(BASE_DIR, "assets", "ui")

def draw_9slice(canvas, tex, box, m=12):
    # box: (x, y, w, h)
    bx, by, bw, bh = box
    tw, th = tex.width, tex.height

    # 9 个切割块
    c_tl = tex.crop((0, 0, m, m))
    c_tr = tex.crop((tw - m, 0, tw, m))
    c_bl = tex.crop((0, th - m, m, th))
    c_br = tex.crop((tw - m, th - m, tw, th))

    c_t = tex.crop((m, 0, tw - m, m)).resize((bw - 2 * m, m), Image.Resampling.BILINEAR)
    c_b = tex.crop((m, th - m, tw - m, th)).resize((bw - 2 * m, m), Image.Resampling.BILINEAR)
    c_l = tex.crop((0, m, m, th - m)).resize((m, bh - 2 * m), Image.Resampling.BILINEAR)
    c_r = tex.crop((tw - m, m, tw, th - m)).resize((m, bh - 2 * m), Image.Resampling.BILINEAR)
    c_c = tex.crop((m, m, tw - m, th - m)).resize((bw - 2 * m, bh - 2 * m), Image.Resampling.BILINEAR)

    # 粘贴到 canvas
    canvas.paste(c_tl, (bx, by), c_tl)
    canvas.paste(c_tr, (bx + bw - m, by), c_tr)
    canvas.paste(c_bl, (bx, by + bh - m), c_bl)
    canvas.paste(c_br, (bx + bw - m, by + bh - m), c_br)

    canvas.paste(c_t, (bx + m, by), c_t)
    canvas.paste(c_b, (bx + m, by + bh - m), c_b)
    canvas.paste(c_l, (bx, by + m), c_l)
    canvas.paste(c_r, (bx + bw - m, by + m), c_r)
    canvas.paste(c_c, (bx + m, by + m), c_c)

def main():
    bg_path = os.path.join(UI_DIR, "bg_chibi_hq.png")
    btn_path = os.path.join(UI_DIR, "btn_normal.png")
    panel_path = os.path.join(UI_DIR, "panel_tactical.png")

    canvas = Image.open(bg_path).convert("RGBA")
    btn_tex = Image.open(btn_path).convert("RGBA")
    panel_tex = Image.open(panel_path).convert("RGBA")

    draw = ImageDraw.Draw(canvas)

    # 加载系统字体
    try:
        font_title = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 44)
        font_sub = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 15)
        font_btn_lg = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 18)
        font_btn = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 15)
        font_small = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 13)
    except Exception:
        font_title = font_sub = font_btn_lg = font_btn = font_small = ImageFont.load_default()

    # 1. 顶部大标题
    draw.text((80, 48), "★ 铁血指挥官", fill=(255, 235, 115), font=font_title)
    draw.text((360, 68), "Q 版萌系军武", fill=(80, 215, 255), font=font_sub)
    draw.text((80, 112), "IRON COMMANDER · 萌系装甲军团 2.5D 沙盘策略战役", fill=(215, 230, 245), font=font_sub)

    # 2. 顶部右侧指挥官荣誉卡片
    draw_9slice(canvas, panel_tex, (1200, 52, 640, 56), m=14)
    draw.text((1224, 70), "★ 军衔：军长   ★ 声望：13610 / 12000   ◆ 技能点：6   ◆ 战绩：126胜 / 260战   ◆ 击毁：711", fill=(255, 245, 210), font=font_small)

    # 3. 左侧主导航栏面板
    nav_x, nav_y, nav_w, nav_h = 76, 170, 460, 830
    draw_9slice(canvas, panel_tex, (nav_x, nav_y, nav_w, nav_h), m=14)

    buttons = [
        ("【★ 战役出征】第1~5章 23关战火", True, 52),
        ("【★ 新兵训练营】新手入门 5 关精讲", False, 48),
        ("【◆ 战术沙盒】自由兵力气候对决", False, 44),
        ("【◆ 诺曼底登陆】历史经典突破大会战", False, 44),
        ("【◆ 战略大沙盘】24区域战略大推演", False, 44),
        ("【◆ 随机遭遇战】AI 动态前线情报", False, 44),
        ("【◆ 边境防卫战】大兵团阵地防御", False, 44),
        ("【◆ 军事学院】指挥官战略特权加点", False, 44),
        ("【◆ 机密档案室】战役存档与战报", False, 44),
        ("【◆ 作战手册】全兵种与克制指南 [H]", False, 44),
        ("【◆ 系统设置】画质与音频设置", False, 44),
        ("【◆ 退出游戏】", False, 44),
    ]

    cur_y = nav_y + 24
    for text, is_hero, bh in buttons:
        btn_box = (nav_x + 24, cur_y, nav_w - 48, bh)
        draw_9slice(canvas, btn_tex, btn_box, m=12)
        # 居中文本
        col = (255, 240, 120) if is_hero else (245, 248, 255)
        f = font_btn_lg if is_hero else font_btn
        draw.text((nav_x + 44, cur_y + (bh - 22) // 2), text, fill=col, font=f)
        cur_y += bh + 12

    # 4. 右侧战备简报与视角操作指南卡片
    rx, rw = 1200, 640
    # 简报卡片
    draw_9slice(canvas, panel_tex, (rx, 170, rw, 190), m=14)
    draw.text((rx + 28, 194), "★ 前线总参战备简报", fill=(255, 220, 80), font=font_btn_lg)
    desc = (
        "报告指挥官！第 1 萌系装甲师已全员换装完毕。\n\n"
        "当前前线沙盘战术全景已更新为 2.5D 正交等距视角，视野更开阔，地形更清爽！\n"
        "蓝方皇家主力坦克、野战卡车与掩体工事均已部署就绪，等待您的出击军令！"
    )
    draw.text((rx + 28, 240), desc, fill=(230, 240, 255), font=font_sub)

    # 视角操作指南卡片
    draw_9slice(canvas, panel_tex, (rx, 385, rw, 170), m=14)
    draw.text((rx + 28, 408), "★ 2.5D 自由战术视角指南", fill=(95, 225, 255), font=font_btn_lg)
    tip = (
        "• 旋转视角：按 Q 键向左旋转 45°，按 E 键向右旋转 45°\n"
        "• 平移缩放：鼠标滚轮缩放镜头，鼠标右键按住或 WASD / 方向键平移战场\n"
        "• 快捷求助：战斗中随时按 H 键呼出全功能《军事作战手册》"
    )
    draw.text((rx + 28, 452), tip, fill=(205, 218, 230), font=font_sub)

    # 底部版本信息
    draw.text((720, 1045), "铁血指挥官 · Q版萌系军武 2.5D 正交等距战棋 · v1.0 正式版", fill=(160, 185, 210), font=font_small)

    out_p = os.path.join(UI_DIR, "menu_chibi_preview.png")
    canvas.save(out_p)
    print(f"[PREVIEW] Saved Chibi Menu Preview to => {out_p}")

if __name__ == "__main__":
    main()
