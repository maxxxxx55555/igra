extends Control

const _Sheet := preload("res://scripts/ui/terminal_layout.gd")
const TILT_SEC := 0.9

@onready var art: TextureRect = $BootCurtain/Artwork
@onready var panel: PanelContainer = $BootCurtain/Panel
@onready var column: VBoxContainer = $BootCurtain/Panel/VBox
@onready var bar: ProgressBar = $BootCurtain/Panel/VBox/Bar
@onready var title: Label = $BootCurtain/Panel/VBox/Title
@onready var tip: Label = $BootCurtain/Panel/VBox/Tip

const TIPS: Array[String] = ["TIP_1", "TIP_2", "TIP_3", "TIP_4", "TIP_5"]

var duration := 2.5
var title_key := "boot_title"
## A 20:9 phone shows four fifths of the 16:9 splash. 0 keeps its middle, as the engine's own splash
## does, and cuts the head off the lamp; 1 keeps its top. The boot screen travels from one to the other.
var tilt := 0.0
var _tip_key: String
var _stage_key: String = "LOADING_STAGE_BOOT"
var _stage_label: Label
var _external_progress := false
var _target_progress := 0.0
var _pulse_phase := 0.0
var _finishing := false

func _ready() -> void:
	add_to_group("ui_root")
	$BootCurtain.theme = CraftThemeBridge.build()
	_tip_key = TIPS.pick_random()
	_stage_label = Label.new()
	_stage_label.name = "Stage"
	_stage_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stage_label.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	_stage_label.add_theme_color_override("font_outline_color", ThemeProvider.COLOR_BG_DARK)
	_stage_label.add_theme_constant_override("outline_size", 2)
	column.add_child(_stage_label)
	column.move_child(_stage_label, bar.get_index())
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 0.0
	_translate()
	LocalizationManager.language_changed.connect(_translate)
	# The artwork already has a vertical fade. Anchor type to it rather than
	# covering the lower street with a second opaque box.
	panel.add_theme_stylebox_override(&"panel", StyleBoxEmpty.new())
	panel.anchor_top = 0.90
	panel.anchor_bottom = 0.90
	panel.anchor_right = 0.76
	title.add_theme_font_override("font", ThemeProvider.heading_font())
	title.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM)
	tip.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for line: Label in [title, tip]:
		line.add_theme_color_override("font_outline_color", ThemeProvider.COLOR_BG_DARK)
		line.add_theme_constant_override("outline_size", 2)
	for part: String in ["background", "fill"]:
		var style := StyleBoxFlat.new()
		style.bg_color = ThemeProvider.COLOR_BG_PANEL2 if part == "background" else ThemeProvider.COLOR_AMBER
		style.set_corner_radius_all(2)
		style.set_content_margin_all(0)
		bar.add_theme_stylebox_override(part, style)
	resized.connect(_fit)
	UniversalMobileViewport.insets_changed.connect(_fit)
	if SettingsManager.get_setting("reduce_ui_motion", false):
		tilt = 1.0
	elif tilt < 1.0:
		create_tween().tween_method(_tilt_to, tilt, 1.0, TILT_SEC).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_fit()

func set_stage(percent: float, key: String) -> void:
	_external_progress = true
	_target_progress = maxf(_target_progress, clampf(percent, 0.0, 100.0))
	if key != _stage_key:
		_stage_key = key
		if is_instance_valid(_stage_label):
			_stage_label.text = LocalizationManager.t(_stage_key)

func _translate(_lang: String = "") -> void:
	title.text = LocalizationManager.t(title_key)
	tip.text = LocalizationManager.t(_tip_key)
	if is_instance_valid(_stage_label):
		_stage_label.text = LocalizationManager.t(_stage_key)


## The picture fills the glass at every ratio; what a wide phone cannot show hangs over its edges.
func _tilt_to(share: float) -> void:
	tilt = share
	var spill := maxf(0.0, size.x * 9.0 / 16.0 - size.y) * 0.5
	art.offset_top = spill * (tilt - 1.0)
	art.offset_bottom = spill * (tilt + 1.0)


## The type keeps one physical size on every screen, clear of a notch.
func _fit() -> void:
	_tilt_to(tilt)
	var unit := _Sheet.sheet_scale(get_viewport())
	title.add_theme_font_size_override("font_size", roundi(36.0 * unit))
	tip.add_theme_font_size_override("font_size", roundi(20.0 * unit))
	if is_instance_valid(_stage_label):
		_stage_label.add_theme_font_size_override("font_size", roundi(15.0 * unit))
	bar.custom_minimum_size.y = 6.0 * unit
	column.add_theme_constant_override("separation", roundi(10.0 * unit))
	var safe := UiScale.insets(size)
	panel.offset_left = safe.x
	panel.offset_top = -safe.w
	panel.offset_bottom = -safe.w


func _exit_tree() -> void:
	if is_instance_valid(UniversalMobileViewport) and UniversalMobileViewport.insets_changed.is_connected(_fit):
		UniversalMobileViewport.insets_changed.disconnect(_fit)
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_translate):
		LocalizationManager.language_changed.disconnect(_translate)


func _pulse(delta: float) -> void:
	if SettingsManager.get_setting("reduce_ui_motion", false) or bar.value >= 99.5:
		bar.modulate.a = 1.0
		return
	_pulse_phase += delta * 4.2
	bar.modulate.a = 0.80 + 0.20 * (0.5 + 0.5 * sin(_pulse_phase))


func _process(delta: float) -> void:
	_pulse(delta)
	if _finishing:
		return
	if _external_progress:
		# Advance smoothly without ever snapping backwards or faking 100% early.
		var step := maxf(delta * 60.0, (_target_progress - bar.value) * minf(1.0, delta * 8.0))
		bar.value = maxf(bar.value, minf(_target_progress, bar.value + step))
		if _target_progress >= 100.0 and bar.value >= 99.5:
			bar.value = 100.0
			bar.modulate.a = 1.0
			_finishing = true
			set_process(false)
			_finish()
		return
	var cap := 92.0
	if duration <= 0.0 or not is_finite(duration) or SettingsManager.get_setting("reduce_ui_motion", false):
		_target_progress = cap
		bar.value = cap
	else:
		_target_progress = minf(cap, _target_progress + delta * cap / duration)
		bar.value = maxf(bar.value, _target_progress)
	if _target_progress >= 55.0 and _stage_key == "LOADING_STAGE_BOOT":
		_stage_key = "LOADING_STAGE_WARMUP"
		if is_instance_valid(_stage_label):
			_stage_label.text = LocalizationManager.t(_stage_key)
	if bar.value >= cap:
		_finishing = true
		set_process(false)
		_finish()

func _finish() -> void:
	set_stage(100.0, "LOADING_STAGE_READY")
	bar.value = 100.0
	bar.modulate.a = 1.0
	# Let the actual artwork survive the route change. No screenshot, readback
	# or second copy of the splash texture is required on mobile.
	UIManager.hold_boot_curtain($BootCurtain, false)
	Routes.to_menu()
