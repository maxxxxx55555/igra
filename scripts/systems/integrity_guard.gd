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
## The longest gap one frame may add to the play clock. A phone at 8 fps is timed in full, a hitch costs at most this second (the world simulates
## four physics steps in it), and a paused or suspended app adds nothing.
const MAX_FRAME_USEC: int = 1000000

## Unscaled monotonic active time is independent of Engine.time_scale and frame delta.
var gameplay_clock_usec: int = 0
var _gameplay_last_usec: int = 0
var _gameplay_running: bool = false
var _suspended: bool = false

var _economy_timer: float = ECONOMY_INTERVAL
var _watchdog_timer: float = WATCHDOG_INTERVAL
var _before_reward := {}
var awarding_xp := false
var _last_coins: int = 0
var _last_position: Vector3 = Vector3.INF
var _pending_district: StringName = &""
var _vitals_sample_usec := 0
var _vitals_player_id := 0
var _announced_hp := -1.0
var _announced_battery := -1.0
var _position_anchor: Vector3 = Vector3.INF
var _position_player_id: int = 0
var _last_grounded_anchor: Vector3 = Vector3.INF
var _vault_flagged: bool = false
## The run the current player body was made for: a loaded slot changes the run a moment before the scene is rebuilt.
var _body_id: int = 0
var _body_run: String = ""
var _last_hp: float = 100.0
var _last_battery: float = 100.0
var _last_stamina: float = 100.0
## Set by a violation that says the build or the clock was tampered with (a changed data file, a speed hack, a debugger on a release build): the
## leaderboard stops recording runs. An emulator is logged and does not set it: many players run the game on one.
## Once set it stays for the session: only a debug build, whose tests raise it on purpose, may lower it. The guarded copy outlives an edit of the plain one.
var tampered: bool = false:
	get:
		return tampered or SecurityVault.get_guarded_int(&"runtime_tampered") > 0
	set(value):
		if not value and not OS.is_debug_build():
			return
		tampered = value
		SecurityVault.set_guarded_int(&"runtime_tampered", int(value))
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
		EventBus.district_entered.connect(_on_district_entered)
		EventBus.game_loaded.connect(_reset_position_anchor)
		EventBus.player_health_changed.connect(_on_announced_hp)
		EventBus.player_battery_changed.connect(_on_announced_battery)
	CoinWallet.coins_changed.connect(_on_wallet_committed)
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
	if is_instance_valid(player) and player.get_instance_id() != _body_id:
		_body_id = player.get_instance_id()
		_body_run = SaveSystem.get_run_id()
	var frame_usec := now - _gameplay_last_usec
	# Exclude the first foreground frame and real stalls. A synthetic delta
	# cannot advance the monotonic medal clock.
	if running and _gameplay_running and frame_usec >= 0 and frame_usec <= MAX_FRAME_USEC:
		if not is_finite(delta) or delta < 0.0 or delta > 1.0:
			flag("speed", "invalid gameplay delta")
	# The clock window is not restarted here: a timer stepped back, or over a second ahead, would hide its own drift.
	if frame_usec < 0 or frame_usec > MAX_FRAME_USEC or running != _gameplay_running:
		_reset_position_anchor()
	if not _suspended and not get_tree().paused and GameManager.is_playing():
		_watch_time_scale(not (OS.is_debug_build() and QaLaunchGuard.qa_launch))
	if running and _gameplay_running and _gameplay_last_usec > 0:
		gameplay_clock_usec += clampi(frame_usec, 0, MAX_FRAME_USEC)
	_gameplay_last_usec = now
	_gameplay_running = running
	if not is_finite(delta):
		return
	# Slow motion and varying display FPS must not change watchdog frequency.
	var elapsed := float(clampi(frame_usec, 0, 250000)) / 1000000.0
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
	_last_position = Vector3.INF
	_vitals_sample_usec = 0
	_last_grounded_anchor = Vector3.INF
	_vitals_player_id = 0
	_announced_hp = -1.0
	_announced_battery = -1.0


func _on_district_entered(id: StringName) -> void:
	_pending_district = id
	_reset_position_anchor()


func _on_announced_hp(ratio: float) -> void:
	if is_finite(ratio) and ratio >= 0.0 and ratio <= 1.0:
		_announced_hp = ratio


func _on_announced_battery(ratio: float) -> void:
	if is_finite(ratio) and ratio >= 0.0 and ratio <= 1.0:
		_announced_battery = ratio


func _on_wallet_committed(amount: int) -> void:
	if amount == SecurityVault.get_guarded_int(SecurityVault.WALLET_BALANCE_KEY, -1):
		_last_coins = amount


