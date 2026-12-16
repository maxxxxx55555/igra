extends Node
## ObjectPool — универсальный пул объектов для врагов, пикапов, частиц.
## Использование:
##   ObjectPool.register("enemy", preload("res://scenes/enemies/shadow_3d.tscn"), 8)
##   var inst = ObjectPool.get_instance("enemy")
##   ObjectPool.return_instance("enemy", inst)

const MAX_PER_KEY := 16
const MAX_TOTAL := 48
var _pools: Dictionary = {}

func register(key: StringName, scene: PackedScene, initial_count: int = 4) -> void:
	if _pools.has(key) or scene == null or not scene.can_instantiate():
		return
	var pool := {"scene": scene, "free": [], "active": []}
	_pools[key] = pool
	for i in range(mini(initial_count, MAX_PER_KEY)):
		if not _grow(pool):
			break

func _prune(nodes: Array) -> void:
	for i in range(nodes.size() - 1, -1, -1):
		if not is_instance_valid(nodes[i]) or nodes[i].is_queued_for_deletion():
			nodes.remove_at(i)

func _grow(pool: Dictionary) -> bool:
	var count := 0
	for entry: Dictionary in _pools.values():
		_prune(entry.free)
		_prune(entry.active)
		count += entry.free.size() + entry.active.size()
	if count >= MAX_TOTAL or pool.free.size() + pool.active.size() >= MAX_PER_KEY:
		return false
	var inst := (pool.scene as PackedScene).instantiate()
	if inst == null:
		return false
	inst.process_mode = Node.PROCESS_MODE_DISABLED
	if inst is Node3D or inst is CanvasItem:
		inst.visible = false
	add_child(inst)
	pool.free.append(inst)
	return true

func get_instance(key: StringName) -> Node:
	if not _pools.has(key):
		return null
	var pool: Dictionary = _pools[key]
	_prune(pool.free)
	if pool.free.is_empty() and not _grow(pool):
		return null
	var inst: Node = pool.free.pop_back()
	pool.active.append(inst)
	inst.process_mode = Node.PROCESS_MODE_INHERIT
	if inst is Node3D or inst is CanvasItem:
		inst.visible = true
	return inst

func return_instance(key: StringName, inst: Node) -> void:
	if not _pools.has(key) or not is_instance_valid(inst) or inst.is_queued_for_deletion():
		return
	var pool: Dictionary = _pools[key]
	if not pool.active.has(inst):
		return
	pool.active.erase(inst)
	inst.process_mode = Node.PROCESS_MODE_DISABLED
	if inst is Node3D or inst is CanvasItem:
		inst.visible = false
	if inst.has_method("reset"):
		inst.reset()
	if not is_instance_valid(inst) or inst.is_queued_for_deletion():
		return
	if inst.get_parent() == null:
		add_child(inst)
	elif inst.get_parent() != self:
		inst.reparent(self, false)
	pool.free.append(inst)

func active_count(key: StringName) -> int:
	if not _pools.has(key):
		return 0
	_prune(_pools[key].active)
	return _pools[key].active.size()

func free_count(key: StringName) -> int:
	if not _pools.has(key):
		return 0
	_prune(_pools[key].free)
	return _pools[key].free.size()

## Keep registrations across swaps, but never retain district instances.
func trim() -> void:
	for pool: Dictionary in _pools.values():
		for nodes: Array in [pool.active, pool.free]:
			for inst in nodes:
				if is_instance_valid(inst) and not inst.is_queued_for_deletion():
					inst.queue_free()
			nodes.clear()

func _exit_tree() -> void:
	trim()
	_pools.clear()
