class_name MpHarness
extends RefCounted
## 多人验收公用夹具：在同一进程内构造多份真实 battle_scene 实例并受控驱动 tick。

const SEED := 424242
const TICK_DELTA := 0.1


static func base_cfg(mode: String, peer_id: int, players: Dictionary, map_id: String) -> Dictionary:
	return {
		"mode": mode,
		"map_id": map_id,
		"seed": SEED,
		"difficulty": 3,
		"ai_enabled": mode == "coop",
		"players": players.duplicate(true),
		"local_peer_override": peer_id,
		"tutorial": false,
	}


static func make(parent: Node, cfg: Dictionary) -> Node:
	GameManager.pending_battle = cfg
	var s: Node = load("res://scenes/battle/battle_scene.tscn").instantiate()
	s.mp_manual_drive = true
	parent.add_child(s)
	return s


static func ids(inst: Node) -> Array:
	var out: Array = []
	for u in inst.ctx.units_sorted():
		out.append(int(u.net_id))
	return out


static func enemy_ids(inst: Node) -> Array:
	var out: Array = []
	for u in inst.ctx.units_sorted():
		if int(u.team) == Unit.Team.ENEMY:
			out.append(int(u.net_id))
	return out


static func tiles(count: int, x: int) -> Array:
	var out: Array = []
	for i in count:
		out.append(Vector2i(x, 4 + i * 3))
	return out


static func deploy_cmds(inst: Node, peer_id: int, tl: Array) -> Array:
	return inst.mp_debug_deploy_all(peer_id, tl)


## 两份实例同步推进一个 tick。
## 批次先按 (sender, seq) 固定排序（与 CommandBus.apply_batch 语义一致），
## 再以同一顺序应用到两端 —— 保证净 ID 分配顺序与命令执行顺序跨端一致。
static func sorted_batch(batch: Array) -> Array:
	var out: Array = batch.duplicate()
	out.sort_custom(func(x, y):
		var sx := int(x.get("sender", 0))
		var sy := int(y.get("sender", 0))
		if sx != sy:
			return sx < sy
		return int(x.get("seq", 0)) < int(y.get("seq", 0)))
	return out


static func step(a: Node, b: Node, batch: Array = []) -> void:
	if not batch.is_empty():
		var ordered := sorted_batch(batch)
		a.mp_debug_apply_commands(ordered)
		b.mp_debug_apply_commands(ordered)
	a.mp_debug_step()
	b.mp_debug_step()


static func kill_unit(inst: Node, net_id: int) -> void:
	var u = inst.ctx.find_unit(net_id)
	if u != null and is_instance_valid(u) and not u.dead:
		u.take_damage(999999, null)


static func cmd(type: int, payload: Dictionary, sender: int) -> Dictionary:
	return {"type": type, "payload": payload, "sender": sender}
