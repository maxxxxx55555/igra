extends Control

func _ready() -> void:
	theme = CraftThemeBridge.build()
	UnslopThemeStyler.UIWindowFrame.apply($Panel, $Panel/VBox/Title)
	CraftThemeBridge.reveal_sheet($Panel)
	$Panel/VBox/HBox/Yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	$Panel/VBox/HBox/No.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	$Panel/VBox/Title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	$Panel/VBox/Title.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM)
	CraftThemeBridge.prepare_action($Panel/VBox/HBox/Yes)
	ThemeProvider.style_control($Panel/VBox/HBox/Yes, &"danger")
	CraftThemeBridge.prepare_action($Panel/VBox/HBox/No, true)
	_apply_localization()
	if is_visible_in_tree():
		$Panel/VBox/HBox/No.grab_focus()
	# Кнопки в сцене не были ни к чему подключены — окно выхода не работало.
	$Panel/VBox/HBox/Yes.pressed.connect(_on_yes)
	$Panel/VBox/HBox/No.pressed.connect(_on_no)
	if not LocalizationManager.language_changed.is_connected(_apply_localization):
		LocalizationManager.language_changed.connect(_apply_localization)

func _exit_tree() -> void:
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_apply_localization):
		LocalizationManager.language_changed.disconnect(_apply_localization)

## language_changed эмитит код языка. Callable обязан принимать не меньше
## аргументов, чем сигнал, иначе Godot ругается на каждый emit и текст не
## перерисовывается. Параметр со значением по умолчанию сохраняет прямые вызовы.
func _apply_localization(_lang: Variant = null) -> void:
	$Panel/VBox/Title.text = LocalizationManager.t("confirm_quit")
	$Panel/VBox/HBox/Yes.text = LocalizationManager.t("yes")
	$Panel/VBox/HBox/No.text = LocalizationManager.t("no")

func _on_yes() -> void:
	GameManager.quit_game()

func _on_no() -> void:
	Routes.to_menu()
