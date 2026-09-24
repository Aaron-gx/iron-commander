class_name Determinism
extends RefCounted
## 确定性工具：固定遍历顺序、数值量化、整数哈希。
##
## 锁步下「遍历顺序」与「浮点比较」都是隐蔽的漂移源。本类提供统一入口：
## - `sorted_by_net_id()`：把散乱的单位集合变成固定顺序，替代 `get_nodes_in_group`
## - `quantize_pos()/quantize_f()`：把浮点量化成整数后再参与校验和，规避格式化差异
## - `fnv1a_ints()`：纯整数哈希，跨端逐位一致

## 位置量化步长（1/100 像素）。
const POS_QUANT := 100.0
## 标量量化步长（1/100）。
const VAL_QUANT := 100.0


static func quantize_pos(p: Vector2) -> Vector2i:
	return Vector2i(int(round(p.x * POS_QUANT)), int(round(p.y * POS_QUANT)))


static func quantize_f(v: float) -> int:
	return int(round(v * VAL_QUANT))


## 按 `net_id` 升序排序（净 ID 由命令顺序决定，各端一致）。
static func sorted_by_net_id(units: Array) -> Array:
	var out: Array = units.duplicate()
	out.sort_custom(func(a, b): return int(a.net_id) < int(b.net_id))
	return out


## FNV-1a 32 位整数哈希。输入数组元素按 int 处理。
static func fnv1a_ints(values: Array) -> int:
	var h: int = 0x811C9DC5
	for v in values:
		h = h ^ (int(v) & 0xFFFFFFFF)
		h = (h * 16777619) & 0xFFFFFFFF
	return h


static func fnv1a_ints_combine(h: int, v: int) -> int:
	h = h ^ (v & 0xFFFFFFFF)
	return (h * 16777619) & 0xFFFFFFFF


const FNV_BASIS: int = 0x811C9DC5
