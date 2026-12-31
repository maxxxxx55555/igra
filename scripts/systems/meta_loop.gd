extends Node
## Autoload "MetaLoop". What carries over from one night to the next: a contract
## taken on a dark district, the charms the keeper wears, and the best mastery
## each district has given up. Systems ask mult() and worn(); nothing is pushed.

signal changed

const PATH := "user://meta_loop.json"
const SLOTS := 3
const CONTRACTS := {
	"dead_grid": {"battery": 1.45, "anomaly": 1.5, "yield": 1.35},
	"night_hunt": {"enemy_speed": 1.1, "hunter_hearing": 1.25},
	"no_mercy": {"regen": 0.0, "mastery": 2.0},
}
## Three charms of one kit worn together add the kit's own knob.
const KITS := {
	"line": {"outage": 0.7},
	"hand": {"noise": 0.88},
	"lamp": {"battery": 0.88},
}
## em_range is 28 m over the usual 22: the set hisses six metres earlier.
const RELICS := {
	"copper_coil": {"kit": "line", "em_range": 28.0 / 22.0, "uv_drain": 0.75},
	"bakelite_fuse": {"kit": "line", "outage": 0.6},
	"dispatcher_tape": {"kit": "line", "phone_xp": 2.0},
	"cloth_tape": {"kit": "hand"},
	"brass_lighter": {"kit": "hand", "fire_radius": 1.35},
	"felt_insoles": {"kit": "hand", "noise": 0.82},
	"camera_lens": {"kit": "lamp"},
	"hand_dynamo": {"kit": "lamp", "battery": 0.85},
	"steel_thermos": {"kit": "lamp", "stamina_regen": 1.25},
}
## Forest caches and hidden rooms. The coil and the tape come from payphones, the lighter from behind the boards.
const RELIC_SECRETS := {
	"secret_suburbs_01": "cloth_tape",
	"secret_residential_01": "bakelite_fuse",
	"secret_park_01": "felt_insoles",
	"secret_school_01": "camera_lens",
	"secret_hospital_01": "steel_thermos",
	"secret_police_01": "hand_dynamo",
}
const TAPE_AFTER_PHONES := 4
const LIGHTER_AFTER_BOARDS := 3
const HUNT_DROP := 0.08
const PIPE_REFUND := 18.0
const LENS_CRIT := 0.2

const RELAY_XP := 40
const FIND_XP := 60
const CLEAR_XP := 120
const STYLE_XP := 80
const QUIET_SIGHTINGS := 2
const FAST_SEC := 600.0
const RANK_XP: Array[int] = [100, 220, 340, 460]
const XP_MAX := 4000
const STREAK_STEP := 0.1
const STREAK_CAP := 5
## Total ranks across the city that open each plan and each lantern glass.
const PLANS := {4: "portable_workbench", 10: "enhanced_battery", 18: "battery_l2"}
const TINT_AT: Array[int] = [0, 3, 8, 15]
const TINTS: Array[Color] = [Color.WHITE, Color(1.0, 0.84, 0.62), Color(0.78, 1.0, 0.82), Color(0.74, 0.86, 1.0)]

const SEC_MAX := 86400.0
const _STORE := preload("res://scripts/core/save_system.gd")

var _relics: Array[String] = []
var _belt: Array[String] = []
var _phones := 0
var _boards := 0
var _tint := 0
var _streak := 0
var _best: Dictionary = {}
var _run_id := ""
var _run: Dictionary = {}
var _dirty := false
## The product of the contract and the belt per knob, worked out once for the pair and read-only: the street asks every frame.
var _mods := {&"": 1.0}
var _mods_contract := ""
var _mods_belt: Array[String] = []


func _ready() -> void:
	_restore(_STORE.read_signed(PATH))
	Wave2Flow.relay_collected.connect(_on_relay)
	EventBus.secret_found.connect(_on_secret)
	EventBus.destructible_broken.connect(_on_broken)
	EventBus.district_restored.connect(_on_restored)
	EventBus.player_detected.connect(_on_detected)
	EventBus.player_died.connect(_on_died)
	EventBus.enemy_died.connect(_on_enemy_died)
	EventBus.game_saved.connect(_flush)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_PAUSED, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_EXIT_TREE]:
		_flush()


func _process(delta: float) -> void:
	if GameManager.is_playing():
		var entry := _entry(_here())
		if float(entry.sec) < SEC_MAX:
			entry.sec = minf(float(entry.sec) + delta, SEC_MAX)
			_dirty = true  # written with the next checkpoint, pause or exit


# ---- what other systems read

func mult(knob: String) -> float:
	var paper := contract()
	if paper != _mods_contract or _mods_belt != _belt:
		_work_out(paper)
	return _mods.get(knob, 1.0)


