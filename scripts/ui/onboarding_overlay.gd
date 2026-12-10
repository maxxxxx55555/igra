extends CanvasLayer
## P1 (FINAL INTEGRATION wave): first-launch onboarding, now that
## assets/textures/onboard_v2/ exists (delivered mid-session in
## REPORT_UNBLOCK_V2.md - was blocked/logged as missing in this same
## session's earlier P1 attempt). 4 panels shown once ever per save
## profile (SaveSystem is_onboard_done flag, unaffected by New Game resets -
## see save_system.gd), NEXT/SKIP, never blocks gameplay after dismissal.

const PANELS: Array[Dictionary] = [
	{"img": "res://assets/textures/onboard_v2/onboard_01_spawn_256x144.webp", "caption": "ONBOARD_01_CAPTION"},
	{"img": "res://assets/textures/onboard_v2/onboard_02_light_256x144.webp", "caption": "ONBOARD_02_CAPTION"},
	{"img": "res://assets/textures/onboard_v2/onboard_03_streetlight_256x144.webp", "caption": "ONBOARD_03_CAPTION"},
	{"img": "res://assets/textures/onboard_v2/onboard_04_district_256x144.webp", "caption": "ONBOARD_04_CAPTION"},
	# GOLD MASTER v4 mobile-art pass: 3 more beats (flashlight/battery,
	# the substation cable puzzle, crouch-vs-hunter stealth) — same
	# TextureRect (STRETCH_KEEP_ASPECT_CENTERED already handles the
	# higher 1024x576 source resolution).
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

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 95
	EventBus.game_started.connect(_on_game_started)
	EventBus.district_stage_changed.connect(_on_district_stage_changed)
	# game_started fires before the game scene exists (Routes.start_game), so a new game's first frame is this call.
	if GameManager.is_playing():
		call_deferred("_on_game_started")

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
	if GameManager.is_paused():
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
	if not is_inside_tree() or SaveSystem.is_onboard_done() or _showing:
		return
	_build()
	_index = 0
	_show_panel()

func _on_district_stage_changed(district_id: StringName, stage: int) -> void:
	if _showing and district_id == AUTO_HIDE_DISTRICT and stage >= AUTO_HIDE_STAGE:
		_finish()

func _build() -> void:
	_showing = true
	get_tree().paused = true
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var dim := ColorRect.new()
	dim.color = Color(ThemeProvider.COLOR_BG_DARK, 0.85)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)

	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH  # a centre anchor alone hangs the card from the middle of the screen
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	card.custom_minimum_size = Vector2(340, 280)
	_root.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	card.add_child(vb)

	# The ingested art is 1024x576: a 16:9 plate inside a 1 px brass card, never
	# stretched by the panel, so the four onboarding beats read as one gallery.
	var frame := PanelContainer.new()
	frame.name = "ArtFrame"
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color("#0b0d10")
	frame_style.border_color = Color("#d99b38")
	frame_style.set_border_width_all(1)
	frame_style.set_content_margin_all(0)
	frame.add_theme_stylebox_override("panel", frame_style)
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vb.add_child(frame)

	_art = TextureRect.new()
	_art.custom_minimum_size = Vector2(512, 288)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	frame.add_child(_art)

	_step = Label.new()
	_step.name = "StepCounter"
	_step.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_step.add_theme_color_override("font_color", Color("#8e969e"))
	_step.add_theme_font_size_override("font_size", 14)
	if ResourceLoader.exists("res://assets/fonts/ShareTechMono-Regular.ttf"):
		_step.add_theme_font_override("font", load("res://assets/fonts/ShareTechMono-Regular.ttf") as Font)
	vb.add_child(_step)

	_caption = Label.new()
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD
	_caption.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	vb.add_child(_caption)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	vb.add_child(btn_row)

	var skip := Button.new()
	skip.text = LocalizationManager.t("UI_SKIP")
	skip.focus_mode = Control.FOCUS_NONE
	skip.custom_minimum_size = Vector2(132, maxf(48.0, UiScale.min_touch()))
	skip.pressed.connect(_finish)
	btn_row.add_child(skip)

	var next := Button.new()
	next.name = "NextBtn"
	next.text = LocalizationManager.t("ONBOARD_NEXT")
	next.focus_mode = Control.FOCUS_NONE
	next.custom_minimum_size = Vector2(132, maxf(48.0, UiScale.min_touch()))
	next.pressed.connect(_on_next)
	btn_row.add_child(next)

func _show_panel() -> void:
	var p: Dictionary = PANELS[_index]
	if ResourceLoader.exists(p["img"]):
		_art.texture = load(p["img"])
	_caption.text = LocalizationManager.t(p["caption"])
	if is_instance_valid(_step):
		_step.text = "%02d / %02d" % [_index + 1, PANELS.size()]
	var next: Button = _root.find_child("NextBtn", true, false)
	if next != null:
		next.text = LocalizationManager.t("ui_close") if _index == PANELS.size() - 1 else LocalizationManager.t("ONBOARD_NEXT")

func _on_next() -> void:
	_index += 1
	if _index >= PANELS.size():
		_finish()
	else:
		_show_panel()

func _finish() -> void:
	if not _showing:
		return
	_showing = false
	get_tree().paused = false
	SaveSystem.mark_onboard_done()
	if _root != null:
		_root.queue_free()
		_root = null
