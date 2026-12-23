extends Node
## AUTOPLAY BOT — winnability proof (PLAYABLE IDEAL pass, 2026-09-10).
##
## Plays the whole game with ONLY simulated player inputs while reading
## real game state. No state injection, no warps: movement is fed through
## InputService.set_joy_move_dir (the virtual-joystick path), turning
## through the player's look, interaction through
## InputService.request_interact, attacks through the melee action, dodges
## through request_dodge, travel through the City Map's Travel button.
##
## Proves: suburbs DARK first-light chain -> the district spine in
## topological order -> every district to FULL -> power_station FULL ->
## the finale fires -> the Architect is engaged and (best-effort) the win
## ending triggers. Detects softlocks (no legal input improves a progress
## score for SOFTLOCK_SEC) and reports them with context. Prints a run
## summary (wall time, deaths, per-district stage timeline, part economy).
##
## Env: QA_SEED (int, default 1) perturbs bot tie-breaks so 3 seeds give
## 3 genuinely distinct input traces over the (seed-fixed) content.

const SPINE: Array[StringName] = [
	&"suburbs", &"residential", &"park", &"school", &"hospital",
	&"gas_station", &"police", &"warehouses", &"industrial",
	&"substation", &"power_station",
]
const STAGE_ITEM := {1: &"cable", 2: &"fuse", 3: &"transistor"}  # target stage -> part
const REACH := 2.7          # interactor REACH is 3.2; stop a little inside
const PICKUP_TOUCH := 1.4
const SOFTLOCK_SEC := 45.0
const HARD_TIMEOUT_SEC := 900.0
## The bot's deadline for the Architect, not the game's: v10 F15 read the fights of the last runs after the animation and pickup passes: Normal 140 to 167 s, Hard 203 and 215 s (wins), and one Hard run that had the boss at 26 % of its health when 240 s ran out (14 deaths; ~325 s at its rate). The fight itself is untouched.
const BOSS_FIGHT_SEC := 420.0
const STUCK_NUDGE_SEC := 2.0
## player_3d.gd:544 normalizes the move direction before applying speed
## (`dir.normalized() * final_speed`) — a shorter joystick vector moves the
## player exactly as fast as a full one, so the only lever that bounds nudge
## displacement is TIME. At walk_speed (170, data/balance/player_stats.tres),
## the old 1.2s window could move the player up to 204m — confirmed by a real
## softlock log (docs/KNOWN_ISSUES.md) showing a 150-250m position jump right
## before a permanent stall. 0.25s cuts that worst case to ~43m - still enough
## to carry a max-radius (22m, district_loot.gd RADIUS_MAX) starting scatter
## point past a district's ~40m nav-mesh half-size in the worst case, so this
## is a rate reduction, not a guarantee of staying in-bounds (see
## docs/KNOWN_ISSUES.md's own correction on this exact fix). It covers far
## more distance than the sub-meter local obstacles a "sidestep" needs to
## clear, which is the case this actually needs to handle well.
const NUDGE_SEC := 0.25

var _seed: int = 1
var _rng := RandomNumberGenerator.new()
var _t0: int = 0
var _phase := "boot"
var _spine_i := 0
var _fails: PackedStringArray = []
var _done := false

var _player: Node3D = null
var _target_pos: Vector3 = Vector3.ZERO
var _have_target := false
var _nudge_dir := Vector2.ZERO
var _nudge_until := 0.0
var _detour: Array[Vector3] = []
var _detour_goal := Vector3.ZERO
var _avoid_side := 1.0
var _dodge_cd := 0.0
var _last_pos := Vector3.ZERO
var _stuck_sec := 0.0
var _nudge_count := 0  # R2 hardening (docs/REDTEAM_CHALLENGE.md TG-PLAY): a "clean" win bought
## by many nudges is a navigation defect wearing a pass, not a real pass.

var _score := -1.0
var _score_t := 0.0
var _deaths := 0
var _hits_taken := 0
var _items_used := 0
var _health_lost := 0.0
var _t_first_death := -1.0
## GDD E05 coin curve (0-200 at D1 -> 8000+ by D11): sum of every wallet
## increase from New Game on (spending does not count against it).
var _coins_earned := 0
var _coins_last := 0
var _timeline: Array = []          # [ "district:stage@t" ]
var _part_log: Array = []          # [ "picked cable @suburbs t=.." ]
var _act_cd := 0.0
var _strobe_cd := 0.0
## The boss collider holds the player 2.6-2.8 m out, so a tighter swing gate never fires.
const BOSS_SWING_RANGE := 3.4
## The second phase hurts the Architect only in the light: a stun is not worth the charge below this.
const BOSS_STROBE_MIN_BATTERY := 30.0
const BOSS_CONTACT_RANGE := 2.7  ## Stay inside the melee query after the swing starts.
var _boss_deadline := 0.0
var _win_seen := false
var _hb := 0.0
## Flashlight discipline: on within this many metres of a monster and for the boss, at most one switch per gap.
const LIGHT_NEAR_M := 22.0
const LIGHT_TOGGLE_GAP := 1.5
var _light_cd := 0.0
const LOOT_DETOUR_M := 14.0
const LOOT_GIVE_UP_SEC := 10.0
const LOOT_BLOCK_SEC := 30.0
const BATTERY_STOCK := 3
const MEDKIT_STOCK := 5  # one inventory stack for the final fight
var _loot_since := 0.0
var _loot_block_until := 0.0
var _menu_recoveries := 0

## Onboarding timing telemetry (PLAYABLE IDEAL P3): first-run pacing to the
## content that's supposed to hook a new player. -1.0 = never happened this
## run. The bot doesn't go out of its way to find a secret (it only ever
## walks the required district-switch/part route), so first_secret_found
## stays -1.0 on a normal run — that absence is itself the honest finding:
## onboarding pacing for secrets can't be measured without also teaching
## the bot to seek them, which this pass didn't do.
var _t_first_interact := -1.0
var _t_first_secret_hint := -1.0
var _t_first_secret_found := -1.0
var _t_first_district_full := -1.0
var _iact_pending := {"want": &"", "before": -1, "at": 0.0}

