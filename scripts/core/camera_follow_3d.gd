extends Node3D

@export var height: float = 7.0
@export var distance: float = 5.0
@export var look_height_offset: float = 2.0
@export var follow_speed: float = 7.0
@export var fov_deg: float = 55.0
@export var target_path: NodePath = ^""

@export var interior_height: float = 4.5
@export var interior_distance: float = 3.5
@export var interior_fov: float = 48.0
@export var interior_lerp_speed: float = 5.0

@export var fps_mode: bool = true
## Over the middle of the body, which rests 0.81 m above the ground: the eye of someone 1.8 m tall.
@export var fps_eye_height: float = 0.89
@export var fps_follow_speed: float = 15.0

## GDD.md:45-46 (G02/G03): the headbob is capped low ("не выше, укачивание") and a sprint opens the view SPRINT_FOV_BONUS degrees. A step bobs the eye on y at twice the rate of the walk
## sway of player_3d.gd (STEP_BOB_RAD_PER_M, 4 rad/s per m/s there), STEP_BOB_M at a sprint's speed and less below it; a sprint also leans the eye SPRINT_LEAN_M down and SPRINT_LEAN_FWD_M ahead.
## None of it with Motion Comfort or Reduce UI Motion (_calm).
const STEP_BOB_M: float = 0.035
## v10 N058: 4 rad per metre is one bob per step, 1.9 Hz walking at 3 m/s and 3.1 Hz sprinting at 4.8 m/s (it was 8: 3.8 and 6.1 Hz, twice a human cadence).
const STEP_BOB_RAD_PER_M: float = 4.0
const STEP_BOB_FULL_SPEED: float = 4.8
## The footfall is sharper than the rise: STEP_WEIGHT of the second harmonic deepens the plant and flattens the top (the span is still two STEP_BOB_M).
## Over each planted foot the eye shifts STEP_SWAY_M and rolls STEP_ROLL_RAD, one full sway per two steps.
const STEP_WEIGHT: float = 0.22
const STEP_SWAY_M: float = 0.01
const STEP_ROLL_RAD: float = 0.0035
const STRIDE_PER_SEC: float = 10.0
const SPRINT_FOV_BONUS: float = 5.0
const SPRINT_LEAN_M: float = 0.03
const SPRINT_LEAN_FWD_M: float = 0.04
const SPRINT_IN_PER_SEC: float = 7.5
const SPRINT_OUT_PER_SEC: float = 5.0
## A landing after LAND_MIN_AIR_SEC in the air dips the eye by LAND_DIP_M and opens the view LAND_FOV_PUNCH degrees, both gone in LAND_SEC.
const LAND_MIN_AIR_SEC: float = 0.25
const LAND_DIP_M: float = 0.08
const LAND_FOV_PUNCH: float = 2.0
const LAND_SEC: float = 0.2
## A dodge tips the view DASH_ROLL_RAD into the side it goes to, opens it DASH_FOV_PUNCH degrees and dips it DASH_DIP_M; it snaps in and eases out.
const DASH_ROLL_RAD: float = 0.022
const DASH_FOV_PUNCH: float = 2.0
const DASH_DIP_M: float = 0.02
const DASH_IN_PER_SEC: float = 14.0
const DASH_OUT_PER_SEC: float = 4.5
## A sprint, a landing and a dodge open the view at this rate; everything else keeps interior_lerp_speed.
const PUNCH_FOV_PER_SEC: float = 10.0
## At rest the eye breathes: BREATH_M up and down, one breath in about 4 s (none with Motion Comfort).
const BREATH_M: float = 0.004
const BREATH_RAD_PER_SEC: float = 1.6
## A shot kicks the view up RECOIL_PITCH_RAD per unit of the weapon's recoil and a little to a side, and it settles back (none with Motion Comfort).
const RECOIL_PITCH_RAD: float = 0.045
const RECOIL_YAW_RAD: float = 0.009
const RECOIL_SETTLE_PER_SEC: float = 10.0

## GDD 2.2 (CT7): a pinch zooms the camera. The factor only scales the target the camera eases toward (the FOV in
## first person, the boom offset in third person), so the interior blend and the sprint punch keep working on top
## of it; 1.0 is the camera as it was before the pinch existed.
const ZOOM_MIN: float = 0.8
const ZOOM_MAX: float = 1.35
const ZOOM_BLEND_PER_SEC: float = 12.0
## The interior blend closed 40% of the gap on every frame, four times quicker at 120 FPS than at 30. Per second it is
## the same feel at 60 FPS (-60 * ln(1 - 0.4)) and now the same at any frame rate.
const INTERIOR_BLEND_PER_SEC: float = 30.65

