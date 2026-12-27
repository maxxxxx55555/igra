extends Control
## Встроен во вкладку «Кодекса»: тогда экран не рисует свой затемняющий фон
## и кнопку закрытия — их даёт общая рамка, — а панель растягивается на всю
## вкладку вместо центрирования.
var embedded: bool = false
const ItemIcons := preload("res://scripts/ui/item_icons.gd")
const DIFFICULTY_KEYS: Array[String] = ["diff_easy", "diff_normal", "diff_hard"]

func _ready() -> void:
	_build()
	# Static audit 2026-09-08: title/close-button text was built once, never
	# retranslated on a live language switch. Same rebuild pattern as
	# settings_screen.gd/quest_journal.gd.
	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)
	# The Codex keeps its pages and this one read the game when it was built: shown again, it reads the game again.
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			_rebuild())

func _exit_tree() -> void:
	if LocalizationManager != null and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)

func _on_language_changed(_language: String) -> void:
	_rebuild()

func _rebuild() -> void:
	for c in get_children():
		c.queue_free()
	_build()
func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = CraftThemeBridge.build()
	if not embedded:
		# V2 SKIN WIRING P4: real background art over the old flat tint.
		var bg_path := "res://assets/textures/screens_v2/character_dim.webp"
		if ResourceLoader.exists(bg_path):
			var bg_tex := TextureRect.new()
			bg_tex.texture = load(bg_path)
			bg_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			bg_tex.stretch_mode = TextureRect.STRETCH_SCALE
			bg_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
			add_child(bg_tex)
			var tint := ColorRect.new()
			tint.color = UnslopThemeStyler.UIWindowFrame.BACKDROP
			tint.set_anchors_preset(Control.PRESET_FULL_RECT)
			add_child(tint)
		else:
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
	panel.custom_minimum_size = Vector2(460, 360)
	add_child(panel)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	panel.add_child(hb)
	# P2 (FINAL INTEGRATION wave): real player render, side panel next to
	# the stats column - delivered mid-session (REPORT_UNBLOCK_V2.md),
	# this was logged as blocked/missing earlier in this same session.
	var render_path := "res://assets/textures/renders_v2/player_512x768.webp"
	if ResourceLoader.exists(render_path):
		var render := TextureRect.new()
		render.custom_minimum_size = Vector2(128, 192)
		render.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		render.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		hb.add_child(render)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(vb)
	var t := Label.new()
	t.visible = not embedded
	t.text = LocalizationManager.t("STATS_TITLE")
	t.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_TITLE)
	t.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	var tabs := TabContainer.new()
	tabs.get_tab_bar().custom_minimum_size.y = 48
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(tabs)
	var s := ProgressTracker.get_stats()
	var overall := _tab(tabs, "STATS_TAB_OVERALL")
	_line(overall, LocalizationManager.t("STATS_LEVEL"), "%d" % XpManager.get_level(), "icon_medal")
	_line(overall, LocalizationManager.t("STATS_COINS"), "%d" % CoinWallet.get_coins(), "coin")
	_line(overall, LocalizationManager.t("STATS_TIME"), LocalizationManager.tf("STATS_SECONDS", [int(s["time_played"])]), "icon_watch")
	_line(overall, LocalizationManager.t("STATS_DIFFICULTY"), LocalizationManager.t(DIFFICULTY_KEYS[clampi(int(SettingsManager.get_setting("difficulty", 1)), 0, 2)]), "icon_eye")
	_line(overall, LocalizationManager.t("STATS_NGPLUS"), "%d" % NewGamePlus.get_current_ng_plus(), "ancient_key")
	_line(overall, LocalizationManager.t("STATS_DISTRICTS"), "%d / %d" % [s["districts"], PowerGrid.all_districts().size()], "icon_lamp")
	_line(overall, LocalizationManager.t("STATS_DEATHS"), "%d" % ProgressTracker.deaths, "icon_drop")
	var combat := _tab(tabs, "STATS_TAB_COMBAT")
	_line(combat, LocalizationManager.t("STATS_KILLS"), "%d" % s["kills"], "icon_skull")
	_line(combat, LocalizationManager.t("STATS_SHADOWS"), "%d" % ProgressTracker.shadow_kills, "icon_match")
	_line(combat, LocalizationManager.t("STATS_SHOTS"), "%d" % ProgressTracker.shots, "icon_ammo")
	_line(combat, LocalizationManager.t("STATS_DAMAGE_TAKEN"), "%d" % int(ProgressTracker.damage_taken), "icon_health")
	for id in ProgressTracker.kills_by:
		_line(combat, LocalizationManager.name_for("MONSTER_", StringName(id), String(id).capitalize()), "%d" % ProgressTracker.kills_by[id], "portrait", _head(String(id)))
	var explore := _tab(tabs, "STATS_TAB_EXPLORATION")
	_line(explore, LocalizationManager.t("STATS_SECRETS"), "%d / %d" % [s["secrets"], ProgressTracker.MAX_SECRETS], "document")
	_line(explore, LocalizationManager.t("STATS_PUZZLES"), "%d" % s["puzzles"], "fuse")
	_line(explore, LocalizationManager.t("STATS_DISTANCE"), LocalizationManager.tf("STATS_METERS", [int(ProgressTracker.distance)]), "icon_boot")
	_line(explore, LocalizationManager.t("STATS_JUMPS"), "%d" % ProgressTracker.jumps, "backpack")
	_line(explore, LocalizationManager.t("STATS_ITEMS"), "%d" % ProgressTracker.items_picked, "case")
	var collection := _tab(tabs, "STATS_TAB_COLLECTION")
	_line(collection, LocalizationManager.t("STATS_CRAFTED"), "%d" % ProgressTracker.crafted, "tool")
	_line(collection, LocalizationManager.t("STATS_DOCUMENTS"), "%d / %d" % [ProgressTracker.count_docs(), Endings.get_total_documents()], "document")
	_line(collection, LocalizationManager.t("STATS_PHOTOS"), "%d / %d" % [SaveSystem.get_photo_count(), ProgressTracker.photo_total()], "photo")
	_line(collection, LocalizationManager.t("STATS_BLUEPRINTS"), "%d / %d" % [ProgressTracker.blueprints_known(), ProgressTracker.BLUEPRINT_IDS.size()], "blueprint")
	_line(collection, LocalizationManager.t("STATS_WEAPONS"), "%d / %d" % [ProgressTracker.get_weapons().size(), ProgressTracker.WEAPON_IDS.size()], "rifle")
	var seen := 0
	for id in Encyclopedia.all_ids():
		seen += int(Encyclopedia.is_unlocked(id))
	_line(collection, LocalizationManager.t("STATS_BESTIARY"), "%d / %d" % [seen, Encyclopedia.all_ids().size()], "icon_skull")
	_line(collection, LocalizationManager.t("STATS_SKILLS"), "%d" % SkillTreeManager.get_unlocked_skills().size(), "icon_medal")

	# GOLD MASTER v5 hooks pass: local leaderboard — top runs by fastest
	# win, independent of SaveSystem's save/reset cycle (a New Game must
	# not erase past records).
	if LocalLeaderboard != null and LocalLeaderboard.has_runs():
		var lb_title := Label.new()
		lb_title.text = LocalizationManager.t("LEADERBOARD_TITLE")
		lb_title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
		overall.add_child(lb_title)
		var i := 1
		for run in LocalLeaderboard.get_top_runs(5):
			var mins := int(run["time"]) / 60
			var secs := int(run["time"]) % 60
			_line(overall, "#%d" % i, "%02d:%02d  ·  %s: %d  ·  %s: %d" %
				[mins, secs, LocalizationManager.t("STATS_DISTRICTS"), run["districts"], LocalizationManager.t("STATS_KILLS"), run["kills"]], "")
			i += 1

	CraftThemeBridge.follow_native_tabs(tabs)
	if not embedded:
		var b := Button.new()
		b.custom_minimum_size.y = 48.0
		b.text = LocalizationManager.t("ui_close")
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void: UIManager.close(&"stats"))
		vb.add_child(b)
