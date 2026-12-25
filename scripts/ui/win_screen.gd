extends Control
var _medal := SpeedrunBadge.new()
## Экран победы. Показывает ту концовку, которую игрок действительно
## заслужил, а не один фиксированный текст.
##
## EndingsManager считает пять концовок (Свет / Надежда / Выживший /
## Тьма / Истина) по восстановленным районам, документам и секретам —
## и его результат нигде не показывался: экран всегда писал «Свет
## вернулся в город». Теперь берём выбранную концовку и её описание,
## а заодно показываем итоговую статистику забега.

## The panel behind the ending: the colour of an ending's title is read against it (ENDC1).
const _LAYOUT := preload("res://scripts/ui/terminal_layout.gd")
const BG := _LAYOUT.PANEL_COLOR

var _title: Label = null
var _subtitle: Label = null
var _stats: Label = null
var _menu_btn: Button = null
var _more_btn: Button = null
var _share_btn: Button = null

func _ready() -> void:
	_build()
	visibility_changed.connect(func() -> void:
		if visible:
			_title.modulate.a = 1.0
			_subtitle.modulate.a = 1.0
			_refresh()
			if not has_meta(&"_tls_reveal_tween"):
				_LAYOUT.reveal(self)
			if _more_btn.is_inside_tree():
				_more_btn.grab_focus())
	# the screen opens on the state change, a moment before the ending is worked out: it showed the one left from before
	EndingsManager.ending_reached.connect(_on_ending)
	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)
	_refresh()

func _on_ending(id: StringName) -> void:
	_refresh()
	if is_visible_in_tree():
		_LAYOUT.reveal_ending(self, id, _title, _subtitle)

func _exit_tree() -> void:
	if is_instance_valid(EndingsManager) and EndingsManager.ending_reached.is_connected(_on_ending):
		EndingsManager.ending_reached.disconnect(_on_ending)
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)

func _on_language_changed(_lang: String) -> void:
	_refresh()

func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var vb: VBoxContainer = _LAYOUT.build(self)

	_title = Label.new()
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.add_theme_font_size_override("font_size", 28)
	_title.add_theme_font_override("font", ThemeProvider.heading_font())
	_title.add_theme_color_override("font_color", AntiSlopThemeDirector.COL_PARCHMENT)
	_title.add_theme_color_override("font_outline_color", ThemeProvider.COLOR_BG_DARK)
	_title.add_theme_constant_override("outline_size", 2)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	vb.add_child(_title)

	_subtitle = Label.new()
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle.add_theme_constant_override("line_spacing", 3)
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_subtitle.add_theme_color_override("font_color", UnslopThemeStyler.INK)
	vb.add_child(_subtitle)
	CraftThemeBridge.add_rule(vb, 48.0)

	_stats = Label.new()
	_LAYOUT.style_stats(_stats)
	_stats.add_theme_font_override("font", ThemeProvider.mono_font())
	vb.add_child(_stats)
	vb.add_child(_medal)

	# GOLD MASTER v5 hooks pass: "One More Run" — the ending is the exact
	# moment a player is most likely to want another go. Opens the existing
	# NG+ confirm screen (multipliers shown there) rather than jumping
	# straight into a harder run unannounced.
	var actions := BoxContainer.new()
	actions.name = &"EndingActions"
	actions.vertical = true
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_theme_constant_override("separation", 8)
	ThemeSetup.reserve_focus_gap(actions)
	vb.add_child(actions)
	_more_btn = Button.new()
	CraftThemeBridge.prepare_action(_more_btn, true)
	_more_btn.custom_minimum_size = Vector2(0, 48)
	_more_btn.pressed.connect(func() -> void: UIManager.open(&"new_game_plus"))
	actions.add_child(_more_btn)

	# GOLD MASTER v5 hooks pass: copies a shareable run summary to the
	# clipboard (DisplayServer.clipboard_set) — works on every platform
	# Godot ships to, including Android, without a native share-sheet
	# plugin this session has no way to verify on a real device. Player
	# pastes it wherever they like. Honest scope: not an Android
	# Intent.ACTION_SEND (that needs a small plugin — see GAP_TO_IDEAL.md).
	_share_btn = Button.new()
	CraftThemeBridge.prepare_action(_share_btn)
	_share_btn.theme_type_variation = &"EditorialLink"
	_share_btn.custom_minimum_size = Vector2(0, 48)
	_share_btn.pressed.connect(_on_share_pressed)
	actions.add_child(_share_btn)

	_menu_btn = Button.new()
	CraftThemeBridge.prepare_action(_menu_btn)
	_menu_btn.theme_type_variation = &"EditorialLink"
	_menu_btn.custom_minimum_size = Vector2(0, 48)
	_menu_btn.pressed.connect(func() -> void: GameManager.return_to_menu())
	actions.add_child(_menu_btn)

