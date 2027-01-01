class_name StarukhaMonster
extends "res://scripts/enemies/base_monster.gd"
## The old woman without legs. She lies in wait beside a booth, a payphone or a trunk and does not move at all until a beam finds her or somebody
## comes close; one long look, and then she comes on her hands, hauling herself and resting, hauling and resting.

const TELL_SEC := 0.7
const WAKE_M := 8.0
const SURGE_SEC := 1.1
const DRAG_SEC := 0.45
# A body nobody passes must not hold up a street for good: after this she goes looking for a better place.
const PATIENCE_SEC := 45.0
const POST_M := 14.0
const POST_CLEAR_M := 12.0  # no post nearer than this to the player
const MARK_M := 0.34
const _OldRig := preload("res://scripts/enemies/starukha_rig.gd")
const _Vfx := preload("res://scripts/effects/vfx_pool.gd")

var waiting := false
var _look_left := 0.0
var _patience := 0.0
var _beat := 0.0
var _marked := Vector3.INF


func _init() -> void:
	monster_id = &"starukha"


func _ready() -> void:
	super._ready()
	attack_cooldown = 1.9
	vision_angle = 200.0
	peripheral_range = 2.5
	light_flee = false
	beam_height = 0.10
	_set_cues({
		&"tell": {"file": "mon_starukha_tell", "db": -6.0},
		&"chase": {"file": "mon_starukha_drag", "db": -8.0},
		&"investigate": {"file": "mon_starukha_drag", "db": -12.0},
		&"hit": {"file": "mon_starukha_hit", "db": -7.0},
		&"death": {"file": "mon_starukha_hit", "db": -6.0},
	})
	_lie_in_wait()


func _build_visual() -> void:
	if get_node_or_null("VisualRoot"):
		return
	_rig = _OldRig.new()
	_rig.build(self, monster_id)
	_build_eye_glint()


## The street gives the others a beat to walk. She takes the nearest thing she can lean on.
func begin_patrol_lane(_turn: Vector3) -> void:
	_take_post()
	_lie_in_wait()


func _take_post() -> void:
	var props: Array[Vector3] = []
	for group: StringName in [&"keeper_booth", &"payphones", &"hiding_spot"]:
		for node in get_tree().get_nodes_in_group(group):
			if node is Node3D:
				props.append((node as Node3D).global_position)
	for host in get_tree().get_nodes_in_group(&"doorways") + get_parent().find_children("BirchGroveMM*", "MultiMeshInstance3D", true, false):
		for pose: Transform3D in host.get_meta(&"spots", []):
			props.append((host as Node3D).global_transform * pose.origin)
	var flat := func(v: Vector3) -> float: return Vector2(v.x - global_position.x, v.z - global_position.z).length_squared()
	props = props.filter(func(v: Vector3) -> bool: return flat.call(v) < POST_M * POST_M)
	props.sort_custom(func(a: Vector3, b: Vector3) -> bool: return flat.call(a) < flat.call(b))
	for prop in props.slice(0, 6):
		for reach: float in [0.75, 1.15, 1.6]:
			for i in 8:
				var out := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 8.0)
				var at := _stand_at(prop + out * reach)
				if at.is_finite():
					global_position = at
					rotation.y = atan2(-out.x, -out.z)
					reset_physics_interpolation()
					return


## Her capsule on the ground at this spot, or INF where it does not fit, is too near the player or stands in the way of the work to be done.
func _stand_at(spot: Vector3) -> Vector3:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null and Vector2(spot.x - player.global_position.x, spot.z - player.global_position.z).length() < POST_CLEAR_M:
		return Vector3.INF
	for path: NodePath in [^"PowerSwitch", ^"Wave2Content/DistrictFusebox", ^"Wave2Content/Wave2ExitGate"]:
		var work := get_parent().get_node_or_null(path) as Node3D
		if work != null and Vector2(spot.x - work.global_position.x, spot.z - work.global_position.z).length() < 5.0:
			return Vector3.INF
	var space := get_world_3d().direct_space_state
	var down := PhysicsRayQueryParameters3D.create(Vector3(spot.x, global_position.y + 1.2, spot.z), Vector3(spot.x, global_position.y - 1.5, spot.z), 1)
	var floor_hit := space.intersect_ray(down)
	if floor_hit.is_empty() or (floor_hit["normal"] as Vector3).y < 0.9 or absf(floor_hit["position"].y - floor_point().y) > 0.35:
		return Vector3.INF
	var col := $CollisionShape3D as CollisionShape3D
	var at := Vector3(spot.x, floor_hit["position"].y + (col.shape as CapsuleShape3D).height * 0.5 + 0.02, spot.z)
	var body := PhysicsShapeQueryParameters3D.new()
	body.shape = col.shape
	body.collision_mask = 1
	body.transform = Transform3D(Basis.IDENTITY, at)
	return at if space.intersect_shape(body, 1).is_empty() else Vector3.INF


