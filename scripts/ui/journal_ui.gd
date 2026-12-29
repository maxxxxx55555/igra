extends Control
## Physical evidence and its transcription, without a wall of locked placeholders or empty voids.
const CATALOG_PATH: String = "res://data/documents/documents_catalog.json"
const DESK := "res://assets/textures/screens_v2/journal_paper.webp"
const READER_SURFACE := ThemeProvider.COLOR_BG_DARK
const READER_ACCENT := ThemeProvider.COLOR_AMBER
const READER_HEADING := ThemeProvider.COLOR_AMBER_HI
const READER_TEXT := ThemeProvider.COLOR_TEXT
## A cassette lets a moment of its own hiss through when it is chosen. The transcript stays silent after that.
const TAPE_HISS: AudioStream = preload("res://assets/audio/ambience/district_details/police_radio_static.ogg")
const TAPE_FROM := 8.0
const TAPE_SEC := 3.2
const TAPE_DB := -27.0

var embedded: bool = false
var _catalog: Dictionary = {}
var _list: VBoxContainer
var _index_box: VBoxContainer
var _title: Label
var _status: Label
var _locked: Label
var _reader_title: Label
var _reader_text: RichTextLabel
var _continuation: Control
var _line_pitch := 0.0
var _page: Control
var _selected: String = ""
var _sheet: TextureRect
var _print: PanelContainer
var _picture: TextureRect
var _caption: Label
var _fit_print: Callable
var _tape: AudioStreamPlayer
var _tape_fade: Tween


func _ready() -> void:
	theme = CraftThemeBridge.build()
	_build()
	_load_catalog()
	_refresh()
	if not EventBus.game_started.is_connected(_refresh):
		EventBus.game_started.connect(_refresh)
	if not EventBus.document_unlocked.is_connected(_on_document_unlocked):
		EventBus.document_unlocked.connect(_on_document_unlocked)
	if not LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.connect(_on_language_changed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_stop_tape()


func _exit_tree() -> void:
	_stop_tape()
	if EventBus != null and EventBus.game_started.is_connected(_refresh):
		EventBus.game_started.disconnect(_refresh)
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
	_locked.autowrap_mode = TextServer.AUTOWRAP_OFF
	status_row.add_child(_locked)

	# The desk is the full work surface, not a blank picture beside a
	# cramped column. The index and scrolling page share its available height.
	var desk := TextureRect.new()
	desk.name = &"ArchiveDesk"
	if ResourceLoader.exists(DESK):
		desk.texture = load(DESK) as Texture2D
	desk.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	desk.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	desk.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desk.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(desk)

	var spread := HBoxContainer.new()
	desk.add_child(spread)
	spread.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var fit := func() -> void:
		var compact := size.y < 360.0
		spread.offset_left = 12 if compact else 48
		spread.offset_right = -spread.offset_left
		spread.offset_top = 8 if compact else 32
		spread.offset_bottom = -spread.offset_top
		root.add_theme_constant_override("separation", 6 if compact else 18)
	resized.connect(fit)
	fit.call()
	spread.add_theme_constant_override("separation", 28)

	_index_box = VBoxContainer.new()
	_index_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_index_box.size_flags_stretch_ratio = 0.56
	spread.add_child(_index_box)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_index_box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_list)

	var reading := PanelContainer.new()
	var paper := StyleBoxFlat.new()
	paper.bg_color = READER_SURFACE
	paper.border_color = READER_ACCENT
	paper.border_width_left = 3
	paper.border_width_top = 1
	paper.border_width_right = 1
	paper.shadow_color = Color(READER_SURFACE, 0.76)
	paper.shadow_size = 8
	paper.shadow_offset = Vector2(0, 4)
	paper.border_width_bottom = 1
	paper.set_corner_radius_all(2)
	paper.content_margin_left = 32.0
	paper.content_margin_right = 32.0
	paper.content_margin_top = 22.0
	paper.content_margin_bottom = 28.0
	reading.add_theme_stylebox_override("panel", paper)
	reading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reading.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spread.add_child(reading)
	CraftThemeBridge.archive_surface(reading, READER_SURFACE.lerp(READER_ACCENT, 0.085))

	var copy := VBoxContainer.new()
	copy.add_theme_constant_override("separation", 16)
	reading.add_child(copy)

	_reader_title = Label.new()
	_reader_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reader_title.add_theme_font_size_override("font_size", 28)
	_reader_title.add_theme_font_override("font", ThemeProvider.heading_font())
	_reader_title.add_theme_color_override("font_color", READER_HEADING)
	_reader_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 16)
	copy.add_child(heading)
	heading.add_child(_reader_title)
	_sheet = TextureRect.new()
	_sheet.texture = ItemDatabase.get_item(&"document").icon
	_sheet.custom_minimum_size = Vector2(40.0, 40.0)
	_sheet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sheet.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	heading.add_child(_sheet)

	CraftThemeBridge.add_rule(copy, 64.0)

	# Reserve the available space, then fit a whole number of lines inside
	# it. The title can wrap, and the Codex navigation can take a second row.
	var page := Control.new()
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.draw.connect(_draw_blank_form)
	_page = page
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 20)
	copy.add_child(body)
	_build_print(body)
	body.add_child(page)
	# The print is a square that never pushes the page past the desk: the caption goes first, then the picture shrinks.
	_fit_print = func() -> void:
		if not _print.visible:
			return
		var free := desk.size.y - 2.0 * spread.offset_top - 50.0 - heading.size.y - 40.0 - 18.0
		_caption.visible = not _caption.text.is_empty() and free >= 230.0
		if _caption.visible:
			free -= 46.0
		_picture.custom_minimum_size = Vector2.ONE * floorf(clampf(free, 64.0, minf(236.0, copy.size.x * 0.36)))
	desk.resized.connect(_fit_print, CONNECT_DEFERRED)
	heading.resized.connect(_fit_print, CONNECT_DEFERRED)
	_reader_text = RichTextLabel.new()
	_reader_text.scroll_active = true
	_reader_text.scroll_following = false
	_reader_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reader_text.add_theme_constant_override("line_separation", 6)
	_reader_text.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_reader_text.add_theme_font_size_override("normal_font_size", 20)
	_reader_text.add_theme_color_override("default_color", READER_TEXT)
	page.add_child(_reader_text)
	_reader_text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_continuation = Control.new()
	_continuation.name = &"ReaderContinuation"
	_continuation.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_continuation.visible = false
	page.add_child(_continuation)
	_continuation.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_continuation.draw.connect(_draw_continuation)
	var bar := _reader_text.get_v_scroll_bar()
	bar.value_changed.connect(_sync_continuation)
	bar.changed.connect(_sync_continuation)
	_reader_text.finished.connect(_fit_reader, CONNECT_DEFERRED)
	page.resized.connect(_fit_reader, CONNECT_DEFERRED)

	if not embedded:
		var close := Button.new()
		close.text = LocalizationManager.t("ui_close")
		CraftThemeBridge.prepare_action(close, false)
		close.pressed.connect(func() -> void: UIManager.close(&"journal"))
		root.add_child(close)


