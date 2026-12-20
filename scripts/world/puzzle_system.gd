extends Node

## Puzzle system — manages puzzle states, completion, and rewards.

signal puzzle_solved(puzzle_id: String)
signal puzzle_failed(puzzle_id: String)
signal all_puzzles_solved()

var _solved: Dictionary = {}
var _active_puzzle: String = ""
var _puzzle_scene_id: int = 0
var _puzzle_data: Dictionary = {}

func _ready() -> void:
	_load_puzzle_data()
	EventBus.district_entered.connect(_on_district_entered)
	EventBus.game_state_changed.connect(_on_state_changed)
	EventBus.ui_screen_opened.connect(_on_screen_opened)
	EventBus.ui_screen_closed.connect(_on_screen_closed)

## STATIC_AUDIT #31: this table used to carry one entry per district and
## every content pack's item_spawns.json cited its row as "puzzle canon" —
## but the only interactable that ever calls start_puzzle() is
## cable_box_interactable.gd (PUZZLE_ID = "fuse_substation", placed only in
## substation.tscn), so the other 10 rows were unreachable dead data.
## District restoration DARK->FULL is fully live for all 11 districts via
## power_switch.gd's own independent item-cost repair loop, unaffected by
## this table. Trimmed to the one reachable puzzle rather than wiring 9
## more (would double-count puzzle_solved for progress/XP and change the
## reward economy — a GDD §3.3/§8 balance call, see PLAN.md 2026-09-10) or
## keeping data that lies about being canon. _grant_reward() stays general
## so a future real per-district puzzle interactable can add its row back.
func _load_puzzle_data() -> void:
	_puzzle_data = {
		"fuse_substation": {"reward": "coins", "amount": 200, "power_stage": 2},
	}

func start_puzzle(id: String) -> bool:
	if not _active_puzzle.is_empty() or not _puzzle_data.has(id) or is_solved(id) or not _is_live_district(id):
		return false
	var scene := get_tree().current_scene
	if scene == null:
		return false
	var screens := scene.find_child("Screens", true, false)
	if not is_instance_valid(screens) or not screens.has_method("show_screen"):
		return false
	_active_puzzle = id
	_puzzle_scene_id = scene.get_instance_id()
	screens.show_screen("PuzzleCables")
	if _active_puzzle != id or screens.get("_active_screen") != "PuzzleCables":
		_cancel_active_puzzle()
		return false
	EventBus.puzzle_started.emit(StringName(id))
	return true


func _is_live_district(id: String) -> bool:
	return GameManager.is_playing() and not get_tree().paused and _district_of(id) == StringName(DistrictManager.current_district)


func _on_district_entered(district_id: StringName) -> void:
	if not _active_puzzle.is_empty() and district_id != _district_of(_active_puzzle):
		_cancel_active_puzzle()


func _on_state_changed(state: int) -> void:
	if state in [GameManager.GameState.MENU, GameManager.GameState.DEAD, GameManager.GameState.WIN]:
		_cancel_active_puzzle()


func _on_screen_opened(screen_id: String) -> void:
	if screen_id != "PuzzleCables":
		_cancel_active_puzzle()


func _on_screen_closed(screen_id: String) -> void:
	if screen_id == "PuzzleCables" or screen_id == "all":
		_cancel_active_puzzle()


func _cancel_active_puzzle() -> void:
	_active_puzzle = ""
	_puzzle_scene_id = 0


# The authored D10 cable bypass is optional. It diverts repeat arcs without
# changing whether any route can restore power or open the exit.
func is_grid_shunted(district_id: StringName) -> bool:
	return district_id == &"substation" and is_solved("fuse_substation")

func is_solved(id: String) -> bool:
	return _solved.get(id, false)

## WAVE 6 P3: screens.gd's PuzzleCables screen hardcoded "cables_suburb"
## on solve regardless of which puzzle was actually started - every
## district's cable puzzle silently reported as suburb's.
func get_active_puzzle() -> String:
	return _active_puzzle

func mark_solved(id: String) -> void:
	if id != _active_puzzle or not _puzzle_data.has(id) or is_solved(id) or not _is_live_district(id):
		return
	var scene := get_tree().current_scene
	if scene == null or scene.get_instance_id() != _puzzle_scene_id:
		_cancel_active_puzzle()
		return
	_solved[id] = true
	_cancel_active_puzzle()
	EventBus.puzzle_solved.emit(StringName(id), _district_of(id))
	_grant_reward(id)
	_check_all_solved()
	# ProgressTracker сам считает пазлы по сигналу puzzle_solved выше;
	# здесь был вызов несуществующего increment_stat() — ошибка в рантайме.

## Идентификатор пазла = "<механизм>_<район>", поэтому район вытаскивается
## как остаток после первого подчёркивания (gas_station/power_station — с ним же).
func _district_of(id: String) -> StringName:
	var parts := id.split("_", true, 1)
	return StringName(parts[1]) if parts.size() > 1 else &""

func _grant_reward(id: String) -> void:
	if not _puzzle_data.has(id):
		return
	var data: Dictionary = _puzzle_data[id]
	match data["reward"]:
		"coins":
			CoinWallet.add(int(data["amount"]))
			EventBus.toast_requested.emit(
				LocalizationManager.tf("TOAST_COINS_GAINED", [data["amount"]]), "finding")
		"battery":
			EventBus.item_picked_up.emit(&"battery", int(data["amount"]))
			EventBus.toast_requested.emit(
				LocalizationManager.tf("TOAST_ITEM_FOUND", [LocalizationManager.t("ITEM_BATTERY")]), "finding")
		"medkit":
			EventBus.item_picked_up.emit(&"medkit", int(data["amount"]))
			EventBus.toast_requested.emit(
				LocalizationManager.tf("TOAST_ITEM_FOUND", [LocalizationManager.t("ITEM_MEDKIT")]), "finding")
		"ending":
			EventBus.toast_requested.emit(LocalizationManager.t("TOAST_REACTOR_ONLINE"), "achievement")

func _check_all_solved() -> void:
	var all_done := true
	for key in _puzzle_data:
		if not _solved.get(key, false):
			all_done = false
			break
	if all_done:
		all_puzzles_solved.emit()

func get_solved_count() -> int:
	return _solved.size()

func get_progress() -> float:
	if _puzzle_data.is_empty():
		return 0.0
	return float(_solved.size()) / float(_puzzle_data.size())

## Solved puzzles are saved with the game: they were not, so the cable box paid its 200 coins again on every launch, and
## after a New Game in the same session it stayed solved.
func to_dict() -> Dictionary:
	return {"solved": _solved.keys().map(func(k): return String(k))}

func from_dict(d: Dictionary) -> void:
	reset()
	var solved: Variant = d.get("solved", [])
	if not solved is Array:
		return
	for id: Variant in solved:
		if (id is String or id is StringName) and _puzzle_data.has(String(id)):
			_solved[String(id)] = true

func reset() -> void:
	_solved.clear()
	_cancel_active_puzzle()
