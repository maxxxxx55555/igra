extends Node

signal touch_released
signal interact_requested()
signal attack_requested()
signal jump_requested()
signal flashlight_requested()
signal dodge_requested(dir: Vector2)
## The strobe was only ever reachable through the raw "strobe" input action
## (player_3d.gd _unhandled_input) — nothing driving through InputService,
## the bot included, could trigger it. It's the Architect's documented
## weakness (GDD §6.2: "стробоскоп"); without it the boss fight has no
## opening the bot's plain melee/dodge loop can exploit.
signal strobe_requested()
## Клавиши 1-6 были заведены в project.godot, но их никто не слушал:
## быстрые слоты работали только мышью/тачем.
signal quick_slot_requested(index: int)
## Первое реальное действие игрока в текущем забеге — интерстишиалы не
## должны появляться раньше этого (TRUTH WAVE P0.2: "ads never before
## first gameplay input"). Сбрасывается на новую игру (см. game_started).
signal player_acted()

var _player_acted: bool = false

func has_player_acted() -> bool:
	return _player_acted

func _mark_player_acted() -> void:
	if _player_acted:
		return
	_player_acted = true
	player_acted.emit()

var _interact_held: bool = false
var _interact_released: bool = false

var _joy_active: bool = false
var _joy_dir: Vector2 = Vector2.ZERO
var _hud_hidden := false
var _backgrounded := false
var _unfocused := false

## The touch attack button is held: sustained fire on a phone (a tap elsewhere on the screen is not a shot).
var attack_held: bool = false:
	set(held):
		# An attack listener can open a sheet before button_down returns.
		attack_held = held and can_accept_touch()

# Measure raw travel before sensitivity/response curves. The two thresholds
# give a walking band and prevent alternating run/walk at the rim.
const SPRINT_ENGAGE := 0.94
const SPRINT_RELEASE := 0.79
var _rim_sprint := false
var _joy_run_held: bool = false
var _joy_stealth_toggled: bool = false
var _stealth_pressed: bool = false
var _stealth_held: bool = false
var _stealth_released: bool = false

func _ready() -> void:
	# Receive NOTIFICATION_PAUSED even for overlays which pause the tree directly.
	process_mode = Node.PROCESS_MODE_PAUSABLE
	# Курсор пересчитывается на смене состояния игры и открытии/закрытии экранов.
	EventBus.game_state_changed.connect(_on_game_state_changed)
	EventBus.hud_visibility_changed.connect(_on_hud_visibility_changed)
	EventBus.ui_screen_opened.connect(_on_screen_opened)
	EventBus.ui_screen_closed.connect(func(_id: String) -> void: refresh_mouse_mode())
	EventBus.game_started.connect(_on_game_started)
	EventBus.game_loaded.connect(_release_touch_input)
	EventBus.player_died.connect(_release_touch_input)
	EventBus.district_entered.connect(_release_touch_input.unbind(1))
	if not InputMap.has_action("attack"):
		InputMap.add_action("attack")
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("attack", ev)

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			# A windowed QA run keeps accepting synthetic test touch when the desktop holds focus.
			var qa := get_node_or_null("/root/QaLaunchGuard")
			if qa == null or not bool(qa.get("qa_launch")):
				_unfocused = true
				_release_touch_input()
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_IN:
			_unfocused = false
		NOTIFICATION_APPLICATION_PAUSED:
			_backgrounded = true
			_release_touch_input()
		NOTIFICATION_APPLICATION_RESUMED:
			_backgrounded = false
		NOTIFICATION_PAUSED:
			_release_touch_input()


func _on_game_started() -> void:
	_player_acted = false
	_release_touch_input()


func _on_screen_opened(_id: String) -> void:
	_release_touch_input()
	refresh_mouse_mode()


func _on_game_state_changed(_state: int) -> void:
	_release_touch_input()
	refresh_mouse_mode()


func _on_hud_visibility_changed(hud_visible: bool) -> void:
	_hud_hidden = not hud_visible
	if not hud_visible:
		_release_touch_input()


