extends CanvasLayer
## EndingScreen: shown when game ends.  five named outcomes plus the legacy win and lose routes.
## Self-dismisses on input; advances the ending-shown save flag.

const MOUSE_POINTER := -2
const _LAYOUT := preload("res://scripts/ui/terminal_layout.gd")

@export var kind: String = "win"
var _bg: Control
var _title: Label
var _sub: Label
var _hint: Label
var _tween: Tween
var _tap_index := -1
var _tap_start := Vector2.ZERO
var _result_cover: ColorRect
var _return_focus: Control

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 100
	LocalizationManager.language_changed.connect(_on_language_changed)
	EndingsManager.ending_reached.connect(_show_result, CONNECT_DEFERRED)

func _show_result(id: StringName) -> void:
	# The named card tells the story; the existing result sheet keeps Retry and NG+.
	if not (GameManager.is_dead() or GameManager.is_win()) or EndingsManager.get_ending() != id or not _LAYOUT.ENDING_ART.has(String(id)):
		return
	if _result_cover == null:
		_result_cover = ColorRect.new()
		_result_cover.color = ThemeProvider.COLOR_BG_DARK
		add_child(_result_cover)
		move_child(_result_cover, 0)
		_result_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_return_focus = get_viewport().gui_get_focus_owner()
	show_ending(String(id))
	_bg.focus_mode = Control.FOCUS_ALL
	_bg.grab_focus()


func _on_language_changed(_lang: String) -> void:
	_apply_kind()

func show_ending(k: String) -> void:
	InputService.release_touch_input()
	if _bg != null and kind != k:
		if _tween != null:
			_tween.kill()
		_tween = null
		_bg.hide()
		_bg.queue_free()
		_bg = null
	kind = k
	_tap_index = -1
	if _bg == null:
		_build()
	_apply_kind()


func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = ThemeProvider.COLOR_BG_DARK
	_bg = backdrop
	add_child(_bg)
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := _LAYOUT.build(_bg, kind in ["lose", "dark"])
	var frame := box.get_parent() as PanelContainer
	var style := frame.get_theme_stylebox("panel") as StyleBoxFlat
	style.bg_color = ThemeProvider.COLOR_BG_PANEL
	style.border_width_top = 1
	style.border_color = Color(ThemeProvider.COLOR_SODIUM, 0.44)
	style.border_width_left = 0
	style.border_width_right = 0
	style.border_width_bottom = 0
	if frame.material is ShaderMaterial:
		frame.material.set_shader_parameter(&"panel_color", ThemeProvider.COLOR_BG_PANEL)
	style.shadow_color = Color(ThemeProvider.COLOR_BG_DARK, 0.72)
	style.shadow_size = 12
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_override("font", ThemeProvider.heading_font())
	box.add_child(_title)
	_sub = Label.new()
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.add_theme_constant_override("line_spacing", 6)
	var inset := StyleBoxEmpty.new()
	inset.set_content_margin_all(12.0)
	_sub.add_theme_stylebox_override("normal", inset)
	_sub.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	box.add_child(_sub)
	CraftThemeBridge.add_rule(box)
	_hint = Label.new()
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM)
	box.add_child(_hint)
	if SettingsManager.get_setting("reduce_ui_motion", false):
		_LAYOUT.set_ending(_bg, kind)
	elif _LAYOUT.ENDING_ART.has(kind):
		_tween = _LAYOUT.reveal_ending(_bg, kind, _title, _sub)
	else:
		_tween = _LAYOUT.reveal(_bg)
	if _tween != null:
		_hint.modulate.a = 0.0
		_tween.tween_property(_hint, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_SINE)
	var accent := ThemeProvider.COLOR_DANGER_TEXT if kind in ["lose", "dark"] else ThemeProvider.COLOR_AMBER
	_title.add_theme_color_override("font_color", _LAYOUT.MOODS[kind][1] if _LAYOUT.MOODS.has(kind) else accent)


func _apply_kind() -> void:
	if _bg == null:
		return
	if _LAYOUT.ENDING_ART.has(kind):
		var data := EndingsManager.get_ending_data(kind)
		_title.text = data.title
		_sub.text = data.description
	else:
		_title.text = LocalizationManager.t("VICTORY_TITLE" if kind == "win" else "DEATH_TITLE")
		_sub.text = LocalizationManager.t("msg_win" if kind == "win" else "msg_lose")
	_hint.text = LocalizationManager.t("ENDING_DISMISS")


func _input(event: InputEvent) -> void:
	# Leave gameplay input alone until a real ending has been shown.
	if _bg == null or not visible:
		return
	if _tween != null and _tween.is_running():
		if event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
		return
	# A drag through the scrollable credits must not dismiss the outcome.
	var dismiss := event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept")
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return # Handle the physical pointer once, not its synthesized twin.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_tap_index = MOUSE_POINTER
			_tap_start = event.position
		elif _tap_index == MOUSE_POINTER:
			dismiss = not event.canceled and event.position.distance_to(_tap_start) < 12.0
			_tap_index = -1
	elif event is InputEventMouseMotion and _tap_index == MOUSE_POINTER and event.position.distance_to(_tap_start) >= 12.0:
		_tap_index = -1
	elif event is InputEventScreenTouch:
		if event.pressed:
			_tap_index = event.index
			_tap_start = event.position
		elif event.index == _tap_index:
			dismiss = not event.canceled and event.position.distance_to(_tap_start) < 12.0
			_tap_index = -1
	elif event is InputEventScreenDrag and event.index == _tap_index and event.position.distance_to(_tap_start) >= 12.0:
		_tap_index = -1
	if dismiss:
		get_viewport().set_input_as_handled()
		if _result_cover != null:
			_bg.hide()
			_bg.queue_free()
			_bg = null
			_result_cover.hide()
			_result_cover.queue_free()
			_result_cover = null
			if is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
				_return_focus.grab_focus()
			_return_focus = null
		else:
			Endings.mark_ended()
			Routes.to_menu()

func _exit_tree() -> void:
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)
	if _tween != null:
		_tween.kill()
