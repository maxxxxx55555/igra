extends CanvasLayer
## One decision before play; the live guide owns subsequent hints.
const TRANSITION_SECONDS := 0.14
const _TERMINAL_LAYOUT := preload("res://scripts/ui/terminal_layout.gd")
const _TOUCH_LAYOUT := preload("res://scripts/ui/hud_touch_layout.gd")
const PANELS: Array[Dictionary] = [
	{"img": "res://assets/textures/onboard_v2/onboard_02_light_256x144.webp", "caption": "ONBOARD_01_CAPTION"}
]
const AUTO_HIDE_DISTRICT: StringName = &"suburbs"
const AUTO_HIDE_STAGE: int = 2  ## DistrictData.Stage.STREETS

var _root: Control
var _card: PanelContainer
var _touch_layout: bool
var _art: TextureRect
var _caption: Label
var _heading: Label
var _showing: bool = false
var _transition: Tween
var _skip: Button
var _next: Button
var _btn_row: BoxContainer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	layer = 95
	LocalizationManager.language_changed.connect(_on_language_changed)
	UniversalMobileViewport.insets_changed.connect(_fit_plate)
	EventBus.game_started.connect(_request_intro)
	EventBus.district_stage_changed.connect(_on_district_stage_changed)
	# game_started fires before the game scene exists (Routes.start_game), so a new game's first frame is this call.
	if GameManager.is_playing() or GameManager.is_paused():
		_request_intro.call_deferred()

func _exit_tree() -> void:
	if is_instance_valid(_transition):
		_transition.kill()
	if _showing:
		_set_showing(false)
		var tree := get_tree()
		if is_instance_valid(tree) and is_instance_valid(GameManager) and not GameManager.is_paused():
			tree.paused = false

func _input(event: InputEvent) -> void:
	if not _showing or event.device == InputEvent.DEVICE_ID_EMULATION or event.is_echo():
		return
	if event.is_action_pressed(&"ui_pause") or event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_finish()
		return
	# Protect an idle reader. GUI dispatch still reaches the joystick after
	# unpausing, but Godot already excluded the paused player from _input.
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		if not _skip.get_global_rect().has_point(event.position) and not _next.get_global_rect().has_point(event.position):
			var player := GameManager.player
			var missed_press := is_instance_valid(player) and player.is_processing_input() and not player.can_process()
			_finish(false)
			if missed_press and is_instance_valid(player) and player.can_process() and InputService.can_accept_touch():
				player._input(event)
	elif event.is_action_pressed(&"move_left") or event.is_action_pressed(&"move_right") \
			or event.is_action_pressed(&"move_up") or event.is_action_pressed(&"move_down") \
			or event.is_action_pressed(&"flashlight_toggle") or event.is_action_pressed(&"interact"):
		_finish(false)

func finish_back() -> void:
	_finish()

func _request_intro() -> void:
	set_process(false)
	if is_inside_tree() and not GameManager.restored_run:
		_on_game_started()

func _on_game_started() -> void:
	if SaveSystem.is_onboard_done() or _showing or not ResourceLoader.exists(PANELS[0]["img"]):
		return
	_try_show()

func _process(_delta: float) -> void:
	_try_show()

func _try_show() -> void:
	# One pending decision per scene, including when a call interrupts Start.
	if SaveSystem.is_onboard_done() or _showing or not (GameManager.is_playing() or GameManager.is_paused()):
		set_process(false)
		return
	if UIManager.is_hud_blocked() or get_tree().paused:
		set_process(true)
		return
	set_process(false)
	_build()
	_show_panel()

func _on_district_stage_changed(district_id: StringName, stage: int) -> void:
	if _showing and district_id == AUTO_HIDE_DISTRICT and stage >= AUTO_HIDE_STAGE:
		_finish()

func _set_showing(showing: bool) -> void:
	_showing = showing
	# The map has its own CanvasLayer, outside the HUD. Notify it synchronously
	# even while paused; a map mounted later reads the same state in _ready.
	if showing:
		InputService.release_touch_input()
		add_to_group(&"onboarding_open")
		TutorialSystem.suspend_for_intro()
	else:
		remove_from_group(&"onboarding_open")
	get_tree().call_group(&"progressive_map", &"_sync_minimap_visibility")

