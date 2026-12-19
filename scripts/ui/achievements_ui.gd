extends Control
## Экран достижений.
##
## Здесь лежал свой словарь из четырёх достижений с русскими названиями,
## а настоящих в игре двадцать (AchievementManager.ACHIEVEMENTS, уже с
## ключами локализации). Игрок видел четыре строки по-русски на любом языке
## и не знал об остальных шестнадцати. Теперь список берётся у менеджера
## через get_all() — он же отдаёт переведённые name/description.

## Встроен во вкладку «Кодекса»: тогда экран не рисует свой затемняющий фон
## и кнопку закрытия — их даёт общая рамка, — а панель растягивается на всю
## вкладку вместо центрирования.
var embedded: bool = false

var _list: VBoxContainer
var _counter: Label


func _ready() -> void:
	if not AchievementManager.speedrun_medal_awarded.is_connected(_on_speedrun_medal_awarded):
		AchievementManager.speedrun_medal_awarded.connect(_on_speedrun_medal_awarded)
	if not EventBus.achievement_unlocked.is_connected(_on_achievement_unlocked):
		EventBus.achievement_unlocked.connect(_on_achievement_unlocked)
	# Static audit 2026-09-08: title/close-button text was built once, never
	# retranslated on a live language switch (the achievement rows
	# themselves already refresh fine via _refresh()).
	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)
	_build()

func _exit_tree() -> void:
	if AchievementManager != null and AchievementManager.speedrun_medal_awarded.is_connected(_on_speedrun_medal_awarded):
		AchievementManager.speedrun_medal_awarded.disconnect(_on_speedrun_medal_awarded)
	if EventBus != null and EventBus.achievement_unlocked.is_connected(_on_achievement_unlocked):
		EventBus.achievement_unlocked.disconnect(_on_achievement_unlocked)
	if LocalizationManager != null and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)

func _on_speedrun_medal_awarded(_scope: String, _tier: String, _elapsed: int) -> void:
	_refresh()

func _on_achievement_unlocked(_id: String) -> void:
	_refresh()

func _on_language_changed(_language: String) -> void:
	for c: Node in get_children():
		c.queue_free()
	_build()

func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = CraftThemeBridge.build()
	if not embedded:
		var bg := ColorRect.new()
		bg.color = UnslopThemeStyler.UIWindowFrame.BACKDROP
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(bg)
	var panel := PanelContainer.new()
	if embedded:
		panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	else:
		panel.set_anchors_preset(Control.PRESET_CENTER)
		panel.grow_horizontal = Control.GROW_DIRECTION_BOTH  # centre anchor + grow both = centred
		panel.grow_vertical = Control.GROW_DIRECTION_BOTH
		panel.custom_minimum_size = Vector2(520, 460)
	add_child(panel)
	var vb := VBoxContainer.new()
	panel.add_child(vb)
	var t := Label.new()
	t.visible = not embedded
	t.text = LocalizationManager.t("ACHIEVEMENTS_TITLE")
	t.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_TITLE)
	t.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	_counter = Label.new()
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_counter.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	vb.add_child(_counter)
	# Двадцать достижений с описаниями в фиксированную панель не помещаются.
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.custom_minimum_size = Vector2(440, 240)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL  # in the Codex page the 330 px minimum left 7 of 31 rows in a 600 px page
	vb.add_child(scroll)
	_list = CraftThemeBridge.rail_list(scroll)
	if not embedded:
		var back := Button.new()
		back.text = LocalizationManager.t("ui_close")
		CraftThemeBridge.prepare_action(back)
		back.pressed.connect(func() -> void: UIManager.close(&"achievements"))
		vb.add_child(back)
	_refresh()


func _refresh() -> void:
	for c in _list.get_children():
		c.queue_free()
	var am := get_node_or_null("/root/AchievementManager")
	if am == null or not am.has_method("get_all"):
		return
	var all: Array = am.get_all()
	var done := 0
	for entry: Dictionary in all:
		if bool(entry.get("unlocked", false)):
			done += 1
		_list.add_child(make_card(entry))
	_counter.text = LocalizationManager.tf("ACH_PROGRESS", [done, all.size()])


## The Codex and standalone route keep their own catalogs but share
## the same secret handling, title/description layout and completion badge.
static func make_card(entry: Dictionary) -> PanelContainer:
	var unlocked := bool(entry.get("unlocked", false))
	var is_secret := bool(entry.get("secret", false)) and not unlocked
	var ink := ThemeProvider.COLOR_AMBER if unlocked else ThemeProvider.COLOR_CAPTION_WHITE
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var face := StyleBoxFlat.new()
	face.bg_color = Color(ThemeProvider.COLOR_BG_PANEL2, 0.94)
	face.border_color = ThemeProvider.COLOR_AMBER if unlocked else UnslopThemeStyler.CHECK_EDGE
	face.border_width_left = 3
	face.set_corner_radius_all(3)
	face.content_margin_left = 16.0
	face.content_margin_right = 16.0
	face.content_margin_top = 10.0
	face.content_margin_bottom = 10.0
	card.add_theme_stylebox_override("panel", face)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	card.add_child(row)

	var medal_id := String(entry.get("id", "")).trim_prefix("ach_")
	var path := String(entry.get("badge", "res://assets/textures/icons_v2/ach_medal_v2_%s_96.png" % medal_id))
	if not ResourceLoader.exists(path):
		path = "res://assets/textures/badges/badge_%s_128.webp" % String(entry.get("id", ""))
	var medal := TextureRect.new()
	medal.custom_minimum_size = Vector2(44, 44)
	medal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	medal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	medal.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if ResourceLoader.exists(path):
		medal.texture = load(path)
	medal.modulate.a = 1.0 if unlocked else 0.55
	row.add_child(medal)

	var copy := VBoxContainer.new()
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	copy.add_theme_constant_override("separation", 2)
	row.add_child(copy)
	var title := Label.new()
	title.text = "???" if is_secret else String(entry.get("name", ""))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_override("font", ThemeProvider.heading_font())
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER_HI if unlocked else ThemeProvider.COLOR_TEXT)
	copy.add_child(title)
	if not is_secret:
		var description := Label.new()
		description.text = String(entry.get("description", ""))
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		description.add_theme_font_size_override("font_size", 16)
		description.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
		copy.add_child(description)

	var badge := CraftThemeBridge.status_pill(124.0)
	badge.text = LocalizationManager.t("QUEST_STATUS_DONE").to_upper() if unlocked else LocalizationManager.t("SKILL_LOCKED")
	var pill := StyleBoxFlat.new()
	pill.bg_color = ThemeProvider.COLOR_BG_DARK if unlocked else ThemeProvider.COLOR_IRON
	pill.border_color = ThemeProvider.COLOR_AMBER if unlocked else UnslopThemeStyler.CHECK_EDGE
	pill.set_border_width_all(1)
	pill.set_corner_radius_all(16)
	pill.content_margin_left = 12
	pill.content_margin_right = 12
	badge.add_theme_stylebox_override("normal", pill)
	badge.add_theme_color_override("font_color", ink)
	row.add_child(badge)
	return card
