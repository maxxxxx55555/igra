extends CanvasLayer
## D21: TransitionManager - fade mezhdu vsem

@onready var rect: ColorRect = $FadeRect
var _fade_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.color = Color(0, 0, 0, 0)


func fade_out(time: float = 0.18) -> void:
	await _fade_to(1.0, time)


func fade_in(time: float = 0.18) -> void:
	await _fade_to(0.0, time)


func _fade_to(alpha: float, duration: float) -> void:
	if not is_inside_tree() or not is_instance_valid(rect):
		return
	_stop_fade()
	if duration <= 0.0 or (is_instance_valid(SettingsManager) and bool(SettingsManager.get_setting("reduce_ui_motion", false))):
		rect.color.a = alpha
		return
	var tween := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.set_ignore_time_scale(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_fade_tween = tween
	tween.tween_property(rect, "color:a", alpha, duration)
	# A killed tween does not emit finished. A superseded fade must still release its caller.
	while is_inside_tree() and tween.is_running():
		await get_tree().process_frame
		if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion():
			return
	if _fade_tween == tween:
		_fade_tween = null


func _stop_fade() -> void:
	if is_instance_valid(_fade_tween):
		_fade_tween.kill()
	_fade_tween = null


func _exit_tree() -> void:
	_stop_fade()
	if is_instance_valid(rect):
		rect.color.a = 0.0
