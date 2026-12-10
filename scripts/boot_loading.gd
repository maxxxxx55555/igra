extends Control

@onready var bar: ProgressBar = $Panel/VBox/Bar
@onready var title: Label = $Panel/VBox/Title
@onready var tip: Label = $Panel/VBox/Tip

const TIPS: Array[String] = ["TIP_1", "TIP_2", "TIP_3", "TIP_4", "TIP_5"]

const SPLASH := "res://assets/ui/boot_splash_1920x1080.png"

var duration := 2.5

func _ready() -> void:
	add_to_group("ui_root")
	if ResourceLoader.exists(SPLASH):
		$Artwork.texture = load(SPLASH)
	title.text = LocalizationManager.t("boot_title")
	tip.text = LocalizationManager.t(TIPS.pick_random())
	tip.add_theme_color_override("font_color", Color("#e8ecef"))
	UnslopThemeStyler.UIWindowFrame.apply($Panel, title)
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
	Routes.to_menu()
