class_name Wave2DistrictFlow
extends Node

## Deterministic 3-Step District Loop & Safe-Zone Director across all 11 districts.
## Step 1: Collect 6 relay parts (anti-dupe tokens).
## Step 2: Repair the main district fusebox (lights warm sodium safe zone).
## Step 3: Pass through the physical illuminated exit gate to the next district (or the Architect on District 11).

signal state_changed(new_state: StringName, district_index: int)
signal relay_parts_changed(collected: int, required: int)
signal relay_collected  # Acquisition only: restoring a checkpoint must stay silent.
signal district_cycle_started(district_index: int)
signal fusebox_repaired(district_index: int)
signal exit_gate_unlocked(district_index: int)
signal district_transition_requested(next_district_index: int)
signal game_victory_reached
signal safe_zone_toggled(is_inside: bool)

const STATE_SCAVENGE: StringName = &"SCAVENGE_PARTS"
const STATE_FUSEBOX: StringName = &"REPAIR_FUSEBOX"
const STATE_GATE: StringName = &"REACH_EXIT_GATE"
const STATE_TRANSITION: StringName = &"TRANSITIONING"
const STATE_VICTORY: StringName = &"VICTORY"

const TOTAL_DISTRICTS: int = 11
const REQUIRED_PARTS_PER_DISTRICT: int = 6
const SAFE_ZONE_BATTERY_RATE_PER_SEC: float = 14.0
const SAFE_ZONE_WARMTH_RATE_PER_SEC: float = 18.0
const MAX_SAFE_DELTA_SEC: float = 0.05
const MIN_MOB_SPAWN_DIST_M: float = 18.0
const INTERACT_DEBOUNCE_MSEC: int = 200
const GATE_NOTICE_MSEC: int = 8000
const ENDINGS_PATH := "user://tls_endings.json"
const SAVE_STORE := preload("res://scripts/core/save_system.gd")

# Lead-in seconds, hearing radius, echo spacing, optional beam-load units.
# This is a route overlay, never a required wait or an extra payment.
const GRID_LOAD_BY_DISTRICT: Array[Vector4] = [
	Vector4.ZERO, Vector4.ZERO, Vector4.ZERO,
	Vector4(0.92, 14.0, 0.0, 0.0),
	Vector4(1.12, 16.5, 0.0, 0.0),
	Vector4(0.78, 18.5, 0.74, 0.0),
	Vector4(0.85, 21.0, 0.67, 0.0),
	Vector4(0.90, 18.0, 0.72, 2.0),
	Vector4(1.08, 23.0, 0.0, 3.5),
	Vector4(0.96, 19.0, 0.64, 4.0),
	Vector4(1.23, 25.0, 1.26, 4.5),
]
# Bitmask for pairs at 2/6, 4/6, and 6/6. Unselected pairs make a local snap only.
const GRID_LOAD_PAIR_MASKS: Array[int] = [0, 0, 0, 5, 6, 5, 7, 5, 6, 7, 5]

var _state: StringName = STATE_SCAVENGE
var _district_index: int:
	get: return SecurityVault.get_guarded_int(StringName("runtime_flow_%d_district_index" % get_instance_id()), 0)
	set(value): SecurityVault.set_guarded_int(StringName("runtime_flow_%d_district_index" % get_instance_id()), clampi(value, 0, TOTAL_DISTRICTS - 1))
var _collected_parts: int:
	get: return SecurityVault.get_guarded_int(StringName("runtime_flow_%d_collected_parts" % get_instance_id()), 0)
	set(value): SecurityVault.set_guarded_int(StringName("runtime_flow_%d_collected_parts" % get_instance_id()), clampi(value, 0, REQUIRED_PARTS_PER_DISTRICT))
var _consumed_tokens: Dictionary = {}
# Per-district snapshot at the second pickup. Never use the Continue spawn or
# the current camera to relocate pools a player already navigated by.
var _lamp_focus: Dictionary = {}
var _completed_districts: Dictionary = {}
var _in_safe_zone: bool = false
var _transition_lock: bool = false
var _resume_at_entry := false
var _last_interact_msec: int = -INTERACT_DEBOUNCE_MSEC
var _refused_msec := -GATE_NOTICE_MSEC


