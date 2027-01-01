extends Node3D
## Run with: godot --headless --path . res://tests/campaign_c44/check.tscn
## One Normal run through the live world: any six of the eight relays, City Map travel, the bypass that leads to Survivor,
## the creatures a player really meets, and the New Game+ and daily rules. It plays in a child process on a disposable profile.

const DISTRICTS := DistrictSceneFactory.DISTRICTS
const BRANCHES := [3, 5]  # School and gas station: nothing further down the grid needs them.
var failures := 0
var checks := 0
var player: CharacterBody3D
var runtime: Node
var bridge: Node
var met := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		get_tree().quit(0 if _run_isolated() else 1)
		return
	if args.size() != 2 or args[0] != "live" or not OS.get_user_data_dir().simplify_path().begins_with(args[1].simplify_path() + "/"):
		printerr("FAIL test profile is not isolated")
		get_tree().quit(1)
		return
	get_tree().create_timer(420.0, true, false, true).timeout.connect(func() -> void:
		printerr("FAIL campaign timed out in ", runtime._current_id if is_instance_valid(runtime) else &"boot")
		get_tree().quit(1))
	_run.call_deferred()


func _run_isolated() -> bool:
	var fixture := DirAccess.create_temp("tls-campaign")
	if fixture == null:
		return false
	var home := fixture.get_current_dir()
	var key: String = {"Windows": "APPDATA", "macOS": "HOME"}.get(OS.get_name(), "XDG_DATA_HOME")
	var prior := OS.get_environment(key)
	var had_home := OS.has_environment(key)
	OS.set_environment(key, home)
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"), scene_file_path, "--", "live", home]), output, true)
	if had_home:
		OS.set_environment(key, prior)
	else:
		OS.unset_environment(key)
	var log_text := "\n".join(output).replace("\r\n", "\n")
	print(log_text.strip_edges())
	return code == 0 and "ERROR:" not in log_text and "WARNING:" not in log_text and "CAMPAIGN_C44 failures=0" in log_text


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", runtime._current_id if is_instance_valid(runtime) else &"-", " ", label)


func _alive() -> bool:
	return is_instance_valid(self) and is_inside_tree() and is_instance_valid(runtime) and runtime.is_inside_tree() and is_instance_valid(player) and player.is_inside_tree()


func _ticks(count: int) -> void:
	for tick in count:
		await get_tree().physics_frame
		if not is_instance_valid(self) or not is_inside_tree():
			return


