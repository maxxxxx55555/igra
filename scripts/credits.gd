extends Control

const ASSETS := preload("res://assets/real_asset_credits.json")
const LICENCES := [
	"CREDITS_COMBAT_TRACKS", "CREDITS_HYMN", "CREDITS_MOONLIGHT",
	"CREDITS_MUSIC_CHANGES", "CREDITS_SFX", "CREDITS_ENGINE",
]


func _ready() -> void:
	add_to_group("ui_root")
	theme = ThemeProvider.build_theme()
	var scroll := ScrollContainer.new()
	scroll.name = "MusicLicences"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	$VBox.add_child(scroll)
	$VBox.move_child(scroll, 1)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 12)
	scroll.add_child(column)
	for label: Label in [$VBox/L1, $VBox/L2, $VBox/L4, $VBox/L3]:
		label.reparent(column, false)
	for key: String in LICENCES:
		var label := Label.new()
		label.text = key
		label.set_meta(&"i18n_key", key)
		column.add_child(label)
		if key == "CREDITS_MUSIC_CHANGES":
			var tracks := Label.new()
			tracks.text = _music_titles()
			column.add_child(tracks)
	$VBox/L5.reparent(column, false)
	for label: Label in $VBox.find_children("*", "Label", true, false):
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_size_override("font_size", 18)
		if LocalizationManager.has_key(label.text):
			label.set_meta(&"i18n_key", label.text)
			label.text = LocalizationManager.t(label.text)
	# C50-UI-20: Make license URLs clickable LinkButtons opening in the external browser.
	var url_re := RegEx.new()
	url_re.compile("https?://[^\\s\\)\\],]+")
	for lbl_node: Label in column.find_children("*", "Label", true, false):
		var found_urls := url_re.search_all(lbl_node.text)
		for m in found_urls:
			var url := m.get_string()
			var link := LinkButton.new()
			link.text = url
			link.uri = url
			link.add_theme_font_size_override("font_size", 16)
			link.pressed.connect(func() -> void: OS.shell_open(url))
			column.add_child(link)
			column.move_child(link, lbl_node.get_index() + 1)
	$VBox/Title.add_theme_font_size_override("font_size", 28)
	$VBox/Back.text = LocalizationManager.t("UI_BACK")
	$VBox/Back.custom_minimum_size.y = 52.0
	if not LocalizationManager.language_changed.is_connected(_retranslate):
		LocalizationManager.language_changed.connect(_retranslate)
	$VBox/Back.pressed.connect(func(): Routes.to_menu())
	get_viewport().size_changed.connect(_fit_column)
	# The wrapped lines settle after the first layout; the column must not keep the height they asked for before it.
	$VBox.minimum_size_changed.connect(_fit_column, CONNECT_DEFERRED)
	_fit_column()


# Keep the list in sync with the tracks and stems in the asset manifest.
func _music_titles() -> String:
	var titles: Array[String] = []
	for entry: Dictionary in ASSETS.data.values():
		if entry.author == "Scott Buckley" and not titles.has(entry.title):
			# The font has no pictograms: a track named after a snowflake would end in an empty box.
			titles.append(String(entry.title).replace("\u2744\ufe0f", "").strip_edges())
	titles.sort()
	return "  ·  ".join(titles)


func _fit_column() -> void:
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(get_viewport())
	var available := get_viewport_rect().size / unit
	var extent := (available - Vector2(64, 32)).min(Vector2(860, 640))
	$VBox.size = extent
	$VBox.pivot_offset = extent * 0.5
	$VBox.scale = Vector2.ONE * unit
	$VBox.position = (get_viewport_rect().size - extent) * 0.5

func _retranslate(_lang: String) -> void:
	for label: Label in $VBox.find_children("*", "Label", true, false):
		var key := String(label.get_meta(&"i18n_key", ""))
		if not key.is_empty() and LocalizationManager.has_key(key):
			label.text = LocalizationManager.t(key)
	$VBox/Back.text = LocalizationManager.t("UI_BACK")

func _exit_tree() -> void:
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_retranslate):
		LocalizationManager.language_changed.disconnect(_retranslate)
