extends Control
class_name NewGamePlusUI

@onready var ng_label: Label = $Scroll/Center/VBoxContainer/NGLabel
@onready var current_level: Label = $Scroll/Center/VBoxContainer/CurrentLevel
@onready var multiplier_label: Label = $Scroll/Center/VBoxContainer/MultiplierLabel
@onready var activate_button: Button = $Scroll/Center/VBoxContainer/ActivateButton
@onready var back_button: Button = $Scroll/Center/VBoxContainer/BackButton

const KIT := preload("res://scripts/ui/inv_kit.gd")

var _mod_box: VBoxContainer = null
var _actions: HFlowContainer = null
var _steel: StyleBoxFlat = null
var _help_label: Label = null
## arena design audit P3: cleared on every screen open (_ready()/whenever
## UIManager shows this cached screen again), not persisted - tracks only
## "did the player activate NG+ during THIS visit" so Back can offer
## "continue to main menu" instead of silently just closing the overlay.
var _activated_this_visit: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = CraftThemeBridge.build()
	$Scroll.follow_focus = true
	var art := TextureRect.new()
	art.texture = preload("res://assets/textures/screens_v2/character_dim.webp")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.modulate.a = 0.32
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$Background.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := ng_label.get_parent() as VBoxContainer
	var frame := PanelContainer.new()
	var steel := KIT.box(ThemeProvider.COLOR_BG_PANEL, ThemeProvider.COLOR_BORDER, 1, 2, 24)
	steel.border_width_top = 2
	steel.shadow_color = Color(ThemeProvider.COLOR_BG_DARK, 0.72)
	steel.shadow_size = 12
	frame.add_theme_stylebox_override("panel", steel)
	$Scroll/Center.add_child(frame)
	column.reparent(frame)
	UnslopThemeStyler.glass_surface(frame, ThemeProvider.COLOR_BG_PANEL, 1.0)
	_steel = steel
	get_viewport().size_changed.connect(_fit)
	_fit()
	ng_label.add_theme_color_override("font_color", ThemeProvider.COLOR_SODIUM)
	_actions = HFlowContainer.new()
	_actions.alignment = FlowContainer.ALIGNMENT_CENTER
	_actions.add_theme_constant_override("h_separation", 12)
	column.add_child(_actions)
	for action: Button in [activate_button, back_button]:
		action.reparent(_actions)
	ng_label.add_theme_font_override("font", ThemeProvider.heading_font())
	multiplier_label.add_theme_font_override("font", ThemeProvider.mono_font())
	multiplier_label.add_theme_font_size_override("font_size", 16)
	multiplier_label.add_theme_constant_override("line_spacing", 4)
	multiplier_label.add_theme_stylebox_override("normal", KIT.box(KIT.PANEL, ThemeProvider.COLOR_BORDER, 1, 2, 12))
	CraftThemeBridge.prepare_action(activate_button, true)
	CraftThemeBridge.prepare_action(back_button)
	_activated_this_visit = false
	_refresh()
	activate_button.pressed.connect(_on_activate)
	back_button.pressed.connect(_on_back)
	# Static audit 2026-09-08: this screen is cached by UIManager (never
	# freed, just hidden) - a language change while it's closed left it
	# stale next time it reopened, since nothing called _refresh() again.
	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)
	# the screen is cached: every showing is a new visit (it stayed "activated" and the list stale until the app restarted)
	visibility_changed.connect(func() -> void:
		if visible:
			_activated_this_visit = false
			_refresh())

## The canvas is never smaller than 1280x720. A small phone shrinks it, so the sheet grows by the same amount.
func _fit() -> void:
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(get_viewport())
	var vp := get_viewport_rect().size
	var inset := UiScale.insets(vp)
	var top_pad := maxf(14.0, inset.y + 6.0)
	var bottom_pad := maxf(14.0, inset.w + 10.0)
	var scroll := $Scroll as ScrollContainer
	scroll.set_anchors_preset(Control.PRESET_TOP_LEFT)
	scroll.scale = Vector2.ONE * unit
	scroll.position = Vector2(0.0, top_pad)
	scroll.size = Vector2(vp.x, maxf(120.0, vp.y - top_pad - bottom_pad)) / unit
	# On a low screen both actions share one row and the frame draws in, so the way back needs no scrolling.
	var low := scroll.size.y <= 440.0
	for action: Button in [activate_button, back_button]:
		action.custom_minimum_size = Vector2(270 if low else 320, 52)
	_steel.content_margin_top = 10.0 if low else 24.0
	_steel.content_margin_bottom = maxf(14.0, _steel.content_margin_top)
	multiplier_label.add_theme_constant_override("line_spacing", 0 if low else 4)


func _exit_tree() -> void:
	if LocalizationManager != null and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)

func _on_language_changed(_language: String) -> void:
	_refresh()