func _run() -> void:
	seed(44011)
	QaLaunchGuard.qa_launch = true
	SaveSystem.mark_onboard_done()
	_check_progress_rules()
	_check_dailies()
	GameManager._change_state(GameManager.GameState.PLAYING)
	var world := preload("res://scenes/main_3d.tscn").instantiate()
	add_child(world)
	runtime = world.get_node("WorldRuntime")
	bridge = world.get_node("Wave2GameBridge")
	await _ticks(16)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	player = GameManager.player as CharacterBody3D
	player.set_physics_process(false)
	_check(int(SettingsManager.get_setting("difficulty", 1)) == 1, "Normal difficulty")
	_check_codex()
	_check_media()
	await _check_music_rests()
	if not is_instance_valid(self) or not is_inside_tree():
		return
	_check_small_screen_hud()
	await _check_dark_heads()
	if not is_instance_valid(self) or not is_inside_tree():
		return

	# D1: lit by the street switch, then the New Game+ rules on its live lamps and creatures.
	_meet()
	_restore()
	await _check_ng_plus()
	if not _alive():
		return
	await _cross_gate(1)

	# D2: relays 08 and 07 first, a trip back to D1 with two in hand, then any four more.
	_meet()
	var tokens := [7, 6]
	await _collect(tokens)
	if not _alive():
		return
	_check(Wave2Flow.parts_collected() == 2 and PowerGrid.get_stage(&"residential") == 1, "relays 08 and 07 count first")
	await _check_hunted()
	if not _alive():
		return
	await _travel(0)
	if not _alive():
		return
	_check(Wave2Flow.is_gate_unlocked() and PowerGrid.get_stage(&"suburbs") == 3, "D1 keeps its light and its open gate")
	_check(Wave2Flow._part_count(1) == 2, "D2 relays survive the trip")
	await _travel(1)
	if not _alive():
		return
	_check(Wave2Flow.parts_collected() == 2 and Wave2Flow.get_state() == Wave2Flow.STATE_SCAVENGE, "D2 resumes at two relays")
	_check(_relay_nodes().size() == 6, "only the six uncollected relays return (%d)" % _relay_nodes().size())
	await _collect([4, 2, 1, 0])
	await _ticks(3)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	if not is_instance_valid(runtime) or not is_instance_valid(runtime._district_root):
		return
	if not _alive():
		return
	_check(Wave2Flow.get_state() == Wave2Flow.STATE_FUSEBOX and Wave2Flow.parts_collected() == 6, "any six relays arm the fuse box")
	_check(_relay_nodes().is_empty(), "no spare relay keeps a prompt")
	_check(not Wave2Flow.try_collect_relay_part("d1_relay_03"), "a seventh relay is refused")
	_reach(runtime._district_root.get_node("Wave2Content/DistrictFusebox"))
	await _ticks(3)
	if not _alive():
		return
	_check(PowerGrid.get_stage(&"residential") == 3 and Wave2Flow.is_gate_unlocked(), "fuse box restores D2")
	await _cross_gate(2)

	# D3 to D11 without the two optional branches, by gate where the next street has power and by map where it has not.
	for i in range(2, 11):
		if i in BRANCHES:
			continue
		if runtime._current_id != DISTRICTS[i]:
			await _travel(i)
		if not _alive():
			return
		_meet()
		_restore()
		await _ticks(2)
		if not _alive():
			return
		_check(Wave2Flow.is_gate_unlocked(), "%s restored" % DISTRICTS[i])
		if i + 1 < 11 and i + 1 not in BRANCHES:
			await _cross_gate(i + 1)
			if not _alive():
				return
	_check(DistrictManager.count_restored() == 9 and not PowerGrid.all_restored(), "nine lit, two branches dark")
	_check(not Wave2Flow.try_enter_exit_gate() and not Wave2Flow.gate_refusal().is_empty(), "the last gate says what is missing")
	_check(Wave2Flow.get_objective_key_and_args().key == "OBJ_GRID_GAPS", "the objective says what is missing")
	for i: int in BRANCHES:
		_check(not DistrictManager.is_past_no_return(String(DISTRICTS[i])), "a dark branch stays open from D11")
		await _travel(i)
		if not _alive():
			return
		_meet()
	await _travel(10)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	if not is_instance_valid(player):
		return
	if not _alive():
		return
	_check_roster()

	# Five endings off the real grid and journal. Survivor is a real death.
	_check(EndingsManager._choose_current_ending(true) == &"survivor", "Survivor is what a death here means")
	for hit in 60:
		if GameManager.is_dead():
			break
		player._iframes = 0.0
		player._damage_grace_timer = 0.0
		player.take_damage(50.0, player.global_position + Vector3.FORWARD)
		await _ticks(1)
		if not _alive():
			return
	_check(GameManager.is_dead() and EndingsManager._achieved_ending == &"survivor", "death in the lit station ends in Survivor (%s)" % EndingsManager._achieved_ending)
	for i: int in BRANCHES:
		for stage in range(1, 4):
			PowerGrid.advance_district(DISTRICTS[i], stage)
	_check(PowerGrid.all_restored(), "the whole grid is lit")
	_check(EndingsManager._choose_current_ending(true) == &"dark", "Dark")
	_check(EndingsManager._choose_current_ending(false) == &"hope", "Hope")
	ProgressTracker._on_secret_found(&"secret_suburbs_01")
	for list: Array in [DistrictLoot.DOCUMENTS.values()] + DistrictLoot.LORE_DOCS.values():
		for id: Variant in list:
			ProgressTracker.unlock_doc(String(id))
	_check(EndingsManager._choose_current_ending(false) == &"light", "Light (%s)" % EndingsManager._choose_current_ending(false))
	ProgressTracker._on_secret_found(StringName(ProgressTracker.BUNKER_SECRET_ID))
	_check(EndingsManager._choose_current_ending(false) == &"truth", "Truth (%s)" % EndingsManager._choose_current_ending(false))
	_check_spent_run()
	_check_continue_road()
	print("CAMPAIGN_C44 failures=%d checks=%d met=%s" % [failures, checks, met])
	GameManager.quit_game(0 if failures == 0 else 1)


