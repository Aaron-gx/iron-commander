"""
铁血指挥官 — 写实美术素材获取器

从 Poly Haven (CC0 公共领域) 拉取 PBR 贴图与 HDRI 环境光，供 Blender 渲染管线使用。
所有素材均为 CC0 授权，可自由用于商业项目。

用法:
    python fetch_assets.py            # 下载全部
    python fetch_assets.py --list     # 只列出将要下载的内容
"""

import json
import os
import sys
import urllib.request
import urllib.error

BASE_DIR = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
MAT_DIR = os.path.join(BASE_DIR, "assets", "source", "materials")
HDRI_DIR = os.path.join(BASE_DIR, "assets", "source", "hdri")

API = "https://api.polyhaven.com/files/{}"

# 分辨率：地形需要平铺细节，道具/建筑 1k 足够
RES_TERRAIN = "1k"
RES_PROP = "1k"

# 需要的贴图通道 -> Poly Haven map 名称
CHANNELS = [
    ("diff", "Diffuse"),
    ("nor_gl", "nor_gl"),
    ("rough", "Rough"),
]

# 游戏用途 -> (Poly Haven 素材 ID, 分辨率)
MATERIALS = {
    # ---- 地形 ----
    "plain": ("withered_grass", RES_TERRAIN),  # 枯黄草甸 / 平原（战场基调）
    "grass": ("leafy_grass", RES_TERRAIN),  # 草甸
    "forest": ("forest_ground_04", RES_TERRAIN),  # 林地腐殖土
    "hill": ("rock_ground", RES_TERRAIN),  # 岩石地面（丘陵）
    "highland": ("rocky_gravel", RES_TERRAIN),  # 碎石（高地）
    "road": ("asphalt_02", RES_TERRAIN),  # 龟裂沥青公路
    "building": ("concrete_floor_worn_001", RES_TERRAIN),  # 破损混凝土地坪
    "crater": ("rubble", RES_TERRAIN),  # 弹坑 / 瓦砾
    "sand": ("aerial_sand", RES_TERRAIN),  # 沙地
    "dirt": ("brown_mud_dry", RES_TERRAIN),  # 干燥裸土（弹坑周边/裸地）
    # ---- 建筑 / 道具 ----
    "concrete": ("concrete_wall_003", RES_PROP),  # 混凝土墙
    "cracked_concrete": ("cracked_concrete_wall", RES_PROP),  # 龟裂混凝土（废墟）
    "brick": ("brick_wall_001", RES_PROP),  # 砖墙
    "wood": ("brown_planks_03", RES_PROP),  # 木板
    "metal": ("metal_plate", RES_PROP),  # 钢板
    "rubble": ("rubble", RES_PROP),  # 瓦砾堆
    "pebbles": ("clean_pebbles", RES_PROP),  # 卵石
}

# 环境光：中性晴朗天空，提供写实反射与冷暖对比
HDRI = ("kloppenheim_02_puresky", "2k")


def fetch_json(url):
    req = urllib.request.Request(url, headers={"User-Agent": "IronCommander-ArtPipeline/1.0"})
    with urllib.request.urlopen(req, timeout=45) as r:
        return json.loads(r.read().decode("utf-8"))


def pick_url(files, map_name, res):
    """从 Poly Haven 文件树里取出指定通道/分辨率的下载地址"""
    node = files.get(map_name)
    if not node:
        return None
    for fmt in ("jpg", "png"):
        if res in node and fmt in node[res]:
            return node[res][fmt]["url"]
    return None


def download(url, dest):
    if os.path.exists(dest) and os.path.getsize(dest) > 1024:
        return "cached"
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    req = urllib.request.Request(url, headers={"User-Agent": "IronCommander-ArtPipeline/1.0"})
    tmp = dest + ".part"
    with urllib.request.urlopen(req, timeout=120) as r, open(tmp, "wb") as f:
        while True:
            chunk = r.read(1 << 16)
            if not chunk:
                break
            f.write(chunk)
    os.replace(tmp, dest)
    return "ok"


def main():
    dry = "--list" in sys.argv
    os.makedirs(MAT_DIR, exist_ok=True)
    os.makedirs(HDRI_DIR, exist_ok=True)

    total = 0
    for key, (slug, res) in sorted(MATERIALS.items()):
        try:
            files = fetch_json(API.format(slug))
        except Exception as e:
            print(f"[FAIL] {key} ({slug}): API error {e}")
            continue
        for suffix, map_name in CHANNELS:
            url = pick_url(files, map_name, res)
            if not url:
                print(f"[SKIP] {key}/{suffix}: no {map_name} @{res}")
                continue
            dest = os.path.join(MAT_DIR, slug, f"{slug}_{suffix}.jpg")
            if dry:
                print(f"[PLAN] {key:16} -> {dest}")
                total += 1
                continue
            try:
                st = download(url, dest)
                total += 1
                print(f"[{st.upper():5}] {key:16} {suffix:6} {os.path.basename(dest)}")
            except Exception as e:
                print(f"[FAIL] {key}/{suffix}: {e}")

    slug, res = HDRI
    try:
        files = fetch_json(API.format(slug))
        url = None
        node = files.get("hdri")
        if node and res in node and "hdr" in node[res]:
            url = node[res]["hdr"]["url"]
        if url:
            dest = os.path.join(HDRI_DIR, f"{slug}_{res}.hdr")
            if dry:
                print(f"[PLAN] HDRI -> {dest}")
            else:
                st = download(url, dest)
                total += 1
                print(f"[{st.upper():5}] HDRI             {os.path.basename(dest)}")
        else:
            print(f"[FAIL] HDRI {slug}: no hdr @{res}")
    except Exception as e:
        print(f"[FAIL] HDRI {slug}: {e}")

    print(f"\n完成：{total} 个文件 -> {MAT_DIR}")


if __name__ == "__main__":
    main()
