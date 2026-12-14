extends RefCounted
## Camera-relative model only: lag, short per-profile kick, and a reload dip.
## All of it is off with Motion Comfort and Reduce UI Motion, the two settings that stop the camera's own motion (camera_follow_3d.gd _calm). It moves the model only: a shot is cast from the camera.

const LAG_SEC: float = 0.06
const LAG_MAX_RAD: float = 0.12
const KICK_BACK_M: float = 0.04
const KICK_PITCH_RAD: float = 0.07
const KICK_SEC: float = 0.05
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


func reset() -> void:
	_lag_ready = false
	_kick = 0.0
	_climb = 0.0
	_reload = 0.0


func kick(strength: float, id: StringName = &"pistol") -> void:
	if calm() or not is_finite(strength) or bool(SettingsManager.get_setting("reduce_flash", false)):
		reset()
		return
	# Short snap, accumulating climb or broad heavy recovery. The camera ray
	# never inherits these transforms.
	_duration = KICK_SEC
	_weight = clampf(strength * 2.0, 0.3, 1.0)
	if id == &"rifle":
		_duration = 0.078
		_weight *= 0.74
		_climb = minf(_climb + 0.016, 0.052)
	elif id == &"shotgun":
		_duration = 0.165
		_weight = 1.0
	_kick = 1.0


## The extra transform of the weapon, in its own frame, for this frame.
## Motion Comfort and Reduce UI Motion, the two settings that stop the camera's own motion, hold the model still.
static func calm() -> bool:
	return bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false))

func offset(delta: float, cam_basis: Basis, reloading: bool) -> Transform3D:
	if calm() or not is_finite(delta) or delta < 0.0 or not cam_basis.is_finite():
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
	_kick = move_toward(_kick, 0.0, delta / _duration)
	_climb = move_toward(_climb, 0.0, delta * 0.088)
	var reload_target: float = 1.0 if reloading else 0.0
	_reload = lerpf(_reload, reload_target, 1.0 - exp(-delta * RELOAD_BLEND_PER_SEC))
	# The exponential never reaches its target; snap the last fiftieth so the model
	# settles exactly instead of leaving a permanent tilt on the weapon (2% of the
	# 0.12 m dip is 2 mm, below what the eye resolves).
	if absf(_reload - reload_target) < 0.02:
		_reload = reload_target
	# Smooth the last millimetres of recovery. The same damped trail drives
	# a small sideways counterweight which settles when turning stops.
	var kick_weight := smoothstep(0.0, 1.0, _kick) * _weight
	var sway := (Basis(trail) * Vector3.FORWARD - Vector3.FORWARD) * 0.065
	var tilt := Basis(Vector3.RIGHT, KICK_PITCH_RAD * kick_weight + _climb - RELOAD_PITCH_RAD * _reload) * Basis(Vector3.BACK, RELOAD_TILT_RAD * _reload)
	return Transform3D(Basis(trail) * tilt, Vector3(sway.x, sway.y - RELOAD_DIP_M * _reload, KICK_BACK_M * kick_weight))
