@echo off
chcp 65001 >nul
start "" "E:\Windows\桌面\Godot_v4.7.2-stable_win64.exe" --path "%~dp0..\iron_commander" res://scenes/demo/grand_battlefield_3d.tscn
exit