func _build() -> void:
	if _showing:
		return
	_set_showing(true)
	get_tree().paused = true
	_root = Control.new()
	_root.theme = CraftThemeBridge.build()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_root.resized.connect(_fit_plate)
	if not get_viewport().size_changed.is_connected(_fit_plate):
		get_viewport().size_changed.connect(_fit_plate)
	var card := PanelContainer.new()
	_card = card
	card.name = &"OnboardingFrame"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# A mouse user still needs the centred choice and a free cursor.
	_touch_layout = _TOUCH_LAYOUT.is_mobile() or InputService.is_touch_device() or Input.emulate_touch_from_mouse
	if not _touch_layout:
		card.grow_vertical = Control.GROW_DIRECTION_BOTH
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_root.add_child(card)
	card.minimum_size_changed.connect(_seat_plate, CONNECT_DEFERRED)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 14)
	card.add_child(row)
	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 3)
	row.add_child(vb)

	_heading = Label.new()
	_heading.name = "IntroTitle"
	vb.add_child(_heading)
	UnslopThemeStyler.UIWindowFrame.apply(card, _heading)
	# Leave the district banner below the card visible at 720p.
	var face := card.get_theme_stylebox(&"panel")
	face.content_margin_top = 9.0
	face.content_margin_bottom = 9.0
	_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_heading.add_theme_color_override("font_color", UnslopThemeStyler.GOLD_HOT)
	_heading.add_theme_font_size_override("font_size", 18)
	_heading.add_theme_font_override("font", ThemeProvider.mono_font())

	# Thin inset inside the glass frame: never crop a tutorial cue.
	var frame := PanelContainer.new()
	frame.name = "ArtFrame"
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = UnslopThemeStyler.COAL
	frame_style.border_color = UnslopThemeStyler.AMBER.darkened(0.2)
	frame_style.set_border_width_all(1)
	frame_style.set_content_margin_all(6.0)
	frame.add_theme_stylebox_override("panel", frame_style)
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(frame)
	row.move_child(frame, 0)

	_art = TextureRect.new()
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.custom_minimum_size = Vector2(144.0, 81.0)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	frame.add_child(_art)

	_caption = Label.new()
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.add_theme_color_override("font_color", UnslopThemeStyler.INK)
	_caption.add_theme_font_size_override("font_size", 18)
	_caption.custom_minimum_size.y = 48.0
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	vb.add_child(_caption)

	var btn_row := BoxContainer.new()
	_btn_row = btn_row
	btn_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	vb.add_child(btn_row)

	_skip = Button.new()
	_skip.name = &"SkipBtn"
	CraftThemeBridge.prepare_action(_skip)
	# Even the lowest frame of the shared press pulse retains a full touch target.
	_skip.custom_minimum_size = Vector2(116.0, ceilf(UiScale.min_touch() / UISFX.PRESS_SCALE))
	_skip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	InputService.guard_button(_skip)
	_skip.pressed.connect(_finish)
	btn_row.add_child(_skip)

	_next = Button.new()
	_next.name = &"NextBtn"
	CraftThemeBridge.prepare_action(_next, true)
	_next.custom_minimum_size = _skip.custom_minimum_size
	_next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	InputService.guard_button(_next)
	_next.pressed.connect(_on_next)
	btn_row.add_child(_next)
	_skip.focus_neighbor_right = _skip.get_path_to(_next)
	_next.focus_neighbor_left = _next.get_path_to(_skip)
	_fit_plate()


