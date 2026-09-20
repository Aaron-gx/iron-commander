extends Node
func _ready() -> void:
	var failures := 0
	for path in load("res://tests/check_all.gd").SCRIPTS:
		var script = load(path)
		if script == null or not script.can_instantiate():
			failures += 1
			print("FAIL ", path)
	print("PROJECT SCRIPT CHECK failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)
