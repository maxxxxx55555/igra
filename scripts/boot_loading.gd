extends Control

@onready var bar: ProgressBar = $BootCurtain/Panel/VBox/Bar
@onready var title: Label = $BootCurtain/Panel/VBox/Title
@onready var tip: Label = $BootCurtain/Panel/VBox/Tip

const TIPS: Array[String] = ["TIP_1", "TIP_2", "TIP_3", "TIP_4", "TIP_5"]

var duration := 2.5
var _tip_key: String

func _ready() -> void:
	add_to_group("ui_root")
	$BootCurtain.theme = CraftThemeBridge.build()
	_tip_key = TIPS.pick_random()
	_translate()
	LocalizationManager.language_changed.connect(_translate)
	# The artwork already has a vertical fade. Anchor type to it rather than
	# covering the lower street with a second opaque box.
	var panel := $BootCurtain/Panel as PanelContainer
	panel.add_theme_stylebox_override(&"panel", StyleBoxEmpty.new())
	panel.anchor_top = 0.90
	panel.anchor_bottom = 0.90
	panel.anchor_right = 0.76
	$BootCurtain/Panel/VBox.add_theme_constant_override("separation", 12)
	title.add_theme_font_override("font", ThemeProvider.heading_font())
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM)
	tip.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	tip.add_theme_font_size_override("font_size", 18)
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

func _translate(_lang: String = "") -> void:
	title.text = LocalizationManager.t("boot_title")
	tip.text = LocalizationManager.t(_tip_key)


func _exit_tree() -> void:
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
