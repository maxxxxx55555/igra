

extends Node

## LocalizationManager - English and Russian (owner, 2026-11-05; v10 E6 had six)
signal language_changed(lang: String)

const LANG_DIR: String = "res://data/i18n/"

const SUPPORTED: Array = ["ru","en"]

## Эндонимы: язык подписан на самом себе, как ждёт игрок в списке языков.
const LANG_NAMES: Dictionary = {
	"ru": "Русский", "en": "English"}

## No supported language reads right to left since Arabic left in v10 E6; is_rtl() and the layouts that ask it stay for the day one comes back.
const RTL_LANGS: Array = []

var current_lang: String = "ru"

var _strings: Dictionary = {}

## Английский словарь как запасной: держим загруженным всегда.
var _fallback: Dictionary = {}

var _last_trans: Translation = null
var _format_token: RegEx

func _ready() -> void:
	ThemeDB.fallback_font = get_tree().root.theme.default_font
	var saved = _load_pref()
	if saved == "" :
		saved = _detect_system_lang()
	if saved in SUPPORTED:
		current_lang = saved
	else:
		current_lang = "en"
	_load_language(current_lang)

func _detect_system_lang() -> String:
	var loc = OS.get_locale()
	var short = loc.substr(0, 2)
	if short in SUPPORTED: return short
	return "en"

func _load_language(lang: String, persist: bool = true) -> void:
	if _fallback.is_empty():
		_fallback = _read_json(LANG_DIR + "en.json")
	var path = LANG_DIR + lang + ".json"
	if not ResourceLoader.exists(path):
		path = LANG_DIR + "en.json"
		lang = "en"
	var f = FileAccess.open(path, FileAccess.READ)
	if not f:
		_strings = {}
		return
	var parsed = JSON.parse_string(f.get_as_text())
	_strings = parsed if parsed is Dictionary else {}
	current_lang = lang
	preload("res://scripts/ui/phone_strings.gd").install(_strings, lang)
	_sync_translation_server(lang)
	if persist:
		_save_pref(lang)
	language_changed.emit(lang)

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if parsed is Dictionary else {}

func _sync_translation_server(lang: String) -> void:
	if _last_trans != null:
		TranslationServer.remove_translation(_last_trans)
	_last_trans = Translation.new()
	_last_trans.locale = lang
	for key in _strings:
		_last_trans.add_message(str(key), str(_strings[key]))
	TranslationServer.add_translation(_last_trans)
	TranslationServer.set_locale(lang)

func set_language(lang: String, persist: bool = true) -> void:
	if lang in SUPPORTED and lang != current_lang:
		_load_language(lang, persist)

## Перевод ключа. Порядок: текущий язык -> английский -> сам ключ.
## Раньше отсутствующий ключ показывался игроку как сырой "HUD_BATTERY";
## теперь непереведённая строка хотя бы читается по-английски.
func t(key: String) -> String:
	if _strings.has(key):
		return str(_strings[key])
	if _fallback.has(key):
		return str(_fallback[key])
	return key

## Перевод с подстановкой: tf("PICKED_UP", ["батарея", 2]) -> "Подобрано: батарея x2".
func tf(key: String, args: Array) -> String:
	var s: String = t(key)
	if args.is_empty() or not has_key(key):
		return s
	var offset: int = s.find("%")
	if offset == -1:
		return s
	if _format_token == null:
		_format_token = RegEx.create_from_string("%(?:%|[-+0]*(?:[0-9]+|\\*)?(?:\\.(?:[0-9]+|\\*))?[sdifoxXcv])")
	var count: int = 0
	while offset != -1:
		var token: RegExMatch = _format_token.search(s, offset)
		if token == null or token.get_start() != offset:
			return s
		var specifier: String = token.get_string()
		if specifier != "%%":
			count += 1 + specifier.count("*")
		offset = s.find("%", token.get_end())
	if count == 0 or count > args.size():
		return s
	return s % args.slice(0, count)

## Есть ли ключ хоть в одном словаре (для отладочных проверок).
func has_key(key: String) -> bool:
	return _strings.has(key) or _fallback.has(key)

## Имя игрового объекта по префиксу и id: name_for("ITEM_", &"battery", "Батарейка").
## Ресурсы .tres хранят display_name по-русски, а языков в игре 13. Если ключ
## ITEM_BATTERY есть в словаре — берём его, иначе возвращаем запасное значение
## из ресурса, чтобы новый предмет без перевода не показывал голый id.
## GDD.md:379 (C04): arachnophobia mode renames Crawler to "blind dogs" -
## settings_manager.gd's _apply_arachnophobia() already swaps the MESH
## (BodyMesh/AltMesh on the "crawlers" group); this is the matching text
## half, shared by the encyclopedia entry and the real-time "spotted" label
## (hud_3d.gd) so a player who enabled the toggle never sees the word
## "Crawler" in either place.
func _display_monster_id(id: StringName) -> StringName:
	if id == &"crawler":
		if bool(SettingsManager.get_setting("arachnophobia", false)):
			return &"crawler_arachnophobia"
	return id

func name_for(prefix: String, id: StringName, fallback_name: String = "") -> String:
	var key: String = prefix + String(_display_monster_id(id)).to_upper()
	if has_key(key):
		return t(key)
	return fallback_name if not fallback_name.is_empty() else String(id)

func is_rtl(lang: String = current_lang) -> bool:
	return lang in RTL_LANGS

func _pref_path() -> String:
	return "user://lang.cfg"

func _save_pref(lang: String) -> void:
	var f = FileAccess.open(_pref_path(), FileAccess.WRITE)
	if f: f.store_string(lang)

func _load_pref() -> String:
	if not FileAccess.file_exists(_pref_path()):
		var legacy := ConfigFile.new()
		if legacy.parse(FileAccess.get_file_as_string("user://tls_locale.cfg")) == OK:
			return str(legacy.get_value("i18n", "locale", ""))
		return ""
	var f = FileAccess.open(_pref_path(), FileAccess.READ)
	return f.get_as_text().strip_edges()
