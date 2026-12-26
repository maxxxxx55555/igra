extends Node3D
## Run with: godot --headless --path . res://tests/gamefeel/check.tscn
## Each route starts real autoloads and a disposable save profile.

const DISTRICTS := DistrictSceneFactory.DISTRICTS
const Mood := MusicDirector.Mood
const SECRET := preload("res://scripts/world/secret.gd")
const WELL := preload("res://scripts/world/manhole.gd")
var failures := 0
var wins := 0
var doors := 0
var wells := 0
var secrets := 0
var targets := 0
var player: CharacterBody3D
var space: PhysicsDirectSpaceState3D
var runtime: Node
var district: Node3D
var district_id: StringName

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		for route in ["relays", "switches"]:
			if not _run_isolated(route):
				failures += 1
		get_tree().quit(0 if failures == 0 else 1)
		return
	if args.size() != 2 or args[0] not in ["relays", "switches"] or not OS.get_user_data_dir().simplify_path().begins_with(args[1].simplify_path() + "/"):
		printerr("FAIL test profile is not isolated")
		get_tree().quit(1)
		return
	# Each isolated route loads all 11 districts, including cold assets on busy CI hosts.
	get_tree().create_timer(240.0, true, false, true).timeout.connect(_timeout)
	_run.call_deferred(args[0])

func _run_isolated(route: String) -> bool:
	var fixture := DirAccess.create_temp("tls-route")
	if fixture == null:
		return false
	var home := fixture.get_current_dir()
	var key: String = {"Windows": "APPDATA", "macOS": "HOME"}.get(OS.get_name(), "XDG_DATA_HOME")
	var prior := OS.get_environment(key)
	var had_home := OS.has_environment(key)
	OS.set_environment(key, home)
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		scene_file_path, "--", route, home]), output, true)
	if had_home:
		OS.set_environment(key, prior)
	else:
		OS.unset_environment(key)
	var log_text := "\n".join(output).replace("\r\n", "\n")
	print(log_text.strip_edges())
	return code == 0 and "ERROR:" not in log_text and "WARNING:" not in log_text and log_text.split("\n").has("GAMEFEEL %s districts=11 failures=0" % route)

func _timeout() -> void:
	printerr("FAIL route timed out at ", district_id)
	get_tree().quit(1)

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", district_id, " ", label)