## A white-bordered instant print: the picture, then a line of handwriting-sized caption in the wide margin.
func _build_print(into: HBoxContainer) -> void:
	_print = PanelContainer.new()
	_print.name = &"JournalPrint"
	_print.visible = false
	_print.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var card := StyleBoxFlat.new()
	card.bg_color = ThemeProvider.COLOR_CAPTION_WHITE
	card.set_content_margin_all(8.0)
	card.content_margin_bottom = 10.0
	card.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	card.shadow_size = 6
	card.shadow_offset = Vector2(2, 4)
	_print.add_theme_stylebox_override("panel", card)
	into.add_child(_print)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_print.add_child(column)
	_picture = TextureRect.new()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	column.add_child(_picture)
	_caption = Label.new()
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.add_theme_font_size_override("font_size", 14)
	_caption.add_theme_color_override("font_color", Color("#30261a"))
	column.add_child(_caption)


func _show_media(doc_id: String) -> void:
	var kind := ProgressTracker.media_kind(doc_id)
	_sheet.texture = ItemDatabase.get_item(kind).icon
	var picture := DocumentPickup.picture_of(doc_id)
	_print.visible = picture != null
	if picture != null:
		_picture.texture = picture
		var drawn: bool = DocumentPickup.PICTURES[doc_id] == "childs_drawing"
		_picture.modulate = Color.WHITE if drawn else Color(1.0, 0.92, 0.80)
		_caption.text = "" if drawn else LocalizationManager.t("JOURNAL_PRINT_FADED")
		_fit_print.call_deferred()


func _play_tape() -> void:
	_stop_tape()
	if _tape == null:
		_tape = AudioStreamPlayer.new()
		_tape.name = "JournalTape"
		_tape.stream = TAPE_HISS
		_tape.bus = &"UI"
		_tape.pitch_scale = 0.86
		_tape.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_tape)
	AudioManager.play_sfx(preload("res://assets/audio/menu_canon/sfx_ui_brass_click.ogg"), -15.0, &"UI")
	if not is_instance_valid(AudioManager) or not AudioManager.ensure_voice_slot():
		return
	_tape.volume_db = -60.0
	_tape.play(TAPE_FROM)
	_tape_fade = _tape.create_tween()
	_tape_fade.tween_property(_tape, "volume_db", TAPE_DB, 0.25)
	_tape_fade.tween_interval(TAPE_SEC)
	_tape_fade.tween_property(_tape, "volume_db", -60.0, 0.9)
	_tape_fade.tween_callback(_tape.stop)


func _stop_tape() -> void:
	if _tape_fade != null:
		_tape_fade.kill()
		_tape_fade = null
	if is_instance_valid(_tape):
		_tape.stop()


