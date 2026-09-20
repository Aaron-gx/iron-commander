"""
《铁血指挥官》Q版美术体系实战沙盘全景合成展示脚本
利用 Pillow 模拟 2.5D 等距瓦片与单位渲染，输出超清实景预览图
"""

import os
from PIL import Image, ImageDraw, ImageFont

def main():
    base_dir = "e:/Learn/MeProject/2026.9.9-Zhanzheng/iron_commander"
    sprites_dir = os.path.join(base_dir, "assets", "sprites")
    
    # 资源路径
    tile_grass = Image.open(os.path.join(sprites_dir, "tiles", "ground", "tile_grass.png")).convert("RGBA")
    tile_road  = Image.open(os.path.join(sprites_dir, "tiles", "ground", "tile_road.png")).convert("RGBA")
    tile_crater= Image.open(os.path.join(sprites_dir, "tiles", "ground", "tile_crater.png")).convert("RGBA")
    
    prop_tree  = Image.open(os.path.join(sprites_dir, "tiles", "nature", "prop_tree.png")).convert("RGBA")
    prop_cactus= Image.open(os.path.join(sprites_dir, "tiles", "nature", "prop_cactus.png")).convert("RGBA")
    
    fort_sandbag = Image.open(os.path.join(sprites_dir, "tiles", "forts", "fort_sandbag.png")).convert("RGBA")
    fort_mine    = Image.open(os.path.join(sprites_dir, "tiles", "forts", "fort_mine.png")).convert("RGBA")
    wall_block   = Image.open(os.path.join(sprites_dir, "tiles", "walls", "wall_block.png")).convert("RGBA")
    
    tank_blue  = Image.open(os.path.join(sprites_dir, "units", "tank_blue.png")).convert("RGBA")
    lt_blue    = Image.open(os.path.join(sprites_dir, "units", "light_tank_blue.png")).convert("RGBA")
    truck_blue = Image.open(os.path.join(sprites_dir, "units", "truck_blue.png")).convert("RGBA")
    
    tank_red   = Image.open(os.path.join(sprites_dir, "units", "tank_red.png")).convert("RGBA")
    ht_red     = Image.open(os.path.join(sprites_dir, "units", "heavy_tank_red.png")).convert("RGBA")

    # 画布大小 960 x 640
    canvas_w, canvas_h = 960, 640
    canvas = Image.new("RGBA", (canvas_w, canvas_h), (210, 230, 245, 255)) # 阳光晴空浅蓝天色背景

    # 绘制草甸渐变天空/地平线背景
    draw = ImageDraw.Draw(canvas)
    for y in range(canvas_h):
        alpha = y / canvas_h
        r = int(195 + 25 * alpha)
        g = int(220 + 20 * alpha)
        b = int(240 - 30 * alpha)
        draw.line([(0, y), (canvas_w, y)], fill=(r, g, b, 255))

    # 地图网格大小 14 x 14
    cols = 12
    rows = 12
    tile_w = 64
    tile_h = 32
    origin_x = canvas_w // 2
    origin_y = 120

    def grid_to_screen(col, row):
        sx = origin_x + (col - row) * (tile_w // 2)
        sy = origin_y + (col + row) * (tile_h // 2)
        return sx, sy

    # 1. 铺设地表瓦片
    for r in range(rows):
        for c in range(cols):
            sx, sy = grid_to_screen(c, r)
            # 中间斜穿一条道路
            if c == 5 or c == 6:
                tile = tile_road
            elif (c, r) == (3, 8):
                tile = tile_crater
            else:
                tile = tile_grass
            
            # 贴图左上角放置
            canvas.paste(tile, (sx - tile_w // 2, sy), tile)

    # 2. 收集地物与单位对象，并按绘制深度 (col + row) 排序进行正交深度渲染
    objects = [
        # (col, row, img, offset_x, offset_y)
        # 自然植被
        (1, 1, prop_tree, 0, -32),
        (2, 1, prop_tree, 0, -30),
        (1, 2, prop_tree, -4, -28),
        (8, 2, prop_tree, 0, -32),
        (9, 3, prop_tree, 6, -30),
        (2, 9, prop_cactus, 0, -34),
        (1, 10, prop_cactus, -6, -32),
        
        # 工事与防御建筑
        (4, 4, wall_block, 0, -42),
        (3, 4, fort_sandbag, 0, -22),
        (7, 7, fort_mine, 0, -16),

        # 蓝方军团 (盟军)
        (2, 5, tank_blue, 0, -56),
        (3, 6, lt_blue, 0, -52),
        (1, 4, truck_blue, 0, -52),

        # 红方敌军 (假想敌)
        (8, 8, ht_red, 0, -56),
        (9, 7, tank_red, 0, -54),
    ]

    # 按深度排序: col + row
    objects.sort(key=lambda obj: (obj[0] + obj[1], obj[1]))

    for c, r, img, off_x, off_y in objects:
        sx, sy = grid_to_screen(c, r)
        px = sx - img.width // 2 + off_x
        py = sy + tile_h // 2 - img.height + off_y
        canvas.paste(img, (px, py), img)

    # 保存合成图
    out_path = os.path.join(sprites_dir, "chibi_battlefield_showcase.png").replace('\\', '/')
    canvas.save(out_path)
    print(f"[SHOWCASE] Generated Chibi Battlefield Preview => {out_path}")

if __name__ == "__main__":
    main()
