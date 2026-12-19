extends CanvasLayer
## One transition owns the curtain through its callback and reveal.
const DEFAULT_DURATION := 0.35

var _overlay: ColorRect
var _busy := false
var _tween: Tween
var _pending := Callable()
var _cover_only := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 100
	_overlay = ColorRect.new()
	_overlay.color = Color(ThemeProvider.COLOR_BG_DARK, 0.0)
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_finish_fade()
	# EventBus is registered after the curtain.
	_watch_settings.call_deferred()

func _watch_settings() -> void:
	if is_inside_tree() and not EventBus.settings_changed.is_connected(_on_setting_changed):
		EventBus.settings_changed.connect(_on_setting_changed)

func _instant(duration: float) -> bool:
	return not is_finite(duration) or duration <= 0.0 or bool(SettingsManager.get_setting("reduce_ui_motion", false))

func _start() -> void:
	_cancel_tween()
	_overlay.show()
	_tween = create_tween().set_ignore_time_scale(true).set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)

func fade_to(callback: Callable, duration: float = DEFAULT_DURATION) -> void:
	if _busy or not is_inside_tree() or not is_instance_valid(_overlay) or not callback.is_valid():
		return
	_busy = true
	_pending = callback
	_cover_only = false
	if _instant(duration):
		_cancel_tween()
		_invoke()
		_finish_fade()
		return
	_start()
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_tween.tween_property(_overlay, "color:a", 1.0, duration).set_ease(Tween.EASE_IN)
	_tween.tween_callback(_invoke)
	_tween.tween_property(_overlay, "color:a", 0.0, duration).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(_finish_fade)

func _invoke() -> void:
	var callback := _pending
	_pending = Callable()
	if callback.is_valid():
		callback.call()

func fade_in(duration: float = DEFAULT_DURATION) -> void:
	if _busy or not is_inside_tree() or not is_instance_valid(_overlay):
		return
	_cover_only = false
	if _instant(duration):
		_cancel_tween()
		_finish_fade()
		return
	_start()
	_overlay.color.a = 1.0
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_tween.tween_property(_overlay, "color:a", 0.0, duration).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(_finish_fade)

func fade_out(duration: float = DEFAULT_DURATION) -> void:
	if _busy or not is_inside_tree() or not is_instance_valid(_overlay):
		return
	_cover_only = true
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _instant(duration):
		_cancel_tween()
		_overlay.show()
		_overlay.color.a = 1.0
		return
	_start()
	_tween.tween_property(_overlay, "color:a", 1.0, duration).set_ease(Tween.EASE_IN)

func _on_setting_changed(key: String, value: Variant) -> void:
	if key != "reduce_ui_motion" or not value or _tween == null:
		return
	_cancel_tween()
	if _cover_only:
		_overlay.color.a = 1.0
		return
	_invoke()
	_finish_fade()

func _cancel_tween() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null

func _finish_fade() -> void:
	_tween = null
	_busy = false
	_cover_only = false
	_pending = Callable()
	if is_instance_valid(_overlay):
		_overlay.color.a = 0.0
		_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay.hide()

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.settings_changed.is_connected(_on_setting_changed):
		EventBus.settings_changed.disconnect(_on_setting_changed)
	_cancel_tween()
	_finish_fade()
