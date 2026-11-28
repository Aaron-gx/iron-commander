# 铁血指挥官 (Iron Commander)

2.5D 现代战争策略游戏 · 核心战斗原型 —— 基于 Godot 4.7 开发。

指挥多兵种部队在战区地图上对抗 AI 敌人：视野侦查、火力压制、团级命令下发、多人联机对战。

## 功能特性

- **断箭式遭遇战**：组卡出击（9 兵种类别 / 点数-类别-份数三层约束）、部署点经济（收入随已部署价值衰减、占区加成）、卡组购兵、胜利点/歼灭/战力枯竭胜负、敌方镜像经济 AI、武装直升机（可操控空中单位 + 对空交战规则 + 防空优先）、固定翼出击制（待命-出击-返航-整备）、烟雾遮蔽（见 `SKIRMISH_ACCEPTANCE.md`）
- **多兵种部队**：突击兵、狙击手、医疗兵、工兵、迫击炮、机枪、反坦克、电台等十余种兵种，各有独立模型与定位
- **战区级指挥 AI**：集团军/师/团三级花名册、接管/交还判定、团级命令下发，AI 自主决策与作战
- **视野系统**：按兵种分档视野，加入高差与隐蔽修正，AI 自动前出侦察
- **战术动作**：路线逐段规划、医疗救治、重伤退向掩体、掩体利用
- **多人联机**：主机/客机模式，网络状态同步与命令总线
- **渲染优化**：程序化水面着色器、地形各向异性过滤与近景细节层，低配 GPU 友好
- **C++ 性能内核**：Godot GDExtension（`perf_kernels`），提供底层性能算子

## 技术栈

| 组件 | 说明 |
|------|------|
| 引擎 | Godot 4.7 (GDScript) |
| 性能扩展 | C++ GDExtension（`native/` 源码，仓库内置编译产物 `bin/`） |
| 联机 | 内置多人同步（SyncState / CommandBus） |
| 测试 | Godot 场景内测试脚本（`tests/`） |

## 目录结构

```
iron_commander/
├── project.godot          # Godot 工程配置
├── scenes/                # 场景（主菜单、战斗、战役、模型展示）
├── scripts/               # GDScript（battle / campaign / core / demo / menu / models / multiplayer / tools）
├── assets/                # 模型、贴图、音频、UI
├── shaders/               # 着色器（地形、水面等）
├── tests/                 # 自动化测试脚本
├── config/                # 运行时配置
├── native/                # GDExtension C++ 源码（godot-cpp 以子模块引入）
└── bin/                   # GDExtension 编译产物（Windows x86_64）
```

## 运行方式

1. 安装 [Godot 4.7.2](https://godotengine.org/)（Windows x86_64）
2. 用 Godot 打开 `project.godot`，直接运行主场景（主菜单）

多人联机可参考根目录的 `启动多人-主机.bat` / `启动多人-客机.bat` 启动方式。

> 克隆时如需从源码重新构建 C++ 扩展：`git submodule update --init` 后按 `native/README.md` 构建。仓库已内置编译好的 DLL（`bin/`），不构建也能直接运行。

## 环境要求

- Windows 10/11 x64（当前扩展仅提供 Windows 构建）
- 显卡：低配集显亦可运行（项目针对低配 GPU 做了渲染优化）

## 验收与报告

仓库内附各阶段的验收报告（`*_ACCEPTANCE.md`）与 AI 训练报告（`AI_TRAINING_REPORT.md`），记录了开发过程中的功能验收与性能基准。

## 许可

未指定（见 [LICENSE](LICENSE) —— 目前无许可证文件，请与作者联系获取授权）。
