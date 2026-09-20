extends SceneTree

func _init() -> void:
	var r: Dictionary = AutoResolve.resolve(["infantry_rifle"], ["infantry_rifle"])
	print("[PROBE] AutoResolve ok ratio=%.2f" % float(r["ratio"]))
	print("[PROBE] WeatherSys fog sight=%s" % str(WeatherSys.sight_mult("fog")))
	print("[PROBE] classes registered: %s" % str(ClassDB.class_exists("AutoResolve")))
	quit(0)