func _fit_reader() -> void:
	# Plain, single-font text: Godot includes the themed line separation
	# in the measured pitch. Snap both the viewport and the scroll stride.
	var pitch := _reader_text.get_line_height(0)
	if pitch > 0:
		var available := _reader_text.get_parent_control().size.y
		_reader_text.offset_bottom = -20.0 - fmod(available - 20.0, pitch) if available >= pitch + 20.0 else 0.0
		_line_pitch = pitch
	_sync_continuation()
	_page.queue_redraw()


## Before the first find the page is a ruled form waiting to be filled in, not an empty card.
func _draw_blank_form() -> void:
	if not _selected.is_empty() or _line_pitch <= 0.0:
		return
	var y := _reader_text.get_content_height() + _line_pitch
	while y < _page.size.y - 4.0:
		_page.draw_line(Vector2(0.0, y), Vector2(_page.size.x, y), Color(READER_ACCENT, 0.16))
		_page.draw_line(Vector2(0.0, y), Vector2(6.0, y), Color(READER_ACCENT, 0.55))
		y += _line_pitch


## Static by design, including Reduce UI Motion. No timer, pulse or input
## surface. Follow the native range even when a font or language reflows.
func _sync_continuation(_value: float = 0.0) -> void:
	if not is_instance_valid(_continuation) or not is_inside_tree():
		return
	var bar := _reader_text.get_v_scroll_bar()
	# A final paragraph or different glyph metrics can leave a partial line.
	# A fixed stride would strand the thumb just above the true bottom.
	var end := bar.max_value - bar.page
	var stride := _line_pitch if _line_pitch > 0.0 and is_zero_approx(fmod(end, _line_pitch)) else 0.0
	if not is_equal_approx(bar.step, stride):
		bar.step = stride
	_continuation.visible = bar.page > 0.0 and end - bar.value > 0.5
	if _continuation.visible:
		_continuation.offset_top = _reader_text.offset_bottom
		_continuation.offset_bottom = _reader_text.offset_bottom + 28.0
		_continuation.offset_right = -bar.size.x


func _draw_continuation() -> void:
	var width := _continuation.size.x
	if width < 24.0:
		return
	# Keep both the veil and chevron below the last full line.
	var clear := Color(READER_SURFACE, 0.0)
	var shade := Color(READER_SURFACE, 0.22)
	_continuation.draw_polygon(PackedVector2Array([
		Vector2.ZERO, Vector2(width, 0), Vector2(width, 12), Vector2(0, 12)
	]), PackedColorArray([clear, clear, shade, shade]))
	var x := width * 0.5
	_continuation.draw_polyline(PackedVector2Array([
		Vector2(x - 8, 18), Vector2(x, 23), Vector2(x + 8, 18)
	]), READER_ACCENT, 2.0, true)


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
		row.custom_minimum_size.y = maxf(48.0, UiScale.min_touch())
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.set_meta(&"document_id", String(id))
		row.icon = ItemDatabase.get_item(ProgressTracker.media_kind(String(id))).icon
		row.expand_icon = true
		row.add_theme_constant_override("icon_max_width", 26)
		row.pressed.connect(_choose.bind(String(id)))
		_list.add_child(row)
	# Keep the full page available before the first document is found.
	if _index_box != null:
		_index_box.visible = found > 0
	_page.queue_redraw()
	_status.text = LocalizationManager.tf("JOURNAL_FOUND", [found, Endings.get_total_documents()])
	_locked.visible = found > 0 and found < Endings.get_total_documents()
	_locked.text = "%s · %d" % [LocalizationManager.t("SKILL_LOCKED"), maxi(Endings.get_total_documents() - found, 0)]
	# The cached Codex can survive a retry, a different slot or a new run.
	if not _catalog.has(_selected) or not ProgressTracker.is_doc_unlocked(_selected):
		_selected = first_unlocked
	if not _selected.is_empty():
		_open(_selected)
	elif found == 0:
		_print.visible = false
		_reader_title.text = LocalizationManager.t("JOURNAL_TAB_DOCUMENTS")
		_reader_text.text = LocalizationManager.t("JOURNAL_EMPTY_DOCUMENTS")
		_reader_text.scroll_to_line(0)
		_sync_continuation()


func _choose(doc_id: String) -> void:
	_open(doc_id)
	if ProgressTracker.media_kind(doc_id) == &"audio_log":
		_play_tape()
	else:
		_stop_tape()


func _open(doc_id: String) -> void:
	_selected = doc_id
	_show_media(doc_id)
	var entry: Dictionary = _catalog.get(doc_id, {})
	_reader_title.text = String(entry.get("title", ""))
	_reader_text.text = String(entry.get("text", "")) + _related_line(entry.get("world_refs", []))
	_reader_text.scroll_to_line(0)
	_sync_continuation()
	for child: Node in _list.get_children():
		if child is Button:
			ThemeProvider.style_control(child as Button, &"row", child.get_meta(&"document_id") == doc_id)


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
