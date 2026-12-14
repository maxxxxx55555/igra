extends CanvasLayer
## FadeTransition — автозагрузка. Чёрный fade-out → callback → fade-in.
## Использование: FadeTransition.fade_to(callable, duration)

const DEFAULT_DURATION := 0.35

var _overlay: ColorRect
var _busy: bool = false
var _tween: Tween
var _pending: Callable

func _ready() -> void:
	# КРИТИЧНО: fade_to() вызывается ИЗ МЕНЮ ПАУЗЫ, то есть при
	# get_tree().paused == true. Без PROCESS_MODE_ALWAYS твины этого узла
	# стоят вместе с деревом, callback никогда не выполняется, и кнопки
	# «В меню» / «Заново» просто вешали игру на чёрном экране.
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 100
	_overlay = ColorRect.new()
	_overlay.color = Color(0, 0, 0, 0)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.hide()
	_watch_settings.call_deferred()


func _watch_settings() -> void:
	if is_inside_tree():
		EventBus.settings_changed.connect(_on_setting_changed)

func fade_to(callback: Callable, duration: float = DEFAULT_DURATION) -> void:
	if _busy or not is_inside_tree() or not is_instance_valid(_overlay) or not callback.is_valid():
		return
	_cancel_tween()
	_busy = true
	_pending = callback
	if _instant(duration):
		_complete_now()
		return
	_overlay.show()
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_tween = create_tween().set_ignore_time_scale(true)
	_tween.tween_property(_overlay, "color", Color(0, 0, 0, 1.0), duration).set_ease(Tween.EASE_IN)
	_tween.tween_callback(_invoke_pending)
	_tween.tween_property(_overlay, "color", Color(0, 0, 0, 0.0), duration).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(_finish_fade)


func fade_in(duration: float = DEFAULT_DURATION) -> void:
	if _busy or not is_inside_tree() or not is_instance_valid(_overlay):
		return
	_cancel_tween()
	if _instant(duration):
		_finish_fade()
		return
	_overlay.show()
	_overlay.color = Color(0, 0, 0, 1.0)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_tween = create_tween().set_ignore_time_scale(true)
	_tween.tween_property(_overlay, "color", Color(0, 0, 0, 0.0), duration).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(_finish_fade)


func fade_out(duration: float = DEFAULT_DURATION) -> void:
	if _busy or not is_inside_tree() or not is_instance_valid(_overlay):
		return
	_cancel_tween()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.show()
	if _instant(duration):
		_overlay.color.a = 1.0
		return
	_tween = create_tween().set_ignore_time_scale(true)
	_tween.tween_property(_overlay, "color", Color(0, 0, 0, 1.0), duration).set_ease(Tween.EASE_IN)


func _instant(duration: float) -> bool:
	return not is_finite(duration) or duration <= 0.0 or bool(SettingsManager.get_setting("reduce_ui_motion", false))


func _invoke_pending() -> void:
	var callback := _pending
	_pending = Callable()
	if callback.is_valid():
		callback.call()


func _complete_now() -> void:
	_cancel_tween()
	_busy = true
	_invoke_pending()
	_finish_fade()


func _on_setting_changed(key: String, value: Variant) -> void:
	if key == "reduce_ui_motion" and value and _tween != null:
		if _busy or _overlay.mouse_filter == Control.MOUSE_FILTER_STOP:
			_complete_now()
		else:
			_cancel_tween()
			_overlay.color.a = 1.0


func _cancel_tween() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null
	_busy = false


func _finish_fade() -> void:
	_tween = null
	_busy = false
	if is_instance_valid(_overlay):
		_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay.color.a = 0.0
		_overlay.hide()


func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_setting_changed):
		EventBus.settings_changed.disconnect(_on_setting_changed)
	_pending = Callable()
	_cancel_tween()
	_finish_fade()