func _refresh() -> void:
	var ng = NewGamePlus.get_current_ng_plus()
	var max_ng = NewGamePlus.get_max_ng_plus()
	ng_label.text = LocalizationManager.tf("NG_PLUS_LEVEL", [ng, max_ng])
	var run_label := LocalizationManager.tf("NG_PLUS_LABEL", [ng]) if ng > 0 else LocalizationManager.t("NG_PLUS_BASE_GAME")
	current_level.text = LocalizationManager.tf("NG_PLUS_CURRENT_RUN", [run_label])

	var mult = NewGamePlus.get_difficulty_multiplier()
	multiplier_label.text = (
		LocalizationManager.tf("NG_PLUS_STAT_XP", [mult.xp_multiplier]) + "\n" +
		LocalizationManager.tf("NG_PLUS_STAT_ENEMY_HP", [mult.enemy_hp_multiplier]) + "\n" +
		LocalizationManager.tf("NG_PLUS_STAT_ENEMY_DMG", [mult.enemy_damage_multiplier]) + "\n" +
		LocalizationManager.tf("NG_PLUS_STAT_PLAYER_DMG", [mult.player_damage_multiplier]) + "\n" +
		LocalizationManager.tf("NG_PLUS_STAT_LOOT", [mult.loot_chance_multiplier])
	)

	var counted := _activated_this_visit or NewGamePlus.get_banked_runs().has(SaveSystem.get_run_id())
	activate_button.disabled = ng >= max_ng or counted
	if ng >= max_ng:
		activate_button.text = LocalizationManager.t("NGP_AT_LIMIT")
	elif counted:
		activate_button.text = LocalizationManager.t("NGP_RUN_ALREADY_COUNTED")
	else:
		activate_button.text = LocalizationManager.tf("NGP_ACTIVATE_ACTION", [ng + 1])
	back_button.text = LocalizationManager.t("NGP_BACK_CONTINUE") if _activated_this_visit \
		else LocalizationManager.t("NGP_BACK_RETURN")
	if _help_label == null:
		_help_label = Label.new()
		_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_help_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_help_label.modulate.a = 0.75
		ng_label.get_parent().add_child(_help_label)
		ng_label.get_parent().move_child(_help_label, ng_label.get_index() + 1)
	_help_label.text = LocalizationManager.tf("NGP_ACTIVATE_FEEDBACK", [ng]) if _activated_this_visit else LocalizationManager.t("NGP_ACTIVATE_HELP")  # a toast of it stood on the last button
	_refresh_modifiers()

## Один выбор модификатора на каждый уровень NG+. Список строится кодом, а не
## лежит в .tscn: модификаторы — контентные данные, их количество может
## измениться без правки сцены.
func _refresh_modifiers() -> void:
	if _mod_box == null:
		_mod_box = VBoxContainer.new()
		_mod_box.add_theme_constant_override("separation", 8)
		ng_label.get_parent().add_child(_mod_box)
		ng_label.get_parent().move_child(_mod_box, _actions.get_index())
	for child in _mod_box.get_children():
		child.queue_free()
	var mods: Array = NewGamePlus.get_modifiers()
	if mods.is_empty() or NewGamePlus.get_current_ng_plus() < 1:
		return
	var active: Array = NewGamePlus.get_active_modifiers()
	var title := Label.new()
	title.text = LocalizationManager.tf("NGP_PICK_TITLE", [active.size(), NewGamePlus.get_current_ng_plus()])
	title.add_theme_font_override("font", ThemeProvider.heading_font())
	title.add_theme_color_override("font_color", KIT.AMBER)
	_mod_box.add_child(title)
	# Сводка по «не-множительным» ручкам модификаторов: значения идут через
	# потреблённые геттеры NewGamePlus, а не читаются из эффектов напрямую.
	var knobs := Label.new()
	var on := LocalizationManager.t("opt_on")
	var off := LocalizationManager.t("opt_off")
	knobs.text = LocalizationManager.tf("NGP_KNOBS_SUMMARY", [
		on if NewGamePlus.are_hints_enabled() else off,
		NewGamePlus.get_enemy_speed_multiplier(),
		NewGamePlus.get_modifier_multiplier("rewards"),
		on if NewGamePlus.get_outage_seconds() > 0.0 else off,
	])
	knobs.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
	knobs.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mod_box.add_child(knobs)
	for m in mods:
		var id := String(m.get("id", ""))
		var keys: Dictionary = m.get("i18n_keys", {})
		var btn := Button.new()
		btn.text = "%s — %s" % [
			LocalizationManager.t(String(keys.get("name", id))),
			LocalizationManager.t(String(keys.get("desc", ""))),
		]
		CraftThemeBridge.prepare_action(btn)
		KIT.style_choice(btn)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.add_theme_stylebox_override("normal", KIT.box(KIT.PANEL, ThemeProvider.COLOR_BORDER, 1, 2, 14))
		btn.add_theme_stylebox_override("disabled", KIT.box(ThemeProvider.COLOR_BG_DARK, ThemeProvider.COLOR_BORDER, 1, 2, 14))
		if id in active:
			btn.add_theme_stylebox_override("disabled", btn.get_theme_stylebox("pressed"))
			btn.add_theme_color_override("font_disabled_color", KIT.AMBER)
			btn.disabled = true
			btn.text = "[•] " + btn.text
		elif not NewGamePlus.can_select(id):
			btn.disabled = true
		else:
			btn.pressed.connect(func() -> void:
				if NewGamePlus.select_modifier(id):
					UISFX.click()
					_refresh())
		_mod_box.add_child(btn)

func _on_activate() -> void:
	if _activated_this_visit or activate_button.disabled:
		return
	if NewGamePlus.activate_ng_plus():
		_activated_this_visit = true
		_refresh()
	elif NewGamePlus.get_banked_runs().has(SaveSystem.get_run_id()):
		UIManager.show_notification(LocalizationManager.t("NGP_RUN_ALREADY_COUNTED"))

## arena design audit P3: before activation this just closes the overlay
## (back to the ending/wherever it was opened from); after an activation
## this visit, it routes to the main menu instead - the only place "Play"
## (the actual NG+ run start) lives - via the same close-blocking-screens
## path GameManager.return_to_menu() already uses.
func _on_back() -> void:
	UIManager.close(&"new_game_plus")
	if _activated_this_visit:
		GameManager.return_to_menu()