func _ready() -> void:
	EventBus.game_state_changed.connect(_on_game_state_changed)
	EventBus.game_started.connect(_on_game_started)


func _on_game_started() -> void:
	# The victory autosave was made inside the live exit trigger. Keep its
	# vitals and district progress, but use the normal D11 entry on Continue.
	if _resume_at_entry:
		_resume_at_entry = false
		SaveSystem.consume_pending_player_pos()


# Death is evaluated before DEAD. Victory is evaluated immediately after WIN.
# Keep the profile independent of the last playable checkpoint and NG+ resets.
func _on_game_state_changed(state: int) -> void:
	if EndingsManager.ending_reached.is_connected(_record_ending):
		EndingsManager.ending_reached.disconnect(_record_ending)
	if state == GameManager.GameState.DEAD:
		_record_ending(EndingsManager.get_ending())
	elif state == GameManager.GameState.WIN:
		EndingsManager.ending_reached.connect(_record_ending, CONNECT_ONE_SHOT)


func get_unlocked_endings() -> Array[String]:
	var saved: Variant = SAVE_STORE.read_signed(ENDINGS_PATH)
	var unlocked: Array[String] = []
	if saved is Array:
		for id: String in EndingsManager.ENDING_DATA:
			if saved.has(id):
				unlocked.append(id)
	return unlocked


func _record_ending(id: StringName) -> void:
	var unlocked := get_unlocked_endings()
	if not EndingsManager.ENDING_DATA.has(String(id)) or unlocked.has(String(id)):
		return
	unlocked.append(String(id))
	if not SAVE_STORE.write_signed(ENDINGS_PATH, unlocked):
		EventBus.toast_requested.emit(LocalizationManager.t("SAVE_FAILED_STORAGE"), "danger")


func start_district(district_index: int, completed_list: Array = [], sync_grid: bool = true) -> void:
	_transition_lock = false
	_last_interact_msec = -INTERACT_DEBOUNCE_MSEC
	_district_index = clampi(district_index, 0, TOTAL_DISTRICTS - 1)
	_collected_parts = _part_count(_district_index)
	_state = STATE_FUSEBOX if _collected_parts == REQUIRED_PARTS_PER_DISTRICT else STATE_SCAVENGE
	_completed_districts.clear()
	for idx in completed_list:
		if typeof(idx) in [TYPE_INT, TYPE_FLOAT] and float(idx) == int(idx) and int(idx) >= 0 and int(idx) < TOTAL_DISTRICTS:
			_completed_districts[int(idx)] = true
	# Old/partial saves can have a restored physical grid without a Wave 2 token.
	if sync_grid:
		for idx in TOTAL_DISTRICTS:
			if PowerGrid.get_stage(DistrictSceneFactory.DISTRICTS[idx]) == DistrictData.Stage.FULL:
				_completed_districts[idx] = true
	if _completed_districts.has(_district_index):
		_state = STATE_GATE
	district_cycle_started.emit(_district_index)
	state_changed.emit(_state, _district_index)
	relay_parts_changed.emit(_collected_parts, REQUIRED_PARTS_PER_DISTRICT)


func _exit_tree() -> void:
	if not is_instance_valid(SecurityVault):
		return
	for key in ["district_index", "collected_parts"]:
		SecurityVault.forget_runtime_guard(StringName("runtime_flow_%d_%s" % [get_instance_id(), key]))

func has_relay_part(part_id: String) -> bool:
	return _consumed_tokens.has("d%d_%s" % [_district_index, part_id.strip_edges()])

func _part_count(idx: int) -> int:
	var prefix := "d%d_" % idx
	var count := 0
	for token: String in _consumed_tokens:
		if token.begins_with(prefix):
			count += 1
	return count

func relay_at(ordinal: int) -> String:
	# The existing token array preserves acquisition order across save/load.
	var prefix := "d%d_" % _district_index
	for key: String in _consumed_tokens:
		if key.begins_with(prefix):
			ordinal -= 1
			if ordinal == 0:
				return key.trim_prefix(prefix)
	return ""


