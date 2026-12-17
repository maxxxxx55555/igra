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

var _moments: Array = []
var _gallery: Array = []
var _subscriptions: Dictionary[Signal, Callable] = {}
var _seen: Dictionary = {}
var _direction_ready_ms := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_data()
	_load_state()
	_subscribe(EventBus.player_detected, _direct_warning)
	_subscribe(EventBus.achievement_unlocked, func(id: String) -> void: _fire("achievement", String(id)))
	_subscribe(EventBus.document_unlocked, func(id: String) -> void: _fire("lore_note", String(id)))
	_subscribe(NewGamePlus.ng_plus_activated, func(_level: int) -> void: _fire("system", "ng_plus_activated"))
	_subscribe(EndingsManager.ending_reached, func(id: StringName) -> void: _fire("ending", String(id)))

# Decorate the existing A9 bar only when its localized warning is visible.
# Reuse its contrast, safe area and hold timer without a second toast or flash.
func _direct_warning(id: StringName) -> void:
	var now := Time.get_ticks_msec()
	if now < _direction_ready_ms or not bool(SettingsManager.get_setting("sound_cues", false)):
		return
	var camera := get_viewport().get_camera_3d()
	var bar := UIManager._subtitles
	if camera == null or not is_instance_valid(bar):
		return
	var warning := LocalizationManager.t("SND_NOTICED")
	if bar.shown_text() != warning:
		return
	var source: BaseMonster = null
	for enemy in get_tree().get_nodes_in_group(&"enemies"):
		if enemy is BaseMonster and enemy.monster_id == id and enemy.ai_state != BaseMonster.State.DEAD:
			if source != null:
				return
			source = enemy
	if source == null:
		return
	var offset := source.global_position - camera.global_position
	var right := camera.global_basis.x.slide(Vector3.UP).normalized()
	var side := offset.dot(right)
	var forward := offset.dot(Vector3.UP.cross(right))
	if side * side + forward * forward < 0.01:
		return
	var arrow := "↑" if forward > 0.0 else "↓"
	if absf(side) > absf(forward):
		arrow = "→" if side > 0.0 else "←"
	_direction_ready_ms = now + 1500
	bar._show(arrow + " " + warning)

func _subscribe(source: Signal, callback: Callable) -> void:
	source.connect(callback)
	_subscriptions[source] = callback


func _exit_tree() -> void:
	for source: Signal in _subscriptions:
		if is_instance_valid(source.get_object()) and source.is_connected(_subscriptions[source]):
			source.disconnect(_subscriptions[source])
	_subscriptions.clear()


func _load_data() -> void:
	if not FileAccess.file_exists(DATA_PATH):
		return
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		return
	var parser := JSON.new()
	if parser.parse(f.get_as_text()) != OK:
		return
	var parsed: Variant = parser.data
	if parsed is Dictionary:
		_moments = _rows(parsed.get("moments"))
		_gallery = _rows(parsed.get("gallery"))

func _rows(raw: Variant) -> Array:
	var result := []
	if not raw is Array:
		return result
	for row in raw:
		if not row is Dictionary or not row.get("ref") is Dictionary:
			continue
		if not row.get("id") is String or not row.get("i18n_key") is String:
			continue
		if row.id.is_empty() or row.i18n_key.is_empty():
			continue
		var ref: Dictionary = row.ref
		if ref.get("kind") is String and ref.get("id", "") is String and ref.get("code_id", "") is String:
			result.append(row)
	return result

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
		EventBus.toast_requested.emit(LocalizationManager.t(String(row.get("i18n_key", ""))), "caption")
		return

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
	var parser := JSON.new()
	if parser.parse(f.get_as_text()) != OK:
		return
	var parsed: Variant = parser.data
	if parsed is Dictionary and parsed.get("seen") is Array:
		var known := {}
		for row in _moments:
			known[row.id] = true
		for k in parsed["seen"]:
			if k is String and known.has(k):
				_seen[k] = true
