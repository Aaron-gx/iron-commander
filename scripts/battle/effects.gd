class_name Effects
extends Node2D
## 战斗特效：曳光弹、迫击炮弹道、爆炸、伤害数字、阵亡特效

const IsoRenderer = preload("res://scripts/battle/iso_renderer.gd")
const SpriteLoader = preload("res://scripts/battle/sprite_loader.gd")

signal shake_requested(strength: float)

var _shell_scene_hint := 0

## 表现层私有随机源：与仿真随机流隔离，避免污染锁步确定性序列。
var _vrng: RandomNumberGenerator = null

## 多人模式：炮弹弹道（决定落点与溅射结算时刻）必须由固定 tick 驱动，
## 否则同一发炮弹在各端落地的 tick 不同 → 漂移。
var sim_driven := false


func sim_step(dt: float) -> void:
	for c in get_children():
		if c is Shell and is_instance_valid(c):
			c.sim_step(dt)


func _visual_rng() -> RandomNumberGenerator:
	if _vrng == null:
		_vrng = RandomNumberGenerator.new()
		_vrng.randomize()
	return _vrng


func tracer(from: Vector2, to: Vector2, team: int) -> void:
	var line := Line2D.new()
	line.points = PackedVector2Array([from, to])
	line.width = 2.0
	line.default_color = Color(1.0, 0.9, 0.4, 0.9) if team == 0 else Color(1.0, 0.6, 0.35, 0.9)
	line.z_index = 100
	add_child(line)
	var tween := create_tween()
	tween.tween_property(line, "modulate:a", 0.0, 0.07)
	tween.tween_callback(line.queue_free)


func mortar_shell(from: Vector2, to: Vector2, weapon, shooter, splash_cb: Callable) -> void:
	var shell := Shell.new()
	shell.setup(from, to, weapon, shooter, splash_cb)
	shell.sim_driven = sim_driven
	shell.done.connect(_on_shell_done)
	add_child(shell)


func _on_shell_done(shell: Shell) -> void:
	explosion(shell.to, shell.weapon.splash_radius * BattleMap.TILE)
	if shell.splash_cb.is_valid():
		var shooter = shell.shooter if (shell.shooter != null and is_instance_valid(shell.shooter)) else null
		shell.splash_cb.call(shell.to, shell.weapon, shooter)


func explosion(pos: Vector2, radius: float) -> void:
	shake_requested.emit(clampf(radius / 24.0, 3.0, 9.0))
	var blast := Blast.new()
	blast.setup(pos, radius)
	add_child(blast)
	var vr := _visual_rng()
	for i in 5:
		var puff := SmokePuff.new()
		puff.setup(pos + Vector2(vr.randf_range(-14, 14), vr.randf_range(-14, 14)), vr.randf_range(6, 13))
		add_child(puff)


func order_marker(pos: Vector2, color: Color) -> void:
	var ring := Blast.new()
	ring.setup(pos, 16.0)
	ring.ring_only = true
	ring.ring_color = color
	add_child(ring)


func hit_spark(pos: Vector2) -> void:
	var s := Spark.new()
	s.setup(pos, Color(1.0, 0.85, 0.4), 5)
	add_child(s)


func dirt_puff(pos: Vector2) -> void:
	var s := Spark.new()
	s.setup(pos, Color(0.5, 0.42, 0.3), 4)
	add_child(s)


func damage_number(pos: Vector2, amount: int, friendly: bool) -> void:
	var l := Label.new()
	l.text = str(amount)
	l.add_theme_font_override("font", UITheme.get_font())
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4) if friendly else Color(1.0, 0.92, 0.5))
	l.z_index = 120
	l.position = pos + Vector2(_visual_rng().randf_range(-10, 10), -30)
	add_child(l)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(l, "position:y", l.position.y - 26, 0.7)
	tween.tween_property(l, "modulate:a", 0.0, 0.7)
	tween.chain().tween_callback(l.queue_free)


func text_popup(pos: Vector2, text: String, color := UITheme.COL_ACCENT) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", UITheme.get_font())
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", color)
	l.z_index = 120
	l.position = pos + Vector2(-20, -38)
	add_child(l)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(l, "position:y", l.position.y - 22, 0.9)
	tween.tween_property(l, "modulate:a", 0.0, 0.9)
	tween.chain().tween_callback(l.queue_free)


func death_effect(pos: Vector2, team: int) -> void:
	var ring := Blast.new()
	ring.setup(pos + Vector2(0, 6), 26)
	ring.ring_only = true
	add_child(ring)
	var l := Label.new()
	l.text = "✕"
	l.add_theme_font_override("font", UITheme.get_font())
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", Color(0.9, 0.3, 0.25) if team == 1 else Color(0.45, 0.65, 0.9))
	l.z_index = 120
	l.position = pos + Vector2(-6, -20)
	add_child(l)
	var tween := create_tween()
	tween.tween_property(l, "modulate:a", 0.0, 1.0)
	tween.tween_callback(l.queue_free)