func _remember_focus() -> void:
	var actor := GameManager.player as Node3D
	if not is_instance_valid(actor) or not actor.is_inside_tree():
		return
	var eye := actor.get_viewport().get_camera_3d()
	var point := actor.global_position
	var yaw := eye.global_rotation.y if eye != null else actor.global_rotation.y
	if not point.is_finite() or not is_finite(yaw):
		return
	# Integer centimetres and milliradians survive a JSON round trip exactly.
	_lamp_focus[str(_district_index)] = [roundi(point.x * 100), roundi(point.z * 100), roundi(yaw * 1000)]


# x, yaw in radians, z. No height is needed on the street grid.
func restoration_focus() -> Vector3:
	var v: Array = _lamp_focus.get(str(_district_index), [])
	return Vector3(v[0] * 0.01, v[2] * 0.001, v[1] * 0.01) if v.size() == 3 else Vector3.INF


func _restore_focus(raw: Variant) -> void:
	_lamp_focus.clear()
	if not raw is Dictionary or raw.size() > TOTAL_DISTRICTS:
		return
	for idx in TOTAL_DISTRICTS:
		var v: Variant = raw.get(str(idx))
		if not v is Array or v.size() != 3 or _part_count(idx) < 2:
			continue
		var values: Array[int] = []
		for n: Variant in v:
			if not (n is float or n is int) or not is_finite(n) or absf(n) > 8000.0 or int(n) != n:
				break
			values.append(int(n))
		if values.size() == 3 and absi(values[2]) <= 3142:
			_lamp_focus[str(idx)] = values


func to_dict() -> Dictionary:
	return {"district":_district_index, "parts":_collected_parts,
		"tokens":_consumed_tokens.keys(), "completed":get_completed_districts(),
		"lamp_focus":_lamp_focus.duplicate(true), "victory": _state == STATE_VICTORY}

static func is_valid_relay_token(token: Variant) -> bool:
	if not token is String or token.length() > 16 or token.get_slice_count("_") != 4:
		return false
	var key := String(token)
	var district := key.get_slice("_", 0).trim_prefix("d").to_int()
	var index := key.get_slice("_", 3).to_int()
	return district >= 0 and district < TOTAL_DISTRICTS and index >= 0 and index < Wave2GameBridge.RELAY_OFFSETS.size() \
		and key == "d%d_d%d_relay_%02d" % [district, district, index]


func restore(data: Dictionary) -> void:
	_consumed_tokens.clear()
	var tokens: Variant = data.get("tokens", [])
	if tokens is Array and tokens.size() <= TOTAL_DISTRICTS * REQUIRED_PARTS_PER_DISTRICT:
		for token: Variant in tokens:
			if is_valid_relay_token(token):
				var idx := String(token).get_slice("_", 0).trim_prefix("d").to_int()
				if _part_count(idx) < REQUIRED_PARTS_PER_DISTRICT:
					_consumed_tokens[token] = true
	_restore_focus(data.get("lamp_focus"))
	var completed: Variant = data.get("completed", [])
	# reset_all() clears the flow before the old grid. The new world's
	# start_district will reconcile legacy checkpoints after the grid is ready.
	start_district(int(data.get("district", 0)), completed if completed is Array else [], not data.is_empty())
	_resume_at_entry = data.get("victory") is bool and data.victory and _district_index == TOTAL_DISTRICTS - 1 and _state == STATE_GATE

func grid_load_profile(ordinal: int, street_switch: bool = false) -> Vector4:
	var district := _district_index
	var load_profile := GRID_LOAD_BY_DISTRICT[district]
	if load_profile == Vector4.ZERO:
		return Vector4.ZERO
	if street_switch:
		if ordinal < DistrictData.Stage.PARTIAL or ordinal > DistrictData.Stage.FULL:
			return Vector4.ZERO
		# A partial repair makes a shorter, milder report than closing the full bus.
		if ordinal < DistrictData.Stage.FULL:
			load_profile.x += 0.12
			load_profile.y *= 0.8
			load_profile.z = 0.0
			load_profile.w *= 0.65
	elif ordinal < 2 or ordinal > REQUIRED_PARTS_PER_DISTRICT or ordinal % 2 != 0:
		return Vector4.ZERO
	else:
		@warning_ignore("integer_division")
		var pair_bit := 1 << (ordinal / 2 - 1)
		if (GRID_LOAD_PAIR_MASKS[district] & pair_bit) == 0:
			return Vector4.ZERO
	return load_profile


