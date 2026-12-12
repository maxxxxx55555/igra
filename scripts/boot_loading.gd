extends Control

@onready var bar: ProgressBar = $BootCurtain/Panel/VBox/Bar
@onready var title: Label = $BootCurtain/Panel/VBox/Title
@onready var tip: Label = $BootCurtain/Panel/VBox/Tip

const TIPS: Array[String] = ["TIP_1", "TIP_2", "TIP_3", "TIP_4", "TIP_5"]

var duration := 2.5

func _ready() -> void:
	add_to_group("ui_root")
	$BootCurtain.theme = CraftThemeBridge.build()
	title.text = LocalizationManager.t("boot_title")
	tip.text = LocalizationManager.t(TIPS.pick_random())
	tip.add_theme_color_override("font_color", Color("#e8ecef"))
	UnslopThemeStyler.UIWindowFrame.apply($BootCurtain/Panel, title)
	for part: String in ["background", "fill"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#27303c") if part == "background" else Color("#d99b38")
		style.set_content_margin_all(0)
		bar.add_theme_stylebox_override(part, style)

func _process(delta: float) -> void:
	bar.value += delta * bar.max_value / duration
	if bar.value >= bar.max_value:
		set_process(false)
		_finish()

func _finish() -> void:
	# Let the actual artwork survive the route change. No screenshot, readback
	# or second copy of the splash texture is required on mobile.
	UIManager.hold_boot_curtain($BootCurtain)
	Routes.to_menu()