func _work_out(paper: String) -> void:
	_mods_contract = paper
	_mods_belt.assign(_belt)
	var parts: Array[Dictionary] = []
	if CONTRACTS.has(paper):
		parts.append(CONTRACTS[paper])
	var kits := {}
	for id in _belt:
		var relic: Dictionary = RELICS[id]
		parts.append(relic)
		kits[relic.kit] = int(kits.get(relic.kit, 0)) + 1
	for kit: String in kits:
		if kits[kit] == SLOTS:
			parts.append(KITS[kit])
	var mods := {}
	for part in parts:
		for knob: String in part:
			if part[knob] is float or part[knob] is int:
				mods[knob] = float(mods.get(knob, 1.0)) * float(part[knob])
	mods.make_read_only()
	_mods = mods


func worn(id: String) -> bool:
	return id in _belt


func worn_count() -> int:
	return _belt.size()


func owns(id: String) -> bool:
	return id in _relics


## The contract in force where the keeper stands. It ends when the district is restored.
func contract() -> String:
	return contract_of(_here())


func contract_of(district: String) -> String:
	if _run_id != SaveSystem.get_run_id() or PowerGrid.get_stage(StringName(district)) >= DistrictData.Stage.FULL:
		return ""
	var entry: Variant = _run.get(district)
	return String(entry.contract) if entry is Dictionary else ""


func can_sign(district: String) -> bool:
	return PowerGrid.get_district(StringName(district)) != null and PowerGrid.get_stage(StringName(district)) == DistrictData.Stage.DARK


func rank_of(district: String) -> int:
	var xp := int(_best.get(district, 0))
	var rank := 0
	for need in RANK_XP:
		rank += int(xp >= need)
	return rank


func mastery_xp(district: String) -> int:
	return int(_best.get(district, 0))


func total_ranks() -> int:
	var total := 0
	for district: String in _best:
		total += rank_of(district)
	return total


## 0..4. New Game+ grows with it: 5% more health on the monsters and 5% more XP for each step.
func plus_multiplier() -> float:
	return 1.0 + 0.05 * mini(4, floori(total_ranks() / 11.0)) if NewGamePlus.get_current_ng_plus() > 0 else 1.0


func streak() -> int:
	return _streak


func tint() -> int:
	return _tint


func tint_color() -> Color:
	return TINTS[_tint]


# ---- what the keeper chooses

## Signing the same paper twice tears it up.
func sign_contract(id: String) -> bool:
	var district := _here()
	if not CONTRACTS.has(id) or not can_sign(district):
		return false
	var entry := _entry(district)
	entry.contract = "" if entry.contract == id else id
	_commit()
	return true


func wear(id: String) -> bool:
	if worn(id):
		_belt.erase(id)
	elif owns(id) and _belt.size() < SLOTS:
		_belt.append(id)
	else:
		return false
	_commit()
	return true


func set_tint(index: int) -> bool:
	if index < 0 or index >= TINTS.size() or total_ranks() < TINT_AT[index]:
		return false
	_tint = index
	get_tree().call_group(&"player", &"refresh_shop_flashlight_upgrades")
	_commit()
	return true


func grant_relic(id: String) -> bool:
	if not RELICS.has(id) or owns(id):
		return false
	_relics.append(id)
	EventBus.toast_requested.emit(LocalizationManager.tf("RELIC_FOUND", [LocalizationManager.t("RELIC_" + id.to_upper())]), "finding")
	_commit()
	return true


func payphone_answered(district: String) -> bool:
	if not _score(district, "phone", FIND_XP):
		return false
	_phones += 1
	XpManager.add_xp(int(25.0 * mult("phone_xp")))
	grant_relic("copper_coil")
	if _phones >= TAPE_AFTER_PHONES:
		grant_relic("dispatcher_tape")
	return true


func answered(district: String) -> bool:
	return "phone" in _entry(district).marks


# ---- what the night reports

func _on_relay() -> void:
	_score(_here(), "relay_%d" % Wave2Flow.parts_collected(), RELAY_XP)


func _on_secret(id: String) -> void:
	_score(id.trim_prefix("secret_").rsplit("_", true, 1)[0], id, FIND_XP)
	if RELIC_SECRETS.has(id):
		grant_relic(RELIC_SECRETS[id])


func _on_broken(_at: Vector3, kind: StringName) -> void:
	if kind != &"BARRICADE_BOARD" or owns("brass_lighter"):
		return
	_boards += 1
	_dirty = true
	if _boards >= LIGHTER_AFTER_BOARDS:
		grant_relic("brass_lighter")


func _on_enemy_died(_at: Vector3) -> void:
	if contract() != "night_hunt" or randf() >= HUNT_DROP:
		return
	var left := RELICS.keys().filter(func(id: String) -> bool: return not owns(id))
	if not left.is_empty():
		grant_relic(left.pick_random())


func _on_detected(_id: StringName) -> void:
	var entry := _entry(_here())
	entry.seen = mini(int(entry.seen) + 1, 9999)
	_dirty = true


func _on_died() -> void:
	var entry := _entry(_here())
	entry.deaths = mini(int(entry.deaths) + 1, 9999)
	_streak = 0
	_commit()