func parts_collected() -> int:
	return _collected_parts


func get_state() -> StringName:
	return _state


func get_district_index() -> int:
	return _district_index


func get_step_number() -> int:
	if _state == STATE_SCAVENGE:
		return 1
	if _state == STATE_FUSEBOX:
		return 2
	return 3


func get_completed_districts() -> Array[int]:
	var out: Array[int] = []
	for k in _completed_districts.keys():
		out.append(int(k))
	out.sort()
	return out


func is_gate_unlocked() -> bool:
	return _state == STATE_GATE or _state == STATE_TRANSITION or _state == STATE_VICTORY


func try_collect_relay_part(unique_part_id: String) -> bool:
	if _state != STATE_SCAVENGE or GameManager.is_dead() or GameManager.is_win():
		return false
	var token_key := "d%d_%s" % [_district_index, unique_part_id.strip_edges()]
	if not is_valid_relay_token(token_key) or _consumed_tokens.has(token_key) or not _allow_interact():
		return false
	_consumed_tokens[token_key] = Time.get_ticks_msec()
	_collected_parts = _part_count(_district_index)
	if _collected_parts == 2:
		_remember_focus()
	var complete := _collected_parts == REQUIRED_PARTS_PER_DISTRICT
	if complete:
		_state = STATE_FUSEBOX
	relay_collected.emit()
	relay_parts_changed.emit(_collected_parts, REQUIRED_PARTS_PER_DISTRICT)
	if complete:
		state_changed.emit(_state, _district_index)
	return true


func try_repair_fusebox() -> bool:
	if _state != STATE_FUSEBOX or GameManager.is_dead() or GameManager.is_win():
		return false
	if not _allow_interact():
		return false
	_state = STATE_GATE
	_completed_districts[_district_index] = true
	fusebox_repaired.emit(_district_index)
	exit_gate_unlocked.emit(_district_index)
	state_changed.emit(_state, _district_index)
	return true


func _grid_is_restored() -> bool:
	return PowerGrid.get_stage(DistrictSceneFactory.DISTRICTS[_district_index]) == DistrictData.Stage.FULL


## The street power switch is a second legitimate path to restoring a district.
## Mirror completion without replaying the fusebox rewards or surge.
func sync_restored_grid() -> void:
	if _state not in [STATE_SCAVENGE, STATE_FUSEBOX] or not _grid_is_restored():
		return
	_completed_districts[_district_index] = true
	_state = STATE_GATE
	exit_gate_unlocked.emit(_district_index)
	state_changed.emit(_state, _district_index)


func try_enter_exit_gate() -> bool:
	# A physical crossing is one-shot via the state and lock, not a repeated
	# button press. Never drop it in the fusebox interaction's debounce window.
	if _state != STATE_GATE or _transition_lock:
		return false
	if is_inside_tree() and (not GameManager.is_playing() or get_tree().paused or UIManager.is_hud_blocked()):
		return false
	var refusal := gate_refusal()
	if not refusal.is_empty():
		# Standing in the gate asks every physics frame. Answer once in a while.
		var now := Time.get_ticks_msec()
		if now - _refused_msec >= GATE_NOTICE_MSEC:
			_refused_msec = now
			EventBus.inventory_notice.emit(refusal)
		return false
	if _district_index + 1 >= TOTAL_DISTRICTS:
		return FinaleDirector.request_encounter()
	_transition_lock = true
	_state = STATE_TRANSITION
	state_changed.emit(_state, _district_index)
	district_transition_requested.emit(_district_index + 1)
	return true


## The map can reach a branch out of walking order, so the next street may still
## lack its own feeder, and the station can be lit before the whole city is.
func gate_refusal() -> String:
	if not is_inside_tree():
		return ""
	if _district_index + 1 >= TOTAL_DISTRICTS:
		return "" if PowerGrid.all_restored() else I18nSync.t("OBJ_GRID_GAPS", {"left": _dark_districts()})
	var next := StringName(DistrictSceneFactory.DISTRICTS[_district_index + 1])
	return "" if PowerGrid.is_unlocked(next) else LocalizationManager.tf("NEED_DISTRICT_FIRST", [PowerGrid.missing_prerequisite_name(next)])


