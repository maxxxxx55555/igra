extends RefCounted
## Hit sparks, blood and muzzle flashes used to be instantiated and freed per call, each one building its own particle material
## and quad mesh. spawn() replays a finished burst of the same scene instead. At most MAX_PER_SCENE bursts of one scene exist;
## when every one of them is still playing, the oldest is replayed (stolen) rather than a new one made.

const MAX_PER_SCENE: int = 5  # 5 x (28 + 12 + 10 + 8) = 290 particles at most; the world's own emitters add 140 to 152 (budget 500)

## PackedScene -> its bursts, oldest spawn first. Entries freed with the tree are dropped on the next spawn.
static var _bursts: Dictionary = {}

static func spawn(scene: PackedScene, pos: Vector3, tree: SceneTree, direction: Vector3 = Vector3.ZERO) -> Node3D:
	if tree == null or not is_instance_valid(tree.root) or scene == null or not pos.is_finite():
		return null
	var host: Node = tree.current_scene if is_instance_valid(tree.current_scene) else tree.root
	if host.is_queued_for_deletion():
		return null
	var list: Array = _bursts.get_or_add(scene, [])
	var fx: VFXBurst = null
	for index: int in range(list.size() - 1, -1, -1):
		var burst: Variant = list[index]
		if not is_instance_valid(burst) or burst.is_queued_for_deletion():
			list.remove_at(index)
		elif burst.get_parent() == host and burst.parked:
			fx = burst as VFXBurst
	if fx == null and list.size() >= MAX_PER_SCENE:
		var oldest: VFXBurst = list.pop_front() as VFXBurst
		if oldest.get_parent() == host:
			fx = oldest
		else:
			oldest.queue_free()
	if fx == null:
		var instance: Node = scene.instantiate()
		fx = instance as VFXBurst
		if fx == null:
			if is_instance_valid(instance):
				instance.free()
			return null
		fx.pooled = true
		host.add_child(fx)
	else:
		list.erase(fx)
	fx.global_position = pos
	fx.aim(direction)
	fx.replay()
	list.append(fx)
	return fx

static func clear() -> void:
	for list: Array in _bursts.values():
		for burst in list:
			if is_instance_valid(burst):
				burst.queue_free()
	_bursts.clear()
