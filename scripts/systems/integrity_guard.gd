extends Node

const _Log := preload("res://scripts/security/security_log.gd")
const _Scan := preload("res://scripts/security/integrity_scan.gd")
## The wallet's own cap (coin_wallet.gd): about 80 times what a winning run earns (the bot's wins earn 11,000).
const MAX_COINS: int = 999999
## Two clocks that run in real time, the engine's monotonic ticks and the system's wall clock, keep step; a hooked timer (a speed hack) moves one of
## them. A window of CLOCK_WINDOW_SEC is off when they differ by more than CLOCK_TOLERANCE of it; CLOCK_OFF_WINDOWS in a row are a speed hack (a wall
## clock set once, or a phone that slept, is one window).
const CLOCK_WINDOW_SEC: float = 10.0
const CLOCK_TOLERANCE: float = 0.25
const CLOCK_OFF_WINDOWS: int = 2
const EMULATOR_MARKS: Array[String] = ["sdk_gphone", "emulator", "android sdk built for", "genymotion", "ranchu", "vbox"]
const ECONOMY_INTERVAL: float = 5.0
const WATCHDOG_INTERVAL: float = 1.0
const MAX_TICK_DISPLACEMENT_M: float = 28.0
const MIN_PLAYER_Y: float = -50.0
const MAX_PLAYER_Y: float = 120.0
## The game never runs faster than real time (the hit-stop and the slow motion of wow_director.gd only go below 1.0): a release build puts the speed back and says so.
const MAX_TIME_SCALE: float = 1.05
## A vital over its own maximum by more than this share is a memory edit and not a rounding.
const VITALS_SLACK: float = 1.05

## Unscaled monotonic active time is independent of Engine.time_scale and frame delta.
var gameplay_clock_usec: int = 0
var _gameplay_last_usec: int = 0
var _gameplay_running: bool = false
var _suspended: bool = false

var _economy_timer: float = ECONOMY_INTERVAL
var _watchdog_timer: float = WATCHDOG_INTERVAL
var _before_reward := {}
var _last_coins: int = 0
var _last_position: Vector3 = Vector3.ZERO
var _position_anchor: Vector3 = Vector3.INF
var _position_player_id: int = 0
var _vault_flagged: bool = false
var _last_hp: float = 100.0
var _last_battery: float = 100.0
var _last_stamina: float = 100.0
## Set by a violation that says the build or the clock was tampered with (a changed data file, a speed hack, a debugger on a release build): the
## leaderboard stops recording runs. An emulator is logged and does not set it: many players run the game on one.
var tampered: bool = false
var _window_ticks: int = 0
var _window_wall: float = 0.0
var _off_windows: int = 0
## TRUTH WAVE P1: один пропущенный тик ватчдога (1с) достаточно наивно
## считался "игрок пропал навсегда" и бросал в меню — а игрок на деле мог
## быть просто посреди обычной смерти/перехода (переродждение узла,
## смена сцены), пока GameManager ещё не успел сам выставить DEAD. Гонка
## воспроизводилась на boot_check_scene.tscn: watchdog форсил MENU раньше,
## чем реальная логика смерти успевала отработать. Требуем несколько
## подряд неудачных тиков, прежде чем считать это настоящей поломкой.
const MISSING_PLAYER_GRACE_TICKS: int = 3
var _missing_player_ticks: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if is_instance_valid(EventBus):
		if EventBus.has_signal("game_started"):
			EventBus.game_started.connect(_capture_snapshot)
		EventBus.district_entered.connect(func(_district: StringName) -> void: _reset_position_anchor())
	SecurityVault.tamper_detected.connect(_on_vault_tamper)
	EventBus.player_died.connect(_reset_position_anchor)
	XpManager.xp_gained.connect(_on_reward)
	EventBus.settings_changed.connect(_on_setting_changed)
	sync_progress()
	_capture_snapshot()
	_window_ticks = Time.get_ticks_usec()
	_window_wall = Time.get_unix_time_from_system()
	call_deferred("_scan_resources")
	call_deferred("_android_checks")

