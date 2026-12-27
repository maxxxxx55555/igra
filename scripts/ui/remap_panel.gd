extends CanvasLayer
## The Key Bindings dialog of the Settings screen (a layer of its own, like the reset confirmation): one row per action; a click on the key
## waits for the next key press (Escape cancels); a key another action holds swaps places with this one. Choices go to the setting "keybinds".

const _InputRemap := preload("res://scripts/systems/input_remap.gd")
const _Sheet := preload("res://scripts/ui/terminal_layout.gd")
const DIALOG_MIN := Vector2(520.0, 520.0)
const LIST_MIN_H: float = 380.0
const KEY_BUTTON_W: float = 170.0

var _waiting: StringName = &""
var _buttons: Dictionary = {}
var _labels: Dictionary[StringName, Label] = {}
var _title: Label
var _reset_button: Button
var _back: Button
var _previous_focus: Control

func _ready() -> void:
	_previous_focus = get_viewport().gui_get_focus_owner()
	layer = 130
	process_mode = Node.PROCESS_MODE_ALWAYS
	var dim := ColorRect.new()
	dim.color = UnslopThemeStyler.UIWindowFrame.BACKDROP
	dim.theme = CraftThemeBridge.build()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var panel := PanelContainer.new()
	panel.name = "Dialog"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = DIALOG_MIN
	dim.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	var title := Label.new()
	_title = title
	box.add_child(title)
	UnslopThemeStyler.UIWindowFrame.apply(panel, title)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = LIST_MIN_H
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	var rows := GridContainer.new()
	rows.columns = 2
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("v_separation", 8)
	scroll.add_child(rows)
	for action: StringName in _InputRemap.LABELS:
		var label := Label.new()
		_labels[action] = label
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rows.add_child(label)
		var key_button := Button.new()
		key_button.name = String(action)
		key_button.custom_minimum_size = Vector2(KEY_BUTTON_W, UiScale.min_touch())
		key_button.focus_mode = Control.FOCUS_ALL
		key_button.pressed.connect(_wait_for.bind(action))
		rows.add_child(key_button)
		_buttons[action] = key_button
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	box.add_child(foot)
	var reset := Button.new()
	reset.name = "Reset"
	reset.custom_minimum_size.y = UiScale.min_touch()
	_reset_button = reset
	reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset.focus_mode = Control.FOCUS_ALL
	reset.pressed.connect(_reset)
	foot.add_child(reset)
	var back := Button.new()
	back.name = "Back"
	back.custom_minimum_size.y = UiScale.min_touch()
	_back = back
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.focus_mode = Control.FOCUS_ALL
	back.pressed.connect(queue_free)
	foot.add_child(back)
	LocalizationManager.language_changed.connect(_translate)
	_translate()
	var fit := _fit.bind(dim, panel, scroll, box)
	get_viewport().size_changed.connect(fit)
	tree_exiting.connect(get_viewport().size_changed.disconnect.bind(fit), CONNECT_ONE_SHOT)
	fit.call()
	var first := _buttons.values().front() as Button
	first.grab_focus()
	first.focus_previous = first.get_path_to(back)
	back.focus_next = back.get_path_to(first)


## The dialog in the density of the screen it stands on: on a phone it fills the height, and the list scrolls between the title and the buttons.
func _fit(dim: Control, panel: Control, scroll: Control, box: Control) -> void:
	var view := get_viewport().get_visible_rect().size
	var unit := _Sheet.sheet_scale(get_viewport())
	dim.set_anchors_preset(Control.PRESET_TOP_LEFT)
	dim.scale = Vector2.ONE * unit
	dim.size = view / unit
	var room := dim.size - Vector2(32.0, 20.0)
	panel.custom_minimum_size = DIALOG_MIN.min(room)
	scroll.custom_minimum_size.y = 0.0
	var frame := panel.get_theme_stylebox(&"panel").get_minimum_size().y
	scroll.custom_minimum_size.y = clampf(room.y - box.get_combined_minimum_size().y - frame, 96.0, LIST_MIN_H)


func _translate(_lang: String = "") -> void:
	_title.text = LocalizationManager.t("Key Bindings")
	_reset_button.text = LocalizationManager.t("KEYS_RESET")
	_back.text = LocalizationManager.t("Back")
	for action: StringName in _labels:
		_labels[action].text = LocalizationManager.t(String(_InputRemap.LABELS[action]))
	_refresh()


func _exit_tree() -> void:
	_waiting = &""
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_translate):
		LocalizationManager.language_changed.disconnect(_translate)
	if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
		_previous_focus.grab_focus()

func _wait_for(action: StringName) -> void:
	_waiting = action
	_refresh()

func _reset() -> void:
	_InputRemap.reset()
	SettingsManager.set_setting("keybinds", {})
	_waiting = &""
	_refresh()

func _refresh() -> void:
	for action: StringName in _buttons:
		var button := _buttons[action] as Button
		if action == _waiting:
			button.text = LocalizationManager.t("KEYS_PRESS")
		else:
			var code := _InputRemap.key_of(action)
			# A display without a keyboard layout can still name its physical keys.
			button.text = _InputRemap.key_text(code) if DisplayServer.get_name() != "headless" else OS.get_keycode_string(code as Key)

## Escape answers the dialog before the screen under it: it cancels a wait, and closes the dialog when nothing waits.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var code: int = int(key.physical_keycode) if key.physical_keycode != KEY_NONE else int(key.keycode)
	if _waiting == &"" and code != KEY_ESCAPE:
		return
	get_viewport().set_input_as_handled()
	if code == KEY_ESCAPE:
		if _waiting == &"":
			queue_free()
		_waiting = &""
	elif _waiting != &"":
		SettingsManager.set_setting("keybinds", _InputRemap.bind(_waiting, code))
		_waiting = &""
	_refresh()