func _check_player_position() -> void:
	if not GameManager.is_playing():
		_reset_position_anchor()
		return
	var player := GameManager.player as Node3D
	if not is_instance_valid(player) or not player.is_inside_tree() or player.is_queued_for_deletion() or Routes.is_changing() or player.get("gameplay_active") == false:
		_reset_position_anchor()
		return
	if _pending_district != &"":
		# district_entered precedes the deferred placement on the next frame.
		var scene := get_tree().current_scene
		var world := scene.get_node_or_null("WorldRuntime") if scene != null else null
		if world != null and world.has_method("has_placed_player"):
			if not world.call("has_placed_player") or world.call("current_district") != _pending_district:
				return
		_pending_district = &""
		_reset_position_anchor()
	var player_id := player.get_instance_id()
	if _position_player_id != player_id:
		_reset_position_anchor()
		_position_player_id = player_id
	var position := player.global_position
	if not position.is_finite() or absf(position.x) > SaveSystem.MAX_PLAYER_COORD or absf(position.z) > SaveSystem.MAX_PLAYER_COORD:
		flag("position", "invalid world coordinates")
		player.global_position = _position_anchor if _position_anchor.is_finite() else Vector3.ZERO
		return
	# A manhole owns the descent and ladder re-entry. Keep world bounds checked
	# even there, but never compare its exit to a pre-shaft horizontal anchor.
	var in_shaft := bool(player.get_meta(&"inside_well", false))
	if in_shaft:
		_position_anchor = Vector3.INF
		_last_grounded_anchor = Vector3.INF
	if not in_shaft and _position_anchor.is_finite() and not (OS.is_debug_build() and QaLaunchGuard.qa_launch):
		var offset := position - _position_anchor
		var returned_to_floor := _last_grounded_anchor.is_finite() and position.distance_squared_to(_last_grounded_anchor) <= 1.0
		if offset.length_squared() > MAX_TICK_DISPLACEMENT_M * MAX_TICK_DISPLACEMENT_M and not returned_to_floor and position.y >= -2.0:
			flag("position", "tick displacement exceeded the limit")
			if player is CharacterBody3D:
				player.velocity = Vector3.ZERO
			player.global_position = _position_anchor
			return
	if position.y < MIN_PLAYER_Y or position.y > MAX_PLAYER_Y:
		flag("position", "vertical bounds", position.y > MAX_PLAYER_Y)
		if _position_anchor.is_finite():
			position = _position_anchor
		else:
			position.y = clampf(position.y, MIN_PLAYER_Y + 1.0, MAX_PLAYER_Y)
		player.global_position = position
	if in_shaft:
		return
	_position_anchor = position
	if player is CharacterBody3D and player.is_on_floor():
		_last_grounded_anchor = position

## One violation: a line in the encrypted log (scripts/security/security_log.gd) and, unless `taints` is false, the tampered flag.
func flag(kind: String, detail: String, taints: bool = true) -> void:
	_Log.record(kind, detail)
	if OS.is_debug_build():
		print_verbose("IntegrityGuard: %s (%s)" % [kind, detail])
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
	if _suspended or get_tree().paused or not _gameplay_running:
		_window_ticks = Time.get_ticks_usec()
		_window_wall = Time.get_unix_time_from_system()
		_off_windows = 0
		return
	var ticks_sec: float = float(Time.get_ticks_usec() - _window_ticks) / 1000000.0
	var wall_sec: float = Time.get_unix_time_from_system() - _window_wall
	# Either clock closes the window, so a timer that is stopped or set back cannot hold it open.
	if maxf(ticks_sec, wall_sec) < CLOCK_WINDOW_SEC:
		return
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

func _capture_snapshot(reset_wallet: bool = true) -> void:
	if reset_wallet and is_instance_valid(CoinWallet):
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
	awarding_xp = true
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
		awarding_xp = false
		_store_progress()


func sync_progress() -> void:
	awarding_xp = false
	_before_reward.clear()
	_store_progress()


func _store_progress() -> void:
	var snapshot := XpManager.save_data()
	for key: String in snapshot:
		# The late-level XP curve exceeds the wallet integer cap.
		SecurityVault.set_guarded_float(StringName("runtime_xp_" + key), float(snapshot[key]))


func check_progress() -> void:
	if not SkillTreeManager.reconcile_ranks():
		flag("economy", "skill state differs from last committed transaction")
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
		# Authenticate an unannounced jump rather than penalizing a legitimate
		# instant Play settlement, district reward or checkpoint restore.
		var confirmed := SecurityVault.confirmed_wallet_balance()
		if confirmed >= 0 and current != confirmed:
			SecurityVault.set_guarded_int(SecurityVault.WALLET_BALANCE_KEY, confirmed)
			SecurityVault.set_guarded_int(&"coins", confirmed)
			CoinWallet.apply_saved_balance(confirmed)
			flag("economy", "balance differs from last committed transaction")
		elif confirmed >= 0:
			_last_coins = confirmed

