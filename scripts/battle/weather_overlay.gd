class_name WeatherOverlay
extends CanvasLayer
## 全屏天气覆盖层：色调 + 雨/雾/夜粒子效果（不阻挡输入）

var weather := "clear":
	set(v):
		weather = v
		_refresh()

var _canvas: Control
var _t := 0.0
var _drops: Array = []
var _fog_wisps: Array = []

## 表现层私有随机源：与仿真随机流隔离（雨滴/雾团/闪电不参与锁步一致性）。
var _vrng := RandomNumberGenerator.new()


func _init() -> void:
	layer = 15
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw)
	add_child(_canvas)


func _refresh() -> void:
	_vrng.randomize()
	_drops.clear()
	_fog_wisps.clear()
	match weather:
		"rain":
			for i in 220:
				_drops.append({
					"x": _vrng.randf() * 2000.0, "y": _vrng.randf() * 1200.0,
					"len": _vrng.randf_range(14, 26), "speed": _vrng.randf_range(900, 1400),
					"alpha": _vrng.randf_range(0.10, 0.30),
				})
		"fog":
			for i in 26:
				_fog_wisps.append({
					"x": _vrng.randf() * 2000.0, "y": _vrng.randf() * 1200.0,
					"r": _vrng.randf_range(120, 320), "speed": _vrng.randf_range(8, 26),
					"alpha": _vrng.randf_range(0.05, 0.12),
				})
	_canvas.queue_redraw()


func _process(delta: float) -> void:
	if _drops.is_empty() and _fog_wisps.is_empty():
		return
	_t += delta
	for d in _drops:
		d["y"] += d["speed"] * delta
		d["x"] -= 120.0 * delta
		if d["y"] > 1200.0:
			d["y"] = -30.0
			d["x"] = _vrng.randf() * 2100.0
	for w in _fog_wisps:
		w["x"] += w["speed"] * delta
		if w["x"] - w["r"] > 2000.0:
			w["x"] = -w["r"]
	_canvas.queue_redraw()


func _draw() -> void:
	var rect := Rect2(0, 0, 1920, 1080)
	var vp := _canvas.get_viewport()
	if vp != null:
		rect = vp.get_visible_rect()
	var tint := WeatherSys.tint(weather)
	if tint.a > 0.0:
		_canvas.draw_rect(rect, tint)
	match weather:
		"rain":
			var col := Color(0.65, 0.72, 0.85)
			for d in _drops:
				_canvas.draw_line(
					Vector2(d["x"], d["y"]),
					Vector2(d["x"] - d["len"] * 0.16, d["y"] + d["len"]),
					Color(col.r, col.g, col.b, d["alpha"]), 1.2)
			# 偶发闪电
			if _vrng.randf() < 0.002:
				_canvas.draw_rect(rect, Color(1, 1, 1, 0.10))
		"fog":
			for w in _fog_wisps:
				_canvas.draw_circle(Vector2(w["x"], w["y"]), w["r"],
					Color(0.75, 0.78, 0.75, w["alpha"]))
		"night":
			# 暗角 + 探照灯般的月光带
			var c := rect.size / 2.0
			for i in 6:
				var t := i / 6.0
				_canvas.draw_circle(c + Vector2(0, -520 + i * 6), 700 + i * 60,
					Color(0.02, 0.04, 0.12, 0.028))
