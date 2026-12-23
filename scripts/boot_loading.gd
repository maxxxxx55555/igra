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

func _ready() -> void:
	add_to_group("ui_root")
	$BootCurtain.theme = CraftThemeBridge.build()
	_tip_key = TIPS.pick_random()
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

func _translate(_lang: String = "") -> void:
	title.text = LocalizationManager.t(title_key)
	tip.text = LocalizationManager.t(_tip_key)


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
	bar.custom_minimum_size.y = 6.0 * unit
	column.add_theme_constant_override("separation", roundi(12.0 * unit))
	var safe := UiScale.insets(size)
	panel.offset_left = safe.x
	panel.offset_top = -safe.w
	panel.offset_bottom = -safe.w


func _exit_tree() -> void:
	if is_instance_valid(UniversalMobileViewport) and UniversalMobileViewport.insets_changed.is_connected(_fit):
		UniversalMobileViewport.insets_changed.disconnect(_fit)
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_translate):
		LocalizationManager.language_changed.disconnect(_translate)


func _process(delta: float) -> void:
	if duration <= 0.0 or not is_finite(duration) or SettingsManager.get_setting("reduce_ui_motion", false):
		bar.value = bar.max_value
	else:
		bar.value += delta * bar.max_value / duration
	if bar.value >= bar.max_value:
		set_process(false)
		_finish()

func _finish() -> void:
	# Let the actual artwork survive the route change. No screenshot, readback
	# or second copy of the splash texture is required on mobile.
	UIManager.hold_boot_curtain($BootCurtain)
	Routes.to_menu()
