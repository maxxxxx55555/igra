extends Control

@export var enable_radio: bool = true

const TUNING := preload("res://assets/audio/ambience/district_details/police_radio_static.ogg")

const CHANNELS := [
	{"key": "RADIO_EMERGENCY1", "name_tr": "RADIO_EMERGENCY1", "transcript_tr": "RADIO_TRANSCRIPT_E1", "duration": 90.0, "coords": null},
	{"key": "RADIO_EMERGENCY2", "name_tr": "RADIO_EMERGENCY2", "transcript_tr": "RADIO_TRANSCRIPT_E2", "duration": 103.0, "coords": Vector2(137, 89)},
	{"key": "RADIO_MILITARY", "name_tr": "RADIO_MILITARY", "transcript_tr": "RADIO_TRANSCRIPT_MIL", "duration": 75.0, "coords": null},
	{"key": "RADIO_UNKNOWN", "name_tr": "RADIO_UNKNOWN", "transcript_tr": "RADIO_TRANSCRIPT_UNK", "duration": 120.0, "coords": null},
	{"key": "RADIO_DISTRESS", "name_tr": "RADIO_DISTRESS", "transcript_tr": "RADIO_TRANSCRIPT_SOS", "duration": 65.0, "coords": Vector2(203, 56)},
]

## World-bible broadcasts (content/world/radio_transcripts.json), unlocked
## by district/stage reveal - appended to the fixed demo channels above.
var _channels: Array = []

var _selected_idx: int = -1
var _is_playing: bool = false
var _play_time: float = 0.0
var _duration: float = 0.0
var _buttons: Array[Button] = []
var _bars: Array[ColorRect] = []
var _channel_name: Label
var _time_label: Label
var _transcript_label: Label
var _coords_label: Label
var _stop: Button
var _tuning: AudioStreamPlayer
var _reader: ScrollContainer
var _reduce_motion: bool = false

func _ready() -> void:
	set_process(false)
	if not enable_radio:
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = CraftThemeBridge.build()
	_channels = CHANNELS.duplicate()
	for t in WorldBible.get_revealed_radio_transcripts():
		var keys: Dictionary = t.get("i18n_keys", {})
		_channels.append({
			"key": String(t.get("id", "")),
			"name_tr": String(keys.get("title", "")),
			"transcript_tr": String(keys.get("text", "")),
			"duration": 60.0,
			"coords": null,
		})
	_build_ui()

	visibility_changed.connect(_on_visibility)
	LocalizationManager.language_changed.connect(_on_language_changed)
	EventBus.district_entered.connect(_on_district)
	EventBus.game_state_changed.connect(_on_state)
	_on_language_changed(LocalizationManager.current_lang)

func _exit_tree() -> void:
	_stop_playback()
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)
	if is_instance_valid(EventBus):
		if EventBus.district_entered.is_connected(_on_district):
			EventBus.district_entered.disconnect(_on_district)
		if EventBus.game_state_changed.is_connected(_on_state):
			EventBus.game_state_changed.disconnect(_on_state)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_stop_playback()

func _on_visibility() -> void:
	if not is_visible_in_tree():
		_stop_playback()

func _on_district(_district: StringName) -> void:
	_stop_playback()

func _on_state(state: int) -> void:
	if state in [GameManager.GameState.MENU, GameManager.GameState.DEAD, GameManager.GameState.WIN]:
		_stop_playback()

func _label(parent: Control, color: Color, font_size: int) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label