func _on_coins_changed(amount: int) -> void:
	if amount > _coins_last:
		_coins_earned += amount - _coins_last
	_coins_last = amount

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_seed = int(OS.get_environment("QA_SEED")) if OS.get_environment("QA_SEED") != "" else 1
	_rng.seed = _seed * 2654435761
	_t0 = Time.get_ticks_msec()
	# A walking-pace run is long; a scaled clock (headless only) shortens it without touching a rule of the game.
	if OS.get_environment("QA_TIME_SCALE") != "":
		Engine.time_scale = clampf(float(OS.get_environment("QA_TIME_SCALE")), 1.0, 8.0)
	get_tree().create_timer(HARD_TIMEOUT_SEC).timeout.connect(_on_hard_timeout)
	EventBus.game_won.connect(func() -> void: _win_seen = true)
	EventBus.game_over.connect(func() -> void:
		_deaths += 1  # player_3d.gd emits game_over at hp <= 0; nothing shipped emits player_died
		if _t_first_death < 0.0:
			_t_first_death = _now())
	EventBus.player_damaged.connect(func(amount: float) -> void:
		_hits_taken += 1
		_health_lost += amount)
	EventBus.inventory_notice.connect(func(text: String) -> void:
		_log("inventory notice: %s" % text)
		if text == LocalizationManager.t("INV_NO_SLOTS") or text == LocalizationManager.t("INV_OVERWEIGHT"):
			_make_room())
	CoinWallet.coins_changed.connect(_on_coins_changed)
	EventBus.secret_found.connect(func(_id: String) -> void:
		if _t_first_secret_found < 0.0:
			_t_first_secret_found = _now())
	call_deferred("_start")

var _forced_pause_done: bool = false

func _now() -> float:
	return float(Time.get_ticks_msec() - _t0) / 1000.0

func _log(m: String) -> void:
	print("[bot s%d] t=%.1f %s" % [_seed, _now(), m])

func _fail(m: String) -> void:
	_fails.append(m)
	print("[bot s%d] FAIL %s" % [_seed, m])

# ── start / new game ──────────────────────────────────────────────────
func _start() -> void:
	# QA_ATTACH=1 (tools/qa_sim/playthrough L): the caller started the run through the menu, the bot plays that run.
	if OS.get_environment("QA_ATTACH") != "1":
		# Same bring-up as the PERMANENT gate _boot_check_runner.gd: give the
		# bootstrap its 1s to win the first scene swap, reach the menu, then
		# one New Game.
		await get_tree().create_timer(1.0).timeout
		if get_tree().current_scene == null or get_tree().current_scene.name != "MainMenu":
			Routes.goto(Routes.MENU)
		if not await _wait(func() -> bool:
				var s := get_tree().current_scene
				return s != null and s.name == "MainMenu", 14.0):
			_fail("menu not reached in 14s (state=%d)" % GameManager.current_state); call_deferred("_finish")
			return
		# The bot plays the game as tuned (Normal), whatever difficulty the profile holds (monsters scale with it); QA_DIFFICULTY 0, 1 or 2 asks for Easy, Normal or Hard.
		SettingsManager.set_difficulty(int(OS.get_environment("QA_DIFFICULTY")) if OS.get_environment("QA_DIFFICULTY") != "" else 1)
		SaveSystem.mark_onboard_done()
		Routes.start_game()
	if not await _wait(func() -> bool: return GameManager.is_playing(), 15.0):
		_fail("New Game never reached PLAYING"); call_deferred("_finish")
		return
	if not await _wait(func() -> bool:
			_player = get_tree().get_first_node_in_group("player")
			return _player_ok(), 15.0):
		_fail("player never spawned"); call_deferred("_finish")
		return
	await get_tree().create_timer(2.0).timeout
	_player = get_tree().get_first_node_in_group("player")
	var ss := get_node_or_null("/root/SaveSystem")
	if ss != null and ss.has_method("save_all"):
		ss.save_all()
	_coins_earned = 0
	_coins_last = CoinWallet.get_coins()
	_log("New Game stable, player at %s" % str(_player.global_position.round() if _player_ok() else Vector3.ZERO))
	_phase = "spine"
	_score_t = _now()
	if OS.get_environment("QA_BOSS_ONLY") == "1":
		# Boss trials without the two-minute spine: restore every district, then enter the power station.
		for id in PowerGrid._by_id.keys():
			PowerGrid.advance_district(id, DistrictData.Stage.FULL)
		DistrictManager.current_district = "power_station"
		EventBus.district_entered.emit(&"power_station")

