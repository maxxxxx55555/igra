extends Node

signal xp_gained(amount: int)
signal level_up(new_level: int)
signal skill_point_earned()

## The most a save may claim: a level costs 1.5 times the one before, so 60 is out of reach of any run (level 15 takes 58,000 XP in all, level 30 about 25 million).
const MAX_LEVEL: int = 60
@export var base_xp_per_level: int = 100
@export var xp_growth_factor: float = 1.5

var _level: int = 1
var _current_xp: int = 0
var _xp_to_next: int = 100
var _total_skill_points: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_xp_to_next = base_xp_per_level

	# Listen for XP events
	EventBus.enemy_killed.connect(_on_enemy_killed)
	EventBus.puzzle_solved.connect(_on_puzzle_solved)
	EventBus.district_restored.connect(_on_district_restored)
	EventBus.secret_found.connect(_on_secret_found)
	EventBus.document_unlocked.connect(_on_document_unlocked)

func _exit_tree() -> void:
	request_ready()
	if not is_instance_valid(EventBus):
		return
	if EventBus.enemy_killed.is_connected(_on_enemy_killed):
		EventBus.enemy_killed.disconnect(_on_enemy_killed)
	if EventBus.puzzle_solved.is_connected(_on_puzzle_solved):
		EventBus.puzzle_solved.disconnect(_on_puzzle_solved)
	if EventBus.district_restored.is_connected(_on_district_restored):
		EventBus.district_restored.disconnect(_on_district_restored)
	if EventBus.secret_found.is_connected(_on_secret_found):
		EventBus.secret_found.disconnect(_on_secret_found)
	if EventBus.document_unlocked.is_connected(_on_document_unlocked):
		EventBus.document_unlocked.disconnect(_on_document_unlocked)


func _on_enemy_killed(monster_id: StringName) -> void:
	var xp_rewards = {
		"shadow": 10,
		"crawler": 15,
		"rotter": 15,
		"hound": 18,
		"starukha": 18,
		"watcher": 20,
		"hunter": 30,
		"burner": 30,
		"sharpshooter": 35,
		"destroyer": 50,
		"brute": 60,
		"tvar": 80,
		"boss": 500,
	}
	var xp = xp_rewards.get(String(monster_id), 10)
	_add_xp(xp)

func _on_puzzle_solved(puzzle_id: StringName, district_id: StringName) -> void:
	_add_xp(50)

func _on_district_restored(district_id: StringName, stage: int) -> void:
	_add_xp(100)

func _on_secret_found(_secret_id: StringName) -> void:
	_add_xp(int(75 * NewGamePlus.get_lore_multiplier()))

func _on_document_unlocked(_document_id: String) -> void:
	_add_xp(int(10 * NewGamePlus.get_lore_multiplier()))

## Публичная точка входа: секретные комнаты и квесты начисляют опыт напрямую.
func add_xp(amount: Variant) -> void:
	_add_xp(amount)

func _add_xp(raw: Variant) -> void:
	if _level >= MAX_LEVEL:
		return
	var amount := ProgressTracker.bounded_count(raw, 100000000000000)
	if amount == 0:
		return
	# Apply XP boost from skills
	var boost = 1.0
	if SkillTreeManager.is_unlocked("xp_boost"):
		var level = SkillTreeManager.get_skill_level("xp_boost")
		boost += 0.15 * level

	amount = ProgressTracker.bounded_count(amount * boost * NewGamePlus.get_xp_multiplier(), 100000000000000)
	if amount == 0:
		return

	_current_xp += amount
	xp_gained.emit(amount)

	while _level < MAX_LEVEL and _current_xp >= _xp_to_next:
		_level_up()
	if _level == MAX_LEVEL:
		_current_xp = 0

	EventBus.settings_changed.emit("xp", _current_xp)

func _threshold() -> int:
	return maxi(1, int(base_xp_per_level * pow(xp_growth_factor, _level - 1)))

func _level_up() -> void:
	_current_xp -= _xp_to_next
	_level += 1
	_xp_to_next = _threshold()

	_total_skill_points += 1
	SkillTreeManager.add_skill_points(1)

	level_up.emit(_level)
	skill_point_earned.emit()

	# tr() читает движковый .po/.csv перевод, которого в проекте нет — ключ
	# всегда возвращался как есть, английским текстом, в любой локали.
	# Проект локализует через LocalizationManager (data/i18n/*.json).
	UIManager.show_notification(LocalizationManager.tf("LEVEL_UP_NOTICE", [_level]))

func get_level() -> int:
	return _level

func get_current_xp() -> int:
	return _current_xp

func get_total_skill_points() -> int:
	return _total_skill_points

## SaveSystem.reset_all() никогда не звал ни один XpManager-метод — "новая
## игра" начиналась с уровнем и опытом от прошлого забега на этом же
## сейв-профиле (заметно на district_restored: +100 XP сразу перетекало
## в спонтанный "Level Up!" в первые секунды новой игры).
func reset() -> void:
	_level = 1
	_current_xp = 0
	_xp_to_next = base_xp_per_level
	_total_skill_points = 0

func save_data() -> Dictionary:
	return {
		"level": _level,
		"current_xp": _current_xp,
		"xp_to_next": _xp_to_next,
		"total_skill_points": _total_skill_points
	}

## Recompute the cost from the authored curve. A stored threshold must
## never grant an extra level or a point when the first XP arrives.
func load_data(data: Dictionary) -> void:
	_level = maxi(1, ProgressTracker.bounded_count(data.get("level"), MAX_LEVEL))
	_xp_to_next = _threshold()
	_current_xp = ProgressTracker.bounded_count(data.get("current_xp"), _xp_to_next - 1) if _level < MAX_LEVEL else 0
	_total_skill_points = ProgressTracker.bounded_count(data.get("total_skill_points"), _level - 1)
