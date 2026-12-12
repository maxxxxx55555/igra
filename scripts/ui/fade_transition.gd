extends CanvasLayer
## FadeTransition — автозагрузка. Чёрный fade-out → callback → fade-in.
## Использование: FadeTransition.fade_to(callable, duration)

const DEFAULT_DURATION := 0.35

var _overlay: ColorRect
var _busy: bool = false
var _tween: Tween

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

func fade_to(callback: Callable, duration: float = DEFAULT_DURATION) -> void:
	if _busy or not is_inside_tree() or not is_instance_valid(_overlay) or not callback.is_valid():
		return
	_cancel_tween()
	_busy = true
	_overlay.show()
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_tween = create_tween()
	_tween.tween_property(_overlay, "color", Color(0, 0, 0, 1.0), duration).set_ease(Tween.EASE_IN)
	_tween.tween_callback(func() -> void:
		if callback.is_valid():
			callback.call())
	_tween.tween_property(_overlay, "color", Color(0, 0, 0, 0.0), duration).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(_finish_fade)


func fade_in(duration: float = DEFAULT_DURATION) -> void:
	if not is_inside_tree() or not is_instance_valid(_overlay):
		return
	_cancel_tween()
	_overlay.show()
	_overlay.color = Color(0, 0, 0, 1.0)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_tween = create_tween()
	_tween.tween_property(_overlay, "color", Color(0, 0, 0, 0.0), duration).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(_finish_fade)


func fade_out(duration: float = DEFAULT_DURATION) -> void:
	if not is_inside_tree() or not is_instance_valid(_overlay):
		return
	_cancel_tween()
	_overlay.show()
	_tween = create_tween()
	_tween.tween_property(_overlay, "color", Color(0, 0, 0, 1.0), duration).set_ease(Tween.EASE_IN)


func _cancel_tween() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null
	_busy = false


func _finish_fade() -> void:
	_busy = false
	if is_instance_valid(_overlay):
		_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay.hide()


func _exit_tree() -> void:
	_cancel_tween()
	_finish_fade()
