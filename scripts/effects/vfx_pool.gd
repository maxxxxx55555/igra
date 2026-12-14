extends RefCounted
## Every burst keeps its own material and quad. Recycle a parked instance
## first, then the oldest active instance. No per-shot timers or lights.

const MAX_PER_SCENE: int = 5  # 5 x (28 + 12 + 10 + 8) = 290 particles at most
const _Traces := preload("res://scripts/effects/tracer_streak.gd")
const SPARK := preload("res://scenes/vfx/vfx_hit_spark.tscn")
const MUZZLE := preload("res://scenes/vfx/vfx_muzzle_flash.tscn")
const STROBE := preload("res://scenes/vfx/vfx_strobe.tscn")

static var _bursts: Dictionary = {}
static var _traces: _Traces


static func spawn(scene: PackedScene, pos: Vector3, tree: SceneTree, direction: Vector3 = Vector3.ZERO) -> Node3D:
	if tree == null or tree.root == null or scene == null or not pos.is_finite() or not direction.is_finite():
		return null
	if (scene == MUZZLE or scene == SPARK or scene == STROBE) and bool(SettingsManager.get_setting("reduce_flash", false)):
		return null
	if not _bursts.has(scene):
		_bursts[scene] = []
	var list: Array = _bursts[scene]
	var fx: VFXBurst
	for i in range(list.size() - 1, -1, -1):
		var burst: Variant = list[i]
		if not is_instance_valid(burst) or burst.is_queued_for_deletion():
			list.remove_at(i)
		elif burst.parked:
			fx = burst as VFXBurst
	if fx == null and list.size() >= MAX_PER_SCENE:
		fx = list[0]
	if fx == null:
		fx = scene.instantiate() as VFXBurst
		fx.pooled = true
		fx.position = pos
		tree.root.add_child(fx)
		fx.aim(direction)
	else:
		fx.global_position = pos
		fx.aim(direction)
		fx.replay()
		list.erase(fx)
	list.append(fx)
	return fx


static func trace(tree: SceneTree, eye: Vector3, start: Vector3, end: Vector3, spread: bool) -> void:
	if tree == null or tree.root == null or not start.is_finite() or not end.is_finite():
		return
	if bool(SettingsManager.get_setting("reduce_flash", false)) or int(SettingsManager.get_setting("effects", 2)) < 1:
		return
	if not is_instance_valid(_traces) or _traces.is_queued_for_deletion():
		_traces = _Traces.new()
		tree.root.add_child(_traces)
	_traces.streak(eye, start, end, spread)


## Resolve the actual street strip (one collider can cover several surfaces).
## Monster blood remains owned by BaseMonster's perceptibility check.
static func contact(body: CollisionObject3D, shape: int, pos: Vector3, normal: Vector3) -> void:
	if not is_instance_valid(body) or not body.is_inside_tree() or bool(SettingsManager.get_setting("reduce_flash", false)):
		return
	var tag := StringName(body.get_meta(&"surface", &""))
	if shape >= 0:
		var owner := body.shape_owner_get_owner(body.shape_find_owner(shape))
		if owner != null and owner.has_meta(&"surface"):
			tag = StringName(owner.get_meta(&"surface"))
	if body.is_in_group(&"physics_props") and "kind" in body:
		tag = body.get("kind")
	elif not body is StaticBody3D and tag == &"":
		return
	if tag in [&"grass", &"water", &"puddle", &"wood", &"dirt", &"sand"]:
		return
	var spark := spawn(SPARK, pos + normal * 0.012, body.get_tree(), normal) as VFXBurst
	if spark == null:
		return
	var material := spark.process_material as ParticleProcessMaterial
	if tag in [&"metal", &"steel", &"barrel", &"trash_can"]:
		material.color = Color(1.0, 0.71, 0.31, 1.0)
	elif tag == &"crate":
		material.color = Color(0.63, 0.42, 0.22, 0.72)
	else:
		material.color = Color(0.76, 0.70, 0.60, 0.75)
		material.initial_velocity_min = 0.65
		material.initial_velocity_max = 1.85


static func _release(scene: PackedScene) -> void:
	if not _bursts.has(scene):
		return
	for burst: Variant in _bursts[scene]:
		if is_instance_valid(burst):
			burst.hide()
			burst.queue_free()
	_bursts.erase(scene)


static func cancel_flashes() -> void:
	_release(MUZZLE)
	_release(SPARK)
	_release(STROBE)
	if is_instance_valid(_traces):
		_traces.hide()
		_traces.queue_free()
	_traces = null


static func clear() -> void:
	cancel_flashes()
	for scene: PackedScene in _bursts.keys():
		_release(scene)
