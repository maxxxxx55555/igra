extends Node
## Dynamic resolution (Settings > Graphics, docs/PERF_PASS.md): when the frame rate stays under LOW_FPS for LOW_SEC the 3D scale drops to DROP_SCALE of the
## player's Render Scale; once it stays over HIGH_FPS for HIGH_SEC it goes back. In between nothing moves (a band, so it does not flap). On by default on a
## phone, off on a desktop. The screen's text and the HUD are 2D and are not scaled. A child of SettingsManager.
## Low and Medium cap the frame rate at 30, which reads 29.x at best: both limits are no higher than CAP_SHARE of the cap (CORRECTION_LOG 244, as in the quality
## manager's). A drop within FLIP_SEC of a return doubles the wait for the next return, so a phone that holds 27 FPS only at the lower scale does not flip every 6 s;
## a drop later than that starts the wait over, so an honest dip long after the last one is not answered with a long wait.

const LOW_FPS: float = 30.0
const HIGH_FPS: float = 45.0
const LOW_SEC: float = 2.0
const HIGH_SEC: float = 4.0
const DROP_SCALE: float = 0.7
const SAMPLE_SEC: float = 0.5
const CAP_SHARE: float = 0.9
const FLIP_SEC: float = 30.0
const MAX_FRAME_DELTA: float = 0.25

const WINDOW_FRAMES := 90
const EMERGENCY_FLOOR := 0.55
const EMERGENCY_SEC := 2.8
var _emergency_for := 0.0
var _samples := 0
var _slow := 0
var _fast := 0
var _fast_windows := 0
var _recovery_windows := 2
var _since_lift := FLIP_SEC
var _sample_cap := 0
var _android_adjusted := false

var dropped: bool = false
var _since_sample: float = 0.0
var _low_for: float = 0.0
var _high_for: float = 0.0
var _high_after: float = HIGH_SEC
var _since_return: float = FLIP_SEC

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func _process(delta: float) -> void:
	if OS.has_feature("android"):
		_step_android(delta)
		return
	_since_sample += delta
	if _since_sample < SAMPLE_SEC:
		return
	var elapsed: float = _since_sample
	_since_sample = 0.0
	if not bool(SettingsManager.get_setting("dynamic_resolution", false)) or not GameManager.is_playing():
		_low_for = 0.0
		_high_for = 0.0
		if dropped:
			_apply(false)
		return
	step(Engine.get_frames_per_second(), elapsed)

## One reading of the frame rate over `seconds`: the drop and the recovery.
func step(fps: float, seconds: float) -> void:
	_since_return += seconds
	var effective_cap: float = float(Engine.max_fps) if Engine.max_fps > 0 else 60.0
	var limit: float = effective_cap * CAP_SHARE
	if fps < minf(LOW_FPS, limit):
		_low_for += seconds
		_high_for = 0.0
	elif fps > minf(HIGH_FPS, limit):
		_high_for += seconds
		_low_for = 0.0
	else:
		_low_for = 0.0
		_high_for = 0.0
	if not dropped and _low_for >= LOW_SEC:
		_high_after = _high_after * 2.0 if _since_return < FLIP_SEC else HIGH_SEC
		_apply(true)
	elif dropped and _high_for >= _high_after:
		_since_return = 0.0
		_apply(false)

func _apply(drop: bool) -> void:
	dropped = drop
	_low_for = 0.0
	_high_for = 0.0
	var base: float = float(SettingsManager.get_setting("render_scale", 1.0))
	## G-MSAA class: this apply can also run on an instance that is not inside a tree
	## (a headless suite stepping `step()` directly), where get_viewport() is null and
	## the bare write threw a script error. There is no 3D scale to change in that case,
	## so the write is skipped; `dropped` above still records the decision, so a later
	## application of the settings (set_render_scale) starts from the right state.
	## Regression lock: tools/qa_sim/viewport_write_guard.py.
	var vp := get_viewport()
	if vp != null:
		vp.scaling_3d_scale = base * (DROP_SCALE if drop else 1.0)


## Sample the slow end of actual frame times in windows, adjusting only the 3D render target.
func _step_android(frame_seconds: float) -> void:
	if not is_inside_tree():
		return
	var enabled := bool(SettingsManager.get_setting("dynamic_resolution", true))
	if not enabled or not GameManager.is_playing() or get_tree().paused or _sample_cap != Engine.max_fps:
		_samples = 0
		_slow = 0
		_fast = 0
		_fast_windows = 0
		_emergency_for = 0.0
		if not enabled or _sample_cap != Engine.max_fps:
			_recovery_windows = 2
			_since_lift = FLIP_SEC
		_sample_cap = Engine.max_fps
		if not enabled and _android_adjusted:
			_android_adjusted = false
			_apply(false)
		if not enabled or not GameManager.is_playing() or get_tree().paused:
			return
	if not is_finite(frame_seconds) or frame_seconds <= 0.0:
		return
	# p95 is the 86th ascending value out of 90. Count threshold crossings
	# directly: five slow frames trigger a drop; 86 fast ones permit a lift.
	var target := 1.0 / maxf(30.0, float(_sample_cap if _sample_cap > 0 else 60))
	var seconds := minf(frame_seconds, MAX_FRAME_DELTA)
	_since_lift += seconds
	# PERF-P1-02: Fast time-based rescue below Low 0.68 down to 0.55 if sustained < 20 FPS (~2.8s vs 15s at 6 FPS).
	if frame_seconds > 0.050:
		_emergency_for += seconds
		if _emergency_for >= EMERGENCY_SEC:
			_emergency_for = 0.0
			var vp_em := get_viewport()
			if vp_em != null and vp_em.scaling_3d_scale > EMERGENCY_FLOOR + 0.005:
				vp_em.scaling_3d_scale = maxf(EMERGENCY_FLOOR, vp_em.scaling_3d_scale - 0.065)
				_android_adjusted = true
				_recovery_windows = mini(8, _recovery_windows * 2)
				_since_lift = FLIP_SEC
				_samples = 0
				_slow = 0
				_fast = 0
				return
	else:
		_emergency_for = maxf(0.0, _emergency_for - seconds * 0.5)
	_samples += 1
	_slow += int(seconds > target * 1.12)
	_fast += int(seconds < target * 1.04)
	if _samples < WINDOW_FRAMES:
		return
	var rank := ceili(WINDOW_FRAMES * 0.95)
	# Back off on the first slow window. One quiet window immediately
	# after a drop is not enough evidence to resize the framebuffer again.
	_fast_windows = mini(_fast_windows + 1, _recovery_windows) if _fast >= rank else 0
	var change := -0.035 if _slow > WINDOW_FRAMES - rank else (0.015 if _fast_windows == _recovery_windows else 0.0)
	_samples = 0
	_slow = 0
	_fast = 0
	if change == 0.0:
		return
	var vp := get_viewport()
	if vp == null:
		return
	var ceiling := minf(float(SettingsManager.get_setting("render_scale", 1.0)), 1.0)
	var next := clampf(vp.scaling_3d_scale + change, minf(EMERGENCY_FLOOR, ceiling), ceiling)
	if not is_equal_approx(next, vp.scaling_3d_scale):
		_fast_windows = 0
		# A failed lift buys a longer quiet period. Keep the next drop immediate.
		if change < 0.0:
			_recovery_windows = mini(8, _recovery_windows * 2) if _since_lift < FLIP_SEC else 2
			_since_lift = FLIP_SEC
		else:
			_since_lift = 0.0
			_recovery_windows = maxi(2, _recovery_windows - 1)
		vp.scaling_3d_scale = next
		_android_adjusted = true
