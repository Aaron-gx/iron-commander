@echo off
chcp 65001 >nul
title 铁血指挥官 - 多人大厅（主机）
echo 正在以「主机」身份启动《铁血指挥官》多人大厅...
echo   1) 进入游戏后选择「多人模式」
echo   2) 点击「创建房间」（监听端口 7777）
echo   3) 等待队友加入并点击「就绪」，然后点「开始战斗」
echo.
start "" "E:\Windows\桌面\Godot_v4.7.2-stable_win64.exe" --path "%~dp0..\iron_commander" "res://scenes/multiplayer/lobby_scene.tscn"
exit

