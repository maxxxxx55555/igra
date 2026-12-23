extends Control
## Collection Album (GOLD MASTER v5 hooks pass): one card per district,
## each with a found/total progress bar for that
## district's secrets (lore notes + its one main document) — the same
## unlock data journal_ui.gd already lists as text, reframed as a
## collectible-album read. Reuses DistrictLoot.LORE_DOCS/DOCUMENTS and
## ProgressTracker.is_doc_unlocked() (source of truth) rather than
## tracking a second copy of "what's found".

var embedded: bool = false
var _page: ScrollContainer

func _ready() -> void:
	_build()
	LocalizationManager.language_changed.connect(_on_language_changed)
	# The Codex keeps its pages and this one read the game when it was built: shown again, it reads the game again.
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			_rebuild())

func _on_language_changed(_language: String) -> void:
	_rebuild()

func _exit_tree() -> void:
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)

func _rebuild() -> void:
	var position_before := _page.scroll_vertical if is_instance_valid(_page) else 0
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_build()
	_page.set_deferred("scroll_vertical", position_before)

func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = CraftThemeBridge.build()
	if not embedded:
		var bg := ColorRect.new()
		bg.color = AntiSlopThemeDirector.COL_SHADOW_DEEP
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(bg)

	var scroll := ScrollContainer.new()
	_page = scroll
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(scroll)
	scroll.offset_left = 16
	scroll.offset_right = -16
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 16)
	scroll.add_child(col)

	if not embedded:
		var t := Label.new()
		t.text = LocalizationManager.t("COLLECTION_TITLE")
		t.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_TITLE)
		t.add_theme_color_override("font_color", AntiSlopThemeDirector.COL_PARCHMENT)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(t)

	var overall_found := 0
	var overall_total := 0
	var grid := GridContainer.new()
	var fit := func() -> void:
		grid.columns = clampi(int((scroll.size.x - scroll.get_v_scroll_bar().get_combined_minimum_size().x) / 248.0), 1, 4)
	scroll.resized.connect(fit)
	fit.call_deferred()
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	col.add_child(grid)

	for district_id in DistrictSceneFactory.DISTRICTS:
		var ids: Array = []
		if DistrictLoot.DOCUMENTS.has(district_id):
			ids.append(String(DistrictLoot.DOCUMENTS[district_id]))
		if DistrictLoot.LORE_DOCS.has(district_id):
			for lid in (DistrictLoot.LORE_DOCS[district_id] as Array):
				ids.append(String(lid))
		var found := 0
		for doc_id in ids:
			if ProgressTracker.is_doc_unlocked(doc_id):
				found += 1
		overall_found += found
		overall_total += ids.size()
		grid.add_child(_district_card(district_id, found, ids.size()))

	if not embedded:
		var summary := Label.new()
		summary.text = LocalizationManager.tf("JOURNAL_FOUND", [overall_found, overall_total])
		summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		summary.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
		col.add_child(summary)
		var close_btn := Button.new()
		close_btn.text = LocalizationManager.t("ui_close")
		CraftThemeBridge.prepare_action(close_btn)
		close_btn.pressed.connect(func() -> void: UIManager.close(&"collection"))
		col.add_child(close_btn)

func _district_card(district_id: StringName, found: int, total: int) -> Control:
	var accent := ThemeProvider.COLOR_SODIUM if found == total and total > 0 else ThemeProvider.COLOR_CAPTION_WHITE
	var lit: bool = PowerGrid.get_stage(district_id) >= DistrictData.Stage.STREETS

	var panel := PanelContainer.new()
	panel.focus_mode = Control.FOCUS_ALL
	panel.custom_minimum_size = Vector2(0, 168)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = AntiSlopThemeDirector.COL_SHADOW_MID
	sb.border_color = AntiSlopThemeDirector.COL_IRON_EDGE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(20)
	var highlight := sb.duplicate() as StyleBoxFlat
	highlight.border_width_left = 4
	highlight.border_color = ThemeProvider.COLOR_SODIUM
	panel.focus_entered.connect(panel.add_theme_stylebox_override.bind("panel", highlight))
	panel.focus_exited.connect(panel.add_theme_stylebox_override.bind("panel", sb))
	panel.add_theme_stylebox_override("panel", sb)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	var art_path := "res://assets/textures/cards/card_%s%s_512.webp" % [String(district_id), "" if lit else "_locked"]
	if ResourceLoader.exists(art_path):
		var art := TextureRect.new()
		art.texture = load(art_path)
		art.custom_minimum_size = Vector2(0, 84)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.clip_contents = true
		vb.add_child(art)

	var name_lbl := Label.new()
	name_lbl.add_theme_font_override("font", ThemeProvider.heading_font())
	name_lbl.text = LocalizationManager.name_for("DISTRICT_NAME_", district_id, String(district_id))
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.add_theme_color_override("font_color", AntiSlopThemeDirector.COL_PARCHMENT)
	vb.add_child(name_lbl)
	CraftThemeBridge.add_rule(vb)

	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = maxf(1, total)
	bar.value = found
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 12)
	var track := StyleBoxFlat.new()
	track.bg_color = ThemeProvider.COLOR_BORDER
	track.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", track)
	var fg := StyleBoxFlat.new()
	fg.bg_color = accent
	fg.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill", fg)
	vb.add_child(bar)

	var count_lbl := Label.new()
	count_lbl.add_theme_font_override("font", ThemeProvider.mono_font())
	count_lbl.text = "%d / %d" % [found, total]
	count_lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vb.add_child(count_lbl)

	# Подпись Смотрителя к району (content/captions.json, gallery). Появляется
	# только когда район уже освещён: до этого карточка — «замок», и подпись
	# рассказала бы про район раньше, чем игрок его увидел.
	if lit:
		var caption := CaptionsManager.gallery_caption_for("district", String(district_id))
		if caption != "":
			var cap_lbl := Label.new()
			cap_lbl.text = caption
			cap_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cap_lbl.add_theme_constant_override("line_spacing", 4)
			cap_lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
			vb.add_child(cap_lbl)

	return panel
