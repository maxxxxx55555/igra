extends Node
class_name EnemyPool
## Mobile-safe enemy pool and district spawn-point owner.
##
## Раньше пул спавнил в каждом из 11 районов три одинаковых shadow_3d:
## четыре готовых типа врага (crawler/hunter/watcher/destroyer) не
## использовались вообще, и все районы ощущались одинаково. Теперь состав
## берётся из ROSTER_BY_DISTRICT (GDD §V.3: у каждого района свой набор),
## а количество зависит от стадии энергосети — в темноте тварей больше.

const MIN_ENEMIES_PER_DISTRICT: int = 3

const SHADOW: PackedScene = preload("res://scenes/enemies/shadow_3d.tscn")
const CRAWLER: PackedScene = preload("res://scenes/enemies/crawler_3d.tscn")
const HUNTER: PackedScene = preload("res://scenes/enemies/hunter_3d.tscn")
const WATCHER: PackedScene = preload("res://scenes/enemies/watcher_3d.tscn")
const DESTROYER: PackedScene = preload("res://scenes/enemies/destroyer_3d.tscn")
const SHARPSHOOTER: PackedScene = preload("res://scenes/enemies/sharpshooter_3d.tscn")
const BRUTE: PackedScene = preload("res://scenes/enemies/brute_3d.tscn")
const BURNER: PackedScene = preload("res://scenes/enemies/burner_3d.tscn")
const ROTTER: PackedScene = preload("res://scenes/enemies/rotter_3d.tscn")
const HOUND: PackedScene = preload("res://scenes/enemies/hound_3d.tscn")
const DEFAULT_ENEMY_SCENE: PackedScene = SHADOW

## Состав по районам. Порядок = порядок появления на точках спавна, поэтому
## первым идёт «фоновый» тип района, дальше — редкие и опасные.
const ROSTER_BY_DISTRICT: Dictionary = {
	&"suburbs":       [SHADOW, SHADOW, CRAWLER],
	&"residential":   [SHADOW, CRAWLER, CRAWLER, ROTTER],
	&"park":          [SHADOW, CRAWLER, HUNTER, HOUND, ROTTER],
	&"school":        [SHADOW, CRAWLER, WATCHER, SHARPSHOOTER],
	&"hospital":      [WATCHER, SHADOW, CRAWLER, ROTTER, ROTTER],
	&"gas_station":   [HUNTER, SHADOW, CRAWLER, BURNER, HOUND],
	&"police":        [WATCHER, HUNTER, SHARPSHOOTER, DESTROYER, CRAWLER],
	&"warehouses":    [CRAWLER, DESTROYER, HUNTER, BRUTE, HOUND],
	&"industrial":    [DESTROYER, HUNTER, WATCHER, BRUTE, BURNER],
	&"substation":    [DESTROYER, WATCHER, HUNTER, SHARPSHOOTER, BURNER],
	&"power_station": [DESTROYER, DESTROYER, WATCHER, BRUTE, SHARPSHOOTER, BURNER],
}

## Смещения точек спавна вокруг центра района — используются, когда в сцене
## района нет узла EnemySpawnPoints. Шесть позиций: до трёх «базовых» и до
## трёх дополнительных для тёмных стадий.
const DEFAULT_SPAWN_OFFSETS: Array[Vector3] = [
	Vector3(8.0, 0.0, 8.0),
	Vector3(12.0, 0.0, -8.0),
	Vector3(0.0, 0.0, 14.0),
	Vector3(-16.0, 0.0, 6.0),
	Vector3(17.0, 0.0, 9.0),
	Vector3(4.0, 0.0, -17.0),
	Vector3(-18.0, 0.0, 17.0),
	Vector3(20.0, 0.0, -18.0),
]

@export var max_active: int = 8
@export var enemy_scene: PackedScene = DEFAULT_ENEMY_SCENE

var _active: int = 0
var _live_ids: Dictionary[int, bool] = {}
var _parked_by_scene: Dictionary[PackedScene, Array] = {}
var _parked_count: int = 0

func spawn_for_district(parent: Node3D) -> Array[Node3D]:
	var district_id: StringName = _district_of(parent)
	var roster: Array = _roster_for(district_id)
	var wanted: int = _target_count(district_id)
	var raw_points: Array[Vector3] = _district_spawn_points(parent, max_active)
	var player_start: Vector3 = parent.global_position + Vector3(-8.0, 0.0, -8.0)
	var points: Array[Vector3] = Wave2DistrictFlow.filter_safe_mob_spawns(raw_points, player_start, wanted)
	if points.is_empty():
		points = raw_points
	var spawned: Array[Node3D] = []
	for i in points.size():
		var scene: PackedScene = roster[i % roster.size()] if not roster.is_empty() else enemy_scene
		var enemy: Node3D = try_spawn(scene, points[i], parent)
		if enemy != null:
			spawned.append(enemy)
	return spawned

