@echo off
chcp 65001 >nul
title 铁血指挥官 - 多人大厅（客机）
echo 正在以「客机」身份启动《铁血指挥官》多人大厅...
echo   1) 进入大厅后确认主机 IP（默认 127.0.0.1，局域网请填主机内网 IP）
echo   2) 点击「加入房间」
echo   3) 连接成功后点击「就绪」，等待主机开始战斗
echo.
start "" "E:\Windows\桌面\Godot_v4.7.2-stable_win64.exe" --path "%~dp0..\iron_commander" "res://scenes/multiplayer/lobby_scene.tscn"
exit

