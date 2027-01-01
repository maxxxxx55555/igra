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
const TVAR: PackedScene = preload("res://scenes/enemies/tvar_3d.tscn")
const STARUKHA: PackedScene = preload("res://scenes/enemies/starukha_3d.tscn")
const DEFAULT_ENEMY_SCENE: PackedScene = SHADOW

## Состав по районам. Порядок = порядок появления на точках спавна, поэтому
## первым идёт «фоновый» тип района, дальше — редкие и опасные.
## Hounds run in pairs from the gas station on: the six of q_kill_squad must be met on one normal walk through the city.
const ROSTER_BY_DISTRICT: Dictionary = {
	&"suburbs":       [SHADOW, STARUKHA, CRAWLER],
	&"residential":   [SHADOW, CRAWLER, STARUKHA, ROTTER],
	&"park":          [SHADOW, STARUKHA, HUNTER, HOUND, CRAWLER, ROTTER],
	&"school":        [SHADOW, CRAWLER, WATCHER, SHARPSHOOTER],
	&"hospital":      [WATCHER, SHADOW, CRAWLER, ROTTER, ROTTER],
	&"gas_station":   [HUNTER, SHADOW, HOUND, HOUND, CRAWLER, BURNER],
	&"police":        [WATCHER, HUNTER, SHARPSHOOTER, ROTTER, CRAWLER],
	&"warehouses":    [CRAWLER, HOUND, DESTROYER, HOUND, HUNTER, ROTTER],
	&"industrial":    [HOUND, DESTROYER, HUNTER, HOUND, WATCHER, BRUTE, BURNER],
	&"substation":    [DESTROYER, WATCHER, HUNTER, SHARPSHOOTER, BURNER],
	&"power_station": [WATCHER, DESTROYER, BRUTE, SHARPSHOOTER, BURNER],
}

# One authored Tvar patrol replaces one Destroyer in each late district.
# These are absolute spawn indices (not roster modulo) and survive every light
# stage. The standalone mini-boss is still 1200 HP; the patrol uses the
# displaced Destroyer's 200 HP x 25 damage budget without adding any bodies.
const DISTRICT_TVAR_SLOT: Dictionary = {&"substation": 0, &"power_station": 1}
const TVAR_PATROL_HP: float = 200.0
const TVAR_PATROL_DAMAGE: float = 25.0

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

const LANE_ROAD_TOP := 0.06
const MIN_PATROL_SPACING_M := 11.0
const APPROACH_PATROL_M := 22.0
const OBJECTIVE_CLEARANCE := {^"PowerSwitch": 2.5, ^"Wave2Content/DistrictFusebox": 2.5, ^"Wave2Content/Wave2ExitGate": 5.0}
# Fractions along the road, measured from its centre in half-lengths.
# Alternate outer routes and inner cross streets before doubling back.
const PATROL_LEGS := [
	Vector2(0.08, -0.33), Vector2(-0.55, 0.64), Vector2(0.48, -0.65),
	Vector2(0.58, -0.5), Vector2(0.8, 0.23), Vector2(-0.85, -0.3),
]

@export_range(0, 17) var max_active: int = 17
@export var enemy_scene: PackedScene = DEFAULT_ENEMY_SCENE

var _active: int = 0
var _patrols: Array[BaseMonster] = []
var _survey := 0.0
var _intro: BaseMonster

# Retain actors and paths across the sleep boundary. Hysteresis keeps
# visibility and collision stable when the player turns back at the edge.
func _physics_process(delta: float) -> void:
	_survey -= delta
	if _survey > 0.0 or _patrols.is_empty():
		return
	_survey = 0.25
	var actor := GameManager.player as Node3D
	if not is_instance_valid(actor) or not actor.is_inside_tree():
		return
	for mob in _patrols:
		if not is_instance_valid(mob) or mob.is_queued_for_deletion() or mob._net_active:
			continue
		var asleep := mob.process_mode == Node.PROCESS_MODE_DISABLED
		var radius := 42.0 if asleep else 50.0
		var idle := mob.ai_state in [BaseMonster.State.IDLE, BaseMonster.State.PATROL]
		var sleep_now := idle and mob.global_position.distance_squared_to(actor.global_position) > radius * radius
		if mob == _intro and not SaveSystem.is_onboard_done():
			sleep_now = true
		if asleep != sleep_now:
			mob.process_mode = Node.PROCESS_MODE_DISABLED if sleep_now else Node.PROCESS_MODE_INHERIT
			mob.visible = not sleep_now


