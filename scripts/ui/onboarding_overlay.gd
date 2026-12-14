extends CanvasLayer
## The first four replacement illustrations retain their original filenames.
## Cards 01–04 are 1024×576; preserve the native 16:9 illustrations on cards 05–07.
const TRANSITION_SECONDS := 0.18

const PANELS: Array[Dictionary] = [
	{"img": "res://assets/textures/onboard_v2/onboard_01_spawn_256x144.webp", "caption": "ONBOARD_01_CAPTION"},
	{"img": "res://assets/textures/onboard_v2/onboard_02_light_256x144.webp", "caption": "ONBOARD_02_CAPTION"},
	{"img": "res://assets/textures/onboard_v2/onboard_03_streetlight_256x144.webp", "caption": "ONBOARD_03_CAPTION"},
	{"img": "res://assets/textures/onboard_v2/onboard_04_district_256x144.webp", "caption": "ONBOARD_04_CAPTION"},
	{"img": "res://assets/textures/onboard_v2/onboard_05_light_cone_1024x576.webp", "caption": "ONBOARD_05_CAPTION"},
	{"img": "res://assets/textures/onboard_v2/onboard_06_cable_box_1024x576.webp", "caption": "ONBOARD_06_CAPTION"},
	{"img": "res://assets/textures/onboard_v2/onboard_07_crouch_hunter_1024x576.webp", "caption": "ONBOARD_07_CAPTION"},
]
const AUTO_HIDE_DISTRICT: StringName = &"suburbs"
const AUTO_HIDE_STAGE: int = 2  ## DistrictData.Stage.STREETS

var _root: Control
var _art: TextureRect
var _caption: Label
var _step: Label
var _index: int = 0
var _showing: bool = false
var _transition: Tween
var _skip: Button
var _next: Button

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 95
	LocalizationManager.language_changed.connect(_on_language_changed)
	EventBus.game_started.connect(_on_game_started)
	EventBus.district_stage_changed.connect(_on_district_stage_changed)
	# game_started fires before the game scene exists (Routes.start_game), so a new game's first frame is this call.
	if GameManager.is_playing():
		call_deferred("_on_game_started")

func _exit_tree() -> void:
	if is_instance_valid(_transition):
		_transition.kill()
	if _showing:
		_set_showing(false)
		var tree := get_tree()
		if is_instance_valid(tree) and is_instance_valid(GameManager) and not GameManager.is_paused():
			tree.paused = false

func _input(event: InputEvent) -> void:
	if _showing and event.is_action_pressed(&"ui_pause"):
		get_viewport().set_input_as_handled()
		_finish()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and _showing:
		_finish_back.call_deferred()

func _finish_back() -> void:
	if not _showing:
		return
	# Android also sends Back to GameManager, which may have opened Pause.
	if GameManager.is_paused() and UIManager._is_open(&"pause"):
		UIManager.close(&"pause")
		GameManager.resume_game()
	_finish()

func _on_game_started() -> void:
	if SaveSystem.is_onboard_done() or _showing:
		return
	if not ResourceLoader.exists(PANELS[0]["img"]):
		return
	# A card never stacks over the Shop, Pause, Settings or Map: it waits for the
	# HUD to be the topmost thing, then takes the screen for itself.
	while is_inside_tree() and UIManager.is_hud_blocked():
		await get_tree().create_timer(0.4).timeout
		if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion():
			return
	if not is_inside_tree() or SaveSystem.is_onboard_done() or _showing:
		return
	_build()
	_index = 0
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
	else:
		remove_from_group(&"onboarding_open")
	get_tree().call_group(&"progressive_map", &"_sync_minimap_visibility")