func can_accept_touch() -> bool:
	if _backgrounded or _unfocused or get_tree().paused:
		return false
	# A standalone calibration stick can be used before a run starts.
	if GameManager.is_menu():
		return not get_tree().has_group(&"modal_screens")
	return not _hud_hidden and not UIManager.is_hud_blocked()


func _release_touch_input() -> void:
	_joy_active = false
	_rim_sprint = false
	_joy_dir = Vector2.ZERO
	_joy_run_held = false
	_joy_stealth_toggled = false
	_interact_held = false
	_interact_released = false
	_stealth_pressed = false
	_stealth_held = false
	_stealth_released = false
	attack_held = false
	touch_released.emit()
	var player: Node = GameManager.player
	if is_instance_valid(player) and player.has_method(&"_clear_touch_state"):
		player.call(&"_clear_touch_state")


func release_touch_input() -> void:
	_release_touch_input()


# Godot treats a canceled release as a click. Track only the native owner,
# so a second finger or the emulated mouse cannot end or repeat its action.
const TOUCH_OWNER := &"touch_owner"


func guard_button(button: BaseButton, gameplay := false) -> void:
	var guard := _guard_press.bind(button, gameplay)
	if not button.gui_input.is_connected(guard):
		button.gui_input.connect(guard)
		button.button_up.connect(_end_press.bind(button))
		button.hidden.connect(_cancel_press.bind(button))


func _guard_press(event: InputEvent, button: BaseButton, gameplay: bool) -> void:
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		button.accept_event()
		return
	if not event is InputEventScreenTouch or button.disabled or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event.canceled or (gameplay and not can_accept_touch()):
		button.accept_event()
		if button.get_meta(TOUCH_OWNER, -1) == event.index:
			_cancel_press(button)
		return
	if button.has_meta(TOUCH_OWNER) and button.get_meta(TOUCH_OWNER) != event.index:
		button.accept_event()
		return
	if event.pressed and not button.has_meta(TOUCH_OWNER):
		button.set_meta(TOUCH_OWNER, event.index)
		touch_released.connect(button.notification.bind(Control.NOTIFICATION_FOCUS_EXIT))
	elif not event.pressed and button.get_meta(TOUCH_OWNER, -1) == event.index:
		# A drag or a quick-slot double tap may have consumed the native press.
		_end_press(button)


func _cancel_press(button: BaseButton) -> void:
	if button.has_meta(TOUCH_OWNER):
		# Clear the native grab without firing pressed (e.g. opening Inventory).
		_end_press(button)
		button.notification(Control.NOTIFICATION_FOCUS_EXIT)


func _end_press(button: BaseButton) -> void:
	if not button.has_meta(TOUCH_OWNER):
		return
	button.remove_meta(TOUCH_OWNER)
	var cancel := button.notification.bind(Control.NOTIFICATION_FOCUS_EXIT)
	if touch_released.is_connected(cancel):
		touch_released.disconnect(cancel)


# Per-control timestamps survive synchronous callbacks and expire with the screen.
static func accept_action(target: Node, action: StringName) -> bool:
	var key := StringName("_tap_" + String(action))
	var now := Time.get_ticks_msec()
	if now < int(target.get_meta(key, 0)):
		return false
	target.set_meta(key, now + 220)
	return true


func request_interact() -> void:
	if not can_accept_touch():
		return
	# Button interaction is a pulse. Only the bound key has a held state.
	interact_requested.emit()

func request_attack() -> void:
	if can_accept_touch():
		attack_requested.emit()

func request_jump() -> void:
	jump_requested.emit()

func request_flashlight() -> void:
	flashlight_requested.emit()

func request_dodge(dir: Vector2) -> void:
	dodge_requested.emit(dir)

func request_strobe() -> void:
	strobe_requested.emit()