func _action(parent: Control, callback: Callable) -> Button:
	var button := Button.new()
	CraftThemeBridge.prepare_action(button)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _build_ui() -> void:
	# The shared card owns the title and close action. Leave a gutter
	# above that action, even when the right column wraps in Russian.
	var columns := HBoxContainer.new()
	add_child(columns)
	columns.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	columns.offset_bottom = -12.0
	columns.add_theme_constant_override("separation", 12)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 202.0
	scroll.follow_focus = true
	columns.add_child(scroll)
	var rows := CraftThemeBridge.rail_list(scroll)
	for i in _channels.size():
		var channel := _action(rows, _select_channel.bind(i))
		channel.toggle_mode = true
		channel.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_buttons.append(channel)

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(panel)
	var receiver := VBoxContainer.new()
	receiver.add_theme_constant_override("separation", 8)
	panel.add_child(receiver)
	_channel_name = _label(receiver, ThemeProvider.COLOR_AMBER, ThemeProvider.FONT_SIZE_BUTTON)
	_channel_name.add_theme_font_override("font", ThemeProvider.heading_font())
	var scope := PanelContainer.new()
	var housing := StyleBoxFlat.new()
	housing.bg_color = ThemeProvider.COLOR_BG_DARK
	housing.border_color = ThemeProvider.COLOR_BORDER
	housing.set_border_width_all(1)
	housing.set_content_margin_all(4)
	scope.add_theme_stylebox_override("panel", housing)
	receiver.add_child(scope)
	var waveform := HBoxContainer.new()
	waveform.custom_minimum_size.y = 32.0
	waveform.add_theme_constant_override("separation", 4)
	scope.add_child(waveform)
	for i in 14:
		var bar := ColorRect.new()
		bar.color = ThemeProvider.COLOR_AMBER if i % 3 else ThemeProvider.COLOR_AMBER_DIM
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.custom_minimum_size.y = 2.0
		waveform.add_child(bar)
		_bars.append(bar)
	_time_label = _label(receiver, ThemeProvider.COLOR_CAPTION_WHITE, ThemeProvider.FONT_SIZE_SMALL)
	_time_label.add_theme_font_override("font", ThemeProvider.mono_font())
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_reader = ScrollContainer.new()
	_reader.follow_focus = true
	_reader.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_reader.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var paper := housing.duplicate() as StyleBoxFlat
	paper.set_content_margin_all(12)
	paper.set_border_width_all(0)
	paper.border_width_left = 2
	paper.border_color = ThemeProvider.COLOR_AMBER_DIM
	_reader.add_theme_stylebox_override("panel", paper)
	receiver.add_child(_reader)
	_transcript_label = _label(_reader, ThemeProvider.COLOR_TEXT, ThemeProvider.FONT_SIZE_BODY)
	_transcript_label.add_theme_constant_override("line_spacing", 4)
	_coords_label = _label(receiver, ThemeProvider.COLOR_TEXT_DIM, ThemeProvider.FONT_SIZE_SMALL)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	receiver.add_child(actions)
	_stop = _action(actions, _stop_playback)
	_stop.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_stop.custom_minimum_size = Vector2(200, 48)
	actions.alignment = BoxContainer.ALIGNMENT_CENTER

	# Broadcasts supply transcripts, not recorded dialogue. The receiver
	# owns only the short tuning cue, never another screen's voice bus.
	_tuning = AudioStreamPlayer.new()
	_tuning.stream = TUNING
	_tuning.bus = &"SFX"
	_tuning.volume_db = -18.0
	add_child(_tuning)

func _on_language_changed(_language: String) -> void:
	var title := get_node_or_null("../../Title") as Label
	if title != null:
		title.text = LocalizationManager.t("RADIO_CHANNELS")
	for i in _buttons.size():
		_buttons[i].text = LocalizationManager.t(_channels[i].name_tr)
	_stop.text = LocalizationManager.t("RADIO_STOP")
	_refresh_receiver()

func _refresh_receiver() -> void:
	for i in _buttons.size():
		_buttons[i].set_pressed_no_signal(i == _selected_idx)
		ThemeProvider.style_control(_buttons[i], &"row", i == _selected_idx)
	_stop.disabled = not _is_playing
	_update_clock()
	if _selected_idx < 0:
		_channel_name.text = LocalizationManager.t("RADIO_CHANNELS")
		_transcript_label.text = ""
		_coords_label.text = ""
		return
	var channel: Dictionary = _channels[_selected_idx]
	_channel_name.text = LocalizationManager.t(channel.name_tr)
	_transcript_label.text = LocalizationManager.t(channel.transcript_tr)
	_coords_label.text = ""
	if channel.coords != null:
		_coords_label.text = "%s: %d / %d" % [LocalizationManager.t("RADIO_COORDINATES"), channel.coords.x, channel.coords.y]

func _select_channel(idx: int) -> void:
	if idx < 0 or idx >= _channels.size() or not is_visible_in_tree():
		return
	_stop_playback()
	_selected_idx = idx
	_duration = float(_channels[idx].duration)
	_is_playing = true
	_reduce_motion = SettingsManager.get_setting("reduce_ui_motion", false)
	_reader.scroll_vertical = 0
	_refresh_receiver()
	if MusicManager._audio_unlocked and is_instance_valid(AudioManager) and AudioManager.ensure_voice_slot():
		_tuning.play()
	set_process(true)
	EventBus.voice_line.emit(_transcript_label.text)

func _stop_playback() -> void:
	_is_playing = false
	_play_time = 0.0
	set_process(false)
	if is_instance_valid(_tuning):
		_tuning.stop()
	if is_instance_valid(_stop):
		_stop.disabled = true
		_update_clock()
	for bar in _bars:
		if is_instance_valid(bar):
			bar.custom_minimum_size.y = 2.0

func _process(delta: float) -> void:
	if not _is_playing or not is_finite(delta) or delta <= 0.0:
		return
	var previous := _play_time
	_play_time = minf(_duration, previous + minf(delta, 0.25))
	if _play_time >= _duration:
		_stop_playback()
		_play_time = _duration
		_update_clock()
		return
	if int(previous) != int(_play_time):
		_update_clock()
	if not _reduce_motion and int(previous * 12.0) != int(_play_time * 12.0):
		for i in _bars.size():
			var level := absf(sin(_play_time * 5.0 + i * 1.7))
			_bars[i].custom_minimum_size.y = 4.0 + lerpf(level, randf(), EMAnomalyDirector.radar) * 24.0

func _update_clock() -> void:
	_time_label.text = _format_time(_play_time) + " / " + _format_time(_duration)

func _format_time(t: float) -> String:
	return "%02d:%02d" % [int(t) / 60, int(t) % 60]
