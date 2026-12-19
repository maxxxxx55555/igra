extends Control
## Captions (docs/A11Y_PLAN.md). With Subtitles on, the Keeper's lines (a caption of the Keeper's log, an examined note, a broadcast) are
## also drawn in a bar above the quick slots; with Sound Cues on, the sounds the game makes get a bracketed line, and the loud ones a flash at the
## screen edge. Subtitle Size, Subtitle Background and Subtitle Color style the bar; Reduce Flash holds the flash back.

const SIZES: Array[int] = [18, 24, 32]
const BG_ALPHA: Array[float] = [0.0, 0.5, 1.0]
const COLORS: Array[Color] = [ThemeProvider.COLOR_CAPTION_WHITE, Color("#e6cf6e"), Color("#7fc4d9")]  # white (bone), yellow, cyan: lifted from the palette
const INK := ThemeProvider.COLOR_BG_PANEL
const FLASH_COLOR := ThemeProvider.COLOR_AMBER
const FLASH_EDGE_PX: int = 10
const FLASH_ALPHA: float = 0.55
const FLASH_SEC: float = 0.45
const HOLD_BASE_SEC: float = 1.5
const HOLD_PER_CHAR_SEC: float = 0.06
const HOLD_MIN_SEC: float = 2.5
const HOLD_MAX_SEC: float = 8.0
const CUE_REPEAT_MSEC: int = 1500  # the same cue is not captioned again inside this
const BAR_MAX_W: float = 1000.0
const BAR_BOTTOM_PX: float = -300.0  # above the quick slots, the tutorial hint and the notice line
const PAD := Vector2(16.0, 8.0)

var _bar: PanelContainer
var _label: Label
var _edge: Panel
var _hold: Timer
var _flash_tween: Tween
var _subscriptions: Dictionary[Signal, Callable] = {}
var _last_cue_msec: Dictionary = {}

func _enter_tree() -> void:
	if is_instance_valid(_hold):
		_connect_sources()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_edge = Panel.new()
	_edge.name = "CueEdge"
	_edge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rim := StyleBoxFlat.new()
	rim.draw_center = false
	rim.border_color = FLASH_COLOR
	rim.set_border_width_all(FLASH_EDGE_PX)
	_edge.add_theme_stylebox_override("panel", rim)
	_edge.modulate.a = 0.0
	add_child(_edge)
	_bar = PanelContainer.new()
	_bar.name = "Bar"
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_bar.offset_top = BAR_BOTTOM_PX
	_bar.offset_bottom = BAR_BOTTOM_PX
	_bar.visible = false
	add_child(_bar)
	_bar.resized.connect(_position_bar)
	_label = Label.new()
	_label.add_theme_constant_override("line_spacing", 4)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.add_child(_label)
	_hold = Timer.new()
	_hold.one_shot = true
	_hold.ignore_time_scale = true
	resized.connect(_resize_line)
	_hold.process_mode = Node.PROCESS_MODE_ALWAYS
	_hold.timeout.connect(_advance_page)
	add_child(_hold)
	_connect_sources()


func _connect_sources() -> void:
	# LocalizationManager is registered after UIManager.
	EventBus.toast_requested.connect(_on_toast)
	EventBus.examine_text.connect(say)
	EventBus.voice_line.connect(say)
	EventBus.player_detected.connect(_on_detected)
	EventBus.boss_spawned.connect(_on_boss)
	_subscriptions[EventBus.toast_requested] = _on_toast
	_subscriptions[EventBus.examine_text] = say
	_subscriptions[EventBus.voice_line] = say
	_subscriptions[EventBus.player_detected] = _on_detected
	_subscriptions[EventBus.boss_spawned] = _on_boss
	_subscribe(EventBus.enemy_attack, func(_damage: int) -> void: cue(&"SND_STRIKE", true))
	_subscribe(EventBus.hallucination_heard, cue.bind(&"SND_WHISPER", true))
	_subscribe(EventBus.light_disrupted, cue.bind(&"SND_FLICKER"))
	_subscribe(EventBus.flashlight_depleted, cue.bind(&"SND_BATTERY_DEAD"))
	_subscribe(EventBus.district_restored, func(_id: StringName, _stage: int) -> void: cue(&"SND_GRID_ON"))
	_subscribe(EventBus.settings_changed, _on_setting_changed)
	_connect_language.call_deferred()


func _on_toast(text: String, type: String) -> void:
	if type == "caption":
		say(text)


func _on_detected(_id: StringName) -> void:
	cue(&"SND_NOTICED", true)


func _on_boss() -> void:
	cue(&"SND_ROAR", true)


func _subscribe(source: Signal, callback: Callable) -> void:
	if not _subscriptions.has(source):
		source.connect(callback)
		_subscriptions[source] = callback


func _connect_language() -> void:
	if is_inside_tree() and is_instance_valid(LocalizationManager):
		_subscribe(LocalizationManager.language_changed, _clear.unbind(1))


func _exit_tree() -> void:
	for source: Signal in _subscriptions:
		if is_instance_valid(source.get_object()) and source.is_connected(_subscriptions[source]):
			source.disconnect(_subscriptions[source])
	_subscriptions.clear()
	_clear()
	_last_cue_msec.clear()


func _stop_flash() -> void:
	if is_instance_valid(_flash_tween):
		_flash_tween.kill()
	_flash_tween = null