func _run(route: String) -> void:
	seed(42173)
	QaLaunchGuard.qa_launch = true
	SaveSystem.mark_onboard_done()
	if route == "relays":
		await _check_audio()
	if not is_instance_valid(self) or not is_inside_tree():
		return
	GameManager._change_state(GameManager.GameState.PLAYING)
	var world := preload("res://scenes/main_3d.tscn").instantiate()
	add_child(world)
	runtime = world.get_node("WorldRuntime")
	for tick in 8:
		await get_tree().physics_frame
		if not is_instance_valid(self) or not self.is_inside_tree() or not is_instance_valid(world) or not world.is_inside_tree():
			return
	player = GameManager.player as CharacterBody3D
	player.set_physics_process(false)
	space = player.get_world_3d().direct_space_state
	_check(DISTRICTS.size() == 11 and DISTRICTS == Wave2GameBridge.DISTRICTS, "route definition")
	EventBus.game_won.connect(func() -> void: wins += 1)
	var finished := 0
	for i in DISTRICTS.size():
		district_id = DISTRICTS[i]
		for tick in 8:
			await get_tree().physics_frame
			if not is_instance_valid(self) or not self.is_inside_tree() or not is_instance_valid(runtime) or not runtime.is_inside_tree() or not is_instance_valid(player) or not player.is_inside_tree():
				return
		district = runtime._district_root
		_check(runtime._current_id == district_id and Wave2Flow.get_district_index() == i, "district arrival")
		if runtime._current_id != district_id:
			break
		# Isolate route geometry from random attacks. A separate sight test
		# below drives the same monster code with a stationary player.
		for enemy in get_tree().get_nodes_in_group("enemies"):
			enemy.set_physics_process(false)
		_check(PowerGrid.get_stage(district_id) == 0 and PowerGrid.is_unlocked(district_id), "stage zero unlocked")
		_check(not Wave2Flow.try_enter_exit_gate(), "gate locked before completion")
		if route == "relays":
			if i == 0:
				_check_controls()
				_check_ambush_teardown()
			_check_doors()
			_check_sight()
			_check_wells()
			await _check_relays(i)
			if not is_instance_valid(self) or not self.is_inside_tree() or not is_instance_valid(district) or not district.is_inside_tree() or not is_instance_valid(player) or not player.is_inside_tree():
				return
		else:
			_check_return()
			_check_switch()
		_check(PowerGrid.get_stage(district_id) == 3 and Wave2Flow.is_gate_unlocked(), "stage three opens gate")
		_check_secrets()
		var gate := district.get_node("Wave2Content/Wave2ExitGate") as Node3D
		if i == DISTRICTS.size() - 1:
			await _check_final_gate(gate)
			if not is_instance_valid(self) or not self.is_inside_tree():
				return
		else:
			player.global_position = gate.global_position + Vector3.UP * 0.94
			for tick in 45:
				await get_tree().physics_frame
				if not is_instance_valid(self) or not self.is_inside_tree() or not is_instance_valid(runtime) or not runtime.is_inside_tree():
					return
				if runtime._current_id != district_id or GameManager.is_win():
					break
			_check(runtime._current_id != district_id and not GameManager.is_win(), "physical exit gate")
		finished += 1
		print("[route] ", district_id, " ", route, " doors=", doors, " wells=", wells, " secrets=", secrets, " targets=", targets)
	_check(PowerGrid.all_restored() and Wave2Flow.get_state() == Wave2Flow.STATE_VICTORY and GameManager.is_win(), "victory")
	_check(Wave2Flow.get_completed_districts().size() == 11, "all districts persisted")
	print("GAMEFEEL %s districts=%d failures=%d" % [route, finished, failures])
	GameManager.quit_game(0 if failures == 0 else 1)

# The playable final gate and real boss death callback, not a synthetic win.
func _check_final_gate(gate: Node3D) -> void:
	var body: BossMonster
	for tick in 210:
		await get_tree().physics_frame
		if not is_instance_valid(self) or not is_inside_tree():
			return
		body = FinaleDirector._boss as BossMonster
		if is_instance_valid(body):
			break
	if not is_inside_tree():
		return
	_check(is_instance_valid(body) and body.get_parent() == district, "Architect in the final district")
	if not is_instance_valid(body) or not is_instance_valid(gate) or not gate.is_inside_tree() or not is_instance_valid(player) or not player.is_inside_tree():
		_check(false, "live boss/gate/player lifetime")
		return
	body.set_physics_process(false)
	var initial := body.hp
	player.global_position = gate.global_position + Vector3.UP * 0.94
	var zone := gate.get_node("GateZone") as Area3D
	for tick in 12:
		await get_tree().physics_frame
		if not is_instance_valid(self) or not self.is_inside_tree():
			return
	if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(zone) or not zone.is_inside_tree() or not is_instance_valid(gate) or not is_instance_valid(body) or not is_instance_valid(player) or not player.is_inside_tree():
		_check(false, "gate overlap actors remain live")
		return
	_check(zone.overlaps_body(player) and Wave2Flow.get_state() == Wave2Flow.STATE_GATE and is_equal_approx(initial, 800.0) and is_equal_approx(body.hp, initial) and GameManager.is_playing() and wins == 0, "physical final gate: live 800 HP, zero wins")
	gate.call(&"interact", player)
	_check(not GameManager.is_win() and wins == 0 and FinaleDirector._boss == body, "manual final gate reuses live Architect")
	# Isolate ending authority from aiming: turn on this target's beam input,
	# but deliver all three hits through production phase/HP/death handling.
	for expected in [BossMonster.Phase.P2, BossMonster.Phase.P3, BossMonster.Phase.P3]:
		body._is_in_flashlight = true
		body.take_damage(100000.0, player.global_position)
		_check(body.phase == expected, "real Architect phase")
	_check(GameManager.is_win() and wins == 1 and body.hp == 0.0, "Architect defeat: exactly one victory")
	FinaleDirector._on_boss_defeated()
	_check(wins == 1 and not Wave2Flow.try_enter_exit_gate(), "victory stays idempotent")
	print("[finale] overlap=", zone.overlaps_body(player), " alive_hp=", initial, " alive_wins=0 dead_hp=", body.hp, " wins=", wins)


