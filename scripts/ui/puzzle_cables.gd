extends Control

signal puzzle_solved
signal puzzle_failed

@export var enable_cable_puzzle: bool = true

const SNAP := preload("res://assets/audio/sfx/interact/cable_connect.ogg")
const RELAY := preload("res://assets/audio/menu_canon/sfx_lamp_relay_ignite.ogg")
const SOURCE_COLORS := [
	ThemeProvider.COLOR_DANGER, ThemeProvider.COLOR_TEXT,
	ThemeProvider.COLOR_AMBER, ThemeProvider.COLOR_TEXT_DIM
]
# Upper stud index -> lower socket index. Crossovers increase with each bank.
const LEVELS := [[0, 1], [1, 0, 2], [2, 0, 1, 3], [2, 3, 1, 0]]
const TERMINAL_RADIUS := UiScale.MIN_TOUCH * 0.5
const SIDEBAR := 164.0

var _current_level := 0
var _attempts := 5
var _connections: Dictionary = {}
var _selected_source := -1
var _hint_source := -1
var _attempt_label: Label
var _reset_button: Button
var _solved := false


func _ready() -> void:
	if not enable_cable_puzzle:
		return
	_attempt_label = Label.new()
	_attempt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_attempt_label.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	_attempt_label.add_theme_font_size_override("font_size", 16)
	add_child(_attempt_label)
	_reset_button = Button.new()
	_reset_button.custom_minimum_size = Vector2(144, 48)
	_reset_button.add_theme_font_size_override("font_size", 16)
	_reset_button.pressed.connect(_reset)
	add_child(_reset_button)
	resized.connect(_layout)
	LocalizationManager.language_changed.connect(_refresh)
	_layout()
	_reset()


func _layout() -> void:
	_attempt_label.size = Vector2(SIDEBAR, 48)
	_attempt_label.position = Vector2(size.x - SIDEBAR, size.y * 0.5 - 54)
	_reset_button.position = Vector2(size.x - SIDEBAR + 10, size.y * 0.5 + 4)
	queue_redraw()


func _refresh(_language: String = "") -> void:
	_reset_button.text = LocalizationManager.t("CABLE_RESET")
	var status := LocalizationManager.t("CABLE_ATTEMPTS") + ": " + str(_attempts)
	if _attempts == 0:
		status = LocalizationManager.t("CABLE_SHORT_CIRCUIT")
	elif _solved:
		status = LocalizationManager.t("CABLE_SUCCESS")
	_attempt_label.text = "%d / %d\n%s" % [_current_level + 1, LEVELS.size(), status]
	queue_redraw()


func _reset() -> void:
	_attempts = 5
	_connections.clear()
	_selected_source = -1
	_hint_source = -1
	_refresh()


func _point(index: int, socket: bool) -> Vector2:
	var count: int = LEVELS[_current_level].size()
	var spacing := minf(84.0, (size.x - SIDEBAR) / count)
	var offset := minf(76.0, size.y * 0.5 - 28.0)
	return Vector2((size.x - SIDEBAR) * 0.5 + (index - (count - 1) * 0.5) * spacing,
			size.y * 0.5 + (offset if socket else -offset))


func _draw() -> void:
	if not enable_cable_puzzle:
		return
	var bank: Array = LEVELS[_current_level]
	var face := Rect2(Vector2.ZERO, Vector2(size.x - SIDEBAR, size.y)).grow(-2)
	draw_rect(face, ThemeProvider.COLOR_BG_PANEL)
	draw_rect(face, ThemeProvider.COLOR_BORDER, false, 2.0)
	for pin: int in _connections:
		var start := _point(pin, false)
		var end := _point(bank[pin], true)
		draw_line(start, end, ThemeProvider.COLOR_BG_DARK, 9.0, true)
		draw_line(start, end, SOURCE_COLORS[pin], 4.0, true)
	for pin: int in bank.size():
		for socket: bool in [false, true]:
			var center := _point(bank[pin] if socket else pin, socket)
			var ink: Color = SOURCE_COLORS[pin]
			draw_circle(center, 20, ThemeProvider.COLOR_IRON)
			draw_arc(center, 16, 0, TAU, 36, ink, 3.0, true)
			draw_circle(center, 11, ThemeProvider.COLOR_BG_DARK if socket and not _connections.has(pin) else ink)
			# Matching punch marks keep terminals readable without colour.
			for mark in pin + 1:
				var dot := center + Vector2((mark - pin * 0.5) * 4, 0)
				draw_circle(dot, 1.5, ThemeProvider.COLOR_TEXT if socket and not _connections.has(pin) else ThemeProvider.COLOR_BG_DARK)
			if pin == _hint_source or (not socket and pin == _selected_source):
				draw_arc(center, 23, 0, TAU, 40, ThemeProvider.COLOR_AMBER, 2.0, true)


func _gui_input(event: InputEvent) -> void:
	if not enable_cable_puzzle or _solved or _attempts <= 0:
		return
	if event is InputEventScreenTouch:
		if not event.pressed or event.canceled:
			return
	elif event is InputEventMouseButton:
		if not event.pressed or event.button_index != MOUSE_BUTTON_LEFT or event.device == InputEvent.DEVICE_ID_EMULATION:
			return
	else:
		return
	var bank: Array = LEVELS[_current_level]
	for pin: int in bank.size():
		if _connections.has(pin):
			continue
		if _point(pin, false).distance_to(event.position) <= TERMINAL_RADIUS:
			accept_event()
			_hint_source = -1
			_selected_source = pin
			queue_redraw()
			return
		if _selected_source >= 0 and _point(bank[pin], true).distance_to(event.position) <= TERMINAL_RADIUS:
			accept_event()
			_connect_socket(pin)
			return


func _connect_socket(pin: int) -> void:
	var correct := pin == _selected_source
	_selected_source = -1
	_hint_source = -1
	if not correct:
		_spend_attempt()
		return
	_connections[pin] = true
	AudioManager.play_sfx(SNAP, -5.0)
	if _connections.size() == LEVELS[_current_level].size():
		AudioManager.play_sfx(RELAY, -6.0)
		if _current_level + 1 < LEVELS.size():
			_current_level += 1
			_reset()
			return
		_solved = true
		_reset_button.disabled = true
		_refresh()
		puzzle_solved.emit()
		return
	queue_redraw()


func _spend_attempt() -> void:
	_attempts -= 1
	_refresh()
	if _attempts == 0:
		puzzle_failed.emit()
	else:
		EventBus.toast_requested.emit(LocalizationManager.t("CABLE_FAIL"), "info")


func show_hint() -> void:
	if not enable_cable_puzzle or _solved or _hint_source >= 0 or _attempts <= 1:
		return
	if _selected_source < 0:
		for pin in LEVELS[_current_level].size():
			if not _connections.has(pin):
				_selected_source = pin
				break
	_hint_source = _selected_source
	_attempts -= 1
	_refresh()
