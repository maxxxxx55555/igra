extends Control
## Visual fog/rain layer only: the weather state and its audio live in WeatherSystem and are never touched here.
## Suppressed on the Low graphics tier (the rain_lens.gd pattern): hidden, with no drawing or ticking work, and it
## reacts live to a tier change. UIManager no longer drives its visibility - this overlay owns it (game state + tier).
const _GOLDEN_X: float = 0.61803398875
const _PLASTIC_Y: float = 0.75487766625

var _fog: float = 0.0
var _rain: float = 0.0
var _t: float = 0.0
var _tier: int = 2
var _viewport: Viewport = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport = get_viewport()
	if _viewport != null and not _viewport.size_changed.is_connected(_sync_bounds):
		_viewport.size_changed.connect(_sync_bounds)
	_sync_bounds()
	_tier = int(SettingsManager.get_setting("graphics_tier", 2))
	EventBus.weather_changed.connect(_on_weather)
	EventBus.settings_changed.connect(_on_settings_changed)
	EventBus.game_state_changed.connect(_on_game_state)
	_sync_visibility()

func _exit_tree() -> void:
	if is_instance_valid(_viewport) and _viewport.size_changed.is_connected(_sync_bounds):
		_viewport.size_changed.disconnect(_sync_bounds)
	_viewport = null
	if not is_instance_valid(EventBus):
		return
	if EventBus.weather_changed.is_connected(_on_weather):
		EventBus.weather_changed.disconnect(_on_weather)
	if EventBus.settings_changed.is_connected(_on_settings_changed):
		EventBus.settings_changed.disconnect(_on_settings_changed)
	if EventBus.game_state_changed.is_connected(_on_game_state):
		EventBus.game_state_changed.disconnect(_on_game_state)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		queue_redraw()

func _sync_bounds() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if visible:
		queue_redraw()

func _on_settings_changed(key: String, value: Variant) -> void:
	if key == "graphics_tier":
		_tier = int(value)
		_sync_visibility()

func _on_game_state(_state: int) -> void:
	_sync_visibility()

func _sync_visibility() -> void:
	visible = _tier > 0 and GameManager.is_playing()
	set_process(visible and (_fog > 0.0 or _rain > 0.0))
	if visible:
		queue_redraw()

func _on_weather(_w: int, _name: String, fog: float, rain: float) -> void:
	_fog = fog
	_rain = rain
	set_process(visible and (_fog > 0.0 or _rain > 0.0))
	if visible:
		queue_redraw()

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

## Low-discrepancy normalized streak origin across the full viewport rect, independent of aspect ratio or rain intensity.
static func streak_point(index: int, rect_size: Vector2, t: float) -> Vector2:
	var span_x := maxf(rect_size.x, 1.0) + 40.0
	var span_y := maxf(rect_size.y, 1.0) + 60.0
	var u := fposmod(float(index) * _GOLDEN_X + 0.17 + (t * 600.0) / span_x, 1.0)
	var v := fposmod(float(index) * _PLASTIC_Y + 0.31 + (t * 1400.0) / span_y, 1.0)
	return Vector2(u * span_x - 20.0, v * span_y - 30.0)

func _draw() -> void:
	if not visible or self_modulate.a <= 0.0:  # muted by street_wetness.gd in DARK: a clear full-screen rect still costs a draw
		return
	var area_size := size if (size.x > 1.0 and size.y > 1.0) else get_viewport_rect().size
	var r := Rect2(Vector2.ZERO, area_size)
	if _fog > 0.0:
		draw_rect(r, Color(0.05, 0.06, 0.08, _fog * 0.8))
	if _rain > 0.0:
		var count := int(40 * _rain)
		var col := Color(0.7, 0.8, 0.95, 0.25 * _rain)
		for i in count:
			var pt := streak_point(i, r.size, _t)
			draw_line(pt, pt + Vector2(-6.0, 24.0), col, 1.0)