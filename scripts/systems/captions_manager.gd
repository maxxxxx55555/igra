extends Node
## «Журнал Смотрителя» — 12 моментных подписей из content/captions.json.
##
## Подпись — это короткая реплика Смотрителя на уже существующее событие:
## достижение, концовка, старт NG+, найденный документ. Она ничего не меняет
## в правилах, поэтому и не заводит своих сущностей: слушает те же сигналы,
## что уже летают по игре, и запоминает, какие подписи игрок уже видел.
##
## Намеренно НЕ испускает document_unlocked: счётчик документов гейтит
## концовку «Истина» (ProgressTracker.count_docs() против Endings.
## get_total_documents()), и подмешивать туда подписи означало бы выдать
## «Истину» за чтение подписей.

signal caption_unlocked(caption_id: String)

const DATA_PATH: String = "res://content/captions.json"
const SAVE_PATH: String = "user://tls_captions.json"

const SubtitleBar := preload("res://scripts/ui/subtitle_manager.gd")
const MAX_PENDING: int = 12
var _pending: Array[String] = []
var _active_key: String = ""
var _active_text: String = ""
var _reading: Timer
var _subtitles: SubtitleBar

var _moments: Array = []
var _gallery: Array = []
var _seen: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_reading = Timer.new()
	_reading.one_shot = true
	_reading.ignore_time_scale = true
	_reading.timeout.connect(_next_caption)
	add_child(_reading)
	_subtitles = UIManager._subtitles as SubtitleBar
	# The shared bar clears old-language dialogue first. Redraw only a Keeper
	# moment that still owns it, without adding another entry to the toast log.
	LocalizationManager.language_changed.connect(_refresh_language, CONNECT_DEFERRED)
	EventBus.settings_changed.connect(_on_setting_changed)
	_load_data()
	_load_state()
	EventBus.achievement_unlocked.connect(func(id: String) -> void: _fire("achievement", String(id)))
	EventBus.document_unlocked.connect(func(id: String) -> void: _fire("lore_note", String(id)))
	NewGamePlus.ng_plus_activated.connect(func(_level: int) -> void: _fire("system", "ng_plus_activated"))
	EndingsManager.ending_reached.connect(func(id: StringName) -> void: _fire("ending", String(id)))

func _load_data() -> void:
	if not FileAccess.file_exists(DATA_PATH):
		return
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		_moments = parsed.get("moments", [])
		_gallery = parsed.get("gallery", [])

## Подписи адресуются парой (kind, code_id): у достижений code_id — это
## "ach_09", а не короткое имя, у концовки «darkness» код зовётся "dark".
func _fire(kind: String, code_id: String) -> void:
	for row in _moments:
		var ref: Dictionary = row.get("ref", {})
		if String(ref.get("kind", "")) != kind:
			continue
		# Достижение прилетает и коротким именем ("first_light" — алиас
		# в AchievementManager.unlock), и кодовым ("ach_01" из того же
		# менеджера), поэтому сверяем обе формы, а не одну.
		if String(ref.get("code_id", "")) != code_id and String(ref.get("id", "")) != code_id:
			continue
		var id := String(row.get("id", ""))
		if id == "" or _seen.has(id):
			return
		_seen[id] = true
		_save_state()
		caption_unlocked.emit(id)
		_queue_caption(String(row.get("i18n_key", "")))
		return

func _queue_caption(key: String) -> void:
	if key.is_empty() or key == _active_key or key in _pending:
		return
	if _pending.size() >= MAX_PENDING:
		_pending.pop_front()
	_pending.append(key)
	if _reading.is_stopped():
		_next_caption()

func _next_caption() -> void:
	_active_key = ""
	_active_text = ""
	if _pending.is_empty():
		return
	_active_key = _pending.pop_front()
	# Label auto-translation keeps visible toasts, queued toasts and history
	# in the current locale. The subtitle bar measures the translated line below.
	EventBus.toast_requested.emit(_active_key, "caption")
	_refresh_caption()

func _refresh_language(_lang: String) -> void:
	if not _active_key.is_empty():
		_refresh_caption()

func _on_setting_changed(key: String, _value: Variant) -> void:
	if key in ["text_size", "high_contrast", "subtitle_size", "subtitle_bg", "subtitle_color"] and not _active_key.is_empty():
		_refresh_caption()

func _refresh_caption() -> void:
	var previous := _active_text
	_active_text = LocalizationManager.t(_active_key)
	var size_index := clampi(int(SettingsManager.get_setting("text_size", 1)), 0, 2)
	var duration := clampf(SubtitleBar.HOLD_BASE_SEC + SubtitleBar.HOLD_PER_CHAR_SEC * _active_text.length()
		* (1.2 if size_index == 2 else 1.0), SubtitleBar.HOLD_MIN_SEC, SubtitleBar.HOLD_MAX_SEC)
	_reading.start(duration)
	if not is_instance_valid(_subtitles) or not SettingsManager.get_setting("subtitles", false):
		return
	var label := _subtitles._label
	if label.text != _active_key and (previous.is_empty() or label.text != previous):
		return  # a voice line or sound cue has taken the bar
	_subtitles.say(_active_text)
	var panel := _subtitles._bar
	var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
	var viewport_width := _subtitles.get_viewport_rect().size.x
	var font_size := maxi(label.get_theme_font_size("font_size"), [16, 18, 22][size_index])
	label.add_theme_font_size_override("font_size", font_size)
	var width := label.get_theme_font("font").get_string_size(_active_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	label.custom_minimum_size.x = clampf(width + 4.0, 1.0, maxf(1.0, minf(SubtitleBar.BAR_MAX_W, viewport_width - 64.0)))
	if SettingsManager.get_setting("high_contrast", false):
		style.bg_color = ThemeProvider.COLOR_BG_DARK
		label.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_LIGHT)
	panel.reset_size()
	_subtitles._hold.start(duration)

## Подпись к району для экрана коллекции (ref.kind == "district").
func gallery_caption_for(kind: String, ref_id: String) -> String:
	for row in _gallery:
		var ref: Dictionary = row.get("ref", {})
		if String(ref.get("kind", "")) == kind and String(ref.get("id", "")) == ref_id:
			return LocalizationManager.t(String(row.get("i18n_key", "")))
	return ""

func _save_state() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"seen": _seen.keys()}))

func _load_state() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		for k in parsed.get("seen", []):
			_seen[String(k)] = true