func _fit_plate() -> void:
	if not _showing or not is_instance_valid(_card) or not is_instance_valid(_art) or not _art.is_inside_tree():
		return
	var view := get_viewport().get_visible_rect().size
	var inset := UiScale.insets(view)
	# On a small screen the canvas shrinks, so the card grows and its words stay the size they were drawn for.
	var unit := _TERMINAL_LAYOUT.sheet_scale(get_viewport())
	var width := TutorialSystem.prompt_width(view, inset, 636.0 * unit)
	_art.get_parent().visible = width / unit >= 604.0
	_heading.add_theme_font_size_override("font_size", roundi(18.0 * unit))
	_caption.add_theme_font_size_override("font_size", roundi(16.0 * unit))
	# Same-aspect resizes leave the logical canvas unchanged. Reserve the focus pulse too.
	var height := ceilf(maxf(UiScale.min_touch(), UiScale.MIN_TOUCH * unit) / UISFX.PRESS_SCALE)
	var gap := ceili(maxf(12.0 * unit, 8.0 * unit + width * 0.025))
	_btn_row.add_theme_constant_override("separation", gap)
	# Under a mouse the button grows by a twentieth. It stays inside the frame.
	var side := ceilf(width * 0.0125 + 8.0 * unit)
	var face := _card.get_theme_stylebox(&"panel")
	face.content_margin_left = side
	face.content_margin_right = side
	var need := float(gap)
	for button: Button in [_skip, _next]:
		button.custom_minimum_size.y = height
		button.autowrap_mode = TextServer.AUTOWRAP_OFF  # a word never breaks in the middle
		button.add_theme_font_size_override("font_size", roundi(16.0 * unit))
		need += button.get_combined_minimum_size().x
	_btn_row.vertical = need > width - maxf(32.0, side * 2.0)
	_seat_plate()


## The words wrap to the width of the card, so its height is known only a layout pass later: it is seated again then.
func _seat_plate() -> void:
	if not _showing or not is_instance_valid(_card) or not _card.is_inside_tree():
		return
	var view := get_viewport().get_visible_rect().size
	var inset := UiScale.insets(view)
	var width := TutorialSystem.prompt_width(view, inset, 636.0 * _TERMINAL_LAYOUT.sheet_scale(get_viewport()))
	_card.size = Vector2(width, 0.0)
	var top := inset.y + 4.0 if _touch_layout else (view.y + inset.y - inset.w - _card.size.y) * 0.5
	_card.position = Vector2((view.x + inset.x - inset.z - width) * 0.5, top)


func _on_language_changed(_language: String) -> void:
	if not _showing:
		return
	_heading.text = LocalizationManager.t("ONBOARD_GOAL")
	_caption.text = LocalizationManager.t(PANELS[0]["caption"])
	_skip.text = LocalizationManager.t("UI_SKIP")
	_next.text = LocalizationManager.t("ONBOARD_START")
	_fit_plate()


func _show_panel() -> void:
	_art.texture = load(PANELS[0]["img"]) as Texture2D
	_on_language_changed(LocalizationManager.current_lang)
	if is_instance_valid(_next) and _next.is_inside_tree():
		_next.grab_focus()
	if _transition != null and _transition.is_valid():
		_transition.kill()
	if SettingsManager.get_setting("reduce_ui_motion", false):
		_card.modulate.a = 1.0
		_art.modulate.a = 1.0
		_caption.modulate.a = 1.0
		return
	_transition = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_transition.set_ignore_time_scale(true).set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_card.modulate.a = 0.0
	_transition.tween_property(_card, "modulate:a", 1.0, TRANSITION_SECONDS)
	for item: Control in [_art, _caption]:
		item.modulate.a = 0.0
		_transition.tween_property(item, "modulate:a", 1.0, TRANSITION_SECONDS)


func _on_next() -> void:
	_finish(false)

func _finish(skip: bool = true) -> void:
	if not _showing:
		return
	_set_showing(false)
	_root.hide()
	TutorialSystem.finish_intro(skip)
	if _transition != null and _transition.is_valid():
		_transition.kill()
	InputService.release_touch_input()
	if not GameManager.is_paused():
		get_tree().paused = false
		InputService.refresh_mouse_mode()
	SaveSystem.mark_onboard_done()
	if _root != null:
		_root.queue_free()
		_root = null
