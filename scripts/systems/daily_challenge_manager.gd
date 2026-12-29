extends Node

const _SaveStore := preload("res://scripts/core/save_system.gd")
## Daily challenge (GOLD MASTER v5 hooks pass): one challenge per calendar
## day, picked by day number from content/daily_challenges.json (30 templates,
## each a 5 to 20 minute goal) among those the current run can still finish. Progress is session-scoped (resets when the
## day rolls over, same as the challenge itself) and driven entirely by
## EventBus signals that already fire in the live 3D game — no new
## tracking machinery. Reward + streak reuse the existing, already-
## persisted SaveSystem.get_daily_streak()/increment_daily_streak().
## Own tiny file (like LocalLeaderboard): survives New Game resets, same
## reasoning as AchievementManager.

signal progress_changed(current: int, target: int)
signal completed(reward: int)
signal day_changed
## Серия пройденных дней перевалила за веху из streak_rewards.
signal streak_milestone(days: int)

## Читаем контентный файл, если он есть, и откатываемся на старый — на случай
## частичного чекаута без content/.
const DATA_PATH: String = "res://content/daily_challenges.json"
const DATA_PATH_LEGACY: String = "res://data/daily_challenges.json"
const SAVE_PATH: String = "user://tls_daily.json"
const SECONDS_PER_DAY: int = 86400
## SECURITY_PATCH_SPEC R-08, same-session half: the wall clock is read once,
## at launch (_day); after that the session only uses the engine's monotonic
## frame delta, each frame capped at MAX_FRAME_DELTA so a suspend or a stall
## cannot credit minutes at once. Setting the OS clock mid-session changes
## nothing, and a clock set back before a later launch cannot reopen a claimed
## day (_roll_for_day). Setting it forward across launches stays an inherent
## client-side limit (P-05).
const MAX_FRAME_DELTA: float = 0.25
var _day: int = -1

var _templates: Array = []
var _streak_rewards: Array = []
var _today_id: String = ""
var _today: Dictionary = {}
var _progress: int = 0
var _completed_today: bool = false
var _pending_claim := false
var _last_completed_day: int = -1
## The calendar day the saved progress belongs to: two days can select the same template (the selector below walks past an unwinnable one), so the id says nothing about the day.
var _progress_day: int = -1
# District completions are one-shot per run. Persist at most the day's
# target count so Retry and slot switches cannot recount the same lights.
var _district_marks: Dictionary = {}
var _play_seconds: float = 0.0
## no_flashlight_segment: отрезок — SEGMENT_SECONDS подряд с выключенным
## фонарём. Любое включение обнуляет накопленное, иначе «отрезок» набирался бы
## мерцанием. Стадия района не проверяется намеренно: пройти тёмный район без
## фонаря — как раз то, что ежедневка просит.
const SEGMENT_SECONDS: float = 30.0
var _flashlight_on: bool = false
var _dark_seconds: float = 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_templates()
	_load_state()
	var receipt := SecurityVault.daily_receipt()
	if not receipt.is_empty():
		_last_completed_day = maxi(_last_completed_day, floori(float(receipt.utc) / SECONDS_PER_DAY))
	_roll_for_day(_today_index())
	InputService.interact_requested.connect(_note_action)
	InputService.attack_requested.connect(_note_action)
	InputService.jump_requested.connect(_note_action)
	EventBus.enemy_killed.connect(_on_kill)
	# "find_secrets" считает и документы, и собственно секреты. Раньше секреты
	# было физически не найти (secret.gd был 2D-нодой и не попадал в
	# интерактивы), поэтому счёт шёл только по документам; теперь настоящая
	# находка тоже обязана двигать ежедневку. Документы при этом остаются:
	# их в игре около сотни против 26 секретов.
	EventBus.document_unlocked.connect(_on_found)
	EventBus.secret_found.connect(_on_found)
	EventBus.streetlight_activated.connect(_on_light)
	EventBus.district_restored.connect(_on_restored)
	EventBus.photo_captured.connect(_on_photo)
	EventBus.flashlight_state_changed.connect(_on_flashlight)
	EventBus.game_loaded.connect(_refit)
	EventBus.game_started.connect(_refit)

