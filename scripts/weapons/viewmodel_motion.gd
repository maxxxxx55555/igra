extends RefCounted
## Camera-relative model only: lag, short per-profile kick, and a reload dip.
## All of it is off with Motion Comfort and Reduce UI Motion, the two settings that stop the camera's own motion (camera_follow_3d.gd _calm). It moves the model only: a shot is cast from the camera.

const LAG_SEC: float = 0.06
const LAG_MAX_RAD: float = 0.12
const KICK_BACK_M: float = 0.04
const KICK_PITCH_RAD: float = 0.07
const KICK_SEC: float = 0.118
const RELOAD_DIP_M: float = 0.12
const RELOAD_TILT_RAD: float = 0.45
const RELOAD_PITCH_RAD: float = 0.3
const RELOAD_BLEND_PER_SEC: float = 9.0
## The chest behind the gun, at the pace of the eye's own breath. It settles while the player walks, reloads or shoots.
const BREATH_PER_SEC := 1.6
const BREATH := Vector2(0.0011, 0.0021)
const BREATH_PITCH_RAD := 0.0035

var _lag: Basis = Basis()
var _lag_ready: bool = false
var _kick: float = 0.0
var _reload: float = 0.0

var _climb := 0.0
var _duration := KICK_SEC
var _weight := 1.0
var _draw := 0.0
var _draw_sec := 0.15
var _stride := Vector2.ZERO
var _sprint := 0.0
var _roll := 0.0
var _pump_age := 1.0
var _click := 0.0
var _spring_rate := 4.8
var _breath := 0.0


func reset() -> void:
	_lag_ready = false
	_kick = 0.0
	_climb = 0.0
	_reload = 0.0
	_draw = 0.0
	_sprint = 0.0
	_stride = Vector2.ZERO
	_roll = 0.0
	_pump_age = 1.0
	_click = 0.0


func draw(id: StringName) -> void:
	reset()
	if calm():
		return
	_draw_sec = 0.15 if id == &"pistol" else (0.22 if id == &"shotgun" else 0.18)
	_draw = 1.0


func finish_draw() -> bool:
	if _draw <= 0.0:
		return false
	_draw = 0.0
	return true


func dry_click() -> void:
	if not calm() and not bool(SettingsManager.get_setting("reduce_flash", false)):
		_click = 1.0


func kick(strength: float, id: StringName = &"pistol") -> void:
	if calm() or not is_finite(strength) or bool(SettingsManager.get_setting("reduce_flash", false)):
		reset()
		return
	# Short snap, accumulating climb or broad heavy recovery. The camera ray
	# never inherits these transforms.
	_duration = KICK_SEC
	_draw = 0.0
	_click = 0.0
	_pump_age = 1.0
	_spring_rate = 4.8
	_roll = -0.041
	_weight = clampf(strength * 2.0, 0.3, 1.0)
	if id == &"rifle":
		_duration = 0.096
		_spring_rate = 4.1
		_roll = 0.012
		_weight *= 0.74
		_climb = minf(_climb + 0.016, 0.052)
	elif id == &"shotgun":
		_duration = 0.236
		_spring_rate = 3.6
		_pump_age = 0.0
		_weight = 1.23
		_roll = -0.019
	_kick = 1.0


## The extra transform of the weapon, in its own frame, for this frame.
## Motion Comfort and Reduce UI Motion, the two settings that stop the camera's own motion, hold the model still.
static func calm() -> bool:
	return bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false))

