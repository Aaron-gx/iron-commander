@echo off
chcp 65001 >nul
title 铁血指挥官 - V10 性能基准（约 60 秒，会开一个游戏窗口）
echo 正在运行 V10 三场景基准（paused / march / battle）...
echo 结果输出到 benchmark_v10.log 与 iron_commander/build/v10_benchmark.json
"E:\Windows\桌面\Godot_v4.7.2-stable_win64_console.exe" --path "%~dp0..\iron_commander" --resolution 1280x720 res://tests/benchmark_v10.gd > "%~dp0benchmark_v10.log" 2>&1
echo 完成。关键数字：
findstr /C:"BENCHMARK " "%~dp0benchmark_v10.log"
pause