var _cam: Camera3D = null
var _target: Node3D = null
var _is_interior: bool = false
var _current_height: float
var _current_distance: float
var _current_fov: float
var _pitch: float = 0.0
var _running: bool = false
var _step_t: float = 0.0
var _lean: float = 0.0
var _low_charge := 0.0
var _breath_t: float = 0.0
var _zoom: float = 1.0
var _zoom_target: float = 1.0
var _air_sec: float = 0.0
var _was_grounded: bool = true
var _awaiting_floor := false
var _land_kick: float = 0.0
var _stride: float = 0.0
var _dash_kick: float = 0.0
var _dash_side: float = 0.0
var _recoil: Vector2 = Vector2.ZERO  # x: pitch up, y: yaw
var _crit_roll := 0.0
var _settle_rate := RECOIL_SETTLE_PER_SEC

func _ready() -> void:
	_cam = _find_cam(self)
	if _cam == null:
		return
	_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	# FOV, выставленный в сцене, важнее дефолта скрипта: раньше _ready()
	# затирал авторские 80° третьеличными 55° и вид становился «трубой».
	if not is_equal_approx(_cam.fov, 75.0):
		fov_deg = _cam.fov
	_cam.fov = fov_deg
	_current_height = height
	_current_distance = distance
	_current_fov = fov_deg
	_target = _resolve_target()
	if not EventBus.player_battery_changed.is_connected(_on_battery_changed):
		EventBus.player_battery_changed.connect(_on_battery_changed)
	if not EventBus.crosshair_state_changed.is_connected(_on_crosshair_state):
		EventBus.crosshair_state_changed.connect(_on_crosshair_state)

func _exit_tree() -> void:
	if EventBus != null and EventBus.player_battery_changed.is_connected(_on_battery_changed):
		EventBus.player_battery_changed.disconnect(_on_battery_changed)
	if EventBus != null and EventBus.crosshair_state_changed.is_connected(_on_crosshair_state):
		EventBus.crosshair_state_changed.disconnect(_on_crosshair_state)

func _on_crosshair_state(state: StringName) -> void:
	if state == &"critical" and fps_mode and not _calm():
		_crit_roll = 0.004

func _on_battery_changed(charge: float) -> void:
	_low_charge = 1.0 - smoothstep(0.0, 0.20, charge)


func set_pitch(v: float) -> void:
	_pitch = v

func set_fps(v: bool) -> void:
	fps_mode = v

func set_running(v: bool) -> void:
	_running = v

## A pinch or a trackpad magnify: `mult` above 1 zooms in, below 1 out. Every call carries one step of the gesture,
## so the steps multiply into the target; letting go simply stops the calls and the zoom stays.
func zoom_by(mult: float) -> void:
	_zoom_target = clampf(_zoom_target * mult, ZOOM_MIN, ZOOM_MAX)

func get_zoom_factor() -> float:
	return _zoom


## A placement is not a step, fall or sprint. Never interpolate through the
## previous street. Keep the player's pitch, pinch and actual lens angle;
## only the new target changes, so the FOV settles rather than snapping.
func settle_after_placement(actor: CharacterBody3D, retry_lens: Vector2 = Vector2.ZERO) -> void:
	if _cam == null or (is_instance_valid(_target) and actor != _target):
		return
	_target = actor
	_air_sec = 0.0
	_was_grounded = actor.is_on_floor()
	_awaiting_floor = true
	_land_kick = 0.0
	_recoil = Vector2.ZERO
	_crit_roll = 0.0
	_stride = 0.0
	_dash_kick = 0.0
	_running = false
	_lean = 0.0
	_step_t = 0.0
	_breath_t = 0.0
	_is_interior = false
	_zone_scan_left = 0.0
	_current_height = height
	_current_distance = distance
	_current_fov = fov_deg
	# Retry replaces the camera node. Match the last rendered lens once,
	# then let the normal blend settle to the new district's target.
	if retry_lens.x > 0.0:
		_cam.fov = retry_lens.x
		_zoom = clampf(retry_lens.y, ZOOM_MIN, ZOOM_MAX)
		_zoom_target = _zoom
	if fps_mode:
		_cam.global_position = actor.global_position + Vector3.UP * fps_eye_height
		_cam.rotation = Vector3(_pitch, actor.rotation.y, 0.0)
	else:
		_cam.global_position = actor.global_position + Vector3(0.0, height, distance) / _zoom
		_cam.look_at(actor.global_position + Vector3.UP * look_height_offset, Vector3.UP)
	_cam.reset_physics_interpolation()