# ==================== 内部特效节点 ====================

class Shell extends Node2D:
	signal done(shell: Shell)

	var from: Vector2
	var to: Vector2
	var weapon
	var shooter
	var splash_cb: Callable
	var t := 0.0
	var flight := 1.0
	var peak := 90.0
	var sim_driven := false

	func setup(p_from: Vector2, p_to: Vector2, p_weapon, p_shooter, p_cb: Callable) -> void:
		from = p_from
		to = p_to
		weapon = p_weapon
		shooter = p_shooter
		splash_cb = p_cb
		flight = 0.9 + from.distance_to(to) / 700.0
		peak = 60.0 + from.distance_to(to) * 0.18
		z_index = 110

	func _process(delta: float) -> void:
		if sim_driven:
			return
		sim_step(delta)

	## 确定性弹道推进：多人下由 Effects.sim_step 以固定 tick 调用。
	func sim_step(delta: float) -> void:
		t += delta / flight
		if t >= 1.0:
			t = 1.0
			done.emit(self)
			queue_free()
			return
		position = from.lerp(to, t)
		position.y -= sin(PI * t) * peak
		queue_redraw()

	func _draw() -> void:
		draw_circle(Vector2.ZERO, 3.0, Color(0.15, 0.15, 0.15))
		draw_circle(Vector2.ZERO, 1.5, Color(0.5, 0.5, 0.5))


class Blast extends Node2D:
	var pos: Vector2
	var radius := 30.0
	var t := 0.0
	var ring_only := false
	var ring_color := Color(0.9, 0.35, 0.25)

	func setup(p: Vector2, r: float) -> void:
		pos = p
		radius = r
		z_index = 105

	func _process(delta: float) -> void:
		t += delta * 2.8
		if t >= 1.0:
			queue_free()
		queue_redraw()

	func _draw() -> void:
		var r := radius * (0.3 + 0.7 * t)
		if ring_only:
			var hw := r * 0.9
			var hh := r * 0.45
			var pts := IsoRenderer.get_iso_diamond_points(hw, hh)
			for i in pts.size():
				pts[i] += pos
			draw_polyline(pts + PackedVector2Array([pts[0]]), Color(ring_color.r, ring_color.g, ring_color.b, 1.0 - t), 2.5)
			return
		var exp_tex := SpriteLoader.get_explosion_texture()
		if exp_tex:
			var scale_factor := 0.8 + 0.5 * t
			var tw := float(exp_tex.get_width()) * scale_factor
			var th := float(exp_tex.get_height()) * scale_factor
			var alpha := 1.0 - t
			draw_texture_rect(exp_tex, Rect2(pos.x - tw * 0.5, pos.y - th * 0.7, tw, th), false, Color(1, 1, 1, alpha))
		else:
			draw_circle(pos, r * 0.55, Color(1.0, 0.75, 0.25, 0.85 * (1.0 - t)))
			draw_circle(pos, r * 0.3, Color(1.0, 0.95, 0.7, 0.95 * (1.0 - t)))
			draw_arc(pos, r, 0, TAU, 28, Color(1.0, 0.6, 0.2, 0.8 * (1.0 - t)), 4.0)


class SmokePuff extends Node2D:
	var pos: Vector2
	var radius := 8.0
	var t := 0.0

	func setup(p: Vector2, r: float) -> void:
		pos = p
		radius = r
		z_index = 104

	func _process(delta: float) -> void:
		t += delta * 1.4
		if t >= 1.0:
			queue_free()
		queue_redraw()

	func _draw() -> void:
		var alpha := 0.5 * (1.0 - t)
		draw_circle(pos + Vector2(0, -t * 20), radius * (1.0 + t), Color(0.35, 0.33, 0.3, alpha))


class Spark extends Node2D:
	var pos: Vector2
	var color := Color.YELLOW
	var radius := 4.0
	var t := 0.0

	func setup(p: Vector2, c: Color, r: float) -> void:
		pos = p
		color = c
		radius = r
		z_index = 103

	func _process(delta: float) -> void:
		t += delta * 6.0
		if t >= 1.0:
			queue_free()
		queue_redraw()

	func _draw() -> void:
		draw_circle(pos, radius * (1.0 - t), Color(color.r, color.g, color.b, 1.0 - t))
		draw_circle(pos, radius * 0.4 * (1.0 - t), Color(1, 1, 1, 0.8 * (1.0 - t)))