func _watchdog() -> void:
	_watch_time_scale()
	if not is_instance_valid(GameManager):
		return
	# A run is PLAYING from the press of Play, one loading screen before its player exists. A slow phone used to be sent back to the menu.
	var scene := get_tree().current_scene
	if not GameManager.is_playing() or (is_instance_valid(scene) and scene.scene_file_path == Routes.LOADING):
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
	if _position_player_id != player.get_instance_id() or _pending_district != &"" or not _gameplay_running:
		return
	if not player.global_position.is_finite() or player.global_position.y <= MIN_PLAYER_Y:
		if _last_position.is_finite():
			player.global_position = _last_position
	else:
		_last_position = player.global_position
	var manager := player.get_node_or_null("WeaponManager") as WeaponManager
	if manager != null:
		var weapon := manager.get_current_weapon()
		var magazine := manager.magazine_size()
		if is_instance_valid(weapon) and magazine > 0 and weapon.max_ammo != magazine:
			weapon.max_ammo = magazine
			flag("ammo", "magazine size changed")
		if is_instance_valid(weapon) and (weapon.current_ammo < 0 or weapon.current_ammo > weapon.max_ammo):
			weapon.current_ammo = clampi(weapon.current_ammo, 0, maxi(0, weapon.max_ammo))
			flag("ammo", "magazine outside bounds")
	_validate_float(GameplayDirector, "warmth", 0.0, 100.0, 0.0)
	var stats: Object = player.get("stats")
	var max_hp := _vital_limit(stats, "max_hp", 100.0 + _skill_gain("max_health"))
	var max_battery := _vital_limit(player, "battery_max", 100.0 * (1.0 + float(FlashlightUpgradeManager.LEVEL_BONUSES.battery.back()) + ProgressTracker.MAX_BATTERY_BONUS) + _skill_gain("battery_capacity"))
	var max_stamina := _vital_limit(stats, "stamina_max", 100.0 + _skill_gain("stamina_boost"))
	_validate_float(player, "hp", 0.0, max_hp, _last_hp)
	_validate_float(player, "battery", 0.0, max_battery, _last_battery)
	_validate_float(player, "stamina", 0.0, max_stamina, _last_stamina)
	var now := Time.get_ticks_usec()
	if _vitals_player_id == player.get_instance_id() and _vitals_sample_usec > 0 \
			and not (OS.is_debug_build() and QaLaunchGuard.qa_launch) and player.is_multiplayer_authority():
		var elapsed := float(now - _vitals_sample_usec) / 1000000.0
		if elapsed > 0.0 and elapsed <= 2.0:
			# Explicit heals, battery pickups and checkpoint restore publish their
			# own normalized values. Stamina's only gradual source is PlayerStats.
			var stamina_rate := maxf(0.0, _read_float(stats, "stamina_regen_per_sec", 14.0))
			_limit_gain(player, "hp", maxf(_last_hp, _announced_hp * max_hp) + 1.0)
			_limit_gain(player, "battery", maxf(_last_battery, _announced_battery * max_battery) + 1.0)
			_limit_gain(player, "stamina", _last_stamina + stamina_rate * (elapsed + 0.1) * MAX_TIME_SCALE + 1.0)
	_vitals_sample_usec = now
	_vitals_player_id = player.get_instance_id()
	_announced_hp = -1.0
	_announced_battery = -1.0
	_capture_snapshot(false)


func _skill_gain(id: String) -> float:
	return float(SkillTreeManager.SKILL_TREES.survival.skills[id].effect_per_level) * SkillTreeManager.get_skill_level(id)


## The maximum lives in plain memory beside its guarded vital: it counts only up to what the skills of the body's own run and the upgrades give.
func _vital_limit(target: Object, property_name: String, earned: float) -> float:
	return clampf(_read_float(target, property_name, 100.0), 1.0, earned if _body_run == SaveSystem.get_run_id() else SaveSystem.MAX_VITAL)


func _limit_gain(player: Object, field: String, allowed: float) -> void:
	if _read_float(player, field, 0.0) > allowed:
		player.set(field, allowed)
		SecurityVault.report_ram_tamper(StringName("unexpected_gain_" + field))


static func time_scale_is_invalid(scale: float) -> bool:
	return not is_finite(scale) or scale <= 0.0 or scale > MAX_TIME_SCALE


func _watch_time_scale(enforce: bool = not OS.is_debug_build()) -> void:
	if enforce and time_scale_is_invalid(Engine.time_scale):
		flag("speed", "time scale %.2f" % Engine.time_scale)
		Engine.time_scale = 1.0

func _read_float(target: Object, property_name: String, fallback: float) -> float:
	if not is_instance_valid(target):
		return fallback
	var value: Variant = target.get(property_name)
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)):
		return fallback
	return float(value)

func _validate_float(target: Object, property_name: String, minimum: float, maximum: float, fallback: float) -> void:
	if not is_instance_valid(target):
		return
	var value: Variant = target.get(property_name)
	if value == null:
		return
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)):
		target.set(property_name, clampf(fallback, minimum, maximum))
		SecurityVault.report_ram_tamper(StringName("nonfinite_" + property_name))
		return
	var number := float(value)
	if number > maximum * VITALS_SLACK:
		target.set(property_name, clampf(fallback, minimum, maximum))
		SecurityVault.report_ram_tamper(StringName("above_max_" + property_name))
	elif number > maximum or number < minimum:
		target.set(property_name, clampf(number, minimum, maximum))