func _on_restored(id: StringName, _stage: int) -> void:
	var district := String(id)
	var entry := _entry(district)
	if "clear" in entry.marks or PowerGrid.get_district(id) == null:
		return
	entry.marks.append("clear")
	if entry.deaths == 0:
		_streak = mini(_streak + 1, 99)
		_score(district, "unhurt", CLEAR_XP, true)
	if entry.seen <= QUIET_SIGHTINGS:
		_score(district, "quiet", STYLE_XP, true)
	if entry.sec <= FAST_SEC:
		_score(district, "fast", STYLE_XP, true)
	if entry.contract == "dead_grid" and randf() < float(CONTRACTS.dead_grid.yield) - 1.0:
		for plan: String in PLANS.values():
			if ProgressTracker.learn_blueprint(plan):
				break
	entry.contract = ""
	_commit()


## `closing`: the district has just come back, so its contract is still owed its share.
func _score(district: String, mark: String, xp: int, closing := false) -> bool:
	if PowerGrid.get_district(StringName(district)) == null:
		return false
	var entry := _entry(district)
	if mark in entry.marks:
		return false
	entry.marks.append(mark)
	var share := 1.0 + STREAK_STEP * mini(_streak, STREAK_CAP)
	share *= float(CONTRACTS.get(entry.contract, {}).get("mastery", 1.0)) if closing else mult("mastery")
	entry.xp = mini(int(entry.xp) + roundi(xp * share), XP_MAX)
	var before := rank_of(district)
	_best[district] = maxi(mastery_xp(district), int(entry.xp))
	if rank_of(district) > before:
		EventBus.toast_requested.emit(LocalizationManager.tf("MASTERY_RANK_UP", [
			LocalizationManager.name_for("DISTRICT_NAME_", StringName(district)), rank_of(district)]), "objective")
	for need: int in PLANS:
		if total_ranks() >= need:
			ProgressTracker.learn_blueprint(PLANS[need])
	_dirty = true
	changed.emit()
	return true


# ---- storage

func _here() -> String:
	return String(DistrictManager.current_district)


## This run's notes on a district. Another save slot or a new game starts a clean page.
func _entry(district: String) -> Dictionary:
	if _run_id != SaveSystem.get_run_id():
		_run_id = SaveSystem.get_run_id()
		_run.clear()
	if not _run.has(district):
		_run[district] = {"marks": [], "xp": 0, "deaths": 0, "seen": 0, "sec": 0.0, "contract": ""}
	return _run[district]


func _commit() -> void:
	_dirty = true
	_flush()
	changed.emit()


func _flush() -> void:
	if not _dirty:
		return
	_dirty = not _STORE.write_signed(PATH, to_dict())  # a full or locked disk: the next checkpoint tries again


func to_dict() -> Dictionary:
	return {"relics": _relics, "belt": _belt, "phones": _phones, "boards": _boards, "tint": _tint,
		"streak": _streak, "best": _best, "run_id": _run_id, "run": _run}


func wipe() -> void:
	_restore({})
	_commit()


## A signed file can still be an old or an edited one: keep only names this build knows, inside their bounds.
func _restore(raw: Variant) -> void:
	var data: Dictionary = raw if raw is Dictionary else {}
	_relics = _known(data.get("relics"))
	_belt = _known(data.get("belt")).filter(owns).slice(0, SLOTS)
	_phones = ProgressTracker.bounded_count(data.get("phones", 0), 9999)
	_boards = ProgressTracker.bounded_count(data.get("boards", 0), 9999)
	_streak = ProgressTracker.bounded_count(data.get("streak", 0), 99)
	_best = {}
	_run = {}
	_run_id = _STORE.clean_run_id(data.get("run_id"))
	var best: Dictionary = data.best if data.get("best") is Dictionary else {}
	var run: Dictionary = data.run if data.get("run") is Dictionary else {}
	for id: StringName in DistrictSceneFactory.DISTRICTS:
		var district := String(id)
		var xp := ProgressTracker.bounded_count(best.get(district, 0), XP_MAX)
		if xp > 0:
			_best[district] = xp
		if run.get(district) is Dictionary:
			_run[district] = _clean_entry(run[district])
	_tint = ProgressTracker.bounded_count(data.get("tint", 0), TINTS.size() - 1)
	if total_ranks() < TINT_AT[_tint]:
		_tint = 0
	_dirty = false


static func _known(raw: Variant) -> Array[String]:
	var out: Array[String] = []
	if raw is Array:
		for id: Variant in raw:
			if id is String and RELICS.has(id) and id not in out:
				out.append(id)
	return out


static func _clean_entry(raw: Dictionary) -> Dictionary:
	var marks: Array = []
	if raw.get("marks") is Array:
		for mark: Variant in raw.marks.slice(0, 24):
			if mark is String and mark.length() <= 40 and mark not in marks:
				marks.append(mark)
	var paper: Variant = raw.get("contract")
	return {
		"marks": marks,
		"xp": ProgressTracker.bounded_count(raw.get("xp", 0), XP_MAX),
		"deaths": ProgressTracker.bounded_count(raw.get("deaths", 0), 9999),
		"seen": ProgressTracker.bounded_count(raw.get("seen", 0), 9999),
		"sec": float(ProgressTracker.bounded_count(raw.get("sec", 0), 86400)),
		"contract": paper if paper is String and CONTRACTS.has(paper) else "",
	}
