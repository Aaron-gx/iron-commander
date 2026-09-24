class_name SyncRNG
extends RefCounted
## 确定性随机数发生器（xorshift32）。
##
## 锁步铁律：多人模式下所有**仿真**随机必须走本类，禁止直接调用 Godot 全局
## `randf()/randi()`。表现层（特效/天气/相机/音效）请使用各自私有的
## `RandomNumberGenerator`，否则会污染共享随机序列，造成跨端漂移。
##
## 内部状态可存取（`get_state/set_state`），用于快照重建后随机序列的续接。

const _DEFAULT_SEED := 0x2545F491

var _state: int = _DEFAULT_SEED


func seed_rng(seed_value: int) -> void:
	_state = (seed_value & 0x7FFFFFFF)
	if _state == 0:
		_state = _DEFAULT_SEED


func get_state() -> int:
	return _state


func set_state(s: int) -> void:
	_state = (s & 0x7FFFFFFF)
	if _state == 0:
		_state = _DEFAULT_SEED


## 返回非负 31 位整数。
func next_int() -> int:
	var x: int = _state
	x ^= (x << 13) & 0xFFFFFFFF
	x ^= (x >> 17)
	x ^= (x << 5) & 0xFFFFFFFF
	_state = x & 0x7FFFFFFF
	return _state


## [0, 1] 区间的浮点随机（1550 万级分辨率，足以覆盖战斗波动）。
func randf() -> float:
	return float(next_int() & 0xFFFFFF) / float(0xFFFFFF)


func randf_range(a: float, b: float) -> float:
	# 注意：这里刻意内联 next_int()，不裸调 randf()，避免与 Godot 内建全局
	# randf()/randf_range() 产生任何名字解析歧义（内建同名会导致跨端漂移）。
	return a + (b - a) * float(next_int() & 0xFFFFFF) / float(0xFFFFFF)


func randi_range(a: int, b: int) -> int:
	if b <= a:
		return a
	return a + next_int() % (b - a + 1)


func rand_choice(arr: Array):
	if arr.is_empty():
		return null
	return arr[next_int() % arr.size()]