func _exit_tree() -> void:
	request_ready()
	if is_instance_valid(InputService):
		for action: Signal in [InputService.interact_requested, InputService.attack_requested, InputService.jump_requested]:
			if action.is_connected(_note_action):
				action.disconnect(_note_action)
	if not is_instance_valid(EventBus):
		return
	if EventBus.enemy_killed.is_connected(_on_kill):
		EventBus.enemy_killed.disconnect(_on_kill)
	if EventBus.document_unlocked.is_connected(_on_found):
		EventBus.document_unlocked.disconnect(_on_found)
	if EventBus.secret_found.is_connected(_on_found):
		EventBus.secret_found.disconnect(_on_found)
	if EventBus.streetlight_activated.is_connected(_on_light):
		EventBus.streetlight_activated.disconnect(_on_light)
	if EventBus.district_restored.is_connected(_on_restored):
		EventBus.district_restored.disconnect(_on_restored)
	if EventBus.photo_captured.is_connected(_on_photo):
		EventBus.photo_captured.disconnect(_on_photo)
	if EventBus.flashlight_state_changed.is_connected(_on_flashlight):
		EventBus.flashlight_state_changed.disconnect(_on_flashlight)
	for start: Signal in [EventBus.game_loaded, EventBus.game_started]:
		if start.is_connected(_refit):
			start.disconnect(_refit)

func _on_kill(_id: StringName) -> void:
	_tick("kill_enemies", 1)

func _on_found(_id: String) -> void:
	_tick("find_secrets", 1)

func _on_light(id: String) -> void:
	if not id.is_empty():
		_tick("light_streets", 1, id)

func _on_restored(id: StringName, stage: int) -> void:
	if id != &"" and stage >= DistrictData.Stage.FULL:
		_tick("restore_districts", 1, String(id))

func _on_photo(_path: String) -> void:
	_tick("photo_subject", 1)

func _on_flashlight(on: bool) -> void:
	_flashlight_on = on
	_dark_seconds = 0.0

var _suspended: bool = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_suspended = true
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_suspended = false


var _action_pending := false

func _note_action() -> void:
	_action_pending = GameManager.is_playing() and not get_tree().paused and not UIManager.is_hud_blocked()

func _active_player(acted: bool) -> bool:
	var player := GameManager.player as CharacterBody3D
	if not is_instance_valid(player) or not player.is_inside_tree():
		return false
	if "gameplay_active" in player and not player.get("gameplay_active"):
		return false
	# Require actual travel as well as intent, so pushing into a wall cannot farm time.
	var motion := player.get_real_velocity()
	if not InputService.get_move_dir().is_zero_approx() and Vector2(motion.x, motion.z).length_squared() > 0.0001:
		return true
	return acted or InputService.attack_held or (Input.is_action_pressed("attack") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)

var _roll_check := 0.0

func _process(delta: float) -> void:
	_roll_check -= delta
	if _roll_check <= 0.0:
		_roll_check = 1.0
		var day := _today_index()
		if day > _day:
			_roll_for_day(day)
			day_changed.emit()
		elif GameManager.is_playing() and not _suspended and not get_tree().paused and not _completed_today and not _today.is_empty() and _progress == int(_today.get("target", -1)):
			_complete()
	var acted := _action_pending
	_action_pending = false
	if _completed_today or _today.is_empty():
		return
	if not is_finite(delta) or delta <= 0.0 or _suspended or get_tree().paused:
		return
	if not GameManager.is_playing() or UIManager.is_hud_blocked():
		return
	if _today.get("type") not in ["play_minutes", "no_flashlight_segment"] or not _active_player(acted):
		return
	var step := minf(delta, MAX_FRAME_DELTA)
	if String(_today.get("type", "")) == "play_minutes":
		_play_seconds += step
		if int(_play_seconds / 60.0) > _progress:
			_tick("play_minutes", 1)
	elif String(_today.get("type", "")) == "no_flashlight_segment" and not _flashlight_on:
		_dark_seconds += step
		if _dark_seconds >= SEGMENT_SECONDS:
			_dark_seconds = 0.0
			_tick("no_flashlight_segment", 1)

func _load_templates() -> void:
	var path := DATA_PATH if ResourceLoader.exists(DATA_PATH) else DATA_PATH_LEGACY
	if not ResourceLoader.exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		_templates = parsed.get("templates", [])
		_streak_rewards = parsed.get("streak_rewards", [])

func _today_index() -> int:
	var now := SecurityVault.daily_utc()
	return int(now / SECONDS_PER_DAY) if now > 0 else -1

## These types tick once per district (tools/qa_sim/daily_sim.py reads this list).
const PER_RUN_TYPES: Array[String] = ["light_streets", "restore_districts"]

func _index_for_day(day: int) -> int:
	for step in _templates.size():
		var i: int = (day + step) % _templates.size()
		var t: Dictionary = _templates[i]
		if int(t.get("target", 0)) <= _left_in_run(String(t.get("type", ""))):
			return i
	return day % _templates.size()