func spawn_for_district(parent: Node3D) -> void:
	# Capture Continue before WorldRuntime consumes it; deferred street and gate
	# colliders must be published before choosing any actor's initial position.
	var player_start := SaveSystem.pending_player_pos()
	if not player_start.is_finite():
		var marker := parent.get_node_or_null("PlayerSpawn") as Node3D
		player_start = marker.global_position if marker else parent.global_position + Vector3(-8.0, 0.0, -8.0)
	_arm_patrols.call_deferred(parent, player_start)


func _arm_patrols(parent: Node3D, player_start: Vector3) -> void:
	if is_inside_tree() and not parent.is_queued_for_deletion():
		get_tree().physics_frame.connect(_spawn_patrols.bind(parent, player_start), CONNECT_ONE_SHOT)


func _spawn_patrols(parent: Node3D, player_start: Vector3) -> void:
	if parent.is_queued_for_deletion():
		return
	var district_id := _district_of(parent)
	var roster := _roster_for(district_id)
	var wanted := _target_count(district_id)
	var raw_points := _district_spawn_points(parent, max_active)
	var turns := {}
	var half := DistrictArchitect11.half_size(DistrictArchitect11.blueprint(district_id))
	var roads := DistrictLoot.street_strips(parent)
	if not roads.is_empty():
		var lanes := _patrol_starts(parent, roads, half, player_start, turns)
		if parent.has_node("EnemySpawnPoints"):
			raw_points.append_array(lanes)
		else:
			raw_points = lanes
	var points := Wave2DistrictFlow.filter_safe_mob_spawns(raw_points, player_start, raw_points.size())
	var placed: Array[Vector3] = []
	var tvar_slot: int = DISTRICT_TVAR_SLOT.get(district_id, -1)
	for point in points:
		var slot := placed.size()
		if slot >= wanted:
			break
		var tvar_patrol := slot == tvar_slot
		var scene: PackedScene = roster[slot % roster.size()] if not roster.is_empty() else enemy_scene
		if tvar_patrol:
			scene = TVAR
		var enemy := try_spawn(scene, point, parent, tvar_patrol, turns.get(point, Vector3.INF), placed)
		if enemy != null:
			placed.append(enemy.global_position)
			if enemy is BaseMonster:
				_patrols.append(enemy)
				if district_id == &"suburbs" and slot == 0:
					_intro = enemy
					if not SaveSystem.is_onboard_done():
						enemy.visible = false
						enemy.process_mode = Node.PROCESS_MODE_DISABLED


# The builder emits two perimeter corners (horizontal/vertical), then interior links.
# Keep the early approach patrol; fill the remaining slots across distinct streets.
func _patrol_starts(parent: Node3D, roads: Array[Rect2], half: Vector2, player: Vector3, turns: Dictionary) -> Array[Vector3]:
	var starts: Array[Vector3] = []
	var local := player - parent.global_position
	var arrival := Vector2(local.x, local.z)
	var west := 1
	var order := [west, 2, 0, 3]
	for i in roads.size():
		if i not in order:
			order.append(i)
	for sweep in PATROL_LEGS.size():
		for slot in order.size():
			var i: int = order[slot]
			var leg: Vector2 = PATROL_LEGS[(slot + sweep) % PATROL_LEGS.size()]
			if i < 0 or i >= roads.size():
				continue
			var road := roads[i]
			var axis := Vector2.RIGHT if road.size.x > road.size.y else Vector2.DOWN
			var span := minf(road.size.dot(axis) * 0.5 - 2.0, half.dot(axis) * 0.85)
			var center := road.get_center()
			# Stay outside the spawn circle even on the smallest west road.
			if i == west:
				center.x -= 1.25
			var start := center + axis * span * leg.x
			var end := center + axis * span * leg.y
			var closest := Geometry2D.get_closest_point_to_segment(arrival, start, end)
			if closest.distance_to(arrival) < Wave2DistrictFlow.MIN_MOB_SPAWN_DIST_M:
				continue
			var at := parent.global_position + Vector3(start.x, 1.0, start.y)
			if _near_start(at, starts):
				continue
			starts.append(at)
			turns[at] = parent.global_position + Vector3(end.x, 1.0, end.y)
			if starts.size() >= max_active * 3:
				break
		if starts.size() >= max_active * 3:
			break
	# An early patrol belongs within earshot, not on a perimeter 60 m away.
	# Only lanes already outside the entire protected arrival circle qualify.
	var selected: Array[Vector3] = []
	if starts.is_empty():
		return selected
	var near := 0
	var error := INF
	for i in starts.size():
		var offset := starts[i] - player
		var miss := absf(Vector2(offset.x, offset.z).length() - APPROACH_PATROL_M)
		if miss < error:
			error = miss
			near = i
	selected.append(starts[near])
	starts.remove_at(near)
	# Distribute the remaining bodies over the whole grid; no per-frame search.
	while selected.size() < max_active and not starts.is_empty():
		var best := 0
		var widest := -1.0
		for i in starts.size():
			var gap := INF
			for other in selected:
				gap = minf(gap, starts[i].distance_squared_to(other))
			if gap > widest:
				widest = gap
				best = i
		selected.append(starts[best])
		starts.remove_at(best)
	# If an authored position is obstructed, retain the other legal lanes in reserve.
	selected.append_array(starts)
	return selected


