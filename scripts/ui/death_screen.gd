extends Control
const _LAYOUT := preload("res://scripts/ui/terminal_layout.gd")
var _summary: Dictionary = {}
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)

func _exit_tree() -> void:
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)

func _on_language_changed(_lang: String) -> void:
	_apply_localization()

var _t: Label
var _s: Label
var _d: Label
var _b: Button
var _b2: Button
var _revive: Button

func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var vb: VBoxContainer = _LAYOUT.build(self, true)
	_t = Label.new()
	_t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_t.add_theme_font_size_override("font_size", 28)
	_t.add_theme_font_override("font", ThemeProvider.heading_font())
	_t.add_theme_color_override("font_color", ThemeProvider.COLOR_DANGER_TEXT)
	_t.add_theme_color_override("font_outline_color", ThemeProvider.COLOR_BG_DARK)
	_t.add_theme_constant_override("outline_size", 2)
	_t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	vb.add_child(_t)
	_s = Label.new()
	_s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_s.add_theme_constant_override("line_spacing", 3)
	_s.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_s.add_theme_color_override("font_color", UnslopThemeStyler.INK)
	vb.add_child(_s)
	_d = Label.new()
	_LAYOUT.style_stats(_d)
	_d.add_theme_font_override("font", ThemeProvider.mono_font())
	vb.add_child(_d)
	# The screen is built once and shown on every death: the figures are read when it appears.
	visibility_changed.connect(func() -> void:
		if visible:
			_capture_summary()
			_apply_localization()
			_LAYOUT.reveal(self)
			if is_instance_valid(_b) and _b.is_inside_tree():
				_b.grab_focus())
	CraftThemeBridge.add_rule(vb, 44.0)
	_revive = Button.new()
	_revive.name = &"Revive"
	CraftThemeBridge.prepare_action(_revive)
	var revive_box := StyleBoxFlat.new()
	revive_box.bg_color = Color(UnslopThemeStyler.ELEVATED, 0.88)
	revive_box.border_color = ThemeProvider.COLOR_AMBER_DIM
	revive_box.border_width_left = 3
	revive_box.border_width_top = 1
	revive_box.border_width_right = 1
	revive_box.border_width_bottom = 1
	revive_box.set_corner_radius_all(3)
	revive_box.content_margin_left = 14.0
	revive_box.content_margin_right = 14.0
	revive_box.content_margin_top = 8.0
	revive_box.content_margin_bottom = 8.0
	_revive.add_theme_stylebox_override(&"normal", revive_box)
	_revive.add_theme_color_override(&"font_color", UnslopThemeStyler.GOLD_HOT)
	_revive.pressed.connect(func() -> void: MapBonuses.watch_ad(true))
	vb.add_child(_revive)
	MapBonuses.changed.connect(_refresh_revive)
	var monitor := Timer.new()
	monitor.timeout.connect(_refresh_revive)
	add_child(monitor)
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			monitor.start()
		else:
			monitor.stop()
			MapBonuses.cancel_revive())
	var actions := BoxContainer.new()
	actions.name = &"EndingActions"
	actions.vertical = true
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_theme_constant_override("separation", 8)
	ThemeSetup.reserve_focus_gap(actions)
	vb.add_child(actions)
	_b = Button.new()
	CraftThemeBridge.prepare_action(_b, true)
	# respawn_after_death() (G16) не трогает дерево сцен, поэтому одного его
	# мало: без перезагрузки на экране оставался бы тот же мёртвый игрок с
	# 0 HP. Перезагружаем игровую сцену, как делает меню.
	_b.pressed.connect(func() -> void:
		if not GameManager.is_dead() or Routes.is_changing():
			return
		if not preload("res://scripts/core/input_service.gd").accept_action(self, &"retry"):
			return
		MapBonuses.cancel_revive()
		GameManager.respawn_after_death()
		Routes.restart_game())
	actions.add_child(_b)
	_b2 = Button.new()
	CraftThemeBridge.prepare_action(_b2)
	_b2.theme_type_variation = &"EditorialLink"
	_b2.pressed.connect(func() -> void:
		MapBonuses.cancel_revive()
		GameManager.return_to_menu())
	actions.add_child(_b2)
	resized.connect(_fit_actions)
	visibility_changed.connect(_fit_actions)
	UniversalMobileViewport.insets_changed.connect(_fit_actions)
	_fit_actions.call_deferred()
	_capture_summary()
	_apply_localization()