func _refresh() -> void:
	if _title == null:
		return
	# Static audit 2026-09-08: button text was set once in _build() and
	# never retranslated; _refresh() already reruns on every visibility_
	# changed(visible), which is the natural retranslation point here.
	_menu_btn.text = LocalizationManager.t("BTN_MAIN_MENU")
	# arena design audit P3: "One More Run" implied pressing it started a
	# harder run immediately; it only opens the NG+ setup screen.
	_more_btn.text = LocalizationManager.t("NGP_SETUP_ACTION")
	_share_btn.text = LocalizationManager.t("BTN_SHARE")
	_share_btn.visible = SettingsManager == null or SettingsManager.get_setting("share_enabled", true)
	var em := get_node_or_null("/root/EndingsManager")
	var data: Dictionary = {}
	if em != null and em.has_method("get_ending_data"):
		data = em.get_ending_data()
		_LAYOUT.set_ending(self, em.get_ending())
	_title.text = String(data.get("title", LocalizationManager.t("VICTORY_TITLE")))
	_subtitle.text = String(data.get("description", ""))
	if em != null and _LAYOUT.MOODS.has(String(em.get_ending())):
		_title.add_theme_color_override("font_color", _LAYOUT.MOODS[String(em.get_ending())][1])

	var pt := get_node_or_null("/root/ProgressTracker")
	var pg := get_node_or_null("/root/PowerGrid")
	var docs: int = pt.count_docs() if pt != null else 0
	var total_docs: int = Endings.get_total_documents()
	var districts: int = 0
	if pg != null:
		for d in pg.all_districts():
			if d.stage >= DistrictData.Stage.FULL:
				districts += 1
	_medal.show_scope("city")
	_stats.text = LocalizationManager.tf("WIN_SUMMARY",
		[districts, Endings.TOTAL_DISTRICTS, docs, total_docs]).replace("   ", "\n")

	var goal: String
	if districts < Endings.TOTAL_DISTRICTS:
		goal = LocalizationManager.tf("DAILY_RESTORE_DISTRICTS", [Endings.TOTAL_DISTRICTS - districts])
	elif docs < total_docs:
		goal = "%s · %s +%d" % [LocalizationManager.t("END_TRUTH_TITLE"), LocalizationManager.t("JOURNAL_TAB_DOCUMENTS"), total_docs - docs]
	elif NewGamePlus.get_current_ng_plus() < NewGamePlus.MAX_NG_PLUS:
		goal = LocalizationManager.tf("NGP_ACTIVATE_ACTION", [NewGamePlus.get_current_ng_plus() + 1])
	else:
		goal = LocalizationManager.t("NGP_SETUP_ACTION")
	_stats.text += "\n› " + goal

## Split from _on_share_pressed() so a headless probe can assert on the
## built text directly — DisplayServer.clipboard_set/get is a real OS
## clipboard call that the --headless display driver does not back, so
## round-tripping through it is not something this session can verify.
func _build_share_text() -> String:
	var em := get_node_or_null("/root/EndingsManager")
	var ending_title: String = String(em.get_ending_data().get("title", "")) if em != null else ""
	var pg := get_node_or_null("/root/PowerGrid")
	var districts := 0
	if pg != null:
		for d in pg.all_districts():
			if d.stage >= DistrictData.Stage.FULL:
				districts += 1
	var total: int = Endings.TOTAL_DISTRICTS
	return LocalizationManager.tf("SHARE_TEXT", [ending_title, districts, total])

func _on_share_pressed() -> void:
	DisplayServer.clipboard_set(_build_share_text())
	EventBus.inventory_notice.emit(LocalizationManager.t("SHARE_COPIED"))
