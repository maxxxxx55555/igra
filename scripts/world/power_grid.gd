extends Node
## Autoload "PowerGrid". Owns the 11 district progress stages, victory and
## the binary switch view used by PowerSwitch/puzzle interactables.

signal power_changed(district_id: StringName, on: bool)

const _DISTRICTS: Array = [
	preload("res://data/districts/district_suburbs.tres"),
	preload("res://data/districts/district_residential.tres"),
	preload("res://data/districts/district_park.tres"),
	preload("res://data/districts/district_school.tres"),
	preload("res://data/districts/district_hospital.tres"),
	preload("res://data/districts/district_gas_station.tres"),
	preload("res://data/districts/district_police.tres"),
	preload("res://data/districts/district_warehouses.tres"),
	preload("res://data/districts/district_industrial.tres"),
	preload("res://data/districts/district_substation.tres"),
	preload("res://data/districts/district_power_station.tres"),
]
var _by_id: Dictionary = {}
func _ready() -> void:
	for d in _DISTRICTS:
		if d is DistrictData:
			_by_id[(d as DistrictData).id] = d
func get_district(id: StringName) -> DistrictData:
	return _by_id.get(id, null)
func get_stage(id: StringName) -> int:
	var d := get_district(id)
	return d.stage if d != null else DistrictData.Stage.DARK
## The restored grid improves comfort without introducing a survival meter.
func get_thermal_comfort(id: StringName) -> StringName:
	match get_stage(id):
		DistrictData.Stage.DARK:
			return &"cold"
		DistrictData.Stage.FULL:
			return &"warm"
		_:
			return &"warming"

func all_districts() -> Array:
	return _by_id.values()
func is_unlocked(id: StringName) -> bool:
	var d := get_district(id)
	if d == null:
		return false
	for parent_id in d.powered_by:
		if get_stage(parent_id) < DistrictData.Stage.FULL:
			return false
	return true
## A branch that feeds nothing else: the station can run while it stays dark.
func is_optional(id: StringName) -> bool:
	for d in _by_id.values():
		if d.powered_by.has(id):
			return false
	return id != &"power_station"
func missing_prerequisite_name(id: StringName) -> String:
	var d := get_district(id)
	if d == null:
		return ""
	for parent_id in d.powered_by:
		if get_stage(parent_id) < DistrictData.Stage.FULL:
			var p := get_district(parent_id)
			return LocalizationManager.name_for("DISTRICT_NAME_", parent_id, p.display_name if p != null else "")
	return ""
func advance_district(id: StringName, new_stage: int) -> bool:
	var d := get_district(id)
	if d == null or not is_unlocked(id) or new_stage <= d.stage:
		if d != null and not is_unlocked(id):
			EventBus.inventory_notice.emit(
				LocalizationManager.tf("NEED_DISTRICT_FIRST", [missing_prerequisite_name(id)]))
		return false
	var old_stage := d.stage
	d.stage = new_stage as DistrictData.Stage
	EventBus.district_stage_changed.emit(id, new_stage)
	EventBus.power_grid_updated.emit()
	# Фонари на улицах загораются на стадии STREETS — этого события ждёт
	# обучение, чтобы закрыть последнюю фазу. Должно сработать ровно один
	# раз за район, в момент пересечения STREETS - а не при каждом
	# advance_district с new_stage >= STREETS (FULL тоже проходил этот
	# порог и стрелял событие повторно).
	if old_stage < DistrictData.Stage.STREETS and new_stage >= DistrictData.Stage.STREETS:
		EventBus.streetlight_activated.emit(id)
	if new_stage >= DistrictData.Stage.FULL:
		EventBus.district_restored.emit(id, new_stage)
	EventBus.emit_district_powered(id)
	power_changed.emit(id, new_stage > DistrictData.Stage.DARK)
	_check_victory()
	return true
## Публичная проверка «весь город восстановлен» — её спрашивает UI (экран
## финальной ночи), поэтому она не может остаться приватной.
func all_restored() -> bool:
	for d in _by_id.values():
		if d.stage < DistrictData.Stage.FULL:
			return false
	return true
## Раньше здесь немедленно объявлялась победа, как только последний район
## доходил до FULL: игра заканчивалась экраном победы, минуя финальную ночь
## и босса — при том, что Архитектор написан целиком. Теперь восстановление
## сети только запускает финал, а побеждает игрок, победив босса
## (см. scripts/world/finale_director.gd).
func _check_victory() -> void:
	if not all_restored():
		return
	var fd := get_node_or_null("/root/FinaleDirector")
	if fd == null:
		# Подстраховка: если финального режиссёра нет в дереве, город
		# восстановлен — этого достаточно для победы, зависать нельзя.
		GameManager.trigger_win()

## Бинарный взгляд на стадию: район «под напряжением», если улицы горят.
func is_powered(id: StringName) -> bool:
	return get_stage(id) >= DistrictData.Stage.STREETS

## Вкл/выкл района рубильником: STREETS <-> DARK. Вызов из power_switch/puzzle_base.
func toggle_district(id: StringName) -> bool:
	var d := get_district(id)
	if d == null:
		return false
	if is_powered(id):
		_set_stage_direct(id, DistrictData.Stage.DARK)
		return false
	return advance_district(id, DistrictData.Stage.STREETS)

func toggle(id: StringName) -> void:
	toggle_district(id)

func _set_stage_direct(id: StringName, new_stage: int) -> void:
	var d := get_district(id)
	if d == null:
		return
	d.stage = new_stage as DistrictData.Stage
	EventBus.district_stage_changed.emit(id, new_stage)
	EventBus.power_grid_updated.emit()
	power_changed.emit(id, new_stage > DistrictData.Stage.DARK)

func get_progress() -> Dictionary:
	return {"powered": powered_count(), "total": total_count()}

func powered_count() -> int:
	var n := 0
	for d in _by_id.values():
		if d.stage >= DistrictData.Stage.STREETS:
			n += 1
	return n

func total_count() -> int:
	return _by_id.size()
func reset() -> void:
	for d in _by_id.values():
		d.stage = DistrictData.Stage.DARK
		# Symmetry with advance_district/_set_stage_direct: listeners that
		# persist across a New Game (autoloads: music/env/grading) must be
		# told each district went back to DARK, not just "something changed".
		EventBus.district_stage_changed.emit(d.id, DistrictData.Stage.DARK)
	EventBus.power_grid_updated.emit()
func to_dict() -> Dictionary:
	var stages: Dictionary = {}
	for d in _by_id.values():
		stages[String(d.id)] = d.stage
	return {"stages": stages}
func from_dict(d: Dictionary) -> void:
	var stages: Dictionary = d.get("stages", {}) as Dictionary
	for d2 in _by_id.values():
		# SECURITY_PATCH_SPEC P-07: a signed-but-hand-edited save could set
		# any integer stage (e.g. 99), skipping repair sequencing entirely
		# and fabricating "all restored" for the finale/ending checks.
		var st := clampi(int(stages.get(String(d2.id), DistrictData.Stage.DARK)), 0, DistrictData.Stage.FULL)
		d2.stage = st
		# Same reason as reset(): sync persistent listeners to the loaded
		# stage instead of relying on a later per-district signal.
		EventBus.district_stage_changed.emit(d2.id, st)
	EventBus.power_grid_updated.emit()