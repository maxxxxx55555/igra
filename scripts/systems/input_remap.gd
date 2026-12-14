extends RefCounted
## Key remapping (Settings > Controls > Key Bindings). A remapped action keeps its other events and gets its keyboard event on the new
## physical key; the choices are the setting "keybinds" ({action name: physical keycode}). The defaults are read from the InputMap the first
## time anything here runs, so a reset puts back exactly what project.godot says. Pause is not here: the UI closes on Escape.

## Remappable action -> the label key of its row.
const LABELS: Dictionary = {
	&"move_up": "KEY_MOVE_UP",
	&"move_down": "KEY_MOVE_DOWN",
	&"move_left": "KEY_MOVE_LEFT",
	&"move_right": "KEY_MOVE_RIGHT",
	&"run": "KEY_RUN",
	&"stealth": "KEY_STEALTH",
	&"jump": "KEY_JUMP",
	&"attack": "KEY_ATTACK",
	&"reload": "KEY_RELOAD",
	&"interact": "PROMPT_INTERACT",
	&"flashlight_toggle": "SCR_FONARIK",
	&"inventory_toggle": "KEY_INVENTORY",
	&"city_map_toggle": "MAP_TITLE",
	&"journal_toggle": "JOURNAL_TITLE",
}

static var _default_keys: Dictionary = {}

## The physical keycode of the action's first keyboard event; KEY_NONE when it has none.
static func key_of(action: StringName) -> int:
	if not InputMap.has_action(action):
		return KEY_NONE
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey:
			var key := event as InputEventKey
			return int(key.physical_keycode) if key.physical_keycode != KEY_NONE else int(key.keycode)
	return KEY_NONE

## What the key is called on this keyboard layout.
static func key_text(code: int) -> String:
	return OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(code as Key))

## The player-facing name of the action's key, read from the live InputMap: after a
## remap (Settings > Controls > Key Bindings) this is the key the player now presses,
## not the letter project.godot shipped with. "" when the action has no keyboard event
## at all (attack is a mouse button on a desktop build, the touch HUD on a phone).
## Used by the key-hint strings that used to say a fixed "Tab"/"E"/"Space" (T3).
static func action_text(action: StringName) -> String:
	var code := key_of(action)
	return "" if code == KEY_NONE else key_text(code)

## The four movement keys as one hint: "WASD" while the movement actions keep exactly
## those four letters (the wording the tutorial and the Help screen have always used),
## otherwise each key as bound ("Up/Left/Down/Right" after an arrow-key remap). A touch
## build has no keyboard event to read and keeps "WASD": the phone HUD shows a stick.
static func move_text() -> String:
	var letters: Array[String] = []
	for action: StringName in [&"move_up", &"move_left", &"move_down", &"move_right"]:
		var code := key_of(action)
		if code == KEY_NONE:
			return "WASD"
		letters.append(key_text(code))
	if letters == ["W", "A", "S", "D"]:
		return "WASD"
	return "/".join(letters)

## The localized name of a mouse button ("Left click"/"Right click"): a mouse button is
## not remappable through the key-bindings screen, but the hint strings still must not
## hardcode English "Right-click" into a Russian line.
static func mouse_text(button: MouseButton) -> String:
	var key := "KEY_MOUSE_LEFT" if button == MOUSE_BUTTON_LEFT else "KEY_MOUSE_RIGHT"
	return LocalizationManager.t(key)

## Puts the saved choices on the InputMap; an action that is not saved goes back to its default.
static func apply(saved: Variant) -> void:
	_capture()
	if not saved is Dictionary:
		reset()
		return
	var proposed := _default_keys.duplicate()
	var used := {}
	for action: StringName in LABELS:
		var value: Variant = saved.get(String(action))
		if _valid_key(value):
			proposed[action] = int(value)
		var code := int(proposed[action])
		if code == KEY_NONE:
			continue
		if used.has(code):
			reset()
			return
		used[code] = true
	for action: StringName in LABELS:
		_set_key(action, proposed[action])


static func _valid_key(value: Variant) -> bool:
	if not (value is int or value is float) or not is_finite(float(value)):
		return false
	if value < KEY_SPACE or value >= KEY_UNKNOWN or value != floorf(float(value)) or value == KEY_ESCAPE:
		return false
	var code := int(value)
	# Physical keycodes use the US keyboard layout and named special keys.
	if code > KEY_ASCIITILDE and code < KEY_ESCAPE:
		return false
	return OS.find_keycode_from_string(OS.get_keycode_string(code as Key)) == code

## Binds the action to the key; a key another action holds goes to this action's old key (a swap). Returns the choices to save.
static func bind(action: StringName, code: int) -> Dictionary:
	_capture()
	if not LABELS.has(action) or not InputMap.has_action(action) or not _valid_key(code):
		return overrides()
	var old: int = key_of(action)
	for other: StringName in LABELS:
		if other != action and key_of(other) == code:
			if old == KEY_NONE:
				return overrides()
			_set_key(other, old)
	_set_key(action, code)
	return overrides()

static func reset() -> void:
	_capture()
	for action: StringName in LABELS:
		_set_key(action, int(_default_keys[action]))

## Only the actions whose key differs from the default.
static func overrides() -> Dictionary:
	_capture()
	var out: Dictionary = {}
	for action: StringName in LABELS:
		if key_of(action) != int(_default_keys[action]):
			out[String(action)] = key_of(action)
	return out

static func _capture() -> void:
	if not _default_keys.is_empty():
		return
	for action: StringName in LABELS:
		_default_keys[action] = key_of(action)

static func _set_key(action: StringName, code: int) -> void:
	if not InputMap.has_action(action) or key_of(action) == code:
		return
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey:
			InputMap.action_erase_event(action, event)
			break
	if code == KEY_NONE:
		return
	var key := InputEventKey.new()
	key.physical_keycode = code as Key
	InputMap.action_add_event(action, key)
