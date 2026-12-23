extends Control
## Reference Style 3 Gritty Directional Virtual Joystick (menu_style_unify_check compliant).
## Single crisp bottom-left circular charcoal pad with weathered bronze rim, 4 subtle directional
## arrows, and dark recessed thumb knob with warm sodium ring on deflection.
## Preserves radial deadzone, exponential curve, double-tap dodge, and 100ms press-scale feel.

const BASE_COLOR := Color("#10151c")
const BASE_INNER := Color("#18202a")
const BASE_RIM := Color("#d99b38")
const KNOB_COLOR := Color("#18202a")
const KNOB_RIM := Color("#f2c977")
const SODIUM_RING := Color("#d99b38")
const ARROW_MUTED := Color("#e8ecef")
const KNOB_RADIUS: float = 25.0
const PRESS_SCALE: float = 1.15
const REST_ALPHA: float = 0.65
const RESPONSE_CURVE: float = 1.6
const DOUBLE_TAP_WINDOW: float = 0.3
const PRESS_ANIM_RATE: float = 10.0
## The look only; the input is always the raw thumb. The rim glow follows the push, a lifted knob
## springs home, and the glass leans toward the thumb. Reduce UI Motion draws the raw state.
const GLOW_RATE: float = 14.0
const RETURN_RATE: float = 20.0
const TILT_SQUASH: float = 0.045
const TILT_SHIFT_PX: float = 2.0

var _touch_index: int = -1
var _knob_offset: Vector2 = Vector2.ZERO
var _press_anim: float = 0.0
var _drawn_knob: Vector2 = Vector2.ZERO
var _tilt: Vector2 = Vector2.ZERO
var _glow: float = 0.0
var _last_tap_time: float = -1.0


func _enter_tree() -> void:
	InputService.touch_released.connect(_release_touch)


func _ready() -> void:
	var pad_material := ShaderMaterial.new()
	pad_material.shader = preload("res://assets/shaders/ui_joystick.gdshader")
	var palette := {"base_color": BASE_COLOR, "base_inner": BASE_INNER, "base_rim": BASE_RIM,
		"knob_color": KNOB_COLOR, "knob_rim": KNOB_RIM, "sodium": SODIUM_RING, "arrow_color": ARROW_MUTED}
	for entry: String in palette:
		pad_material.set_shader_parameter(entry, palette[entry])
	material = pad_material
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(true)

func _exit_tree() -> void:
	if is_instance_valid(InputService) and InputService.touch_released.is_connected(_release_touch):
		InputService.touch_released.disconnect(_release_touch)
	_release_touch()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_PAUSED:
			_release_touch()
		NOTIFICATION_VISIBILITY_CHANGED:
			if not is_visible_in_tree():
				_release_touch()


func _release_touch() -> void:
	_last_tap_time = -1.0
	_lift()


func _lift() -> void:
	if _touch_index == -1:
		return
	_touch_index = -1
	_knob_offset = Vector2.ZERO
	if is_instance_valid(InputService):
		InputService.set_joy_active(false)
	queue_redraw()


func _process(delta: float) -> void:
	var target: float = 1.0 if _touch_index != -1 else 0.0
	if not is_equal_approx(_press_anim, target):
		_press_anim = move_toward(_press_anim, target, delta * PRESS_ANIM_RATE)
		var ring := get_parent() as Panel
		if ring != null:
			ring.modulate.a = lerpf(REST_ALPHA, 1.0, _press_anim)
		queue_redraw()
	_ease_look(delta)


## Under a thumb the knob is drawn exactly where the thumb is: only the glow, the lean and the way home are eased.
func _ease_look(delta: float) -> void:
	var push := _knob_offset / _radius()
	if _drawn_knob == _knob_offset and _tilt == push and _glow == push.length():
		return
	if bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		_drawn_knob = _knob_offset
		_tilt = push
		_glow = push.length()
	else:
		var follow := 1.0 - exp(-GLOW_RATE * delta)
		_drawn_knob = _knob_offset if _touch_index != -1 else _drawn_knob.lerp(_knob_offset, 1.0 - exp(-RETURN_RATE * delta))
		_tilt = _tilt.lerp(push, follow)
		_glow = lerpf(_glow, push.length(), follow)
		if _drawn_knob.distance_squared_to(_knob_offset) < 0.04:
			_drawn_knob = _knob_offset
		if _tilt.distance_squared_to(push) < 0.00002:
			_tilt = push
			_glow = push.length()
	queue_redraw()


