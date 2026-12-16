extends RefCounted
## Camera-relative model only: lag, short per-profile kick, and a reload dip.
## All of it is off with Motion Comfort and Reduce UI Motion, the two settings that stop the camera's own motion (camera_follow_3d.gd _calm). It moves the model only: a shot is cast from the camera.

const LAG_SEC: float = 0.06
const LAG_MAX_RAD: float = 0.12
const KICK_BACK_M: float = 0.04
const KICK_PITCH_RAD: float = 0.07
const KICK_SEC: float = 0.112
const RELOAD_DIP_M: float = 0.12
const RELOAD_TILT_RAD: float = 0.45
const RELOAD_PITCH_RAD: float = 0.3
const RELOAD_BLEND_PER_SEC: float = 9.0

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


func reset() -> void:
	_lag_ready = false
	_kick = 0.0
	_climb = 0.0
	_reload = 0.0
	_draw = 0.0
	_sprint = 0.0
	_stride = Vector2.ZERO
	_roll = 0.0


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


func kick(strength: float, id: StringName = &"pistol") -> void:
	if calm() or not is_finite(strength) or bool(SettingsManager.get_setting("reduce_flash", false)):
		reset()
		return
	# Short snap, accumulating climb or broad heavy recovery. The camera ray
	# never inherits these transforms.
	_duration = KICK_SEC
	_draw = 0.0
	_roll = -0.029
	_weight = clampf(strength * 2.0, 0.3, 1.0)
	if id == &"rifle":
		_duration = 0.084
		_roll = 0.012
		_weight *= 0.74
		_climb = minf(_climb + 0.016, 0.052)
	elif id == &"shotgun":
		_duration = 0.208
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
	_climb = move_toward(_climb, 0.0, delta * 0.088)
	_draw = move_toward(_draw, 0.0, delta / _draw_sec)
	var draw_dip := smoothstep(0.0, 1.0, _draw)
	var blend := 1.0 - exp(-delta * 15.0)
	var gait := Vector2(sin(stride.x * 0.5) * 0.009, sin(stride.x) * 0.006) * stride.y
	_stride = _stride.lerp(gait, blend)
	_sprint = lerpf(_sprint, stride.z * stride.y, blend)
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
	var kick_weight := _weight * (smoothstep(0.14, 1.0, saved_kick) - 0.08 * sin(PI * saved_kick))
	var sway := (Basis(trail) * Vector3.FORWARD - Vector3.FORWARD) * 0.065
	var lower := maxf(_reload, draw_dip)
	var run := _sprint * (1.0 - lower) * (1.0 - saved_kick)
	var pitch := KICK_PITCH_RAD * kick_weight + _climb - RELOAD_PITCH_RAD * lower - 0.086 * run
	var roll := _roll * kick_weight + RELOAD_TILT_RAD * _reload - 0.21 * draw_dip - 0.09 * run
	var tilt := Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll + _stride.x * 1.5)
	var position := Vector3(sway.x + _stride.x, sway.y + _stride.y - RELOAD_DIP_M * lower - 0.026 * run, KICK_BACK_M * kick_weight)
	return Transform3D(Basis(trail) * tilt, position)