func _check_controls() -> void:
	for speed: float in [0.6, 3.0, 4.8]:
		var target := Vector2.RIGHT * speed
		var motion: Vector2 = player._ease_stride(Vector2.ZERO, target, player.ACCEL_SEC * 0.5)
		_check(motion.is_equal_approx(target * 0.5), "analogue acceleration")
		motion = player._ease_stride(target, Vector2.ZERO, player.DECEL_SEC * 0.5)
		_check(motion.is_equal_approx(target * 0.5), "progressive braking")
		motion = player._ease_stride(motion, Vector2.ZERO, player.DECEL_SEC * 0.5)
		_check(motion.is_zero_approx(), "release stops in time")

	var scan := player.get_node("Interactor") as Interactor
	var start := player.global_position
	var aim := scan._aim.transform
	# Isolate the edge of the touch cone from all other pickup prompts.
	player.global_position = Vector3(120, 1, 120)
	scan._aim.global_basis = Basis.IDENTITY
	var battery := DistrictLoot.PICKUP_SCENE.instantiate() as ItemPickup3D
	battery.item_id = &"battery"
	battery.position = player.global_position + Vector3(3.55, 0, -1.15)
	add_child(battery)
	_check(scan._find_best(false) == null and scan._find_best(true) == battery, "touch assist at 3.73 m")
	var prior := InventoryManager.count_of(&"battery")
	scan._invoke(battery)
	scan._invoke(battery)
	_check(InventoryManager.count_of(&"battery") == prior + 1 and scan._find_best(true) == null, "single touch pickup")
	InventoryManager.remove(&"battery", 1)
	player.global_position = start
	scan._aim.transform = aim

func _check_ambush_teardown() -> void:
	var director := ManholeAmbushDirector.new()
	add_child(director)
	var origin := Vector3(180, 0, 180)
	var mob := Node3D.new()
	mob.add_to_group(&"monsters")
	mob.position = origin + Vector3.BACK * 8.0
	add_child(mob)
	mob.set_physics_process(true)
	director._launch_ambush_mob(origin, origin)
	_check(not mob.is_physics_processing(), "ambush takes motion ownership")
	director.free()
	_check(mob.is_physics_processing(), "director teardown releases motion")
	mob.free()

