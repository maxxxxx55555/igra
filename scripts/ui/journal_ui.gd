extends Control
## Physical evidence and its transcription, without a wall of locked placeholders or empty voids.
const CATALOG_PATH: String = "res://data/documents/documents_catalog.json"
const READER_SURFACE := ThemeProvider.COLOR_IRON
const READER_ACCENT := ThemeProvider.COLOR_AMBER
const READER_HEADING := ThemeProvider.COLOR_AMBER_HI
const READER_TEXT := ThemeProvider.COLOR_TEXT_LIGHT

var embedded: bool = false
var _catalog: Dictionary = {}
var _list: VBoxContainer
var _index_box: VBoxContainer
var _title: Label
var _status: Label
var _locked: Label
var _reader_title: Label
var _reader_text: RichTextLabel
var _selected: String = ""


func _ready() -> void:
	theme = CraftThemeBridge.build()
	_build()
	_load_catalog()
	_refresh()
	if not EventBus.document_unlocked.is_connected(_on_document_unlocked):
		EventBus.document_unlocked.connect(_on_document_unlocked)
	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)


func _exit_tree() -> void:
	if EventBus != null and EventBus.document_unlocked.is_connected(_on_document_unlocked):
		EventBus.document_unlocked.disconnect(_on_document_unlocked)
	if LocalizationManager != null and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)


func _on_document_unlocked(_id: String) -> void:
	_refresh()


func _on_language_changed(_language: String) -> void:
	_load_catalog()
	_refresh()


func _load_catalog() -> void:
	if not FileAccess.file_exists(CATALOG_PATH):
		return
	var f := FileAccess.open(CATALOG_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Array):
		return
	for entry in parsed:
		if entry is Dictionary and entry.has("doc_id"):
			var title := LocalizationManager.t(String(entry["title_key"])) \
				if entry.has("title_key") else String(entry.get("title", ""))
			var text := LocalizationManager.t(String(entry["content_key"])) \
				if entry.has("content_key") else String(entry.get("content", ""))
			_catalog[String(entry["doc_id"])] = {
				"title": title, "text": text,
				"world_refs": entry.get("world_refs", []),
			}


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 18)

	_title = Label.new()
	_title.visible = not embedded
	_title.add_theme_font_size_override("font_size", 36)
	_title.add_theme_font_override("font", ThemeProvider.wordmark_font())
	root.add_child(_title)

	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 16)
	root.add_child(status_row)

	_status = Label.new()
	_status.add_theme_font_override("font", ThemeProvider.mono_font())
	_status.add_theme_font_size_override("font_size", 15)
	_status.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	status_row.add_child(_status)

	_locked = Label.new()
	_locked.add_theme_font_override("font", ThemeProvider.mono_font())
	_locked.add_theme_font_size_override("font_size", 15)
	_locked.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	_locked.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_row.add_child(_locked)

	var spread := HBoxContainer.new()
	spread.add_theme_constant_override("separation", 28)
	spread.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(spread)

	# Left hero desk frame with subtle iron/bronze mat (no floating letterboxed cutout).
	var art_frame := PanelContainer.new()
	var mat := StyleBoxFlat.new()
	mat.bg_color = Color(ThemeProvider.COLOR_BG_DARK, 0.96)
	mat.border_color = Color(ThemeProvider.COLOR_BORDER, 0.65)
	mat.set_border_width_all(1)
	mat.border_width_left = 2
	mat.set_corner_radius_all(2)
	mat.set_content_margin_all(8.0)
	art_frame.add_theme_stylebox_override("panel", mat)
	art_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art_frame.size_flags_stretch_ratio = 1.35
	spread.add_child(art_frame)

	var art := TextureRect.new()
	art.texture = load("res://assets/textures/screens_v2/journal_paper.webp")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.clip_contents = true
	art.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_frame.add_child(art)

	var editorial := VBoxContainer.new()
	editorial.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	editorial.size_flags_vertical = Control.SIZE_EXPAND_FILL
	editorial.size_flags_stretch_ratio = 1.0
	editorial.custom_minimum_size.x = 420
	editorial.add_theme_constant_override("separation", 16)
	spread.add_child(editorial)

	_index_box = VBoxContainer.new()
	_index_box.custom_minimum_size.y = 180
	_index_box.add_theme_constant_override("separation", 8)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_index_box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)
	editorial.add_child(_index_box)

	var reading := PanelContainer.new()
	var paper := StyleBoxFlat.new()
	paper.bg_color = READER_SURFACE
	paper.border_color = READER_ACCENT
	paper.border_width_left = 3
	paper.border_width_top = 0
	paper.border_width_right = 0
	paper.border_width_bottom = 1
	paper.set_corner_radius_all(2)
	paper.content_margin_left = 24.0
	paper.content_margin_right = 24.0
	paper.content_margin_top = 22.0
	paper.content_margin_bottom = 22.0
	reading.add_theme_stylebox_override("panel", paper)
	reading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reading.size_flags_vertical = Control.SIZE_EXPAND_FILL
	editorial.add_child(reading)

	var copy := VBoxContainer.new()
	copy.add_theme_constant_override("separation", 16)
	reading.add_child(copy)

	_reader_title = Label.new()
	_reader_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reader_title.add_theme_font_size_override("font_size", 28)
	_reader_title.add_theme_font_override("font", ThemeProvider.heading_font())
	_reader_title.add_theme_color_override("font_color", READER_HEADING)
	copy.add_child(_reader_title)

	CraftThemeBridge.add_rule(copy)

	_reader_text = RichTextLabel.new()
	_reader_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_reader_text.scroll_active = true
	_reader_text.add_theme_font_size_override("normal_font_size", 20)
	_reader_text.add_theme_color_override("default_color", READER_TEXT)
	copy.add_child(_reader_text)

	if not embedded:
		var close := Button.new()
		close.text = LocalizationManager.t("ui_close")
		CraftThemeBridge.prepare_action(close, false)
		close.pressed.connect(func() -> void: UIManager.close(&"journal"))
		root.add_child(close)