func _dark_districts() -> int:
	return TOTAL_DISTRICTS - DistrictManager.count_restored()


func mirror_architect_victory() -> void:
	if _district_index != TOTAL_DISTRICTS - 1 or _state == STATE_VICTORY or SecurityVault.campaign_ending().is_empty():
		return
	_transition_lock = true
	_state = STATE_VICTORY
	state_changed.emit(_state, _district_index)
	game_victory_reached.emit()


func cancel_pending_transition() -> void:
	# A death or pause can interrupt a deferred gate crossing. Keep the
	# restored grid but unlock the crossing so a revive can try it again.
	if _state == STATE_TRANSITION:
		_transition_lock = false
		_state = STATE_GATE
		state_changed.emit(_state, _district_index)


func tick_offline_safe_zone(delta: float, is_inside_lit_lamp: bool, battery_pct: float, warmth_pct: float) -> Dictionary:
	var meters := tick_safe_zone_meters(delta, is_inside_lit_lamp, battery_pct, warmth_pct)
	return {"battery_pct": meters.x, "warmth_pct": meters.y, "in_safe_zone": _in_safe_zone}


## Value type on the live frame path; retain the dictionary API for independent callers.
func tick_safe_zone_meters(delta: float, is_inside_lit_lamp: bool, battery_pct: float, warmth_pct: float) -> Vector2:
	var dt: float = 0.0 if (is_nan(delta) or is_inf(delta)) else clampf(delta, 0.0, MAX_SAFE_DELTA_SEC)
	var b: float = 0.0 if (is_nan(battery_pct) or is_inf(battery_pct)) else clampf(battery_pct, 0.0, 100.0)
	var w: float = 0.0 if (is_nan(warmth_pct) or is_inf(warmth_pct)) else clampf(warmth_pct, 0.0, 100.0)

	if is_inside_lit_lamp != _in_safe_zone:
		_in_safe_zone = is_inside_lit_lamp
		safe_zone_toggled.emit(_in_safe_zone)

	if _in_safe_zone and dt > 0.0:
		b = clampf(b + SAFE_ZONE_BATTERY_RATE_PER_SEC * dt, 0.0, 100.0)
		w = clampf(w + SAFE_ZONE_WARMTH_RATE_PER_SEC * dt, 0.0, 100.0)
	return Vector2(b, w)


func get_objective_key_and_args() -> Dictionary:
	if _state == STATE_SCAVENGE:
		return {"key": "OBJ_STEP1_PARTS", "args": {"have": _collected_parts, "need": REQUIRED_PARTS_PER_DISTRICT}}
	if _state == STATE_FUSEBOX:
		return {"key": "OBJ_STEP2_FUSEBOX", "args": {}}
	if _state in [STATE_GATE, STATE_TRANSITION]:
		if _district_index == TOTAL_DISTRICTS - 1:
			if is_inside_tree() and not PowerGrid.all_restored():
				return {"key": "OBJ_GRID_GAPS", "args": {"left": _dark_districts()}}
			return {"key": "PROMPT_GATE_FINAL", "args": {}}
		return {"key": "OBJ_STEP3_GATE", "args": {"next": _district_index + 2}}
	return {"key": "OBJ_VICTORY", "args": {}}


static func filter_safe_mob_spawns(candidates: Array[Vector3], player_start: Vector3, desired_count: int = 3) -> Array[Vector3]:
	var valid: Array[Vector3] = []
	var min_d2: float = MIN_MOB_SPAWN_DIST_M * MIN_MOB_SPAWN_DIST_M
	for p in candidates:
		if not p.is_finite() or p in valid:
			continue
		var offset := p - player_start
		if Vector2(offset.x, offset.z).length_squared() >= min_d2:
			valid.append(p)
		if valid.size() >= maxi(2, desired_count):
			break
	return valid


func _allow_interact() -> bool:
	if GameManager.is_paused() or GameManager.is_changing_run() or (is_inside_tree() and get_tree().paused):
		return false
	var now: int = Time.get_ticks_msec()
	if now - _last_interact_msec < INTERACT_DEBOUNCE_MSEC:
		return false
	_last_interact_msec = now
	return true