func _check_doors() -> void:
	var rooms: Array = district.get_meta("district_rooms", [])
	var roads: Array = district.get_node("StreetBuilder").road_footprints()
	_check(rooms.size() == int(DistrictArchitect11.blueprint(district_id).enterable_count), "all planned rooms")
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = (player.get_node("CollisionShape3D") as CollisionShape3D).shape
	query.collision_mask = 1
	query.exclude = [player.get_rid()]
	for room: Dictionary in rooms:
		var front := (room.root as Node3D).global_basis.z
		# The right half holds a cover crate. Test the actual walking lane
		# with the complete standing capsule, from the table to the street.
		var aisle := -(room.root as Node3D).global_basis.x * 0.38
		var inside: Vector3 = room.interior_center + Vector3.UP + aisle
		var outside: Vector3 = room.doorway_world + Vector3.UP + front * 2.8 + aisle
		var facing := false
		for road: Rect2 in roads:
			facing = facing or road.has_point(Vector2(outside.x, outside.z))
		_check(facing, "door faces road: %s" % outside)
		query.transform = Transform3D(Basis.IDENTITY, inside)
		query.motion = Vector3.ZERO
		_check(space.intersect_shape(query, 1).is_empty(), "interior aisle: %s" % inside)
		query.motion = outside - inside
		_check(space.cast_motion(query)[0] >= 0.999, "door capsule clearance: %s" % outside)
		query.transform = Transform3D(Basis.IDENTITY, outside)
		query.motion = Vector3.ZERO
		_check(space.intersect_shape(query, 1).is_empty(), "street approach: %s" % outside)
		doors += 1

func _check_sight() -> void:
	var enabled: bool = player.flashlight_enabled
	player.flashlight_enabled = false
	_check(is_equal_approx(player.get_visibility_scale(), 0.5), "light-off visibility")
	var monster := BaseMonster.new()
	monster.position = player.global_position + Vector3.BACK * 1.6
	add_child(monster)
	monster.set_physics_process(false)
	monster.player_ref = player
	monster._detect_ambient(true)
	_check(monster._notice_left > 0.0 and monster._telegraph.last_cue_msec >= 0 and monster.ai_state != BaseMonster.State.CHASE, "sight warning before chase")
	_check(monster._telegraph._active_mat != null, "visible warning")
	_check(not monster.find_children("*", "AudioStreamPlayer3D", true, false).is_empty(), "spatial warning")
	monster._on_player_hiding_changed(true)
	monster._tick_notice(1.0)
	_check(monster.ai_state != BaseMonster.State.CHASE, "hiding cancels detection")
	monster._on_player_hiding_changed(false)
	monster._detect_ambient(true)
	monster._tick_notice(BaseMonster.NOTICE_SEC * 0.8)
	_check(monster.ai_state != BaseMonster.State.CHASE, "warning interval")
	monster._tick_notice(BaseMonster.NOTICE_SEC * 0.3)
	_check(monster.ai_state == BaseMonster.State.CHASE, "sustained sight triggers chase")
	monster.free()
	player.flashlight_enabled = enabled

func _check_wells() -> void:
	var previous := player.global_position
	var count := 0
	for well in district.find_children("*", "Node3D", true, false):
		if not is_instance_valid(well) or well.get_script() != WELL:
			continue
		if not well.open_well:
			well.open_well_permanently()
		wells += 1
		count += 1
		var origin: Vector3 = well.global_position
		player.global_position = origin + Vector3.UP
		well._fall_in(player)
		_check(player.get_meta("inside_well", false) and player.has_meta("well_exit_position"), "shaft entered")
		_check(AudioServer.get_bus_effect_count(AudioServer.get_bus_index("SFX")) == 0, "no global reverb")
		if count == 3:
			# Dismiss the well during occupancy, as happens on district unload.
			well.free()
			_check(AudioManager._zone != &"tunnel", "interrupted climb releases acoustics")
		elif count % 2 == 1:
			well._physics_process(WELL.RESCUE_SECONDS + 0.1)
		else:
			well._request_climb()
		_check(not player.get_meta("inside_well", false) and not player.has_meta("well_exit_position"), "shaft released")
		_check(player.global_position.y > 0.0 and player.global_position.distance_to(origin) >= 2.0, "safe climb")
	_check(count == 4, "four well fixtures")
	player.global_position = previous