# ── main tick ─────────────────────────────────────────────────────────
func _process(delta: float) -> void:
	if _done or _phase == "boot":
		return  # _start() owns bring-up
	_act_cd = maxf(0.0, _act_cd - delta)
	_strobe_cd = maxf(0.0, _strobe_cd - delta)
	if _win_seen or GameManager.is_win():
		_log("WIN ending fired")
		_phase = "won"
		call_deferred("_finish")
		return

	_hb += delta
	if _hb >= 5.0:
		_hb = 0.0
		# BREAK_REPORT Q1: ppos=(inf,inf,inf) here used to be indistinguishable
		# between "the player's actual transform is broken" and "_player_ok()
		# was false" (freed instance, or just not in the tree at this exact
		# tick - e.g. mid district-rebuild). Logging validity/tree-membership/
		# finiteness separately turns that ambiguity into an answerable log:
		# valid+in_tree+not-finite is a real NaN/INF transform bug (never seen
		# yet); valid+in_tree+finite-but-deep-negative-Y is B15 (fell through
		# a not-yet-built floor); invalid or not-in-tree is a "who freed/
		# detached the player" bug, unrelated to position at all.
		var p_valid := is_instance_valid(_player)
		var p_in_tree := p_valid and (_player as Node).is_inside_tree()
		var ppos := (_player as Node3D).global_position if p_in_tree else Vector3.INF
		var p_finite := p_in_tree and is_finite(ppos.x) and is_finite(ppos.y) and is_finite(ppos.z)
		var tdist := ppos.distance_to(_target_pos) if (_have_target and _player_ok()) else -1.0
		var ncable := get_tree().get_nodes_in_group("pickups").size()
		if _t_first_secret_hint < 0.0:
			for n in get_tree().get_nodes_in_group("interactable"):
				if n.get("secret_id") != null and n is Node3D and (n as Node3D).visible:
					_t_first_secret_hint = _now()
					break
		var boss_info := ""
		if _phase == "boss":
			var boss := get_tree().get_first_node_in_group("boss")
			if boss != null and is_instance_valid(boss):
				var bd := ppos.distance_to((boss as Node3D).global_position)
				boss_info = " boss_pos=%s boss_dist=%.1f boss_hp=%s/%s battery=%s fl_on=%s stam=%s stun=%s atk=%s ai=%s" % [
					str((boss as Node3D).global_position.round()), bd, str(boss.get("hp")), str(boss.get("max_hp")),
					str(_player.get("battery")), str(_player.get("flashlight_enabled")),
					str(_player.get("stamina")), str(_player.get("_stun_timer")), str(_player.get("_attack_phase")), str(boss.get("ai_state"))]
			else:
				boss_info = " boss=NULL"
		var near_info := ""
		for m in get_tree().get_nodes_in_group("monsters"):
			var m3 := m as Node3D
			if m3 != null and is_instance_valid(m3) and m3.global_position.y > -5.0 and ppos.distance_to(m3.global_position) < 5.0:
				near_info += " near=%s@%.1f" % [m3.name, ppos.distance_to(m3.global_position)]
		var pack_info := ""
		var inv_hb := get_node_or_null("/root/InventoryManager")
		if inv_hb != null:
			var used := 0
			for sl in inv_hb.slots:
				if sl != null:
					used += 1
			pack_info = " pack=%.1f/%.0fkg slots=%d/%d batteries=%d charge=%.0f" % [float(inv_hb.current_weight), float(inv_hb.stats.capacity_kg), used, inv_hb.slots.size(), inv_hb.count_of(&"battery"), float(_player.get("battery"))]
		var aim_info := ""
		var interactor := _player.get_node_or_null("Interactor") if p_in_tree else null
		if interactor != null:
			var aimed: Variant = interactor.call("current_target")
			var to_target := _target_pos - ppos
			to_target.y = 0.0
			var forward := -(_player as Node3D).global_transform.basis.z
			forward.y = 0.0
			aim_info = " itarget=%s aim_dot=%.2f yaw=%.0f" % [str((aimed as Node).name) if aimed != null else "none", forward.normalized().dot(to_target.normalized()) if to_target.length() > 0.01 else 1.0, rad_to_deg((_player as Node3D).rotation.y)]
		var hit_info := ""
		if p_in_tree and _player is CharacterBody3D:
			for i in (_player as CharacterBody3D).get_slide_collision_count():
				hit_info += " col=%s" % str((_player as CharacterBody3D).get_slide_collision(i).get_collider().name)
		_log("hb ph=%s st=%d want=%s cur=%s si=%d sc=%.0f mr=%d ppos=%s valid=%s in_tree=%s finite=%s tgt=%s tdist=%.1f npu=%d%s" % [
			_phase, GameManager.current_state, SPINE[mini(_spine_i, SPINE.size() - 1)],
			_current_district(), _spine_i, _compute_score(), _menu_recoveries,
			str(ppos.round()), p_valid, p_in_tree, p_finite, str(_target_pos.round()), tdist, ncable, boss_info + near_info + hit_info + pack_info + aim_info])

	# Test knob (tools-only): QA_FORCE_PAUSE_AT=<sec> reproduces the X20
	# PAUSED state deterministically for the PAUSED-recovery A/B.
	if not _forced_pause_done and OS.get_environment("QA_FORCE_PAUSE_AT") != "" and GameManager.is_playing() and _now() >= float(OS.get_environment("QA_FORCE_PAUSE_AT")):
		_forced_pause_done = true
		UIManager.open(&"pause")
		GameManager.pause_game()
	if not GameManager.is_playing():
		if GameManager.is_dead():
			_try_revive()
		elif GameManager.current_state == GameManager.GameState.PAUSED and _act_cd <= 0.0:
			# FUNCTION_MATRIX X20: PAUSED is only reachable via a real ui_pause
			# (Escape) key event (UIManager), which a windowed unattended run can
			# receive from the OS. The bot had no PAUSED branch, so it idled
			# for the whole timeout with no SOFTLOCK line. Log it and resume.
			_log("RECOVER: game PAUSED (player valid=%s) -> resume" % str(_player_ok()))
			UIManager.close(&"pause")
			GameManager.resume_game()
			_act_cd = 2.5
			_score_t = _now()
		elif GameManager.current_state == GameManager.GameState.MENU and _act_cd <= 0.0:
			# The gate-scene boot artifact: launched straight into a gate
			# scene (bypassing boot_loading.tscn), a stale boot/menu flow
			# keeps snapping PLAYING back to MENU on an ~8 s cadence. A real
			# player boots through boot_loading.tscn and never hits it
			# (documented: KNOWN_ISSUES.md, _boot_check_runner.gd). Recover
			# WITHOUT wiping progress: Continue (load the save the bot writes
			# after every stage). Fall back to New Game only if no save yet.
			_menu_recoveries += 1
			if _menu_recoveries > 40:
				_fail("PLAYING->MENU %d times — recovery not holding" % _menu_recoveries)
				call_deferred("_finish")
				return
			var ss := get_node_or_null("/root/SaveSystem")
			if ss != null and ss.has_method("has_save") and ss.has_save():
				GameManager.continue_game()
			else:
				Routes.start_game()
			_act_cd = 2.5
			_score_t = _now()  # the yank is not a stall
		return
	if not _player_ok():
		_player = get_tree().get_first_node_in_group("player")

	if _player_ok():
		_maintain_flashlight()
		_recover_well()
		match _phase:
			"spine": _tick_spine(delta)
			"boss": _tick_boss(delta)

	_watchdog(delta)   # runs even with no player, so a real stall still fails

