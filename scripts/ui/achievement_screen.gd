extends CanvasLayer

@onready var list: VBoxContainer = $Control/ScrollContainer/VBoxContainer
@onready var btn_back: Button = $Control/BtnBack

func _ready() -> void:
	$Control/ColorRect.color = UnslopThemeStyler.SLATE
	$Control/Label.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM)
	$Control/ScrollContainer.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list.add_theme_constant_override("separation", 14)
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
		var hbox := HBoxContainer.new()
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(48, 48)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var badge_path := "res://assets/textures/badges/badge_%s_128.webp" % String(id)
		if ResourceLoader.exists(badge_path):
			icon.texture = load(badge_path)
		icon.modulate = Color(1, 1, 1) if ach.unlocked else Color(0.3, 0.3, 0.3)
		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.text = "%s: %s" % [ach.title, ach.description]
		if ach.unlocked:
			lbl.text += " [✓]"
		hbox.add_child(icon)
		hbox.add_child(lbl)
		list.add_child(hbox)
