"""
铁血指挥官 — 精灵图装配器

把 Blender 超采样渲染出的大图降采样为游戏使用的 1:1 像素精灵，
并生成放大对照图以便人工检查质量。

关键点：降采样必须先在预乘 alpha 空间进行，否则菱形边缘会出现
黑边/白边光晕（straight alpha 直接缩放会污染边缘颜色）。

用法：
    python assemble.py terrain      # 地形瓦片
    python assemble.py preview      # 只生成对照图
"""

import glob
import os
import shutil
import sys

from PIL import Image, ImageDraw, ImageFont

BASE_DIR = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
BUILD = os.path.join(BASE_DIR, "build")
SPRITES = os.path.join(BASE_DIR, "assets", "sprites")

FONT_PATHS = ["C:/Windows/Fonts/msyh.ttc", "C:/Windows/Fonts/simhei.ttf"]


def downsample(src, dst, size):
    """预乘 alpha -> LANCZOS -> 反预乘，避免边缘光晕"""
    im = Image.open(src).convert("RGBA")
    r, g, b, a = im.split()
    # 预乘
    rp = Image.eval(r, lambda v: v)
    prem = Image.merge("RGBA", (r, g, b, a))
    pm = []
    for ch in (r, g, b):
        pm.append(Image.composite(ch, Image.new("L", im.size, 0), a.point(lambda v: v)))
    pm_img = Image.merge("RGBA", (pm[0], pm[1], pm[2], a))
    small = pm_img.resize(size, Image.Resampling.LANCZOS)
    sr, sg, sb, sa = small.split()
    # 反预乘
    out = []
    for ch in (sr, sg, sb):
        cp = ch.load()
        ap = sa.load()
        for y in range(small.height):
            for x in range(small.width):
                av = ap[x, y]
                if av > 0:
                    cp[x, y] = min(255, int(cp[x, y] * 255.0 / av + 0.5))
    res = Image.merge("RGBA", (sr, sg, sb, sa))
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    res.save(dst)
    return res


def assemble_terrain():
    src_dir = os.path.join(BUILD, "terrain")
    dst_dir = os.path.join(SPRITES, "tiles", "ground")
    os.makedirs(dst_dir, exist_ok=True)
    mapping = {
        "tile_plain": "tile_plain.png",
        "tile_grass": "tile_grass.png",
        "tile_forest": "tile_forest.png",
        "tile_hill": "tile_hill.png",
        "tile_highland": "tile_highland.png",
        "tile_road": "tile_road.png",
        "tile_building": "tile_building.png",
        "tile_sand": "tile_sand.png",
        "crater": "tile_crater.png",
        "water": "tile_water.png",
    }
    n = 0
    for src_name, dst_name in mapping.items():
        src = os.path.join(src_dir, src_name + ".png")
        if not os.path.exists(src):
            print("[SKIP] %s 不存在" % src_name)
            continue
        dst = os.path.join(dst_dir, dst_name)
        downsample(src, dst, (64, 32))
        print("[OK] %-16s -> %s" % (src_name, dst))
        n += 1
    return n


