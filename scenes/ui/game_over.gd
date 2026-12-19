extends CanvasLayer

const _LAYOUT := preload("res://scripts/ui/terminal_layout.gd")
var _screen: Control
var _reason: String = ""
var _subtitle: Label
var _reveal: Tween


func _ready() -> void:
	hide()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_screen = Control.new()
	add_child(_screen)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var body := _LAYOUT.build(_screen, true)
	var title := Label.new()
	title.text = "DEATH_TITLE"
	title.add_theme_font_override("font", ThemeProvider.heading_font())
	title.add_theme_color_override("font_color", UnslopThemeStyler.GOLD_HOT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(title)
	_subtitle = Label.new()
	_LAYOUT.style_stats(_subtitle)
	body.add_child(_subtitle)
	for key: String in ["BTN_RESTART", "BTN_LOAD", "DEATH_MAIN_MENU"]:
		var action := Button.new()
		action.text = key
		CraftThemeBridge.prepare_action(action, key == "BTN_RESTART")
		match key:
			"BTN_RESTART": action.pressed.connect(_on_restart)
			"BTN_LOAD": action.pressed.connect(_on_load)
			"DEATH_MAIN_MENU": action.pressed.connect(_on_main_menu)
		body.add_child(action)


func _show_ui(reason: String = "") -> void:
	_reason = reason
	_subtitle.text = _reason if not _reason.is_empty() else "DEATH_BY"
	show()
	get_tree().paused = true
	if _reveal != null and _reveal.is_valid():
		_reveal.kill()
	_reveal = _LAYOUT.reveal(_screen)


func _on_restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()

func _on_load() -> void:
	if SaveSystem and SaveSystem.has_method("load_slot"):
		SaveSystem.load_slot(1)
	get_tree().paused = false
	get_tree().reload_current_scene()

func _on_main_menu() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/main_3d.tscn")