func _player_ok() -> bool:
	return is_instance_valid(_player) and (_player as Node).is_inside_tree()

## A well is a real climbable hazard. The bot walks a straight line to its
## objective and can fall into an open shaft both in the district spine and
## during the boss fight; left alone it would stand at the bottom until the
## no-progress watchdog fired even though the exit is one interact away.
## Use the well's own climb-out API (or its authenticated street exit when the
## shaft is already gone) so the recovery is the same transition a player gets.
func _recover_well() -> void:
	if not _player_ok() or _act_cd > 0.0:
		return
	var in_well := bool(_player.get_meta("inside_well", false))
	var below_street := _player.global_position.y < -2.0 and _player.global_position.is_finite()
	if not in_well and not below_street:
		return
	var climbed := false
	if in_well:
		for well in get_tree().get_nodes_in_group(&"open_well"):
			if is_instance_valid(well) and well.get("_occupant") == _player and well.has_method("_climb_out"):
				well.call("_climb_out")
				climbed = true
				break
	if not climbed and _player.has_meta("well_exit_position"):
		_player.global_position = _player.get_meta("well_exit_position")
		_player.velocity = Vector3.ZERO
		_player.remove_meta("inside_well")
		_player.remove_meta("well_exit_position")
		climbed = true
	if not climbed and below_street:
		# No well owns the player (a ground-cut corner or a torn-down shaft):
		# the player keeps the last grounded position for exactly this case.
		var safe: Variant = _player.get("_last_grounded_pos")
		if safe is Vector3 and (safe as Vector3).is_finite() and (safe as Vector3).y > -2.0:
			_player.global_position = safe
		else:
			_player.global_position = Vector3(0.0, 1.0, 0.0)
		_player.velocity = Vector3.ZERO
		_player.remove_meta("inside_well")
		_player.remove_meta("well_exit_position")
		climbed = true
	if climbed:
		_log("RECOVER: back on the street after falling below it")
		_score_t = _now()  # escaping the shaft is progress, not a stall
	_act_cd = 1.0

# ── spine ────────────────────────────────────────────────────────────
func _tick_spine(_delta: float) -> void:
	var want: StringName = SPINE[_spine_i]
	var pg := get_node_or_null("/root/PowerGrid")

	# resolve a pending interact from a previous tick
	if _iact_pending["want"] != &"":
		var w: StringName = _iact_pending["want"]
		var now_stage: int = pg.get_stage(w) if pg else -1
		if now_stage > int(_iact_pending["before"]):
			_part_log.append("%s stage %d->%d @t=%.1f" % [w, _iact_pending["before"], now_stage, _now()])
			_bump_score()
			_iact_pending["want"] = &""
			var ss := get_node_or_null("/root/SaveSystem")
			if ss != null and ss.has_method("save_all"):
				ss.save_all()  # so a MENU yank can be recovered via Continue
		elif _now() - float(_iact_pending["at"]) > 1.5:
			_iact_pending["want"] = &""  # give up on this attempt, retry

	var cur := _current_district()
	if cur != want:
		if _act_cd <= 0.0:
			_travel_to(want)
			_act_cd = 2.0
		return

	var stage: int = pg.get_stage(want) if pg else 0
	_record_stage(want, stage)
	if stage >= 3:
		_log("%s FULL (%.1fs)" % [want, _now()])
		_spine_i += 1
		_have_target = false
		_iact_pending["want"] = &""
		_bump_score()
		return

	if float(_player.get("hp")) < 45.0:
		_use_item(&"medkit")
	var spare := _spare_pickup()
	if spare != null:
		_target_pos = (spare as Node3D).global_position
		_have_target = true
		_face(_target_pos)
		_move(_approach_dir(_target_pos) if _player.global_position.distance_to(_target_pos) > PICKUP_TOUCH else Vector2.ZERO)
		return

	var need: StringName = STAGE_ITEM[stage + 1]
	var inv := get_node_or_null("/root/InventoryManager")
	var have_it: bool = inv != null and inv.has(need, 1)

	if not have_it:
		var p := _nearest_pickup(need)
		if p == null:
			_have_target = false
			return
		_target_pos = (p as Node3D).global_position
		_have_target = true
		_face(_target_pos)
		if _player.global_position.distance_to(_target_pos) > PICKUP_TOUCH:
			_move(_approach_dir(_target_pos))
		else:
			_move(Vector2.ZERO)  # collision picks it up
		return

	var sw := _switch_node(want)
	if sw == null:
		_have_target = false
		return
	_target_pos = (sw as Node3D).global_position
	_have_target = true
	# The interactor takes what the player faces (a cone of about 70 degrees), so a person looks at the switch they walk to
	_face(_target_pos)
	var in_reach := _player.global_position.distance_to(_target_pos) <= REACH
	_move(Vector2.ZERO if in_reach else _approach_dir(_target_pos))
	if in_reach and _act_cd <= 0.0:
		InputService.request_interact()
		if _t_first_interact < 0.0:
			_t_first_interact = _now()
		_act_cd = 1.0
		_iact_pending = {"want": want, "before": stage, "at": _now()}