func _process(delta: float) -> void:
	var now := Time.get_ticks_usec()
	var player := GameManager.player
	var running := not _suspended and GameManager.is_playing() and not get_tree().paused and not UIManager.is_hud_blocked() and is_instance_valid(player) and bool(player.get("gameplay_active"))
	if now - _gameplay_last_usec > 1000000 or running != _gameplay_running:
		_reset_position_anchor()
		_window_ticks = now
		_window_wall = Time.get_unix_time_from_system()
		_off_windows = 0
	if not _suspended and not get_tree().paused and GameManager.is_playing():
		_watch_time_scale(true)
	if running and _gameplay_running and _gameplay_last_usec > 0:
		gameplay_clock_usec += clampi(now - _gameplay_last_usec, 0, 50000)
	_gameplay_last_usec = now
	_gameplay_running = running
	if not is_finite(delta):
		return
	var elapsed: float = clampf(delta, 0.0, 0.05)
	if _suspended or get_tree().paused:
		_reset_position_anchor()
		_watch_clocks()
		return
	_check_player_position()
	_economy_timer -= elapsed
	_watchdog_timer -= elapsed
	if _economy_timer <= 0.0:
		_economy_timer = ECONOMY_INTERVAL
		_check_economy()
	if _watchdog_timer <= 0.0:
		_watchdog_timer = WATCHDOG_INTERVAL
		_watchdog()
		if SecurityVault.save_rejected or (not OS.is_debug_build() and not SecurityVault.integrity_ok):
			_on_vault_tamper(&"state")
	_watch_clocks()

func _on_vault_tamper(key: StringName) -> void:
	if not _vault_flagged:
		_vault_flagged = true
		flag("vault", String(key))

func _reset_position_anchor() -> void:
	_position_anchor = Vector3.INF
	_position_player_id = 0

func _check_player_position() -> void:
	if not GameManager.is_playing():
		_reset_position_anchor()
		return
	var player := get_tree().get_first_node_in_group(&"player") as Node3D
	if player == null or player.get_meta(&"inside_well", false) or player.get("gameplay_active") == false:
		_reset_position_anchor()
		return
	var player_id := player.get_instance_id()
	if _position_player_id != player_id:
		_position_anchor = Vector3.INF
		_position_player_id = player_id
	var position := player.global_position
	if not position.is_finite() or absf(position.x) > SaveSystem.MAX_PLAYER_COORD or absf(position.z) > SaveSystem.MAX_PLAYER_COORD:
		flag("position", "invalid world coordinates")
		player.global_position = _position_anchor if _position_anchor.is_finite() else Vector3.ZERO
		return
	if _position_anchor.is_finite() and not OS.is_debug_build():
		var offset := Vector2(position.x - _position_anchor.x, position.z - _position_anchor.z)
		if offset.length_squared() > MAX_TICK_DISPLACEMENT_M * MAX_TICK_DISPLACEMENT_M:
			flag("position", "horizontal tick displacement exceeded the limit")
			player.global_position = _position_anchor
			return
	if position.y < MIN_PLAYER_Y or position.y > MAX_PLAYER_Y:
		flag("position", "vertical bounds", position.y > MAX_PLAYER_Y)
		position.y = clampf(position.y, MIN_PLAYER_Y, MAX_PLAYER_Y)
		player.global_position = position
	_position_anchor = position

## One violation: a line in the encrypted log (scripts/security/security_log.gd) and, unless `taints` is false, the tampered flag.
func flag(kind: String, detail: String, taints: bool = true) -> void:
	_Log.record(kind, detail)
	push_warning("IntegrityGuard: %s (%s)" % [kind, detail])
	if taints:
		tampered = true

static func window_is_off(ticks_sec: float, wall_sec: float) -> bool:
	if not is_finite(ticks_sec) or not is_finite(wall_sec) or ticks_sec <= 0.0:
		return true
	return absf(ticks_sec - wall_sec) > CLOCK_TOLERANCE * ticks_sec

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_suspended = true
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_suspended = false
	else:
		return
	_reset_position_anchor()
	_gameplay_running = false
	_gameplay_last_usec = Time.get_ticks_usec()
	_window_ticks = _gameplay_last_usec
	_window_wall = Time.get_unix_time_from_system()
	_off_windows = 0