func set_joy_move_dir(dir: Vector2, raw_throw: float = 0.0) -> void:
	_joy_dir = dir.limit_length(1.0) if dir.is_finite() and can_accept_touch() else Vector2.ZERO
	var threshold := SPRINT_RELEASE if _rim_sprint else SPRINT_ENGAGE
	_rim_sprint = _joy_active and not _joy_dir.is_zero_approx() and is_finite(raw_throw) and raw_throw >= threshold
	if _joy_dir.length_squared() > 0.01:
		_mark_player_acted()

func set_joy_active(active: bool) -> void:
	_joy_active = active and can_accept_touch()
	if not _joy_active:
		_rim_sprint = false
		_joy_dir = Vector2.ZERO

func set_joy_run_held(held: bool) -> void:
	_joy_run_held = held and can_accept_touch()

func set_joy_stealth_toggled(on: bool) -> void:
	_joy_stealth_toggled = on and can_accept_touch()

func get_move_dir() -> Vector2:
	if _joy_active:
		return _joy_dir if can_accept_touch() else Vector2.ZERO
	if _backgrounded or _unfocused or get_tree().paused or UIManager.is_hud_blocked():
		return Vector2.ZERO
	return Input.get_vector("move_left", "move_right", "move_up", "move_down")

func is_joy_run_held() -> bool:
	return _joy_run_held

func is_run_held(aiming := false) -> bool:
	if _joy_run_held or Input.is_action_pressed("run"):
		return true
	# An emulated mouse button on the joystick is not a trigger pull.
	var firing := attack_held or (Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED and Input.is_action_pressed("attack"))
	return _rim_sprint and not firing and not aiming and not _joy_stealth_toggled and not _stealth_held and bool(SettingsManager.get_setting("auto_sprint", true))

func is_stealth_toggled() -> bool:
	return _joy_stealth_toggled

func is_stealth_just_pressed() -> bool:
	var p := _stealth_pressed
	_stealth_pressed = false
	return p

func is_stealth_held() -> bool:
	return _stealth_held

func is_stealth_just_released() -> bool:
	var r := _stealth_released
	_stealth_released = false
	return r

func _unhandled_input(event: InputEvent) -> void:
	# Раньше ветка отпускания вызывала is_action_pressed() на released-событии —
	# оно всегда false, поэтому _stealth_held/_interact_held залипали навсегда.
	# Плюс фильтр «только InputEventKey» глушил геймпад.
	if event.is_echo() or _backgrounded or _unfocused or UIManager.is_hud_blocked():
		return
	if event.is_pressed():
		_mark_player_acted()
	for i in range(1, 7):
		if event.is_action_pressed("quick_slot_%d" % i):
			quick_slot_requested.emit(i - 1)
			return
	if event.is_action_pressed("stealth"):
		_joy_stealth_toggled = not _joy_stealth_toggled
		_stealth_pressed = true
		_stealth_held = true
	elif event.is_action_released("stealth"):
		_stealth_held = false
		_stealth_released = true
	elif event.is_action_pressed("interact"):
		_interact_held = true
		interact_requested.emit()
	elif event.is_action_released("interact"):
		_interact_held = false
		_interact_released = true

## ── Владение режимом курсора ────────────────────────────────────────────────
## Раньше mouse_mode дёргали 10 файлов вразнобой: пауза отпускала курсор, но
## никто не возвращал захват — после первого Esc камера мышью не управлялась.
## Теперь режим выводится из состояния игры в одном месте.

func is_touch_device() -> bool:
	return DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")

## true, если сейчас игрок должен смотреть камерой (игра идёт и оверлеев нет).
func _should_capture() -> bool:
	if is_touch_device():
		return false
	var gm := get_node_or_null("/root/GameManager")
	if gm == null or not gm.has_method("is_playing") or not gm.is_playing():
		return false
	var ui := get_node_or_null("/root/UIManager")
	if ui != null and ui.has_method("is_hud_blocked") and ui.is_hud_blocked():
		return false
	return true

func refresh_mouse_mode() -> void:
	var want := _should_capture()
	var mode := Input.MOUSE_MODE_CAPTURED if want else Input.MOUSE_MODE_VISIBLE
	if Input.get_mouse_mode() != mode:
		Input.set_mouse_mode(mode)