# ── the live route ──────────────────────────────────────────────────────────

## Count the creatures of a dark street and put down every Hound with real damage, as the quest asks.
func _meet() -> void:
	for mob in get_tree().get_nodes_in_group(&"enemies"):
		if not mob is BaseMonster or not runtime._district_root.is_ancestor_of(mob):
			continue
		mob.set_physics_process(false)
		met[mob.monster_id] = int(met.get(mob.monster_id, 0)) + 1
		if mob.monster_id == &"hound":
			mob.take_damage(100000.0, player.global_position)


func _restore() -> void:
	var panel: Node = runtime._district_root.get_node("PowerSwitch")
	for target in range(1, 4):
		var item: StringName = panel.REPAIR_COST[target]
		_check(InventoryManager.try_add(item, 1, false), "repair material")
		panel.interact(player)
	_check(PowerGrid.get_stage(runtime._current_id) == 3, "street switch restores the district")


func _cross_gate(target: int) -> void:
	player.global_position = (runtime._district_root.get_node("Wave2Content/Wave2ExitGate") as Node3D).global_position + Vector3.UP * 0.94
	await _arrive(target, "gate")


## The button a player presses, not the call behind it.
func _travel(target: int) -> void:
	var map: Node = bridge._map
	map.open_full_map(1)
	map._select_district(target)
	await _ticks(2)
	if not _alive():
		return
	var button := map._travel_btn as Button
	_check(button.is_visible_in_tree() and not button.disabled, "Travel is offered to %s" % DISTRICTS[target])
	_check(button.size.x >= 48.0 and button.size.y >= 48.0, "Travel is a full touch target (%s)" % button.size)
	button.pressed.emit()
	_check(not map.is_full_map_open(), "the map closes for the trip (%s)" % map._info_lbl.text)
	await _arrive(target, "map")


func _arrive(target: int, way: String) -> void:
	for tick in 300:
		await _ticks(1)
		if not _alive():
			return
		if runtime._current_id == DISTRICTS[target] and is_instance_valid(runtime._district_root) and runtime._district_root.has_node("Wave2Content/Wave2ExitGate"):
			break
	await _ticks(12)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	for mob in get_tree().get_nodes_in_group(&"enemies"):
		mob.set_physics_process(false)
	_check(runtime._current_id == DISTRICTS[target] and Wave2Flow.get_district_index() == target, "%s leads to %s" % [way, DISTRICTS[target]])


func _relay_nodes() -> Array:
	return runtime._district_root.get_node("Wave2Content").get_children().filter(func(node: Node) -> bool:
		return node is Wave2Interactable and node.kind == &"relay" and not node.is_queued_for_deletion())


func _collect(slots: Array) -> void:
	for slot: int in slots:
		var had := Wave2Flow.parts_collected()
		var part := runtime._district_root.get_node_or_null("Wave2Content/RelayPart_%02d" % (slot + 1)) as Node3D
		_check(part != null, "relay %02d is on the street" % (slot + 1))
		if part == null:
			continue
		_reach(part)
		_check(Wave2Flow.parts_collected() == had + 1, "relay %02d counts" % (slot + 1))
		var until := Time.get_ticks_msec() + Wave2Flow.INTERACT_DEBOUNCE_MSEC + 1
		while Time.get_ticks_msec() < until:
			await get_tree().process_frame
			if not _alive():
				return


