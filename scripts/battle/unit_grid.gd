class_name UnitGrid
extends RefCounted
## 2D 战役空间哈希：把单位按格分桶，供邻域半径查询（分离力 / 索敌 / 溅射）复用。
##
## 确定性契约（锁步安全，务必遵守）：
## - 不使用任何全局或私有随机数；
## - `query_radius()` 的结果顺序稳定：固定按格坐标 (cy, cx) 升序遍历，格内保持
##   `rebuild()` 传入数组的写入顺序（调用方按 net_id 升序传入即得稳定顺序）；
##   因此「同一状态 + 同一查询」在任何一端都得到逐元素相同的数组；
## - `rebuild()` 复用桶数组，只清空「上一次用过的格」，避免每帧整表重建带来的分配风暴。
##
## 典型用法（每模拟步一次）：
##     grid.begin_step(ctx.units_sorted())
##     var near := grid.query_radius(center, radius)

## 默认格边长。取 1 个瓦片（48px），与单位最大碰撞直径（34+34=68px）同量级，
## 邻域查询一般只需 3×3~5×5 格。
const DEFAULT_CELL := 48.0

## 格边长（>0）。
var cell_size: float = DEFAULT_CELL

# Vector2i -> Array（格内单位，保持写入顺序）
var _cells: Dictionary = {}
# 上一次重建用过的格键（用于精确清理，避免 Dictionary.clear() 的整体重建）
var _used: Array = []
# 最近一次 begin_step/rebuild 输入的单位数组（惰性重建时使用）
var _units: Array = []
# 模拟步序号与已完成重建的步序号：两者不等时，下一次查询前惰性重建。
var _step := 0
var _built_step := -1


func _init(p_cell_size: float = DEFAULT_CELL) -> void:
	cell_size = maxf(8.0, p_cell_size)


func _cell_of(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / cell_size), floori(p.y / cell_size))


## 进入新的模拟步并缓存单位数组。真正的分桶重建延迟到本步第一次查询时执行，
## 保证「每步只重建一次」，且不依赖父/子节点 _process 的调用顺序。
func begin_step(units: Array) -> void:
	_units = units
	_step += 1


## 立即按给定数组重建分桶（调用方需保证随后查询使用的仍是这批位置）。
func rebuild(units: Array) -> void:
	_units = units
	_step += 1
	_do_rebuild()


## 返回与 `center` 距离 `<= radius` 的单位（顺序稳定，见文件头确定性契约）。
func query_radius(center: Vector2, radius: float) -> Array:
	var out: Array = []
	if radius < 0.0:
		return out
	if _built_step != _step:
		_do_rebuild()
	var r2 := radius * radius
	var min_x := floori((center.x - radius) / cell_size)
	var max_x := floori((center.x + radius) / cell_size)
	var min_y := floori((center.y - radius) / cell_size)
	var max_y := floori((center.y + radius) / cell_size)
	for cy in range(min_y, max_y + 1):
		for cx in range(min_x, max_x + 1):
			var bucket: Array = _cells.get(Vector2i(cx, cy), [])
			for u in bucket:
				if (u.position - center).length_squared() <= r2:
					out.append(u)
	return out


func clear() -> void:
	for k in _used:
		var arr: Array = _cells.get(k, [])
		arr.clear()
	_used.clear()
	_cells.clear()
	_units = []
	_step = 0
	_built_step = -1


func unit_count() -> int:
	return _units.size()


func cell_count() -> int:
	return _used.size()


func _do_rebuild() -> void:
	# 只清空上一帧用过的格，复用其桶数组；不清空整个 Dictionary。
	for k in _used:
		var arr: Array = _cells.get(k, [])
		arr.clear()
	_used.clear()
	for u in _units:
		if u == null or not is_instance_valid(u):
			continue
		var k := _cell_of(u.position)
		var bucket: Array
		if _cells.has(k):
			bucket = _cells[k]
		else:
			bucket = []
			_cells[k] = bucket
		bucket.append(u)
		_used.append(k)
	_built_step = _step