# A functional interaction is not enough if the item sits inside a collider.
# Require a grounded, standing pose from which the actual aim scanner selects it.
func _check_approach(target: Node3D, interact := false) -> void:
	var scan := player.get_node("Interactor") as Interactor
	var start := player.global_position
	var original := scan._aim.transform
	var shape := PhysicsShapeQueryParameters3D.new()
	shape.shape = player.get_node("CollisionShape3D").shape
	shape.collision_mask = 1
	shape.exclude = [player.get_rid()]
	var found := false
	for i in 32:
		var angle := TAU * (i % 16) / 16.0
		var at := target.global_position + Vector3(sin(angle), 0, cos(angle)) * (1.2 if i < 16 else 2.4)
		at.y = 0.4
		var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at, at - Vector3.UP, 1, shape.exclude))
		if floor_hit.is_empty():
			continue
		at.y = floor_hit.position.y + 0.87
		shape.transform = Transform3D(Basis.IDENTITY, at)
		if not space.intersect_shape(shape, 1).is_empty():
			continue
		player.global_position = at
		scan._aim.global_basis = Basis.looking_at(target.global_position - at)
		if scan._find_best(true) == target and scan._find_best(false) == target:
			found = true
			if interact:
				target.call("interact", player)
			break
	player.global_position = start
	scan._aim.transform = original
	_check(found, "no free approach to %s at %s" % [target.name, target.global_position])
	targets += 1

func _check_relays(i: int) -> void:
	var content := district.get_node("Wave2Content")
	var sites := Wave2GameBridge.RELAY_OFFSETS.size()
	for n in sites:
		_check_approach(content.get_node("RelayPart_%02d" % (n + 1)))
	for n in Wave2Flow.REQUIRED_PARTS_PER_DISTRICT:
		var slot := (n + i) % sites
		var part := content.get_node("RelayPart_%02d" % (slot + 1)) as Wave2Interactable
		_check(part.can_interact(), "live relay")
		if n == 0:
			var start := player.global_position
			player.global_position = part.global_position + Vector3.RIGHT * 5.0
			part.interact(player)
			player.global_position = start
			_check(part.can_interact() and Wave2Flow.parts_collected() == 0, "distant relay rejected")
		_check_approach(part, true)
		_check(not part.can_interact() and Wave2Flow.parts_collected() == n + 1, "single-use relay")
		_check(PowerGrid.get_stage(district_id) == mini((n + 1) / 2, 2), "relay stage")
		if n == 2 and i == 5:
			_check_reload()
		var until := Time.get_ticks_msec() + Wave2Flow.INTERACT_DEBOUNCE_MSEC + 1
		while Time.get_ticks_msec() < until:
			await get_tree().process_frame
			if not is_instance_valid(self) or not self.is_inside_tree() or not is_instance_valid(content) or not content.is_inside_tree() or not is_instance_valid(player) or not player.is_inside_tree():
				return
	var box := content.get_node("DistrictFusebox") as Wave2Interactable
	_check(box.can_interact(), "fusebox unlocked")
	_check_approach(box, true)

# Walking back over the trigger in the middle of a street already shown is no arrival: the lighting must not be set up again, because
# that holds the picture still while the game goes on. A street not shown yet does get it.
func _check_return() -> void:
	var setup := runtime.get_node("../WorldEnvSetup")
	var trigger := district.get_node_or_null("DistrictTrigger")
	_check(trigger != null, "district trigger")
	if trigger == null:
		return
	setup._rehearsed_street = null
	var before: Tween = setup._blend
	trigger._on_body_entered(player)
	var first: Tween = setup._blend
	_check(first != before, "a new street is lit on arrival")
	setup._rehearsed_street = district
	trigger._on_body_entered(player)
	_check(setup._blend == first, "no second arrival on the same street")
	setup._rehearsed_street = null

func _check_switch() -> void:
	var panel := district.get_node("PowerSwitch")
	_check_approach(panel)
	for target in range(1, 4):
		var item: StringName = panel.REPAIR_COST[target]
		_check(InventoryManager.try_add(item, 1, false), "repair material")
		var stock := InventoryManager.count_of(item)
		_check(panel.can_interact(), "switch available")
		panel.interact(player)
		_check(InventoryManager.count_of(item) == stock - 1 and PowerGrid.get_stage(district_id) == target, "repair stage %d" % target)
	_check(not panel.can_interact(), "switch complete")