## A line the Keeper says. Nothing shows with Subtitles off.
func say(text: String) -> void:
	if bool(SettingsManager.get_setting("subtitles", false)) and not text.strip_edges().is_empty():
		_show(text)

## A sound the game makes, as a bracketed line (the locale string carries the brackets). `loud` also flashes the screen edge.
func cue(key: StringName, loud: bool = false) -> void:
	if not bool(SettingsManager.get_setting("sound_cues", false)):
		return
	var now: int = Time.get_ticks_msec()
	if now - int(_last_cue_msec.get(key, -CUE_REPEAT_MSEC)) < CUE_REPEAT_MSEC:
		return
	if _last_cue_msec.size() >= 32:
		_last_cue_msec.erase(_last_cue_msec.keys()[0])
	_last_cue_msec[key] = now
	_show(LocalizationManager.t(String(key)))
	if loud and not bool(SettingsManager.get_setting("reduce_flash", false)) and not bool(SettingsManager.get_setting("reduce_ui_motion", false)):
		_stop_flash()
		_edge.modulate.a = FLASH_ALPHA
		_flash_tween = create_tween().set_ignore_time_scale(true)
		_flash_tween.tween_property(_edge, "modulate:a", 0.0, FLASH_SEC)

func shown_text() -> String:
	return _label.text if _bar.visible else ""

func flash_alpha() -> float:
	return _edge.modulate.a

func _show(line: String) -> void:
	if not is_inside_tree():
		return
	_style()
	_label.lines_skipped = 0
	_label.text = line
	_resize_line()
	_bar.visible = true
	_position_bar.call_deferred()
	_hold.start(clampf(HOLD_BASE_SEC + HOLD_PER_CHAR_SEC * line.length(), HOLD_MIN_SEC, HOLD_MAX_SEC))

func _advance_page() -> void:
	var next := _label.lines_skipped + _label.max_lines_visible
	if next >= _label.get_line_count():
		_bar.hide()
		return
	_label.lines_skipped = next
	_hold.start()


func _resize_line() -> void:
	var line := _label.text
	var font: Font = _label.get_theme_font("font")
	var px: float = font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, _label.get_theme_font_size("font_size")).x
	var inset := UiScale.insets(size)
	# Keep the centred caption clear of the left toast column and right action buttons.
	var usable := size.x - inset.x - inset.z
	var gutter := minf(384.0, maxf(0.0, (usable - 320.0) * 0.5))
	var safe_width := clampf(usable - 2.0 * (gutter + PAD.x), 1.0, BAR_MAX_W)
	var height := size.y + BAR_BOTTOM_PX - inset.w - inset.y - 174.0 - PAD.y * 2.0
	var line_height := font.get_height(_label.get_theme_font_size("font_size")) + _label.get_theme_constant("line_spacing")
	_label.max_lines_visible = clampi(floori(height / maxf(line_height, 1.0)), 1, 4)
	_label.custom_minimum_size.x = minf(px + 4.0, safe_width)
	_bar.reset_size()
	_position_bar()

## Text wrapping can change the bar's minimum height one layout pass later.
func _position_bar() -> void:
	if not is_inside_tree():
		return
	var inset := UiScale.insets(size)
	var bottom := size.y + BAR_BOTTOM_PX - inset.w
	_bar.position = Vector2((size.x + inset.x - inset.z - _bar.size.x) * 0.5, maxf(inset.y + 174.0, bottom - _bar.size.y))


## Size, background and color are read as the line is shown, so a change in Settings reaches the next line.
func _style() -> void:
	var size_pick: int = clampi(int(SettingsManager.get_setting("subtitle_size", 1)), 0, SIZES.size() - 1)
	var bg_pick: int = clampi(int(SettingsManager.get_setting("subtitle_bg", 1)), 0, BG_ALPHA.size() - 1)
	var color_pick: int = clampi(int(SettingsManager.get_setting("subtitle_color", 0)), 0, COLORS.size() - 1)
	_label.add_theme_font_size_override("font_size", SIZES[size_pick])
	_label.add_theme_color_override("font_color", COLORS[color_pick])
	_label.add_theme_color_override("font_outline_color", INK)
	_label.add_theme_constant_override("outline_size", 6 if bg_pick == 0 else 2)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(INK, BG_ALPHA[bg_pick])
	box.set_corner_radius_all(12)
	box.content_margin_left = PAD.x
	box.content_margin_right = PAD.x
	box.content_margin_top = PAD.y
	box.content_margin_bottom = PAD.y
	_bar.add_theme_stylebox_override("panel", box)

func _on_setting_changed(key: String, _value: Variant) -> void:
	if key in ["reduce_ui_motion", "reduce_flash"] and _value:
		_stop_flash()
		_edge.modulate.a = 0.0
	elif key in ["subtitle_size", "subtitle_bg", "subtitle_color"] and _bar.visible:
		_style()
		_resize_line()
	elif key == "subtitles" or key == "sound_cues":
		_clear()

func _clear() -> void:
	_last_cue_msec.clear()
	if is_instance_valid(_hold):
		_hold.stop()
	if is_instance_valid(_bar):
		_bar.hide()
	_stop_flash()
	if is_instance_valid(_edge):
		_edge.modulate.a = 0.0