def make_preview():
    """把游戏尺寸的瓦片放大 5 倍拼成对照图，便于肉眼检查"""
    dst_dir = os.path.join(SPRITES, "tiles", "ground")
    files = sorted(glob.glob(os.path.join(dst_dir, "*.png")))
    if not files:
        print("无瓦片可预览")
        return
    Z = 5
    cols = 5
    cw, ch = 64 * Z + 12, 32 * Z + 34
    rows = (len(files) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * cw, rows * ch), (26, 28, 32))
    d = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype(FONT_PATHS[0], 15)
    except Exception:
        font = ImageFont.load_default()

    # 棋盘底：便于看出透明区域
    for i, f in enumerate(files):
        cx, cy = (i % cols) * cw, (i // cols) * ch
        for by in range(0, 32 * Z + 24, 16):
            for bx in range(0, 64 * Z + 12, 16):
                c = (58, 58, 62) if ((bx // 16 + by // 16) % 2) else (44, 44, 48)
                d.rectangle([cx + bx, cy + by, cx + bx + 16, cy + by + 16], fill=c)
        im = Image.open(f).convert("RGBA").resize((64 * Z, 32 * Z), Image.Resampling.NEAREST)
        sheet.paste(im, (cx + 6, cy + 22), im)
        d.text((cx + 6, cy + 3), os.path.basename(f), fill=(230, 232, 238), font=font)

    out = os.path.join(BUILD, "preview_terrain.png")
    os.makedirs(BUILD, exist_ok=True)
    sheet.save(out)
    print("对照图 -> %s  (%dx%d)" % (out, sheet.width, sheet.height))


def assemble_props():
    """道具/工事：渲染画布已按基座菱形对齐，直接降采样即可"""
    src_dir = os.path.join(BUILD, "props")
    if not os.path.isdir(src_dir):
        print("build/props 不存在，先运行 gen_props.py")
        return 0
    dst_map = {
        "prop_tree.png": ("tiles/nature/prop_tree.png", (64, 112)),
        "prop_tree2.png": ("tiles/nature/prop_tree2.png", (64, 96)),
        "prop_shrub.png": ("tiles/nature/prop_shrub.png", (48, 44)),
        "prop_rock.png": ("tiles/nature/prop_rock.png", (64, 56)),
        "prop_cactus.png": ("tiles/nature/prop_cactus.png", (48, 72)),
        "wall_block.png": ("tiles/walls/wall_block.png", (64, 112)),
        "wall_block_brick.png": ("tiles/walls/wall_block_brick.png", (64, 96)),
        "wall_ruin.png": ("tiles/walls/wall_ruin.png", (64, 80)),
        "fort_sandbag.png": ("tiles/forts/fort_sandbag.png", (64, 48)),
        "fort_trench.png": ("tiles/forts/fort_trench.png", (64, 52)),
        "fort_mine.png": ("tiles/forts/fort_mine.png", (64, 40)),
    }
    n = 0
    for src_name, (rel, size) in dst_map.items():
        src = os.path.join(src_dir, src_name)
        if not os.path.exists(src):
            print("[SKIP] %s 不存在" % src_name)
            continue
        dst = os.path.join(SPRITES, rel.replace("/", os.sep))
        downsample(src, dst, size)
        print("[OK] %-24s -> %s  %dx%d" % (src_name, rel, size[0], size[1]))
        n += 1
    return n


def make_props_preview():
    """道具对照图：底部画出所在瓦片菱形，便于检查是否站得稳"""
    groups = [
        ("自然物", ["tiles/nature/prop_tree.png", "tiles/nature/prop_tree2.png",
                    "tiles/nature/prop_shrub.png", "tiles/nature/prop_rock.png",
                    "tiles/nature/prop_cactus.png"]),
        ("建筑", ["tiles/walls/wall_block.png", "tiles/walls/wall_block_brick.png",
                  "tiles/walls/wall_ruin.png"]),
        ("工事", ["tiles/forts/fort_sandbag.png", "tiles/forts/fort_trench.png",
                  "tiles/forts/fort_mine.png"]),
    ]
    ground = os.path.join(SPRITES, "tiles", "ground", "tile_plain.png")
    Z = 3
    cell_w, cell_h = 200, 400
    items = []
    for title, paths in groups:
        for p in paths:
            items.append((title, os.path.join(SPRITES, p.replace("/", os.sep))))
    cols = 6
    rows = (len(items) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * cell_w, rows * cell_h), (72, 74, 80))
    d = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype(FONT_PATHS[0], 16)
    except Exception:
        font = ImageFont.load_default()

    for i, (title, path) in enumerate(items):
        cx, cy = (i % cols) * cell_w, (i // cols) * cell_h
        if not os.path.exists(path):
            continue
        im = Image.open(path).convert("RGBA")
        im = im.resize((im.width * Z, im.height * Z), Image.Resampling.NEAREST)
        # 基线位置：基座菱形中心（= 精灵图底部往上 16px）
        base_y = cy + 40 + (cell_h - 110)
        # 画三块地砖作为地面参照
        if os.path.exists(ground):
            gt = Image.open(ground).convert("RGBA")
            gt = gt.resize((64 * Z, 32 * Z), Image.Resampling.NEAREST)
            for tx in (-1, 0, 1):
                px = cx + cell_w // 2 + tx * 32 * Z - gt.width // 2
                py = base_y - gt.height // 2
                sheet.paste(gt, (px, py), gt)
        # 画基座菱形参考线
        hw, hh = 32 * Z, 16 * Z
        d.line([(cx + cell_w // 2 - hw, base_y), (cx + cell_w // 2, base_y - hh),
                (cx + cell_w // 2 + hw, base_y), (cx + cell_w // 2, base_y + hh),
                (cx + cell_w // 2 - hw, base_y)], fill=(255, 90, 90), width=2)
        px = cx + cell_w // 2 - im.width // 2
        py = base_y + 16 * Z - im.height
        sheet.paste(im, (px, py), im)
        d.text((cx + 8, cy + 8), "%s  %s" % (title, os.path.basename(path)),
               fill=(238, 240, 246), font=font)

    out = os.path.join(BUILD, "preview_props.png")
    sheet.save(out)
    print("道具对照图 -> %s  (%dx%d)" % (out, sheet.width, sheet.height))


INFANTRY_KINDS = ["infantry_rifle", "infantry_mg", "infantry_at", "infantry_mortar", "engineer"]
VEHICLE_KINDS = ["light_tank", "medium_tank", "heavy_tank", "apc", "recon_car",
                 "howitzer", "supply_truck"]


def assemble_units():
    """单位精灵图命名与 sprite_loader.gd 的查找约定一致"""
    src_dir = os.path.join(BUILD, "units")
    if not os.path.isdir(src_dir):
        print("build/units 不存在，先运行 gen_units.py")
        return 0
    dst_dir = os.path.join(SPRITES, "units")
    os.makedirs(dst_dir, exist_ok=True)
    n = 0
    for team, suffix in ((0, "_blue"), (1, "_red")):
        for k in INFANTRY_KINDS:
            src = os.path.join(src_dir, k + suffix + ".png")
            if os.path.exists(src):
                downsample(src, os.path.join(dst_dir, k + suffix + ".png"), (48, 56))
                n += 1
        for k in VEHICLE_KINDS:
            src = os.path.join(src_dir, k + suffix + ".png")
            if not os.path.exists(src):
                continue
            # 兼容引擎既有的旧命名：中型坦克 -> tank，补给车 -> truck
            names = [k + suffix + ".png"]
            if k == "medium_tank":
                names.append("tank" + suffix + ".png")
            if k == "supply_truck":
                names.append("truck" + suffix + ".png")
            for nm in names:
                downsample(src, os.path.join(dst_dir, nm), (96, 84))
                n += 1
    print("装配 %d 张单位精灵" % n)
    return n


def make_units_preview():
    ground = os.path.join(SPRITES, "tiles", "ground", "tile_plain.png")
    items = []
    for suffix in ("_blue", "_red"):
        for k in INFANTRY_KINDS + VEHICLE_KINDS:
            cand = [k + suffix + ".png"]
            if k == "medium_tank":
                cand.append("tank" + suffix + ".png")
            p = os.path.join(SPRITES, "units", cand[0])
            if os.path.exists(p):
                items.append((suffix, p))
    Z = 2
    cell_w, cell_h = 220, 250
    cols = 6
    rows = (len(items) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * cell_w, rows * cell_h), (72, 74, 80))
    d = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype(FONT_PATHS[0], 15)
    except Exception:
        font = ImageFont.load_default()
    gt = None
    if os.path.exists(ground):
        gt = Image.open(ground).convert("RGBA").resize((64 * Z, 32 * Z), Image.Resampling.NEAREST)

    for i, (suffix, path) in enumerate(items):
        cx, cy = (i % cols) * cell_w, (i // cols) * cell_h
        im = Image.open(path).convert("RGBA")
        im = im.resize((im.width * Z, im.height * Z), Image.Resampling.NEAREST)
        base_y = cy + 60 + 80
        if gt:
            for tx in (-1, 0, 1):
                for ty in (0, 1):
                    px = cx + cell_w // 2 + (tx - ty) * 32 * Z - gt.width // 2
                    py = base_y + (tx + ty) * 16 * Z - gt.height // 2
                    sheet.paste(gt, (px, py), gt)
        hw, hh = 32 * Z, 16 * Z
        d.line([(cx + cell_w // 2 - hw, base_y), (cx + cell_w // 2, base_y - hh),
                (cx + cell_w // 2 + hw, base_y), (cx + cell_w // 2, base_y + hh),
                (cx + cell_w // 2 - hw, base_y)], fill=(255, 90, 90), width=2)
        px = cx + cell_w // 2 - im.width // 2
        py = base_y + 16 * Z - im.height
        sheet.paste(im, (px, py), im)
        d.text((cx + 8, cy + 6), "%s %s" % (suffix.strip("_"), os.path.basename(path)),
               fill=(238, 240, 246), font=font)

    out = os.path.join(BUILD, "preview_units.png")
    sheet.save(out)
    print("单位对照图 -> %s  (%dx%d)" % (out, sheet.width, sheet.height))


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "all"
    if cmd in ("terrain", "all"):
        print("装配 %d 张地形瓦片" % assemble_terrain())
    if cmd in ("props", "all"):
        print("装配 %d 张道具" % assemble_props())
    if cmd in ("units", "all"):
        assemble_units()
    if cmd in ("terrain", "preview", "all"):
        make_preview()
    if cmd in ("props", "preview", "all"):
        make_props_preview()
    if cmd in ("units", "preview", "all"):
        make_units_preview()


if __name__ == "__main__":
    main()