## What this run can still pay: districts not lit or restored yet (earlier ones count, the city map travels back) and
## documents or secrets not found yet. Kills, minutes, photos and dark segments never run out.
func _left_in_run(type: String) -> int:
	if type in PER_RUN_TYPES:
		var done: int = DistrictData.Stage.FULL if type == "restore_districts" else DistrictData.Stage.STREETS
		return DistrictManager.DISTRICTS.size() - _run_stages().values().filter(func(stage: Variant) -> bool: return int(stage) >= done).size()
	if type == "find_secrets":
		return ProgressTracker.get_total_documents() - ProgressTracker.get_found_documents() + DistrictLoot.secret_count() - ProgressTracker.secrets
	return 1 << 30

## The first roll runs before the save is applied, and another run can start later the same day: a goal nobody has begun
## moves on to the next one this run can still finish.
func _refit() -> void:
	if _progress > 0 or _completed_today or _pending_claim or _today.is_empty() or int(_today.get("target", 0)) <= _left_in_run(String(_today.get("type", ""))):
		return
	_today = _templates[_index_for_day(_day)]
	_today_id = String(_today.get("id", ""))
	_play_seconds = 0.0
	_dark_seconds = 0.0
	progress_changed.emit(0, int(_today.get("target", 0)))

func _starter_profile() -> bool:
	if SaveSystem.get_daily_streak() > 1:
		return false
	# SaveSystem adopts the profile deferred, after this autoload's first roll.
	if PowerGrid.powered_count() == 0 and int(SaveSystem._read_validated(SaveSystem.SAVE_PATH).get("daily_streak", 0)) > 1:
		return false
	return DistrictManager.DISTRICTS.size() - _left_in_run("restore_districts") <= 1


func _run_stages() -> Dictionary:
	if PowerGrid.powered_count() == 0:
		var saved: Variant = SaveSystem._read_validated(SaveSystem.SAVE_PATH).get("power", {}).get("stages", {})
		if saved is Dictionary and not saved.is_empty():
			return saved
	return PowerGrid.to_dict().stages


# CMB-09: Expose a <5-10 min single-district/discovery starter daily alongside the 2-district stretch goal.
func starter_quick_goal() -> Dictionary:
	for challenge: Dictionary in _templates:
		if challenge.id in ["restore_01", "streets_01", "photo_01"]:
			return challenge
	return {}

func _starter_template() -> Dictionary:
	for challenge: Dictionary in _templates:
		if challenge.id == "restore_02":
			return challenge
	return {}


func _select_today(day: int) -> Dictionary:
	var same_day := _progress_day == day
	var starter := not _completed_today and _starter_profile()
	# Retain earned progress unless a single restoration can carry over directly.
	var can_shorten := _today_id.begins_with("restore_") and _progress == 1
	if same_day and (not starter or (_progress > 0 and not can_shorten)):
		for challenge: Dictionary in _templates:
			if challenge.id == _today_id:
				return challenge
	if starter:
		var short_goal := _starter_template()
		if not short_goal.is_empty():
			return short_goal
	return _templates[_index_for_day(day)]


func _roll_for_day(day: int) -> void:
	if day < 0 or _templates.is_empty():
		return
	_action_pending = false
	_day = day
	_completed_today = day <= _last_completed_day
	if day < _last_completed_day:
		# A blocked day must not replace the newer valid progress snapshot.
		_today = _templates[_index_for_day(day)]
		return
	_today = _select_today(day)
	# Keep the first district and its duplicate guard when shortening an old goal.
	var shortened: bool = _today.id == "restore_02" and _today_id.begins_with("restore_") and _progress == 1
	if _progress_day != day or (_today_id != _today.id and not shortened):
		_progress = 0
		_district_marks.clear()
		_dark_seconds = 0.0
	_progress_day = day
	_today_id = String(_today.get("id", ""))
	var target := int(_today.get("target", 0))
	_progress = target if _completed_today else clampi(_progress, 0, target)
	_play_seconds = _progress * 60.0 if _today.get("type") == "play_minutes" else 0.0

func _tick(type: String, amount: Variant, district: String = "") -> void:
	if _pending_claim or _completed_today or _day <= _last_completed_day or _today.get("type") != type:
		return
	var target := int(_today.get("target", 0))
	var gained := ProgressTracker.bounded_count(amount, target)
	if gained == 0:
		return
	if type in PER_RUN_TYPES and not district.is_empty():
		var mark := SaveSystem.get_run_id() + ":" + district
		if district.length() > 64 or _district_marks.has(mark):
			return
		_district_marks[mark] = true
	_progress = mini(_progress + gained, target)
	# Seal the claim before progress listeners can re-enter this method.
	if _progress == target:
		_complete()
	else:
		_save_state()
	progress_changed.emit(_progress, target)

## GDD 24.3: [days in a row, multiplier on the daily reward], longest streak first.
const STREAK_MULTIPLIERS: Array = [[7, 3.0], [5, 2.0], [3, 1.5]]

static func streak_multiplier(days: int) -> float:
	for row in STREAK_MULTIPLIERS:
		if days >= int(row[0]):
			return float(row[1])
	return 1.0