func offset(delta: float, cam_basis: Basis, reloading: bool, stride := Vector3.ZERO, progress := 0.0) -> Transform3D:
	if calm() or not is_finite(delta) or delta < 0.0 or not cam_basis.is_finite() or not stride.is_finite() or not is_finite(progress):
		reset()
		return Transform3D.IDENTITY
	if not _lag_ready:
		_lag = cam_basis
		_lag_ready = true
	_lag = _lag.slerp(cam_basis, 1.0 - exp(-delta / LAG_SEC))
	var trail := Quaternion(cam_basis.inverse() * _lag).normalized()
	if trail.w < 0.0:
		trail = -trail
	if trail.get_angle() > LAG_MAX_RAD:
		trail = Quaternion(trail.get_axis(), LAG_MAX_RAD)
	# The first render still gets a definite impulse at 30 Hz.
	var saved_kick := _kick
	_kick = move_toward(_kick, 0.0, delta / _duration)
	_climb *= exp(-delta * 5.2)
	if _climb < 0.0001:
		_climb = 0.0
	var click := _click * _click
	_click = move_toward(_click, 0.0, delta / 0.072)
	# Same pull and return as WeaponManager's support hand. Peak at case ejection.
	_pump_age = minf(1.0, _pump_age + delta)
	var pump := smoothstep(0.145, 0.245, _pump_age) - smoothstep(0.26, 0.435, _pump_age)
	_draw = move_toward(_draw, 0.0, delta / _draw_sec)
	var draw_dip := smoothstep(0.0, 1.0, _draw)
	var blend := 1.0 - exp(-delta * 12.0)
	var gait := Vector2(sin(stride.x * 0.5) * 0.009, sin(stride.x) * 0.006) * stride.y
	_stride = _stride.lerp(gait, blend)
	_sprint = lerpf(_sprint, stride.z * stride.y, 1.0 - exp(-delta * (10.0 if stride.z > 0.0 else 19.0)))
	# Return to irons over the final fifth rather than after reload completes.
	var reload_target := 1.0 - smoothstep(0.76, 1.0, progress) if reloading else 0.0
	_reload = lerpf(_reload, reload_target, 1.0 - exp(-delta * RELOAD_BLEND_PER_SEC))
	# The exponential never reaches its target; snap the last fiftieth so the model
	# settles exactly instead of leaving a permanent tilt on the weapon (2% of the
	# 0.12 m dip is 2 mm, below what the eye resolves).
	if absf(_reload - reload_target) < 0.02:
		_reload = reload_target
	# Smooth the last millimetres of recovery. The same damped trail drives
	# a small sideways counterweight which settles when turning stops.
	var t := 1.0 - saved_kick
	var spring := exp(-_spring_rate * t) * cos(4.6 * t) * smoothstep(0.0, 0.3, saved_kick)
	var kick_weight := _weight * spring
	var seat := sin(PI * clampf((progress - 0.64) / 0.19, 0.0, 1.0)) * _reload
	var sway := (Basis(trail) * Vector3.FORWARD - Vector3.FORWARD) * 0.083
	var lower := maxf(_reload, draw_dip)
	var run := _sprint * (1.0 - lower) * (1.0 - saved_kick)
	_breath = fmod(_breath + delta * BREATH_PER_SEC, TAU * 2.0)
	var rest := (1.0 - 0.75 * clampf(stride.y, 0.0, 1.0)) * (1.0 - lower) * (1.0 - saved_kick)
	var pitch := KICK_PITCH_RAD * kick_weight + _climb - RELOAD_PITCH_RAD * lower - 0.118 * run - 0.028 * pump - 0.009 * click
	var roll := _roll * kick_weight + RELOAD_TILT_RAD * _reload - 0.24 * draw_dip - 0.12 * run + 0.045 * seat - 0.017 * click
	var tilt := Basis(Vector3.RIGHT, pitch + sin(_breath + 0.7) * BREATH_PITCH_RAD * rest) * Basis(Vector3.BACK, roll + _stride.x * 1.5)
	var position := Vector3(sway.x + _stride.x, sway.y + _stride.y - RELOAD_DIP_M * lower - 0.038 * run + 0.007 * seat, KICK_BACK_M * kick_weight + 0.012 * pump + 0.004 * click)
	position += Vector3(sin(_breath * 0.5) * BREATH.x, sin(_breath) * BREATH.y, 0.0) * rest
	return Transform3D(Basis(trail) * tilt, position)