func _check_secrets() -> void:
	var count := 0
	for candidate in get_tree().get_nodes_in_group("interactable"):
		if candidate.get_script() != SECRET or not district.is_ancestor_of(candidate):
			continue
		_check_approach(candidate)
		var before := InventoryManager.count_of(candidate.item_id)
		candidate.interact(player)
		_check(candidate._taken and not candidate.can_interact(), "secret claimed once")
		_check(InventoryManager.count_of(candidate.item_id) == before + candidate.amount, "secret award")
		if candidate._taken:
			InventoryManager.remove(candidate.item_id, candidate.amount)
		count += 1
		secrets += 1
	_check(count > 0, "secret fixtures")

func _check_reload() -> void:
	_check(InventoryManager.try_add(&"battery", 1, false), "inventory fixture")
	var stock := InventoryManager.count_of(&"battery")
	var position_before := player.global_position
	var battery_before: float = player.battery
	var hp_before: float = player.hp
	var flow_before := Wave2Flow.to_dict()
	var power_before := PowerGrid.to_dict()
	SaveSystem.save_all()
	InventoryManager.remove(&"battery", 1)
	player.global_position += Vector3.RIGHT
	Wave2Flow.start_district(0)
	_check(SaveSystem.load_all(), "mid-run checkpoint valid")
	var saved_position := SaveSystem.consume_pending_player_pos()
	_check(saved_position.is_equal_approx(position_before), "checkpoint spawn")
	player.global_position = position_before
	SaveSystem.apply_pending_vitals(player)
	_check(is_equal_approx(player.hp, hp_before) and is_equal_approx(player.battery, battery_before), "checkpoint vitals")
	_check(InventoryManager.count_of(&"battery") == stock, "checkpoint inventory")
	_check(Wave2Flow.to_dict() == flow_before and PowerGrid.to_dict() == power_before, "checkpoint relay and grid state")
	_check(StringName(DistrictManager.current_district) == district_id, "checkpoint district")

# The fade assertions run on a manually stepped mixer so the mathematical
# midpoint remains exact. Pump its normal idle collector for any pending bed.
func _settle_audio_request() -> bool:
	for frame in 120:
		if MusicManager._wanted_path.is_empty():
			return true
		await get_tree().process_frame
		if not is_instance_valid(self) or not is_inside_tree():
			return false
		MusicManager._collect_preloads()
	_check(false, "requested recording did not become ready")
	return false