## Процедурный район зовётся "District_<id>" (DistrictSceneFactory), готовые
## сцены — "district_<id>" в нижнем регистре, плюс запасной вариант по имени
## файла сцены.
func _district_of(parent: Node3D) -> StringName:
	var n := String(parent.name).to_lower()
	if n.begins_with("district_"):
		var id := StringName(n.substr(9))
		if ROSTER_BY_DISTRICT.has(id):
			return id
	var path := String(parent.scene_file_path)
	if not path.is_empty():
		var from_file := StringName(path.get_file().get_basename())
		if ROSTER_BY_DISTRICT.has(from_file):
			return from_file
	return &"suburbs"

func _roster_for(district_id: StringName) -> Array:
	var roster: Array = ROSTER_BY_DISTRICT.get(district_id, [])
	if roster.is_empty():
		return [enemy_scene] if enemy_scene != null else []
	return roster

## Чем темнее район, тем больше врагов: DARK/PARTIAL — плюс половина состава,
## полностью освещённый район заметно спокойнее.
func _target_count(district_id: StringName) -> int:
	var stage := int(PowerGrid.get_stage(district_id))
	var stage_factor: Array[float] = [1.0, 0.84, 0.67, 0.50]
	var authored := int(DistrictArchitect11.blueprint(district_id).enemy_count)
	return clampi(roundi(authored * stage_factor[clampi(stage, 0, 3)]), MIN_ENEMIES_PER_DISTRICT, max_active)

func try_spawn(scene: PackedScene, pos: Vector3, parent: Node) -> Node3D:
	if scene == null or not is_instance_valid(parent) or parent.is_queued_for_deletion() \
			or not parent.is_inside_tree() or not pos.is_finite() or _active >= max_active:
		return null
	var enemy: Node3D = _take_parked(scene, parent, pos)
	if enemy == null:
		var instance: Node = scene.instantiate()
		enemy = instance as Node3D
		if enemy == null:
			if is_instance_valid(instance):
				instance.free()
			return null
		if parent is Node3D and not enemy.top_level:
			enemy.position = (parent as Node3D).to_local(pos)
		else:
			enemy.position = pos
		parent.add_child(enemy)
		if enemy is BaseMonster and not (enemy as BaseMonster)._net_active \
				and (enemy as BaseMonster).monster_id != &"boss" and (enemy as BaseMonster).monster_id != &"tvar":
			(enemy as BaseMonster)._recycle = _recycle_enemy.bind(scene)
		enemy.tree_exited.connect(_on_exited.bind(enemy.get_instance_id(), scene), CONNECT_ONE_SHOT)
	_live_ids[enemy.get_instance_id()] = true
	_active += 1
	EventBus.enemy_spawned.emit(enemy)
	return enemy

func _take_parked(scene: PackedScene, parent: Node, pos: Vector3) -> BaseMonster:
	var parked: Array = _parked_by_scene.get(scene, [])
	for index: int in range(parked.size() - 1, -1, -1):
		var enemy: BaseMonster = parked[index]
		if is_instance_valid(enemy) and not enemy.is_queued_for_deletion() and enemy.get_parent() == parent:
			parked.remove_at(index)
			_parked_count -= 1
			enemy.reactivate_at(pos)
			return enemy
	return null

func _recycle_enemy(enemy: BaseMonster, scene: PackedScene) -> void:
	if not is_instance_valid(enemy) or not _live_ids.has(enemy.get_instance_id()):
		return
	if _parked_count >= max_active or is_queued_for_deletion() or enemy.get_parent().is_queued_for_deletion():
		enemy.queue_free()
		return
	enemy.park_for_reuse()
	_live_ids.erase(enemy.get_instance_id())
	_active -= 1
	var parked: Array = _parked_by_scene.get_or_add(scene, [])
	parked.append(enemy)
	_parked_count += 1

func _on_exited(id: int, scene: PackedScene) -> void:
	if _live_ids.erase(id):
		_active -= 1
		return
	var parked: Array = _parked_by_scene.get(scene, [])
	for index: int in range(parked.size() - 1, -1, -1):
		if not is_instance_valid(parked[index]) or parked[index].get_instance_id() == id:
			parked.remove_at(index)
			_parked_count -= 1

func _district_spawn_points(parent: Node3D, wanted: int) -> Array[Vector3]:
	var points: Array[Vector3] = []
	var container: Node = parent.get_node_or_null("EnemySpawnPoints")
	if container != null:
		for child: Node in container.get_children():
			if child is Marker3D:
				points.append((child as Marker3D).global_position)
	if points.size() >= MIN_ENEMIES_PER_DISTRICT:
		return points
	points.clear()
	for i in mini(wanted, DEFAULT_SPAWN_OFFSETS.size()):
		points.append(parent.global_position + DEFAULT_SPAWN_OFFSETS[i])
	return points

func active_count() -> int:
	return _active
