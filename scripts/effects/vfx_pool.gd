extends RefCounted
## Hit sparks, blood and muzzle flashes used to be instantiated and freed per call, each one building its own particle material
## and quad mesh. spawn() replays a finished burst of the same scene instead. At most MAX_PER_SCENE bursts of one scene exist;
## when every one of them is still playing, the oldest is replayed (stolen) rather than a new one made.

const MAX_PER_SCENE: int = 5  # 5 x (28 + 12 + 10 + 8) = 290 particles at most; the world's own emitters add 140 to 152 (budget 500)

## PackedScene -> its bursts, oldest spawn first. Entries freed with the tree are dropped on the next spawn.
static var _bursts: Dictionary = {}

static func spawn(scene: PackedScene, pos: Vector3, tree: SceneTree, direction: Vector3 = Vector3.ZERO) -> Node3D:
	if tree == null or tree.root == null or scene == null:
		return null
	var list: Array = []
	var fx: VFXBurst = null
	for b in _bursts.get(scene, []):
		if is_instance_valid(b) and not b.is_queued_for_deletion():
			list.append(b)
			if fx == null and b.parked:
				fx = b
	if fx == null and list.size() >= MAX_PER_SCENE:
		fx = list[0]
	if fx == null:
		fx = scene.instantiate() as VFXBurst
		fx.pooled = true
		tree.root.add_child(fx)
		fx.global_position = pos
		fx.aim(direction)
	else:
		fx.global_position = pos
		fx.aim(direction)
		fx.replay()
		list.erase(fx)
	list.append(fx)
	_bursts[scene] = list
	return fx

static func clear() -> void:
	for list: Array in _bursts.values():
		for burst in list:
			if is_instance_valid(burst):
				burst.queue_free()
	_bursts.clear()