## Stand where the player's own scan picks the target, then use it.
func _reach(target: Node3D) -> void:
	var scan := player.get_node("Interactor") as Interactor
	for i in 32:
		var angle := TAU * (i % 16) / 16.0
		player.global_position = target.global_position + Vector3(sin(angle), 0.0, cos(angle)) * (1.2 if i < 16 else 2.4)
		player.global_position.y = 0.95
		scan._aim.global_basis = Basis.looking_at(target.global_position - player.global_position)
		if scan._find_best(true) == target:
			target.call(&"interact", player)
			return
	_check(false, "no way to reach %s" % target.name)


func _check_hunted() -> void:
	var mob: BaseMonster
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if node is BaseMonster and node.ai_state != BaseMonster.State.DEAD:
			mob = node
			break
	_check(mob != null, "a creature to hide from")
	if mob == null:
		return
	var calm := mob.ai_state
	mob.ai_state = BaseMonster.State.CHASE
	bridge._map.open_full_map(1)
	bridge._map._select_district(0)
	bridge._map._travel_btn.pressed.emit()
	_check(bridge._map.is_full_map_open() and bridge._map._info_lbl.text == LocalizationManager.t("MAP_TRAVEL_HUNTED"), "no travel out of a chase")
	mob.ai_state = calm
	bridge._map._select_district(4)
	_check(bridge._map._travel_btn.disabled, "a street without a feeder is not offered")
	bridge._map.close_full_map()
	await _ticks(2)


## One normal walk must hold enough of every creature the kill quests name.
func _check_roster() -> void:
	for quest: Dictionary in QuestManager.quests.values():
		if quest.type == "KILL":
			_check(int(met.get(StringName(quest.target), 0)) >= int(quest.target_count), "%s: met %d of %d" % [quest.id, met.get(StringName(quest.target), 0), quest.target_count])
	_check(QuestManager.quests["q_kill_squad"].done, "the Hound quest closes on this walk")
	_check(met.get(&"tvar", 0) == 2, "one Tvar in each late district")


# ── rules that need no route ────────────────────────────────────────────────

func _xp_of(action: Callable) -> int:
	var paid := [0]
	var count := func(amount: int) -> void: paid[0] += amount
	XpManager.xp_gained.connect(count)
	action.call()
	XpManager.xp_gained.disconnect(count)
	return paid[0]


func _check_progress_rules() -> void:
	var paid := {}
	for id: StringName in [&"shadow", &"crawler", &"rotter", &"hound", &"watcher", &"hunter", &"burner", &"sharpshooter", &"destroyer", &"brute", &"tvar", &"boss", &"starukha"]:
		paid[id] = _xp_of(XpManager._on_enemy_killed.bind(id))
		_check(id == &"shadow" or paid[id] > paid[&"shadow"], "%s pays more XP than a Shadow (%d)" % [id, paid[id]])
	_check(paid[&"tvar"] > paid[&"brute"] and paid[&"brute"] > paid[&"destroyer"] and paid[&"boss"] > paid[&"tvar"], "XP follows danger")
	_check(paid[&"tvar"] < _xp_of(XpManager._on_district_restored.bind(&"suburbs", 3)), "restoring still beats the richest street kill")

	var kill := _xp_of(XpManager._on_enemy_killed.bind(&"hunter"))
	var doc := _xp_of(XpManager._on_document_unlocked.bind("doc"))
	var secret := _xp_of(XpManager._on_secret_found.bind(&"secret"))
	NewGamePlus._active_modifiers = ["keepers_pact"]
	_check(_xp_of(XpManager._on_enemy_killed.bind(&"hunter")) == kill, "Keeper's Pact leaves kill XP alone")
	_check(_xp_of(XpManager._on_document_unlocked.bind("doc")) == doc * 2 and _xp_of(XpManager._on_secret_found.bind(&"secret")) == secret * 2, "Keeper's Pact doubles documents and secrets")
	NewGamePlus._active_modifiers = []

	var logic := preload("res://scripts/crafting/workbench_logic.gd")
	for recipe: Dictionary in logic.RECIPES:
		if recipe.has("flag") or recipe.has("blueprint"):
			continue
		InventoryManager.from_dict({})
		for part: Array in recipe.components:
			InventoryManager.try_add(StringName(part[0]), int(part[1]) * 2, false)
		if not logic.can_craft(recipe, 2):
			continue
		var had := ProgressTracker.crafted
		_check(logic.craft(recipe, 2) and ProgressTracker.crafted == had + int(recipe.count) * 2, "%s x2 counts what it made" % recipe.id)
	InventoryManager.from_dict({})