func _build() -> void:
	if _showing:
		return
	_set_showing(true)
	get_tree().paused = true
	_root = ColorRect.new()
	(_root as ColorRect).color = UnslopThemeStyler.COAL
	_root.theme = CraftThemeBridge.build()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	_root.resized.connect(_fit_plate)
	var card := PanelContainer.new()
	card.name = &"OnboardingFrame"
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH  # a centre anchor alone hangs the card from the middle of the screen
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	card.custom_minimum_size = Vector2(320, 260)
	_root.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	card.add_child(vb)

	_step = Label.new()
	_step.name = "StepCounter"
	vb.add_child(_step)
	UnslopThemeStyler.UIWindowFrame.apply(card, _step)
	_step.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_step.add_theme_color_override("font_color", UnslopThemeStyler.GOLD_HOT)
	_step.add_theme_font_size_override("font_size", 18)
	_step.add_theme_font_override("font", ThemeProvider.mono_font())

	# Thin inset inside the glass frame: never crop a tutorial cue.
	var frame := PanelContainer.new()
	frame.name = "ArtFrame"
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = UnslopThemeStyler.COAL
	frame_style.border_color = UnslopThemeStyler.AMBER.darkened(0.2)
	frame_style.set_border_width_all(1)
	frame_style.set_content_margin_all(5.0)
	frame.add_theme_stylebox_override("panel", frame_style)
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(frame)

	_art = TextureRect.new()
	_fit_plate()
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	frame.add_child(_art)

	_caption = Label.new()
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.add_theme_color_override("font_color", UnslopThemeStyler.INK)
	_caption.add_theme_font_size_override("font_size", 20)
	_caption.custom_minimum_size.y = 48.0
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	vb.add_child(_caption)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	vb.add_child(btn_row)

	_skip = Button.new()
	_skip.name = &"SkipBtn"
	CraftThemeBridge.prepare_action(_skip)
	# Even the lowest frame of the shared press pulse retains a full touch target.
	_skip.custom_minimum_size = Vector2(148.0, ceilf(UiScale.min_touch() / UISFX.PRESS_SCALE))
	_skip.pressed.connect(_finish)
	btn_row.add_child(_skip)

	_next = Button.new()
	_next.name = &"NextBtn"
	CraftThemeBridge.prepare_action(_next, true)
	_next.custom_minimum_size = _skip.custom_minimum_size
	_next.pressed.connect(_on_next)
	btn_row.add_child(_next)


func _fit_plate() -> void:
	if not is_instance_valid(_art):
		return
	var view := get_viewport().get_visible_rect().size
	var width := minf(768.0, minf(view.x - 104.0, (view.y - 248.0) * 16.0 / 9.0))
	_art.custom_minimum_size = Vector2(16, 9) * maxf(16.0, floorf(width / 16.0))


func _on_language_changed(_language: String) -> void:
	if not _showing:
		return
	_caption.text = LocalizationManager.t(PANELS[_index]["caption"])
	_skip.text = LocalizationManager.t("UI_SKIP")
	_next.text = LocalizationManager.t("ui_close" if _index == PANELS.size() - 1 else "ONBOARD_NEXT")


func _show_panel() -> void:
	var path: String = PANELS[_index]["img"]
	_art.texture = load(path) as Texture2D if ResourceLoader.exists(path) else null
	_step.text = "%02d / %02d" % [_index + 1, PANELS.size()]
	_on_language_changed(LocalizationManager.current_lang)
	if _transition != null and _transition.is_valid():
		_transition.kill()
	if SettingsManager.get_setting("reduce_ui_motion", false):
		_art.modulate.a = 1.0
		_caption.modulate.a = 1.0
		return
	_transition = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_transition.set_ignore_time_scale(true).set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for item: Control in [_art, _caption]:
		item.modulate.a = 0.0
		_transition.tween_property(item, "modulate:a", 1.0, TRANSITION_SECONDS)


func _on_next() -> void:
	if not _showing:
		return
	_index += 1
	if _index >= PANELS.size():
		_finish()
	else:
		_show_panel()

func _finish() -> void:
	if not _showing:
		return
	_set_showing(false)
	if _transition != null and _transition.is_valid():
		_transition.kill()
	InputService.release_touch_input()
	if not GameManager.is_paused():
		get_tree().paused = false
	SaveSystem.mark_onboard_done()
	if _root != null:
		_root.queue_free()
		_root = null