func _watch_clocks() -> void:
	if _suspended or get_tree().paused or not GameManager.is_playing():
		_window_ticks = Time.get_ticks_usec()
		_window_wall = Time.get_unix_time_from_system()
		_off_windows = 0
		return
	var ticks_sec: float = float(Time.get_ticks_usec() - _window_ticks) / 1000000.0
	if ticks_sec < CLOCK_WINDOW_SEC:
		return
	var wall_sec: float = Time.get_unix_time_from_system() - _window_wall
	_off_windows = _off_windows + 1 if window_is_off(ticks_sec, wall_sec) else 0
	_window_ticks = Time.get_ticks_usec()
	_window_wall = Time.get_unix_time_from_system()
	if _off_windows >= CLOCK_OFF_WINDOWS:
		_off_windows = 0
		flag("speed", "monotonic %.1f s against wall %.1f s" % [ticks_sec, wall_sec])

func _scan_resources() -> void:
	var bad: Array[String] = _Scan.mismatches()
	if not bad.is_empty():
		flag("resources", ", ".join(PackedStringArray(bad.slice(0, 5))))

static func looks_like_emulator(model: String) -> bool:
	var lower := model.to_lower()
	for mark: String in EMULATOR_MARKS:
		if lower.contains(mark):
			return true
	return false

## Android only (the Java wrapper is not in other builds): an emulator is logged; a debugger attached to a release build is a tamper and ends the run.
func _android_checks() -> void:
	if OS.get_name() != "Android":
		return
	if looks_like_emulator(OS.get_model_name()):
		flag("emulator", "virtual device", false)
	if OS.is_debug_build() or not Engine.has_singleton("JavaClassWrapper"):
		return
	var wrapper := Engine.get_singleton("JavaClassWrapper")
	if not is_instance_valid(wrapper) or not wrapper.has_method("wrap"):
		return
	var debug: Object = wrapper.call("wrap", "android.os.Debug")
	if debug != null and bool(debug.call("isDebuggerConnected")):
		flag("debugger", "a debugger is attached")
		if not OS.is_debug_build():
			get_tree().quit()

func _capture_snapshot() -> void:
	if is_instance_valid(CoinWallet):
		_last_coins = clampi(CoinWallet.get_coins(), 0, MAX_COINS)
	var player := get_tree().get_first_node_in_group("player")
	if not is_instance_valid(player):
		return
	_last_position = player.global_position
	_last_hp = _read_float(player, "hp", _last_hp)
	_last_battery = _read_float(player, "battery", _last_battery)
	_last_stamina = _read_float(player, "stamina", _last_stamina)

func _expected_xp() -> Dictionary:
	var expected := {}
	for key: String in XpManager.save_data():
		expected[key] = int(SecurityVault.get_guarded_float(StringName("runtime_xp_" + key)))
	return expected


# xp_gained fires after addition but before the level-up loop. Verify the
# starting balance here so a real pickup cannot legitimize an edited balance.
func _on_reward(amount: int) -> void:
	var expected := _expected_xp()
	var initial := XpManager.save_data()
	initial.current_xp -= amount
	var fresh := {"level": 1, "current_xp": 0, "xp_to_next": XpManager.base_xp_per_level, "total_skill_points": 0}
	var simulation := OS.is_debug_build() and (initial == fresh or initial == _before_reward)
	if initial != expected and not simulation:
		XpManager.load_data(expected)
		XpManager._current_xp += amount
		flag("economy", "XP before reward")
	_before_reward = expected


func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == "xp":
		_store_progress()


func sync_progress() -> void:
	_before_reward.clear()
	_store_progress()


func _store_progress() -> void:
	var snapshot := XpManager.save_data()
	for key: String in snapshot:
		# The late-level XP curve exceeds the wallet integer cap.
		SecurityVault.set_guarded_float(StringName("runtime_xp_" + key), float(snapshot[key]))