func _lie_in_wait() -> void:
	_change_state(State.IDLE)
	waiting = true
	_patience = PATIENCE_SEC
	velocity = Vector3.ZERO


func _change_state(new_state: State) -> void:
	super._change_state(new_state)
	if ai_state != State.IDLE:
		waiting = false
		_look_left = 0.0
	if ai_state == State.CHASE and new_state == State.CHASE:
		_beat = 0.0


## Nothing is heard by one who pretends to be a heap of rags.
func _on_noise_emitted(pos: Vector2, radius: float, intensity := 1.0, source_type := "generic") -> void:
	if not waiting:
		super._on_noise_emitted(pos, radius, intensity, source_type)


## Nor is anybody noticed the way the others notice: her own watch is in _state_idle.
func _detect_ambient(immediate: bool = false) -> void:
	if not waiting:
		super._detect_ambient(immediate)


func _update_anim(delta: float) -> void:
	_rig.lurking = waiting
	_rig.tell = 1.0 - _look_left / TELL_SEC if _look_left > 0.0 else 0.0
	super._update_anim(delta)
	_smear()


func _state_idle(delta: float) -> void:
	velocity = Vector3.ZERO
	if not waiting:
		_lie_in_wait()
	if _look_left > 0.0:
		_look_left = maxf(0.0, _look_left - delta)
		if _look_left <= 0.0 and _present_target() and not _player_hiding:
			_change_state(State.CHASE)
			_react_timer = 0.0  # the look was the warning
		return
	if _roused():
		_look_left = TELL_SEC
		_last_seen = player_ref.global_position
		if _telegraph:
			_telegraph.cue(TELL_SEC, false)
		play_cue(&"tell", 0.0)
		return
	_patience -= delta
	if _patience <= 0.0:
		_set_nav_target(_pick_patrol_target())
		_change_state(State.PATROL)


func _roused() -> bool:
	if _player_hiding or _ignores_player():
		return false
	if _seen_in_beam:
		if not _present_target():
			player_ref = _beam_holder
		return _present_target()
	return _present_target() and global_position.distance_squared_to(player_ref.global_position) <= WAKE_M * WAKE_M and _check_line_of_sight()


## A search that found nothing ends where it ends: she lies down there. Only a spent patience makes her move house.
func _state_patrol(delta: float) -> void:
	if _patience > 0.0:
		_lie_in_wait()
		return
	super._state_patrol(delta)


func _move_to(spd: float, direct: bool = false) -> void:
	_beat = fposmod(_beat + get_physics_process_delta_time(), SURGE_SEC + DRAG_SEC)
	spd *= 0.82 + 0.34 * sin(PI * _beat / SURGE_SEC) if _beat < SURGE_SEC else 0.07
	super._move_to(spd, direct)


func _smear() -> void:
	var foot := floor_point()
	if _marked == Vector3.INF:
		_marked = foot
	if foot.distance_squared_to(_marked) < MARK_M * MARK_M:
		return
	_marked = foot
	if not is_on_floor() or not is_instance_valid(get_viewport().get_camera_3d()) or get_viewport().get_camera_3d().global_position.distance_squared_to(foot) > 24.0 * 24.0:
		return
	var behind := foot + global_basis.z * 0.42 + Vector3.UP * 0.018
	DragMarks.lay(get_tree(), behind, rotation.y)
	if WeatherSystem.rain_strength() > 0.25:
		_Vfx.puddle_ripple(get_tree(), behind + Vector3.UP * 0.01)