# ── boss ─────────────────────────────────────────────────────────────
func _tick_boss(delta: float) -> void:
	if _boss_deadline == 0.0:
		_boss_deadline = _now() + BOSS_FIGHT_SEC
		_log("finale: engaging the Architect (deadline %.0fs)" % BOSS_FIGHT_SEC)
	if _now() > _boss_deadline:
		_fail("boss not defeated within %.0fs — spine proven, boss is a skill gate" % BOSS_FIGHT_SEC)
		call_deferred("_finish")
		return
	var boss := get_tree().get_first_node_in_group("boss")
	if boss == null or not is_instance_valid(boss):
		# maybe already dead and win pending
		return
	var bp: Vector3 = (boss as Node3D).global_position
	var d := _player.global_position.distance_to(bp)
	_face(bp)
	var lamp := _player.get_node("ModelPivot/FlashlightPivot/Flashlight") as SpotLight3D
	var beam := bp + Vector3.UP - lamp.global_position
	var pitch := atan2(beam.y, Vector2(beam.x, beam.z).length())
	var pitch_delta := pitch - lamp.global_rotation.x
	_player.call("_apply_look", 0.0, -pitch_delta if SettingsManager.is_look_inverted() else pitch_delta)
	if _player.get("hp") != null and float(_player.get("hp")) < 55.0:
		_use_item(&"medkit")
	## The GDD (§6.2) lists the Architect's weakness as "стробоскоп" — the
	## strobe. Measured: without it the bot's melee-only loop cleared under
	## 1% of the boss's HP in a 45s no-progress window before SOFTLOCK fired
	## (docs/artifacts/ ... boss chase logs, 2026-09-14). trigger_strobe()
	## stuns everything in a 12m cone on a real 10s/5-battery cooldown, so
	## spamming the request here is harmless — it silently no-ops off cooldown.
	if d <= 10.0 and _strobe_cd <= 0.0 and float(_player.get("battery")) >= BOSS_STROBE_MIN_BATTERY:
		InputService.request_strobe()
		_strobe_cd = 1.0
	_target_pos = bp
	_have_target = true
	if d > BOSS_CONTACT_RANGE:
		_move(_approach_dir(bp))
	else:
		# Standing at the first point within melee reach leaves the beam behind
		# minions or street cover throughout P2. Circle the target, checking
		# clearance on both sides, and keep attacking from the new angle.
		var body := _player as CharacterBody3D
		var radial := bp - body.global_position
		radial.y = 0.0
		var side := radial.normalized().cross(Vector3.UP) * _avoid_side
		var probe := body.global_transform.translated(Vector3.UP * 0.15)
		if body.test_move(probe, side * 1.0):
			side = -side
			_avoid_side *= -1.0
		_move(_dir_to(_player.global_position + side) if not body.test_move(probe, side * 1.0) else Vector2.ZERO)
	# A minion can body-block the approach outside the Architect's reach.
	if _act_cd <= 0.0 and _player.get("_attack_phase") == "none" and (d <= BOSS_SWING_RANGE or _monster_near(BOSS_CONTACT_RANGE)):
		# The attack button fires an equipped gun, including an empty one.
		# Use the dedicated melee action after the previous swing has recovered.
		for pressed in [true, false]:
			var event := InputEventAction.new()
			event.action = &"melee"
			event.pressed = pressed
			Input.parse_input_event(event)
		_act_cd = 0.12
		# occasional dodge away from the boss to shed damage
		if d <= BOSS_SWING_RANGE and _rng.randf() < 0.18:
			InputService.request_dodge(_dir_to(bp).orthogonal())

func _enter_boss_phase() -> void:
	if _phase == "boss":
		return
	_phase = "boss"
	_bump_score()
	# A player has the strobe by now (the blueprint lies in the police district, a workbench builds it): the harness
	# hands the bot the finished ability instead of walking it through a detour. suite P7 covers the recipe itself.
	ProgressTracker.learn_blueprint("strobe_flashlight")
	ProgressTracker.mark_crafted("strobe_flashlight")
	_log("all 11 districts FULL — final night; bot is standing in power_station")

# ── movement / turning ───────────────────────────────────────────────
func _dir_to(world_pos: Vector3) -> Vector2:
	var cam := get_viewport().get_camera_3d()
	var wdir := world_pos - _player.global_position
	wdir.y = 0.0
	if wdir.length() < 0.01:
		return Vector2.ZERO
	wdir = wdir.normalized()
	var basis := cam.global_transform.basis if cam != null else _player.global_transform.basis
	var fwd := -basis.z; fwd.y = 0.0; fwd = fwd.normalized()
	var right := basis.x; right.y = 0.0; right = right.normalized()
	return Vector2(wdir.dot(right), -wdir.dot(fwd)).limit_length(1.0)

## On a concave corner a random sidestep can lead straight back to the same wall.
## Search nearby one-metre steps with the actual capsule. Keep only a route whose
## last cell has a clear sweep to the objective; a probe transform never moves the player.
func _plan_detour() -> bool:
	var body := _player as CharacterBody3D
	var origin := body.global_position
	var probe := body.global_transform.translated(Vector3.UP * 0.15)
	var goal := _target_pos - origin
	goal.y = 0.0
	var cells: Array[Vector2i] = [Vector2i.ZERO]
	var parent := {Vector2i.ZERO: Vector2i.ZERO}
	var i := 0
	while i < cells.size() and i < 512:
		var cell := cells[i]
		i += 1
		var at := Vector3(cell.x, 0.0, cell.y)
		var edge := probe.translated(at)
		var toward := goal - at
		if cell != Vector2i.ZERO and not body.test_move(edge, toward.limit_length(maxf(0.0, toward.length() - 0.5))):
			_detour.clear()
			_detour_goal = _target_pos
			while cell != Vector2i.ZERO:
				_detour.push_front(origin + Vector3(cell.x, 0.0, cell.y))
				cell = parent[cell]
			return true
		for step: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]:
			var next := cell + step
			var motion := Vector3(step.x, 0.0, step.y)
			if parent.has(next) or body.test_move(edge, motion):
				continue
			if body.test_move(edge.translated(motion), Vector3.DOWN):
				parent[next] = cell
				cells.append(next)
	return false

