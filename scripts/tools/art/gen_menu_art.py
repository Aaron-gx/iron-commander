"""
铁血指挥官 — 主菜单美术生成器

产出两样东西：
  1. title_iron_commander.png — 风化金属质感的游戏标题字
  2. menu_icon_*.png          — 一组克制的细线图标（替代原先的发光科技风图标）

设计取向：参考图那种"安静、克制"的军事质感 —— 没有霓虹发光、没有重边框，
靠留白、细线与低饱和配色撑住画面。因此图标统一为单色细线，
标题做旧金属但不过度发光。

用法：
    python scripts/tools/art/gen_menu_art.py
"""

import math
import os
import random

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

BASE_DIR = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
UI_DIR = os.path.join(BASE_DIR, "assets", "ui")

FONT_HEAVY = "C:/Windows/Fonts/simhei.ttf"       # 黑体：字形方正厚重，适合做军事标题
FONT_HEAVY_ALT = "C:/Windows/Fonts/msyhbd.ttc"   # 备选：雅黑粗体

ICON_COLOR = (232, 230, 224, 255)      # 暖调灰白，比纯白更贴合实拍风
SS = 4                                  # 超采样倍率


# ---------------------------------------------------------------- 标题

def make_title(text="铁血指挥官", out="title_iron_commander.png", height=118):
    """
    做旧金属标题：金属竖向渐变 + 噪点腐蚀缺口 + 拉丝划痕 + 轻微浮雕 + 暗色描边。

    关键：所有"做旧"效果必须是**只作用于已有笔画像素**的衰减操作。
    如果直接往画布上叠加划痕/污渍，会在字外留下横向灰条，糊成一团。
    """
    font_path = FONT_HEAVY if os.path.exists(FONT_HEAVY) else FONT_HEAVY_ALT
    font = ImageFont.truetype(font_path, height * SS)
    probe = Image.new("L", (10, 10))
    bbox = ImageDraw.Draw(probe).textbbox((0, 0), text, font=font)
    pad = 16 * SS
    W = bbox[2] - bbox[0] + pad * 2
    H = bbox[3] - bbox[1] + pad * 2

    # 1) 文字遮罩
    mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(mask).text((pad - bbox[0], pad - bbox[1]), text, font=font, fill=255)

    # 2) 金属竖向渐变：整体偏亮银，中段略提亮模拟受光带
    grad = Image.new("RGB", (W, H))
    gd = ImageDraw.Draw(grad)
    stops = [
        (0.00, (176, 172, 164)),
        (0.22, (242, 241, 236)),
        (0.46, (222, 219, 212)),
        (0.72, (170, 166, 158)),
        (1.00, (212, 209, 202)),
    ]
    for y in range(H):
        t = y / float(max(1, H - 1))
        col = stops[-1][1]
        for i in range(len(stops) - 1):
            t0, c0 = stops[i]
            t1, c1 = stops[i + 1]
            if t0 <= t <= t1:
                k = 0.0 if t1 == t0 else (t - t0) / (t1 - t0)
                col = tuple(int(c0[j] + (c1[j] - c0[j]) * k) for j in range(3))
                break
        gd.line([(0, y), (W, y)], fill=col)

    # 3) 腐蚀蚀穿：低频噪声低于阈值的笔画直接消失，形成缺口
    noise = Image.effect_noise((W, H), 38).filter(ImageFilter.GaussianBlur(1.3 * SS))
    npx = noise.load()
    mpx = mask.load()
    for y in range(H):
        for x in range(W):
            if mpx[x, y] == 0:
                continue
            n = npx[x, y] / 255.0
            if n < 0.26:
                mpx[x, y] = 0
            elif n < 0.38:
                mpx[x, y] = int(mpx[x, y] * 0.5)

    # 4) 拉丝划痕与污渍：先在独立图层上生成，再**乘进**遮罩
    #    （只在笔画内部生效，不会跑到字外形成灰条）
    wear = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wear)
    rnd = random.Random(2026)
    for _ in range(int(height * 1.5)):
        y = rnd.randrange(H)
        x0 = rnd.randrange(W)
        ln = rnd.randrange(int(14 * SS), int(110 * SS))
        wd.line([(x0, y), (x0 + ln, y)], fill=rnd.randrange(70, 165), width=max(1, SS // 2))
    for _ in range(int(height * 0.35)):          # 块状污渍
        cx, cy = rnd.randrange(W), rnd.randrange(H)
        r = rnd.randrange(int(3 * SS), int(11 * SS))
        wd.ellipse([cx - r, cy - r, cx + r, cy + r], fill=rnd.randrange(60, 140))
    wear = wear.filter(ImageFilter.GaussianBlur(0.6 * SS))
    mask = ImageChops.multiply(mask, ImageChops.invert(wear))

    # 5) 合成：金属色 × 遮罩
    title = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    title.paste(grad, (0, 0), mask)

    # 6) 沿遮罩外扩一圈暗边，压在亮天空上也读得清
    edge = mask.filter(ImageFilter.MaxFilter(3)).point(lambda v: 255 if v > 8 else 0)
    outline = Image.new("RGBA", (W, H), (20, 18, 15, 215))
    title = Image.alpha_composite(Image.composite(outline, Image.new("RGBA", (W, H), (0, 0, 0, 0)), edge),
                                  title)

    # 7) 投影
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sh_mask = mask.filter(ImageFilter.GaussianBlur(3.2 * SS)).point(lambda v: int(v * 0.5))
    shadow.paste((6, 6, 8, 255), (0, 0), sh_mask)
    out_img = Image.alpha_composite(shadow, title)

    out_img = out_img.resize((W // SS, H // SS), Image.Resampling.LANCZOS)
    path = os.path.join(UI_DIR, out)
    out_img.save(path)
    print("[TITLE] %s  %dx%d" % (path, out_img.width, out_img.height))
    return path


# ---------------------------------------------------------------- 图标

def _canvas(size=64):
    return Image.new("RGBA", (size * SS, size * SS), (0, 0, 0, 0))


def _stroke(size=64):
    return max(2, int(2.0 * SS))


def _finish(img, name, size=64):
    img = img.resize((size, size), Image.Resampling.LANCZOS)
    path = os.path.join(UI_DIR, "mi_%s.png" % name)
    img.save(path)
    print("[ICON ] %s" % path)
    return path


def icon_flag(size=64):
    """战役模式：旗杆 + 三角旗"""
    img = _canvas(size)
    d = ImageDraw.Draw(img)
    s, w = SS, _stroke(size)
    d.line([(int(20 * s), int(12 * s)), (int(20 * s), int(52 * s))], fill=ICON_COLOR, width=w)
    d.polygon([(int(22 * s), int(13 * s)), (int(48 * s), int(23 * s)), (int(22 * s), int(33 * s))],
              outline=ICON_COLOR, width=w)
    return _finish(img, "campaign", size)


def icon_crossed(size=64):
    """独立战斗：交叉步枪（两条交叉线 + 端部小圆）"""
    img = _canvas(size)
    d = ImageDraw.Draw(img)
    s, w = SS, _stroke(size)
    d.line([(int(14 * s), int(16 * s)), (int(50 * s), int(48 * s))], fill=ICON_COLOR, width=w)
    d.line([(int(50 * s), int(16 * s)), (int(14 * s), int(48 * s))], fill=ICON_COLOR, width=w)
    for (cx, cy) in ((14, 16), (50, 16)):
        r = int(4.5 * s)
        d.ellipse([(int(cx * s) - r, int(cy * s) - r), (int(cx * s) + r, int(cy * s) + r)],
                  outline=ICON_COLOR, width=w)
    return _finish(img, "skirmish", size)


def icon_book(size=64):
    """历史战役：档案册（外框 + 内横线 + 书脊）"""
    img = _canvas(size)
    d = ImageDraw.Draw(img)
    s, w = SS, _stroke(size)
    d.rounded_rectangle([(int(16 * s), int(12 * s)), (int(48 * s), int(52 * s))],
                        radius=int(3 * s), outline=ICON_COLOR, width=w)
    d.line([(int(24 * s), int(12 * s)), (int(24 * s), int(52 * s))], fill=ICON_COLOR, width=w)
    for y in (24, 32, 40):
        d.line([(int(30 * s), int(y * s)), (int(43 * s), int(y * s))], fill=ICON_COLOR, width=w)
    return _finish(img, "history", size)


def icon_die(size=64):
    """随机战斗：骰子（五点）"""
    img = _canvas(size)
    d = ImageDraw.Draw(img)
    s, w = SS, _stroke(size)
    d.rounded_rectangle([(int(14 * s), int(14 * s)), (int(50 * s), int(50 * s))],
                        radius=int(5 * s), outline=ICON_COLOR, width=w)
    for (cx, cy) in ((23, 23), (41, 23), (32, 32), (23, 41), (41, 41)):
        r = int(2.6 * s)
        d.ellipse([(int(cx * s) - r, int(cy * s) - r), (int(cx * s) + r, int(cy * s) + r)],
                  fill=ICON_COLOR)
    return _finish(img, "random", size)


def icon_hazard(size=64):
    """沙盒模式：警示三角（自由推演）"""
    img = _canvas(size)
    d = ImageDraw.Draw(img)
    s, w = SS, _stroke(size)
    # polygon() 不支持 joint 参数，用三条线手绘以获得圆润的转角
    tri = [(32, 11), (53, 50), (11, 50), (32, 11)]
    for i in range(len(tri) - 1):
        d.line([(int(tri[i][0] * s), int(tri[i][1] * s)),
                (int(tri[i + 1][0] * s), int(tri[i + 1][1] * s))], fill=ICON_COLOR, width=w)
    for (cx, cy) in tri[:-1]:
        r = w // 2
        d.ellipse([(int(cx * s) - r, int(cy * s) - r), (int(cx * s) + r, int(cy * s) + r)],
                  fill=ICON_COLOR)
    d.line([(int(32 * s), int(24 * s)), (int(32 * s), int(38 * s))], fill=ICON_COLOR, width=w)
    r = int(1.8 * s)
    d.ellipse([(int(32 * s) - r, int(43 * s) - r), (int(32 * s) + r, int(43 * s) + r)], fill=ICON_COLOR)
    return _finish(img, "sandbox", size)


def icon_tower(size=64):
    """指挥部：指挥塔（塔身 + 横撑 + 顶部天线）"""
    img = _canvas(size)
    d = ImageDraw.Draw(img)
    s, w = SS, _stroke(size)
    d.line([(int(32 * s), int(9 * s)), (int(32 * s), int(52 * s))], fill=ICON_COLOR, width=w)
    for y in (18, 28, 38):
        d.line([(int(20 * s), int(y * s)), (int(44 * s), int(y * s))], fill=ICON_COLOR, width=w)
        d.line([(int(20 * s), int(y * s)), (int(32 * s), int(y * s + 9 * s))], fill=ICON_COLOR, width=w)
        d.line([(int(44 * s), int(y * s)), (int(32 * s), int(y * s + 9 * s))], fill=ICON_COLOR, width=w)
    d.line([(int(18 * s), int(52 * s)), (int(46 * s), int(52 * s))], fill=ICON_COLOR, width=w)
    return _finish(img, "hq", size)


def icon_gear(size=64):
    """设置：齿轮"""
    img = _canvas(size)
    d = ImageDraw.Draw(img)
    s, w = SS, _stroke(size)
    cx, cy, r = 32, 32, 12
    d.ellipse([((cx - r) * s, (cy - r) * s), ((cx + r) * s, (cy + r) * s)],
              outline=ICON_COLOR, width=w)
    rr = int(4.5 * s)
    d.ellipse([(cx * s - rr, cy * s - rr), (cx * s + rr, cy * s + rr)], outline=ICON_COLOR, width=w)
    for i in range(8):
        a = i * math.tau / 8.0
        x0, y0 = cx + math.cos(a) * r, cy + math.sin(a) * r
        x1, y1 = cx + math.cos(a) * (r + 6), cy + math.sin(a) * (r + 6)
        d.line([(x0 * s, y0 * s), (x1 * s, y1 * s)], fill=ICON_COLOR, width=w)
    return _finish(img, "settings", size)


def icon_power(size=64):
    """退出游戏：电源符号（参考图用的也是电源键，不是退出箭头）"""
    img = _canvas(size)
    d = ImageDraw.Draw(img)
    s, w = SS, _stroke(size)
    d.arc([(int(16 * s), int(16 * s)), (int(48 * s), int(48 * s))],
          start=300, end=240, fill=ICON_COLOR, width=w)
    d.line([(int(32 * s), int(11 * s)), (int(32 * s), int(30 * s))], fill=ICON_COLOR, width=w)
    return _finish(img, "exit", size)


def icon_mail(size=64):
    """快捷栏：通讯（信封）"""
    img = _canvas(size)
    d = ImageDraw.Draw(img)
    s, w = SS, _stroke(size)
    d.rounded_rectangle([(int(13 * s), int(19 * s)), (int(51 * s), int(45 * s))],
                        radius=int(2 * s), outline=ICON_COLOR, width=w)
    d.line([(int(13 * s), int(21 * s)), (int(32 * s), int(34 * s))], fill=ICON_COLOR, width=w)
    d.line([(int(51 * s), int(21 * s)), (int(32 * s), int(34 * s))], fill=ICON_COLOR, width=w)
    return _finish(img, "mail", size)


def icon_people(size=64):
    """快捷栏：军官名册（双人）"""
    img = _canvas(size)
    d = ImageDraw.Draw(img)
    s, w = SS, _stroke(size)
    r = int(6 * s)
    d.ellipse([(int(24 * s) - r, int(18 * s) - r), (int(24 * s) + r, int(18 * s) + r)],
              outline=ICON_COLOR, width=w)
    d.arc([(int(14 * s), int(30 * s)), (int(34 * s), int(50 * s))], start=180, end=360,
          fill=ICON_COLOR, width=w)
    r2 = int(5 * s)
    d.ellipse([(int(43 * s) - r2, int(22 * s) - r2), (int(43 * s) + r2, int(22 * s) + r2)],
              outline=ICON_COLOR, width=w)
    d.arc([(int(35 * s), int(33 * s)), (int(51 * s), int(50 * s))], start=180, end=360,
          fill=ICON_COLOR, width=w)
    return _finish(img, "people", size)


def main():
    os.makedirs(UI_DIR, exist_ok=True)
    make_title()
    for fn in (icon_flag, icon_crossed, icon_book, icon_die, icon_hazard,
               icon_tower, icon_gear, icon_power, icon_mail, icon_people):
        fn()
    print("主菜单美术生成完毕 -> %s" % UI_DIR)


if __name__ == "__main__":
    main()
