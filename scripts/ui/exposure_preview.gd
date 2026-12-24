extends Control
## Reference ramp works even from the main menu, with no 3D world loaded.
const STEPS := [0.0, 0.055, 0.105, 0.18, 0.30, 0.50, 0.75, 1.0]

func _ready() -> void:
	name = "ExposurePreview"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size.y = 32
	EventBus.settings_changed.connect(_on_setting)

func _on_setting(key: String, _value: Variant) -> void:
	if key == "brightness":
		queue_redraw()

static func swatch(index: int, gain: float) -> Color:
	var v := clampf(STEPS[index] * gain, 0.0, 1.0)
	return Color(v, v, v)

func _draw() -> void:
	var gain: float = SettingsManager.get_setting("brightness", 1.0)
	var width := size.x / STEPS.size()
	for i in STEPS.size():
		draw_rect(Rect2(width * i, 0, width, size.y), swatch(i, gain))
	draw_line(Vector2(width, size.y), Vector2(width * 2, size.y), ThemeProvider.COLOR_SODIUM, 2.0)