func _check_dailies() -> void:
	var daily := DailyChallengeManager
	var cap := {"kill_enemies": 15, "find_secrets": 8, "light_streets": 2, "restore_districts": 2, "play_minutes": 20, "photo_subject": 5, "no_flashlight_segment": 10}
	var offered := {}
	for i in daily._templates.size():
		var goal: Dictionary = daily._templates[i]
		_check(int(goal.target) <= cap[goal.type], "%s fits one sitting" % goal.id)
		_check(LocalizationManager.t(goal.i18n_key) != goal.i18n_key, "%s has its line" % goal.id)
		offered[daily._index_for_day(i)] = true
	_check(offered.size() == 30 and daily._templates.size() == 30, "all thirty goals come up in a fresh city (%d)" % offered.size())


## The same calendar once the city is lit and the journal is full.
func _check_spent_run() -> void:
	var daily := DailyChallengeManager
	for i in range(ProgressTracker.secrets, DistrictLoot.secret_count()):
		ProgressTracker._on_secret_found(StringName("spent_%d" % i))
	for day in daily._templates.size():
		_check(daily._templates[daily._index_for_day(day)].type not in ["light_streets", "restore_districts", "find_secrets"], "day %d offers a goal this run can still finish" % day)
	daily._today = daily._templates.filter(func(goal: Dictionary) -> bool: return goal.id == "restore_02")[0]
	daily._today_id = "restore_02"
	daily._progress = 0
	daily._completed_today = false
	daily._refit()
	_check(daily._today_id != "restore_02", "an untouched goal moves on when the run cannot pay it")


## Codex pages against the creatures the pool really puts on the street.
func _check_codex() -> void:
	var pool := EnemyPool.new()
	add_child(pool)
	var page := preload("res://scripts/ui/encyclopedia_ui.gd").new()
	var scenes := {&"boss": preload("res://scenes/enemies/boss_architect_3d.tscn")}
	for roster: Array in EnemyPool.ROSTER_BY_DISTRICT.values() + [[EnemyPool.TVAR]]:
		for scene: PackedScene in roster:
			scenes[StringName(scene.resource_path.get_file().trim_suffix("_3d.tscn"))] = scene
	_check(scenes.size() == 13, "thirteen pages, thirteen creatures (%d)" % scenes.size())
	for id: StringName in scenes:
		var placed: Array[Vector3] = []
		var mob := pool.try_spawn(scenes[id], Vector3(300.0, 1.0, 300.0), self, id == &"tvar", Vector3.INF, placed) as BaseMonster
		var data: MonsterData = Encyclopedia.get_data(id)
		_check(mob != null and data != null, "%s has a page" % id)
		if mob == null or data == null:
			continue
		var live := [mob.max_hp, mob.attack_damage, mob._base_speed, mob.chase_speed]
		var told := [data.max_hp, data.melee_damage, data.move_speed, data.chase_speed]
		_check(range(4).all(func(i: int) -> bool: return absf(live[i] - told[i]) < 0.05), "%s page %s against live %s" % [id, told, live])
		mob.free()
	var habitat: String = page._habitat_text(&"tvar")
	for id: StringName in EnemyPool.DISTRICT_TVAR_SLOT:
		_check(habitat.contains(LocalizationManager.name_for("DISTRICT_NAME_", id, String(id))), "Tvar page names %s" % id)
	page.free()
	pool.free()


