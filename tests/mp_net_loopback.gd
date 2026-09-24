class_name MpNetLoopback
extends RefCounted
## 进程内「真机双开」辅助：再拉起一个 Godot 进程当对端，本进程充当另一端，
## 通过 127.0.0.1 的真实 ENet 连接验证 NetworkManager / CommandBus 的线上路径。
##
## 为什么不直接在单进程内开两个 ENet peer：Godot 的 Autoload（NetworkManager /
## CommandBus）挂在 /root 下，只能使用默认 MultiplayerAPI，而默认 API 同一时刻
## 只支持一个 peer。要验证真实 RPC，必须两个进程。

const PEER_SCENE := "res://tests/mp_peer_main.tscn"


static func godot_executable() -> String:
	var candidates := [
		"E:/Windows/桌面/Godot_v4.7.2-stable_win64_console.exe",
		"E:\\Windows\\桌面\\Godot_v4.7.2-stable_win64_console.exe",
	]
	for c in candidates:
		if FileAccess.file_exists(c):
			return c
	return ""


## 拉起一个对端进程。role: host | client。
static func launch_peer(role: String, port: int, out_path: String) -> int:
	var exe := godot_executable()
	if exe == "":
		return -1
	var proj := ProjectSettings.globalize_path("res://")
	var args := [
		"--headless",
		"--path", proj,
		PEER_SCENE,
		"--",
		"--role=%s" % role,
		"--port=%d" % port,
		"--out=%s" % out_path,
	]
	return OS.create_process(exe, args)


## 轮询等待对端写出结果文件；返回解析后的字典（超时返回空）。
static func await_result(path: String, timeout_sec: float) -> Dictionary:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if FileAccess.file_exists(path):
			var f := FileAccess.open(path, FileAccess.READ)
			if f != null:
				var txt := f.get_as_text()
				f.close()
				if txt.strip_edges() != "":
					var parsed = JSON.parse_string(txt)
					if typeof(parsed) == TYPE_DICTIONARY:
						return parsed
		OS.delay_msec(80)
	return {}


static func temp_result_path(tag: String) -> String:
	return ProjectSettings.globalize_path("user://mp_%s_%d.json" % [tag, Time.get_ticks_msec()])