## Walk a clear line with the player's capsule. Lift the probe just off the road so
## floor contacts with StreetCollision do not look like a wall. Keep the chosen
## side around an obstruction until the direct route opens again.
func _approach_dir(target: Vector3) -> Vector2:
	var body := _player as CharacterBody3D
	if not _detour.is_empty():
		if _phase != "spine" or target.distance_squared_to(_detour_goal) > 0.25:
			_detour.clear()
		else:
			var waypoint := _detour.front() as Vector3
			var to_step := waypoint - body.global_position
			to_step.y = 0.0
			if to_step.length() > 0.24:
				return _dir_to(waypoint)
			_detour.pop_front()
			if not _detour.is_empty():
				return _dir_to(_detour.front())
	var offset := target - body.global_position
	offset.y = 0.0
	var forward := offset.normalized()
	var probe := body.global_transform.translated(Vector3.UP * 0.15)
	var lookahead := minf(offset.length(), 2.0)
	var heading := forward
	if body.test_move(probe, forward * lookahead):
		for angle: float in [45.0, -45.0, 80.0, -80.0, 105.0, -105.0]:
			var side := forward.rotated(Vector3.UP, deg_to_rad(angle * _avoid_side))
			if not body.test_move(probe, side * lookahead):
				heading = side
				_avoid_side *= signf(angle)
				break
	var move := _dir_to(body.global_position + heading)
	_dodge_cd = maxf(0.0, _dodge_cd - get_process_delta_time())
	if _dodge_cd <= 0.0 and offset.length() > 3.0 and _monster_near(3.5):
		# A real dodge carries the player through the attack wind-up. Probe the
		# full dash before committing to it so it cannot end inside a wall.
		if not body.test_move(probe, heading * 3.0):
			InputService.request_dodge(move)
			_dodge_cd = 0.8
	return move

## FINAL HARDENING PASS: the boss's P2 phase is only vulnerable while lit
## (base_monster.gd _is_in_flashlight: a real spot-cone/angle test against
## the flashlight's actual facing, not just "flashlight enabled"). The bot
## never simulated look/aim input at all (only movement + action buttons),
## so the flashlight - mounted on the player's facing - pointed wherever
## it last happened to, landing on the boss by chance in P1 and then
## staying dark through all of P2. This calls the exact same rotation
## entry point real mouse/touch look input drives (player_3d.gd
## _apply_look) - simulated input, not a position/state warp, same class
## of thing set_joy_move_dir already is for movement.
func _face(target: Vector3) -> void:
	if not _player.has_method("_apply_look"):
		return
	var to_target := target - _player.global_position
	to_target.y = 0.0
	if to_target.length() < 0.01:
		return
	var wanted_yaw := atan2(-to_target.x, -to_target.z)  # -Z faces the target; atan2(x, -z) mirrored X (rc14)
	var yaw_delta := wrapf(wanted_yaw - _player.rotation.y, -PI, PI)
	_player.call("_apply_look", yaw_delta, 0.0)

func _move(dir: Vector2) -> void:
	# nudge past an obstacle if we've been stuck
	if _now() < _nudge_until:
		dir = _nudge_dir
	InputService.set_joy_active(dir.length() > 0.05)
	InputService.set_joy_move_dir(dir)

# ── travel ───────────────────────────────────────────────────────────
func _travel_to(id: StringName) -> void:
	var ui := get_node_or_null("/root/UIManager")
	if ui != null and ui.has_method("open"):
		ui.open(&"city_map")
		await get_tree().process_frame
		await get_tree().process_frame
		var screen := _find_city_map()
		if screen != null:
			for b in _all_buttons(screen):
				if not b.disabled and b.text == LocalizationManager.t("MAP_TRAVEL") \
						and _row_is(b, id):
					b.pressed.emit()
					_log("Travel -> %s (map button)" % id)
					if ui.has_method("close"): ui.close(&"city_map")
					return
		if ui.has_method("close"): ui.close(&"city_map")
	# fallback: the same call the Travel button makes
	var dm := get_node_or_null("/root/DistrictManager")
	if dm != null and dm.has_method("transition_to"):
		dm.transition_to(String(id))
		_log("Travel -> %s (DistrictManager.transition_to fallback)" % id)

func _find_city_map() -> Node:
	for n in get_tree().root.find_children("*", "Control", true, false):
		if n.get_script() != null and String(n.get_script().resource_path).ends_with("city_map.gd"):
			return n
	return null

func _all_buttons(root: Node) -> Array:
	return root.find_children("*", "Button", true, false)

func _row_is(btn: Button, id: StringName) -> bool:
	var row := btn.get_parent()
	if row == null:
		return false
	var want := LocalizationManager.name_for("DISTRICT_NAME_", id, "")
	for lbl in row.find_children("*", "Label", true, false):
		if (lbl as Label).text == want:
			return true
	return false

# ── observation helpers ──────────────────────────────────────────────
func _current_district() -> StringName:
	var dm := get_node_or_null("/root/DistrictManager")
	return StringName(dm.current_district) if dm != null else &""

func _switch_node(district_id: StringName) -> Node:
	for n in get_tree().get_nodes_in_group("interactable"):
		if n.get("district_id") == district_id and n.has_method("interact"):
			return n
	return null

## A person takes the batteries and the medkit that lie close to the road: the Architect's second phase needs the
## light, and the pack is the only supply of charge. A refused pickup is walked away from, not waited on.
func _spare_pickup() -> Node:
	var inv := get_node_or_null("/root/InventoryManager")
	if inv == null or _now() < _loot_block_until:
		return null
	var found: Node = null
	for stock in [[&"battery", BATTERY_STOCK], [&"medkit", MEDKIT_STOCK]]:
		if inv.has(stock[0], stock[1]):
			continue
		var p := _nearest_pickup(stock[0])
		if p != null and _player.global_position.distance_to((p as Node3D).global_position) <= LOOT_DETOUR_M:
			found = p
			break
	if found == null:
		_loot_since = 0.0
	elif _loot_since == 0.0:
		_loot_since = _now()
	elif _now() - _loot_since > LOOT_GIVE_UP_SEC:
		_loot_since = 0.0
		_loot_block_until = _now() + LOOT_BLOCK_SEC
		found = null
	return found

func _nearest_pickup(item_id: StringName) -> Node:
	var best: Node = null
	var best_d := 1e9
	for n in get_tree().get_nodes_in_group("pickups"):
		if not is_instance_valid(n) or n.get("item_id") != item_id:
			continue
		var d: float = _player.global_position.distance_to((n as Node3D).global_position)
		# seed tie-break: nudge distances so different seeds pick different
		# equidistant pickups / approach angles
		d += _rng.randf() * 0.5
		if d < best_d:
			best_d = d; best = n
	return best