# ── New Game+ on the live street ────────────────────────────────────────────

func _lamps() -> Array:
	return get_tree().get_nodes_in_group(&"streetlights").filter(func(lamp: Node) -> bool:
		return runtime._district_root.is_ancestor_of(lamp) and lamp.has_method(&"is_powered"))


## The first street is built over several frames. Its lamps must still find the glass, halo and pool that are drawn for them, or a dead street shines.
func _check_dark_heads() -> void:
	for i in 1200:
		var built := _lamps()
		if not built.is_empty() and built[0].get_parent().chunk_progress >= 1.0:
			break
		await get_tree().process_frame
		if not is_instance_valid(self) or not is_inside_tree():
			return
	await _ticks(3)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	var lamps := _lamps().filter(func(lamp: Node) -> bool: return lamp._slot >= 0)
	_check(lamps.size() > 20 and lamps.all(func(lamp: Node) -> bool: return not lamp._batches.is_empty()), "every lamp of the first street holds what is drawn for it")
	if DisplayServer.get_name() == "headless":
		return  # no renderer keeps the poses here: only a run with a window can see a head shine
	var shining := lamps.filter(func(lamp: Node) -> bool: return not lamp.is_powered() and not lamp._batches.is_empty() and lamp._batches[0].get_instance_transform(lamp._slot).basis.x.length() > 0.01)
	_check(shining.is_empty(), "%d lamp heads shine in the blackout" % shining.size())


## Continue went from the menu straight into the city: a frozen picture for as long as the street took to build.
func _check_continue_road() -> void:
	var menu := (load(Routes.MENU) as PackedScene).instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	Routes.goto(Routes.GAME)
	_check(Routes.pending_path == Routes.LOADING, "Continue enters by the loading screen (%s)" % Routes.pending_path)


func _check_ng_plus() -> void:
	# The guard would take back modifiers this profile has not earned.
	IntegrityGuard.set_process(false)
	await _ticks(30)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	if not _alive():
		return
	var lamps := _lamps()
	_check(not lamps.is_empty(), "the district has streetlights")
	if lamps.is_empty() or not is_instance_valid(lamps[0]):
		return
	var under: Vector3 = lamps[0].global_position
	_check(lamps.all(func(lamp: Node) -> bool: return lamp.is_powered()) and LightGrid.is_lit(under, 0.3), "the restored street is lit")
	RandomEvents._outage_timer = 0.0
	await _ticks(4)
	if not _alive():
		return
	_check(lamps[0].is_powered(), "no outage without the modifier")

	NewGamePlus._active_modifiers = ["blackout_plus"]
	RandomEvents._outage_timer = 0.0
	await _ticks(4)
	if not _alive():
		return
	_check(lamps.all(func(lamp: Node) -> bool: return not lamp.is_powered() and not (lamp._spot as Light3D).visible and not (lamp._glow as Light3D).visible), "Blackout+ puts out every lamp")
	_check(not LightGrid.is_lit(under, 0.3), "Blackout+ takes the shelter with it")
	Engine.time_scale = 6.0
	var waited := 0.0
	while is_inside_tree() and waited < 20.0 and not lamps.all(func(lamp: Node) -> bool: return lamp.is_powered() and lamp._warm_time >= lamp.WARM_UP):
		waited += get_physics_process_delta_time()
		await _ticks(1)
		if not is_instance_valid(self) or not is_inside_tree():
			Engine.time_scale = 1.0
			return
	Engine.time_scale = 1.0
	_check(waited > 8.5 and waited < 13.0, "the lamps strike again after nine seconds (%.1f)" % waited)
	_check(LightGrid.is_lit(under, 0.3) and (lamps[0]._spot as Light3D).light_energy > 0.5, "the shelter is back")

	NewGamePlus._active_modifiers = []
	var calm := HorrorTension.get_enemy_speed_multiplier()
	NewGamePlus._active_modifiers = ["sprint"]
	_check(is_equal_approx(HorrorTension.get_enemy_speed_multiplier(), calm * 1.15), "Sprint speeds up the hunt")
	await _ticks(30)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	var mobs := get_tree().get_nodes_in_group(&"enemies").filter(func(mob: Node) -> bool: return mob is BaseMonster)
	_check(not mobs.is_empty() and mobs.all(func(mob: BaseMonster) -> bool: return is_equal_approx(mob.tension_speed_mult, HorrorTension.get_enemy_speed_multiplier())), "every live creature runs at the Sprint pace")
	_check(is_equal_approx(NewGamePlus.get_modifier_multiplier("rewards"), 1.5), "Sprint pays half as much again")

	var spent := []
	player.global_position = Vector3(300.0, 1.0, 300.0)
	player.flashlight_enabled = true
	for mods: Array in [[], ["long_night"]]:
		NewGamePlus._active_modifiers = mods
		player.battery = 80.0
		player._update_battery(1.0)
		spent.append(80.0 - player.battery)
	_check(spent[0] > 0.0 and absf(spent[1] / spent[0] - 1.25) < 0.01, "Long Night drains 25%% faster (%s)" % [spent])
	NewGamePlus._active_modifiers = []
	IntegrityGuard.set_process(true)


