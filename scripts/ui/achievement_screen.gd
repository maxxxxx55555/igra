extends CanvasLayer

const Cards := preload("res://scripts/ui/achievements_ui.gd")

var list: VBoxContainer
@onready var btn_back: Button = $Control/BtnBack

func _ready() -> void:
	$Control/ColorRect.color = UnslopThemeStyler.SLATE
	$Control/Label.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM)
	$Control.theme = CraftThemeBridge.build()
	list = CraftThemeBridge.rail_list($Control/ScrollContainer)
	CraftThemeBridge.prepare_action(btn_back)
	btn_back.pressed.connect(func(): Routes.to_menu())
	LocalizationManager.language_changed.connect(_populate)
	_populate()

func _populate(_language: String = "") -> void:
	for row in list.get_children():
		row.queue_free()
	$Control/Label.text = LocalizationManager.t("ACHIEVEMENTS_TITLE")
	if not AchievementManager:
		return
	var ach_dict: Dictionary = AchievementManager.get_achievements()
	for id in ach_dict.keys():
		var ach: Dictionary = ach_dict[id]
		ach["badge"] = "res://assets/textures/badges/badge_%s_128.webp" % String(id)
		list.add_child(Cards.make_card(ach))