func check_progress() -> void:
	var reserve := clampi(ProgressTracker.ammo, 0, ProgressTracker.MAX_AMMO_RESERVE)
	if reserve != ProgressTracker.ammo:
		ProgressTracker.ammo = reserve
		flag("ammo", "reserve outside bounds")
	var points := SecurityVault.get_guarded_int(&"skill_points")
	if SkillTreeManager.get_skill_points() != points:
		SkillTreeManager._skill_points = points
		flag("economy", "skill point mismatch")
	var current := XpManager.save_data()
	var expected := _expected_xp()
	if current == expected:
		return
	# A temporary reward simulation can restore its exact pre-award snapshot.
	if OS.is_debug_build() and current == _before_reward and int(current.level) < int(expected.level):
		sync_progress()
		return
	XpManager.load_data(expected)
	sync_progress()
	flag("economy", "XP mismatch")


func _check_economy() -> void:
	check_progress()
	if not is_instance_valid(CoinWallet):
		return
	var current: int = CoinWallet.guarded_balance()
	if is_instance_valid(NewGamePlus) and NewGamePlus.enforce_bounds():
		flag("ngplus", "the level or the modifiers were over what a run earns")
	if current != _last_coins:
		_last_coins = current

func _watchdog() -> void:
	_watch_time_scale()
	if not is_instance_valid(GameManager):
		return
	if not GameManager.is_playing():
		_missing_player_ticks = 0
		return
	var player := get_tree().get_first_node_in_group("player")
	if not is_instance_valid(player):
		_missing_player_ticks += 1
		if _missing_player_ticks < MISSING_PLAYER_GRACE_TICKS:
			return
		# GameManager уже мог легитимно уйти из PLAYING (смерть/пауза/т.д.)
		# в течение периода ожидания — тогда это не поломка, а обычный переход.
		if not GameManager.is_playing():
			_missing_player_ticks = 0
			return
		push_warning("IntegrityGuard: player missing")
		if GameManager.has_method("_change_state"):
			GameManager._change_state(GameManager.GameState.MENU)
		return
	_missing_player_ticks = 0
	if not player.global_position.is_finite() or player.global_position.y <= MIN_PLAYER_Y:
		player.global_position = _last_position
		push_warning("IntegrityGuard: player position restored")
	else:
		_last_position = player.global_position
	var manager := player.get_node_or_null("WeaponManager") as WeaponManager
	if manager != null:
		var weapon := manager.get_current_weapon()
		if is_instance_valid(weapon) and (weapon.current_ammo < 0 or weapon.current_ammo > weapon.max_ammo):
			weapon.current_ammo = clampi(weapon.current_ammo, 0, maxi(0, weapon.max_ammo))
			flag("ammo", "magazine outside bounds")
	_validate_float(GameplayDirector, "warmth", 0.0, 100.0, 0.0)
	var stats: Object = player.get("stats")
	_validate_float(player, "hp", 0.0, _read_float(stats, "max_hp", 1000.0) if stats != null else 1000.0, _last_hp)
	_validate_float(player, "battery", 0.0, _read_float(player, "battery_max", 1000.0), _last_battery)
	_validate_float(player, "stamina", 0.0, _read_float(stats, "stamina_max", 1000.0) if stats != null else 1000.0, _last_stamina)
	_capture_snapshot()

static func time_scale_is_invalid(scale: float) -> bool:
	return not is_finite(scale) or scale <= 0.0 or scale > MAX_TIME_SCALE


func _watch_time_scale(enforce: bool = not OS.is_debug_build()) -> void:
	if enforce and time_scale_is_invalid(Engine.time_scale):
		flag("speed", "time scale %.2f" % Engine.time_scale)
		Engine.time_scale = 1.0

func _read_float(target: Object, property_name: String, fallback: float) -> float:
	var value: Variant = target.get(property_name)
	if value == null or not is_finite(float(value)):
		return fallback
	return float(value)

func _validate_float(target: Object, property_name: String, minimum: float, maximum: float, fallback: float) -> void:
	var value: Variant = target.get(property_name)
	if value == null:
		return
	var number: float = float(value)
	if not is_finite(number):
		flag("vitals", property_name + " nonfinite")
		target.set(property_name, clampf(fallback, minimum, maximum))
		return
	if number > maximum * VITALS_SLACK:
		flag("vitals", "%s %.0f over its maximum %.0f" % [property_name, number, maximum])
	target.set(property_name, clampf(number, minimum, maximum))