func _refresh() -> void:
	_title.text = LocalizationManager.t("JOURNAL_TITLE")
	for child: Node in _list.get_children():
		child.queue_free()
	var ids: Array = _catalog.keys()
	ids.sort()
	var found: int = 0
	var first_unlocked: String = ""
	for id: Variant in ids:
		if not ProgressTracker.is_doc_unlocked(String(id)):
			continue
		found += 1
		if first_unlocked.is_empty():
			first_unlocked = String(id)
		var row := Button.new()
		row.text = String(_catalog[id]["title"])
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemeProvider.style_control(row, &"row", String(id) == _selected)
		row.pressed.connect(_open.bind(String(id)))
		_list.add_child(row)
	# Collapse empty index list when 0 documents are unlocked (eliminates 180px empty black void).
	if _index_box != null:
		_index_box.visible = found > 0
	_status.text = LocalizationManager.tf("JOURNAL_FOUND", [found, Endings.get_total_documents()])
	_locked.text = "%s · %d" % [LocalizationManager.t("SKILL_LOCKED"), maxi(Endings.get_total_documents() - found, 0)]
	if _selected.is_empty():
		_selected = first_unlocked
	if not _selected.is_empty():
		_open(_selected)
	elif found == 0:
		_reader_title.text = LocalizationManager.t("JOURNAL_TAB_DOCUMENTS")
		_reader_text.text = LocalizationManager.t("TUT_JOURNAL")


func _open(doc_id: String) -> void:
	_selected = doc_id
	var entry: Dictionary = _catalog.get(doc_id, {})
	_reader_title.text = String(entry.get("title", ""))
	_reader_text.text = String(entry.get("text", "")) + _related_line(entry.get("world_refs", []))
	for child: Node in _list.get_children():
		if child is Button:
			ThemeProvider.style_control(child as Button, &"row", (child as Button).text == _reader_title.text)


func _related_line(world_refs: Array) -> String:
	var names: Array = []
	for ref_id in world_refs:
		var id := String(ref_id)
		var entry: Dictionary = {}
		if id.begins_with("char_"):
			entry = WorldBible.get_character(id)
		elif id.begins_with("faction_"):
			entry = WorldBible.get_faction(id)
		if entry.is_empty() or not WorldBible.is_revealed(entry.get("reveal", {})):
			continue
		var keys: Dictionary = entry.get("i18n_keys", {})
		if keys.has("title"):
			names.append(LocalizationManager.t(String(keys["title"])))
	if names.is_empty():
		return ""
	return "\n\n" + LocalizationManager.tf("JOURNAL_RELATED", [", ".join(names)])
