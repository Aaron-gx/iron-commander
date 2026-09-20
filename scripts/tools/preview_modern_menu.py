"""
现代战术 UI 1080P 实机布局合成预览生成器（高保真复刻版）
"""

import os
from PIL import Image, ImageDraw, ImageFont

BASE_DIR = "e:/Learn/MeProject/2026.9.9-Zhanzheng/iron_commander"
UI_DIR = os.path.join(BASE_DIR, "assets", "ui")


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


def main():
    bg_p = os.path.join(UI_DIR, "bg.png")
    canvas = Image.open(bg_p).convert("RGBA").resize((1920, 1080), Image.Resampling.LANCZOS)
    draw = ImageDraw.Draw(canvas)

    btn_tex = Image.open(os.path.join(UI_DIR, "btn_normal.png")).convert("RGBA")
    btn_hover_tex = Image.open(os.path.join(UI_DIR, "btn_hover.png")).convert("RGBA")
    hero_tex = Image.open(os.path.join(UI_DIR, "btn_hero.png")).convert("RGBA")
    card_tex = Image.open(os.path.join(UI_DIR, "panel_card.png")).convert("RGBA")

    f_title = ImageFont.truetype("C:/Windows/Fonts/msyhbd.ttc", 44)
    f_sub = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 13)
    f_slogan = ImageFont.truetype("C:/Windows/Fonts/simkai.ttf", 28)
    f_hero_t = ImageFont.truetype("C:/Windows/Fonts/msyhbd.ttc", 21)
    f_hero_s = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 12)
    f_btn_t = ImageFont.truetype("C:/Windows/Fonts/msyhbd.ttc", 15)
    f_btn_s = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 11)
    f_badge = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 10)
    f_sm = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 12)
    f_xs = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 10)
    f_hud = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 9)

    # 1. 左上角 Logo 与战术宣言
    delta_icon = Image.open(os.path.join(UI_DIR, "icon_delta.png")).convert("RGBA").resize((52, 52))
    canvas.paste(delta_icon, (52, 36), delta_icon)
    draw.text((120, 32), "铁血指挥官", fill=(255, 255, 255), font=f_title)
    draw.text((124, 92), "I R O N   C O M M A N D E R", fill=(175, 200, 225), font=f_sub)
    draw.text((56, 136), "看清战场，再下命令。", fill=(235, 245, 255), font=f_slogan)

    # 2. 左侧导航坞
    # 英雄主按钮
    draw_9slice(canvas, hero_tex, (50, 195, 280, 72), m=8)
    canvas.paste(delta_icon.resize((36, 36)), (68, 213), delta_icon.resize((36, 36)))
    draw.text((114, 206), "开始战役", fill=(255, 255, 255), font=f_hero_t)
    draw.text((114, 236), "在战争中书写新的篇章", fill=(95, 205, 255), font=f_hero_s)
    draw.text((300, 218), ">", fill=(180, 230, 255), font=f_hero_t)

    # 砺锋指挥官名片 (右侧微型立标)
    draw.text((345, 198), "砺锋", fill=(255, 255, 255), font=f_hero_t)
    draw.rounded_rectangle([394, 202, 458, 220], radius=3, fill=(18, 42, 65, 210))
    draw.text((400, 204), "玩家指挥官", fill=(140, 195, 245), font=f_badge)
    # 两行诗化语录
    draw.text((345, 226), "“真正的胜利，", fill=(210, 230, 250), font=f_sm)
    draw.text((355, 244), "来自清晰的判断。”", fill=(210, 230, 250), font=f_sm)
    draw.text((385, 262), "—— 砺锋", fill=(145, 180, 210), font=f_xs)

    # 7 组战术导航按钮
    nav_items = [
        ("icon_battle.png", "独立战斗", "快速进入战场"),
        ("icon_history.png", "历史战役", "重温关键战役"),
        ("icon_random.png", "随机战斗", "未知的战场，新的挑战"),
        ("icon_sandbox.png", "沙盒模式", "自定义战局，创造无限可能"),
        ("icon_hq.png", "指挥部", "部队管理 | 科技研发 | 战略情报"),
        ("icon_settings.png", "设置", "画面 | 音效 | 游戏性"),
        ("icon_exit.png", "退出游戏", "再会，指挥官"),
    ]

    ny = 285
    for i, (ic_name, t, s) in enumerate(nav_items):
        box = (50, ny, 325, 52)
        use_tex = btn_hover_tex if i == 0 else btn_tex
        draw_9slice(canvas, use_tex, box, m=8)

        draw.rounded_rectangle([62, ny + 9, 96, ny + 43], radius=3, fill=(18, 32, 48, 180), outline=(60, 110, 160, 200), width=1)
        ic = Image.open(os.path.join(UI_DIR, ic_name)).convert("RGBA").resize((24, 24))
        canvas.paste(ic, (67, ny + 14), ic)

        draw.text((110, ny + 8), t, fill=(255, 255, 255), font=f_btn_t)
        draw.text((110, ny + 29), s, fill=(130, 165, 195), font=f_btn_s)
        ny += 62

    # 3. 右上指挥官名片与功能区
    avatar = Image.open(os.path.join(UI_DIR, "avatar_commander.png")).convert("RGBA").resize((34, 34))
    draw.rounded_rectangle([1380, 34, 1630, 78], radius=20, fill=(15, 28, 44, 200), outline=(60, 105, 155, 210), width=1)
    canvas.paste(avatar, (1386, 39), avatar)
    draw.text((1430, 40), "指挥官_001", fill=(255, 255, 255), font=f_btn_t)
    draw.text((1430, 58), "Lv.32", fill=(56, 216, 255), font=f_xs)
    draw.rectangle([1470, 63, 1600, 66], fill=(25, 45, 68))
    draw.rectangle([1470, 63, 1555, 66], fill=(56, 216, 255))

    acts = ["icon_bell.png", "icon_mail.png", "icon_settings.png", "icon_screen.png"]
    ax = 1650
    for ic_n in acts:
        draw_9slice(canvas, btn_tex, (ax, 38, 38, 38), m=8)
        act_ic = Image.open(os.path.join(UI_DIR, ic_n)).convert("RGBA").resize((20, 20))
        canvas.paste(act_ic, (ax + 9, 47), act_ic)
        ax += 50

    # 4. 右上方全息副官北辰交互与 HUD 元素
    draw.text((1305, 210), "北辰", fill=(255, 255, 255), font=f_hero_t)
    draw.rounded_rectangle([1305, 240, 1380, 258], radius=3, fill=(16, 68, 108, 220))
    draw.text((1312, 242), "AI 战术参谋", fill=(70, 220, 255), font=f_badge)

    draw.text((1520, 390), "“你并非独自作战，\n我会与你一同看见更远的可能。”", fill=(140, 230, 255), font=f_hero_s)

    # 科技 HUD 标签
    canvas.paste(delta_icon.resize((24, 24)), (1680, 95), delta_icon.resize((24, 24)))
    draw.text((1710, 92), "谋定全局\n指挥未来", fill=(160, 195, 225), font=f_xs)
    draw.text((1710, 120), "STRATEGY\nSHAPES\nA BRIGHTER TOMORROW", fill=(95, 135, 170), font=f_hud)

    draw.text((1170, 290), "更大的战场\n更真实的选择", fill=(150, 185, 215), font=f_xs)
    draw.text((1170, 318), "A WIDER BATTLEFIELD\nA CLEARER TOMORROW", fill=(95, 135, 170), font=f_hud)

    draw.text((1760, 210), "DATA\nANALYSIS\nSTRATEGY\nSIMULATION\nALWAYS WITH YOU", fill=(75, 115, 150), font=f_hud)

    # 5. 中下方全息沙盘态势 HUD
    draw.text((1220, 775), "掌控态势\n  决胜千里", fill=(70, 215, 255), font=f_btn_t)
    draw.text((1205, 818), "CONTROL THE SITUATION\nWIN BEYOND BORDERS", fill=(75, 140, 185), font=f_hud)

    # 6. 右下方双卡片组
    rx, rw = 1390, 480
    # 卡片 1：继续游戏
    draw_9slice(canvas, card_tex, (rx, 515, rw, 135), m=8)
    draw.text((rx + 18, 528), "继续游戏", fill=(255, 255, 255), font=f_btn_t)
    t_camp = Image.open(os.path.join(UI_DIR, "thumb_campaign.png")).convert("RGBA").resize((110, 64))
    canvas.paste(t_camp, (rx + 18, 560), t_camp)
    draw.text((rx + 142, 566), "第三章 · 黑晓防线", fill=(255, 255, 255), font=f_btn_t)
    draw.text((rx + 142, 596), "普通难度  |  12 小时 28 分钟", fill=(135, 170, 200), font=f_sm)
    draw.text((rx + rw - 40, 574), ">", fill=(56, 216, 255), font=f_hero_t)

    # 卡片 2：新闻公告
    draw_9slice(canvas, card_tex, (rx, 668, rw, 335), m=8)
    draw.text((rx + 18, 680), "新闻公告", fill=(255, 255, 255), font=f_btn_t)
    draw.text((rx + rw - 64, 682), "更多 >", fill=(56, 216, 255), font=f_sm)

    news_data = [
        ("thumb_update.png", "重大更新", (24, 88, 150), "1.2 版本「破晓行动」上线", "全新战役 · 单位 · 地图 · 系统优化", "2024.06.15"),
        ("thumb_event.png", "活动预告", (18, 102, 118), "「联合演训」特别行动", "完成任务，获取限定涂装与头像", "2024.06.10"),
        ("thumb_dev.png", "开发者日志", (34, 68, 96), "制作团队的一封信", "关于未来内容规划的思考", "2024.06.05"),
    ]
    ny = 718
    for thumb_f, badge_t, bcol, tit, sub, dt in news_data:
        t_img = Image.open(os.path.join(UI_DIR, thumb_f)).convert("RGBA").resize((70, 44))
        canvas.paste(t_img, (rx + 18, ny), t_img)
        draw.rounded_rectangle([rx + 100, ny + 1, rx + 154, ny + 19], radius=3, fill=bcol)
        draw.text((rx + 106, ny + 3), badge_t, fill=(255, 255, 255), font=f_badge)
        draw.text((rx + 162, ny), tit, fill=(255, 255, 255), font=f_btn_t)
        draw.text((rx + 100, ny + 26), sub, fill=(130, 160, 185), font=f_xs)
        draw.text((rx + rw - 70, ny + 26), dt, fill=(90, 120, 145), font=f_xs)
        ny += 66

    # 7. 底部状态栏
    draw.text((50, 1045), "Ver.1.2.0.20240615  |  官方服务器：正常 ●", fill=(110, 155, 195), font=f_sm)
    draw.text((800, 1045), "战术  |  部队  |  科技  |  地形  |  情报  |  决策  |  胜利", fill=(75, 115, 150), font=f_sm)
    draw.text((1350, 1045), "“在不确定的世界里，依然存在更好的选择。” —— 铁血指挥官", fill=(100, 135, 165), font=f_sm)

    out_p = os.path.join(UI_DIR, "menu_modern_tactical_preview.png")
    canvas.save(out_p)
    print(f"[PREVIEW] High-fidelity preview saved to => {out_p}")


if __name__ == "__main__":
    main()
