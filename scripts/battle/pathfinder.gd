class_name PathFinder
extends RefCounted
## A* 寻路（8向，禁止穿角，地形移动成本）

const DIRS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]


static func _octile(a: Vector2i, b: Vector2i) -> float:
	var dx := absi(a.x - b.x)
	var dy := absi(a.y - b.y)
	return maxf(dx, dy) + 0.4142 * minf(dx, dy)


static func find_path_tiles(map: BattleMap, start: Vector2i, goal: Vector2i, vehicle := false) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if not map.in_bounds(start) or not map.in_bounds(goal):
		return path
	if not map.is_walkable_for(goal, vehicle):
		return path
	if start == goal:
		path.append(start)
		return path

	var g_score := {}
	var came_from := {}
	var open: Array[Vector2i] = [start]
	var in_open := {}
	g_score[start] = 0.0
	in_open[start] = true

	while not open.is_empty():
		var best_i := 0
		var best_f := INF
		for i in open.size():
			var node: Vector2i = open[i]
			var f: float = g_score[node] + _octile(node, goal) * 0.5
			if f < best_f:
				best_f = f
				best_i = i
		var current: Vector2i = open[best_i]
		if current == goal:
			path.append(current)
			while came_from.has(current):
				current = came_from[current]
				path.append(current)
			path.reverse()
			return path
		open.remove_at(best_i)
		in_open.erase(current)

		for dir in DIRS:
			var nb := current + dir
			if not map.is_walkable_for(nb, vehicle):
				continue
			if dir.x != 0 and dir.y != 0:
				if not map.is_walkable_for(Vector2i(current.x + dir.x, current.y), vehicle) \
						or not map.is_walkable_for(Vector2i(current.x, current.y + dir.y), vehicle):
					continue
			var step: float = map.move_cost_for(nb, vehicle) * (1.4142 if dir.x != 0 and dir.y != 0 else 1.0)
			var cost: float = g_score[current] + step
			if not g_score.has(nb) or cost < g_score[nb]:
				g_score[nb] = cost
				came_from[nb] = current
				if not in_open.has(nb):
					open.append(nb)
					in_open[nb] = true
	return path