func _process(delta: float) -> void:
	delta = clampf(delta, 0.0, 0.05)
	if _cam == null:
		return
	if not is_instance_valid(_target):
		_target = _resolve_target()
	if _target == null:
		return
	_zoom = lerpf(_zoom, _zoom_target, 1.0 - exp(-ZOOM_BLEND_PER_SEC * delta))
	if fps_mode:
		_tick_fps(delta)
	else:
		_tick_third(delta)

func _tick_fps(delta: float) -> void:
	var tp: Vector3 = _target.global_position
	var eye_y := fps_eye_height
	var reduce_motion: bool = _calm()
	var yaw: float = _target.rotation.y
	_track_landing(delta)
	var ground_speed: float = 0.0
	if _was_grounded:
		if _target.has_method("view_stride"):
			ground_speed = float((_target.call("view_stride") as Vector3).y) * 4.0
		else:
			ground_speed = Vector2(_target.velocity.x, _target.velocity.z).length()
	var lean := 0.0
	var side := 0.0
	var roll := 0.0
	if reduce_motion:
		_lean = 0.0
		_land_kick = 0.0
		_stride = 0.0
		_dash_kick = 0.0
		_recoil = Vector2.ZERO
		_crit_roll = 0.0
	else:
		_track_dash(delta, yaw)
		var lean_rate := SPRINT_IN_PER_SEC if _running else SPRINT_OUT_PER_SEC
		_lean = move_toward(_lean, 1.0 if _running else 0.0, delta * lean_rate)
		_step_t += delta * ground_speed * STEP_BOB_RAD_PER_M
		_breath_t += delta * BREATH_RAD_PER_SEC
		var pace := minf(ground_speed / STEP_BOB_FULL_SPEED, 1.0)
		_stride = lerpf(_stride, pace, 1.0 - exp(-delta * STRIDE_PER_SEC))
		lean = smoothstep(0.0, 1.0, _lean)
		var over_foot := sin(_step_t * 0.5 - PI * 0.25) * _stride
		side = STEP_SWAY_M * over_foot
		roll = -STEP_ROLL_RAD * over_foot - DASH_ROLL_RAD * _dash_side * _dash_kick
		eye_y += (sin(_step_t) + STEP_WEIGHT * cos(_step_t * 2.0)) * STEP_BOB_M * pace + sin(_breath_t) * (BREATH_M + _low_charge * 0.006)
		eye_y -= LAND_DIP_M * _land_kick + SPRINT_LEAN_M * lean + DASH_DIP_M * _dash_kick
	var desired: Vector3 = tp + Vector3(0.0, eye_y, 0.0) + Basis(Vector3.UP, yaw) * Vector3(side, 0.0, -SPRINT_LEAN_FWD_M * lean)
	_cam.global_position = _cam.global_position.lerp(desired, clampf(delta * fps_follow_speed, 0.0, 1.0))
	_cam.rotation = Vector3(_pitch + _recoil.x, yaw + _recoil.y, roll + _crit_roll)
	_crit_roll *= exp(-delta * 30.0)
	_recoil *= exp(-delta * _settle_rate)
	var opening := not reduce_motion and (_running or _land_kick > 0.0 or _dash_kick > 0.0)
	_cam.fov = lerpf(_cam.fov, fov_target(), 1.0 - exp(-(PUNCH_FOV_PER_SEC if opening else interior_lerp_speed) * delta))
	_tick_interior(delta)

## The player owns the dodge; the eye only reads its timer, so a refused dodge (no stamina, a stun) moves nothing.
func _track_dash(delta: float, yaw: float) -> void:
	var left: Variant = _target.get(&"_dash_timer")
	if left is float and left > 0.0:
		var heading: Variant = _target.get(&"_dash_dir")
		if heading is Vector3:
			_dash_side = clampf((heading as Vector3).dot(Basis(Vector3.UP, yaw).x), -1.0, 1.0)
		_dash_kick = move_toward(_dash_kick, 1.0, delta * DASH_IN_PER_SEC)
	else:
		_dash_kick = move_toward(_dash_kick, 0.0, delta * DASH_OUT_PER_SEC)

