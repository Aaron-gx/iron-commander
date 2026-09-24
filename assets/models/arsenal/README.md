# 装备库

34 类原生 3D 模型，每类提供 .tscn 与 .glb。GLB 可以在 Blender 中导入。

模型由 `scripts/models/` 下的写实重建生成器产出（`unit_model_catalog.gd` 分派到
kit/vehicles/guns/aircraft/forts/weapons 各族构建器），中型坦克复用
`tank_model_3d.gd` 的可动炮塔结构。通过 `tests/export_arsenal.tscn` 重新导出。

风格目标为仿真军用装备：履带走线 + 独立链节、负重轮/主动轮/托带轮、倾角装甲轮廓、
炮盾/热护套/制退器、驾驶室/风挡/翼子板、雷达碟与光电头、烟幕发射器、天线等。
运行时游戏直接调用生成器；本目录文件供外部查看与二次编辑。