## One tab page: a scrolling column of rows, named by its translated title.
func _tab(tabs: TabContainer, title_key: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.name = LocalizationManager.t(title_key)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(column)
	return column

## The head of a creature, cut from its portrait in the Threat Files.
func _head(id: String) -> Texture2D:
	var path := "res://assets/textures/portraits_v2/%s_full_512x768.webp" % id
	if not ResourceLoader.exists(path):
		return ItemIcons.texture(&"icon_skull")
	var head := AtlasTexture.new()
	head.atlas = load(path)
	head.region = Rect2(96.0, 40.0, 320.0, 320.0)
	return head


## icon_id: a painted picture of the pack (assets/textures/items), drawn before the label.
func _line(p: Node, k: String, v: String, icon_id: String = "", art: Texture2D = null) -> void:
	if p.get_child_count() > 0:
		CraftThemeBridge.add_rule(p as Container)
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 36
	row.add_theme_constant_override("separation", 12)
	p.add_child(row)
	if icon_id != "":
		row.add_child(ItemIcons.lit(StringName(icon_id), 34.0, art))
	var lk := Label.new()
	lk.text = k
	lk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lk)
	var lv := Label.new()
	lv.text = v
	lv.add_theme_font_override("font", ThemeProvider.mono_font())
	lv.add_theme_font_size_override("font_size", 18)
	lv.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lv.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	row.add_child(lv)