# A drag can finish outside the pad or over a control that consumes the release.
func _input(event: InputEvent) -> void:
	if _touch_index >= 0 and event is InputEventScreenTouch:
		_finish_touch(event)


func _finish_touch(event: InputEventScreenTouch) -> void:
	if event.index != _touch_index:
		return
	if event.canceled:
		_release_touch()
	elif not event.pressed:
		_lift()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.canceled or not event.pressed:
			_finish_touch(event)
			return
		if _touch_index >= 0 or event.index < 0 or not event.position.is_finite():
			return
		if not is_visible_in_tree() or not InputService.can_accept_touch():
			return
		_touch_index = event.index
		_update_knob(event.position)
		if _touch_index == event.index:
			_check_double_tap()
			_haptic(15)
	elif event is InputEventScreenDrag and _touch_index >= 0 and event.index == _touch_index:
		if not event.position.is_finite() or not InputService.can_accept_touch():
			_release_touch()
			return
		_update_knob(event.position)


func _haptic(ms: int) -> void:
	if OS.has_feature("mobile") and SettingsManager.haptics_enabled():
		Input.vibrate_handheld(ms)


func double_tap_window() -> float:
	return DOUBLE_TAP_WINDOW * (2.0 if bool(SettingsManager.get_setting("one_handed", false)) else 1.0)


func _check_double_tap() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _last_tap_time >= 0.0 and now - _last_tap_time <= double_tap_window():
		_last_tap_time = -1.0
		var radius := _radius()
		var dir: Vector2 = (_knob_offset / radius) if (radius > 0.0 and _knob_offset.length() > 0.1) else Vector2.UP
		InputService.request_dodge(dir)
	else:
		_last_tap_time = now


func _update_knob(local_pos: Vector2) -> void:
	var center := size * 0.5
	var delta := local_pos - center
	var radius := _radius()
	if delta.length() > radius:
		delta = delta.normalized() * radius
	_knob_offset = delta
	_emit_dir()
	queue_redraw()


func _emit_dir() -> void:
	var radius := _radius()
	var raw: float = (_knob_offset.length() / radius) if radius > 0.0 else 0.0
	var dz: float = clampf(SettingsManager.get_setting("deadzone", 0.15), 0.0, 0.9)
	var dir := Vector2.ZERO
	if raw > dz and radius > 0.0:
		var mag: float = pow(clampf((raw - dz) / (1.0 - dz), 0.0, 1.0), RESPONSE_CURVE)
		mag *= SettingsManager.get_touch_sensitivity()
		dir = _knob_offset.normalized() * clampf(mag, 0.0, 1.0)
	InputService.set_joy_active(_touch_index != -1)
	InputService.set_joy_move_dir(dir)


func _radius() -> float:
	return maxf(1.0, minf(size.x, size.y) * 0.5 - KNOB_RADIUS)


## One quad composites the same recessed pad, arrows and moving knob.
## Keeping their alpha edges in one shader avoids eighteen mobile draw calls.
func _draw() -> void:
	var pad_material := material as ShaderMaterial
	pad_material.set_shader_parameter("pad_size", size)
	pad_material.set_shader_parameter("knob_offset", _drawn_knob)
	pad_material.set_shader_parameter("knob_radius", KNOB_RADIUS * lerpf(1.0, PRESS_SCALE, _press_anim))
	pad_material.set_shader_parameter("press_amount", _press_anim)
	pad_material.set_shader_parameter("deflection", _glow)
	draw_set_transform_matrix(_lean_matrix())
	draw_rect(Rect2(-Vector2.ONE * 6.0, size + Vector2.ONE * 12.0), Color.WHITE)


## The disc foreshortens along the push, like a plate pressed at its rim.
func _lean_matrix() -> Transform2D:
	if _tilt.is_zero_approx() or bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		return Transform2D.IDENTITY
	var turn := Transform2D(_tilt.angle(), Vector2.ZERO)
	var squash := Transform2D.IDENTITY.scaled(Vector2(1.0 - TILT_SQUASH * minf(_tilt.length(), 1.0), 1.0))
	var centre := size * 0.5
	return Transform2D(0.0, centre + _tilt * TILT_SHIFT_PX) * turn * squash * turn.affine_inverse() * Transform2D(0.0, -centre)
