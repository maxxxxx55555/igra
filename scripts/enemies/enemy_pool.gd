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

# First-minute street beats, not targets on the player. Each row is a
# pair of walkable (x, z) intersections. Keep the whole leg outside the
# spawn buffer; Park's eastern avenue is obstructed, so use the cross street.
const LANE_ROAD_TOP := 0.06 # StreetBuilder: 0.10 m slab centred at Y = 0.01.
# Residential's northern crawler starts within earshot of the relay
# rather than at the far corner, still 18.5 m from spawn at closest.
const OPENING_LANES := {
	&"suburbs": [Vector4(-26.5, 8, -26.5, -4), Vector4(24, 8, 24, -20), Vector4(16, -26.5, -22, -26.5)],
	&"residential": [Vector4(-26.5, 5, -26.5, 21), Vector4(24, 18, 24, -19), Vector4(-16, -26.5, 15, -26.5)],
	&"park": [Vector4(-26.5, 10, -26.5, -4), Vector4(13, -8, 20, -8), Vector4(20, -26.5, -24, -26.5)],
}

@export var max_active: int = 8
@export var enemy_scene: PackedScene = DEFAULT_ENEMY_SCENE

var _active: int = 0

func spawn_for_district(parent: Node3D) -> Array[Node3D]:
	var district_id: StringName = _district_of(parent)
	var roster: Array = _roster_for(district_id)
	var wanted: int = _target_count(district_id)
	var raw_points: Array[Vector3] = _district_spawn_points(parent, max_active)
	# The factory spawns enemies before WorldRuntime places the player.
	# Reserve the actual Continue point, not the empty start intersection.
	var player_start := SaveSystem.pending_player_pos()
	var turns := {}
	if not player_start.is_finite():
		var marker := parent.get_node_or_null("PlayerSpawn") as Node3D
		player_start = marker.global_position if marker else parent.global_position + Vector3(-8.0, 0.0, -8.0)
		# Continue, custom marker layouts and restored streets keep their
		# original placement. Always pass the new starts through the same filter.
		if marker == null and not parent.has_node("EnemySpawnPoints") and PowerGrid.get_stage(district_id) == DistrictData.Stage.DARK:
			var starts: Array[Vector3] = []
			for lane: Vector4 in OPENING_LANES.get(district_id, []):
				var start := parent.global_position + Vector3(lane.x, 1.0, lane.y)
				starts.append(start)
				turns[start] = parent.global_position + Vector3(lane.z, 1.0, lane.w)
			raw_points = starts + raw_points
	var points := Wave2DistrictFlow.filter_safe_mob_spawns(raw_points, player_start, wanted)
	if points.size() < wanted:
		# Outer street intersections, never a fallback to rejected markers.
		for x: float in [-24.0, 24.0]:
			for z: float in [-24.0, 24.0]:
				raw_points.append(parent.global_position + Vector3(x, 1.0, z))
		points = Wave2DistrictFlow.filter_safe_mob_spawns(raw_points, player_start, wanted)
	var spawned: Array[Node3D] = []
	for i in points.size():
		var scene: PackedScene = roster[i % roster.size()] if not roster.is_empty() else enemy_scene
		var enemy: Node3D = try_spawn(scene, points[i], parent)
		if enemy != null:
			if enemy is BaseMonster and turns.has(points[i]):
				# Place each capsule on the actual deck before off-screen
				# culling can suspend gravity (notably Park's Hunter).
				enemy.global_position.y += parent.global_position.y + LANE_ROAD_TOP - enemy.floor_point().y
				enemy.begin_patrol_lane(turns[points[i]])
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
	if scene == null or parent == null or _active >= max_active:
		return null
	var enemy: Node3D = scene.instantiate() as Node3D
	if enemy == null:
		return null
	parent.add_child(enemy)
	enemy.global_position = pos
	_active += 1
	enemy.tree_exited.connect(_on_dead, CONNECT_ONE_SHOT)
	EventBus.enemy_spawned.emit(enemy)
	return enemy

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

func _on_dead() -> void:
	_active = maxi(0, _active - 1)

func active_count() -> int:
	return _active