func _check_audio() -> void:
	MusicManager.set_process(false)
	MusicManager._unlock_audio()
	MusicManager.set_mood(Mood.MENU, true, true)
	if not await _settle_audio_request() or not is_instance_valid(self) or not is_inside_tree():
		return
	_check(MusicManager.FADE_TIME >= 1.2 and MusicManager.FADE_TIME <= 2.2, "fade duration")
	var grid := PowerGrid.get_district(&"suburbs")
	var saved_stage := grid.stage
	MusicManager._on_district_entered(&"suburbs")
	_check(MusicManager._preload_keep.has(MusicManager.AMBIENCE_LIT_BY_DISTRICT[&"suburbs"]), "lit bed prefetched before restoration")
	for kind: int in [Mood.AMBIENT, Mood.AMBIENT, Mood.TENSION, Mood.BATTLE, Mood.MENU]:
		var outgoing := MusicManager._active
		var start_gain := outgoing.volume_linear
		var lit_swap := kind == Mood.AMBIENT and MusicManager.mood == Mood.AMBIENT
		if lit_swap:
			grid.stage = DistrictData.Stage.STREETS
			MusicManager._on_district_stage_changed(&"suburbs", grid.stage)
		else:
			MusicManager.set_mood(kind)
		if not await _settle_audio_request() or not is_instance_valid(self) or not is_inside_tree():
			return
		if lit_swap:
			_check(MusicManager._active.stream.resource_path == MusicManager.AMBIENCE_LIT_BY_DISTRICT[&"suburbs"], "lit recording")
		var incoming := MusicManager._active
		var target_gain := db_to_linear(MusicManager._track_db(kind))
		var tween := MusicManager._fade
		if not is_instance_valid(tween):
			_check(false, "recording crossfade missing: %d" % kind)
			return
		tween.custom_step(MusicManager.FADE_TIME * 0.5)
		_check(absf(outgoing.volume_linear / start_gain - sqrt(0.5)) < 0.001, "cosine fade")
		_check(absf(incoming.volume_linear / target_gain - sqrt(0.5)) < 0.001, "sine fade")
		tween.custom_step(MusicManager.FADE_TIME)
		_check(incoming.playing and not outgoing.playing and outgoing.stream == null, "single bed after fade")
		if kind == Mood.AMBIENT and not lit_swap:
			MusicManager._turn_over_bed()
			var rotated := MusicManager._active
			MusicManager._fade.custom_step(MusicManager.FADE_TIME * 0.5)
			_check(rotated != incoming and rotated.playing and incoming.playing, "same recording rotates without a silent gap")
			_check(absf(Vector2(rotated.volume_linear, incoming.volume_linear).length() - target_gain) < 0.001, "constant power on rotation")
			MusicManager._fade.custom_step(MusicManager.FADE_TIME)
	grid.stage = saved_stage
	MusicManager._on_district_stage_changed(&"suburbs", grid.stage)
	MusicManager.set_mood(Mood.AMBIENT)
	if not await _settle_audio_request() or not is_instance_valid(self) or not is_inside_tree():
		return
	MusicManager._fade.custom_step(0.8)
	var former := MusicManager._active
	var before := former.volume_linear
	MusicManager.set_mood(Mood.MENU)
	if not await _settle_audio_request() or not is_instance_valid(self) or not is_inside_tree():
		return
	_check(is_equal_approx(former.volume_linear, before), "reversal continuity")
	MusicManager._fade.custom_step(2.1)
	_check(not former.playing, "reversal retired")
	_check(UISFX.GESTURE_DEBOUNCE_MS == 45, "gesture window")
	var voices := UISFX.get_child_count()
	UISFX.click()
	UISFX.menu_click()
	UISFX.hover()
	_check(UISFX.get_child_count() - voices == 2, "one click and one distinct hover")
	if not is_inside_tree() or not is_instance_valid(AudioManager) or not AudioManager.is_inside_tree():
		_check(false, "audio manager still live after deck changes")
		return
	var ducker := AudioManager.get_node("Ducker")
	ducker.duck(-6.0, 1.0)
	ducker.duck(-4.0, 1.0)
	ducker._tween.custom_step(0.2)
	_check(is_equal_approx(ducker._db, -6.0), "strongest concurrent duck")
	ducker._tween.custom_step(2.0)
	_check(is_zero_approx(ducker._db), "duck recovery")
	UISFX.play_craft("sfx_district_restored_sting.ogg", &"UI", -8.0)
	await get_tree().create_timer(0.10, true, false, true).timeout
	if not is_instance_valid(self) or not is_inside_tree():
		return
	UISFX.play_craft("sfx_district_restored_sting.ogg", &"UI", -8.0)
	var stings := 0
	for voice in UISFX.get_children():
		if is_instance_valid(voice) and voice is AudioStreamPlayer and voice.playing and voice.stream == preload("res://assets/audio/craft/sfx_district_restored_sting.ogg"):
			stings += 1
			voice.stop()
			voice.queue_free()
	_check(stings == 1, "one restoration sting beyond the click debounce")
	MusicManager.set_process(true)
