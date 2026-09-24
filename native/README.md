# PerfKernels — 铁血指挥官的 C++ 性能内核 (GDExtension)

`铁血指挥官 (Iron Commander)` 的 Godot GDExtension 源码，为低配 GPU 场景提供底层性能算子，编译产物直接写入游戏工程的 `bin/`。

## 内容

- `src/` — GDExtension 源码（GDScript 性能热点的 C++ 实现：perf_kernels、traffic_index）
- `SConstruct` / `build.ps1` — SCons 构建脚本（Windows/MinGW-w64）
- `godot-cpp` — 子模块，指向 [godotengine/godot-cpp](https://github.com/godotengine/godot-cpp)

## 构建

依赖：SCons、MinGW-w64（g++），Godot 4.7 API（`api_version` 固定在 `4.7`）。

```powershell
# 从 iron_commander 仓库根目录执行
git submodule update --init   # 拉取 godot-cpp
powershell -File native\build.ps1
```

构建产物输出到 `../bin/`（即 `iron_commander/bin/`），由 `perf_kernels.gdextension` 以 `res://bin/...` 引用。

> 注意：请始终通过 `build.ps1` 构建 —— 它会先把 MinGW-w64 加入 PATH，直接跑 `scons` 在本机找不到 g++。

## 许可

MIT（见 [LICENSE](LICENSE)）。
