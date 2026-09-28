@echo off
chcp 65001 >nul
title 铁血指挥官 - 多人模式验收
echo 正在运行多人模式 headless 验收套件...
echo （地基 / 零漂移 / 合作战 / PvP / 观战 / 天梯 共 6 套）
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\iron_commander\tests\run_mp_acceptance.ps1"
echo.
echo 验收结束，日志位于 mp_acceptance_logs\
pause
exit