func _near_start(at: Vector3, starts: Array[Vector3]) -> bool:
	for other in starts:
		if Vector2(at.x - other.x, at.z - other.z).length_squared() < MIN_PATROL_SPACING_M * MIN_PATROL_SPACING_M:
			return true
	return false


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
	var stage_factor: Array[float] = [1.75, 1.45, 0.97, 0.73]
	var authored := int(DistrictArchitect11.blueprint(district_id).enemy_count)
	var level := clampi(int(SettingsManager.get_setting("difficulty", 1)), 0, 2)
	var bounds := SettingsManager.DIFFICULTY_ENEMY_LIMITS[level]
	var count := roundi(authored * stage_factor[clampi(stage, 0, 3)] * SettingsManager.difficulty_scale("enemy_count"))
	return mini(maxi(0, max_active), clampi(count, bounds.x, bounds.y))

# Test the actual actor capsule on its deck. A blocked start may move only
# along its own previously arrival-cleared leg, never toward the player.
func _clear_start(enemy: Node3D, at: Vector3, turn: Vector3, parent: Node3D, placed: Array[Vector3]) -> Vector3:
	var col := enemy.get_node("CollisionShape3D") as CollisionShape3D
	var capsule := col.shape as CapsuleShape3D
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = capsule
	q.collision_mask = 1
	var leg := Vector3.ZERO
	if turn.is_finite():
		leg = turn - at
		at.y = parent.global_position.y + LANE_ROAD_TOP + capsule.height * 0.5 - col.position.y + 0.005
	var space := parent.get_world_3d().direct_space_state
	for i in 6:
		var shift := 2.0 * i
		if i > 0 and shift + 1.0 >= leg.length():
			break
		var p := at + leg.normalized() * shift
		if _near_start(p, placed) or not _clear_of_objectives(parent, p):
			continue
		q.transform = Transform3D(parent.global_basis * enemy.basis, p) * col.transform
		if space.intersect_shape(q, 1).is_empty():
			return p
	return Vector3.INF


func _clear_of_objectives(parent: Node3D, pos: Vector3) -> bool:
	for path: NodePath in OBJECTIVE_CLEARANCE:
		var objective := parent.get_node_or_null(path) as Node3D
		if objective != null:
			var d := pos - objective.global_position
			if Vector2(d.x, d.z).length() < float(OBJECTIVE_CLEARANCE[path]):
				return false
	return true


func try_spawn(scene: PackedScene, pos: Vector3, parent: Node3D, tvar_patrol: bool, turn: Vector3, placed: Array[Vector3]) -> Node3D:
	if scene == null or parent == null or _active >= max_active:
		return null
	var enemy := scene.instantiate() as Node3D
	if enemy == null:
		return null
	pos = _clear_start(enemy, pos, turn, parent, placed)
	if not pos.is_finite():
		enemy.free()
		return null
	enemy.position = parent.to_local(pos)
	parent.add_child(enemy)
	if turn.is_finite() and enemy is BaseMonster:
		enemy.begin_patrol_lane(turn)
	if tvar_patrol and enemy is TvarMonster:
		var tvar := enemy as TvarMonster
		# _ready() already applied the selected difficulty and NG+ multipliers.
		# Preserve both when scaling this local encounter, before enemy_spawned.
		var base_hp := float(tvar.roster_entry.get("hp", TVAR_PATROL_HP))
		var base_damage := float(tvar.roster_entry.get("damage", TVAR_PATROL_DAMAGE))
		tvar.max_hp *= TVAR_PATROL_HP / maxf(TVAR_PATROL_HP, base_hp)
		tvar.hp = tvar.max_hp
		tvar.attack_damage *= TVAR_PATROL_DAMAGE / maxf(TVAR_PATROL_DAMAGE, base_damage)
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