# Mirror SaveSystem.increment_daily_streak without claiming or changing the profile.
func reward_days() -> int:
	var days := SaveSystem.get_daily_streak()
	if is_completed_today():
		return days
	if SecurityVault.daily_utc() - SaveSystem._last_daily_time > SECONDS_PER_DAY * 2:
		return 1
	return days + 1

func reward_for_days(days: int, tomorrow: bool = false) -> int:
	var challenge: Dictionary = _templates[_index_for_day(_day + 1)] if tomorrow else _today
	# A continuing streak assumes today's goal is finished before midnight.
	if tomorrow and days <= 2 and _starter_profile() and (is_completed_today() or _today_id != "restore_02"):
		var short_goal := _starter_template()
		if not short_goal.is_empty():
			challenge = short_goal
	var reward := roundi(int(challenge.get("reward", 0)) * streak_multiplier(days))
	for row in _streak_rewards:
		if days == int(row.get("days", -1)):
			reward += int(row.get("reward", 0))
	return reward

func matches_pending_claim(day: int, id: String, streak: int, reward: int) -> bool:
	return _pending_claim and day == _day and id == _today_id and not _completed_today and _progress == int(_today.get("target", -1)) and streak == reward_days() and reward == reward_for_days(streak)


func _complete() -> void:
	if _pending_claim or _completed_today or _day <= _last_completed_day or _today.is_empty() or _day != _today_index():
		return
	SaveSystem.apply_daily_receipt()
	if SaveSystem.daily_counted_today():
		_completed_today = true
		_last_completed_day = _day
		_save_state()
		return
	var streak := clampi(reward_days(), 1, 999999)
	var reward := reward_for_days(streak)
	_pending_claim = true
	var committed := CoinWallet.settle_daily(_day, _today_id, streak, reward)
	_pending_claim = false
	if not committed:
		# Keep the earned target. A storage failure can retry without another
		# district (its one-shot mark was already recorded).
		_save_state()
		return
	_completed_today = true
	_last_completed_day = _day
	SaveSystem.apply_daily_receipt()
	_save_state()
	SaveSystem.save_all()
	for row in _streak_rewards:
		if streak == int(row.get("days", -1)):
			streak_milestone.emit(streak)
	EventBus.inventory_notice.emit(LocalizationManager.tf("DAILY_DONE_NOTICE", [reward]))
	completed.emit(reward)

## Public read for the main-menu card and any future UI.
func get_today() -> Dictionary:
	var day := _today_index()
	if day > _day:
		_roll_for_day(day)
	return _today.duplicate(true)
func get_progress() -> int:
	return _progress
func is_completed_today() -> bool:
	return _completed_today or SaveSystem.daily_counted_today()

## BREAK_REPORT B6: this was plain JSON. Deleting the file reset
## _last_completed_day to its default -1 (never assigned when the file is
## missing), which reads as "not completed today" for any real calendar
## day, letting the same day's challenge (and its coin payout, and streak
## increments each still-same-day completion feeds) be claimed again by
## deleting one file. Same fix as achievements_manager.gd already applies
## to its own separate small file: sign with SaveSystem's existing
## static _sign() (same key/algorithm, no second signing mechanism) rather
## than merge into the main per-slot save - this state is deliberately
## profile-independent (survives New Game, see this file's own header).
## No legacy-plain-json trust-once compat: this system is recent enough
## (GOLD MASTER v5) that there's no real installed base to protect, and a
## missing/forged file just re-rolls today once, same low-cost failure
## mode as a first launch - unlike the main save (B4), there's no case
## here where rejecting outright is a real cost worth a compat exception.
func _save_state() -> void:
	_SaveStore.write_signed(SAVE_PATH, {
		"today_id": _today_id, "progress": _progress,
		"last_completed_day": _last_completed_day, "progress_day": _progress_day,
		"district_marks": _district_marks.keys(),
	})

func _load_state() -> void:
	var parsed: Variant = _SaveStore.read_signed(SAVE_PATH)
	if parsed is Dictionary:
		_today_id = str(parsed.get("today_id", ""))
		_progress = ProgressTracker.bounded_count(parsed.get("progress"), 1000000)
		_last_completed_day = ProgressTracker.bounded_count(parsed.get("last_completed_day"), 2147483647, -1)
		_progress_day = ProgressTracker.bounded_count(parsed.get("progress_day"), 2147483647, -1)
		_district_marks.clear()
		var marks: Variant = parsed.get("district_marks")
		if marks is Array and marks.size() <= mini(_progress, DistrictManager.DISTRICTS.size()):
			for mark: Variant in marks:
				if mark is String and mark.length() <= 81:
					_district_marks[mark] = true
