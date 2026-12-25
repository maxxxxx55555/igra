extends CanvasLayer

const _LAYOUT := preload("res://scripts/ui/terminal_layout.gd")
@onready var _screen: Control = $Control
@onready var _title: Label = $Control/VBoxContainer/Label
@onready var lbl_stats: Label = $Control/VBoxContainer/LblStats
@onready var btn_restart: Button = $Control/VBoxContainer/BtnRestart
@onready var btn_menu: Button = $Control/VBoxContainer/BtnMenu
var _reveal: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var body := _LAYOUT.build(_screen, true)
	var original: VBoxContainer = $Control/VBoxContainer
	for child: Node in original.get_children():
		child.reparent(body, false)
	original.queue_free()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title.add_theme_font_override("font", ThemeProvider.heading_font())
	_title.add_theme_color_override("font_color", ThemeProvider.COLOR_DANGER_TEXT)
	_title.add_theme_color_override("font_outline_color", ThemeProvider.COLOR_BG_DARK)
	_title.add_theme_constant_override("outline_size", 2)
	_LAYOUT.style_stats(lbl_stats)
	lbl_stats.add_theme_font_override("font", ThemeProvider.mono_font())
	CraftThemeBridge.prepare_action(btn_restart, true)
	CraftThemeBridge.prepare_action(btn_menu)
	btn_menu.theme_type_variation = &"EditorialLink"
	LocalizationManager.language_changed.connect(_localize)
	btn_restart.pressed.connect(_on_restart)
	btn_menu.pressed.connect(_on_menu)
	EventBus.player_died.connect(show_game_over)
	hide()

func show_game_over() -> void:
	show()
	get_tree().paused = true
	_localize()
	if _reveal != null and _reveal.is_valid():
		_reveal.kill()
	_reveal = _LAYOUT.reveal(_screen)
	if is_instance_valid(btn_restart) and btn_restart.is_inside_tree():
		btn_restart.grab_focus()


func _localize(_locale: String = "") -> void:
	_title.text = LocalizationManager.t("DEATH_TITLE")
	btn_restart.text = LocalizationManager.t("retry")
	btn_menu.text = LocalizationManager.t("back_menu")
	var time := int(GameManager.play_time)
	var kills := GameManager.enemies_killed
	lbl_stats.text = LocalizationManager.tf("GAME_OVER_STATS", [time, kills])

func _on_restart() -> void:
	if not preload("res://scripts/core/input_service.gd").accept_action(self, &"retry"):
		return
	get_tree().paused = false
	Routes.restart_game()

func _on_menu() -> void:
	get_tree().paused = false
	Routes.to_menu()