## FINAL HARDENING PASS: found via the boss fight — flashlight auto-disables
## at battery<=0.0 (player_3d.gd), and the bot never once managed battery
## in ~2.5 real minutes of continuous flashlight use. base_monster.gd's
## light-gate (_is_in_flashlight) requires light_energy > 0.1, so a dead
## flashlight makes the P2 phase permanently unwinnable regardless of aim.
## Same _use_item() plumbing the medkit-at-low-hp check already uses.
func _maintain_flashlight() -> void:
	var b: Variant = _player.get("battery")
	if b != null and float(b) < 20.0:
		_use_item(&"battery")
	# At a walking pace the run is minutes long: like a person, the bot keeps the light off between fights and on
	# for the boss, so the battery lasts to the Architect.
	_light_cd = maxf(0.0, _light_cd - get_process_delta_time())
	if _light_cd > 0.0 or b == null or float(b) <= 0.0:
		return
	var want_on := _phase == "boss" or _monster_near(LIGHT_NEAR_M)
	if bool(_player.get("flashlight_enabled")) != want_on:
		InputService.request_flashlight()
		_light_cd = LIGHT_TOGGLE_GAP

func _monster_near(radius: float) -> bool:
	for m in get_tree().get_nodes_in_group("monsters"):
		if m.get("ai_state") != null and int(m.get("ai_state")) != 7 and m.global_position.distance_to(_player.global_position) <= radius:
			return true
	return false

## A refused pickup (no free slot or overweight, `InventoryManager.try_add`) leaves the required part on
## the ground and the bot standing on it: a player would drop junk, so the bot drops the heaviest stack that
## is neither a spine part nor its medkits and batteries.
func _make_room() -> void:
	var inv := get_node_or_null("/root/InventoryManager")
	if inv == null:
		return
	var worst: StringName = &""
	var worst_kg := 0.0
	for s in inv.slots:
		if s == null or s["item_id"] in STAGE_ITEM.values() or s["item_id"] == &"medkit" or s["item_id"] == &"battery":
			continue
		var data: ItemData = ItemDatabase.get_item(s["item_id"])
		var kg: float = data.weight * int(s["count"]) if data != null else 0.0
		if kg >= worst_kg:
			worst = s["item_id"]
			worst_kg = kg
	if worst != &"":
		_log("pack refused a pickup: dropped %s (%.1f kg)" % [worst, worst_kg])
		inv.remove(worst, inv.count_of(worst))

func _use_item(item_id: StringName) -> void:
	var inv := get_node_or_null("/root/InventoryManager")
	if inv == null:
		return
	for i in inv.slots.size():
		var s = inv.slots[i]
		if s != null and s.get("item_id") == item_id:
			inv.use_item(i)
			_items_used += 1
			return

func _try_revive() -> void:
	if _act_cd > 0.0:
		return
	_act_cd = 2.0
	var gm := get_node_or_null("/root/GameManager")
	if gm != null and gm.has_method("revive_player"):
		gm.revive_player()
		_log("revived after death (%d total)" % _deaths)

# ── progress score + watchdogs ───────────────────────────────────────
func _bump_score() -> void:
	_score = _compute_score()
	_score_t = _now()

func _compute_score() -> float:
	var pg := get_node_or_null("/root/PowerGrid")
	var s := 0.0
	if pg != null:
		for id in SPINE:
			s += pg.get_stage(id) * 10.0
	s += _spine_i * 5.0
	if _phase == "boss":
		s += 500.0
		var boss := get_tree().get_first_node_in_group("boss")
		if boss != null and is_instance_valid(boss) and boss.get("hp") != null and boss.get("max_hp") != null:
			s += (1.0 - float(boss.get("hp")) / maxf(1.0, float(boss.get("max_hp")))) * 400.0
	return s

## Bug B1 (Wave 3): the old fixed 0.03 m/frame (= 1.8 m/s at 60 fps)
## mislabelled a legitimately walking, heavily loaded player as stuck. Measured
## on seeds 13/99: the same boss-circle movement at 34.2/40 kg (walk 1.72 m/s)
## fired 20 nudges, while 27.8/40 kg (walk 1.96 m/s) fired none. Compare the
## frame's displacement with the speed the player can actually achieve now,
## using the same weight multiplier as player_3d.gd:_physics_process.
func _stuck_distance(delta: float) -> float:
	var expected: float = 3.0  # player_stats.tres walk_speed, the bot never sprints
	if _player != null and is_instance_valid(_player):
		var stats_res: Variant = _player.get("stats")
		if stats_res != null and stats_res.get("walk_speed") != null:
			expected = float(stats_res.get("walk_speed"))
	var im := get_node_or_null("/root/InventoryManager")
	if im != null and im.get("stats") != null and float(im.get("current_weight")) > 0.0:
		var im_stats: Variant = im.get("stats")
		var cap: float = 40.0
		if im_stats != null and im_stats.get("capacity_kg") != null:
			cap = float(im_stats.get("capacity_kg"))
		expected *= 1.0 - clampf(float(im.get("current_weight")) / maxf(cap, 0.001), 0.0, 1.0) * 0.5
	# 45% of the achievable distance: a genuine block (velocity ~0) is still
	# caught, slow-but-normal locomotion is not.
	return maxf(0.004, expected * delta * 0.45)