func _fit_actions() -> void:
	var minimum := UISFX.pulse_touch_height() * _LAYOUT.sheet_scale(get_viewport())
	for action: Button in [_b, _b2, _revive]:
		action.custom_minimum_size.y = maxf(action.custom_minimum_size.y, minimum)


func _refresh_revive() -> void:
	if not is_visible_in_tree():
		return
	var slots := MapBonuses.ad_slots(true)
	var pending := MapBonuses.ad_in_progress()
	if _revive.has_focus() and (pending or slots == 0):
		_b.grab_focus()
	_revive.visible = slots > 0
	_revive.disabled = pending
	if slots > 0:
		var caption := LocalizationManager.tf("MAP_AD_WATCH", [0, slots]).replace("+0", "%s +%d%%") % [
			LocalizationManager.t("CHAR_HEALTH"), roundi(GameManager.RESPAWN_HP_RATIO * 100)]
		_revive.text = LocalizationManager.t("MAP_AD_WAIT") if pending else LocalizationManager.t("continue") + " · " + caption


func _capture_summary() -> void:
	# A standalone menu recap has only saved run data. Live deaths always
	# use the attempt clock, including a death before the first frame.
	var seconds := GameManager.play_time if GameManager.is_menu() else GameManager.attempt_time
	var player := GameManager.player
	var hint := "TUT_DODGE"
	if player != null and player.has_method("get_battery") and player.get_battery() < SettingsManager.difficulty_scale("overdrive_cost") + 2.0:
		hint = "HUD_BATTERY_LOW"
	elif ProgressTracker.last_hit_by == &"shadow":
		hint = "TUT_FIRST_SHADOW"
	elif Wave2Flow.get_state() == Wave2Flow.STATE_FUSEBOX:
		hint = "OBJ_STEP2_FUSEBOX"
	_summary = {"hint": hint, "killer": ProgressTracker.last_hit_by, "seconds": ProgressTracker.bounded_count(seconds, 2147483647),
		"districts": int(ProgressTracker.get_stats()["districts"]), "total": PowerGrid.all_districts().size(),
		"parts": Wave2Flow.parts_collected(), "docs": ProgressTracker.count_docs()}

func _apply_localization() -> void:
	_t.text = LocalizationManager.t("DEATH_TITLE")
	var killer: StringName = _summary.get("killer", &"")
	_s.text = LocalizationManager.tf("DEATH_KILLED_BY", [LocalizationManager.name_for("MONSTER_", killer, String(killer).capitalize())]) if killer != &"" else LocalizationManager.t("DEATH_BY")
	var seconds: int = _summary.get("seconds", 0)
	var districts: int = _summary.get("districts", 0)
	var total: int = _summary.get("total", 0)
	_d.text = "\n".join([
		LocalizationManager.tf("DEATH_TIME", ["%d:%02d" % [seconds / 60, seconds % 60]]),
		I18nSync.t("OBJ_STEP1_PARTS", {"have": _summary.get("parts", 0), "need": Wave2Flow.REQUIRED_PARTS_PER_DISTRICT}),
		LocalizationManager.tf("DEATH_DISTRICTS", [districts, total, 100 * districts / maxi(total, 1)]),
		LocalizationManager.tf("DEATH_DOCS", [_summary.get("docs", 0), Endings.get_total_documents()]),
		LocalizationManager.t(_summary.hint)])
	_b.text = LocalizationManager.t("retry")
	_b2.text = LocalizationManager.t("back_menu")
	_refresh_revive()