## The view the first-person camera eases toward: the zoom, the sprint, landing and dodge punches (none with Reduce UI Motion or Motion Comfort).
func fov_target() -> float:
	var punch: float = 0.0 if _calm() else (SPRINT_FOV_BONUS if _running else 0.0) + LAND_FOV_PUNCH * _land_kick + DASH_FOV_PUNCH * _dash_kick
	return _current_fov / _zoom + punch

func kick(amount: float) -> void:
	if not _calm():
		# Recover light automatic kicks between shots, retain the shotgun's heavier tail.
		_settle_rate = lerpf(18.0, RECOIL_SETTLE_PER_SEC, smoothstep(0.2, 0.8, amount))
		_recoil += Vector2(RECOIL_PITCH_RAD * amount, randf_range(-1.0, 1.0) * RECOIL_YAW_RAD * amount)
		_recoil = _recoil.limit_length(0.07)

func _calm() -> bool:
	return (bool(SettingsManager.get_setting("reduce_ui_motion", false))
		or bool(SettingsManager.get_setting("reduce_camera_motion", false))
		or bool(SettingsManager.get_setting("reduce_flash", false)))

func _track_landing(delta: float) -> void:
	var grounded: bool = _target.is_on_floor()
	if _awaiting_floor:
		_awaiting_floor = not grounded
		_was_grounded = grounded
		return
	_land_kick = move_toward(_land_kick, 0.0, delta / LAND_SEC)
	if grounded and not _was_grounded and _air_sec >= LAND_MIN_AIR_SEC:
		_land_kick = smoothstep(LAND_MIN_AIR_SEC, 0.5, _air_sec)
	_air_sec = 0.0 if grounded else _air_sec + delta
	_was_grounded = grounded

func _tick_third(delta: float) -> void:
	_tick_interior(delta)
	var tp: Vector3 = _target.global_position
	var desired: Vector3 = tp + Vector3(0.0, _current_height, _current_distance) / _zoom
	_cam.global_position = _cam.global_position.lerp(desired, clampf(delta * follow_speed, 0.0, 1.0))
	_cam.look_at(tp + Vector3(0.0, look_height_offset, 0.0), Vector3.UP)
	_cam.fov = lerpf(_cam.fov, _current_fov, 1.0 - exp(-interior_lerp_speed * delta))

var _zone_scan_left: float = 0.0

func _tick_interior(delta: float) -> void:
	_zone_scan_left -= delta
	if _zone_scan_left <= 0.0:
		_zone_scan_left = 0.12
		_is_interior = false
		for zone in get_tree().get_nodes_in_group(&"interior_zone"):
			if zone is Area3D and zone.overlaps_body(_target):
				_is_interior = true
				break

	var target_h := interior_height if _is_interior else height
	var target_d := interior_distance if _is_interior else distance
	var target_f := interior_fov if _is_interior else fov_deg
	var blend := 1.0 - exp(-INTERIOR_BLEND_PER_SEC * delta)
	_current_height = lerpf(_current_height, target_h, blend)
	_current_distance = lerpf(_current_distance, target_d, blend)
	_current_fov = lerpf(_current_fov, target_f, blend)

func set_interior(v: bool) -> void:
	if v != _is_interior:
		_is_interior = v

func _resolve_target() -> Node3D:
	if target_path != NodePath(""):
		var n = get_node_or_null(target_path)
		if n is Node3D: return n
	if not is_inside_tree():
		return null
	var tree := get_tree()
	var actor := tree.get_first_node_in_group(&"player") as Node3D
	if is_instance_valid(actor) and not actor.is_queued_for_deletion():
		return actor
	var scene := tree.current_scene
	if scene == null or scene.is_queued_for_deletion():
		return null
	var by_name := _find_by_name(scene, ["Player", "player"])
	if by_name != null: return by_name
	return _find_first(scene, "CharacterBody3D") as Node3D

func _find_cam(n: Node) -> Camera3D:
	if n == null: return null
	if n is Camera3D: return n
	for c in n.get_children():
		var r = _find_cam(c)
		if r != null: return r
	return null

func _find_by_name(n: Node, names: Array) -> Node3D:
	if n == null: return null
	if n.name in names and n is Node3D: return n
	for c in n.get_children():
		var r = _find_by_name(c, names)
		if r != null: return r
	return null

func _find_first(n: Node, cls: String) -> Node:
	if n == null: return null
	if n.get_class() == cls: return n
	for c in n.get_children():
		var r = _find_first(c, cls)
		if r != null: return r
	return null
