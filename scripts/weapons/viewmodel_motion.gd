extends RefCounted
## The motion of the drawn weapon in the camera's frame (WORKQUEUE A8): it trails the view by LAG_SEC, kicks back for KICK_SEC after a shot and dips and tilts while it reloads.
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

## A shot; strength is the weapon's recoil (0.5 for a pistol), and from 0.5 up the kick is the whole of it.
func kick(strength: float) -> void:
	_kick = 0.0 if calm() or not is_finite(strength) else clampf(strength * 2.0, 0.3, 1.0)

## The extra transform of the weapon, in its own frame, for this frame.
## Motion Comfort and Reduce UI Motion, the two settings that stop the camera's own motion, hold the model still.
static func calm() -> bool:
	return bool(SettingsManager.get_setting("reduce_ui_motion", false)) or bool(SettingsManager.get_setting("reduce_camera_motion", false))

func offset(delta: float, cam_basis: Basis, reloading: bool) -> Transform3D:
	if calm() or not is_finite(delta) or delta < 0.0 or not cam_basis.is_finite():
		_lag_ready = false
		_kick = 0.0
		_reload = 0.0
		return Transform3D.IDENTITY
	if not _lag_ready:
		_lag = cam_basis
		_lag_ready = true
	_lag = _lag.slerp(cam_basis, 1.0 - exp(-delta / LAG_SEC))
	var trail := Quaternion(cam_basis.inverse() * _lag)
	if trail.get_angle() > LAG_MAX_RAD:
		trail = Quaternion(trail.get_axis(), LAG_MAX_RAD)
	_kick = move_toward(_kick, 0.0, delta / KICK_SEC)
	var reload_target: float = 1.0 if reloading else 0.0
	_reload = lerpf(_reload, reload_target, 1.0 - exp(-delta * RELOAD_BLEND_PER_SEC))
	# The exponential never reaches its target; snap the last fiftieth so the model
	# settles exactly instead of leaving a permanent tilt on the weapon (2% of the
	# 0.12 m dip is 2 mm, below what the eye resolves).
	if absf(_reload - reload_target) < 0.02:
		_reload = reload_target
	# Smooth the last millimetres of recovery. The same damped trail drives
	# a small sideways counterweight which settles when turning stops.
	var kick_weight := smoothstep(0.0, 1.0, _kick)
	var sway := (Basis(trail) * Vector3.FORWARD - Vector3.FORWARD) * 0.065
	var tilt := Basis(Vector3.RIGHT, KICK_PITCH_RAD * kick_weight - RELOAD_PITCH_RAD * _reload) * Basis(Vector3.BACK, RELOAD_TILT_RAD * _reload)
	return Transform3D(Basis(trail) * tilt, Vector3(sway.x, sway.y - RELOAD_DIP_M * _reload, KICK_BACK_M * kick_weight))