## Photos and tapes are their own things: every photo id has a picture to look at, and no tape or paper claims one.
func _check_media() -> void:
	var papers := preload("res://scripts/document_pickup.gd")
	var pictures := {}
	for id: String in ProgressTracker._required_lore_photos:
		var picture: Texture2D = papers.picture_of(id)
		_check(ProgressTracker.media_kind(id) == &"photo" and picture != null, "%s is a photo with a picture" % id)
		if picture != null:
			pictures[picture.resource_path] = true
	_check(pictures.size() >= 10, "the photos are not one picture over and over (%d)" % pictures.size())
	for id: String in ProgressTracker._required_audio_logs:
		_check(ProgressTracker.media_kind(id) == &"audio_log" and papers.picture_of(id) == null, "%s is a tape" % id)
	_check(ProgressTracker.media_kind("doc_blackout_news") == &"document", "a newspaper is a document")


## A bed of 21-25 seconds may not run forever: after its loops the score rests, then another track or key returns.
func _check_music_rests() -> void:
	MusicManager._unlock_audio()  # as the player's first press does
	MusicManager.set_mood(MusicManager.Mood.AMBIENT, false, true)
	var turn: int = MusicManager._bed_turn
	MusicManager._on_bed_done()
	var pause: float = MusicManager._bed_timer.wait_time
	_check(MusicManager._resting and pause >= MusicManager.REST_FADE + MusicManager.REST_MIN \
		and pause <= MusicManager.REST_FADE + MusicManager.REST_MAX, "the score rests for %.1f s" % pause)
	MusicManager._on_bed_done()
	for i in 600:  # the next track may still be on its way from the disk
		if not MusicManager._resting:
			break
		await get_tree().process_frame
		if not is_instance_valid(self) or not is_inside_tree():
			return
	_check(not MusicManager._resting and MusicManager._bed_turn != turn, "another turn of the bed follows the rest")
	var keys := {}
	for key: float in MusicManager.DARK_KEYS:
		keys[key] = true
	_check(keys.size() == 3, "a dark bed returns in three keys")


## A phone window of 800x360 draws on a 1600x720 canvas. The compact buttons must follow the window, not the canvas.
func _check_small_screen_hud() -> void:
	var arc := preload("res://scripts/ui/pubg_touch_arc_layout.gd")
	_check(arc.compact_zoom(Vector2(1600, 720), 2.0) == 2.0, "800x360 is compact")
	_check(is_equal_approx(arc.compact_zoom(Vector2(1280, 720), 1.7778), 1.7778), "720x405 is compact")
	_check(arc.compact_zoom(Vector2(1600, 720), 1.0) == 1.0 and arc.compact_zoom(Vector2(1280, 720), 1.0) == 1.0, "full-size phones keep the wide layout")