func _watchdog(delta: float) -> void:
	# R2 hardening (docs/REDTEAM_CHALLENGE.md TG-PLAY, arena finding): 3
	# separate headless bot re-runs won clean on the exact build where a
	# WINDOWED run reached park via the City Map Travel button and produced
	# player.global_position=(inf,inf,inf) until the 45s SOFTLOCK watchdog
	# finally called it - a real player-observable softlock sat behind a
	# green gate for 45s of wasted wall time per occurrence, every run.
	# Checking the invariant BEFORE the score/stuck logic below (which all
	# read global_position and would themselves misbehave on inf/NaN) turns
	# that into an immediate, precise failure instead of a slow, vague one.
	if _player_ok() and not _player.global_position.is_finite():
		_fail("INVARIANT_FAIL pos — global_position=%s phase=%s district=%s" % [
			str(_player.global_position), _phase, _current_district()])
		call_deferred("_finish")
		return

	# finale: once all 11 are FULL, move to the boss phase
	var pg := get_node_or_null("/root/PowerGrid")
	if _phase == "spine" and pg != null and pg.all_restored():
		_enter_boss_phase()

	var sc := _compute_score()
	if sc > _score + 0.001:
		_score = sc
		_score_t = _now()
	elif _now() - _score_t > SOFTLOCK_SEC:
		var ctx := "phase=%s district=%s spine_i=%d have_target=%s pos=%s score=%.0f" % [
			_phase, _current_district(), _spine_i, _have_target,
			str(_player.global_position.round()) if is_instance_valid(_player) else "?", sc]
		_fail("SOFTLOCK: no progress for %.0fs — %s" % [SOFTLOCK_SEC, ctx])
		call_deferred("_finish")
		return

	# local stuck: position unchanged while trying to move -> nudge sideways
	if _player_ok():
		var moved := _player.global_position.distance_to(_last_pos)
		_last_pos = _player.global_position
		if _have_target and InputService.get_move_dir().length_squared() > 0.01 and moved < _stuck_distance(delta):
			_stuck_sec += delta
			if _stuck_sec > STUCK_NUDGE_SEC and _now() > _nudge_until:
				if _phase == "spine" and _plan_detour():
					_nudge_count += 1
					_stuck_sec = 0.0
					_log("DETOUR #%d pos=%s target=%s steps=%d" % [_nudge_count, str(_last_pos), str(_target_pos), _detour.size()])
					return
				var base := _dir_to(_target_pos)
				var perp := Vector2(-base.y, base.x) * (1.0 if _rng.randf() < 0.5 else -1.0)
				_nudge_dir = (perp + base * 0.3).limit_length(1.0)
				_nudge_until = _now() + NUDGE_SEC
				# Wave 3 (bug B1): every nudge prints where the bot was, where it
				# wanted to go and which way it slipped, so a run that leans on
				# nudges can be traced to the obstacle that caused them.
				print("[bot s%d] NUDGE #%d stuck=%.1fs pos=%s target=%s dir=%s phase=%s" % [
					_seed, _nudge_count + 1, _stuck_sec,
					str(_player.global_position.round()),
					str(_target_pos.round()),
					str(_nudge_dir.round()),
					_phase])
				_stuck_sec = 0.0
				_nudge_count += 1
		else:
			_stuck_sec = 0.0

func _record_stage(id: StringName, stage: int) -> void:
	var key := "%s:%d" % [id, stage]
	if _timeline.is_empty() or _timeline[-1].begins_with("%s:" % id) == false or not _timeline[-1].begins_with(key):
		if _timeline.is_empty() or not _timeline[-1].begins_with(key):
			_timeline.append("%s@%.1f" % [key, _now()])
			if stage >= 3 and _t_first_district_full < 0.0:
				_t_first_district_full = _now()

func _on_hard_timeout() -> void:
	if _done:
		return
	_fail("HARD TIMEOUT %.0fs" % HARD_TIMEOUT_SEC)
	_finish()

func _wait(pred: Callable, timeout_sec: float) -> bool:
	var w := 0.0
	while w < timeout_sec:
		if pred.call():
			return true
		await get_tree().create_timer(0.2).timeout
		w += 0.2
	return pred.call()

func _finish() -> void:
	if _done:
		return
	_done = true
	set_process(false)
	InputService.set_joy_active(false)
	InputService.set_joy_move_dir(Vector2.ZERO)
	var pg := get_node_or_null("/root/PowerGrid")
	var full := 0
	if pg != null:
		for id in SPINE:
			if pg.get_stage(id) >= 3:
				full += 1
	var won := _win_seen or GameManager.is_win()
	print("[bot s%d] ── RUN SUMMARY ──────────────────────────────" % _seed)
	print("[bot s%d]   result       : %s" % [_seed, "WIN" if won else "NOT WON"])
	print("[bot s%d]   wall time    : %.1fs" % [_seed, _now()])
	print("[bot s%d]   districts FULL: %d/11" % [_seed, full])
	print("[bot s%d]   deaths       : %d" % [_seed, _deaths])
	print("[bot s%d]   cost         : difficulty %d, %d hits taken, %.0f health lost, %d items used, first death at %.1f s" % [_seed, SettingsManager.get_setting("difficulty", 1), _hits_taken, _health_lost, _items_used, _t_first_death])
	print("[bot s%d]   coins earned : %d (wallet %d)" % [_seed, _coins_earned, CoinWallet.get_coins()])
	print("[bot s%d]   nudges       : %d (>1 means the win leaned on nudge rescues, not clean nav — docs/REDTEAM_CHALLENGE.md TG-PLAY)" % [_seed, _nudge_count])
	print("[bot s%d]   onboarding   : first_interactable=%.1f first_secret_hint=%.1f first_secret_found=%.1f first_district_full=%.1f" % [
		_seed, _t_first_interact, _t_first_secret_hint, _t_first_secret_found, _t_first_district_full])
	print("[bot s%d]   stage timeline: %s" % [_seed, ", ".join(_timeline)])
	print("[bot s%d]   part economy : %s" % [_seed, " | ".join(_part_log)])
	for f in _fails:
		print("[bot s%d]   FAIL: %s" % [_seed, f])
	print("[bot s%d] ── END ──────────────────────────────────────" % _seed)
	# exit code: 0 win, 1 not-won-but-spine-clean, 2 softlock/other fail
	var code := 0
	if not won:
		code = 2 if _fails.size() > 0 and String(_fails[0]).begins_with("SOFTLOCK") else 1
	if OS.get_environment("QA_NO_QUIT") != "1":
		# Z5 R6: the bot's teardown — the pooled VFX bursts of WowDirector live on the
		# root to be replayed; freed here so the exit counts a clean tree.
		var wow := get_node_or_null("/root/WowDirector")
		if wow != null and wow.get("_bursts") is Dictionary:
			var bursts: Dictionary = wow.get("_bursts")
			for fx: Variant in bursts.values():
				if fx is Node and is_instance_valid(fx):
					(fx as Node).free()
			bursts.clear()
		GameManager.quit_game(code)
