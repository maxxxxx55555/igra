extends Node

const _DailyChallenges := preload("res://scripts/systems/daily_challenge_manager.gd")
## Runner of the rc15 closeout gate (see _closeout_check.gd). Prints one line per check and
## "[closeout] DONE checks=N fails=M"; exits 1 when anything failed.

const Logic := preload("res://scripts/crafting/workbench_logic.gd")
const AlbumScript := preload("res://scripts/ui/photo_album_ui.gd")
const FAR := Vector3(500.0, 0.0, 500.0)
const Status := EnemyRosterData.Status
const Rc16Perf := preload("res://scripts/tools/rc16/perf_checks.gd")
const Rc16Content := preload("res://scripts/tools/rc16/content_checks.gd")
const Rc16Uifx := preload("res://scripts/tools/rc16/uifx_checks.gd")
const Rc16Sec := preload("res://scripts/tools/rc16/sec_checks.gd")
const Rc16Audio := preload("res://scripts/tools/rc16/audio_checks.gd")
const Rc16Beauty := preload("res://scripts/tools/rc16/beauty_checks.gd")
const Rc16Finish := preload("res://scripts/tools/rc16/finish_checks.gd")
const Rc19Exploit := preload("res://scripts/tools/rc16/exploit_checks.gd")
const Rc20Window := preload("res://scripts/tools/rc16/window_checks.gd")
const Rc21Ship := preload("res://scripts/tools/rc16/ship_checks.gd")
const Rc22Hud := preload("res://scripts/tools/rc16/hud_checks.gd")
const Rc23A11y := preload("res://scripts/tools/rc16/a11y_checks.gd")
const Rc23Fx := preload("res://scripts/tools/rc16/fx_checks.gd")
const Rc23Ai := preload("res://scripts/tools/rc16/ai_checks.gd")
const Rc23Feel := preload("res://scripts/tools/rc16/feel_checks.gd")
const Rc23Sec := preload("res://scripts/tools/rc16/sec23_checks.gd")
const Rc23Perf := preload("res://scripts/tools/rc16/perf23_checks.gd")
const Rc23S2 := preload("res://scripts/tools/rc16/s2_checks.gd")
const Rc23Density := preload("res://scripts/tools/rc16/density_checks.gd")
const Rc23Engine := preload("res://scripts/tools/rc16/engine_checks.gd")
const Rc26 := preload("res://scripts/tools/rc16/s26_checks.gd")
const Rc27 := preload("res://scripts/tools/rc16/s27_checks.gd")
const Rc28 := preload("res://scripts/tools/rc16/s28_checks.gd")
const Rc28Sweep := preload("res://scripts/tools/rc16/s28_sweep_checks.gd")
const Rc28Audio := preload("res://scripts/tools/rc16/s28_audio_checks.gd")
const Rc29 := preload("res://scripts/tools/rc16/s29_checks.gd")
const Rc29Look := preload("res://scripts/tools/rc16/s29_look_checks.gd")
const Rc29Pick := preload("res://scripts/tools/rc16/s29_pickup_checks.gd")
const Rc29Bar := preload("res://scripts/tools/rc16/s29_bar_checks.gd")
const Rc29Leak := preload("res://scripts/tools/rc16/s29_leak_checks.gd")
const Rc29Music := preload("res://scripts/tools/rc16/s29_music_checks.gd")
const Rc29Sfx := preload("res://scripts/tools/rc16/s29_sfx_checks.gd")
const Rc29Atk := preload("res://scripts/tools/rc16/s29_attack_cases.gd")
const Rc29Play := preload("res://scripts/tools/rc16/s29_play_checks.gd")
const Rc29Fix := preload("res://scripts/tools/rc16/s29_fix_checks.gd")
const Rc30 := preload("res://scripts/tools/rc16/s30_checks.gd")
const RcPerception := preload("res://scripts/tools/rc16/perception_checks.gd")
const FinalSource := preload("res://scripts/tools/rc16/release_completion.gd")

var _checked: int = 0
var _fails: int = 0
var _player: Node3D = null
var _main: Node = null
var _profile_tier: int = 2
var _profile_effects: int = 2
var _profile_flags: Dictionary = {}

## The full battery (tools/check.sh --all) runs every engine gate against one shared
## user:// profile and exports TLS_UDG_GUARDED=1, which tells QaLaunchGuard that the
## shell guard owns the restore. Settings written by a preceding probe therefore
## survive into this gate. Several checks here measure effects that exist only at
## High (dust motes, menu fog, parallax, district dressing); if the profile was
## left at Low they report a false failure. Pin the visual baseline this gate was
## written against, then put the profile's own values back in _finish().
const VISUAL_FLAGS: Array[String] = ["reduce_camera_motion", "reduce_flash", "reduce_screen_shake", "reduce_time_fx", "reduce_ui_motion"]

func _pin_visual_baseline() -> void:
	_profile_tier = int(SettingsManager.get_setting("graphics_tier", 2))
	_profile_effects = int(SettingsManager.get_setting("effects", 2))
	for key: String in VISUAL_FLAGS:
		_profile_flags[key] = SettingsManager.get_setting(key, false)
	SettingsManager.set_graphics_tier(2)
	SettingsManager.set_setting("effects", 2)
	for key: String in VISUAL_FLAGS:
		SettingsManager.set_setting(key, false)

func _restore_visual_baseline() -> void:
	SettingsManager.set_graphics_tier(_profile_tier)
	SettingsManager.set_setting("effects", _profile_effects)
	for key: String in VISUAL_FLAGS:
		SettingsManager.set_setting(key, _profile_flags.get(key, false))
	# set_setting() only writes memory. A check below (LANG1) calls save_to_cfg(),
	# which would otherwise leave the pinned tier on disk; write the restored
	# values back so a standalone run leaves the profile as it found it.
	SettingsManager.save_to_cfg()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")

func _ok(cond: bool, what: String) -> void:
	_checked += 1
	if cond:
		print("[closeout] ok   ", what)
	else:
		_fails += 1
		print("[closeout] FAIL ", what)

func _run() -> void:
	# The checks read English layouts. The profile's saved language came on with SettingsManager's deferred call, queued before this one.
	_pin_visual_baseline()
	LocalizationManager.set_language("en")
	SaveSystem.mark_onboard_done()
	GameManager._change_state(GameManager.GameState.PLAYING)
	_main = (load("res://scenes/main_3d.tscn") as PackedScene).instantiate()
	add_child(_main)
	await get_tree().create_timer(3.0).timeout
	_player = get_tree().get_first_node_in_group("player") as Node3D
	_ok(_player != null, "the player spawned")
	if _player == null:
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "final":
		await FinalSource.run(self)
		_check_daily()
		await _check_victory_screen_shows_this_ending()
		_finish()
		return
	# "rc16a" and "rc16b" are the two halves of "rc16", for a slow PC with a time limit on every run.
	if OS.get_environment("CLOSEOUT_ONLY") in ["rc16", "rc16a", "rc16b"]:
		await _rc16_checks(OS.get_environment("CLOSEOUT_ONLY").trim_prefix("rc16"))
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "finish":
		await Rc16Finish.run(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "rc17":
		await Rc16Finish.shop_in_panel(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "exploit":
		await Rc19Exploit.run(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "s20":
		await Rc20Window.run(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "s21":
		await Rc21Ship.run(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "s22":
		await Rc22Hud.run(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "s23":
		await Rc23A11y.run(self)
		await Rc23Fx.run(self)
		await Rc23Ai.run(self)
		await Rc23Feel.run(self)
		Rc23Sec.run(self)
		await Rc23Perf.run(self)
		await Rc23S2.run(self)
		await Rc23Density.run(self)
		await Rc23Engine.run(self)
		await Rc22Hud.trailer(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "s26":
		Rc26.run(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "density":
		await Rc23Density.run(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "s27":
		await Rc27.run(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "s28":
		await Rc28.run(self)
		await Rc28Sweep.run(self)
		Rc28Audio.run(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "s29":
		await Rc29.run(self)
		await Rc29Look.run(self)
		await Rc29Pick.run(self)
		await Rc29Bar.run(self)
		await Rc29Leak.run(self)
		await Rc29Music.run(self)
		Rc29Sfx.run(self)
		Rc29Atk.run(self)
		await Rc29Play.run(self)
		await Rc29Fix.run(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "s30":
		await Rc30.run(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "perception":
		await RcPerception.run(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "rtl":
		await Rc16Finish.rtl_screens_note(self)
		_finish()
		return
	if OS.get_environment("CLOSEOUT_ONLY") == "combat":
		await _check_melee_reaches_monsters()
		await _check_crawler_idles_and_investigates()
		await _check_hardcore_belongs_to_the_run()
		await _check_tutorial_follows_the_real_input()
		await _check_street_layers_do_not_fight()
		await _check_scroll_bars_have_a_width()
		await _check_victory_screen_shows_this_ending()
		_check_help_rows_are_real()
		await _check_quick_bar_is_on_screen()
		await _check_tier_names()
		_check_the_moon_shadow_follows_its_light()
		_finish()
		return
	_check_theme()
	_check_placement()
	await _check_weapons()
	await _check_visibility_and_hiding()
	await _check_workbench()
	await _check_photos()
	await _check_achievements()
	await _check_inventory_and_pause()
	await _check_workbench_salvage()
	_check_roster()
	await _check_crouch()
	_check_loot()
	await _check_loot_survives_a_rebuild()
	await _check_finale_follows_the_grid()
	_check_bigger_pack_survives_a_load()
	await _check_settings_persist_and_survive_a_continue()
	_check_solved_puzzles_are_saved()
	_check_a_written_save_reads_back()
	_check_forged_position_and_equipment()
	_check_blueprints_and_the_shop_grow_the_pack()
	_check_the_dark_segment_knows_the_light_is_on()
	await _check_statuses()
	_check_noise_and_pack()
	await _check_settings_effects()
	await _check_stats()
	await _check_bestiary()
	await _check_hints_and_log()
	_check_daily()
	await _check_movement()
	await _check_onboarding_and_death()
	await _check_shop()
	await _check_map()
	await _check_hud_corner()
	await _check_scene_screens_fill_the_window()
	_check_language_survives_a_save()
	_check_respawn_waits_for_the_new_player()
	await _check_victory_is_final()
	_check_vitals_are_saved()
	await _check_regeneration_waits_for_peace()
	_check_difficulty()
	await _check_settings_back()
	await _check_difficulty_pick_is_a_setting()
	# What has no section of its own. With "combat", "rc16" and "final" it makes the whole run, in parts of under three minutes.
	if OS.get_environment("CLOSEOUT_ONLY") == "core":
		_finish()
		return
	await _check_hardcore_belongs_to_the_run()
	await _check_melee_reaches_monsters()
	await _check_crawler_idles_and_investigates()
	await _check_tutorial_follows_the_real_input()
	await _check_street_layers_do_not_fight()
	await _check_scroll_bars_have_a_width()
	await _check_victory_screen_shows_this_ending()
	_check_help_rows_are_real()
	await _check_quick_bar_is_on_screen()
	await _check_tier_names()
	_check_the_moon_shadow_follows_its_light()
	await _rc16_checks()
	await FinalSource.run(self)
	_finish()

func _finish() -> void:
	_restore_visual_baseline()
	print("[closeout] DONE checks=%d fails=%d" % [_checked, _fails])
	GameManager.quit_game(1 if _fails > 0 else 0)

## The checks of the rc16 pass, one file per zone (scripts/tools/rc16/). CLOSEOUT_ONLY=rc16 runs only these: tools/qa_sim/af2_both_ways.py
## executes them against the pre-fix runtime files and against HEAD.
func _rc16_checks(half := "") -> void:
	if half != "b":
		await Rc16Perf.run(self)
		await Rc16Content.run(self)
		await Rc16Uifx.run(self)
		await Rc16Sec.run(self)
		await Rc16Audio.run(self)
		await Rc16Beauty.run(self)
		await Rc16Finish.run(self)
		await Rc19Exploit.run(self)
		await Rc20Window.run(self)
		await Rc21Ship.run(self)
		await Rc22Hud.run(self)
		await Rc23A11y.run(self)
		await Rc23Fx.run(self)
		await Rc23Ai.run(self)
		await Rc23Feel.run(self)
		Rc23Sec.run(self)
		await Rc23Perf.run(self)
		await Rc23S2.run(self)
		await Rc23Density.run(self)
		await Rc23Engine.run(self)
	if half == "a":
		return
	Rc26.run(self)
	await Rc27.run(self)
	await Rc28.run(self)
	await Rc28Sweep.run(self)
	Rc28Audio.run(self)
	await Rc29.run(self)
	await Rc29Look.run(self)
	await Rc29Pick.run(self)
	await Rc29Bar.run(self)
	await Rc29Leak.run(self)
	await Rc29Music.run(self)
	Rc29Sfx.run(self)
	Rc29Atk.run(self)
	await Rc29Play.run(self)
	await Rc29Fix.run(self)
	await RcPerception.run(self)

## A monster standing still in the far corner of the world: its collider answers rays, its AI never runs
## (a disabled process mode would also take the collider out of the physics space).
func _monster(scene: String, at: Vector3 = FAR) -> Node3D:
	var monster := (load("res://scenes/enemies/%s.tscn" % scene) as PackedScene).instantiate() as Node3D
	add_child(monster)
	monster.global_position = at
	monster.set("player_ref", _player)
	monster.set_process(false)
	monster.set_physics_process(false)
	return monster

## The splash and the menu flow can drop the state to MENU mid-run; every section starts in PLAYING.
func _playing() -> void:
	if not GameManager.is_playing():
		GameManager._change_state(GameManager.GameState.PLAYING)

func _slot_of(item: StringName) -> int:
	for i in InventoryManager.slots.size():
		var slot: Variant = InventoryManager.slots[i]
		if slot != null and slot["item_id"] == item:
			return i
	return -1

## The cells of the pack grid that hold a stack; the free slots are Panels (inventory_ui.gd `_empty_cell`).
func _item_cells(ui: Control) -> int:
	return ui._grid.get_children().filter(func(cell: Node) -> bool: return cell is Button).size()

# V03 follows the owner's natural-case UI typography; Bebas belongs to the wordmark.
func _check_theme() -> void:
	var canon := preload("res://scripts/tools/rc16/font_canon_checks.gd")
	var button: Font = ThemeProvider.build_theme().get_font(&"font", &"Button")
	_ok(canon.role(ThemeProvider.heading_font(), 600.0) and canon.role(button, 500.0), "V03 headings use bundled Roboto600 and controls Roboto500 with EN/RU glyphs")
	var menu := (load("res://scenes/ui/main_menu.tscn") as PackedScene).instantiate() as Control
	menu.call("_style_title", menu.get_node("VBox"))
	var wordmark: Font = (menu.get_node("VBox/Title") as Label).get_theme_font("font")
	_ok(canon.wordmark(wordmark), "V03 the actual menu wordmark retains Bebas with bundled Cyrillic fallback")
	menu.free()

# ── what the districts now carry ────────────────────────────────────────────
func _check_placement() -> void:
	var weapons_at: Dictionary = {}
	var blueprints_at: Dictionary = {}
	var ammo_at: Dictionary = {}
	var stations_at: Array[StringName] = []
	var beds_at: Array[StringName] = []
	var planks := 0
	for id in DistrictSceneFactory.DISTRICTS:
		ProgressTracker.from_dict({})
		var root := Node3D.new()
		add_child(root)
		DistrictLoot.populate(root, id)
		var hiding := 0
		for node in get_tree().get_nodes_in_group("hiding_spot"):
			if root.is_ancestor_of(node):
				hiding += 1
		_ok(hiding >= 3, "S04 %s has hiding spots (%d)" % [id, hiding])
		for child in root.get_children():
			var script_path: String = str(child.get_script().resource_path) if child.get_script() != null else ""
			if script_path.ends_with("weapon_pickup.gd"):
				weapons_at[id] = str(child.get("weapon_name"))
			elif script_path.ends_with("ammo_pickup.gd"):
				ammo_at[id] = int(ammo_at.get(id, 0)) + 1
			elif script_path.ends_with("craft_station.gd"):
				stations_at.append(id)
			elif script_path.ends_with("bed.gd"):
				beds_at.append(id)
			elif str(child.get("item_id")).trim_prefix("blueprint_") in ProgressTracker.BLUEPRINT_IDS:
				blueprints_at[id] = str(child.get("item_id"))
			elif child.get("item_id") == &"plank":
				planks += int(child.get("amount"))
		root.queue_free()
	_ok(weapons_at == {&"residential": "pistol", &"police": "rifle", &"warehouses": "shotgun"}, "G25 the three guns lie in D2, D7 and D8 (%s)" % str(weapons_at))
	_ok(blueprints_at == {&"residential": "blueprint_enhanced_battery", &"school": "blueprint_uv_flashlight", &"police": "blueprint_strobe_flashlight", &"warehouses": "blueprint_portable_workbench", &"industrial": "blueprint_battery_l2"}, "G21 the five blueprints lie in D2, D4, D7, D8 and D9 (%s)" % str(blueprints_at))
	_ok(stations_at == [&"suburbs", &"police", &"industrial"], "G21 a workbench stands in D1, D7 and D9 (%s)" % str(stations_at))
	_ok(beds_at == [&"suburbs"], "ach_19 the bed stands in D1 (%s)" % str(beds_at))
	_ok(planks == 5, "G21 the boards for the portable workbench lie in D8 (%d)" % planks)
	var ammo_total := 0
	for id in ammo_at:
		ammo_total += int(ammo_at[id])
	_ok(not ammo_at.has(&"suburbs") and ammo_total == 16, "G25 ammo lies in D2-D11, twice from the gas station on (%d boxes: 4 single and 6 double)" % ammo_total)
	ProgressTracker.from_dict({})

# ── G25 / C03: firearms ────────────────────────────────────────────────────
func _check_weapons() -> void:
	_playing()
	ProgressTracker.from_dict({})
	var manager := _player.get_node_or_null("WeaponManager") as WeaponManager
	_ok(manager != null, "G25 the player owns a WeaponManager")
	if manager == null:
		return
	_ok(not manager.has_weapon_equipped() and manager.get_current_weapon() == null, "G25 the player starts empty-handed (melee)")
	_ok(manager.unlock(&"pistol") and ProgressTracker.has_weapon("pistol") and not manager.unlock(&"pistol"), "G25 a gun is found once and kept in ProgressTracker")
	manager.add_ammo(24)
	_ok(manager.reserve() == 24, "G25 ammo goes to the shared reserve")
	manager.cycle([&"pistol"])
	var pistol := manager.get_current_weapon()
	_ok(manager.equipped == &"pistol" and pistol != null and pistol.visible, "G25 the pistol is drawn by its slot")
	manager.cycle([&"pistol"])
	_ok(manager.equipped == &"" and manager.get_current_weapon() == null, "G25 the same slot again lowers the weapon")
	manager.equip(&"pistol")
	await get_tree().create_timer(0.3).timeout
	if not is_inside_tree() or not is_instance_valid(pistol) or not is_instance_valid(manager):
		return
	var target := _monster("crawler_3d")
	await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(target):
		return
	await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(target) or not is_instance_valid(pistol):
		return
	var hp0: float = float(target.get("hp"))
	var center := (target.get_node("CollisionShape3D") as Node3D).global_position
	var from := center + Vector3(0.0, 0.0, 6.0)
	var toward := Vector3(0.0, 0.0, -1.0)
	var ammo0 := pistol.current_ammo
	_ok(pistol.fire(from, toward), "G25 the pistol fires")
	_ok(pistol.current_ammo == ammo0 - 1, "G25 a shot costs a round")
	_ok(float(target.get("hp")) < hp0, "G25 a pistol hit hurts the monster (%.1f -> %.1f)" % [hp0, float(target.get("hp"))])
	pistol.current_ammo = 0
	_ok(not pistol.fire(from, toward), "G25 an empty magazine does not fire")
	_ok(pistol.try_reload(), "G25 the reload starts with rounds in reserve")
	await get_tree().create_timer(pistol.reload_time + 0.4).timeout
	if not is_inside_tree() or not is_instance_valid(pistol) or not is_instance_valid(manager) or not is_instance_valid(target):
		return
	_ok(pistol.current_ammo == pistol.max_ammo and manager.reserve() == 24 - pistol.max_ammo, "G25 the reload draws the magazine from the reserve (%d in, %d left)" % [pistol.current_ammo, manager.reserve()])
	manager.take_ammo(manager.reserve())
	pistol.current_ammo = 0
	_ok(not pistol.try_reload(), "G25 no reload without reserve")
	manager.unlock(&"shotgun")
	manager.add_ammo(12)
	manager.equip(&"shotgun")
	await get_tree().create_timer(0.3).timeout
	if not is_inside_tree() or not is_instance_valid(manager) or not is_instance_valid(target):
		return
	var shotgun := manager.get_current_weapon()
	var hp1: float = float(target.get("hp"))
	shotgun.fire(center + Vector3(0.0, 0.0, 3.0), toward)
	_ok(float(target.get("hp")) < hp1, "G25 the shotgun's pellets hurt at close range (%.1f -> %.1f)" % [hp1, float(target.get("hp"))])
	# C03: auto-aim leans toward a living monster near the line of fire, only when the setting is on.
	# The fixture stands on the same empty flat as RcPerception's VIS checks: no district geometry
	# or streetlight can occlude the eye line or light the mark from outside the beam.
	var mark := _monster("crawler_3d", Cartography.district_origin() + Vector3(900.0, 0.0, 900.0))
	await get_tree().physics_frame
	if not is_inside_tree() or not is_instance_valid(mark) or not is_instance_valid(pistol):
		return
	var mark_center := (mark.get_node("CollisionShape3D") as Node3D).global_position
	from = mark_center + Vector3(0.0, 0.0, 6.0)
	var to_target := (mark_center - from).normalized()
	var off_line := to_target.rotated(Vector3.UP, deg_to_rad(6.0))
	SettingsManager.set_setting("auto_aim", false)
	_ok(pistol._apply_auto_aim(from, off_line).is_equal_approx(off_line), "C03 auto-aim off leaves the aim alone")
	SettingsManager.set_setting("auto_aim", true)
	# The owner's rules of 2026-11-05: the aim leans only toward a monster the player
	# can actually perceive (camera frustum + rendered light + clear eye line). A bare
	# _seen_in_beam flag is no longer enough: stand a check camera on the mark so the
	# "seen" branch is a real perception case, then put the previous camera back.
	var prev_cam := get_viewport().get_camera_3d()
	var check_cam := Camera3D.new()
	check_cam.fov = 90.0
	add_child(check_cam)
	check_cam.look_at_from_position(mark.global_position + Vector3(0.0, 1.6, 6.0), mark.global_position + Vector3(0.0, 1.0, 0.0))
	check_cam.make_current()
	mark.set("_seen_in_beam", true)
	await get_tree().physics_frame
	var mark_seen: bool = mark.is_perceptible()
	var aimed: Vector3 = pistol._apply_auto_aim(from, off_line)
	_ok(mark_seen and aimed.dot(to_target) > off_line.dot(to_target) + 0.001, "C03 auto-aim on pulls the aim toward the monster it can see (perceptible %s)" % mark_seen)
	mark.set("_seen_in_beam", false)
	_ok(pistol._apply_auto_aim(from, off_line).is_equal_approx(off_line) or LightGrid.is_lit(mark.global_position, BaseMonster.LIT_POOL), "C03 auto-aim does not lean toward a monster the dark hides")
	if is_instance_valid(prev_cam):
		prev_cam.make_current()
	check_cam.queue_free()
	SettingsManager.set_setting("auto_aim", false)
	# the HUD's two weapon slots
	var hud := _main.get_node_or_null("HUD")
	_ok(hud != null and hud._SLOT_ITEMS.slice(0, 2) == [&"pistol", &"rifle"], "G25 the HUD's first two quick slots are the weapons")
	manager.holster()
	hud._use_quick_slot(0)
	_ok(manager.equipped == &"pistol", "G25 quick slot 1 draws the pistol")
	hud._use_quick_slot(1)
	_ok(manager.equipped == &"shotgun", "G25 quick slot 2 draws the long gun carried (the shotgun)")
	hud._use_quick_slot(1)
	_ok(manager.equipped == &"", "G25 quick slot 2 again lowers it")
	var saved := ProgressTracker.to_dict()
	_ok(saved["weapons"].has("pistol") and saved["weapons"].has("shotgun") and int(saved["ammo"]) >= 0, "G25 weapons and ammo are in the save")
	ProgressTracker.from_dict({"weapons": ["pistol", "bogus"], "ammo": 99999})
	_ok(ProgressTracker.get_weapons() == ["pistol"] and ProgressTracker.ammo == ProgressTracker.MAX_AMMO_RESERVE, "G25 a forged save cannot add a weapon or overfill the reserve")
	target.queue_free()
	mark.queue_free()
	ProgressTracker.from_dict({})

# ── S02 and S04 ─────────────────────────────────────────────────────────────
func _check_visibility_and_hiding() -> void:
	_playing()
	var monster := _monster("crawler_3d")
	await get_tree().physics_frame
	_player.set("flashlight_enabled", true)
	_player.set("current_state", _player.State.WALK)
	var lit: Vector2 = monster._sight_ranges()
	_ok(is_equal_approx(lit.x, 6.0), "S02 flashlight on, walking: the monster's own sight (%.1f m)" % lit.x)
	_player.set("current_state", _player.State.RUN)
	_ok(is_equal_approx(monster._sight_ranges().x, 7.2), "S02 running adds 20%% (%.1f m)" % monster._sight_ranges().x)
	_player.set("current_state", _player.State.CROUCH)
	_ok(is_equal_approx(monster._sight_ranges().x, 3.0), "S02 crouching halves it (%.1f m)" % monster._sight_ranges().x)
	_player.set("current_state", _player.State.WALK)
	_player.set("flashlight_enabled", false)
	var dark: Vector2 = monster._sight_ranges()
	_ok(is_equal_approx(dark.x, 3.0) and is_equal_approx(dark.y, 1.0), "S02 light off halves it and the dark caps it at 3 m (%s)" % str(dark))
	_player.set("current_state", _player.State.CROUCH)
	_ok(is_equal_approx(monster._sight_ranges().x, 1.5), "S02 crouching with the light off: 1.5 m")
	# S04b asks is_perceptible on camera now: the monster stands 4 m ahead of the player, the pool lights that reach it are
	# held hidden for the dark reading (the predicate reads live rendered lights, not the grid), and the beam flag alone lifts it.
	var cam := get_viewport().get_camera_3d()
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	monster.global_position = _player.global_position + fwd.normalized() * 4.0
	monster.set("_seen_in_beam", false)
	var pool_lights: Array[Node3D] = LightGrid.visible_lights_at(monster.global_position, monster.LIT_POOL)
	var was_visible: Array[bool] = []
	for light: Node3D in pool_lights:
		was_visible.append(light.visible)
		light.visible = false
	var in_dark: bool = monster.is_perceptible()
	monster.set("_seen_in_beam", true)
	var in_beam: bool = monster.is_perceptible()
	monster.set("_seen_in_beam", false)
	for i: int in pool_lights.size():
		pool_lights[i].visible = was_visible[i]
	_ok(not in_dark and in_beam, "S04b the HUD and the auto-aim see a monster only in the beam or a lit pool: in the dark %s, in the beam %s" % [in_dark, in_beam])
	_player.set("current_state", _player.State.RUN)
	var cell := Vector2i(floori(_player.global_position.x / LightGrid.CELL_SIZE), floori(_player.global_position.z / LightGrid.CELL_SIZE))
	var glow: Variant = LightGrid._grid.get(cell)
	LightGrid._grid[cell] = 1.0
	_ok(is_equal_approx(monster._sight_ranges().x, 3.6), "S02 a lit pool over a running player lifts the dark cap (%.1f m)" % monster._sight_ranges().x)
	if glow == null:
		LightGrid._grid.erase(cell)
	else:
		LightGrid._grid[cell] = glow
	var pool := OmniLight3D.new()
	pool.omni_range = 4.0
	pool.light_energy = 0.5
	add_child(pool)
	pool.global_position = Vector3(5002.0, 4.2, 5002.0)
	LightGrid.register_light(pool)
	var in_pool: bool = LightGrid.is_lit(Vector3(5002.0, 0.0, 5002.0), monster.LIT_POOL)
	var beside: bool = LightGrid.is_lit(Vector3(5010.0, 0.0, 5002.0), monster.LIT_POOL)
	LightGrid.unregister_light(pool)
	pool.queue_free()
	_ok(in_pool and not beside and not LightGrid.is_lit(Vector3(5002.0, 0.0, 5002.0), monster.LIT_POOL), "S02 a dim lamp 4.2 m up lights the grid cell under it and not the next one")
	_player.set("current_state", _player.State.WALK)
	_player.set("flashlight_enabled", true)
	# S04: a hiding spot hides, and lets the player out on the street side
	var spot := HidingSpot.new()
	spot.spot_type = "bush"
	spot.exit_dir = Vector3(0.0, 0.0, 1.0)
	add_child(spot)
	# An open floor of its own: with no ground beside the spot the player stays in it and walks out later.
	var home: Vector3 = _player.global_position
	if _player.has_method("_cancel_hide_tween"):
		_player.call("_cancel_hide_tween")
	_player.global_position = home + Vector3(0.0, 8.0, 0.0)  # over the street: the monster keeps its target
	var capsule := _player.get_node("CollisionShape3D") as CollisionShape3D
	var feet: float = capsule.global_position.y - (capsule.shape as CapsuleShape3D).height * 0.5
	spot.global_position = Vector3(_player.global_position.x, feet, _player.global_position.z - 2.0)
	var slab := CollisionShape3D.new()
	slab.shape = BoxShape3D.new()
	(slab.shape as BoxShape3D).size = Vector3(12.0, 0.2, 12.0)
	var ground := StaticBody3D.new()
	ground.position.y = -0.1
	ground.add_child(slab)
	spot.add_child(ground)
	await get_tree().physics_frame
	var heard: Array[bool] = []
	var conn := func(hiding: bool) -> void: heard.append(hiding)
	EventBus.player_hiding_changed.connect(conn)
	_player.toggle_hiding(spot)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var hud := _main.get_node_or_null("HUD")
	_ok(heard == [true] and float(_player.visibility) == 0.0, "S04 entering a spot: visibility 0 and the event fired")
	_ok(is_equal_approx(monster._sight_ranges().x, 0.0), "S04 a hidden player is seen from 0 m")
	_ok(hud._hide_overlay != null and hud._hide_overlay.visible, "S04 the view dims while hidden")
	_ok(_player.get_collision_exceptions().size() > 0, "S04 the player passes through the spot's own collider")
	_player.toggle_hiding(spot)
	await get_tree().physics_frame
	await get_tree().physics_frame
	EventBus.player_hiding_changed.disconnect(conn)
	_ok(heard == [true, false] and float(_player.visibility) > 0.0, "S04 leaving a spot restores visibility")
	_ok(not hud._hide_overlay.visible, "S04 the dimming ends")
	if not is_inside_tree():
		return
	for _i in 60:
		if _player.get_collision_exceptions().is_empty():
			break
		await get_tree().physics_frame  # the exception is held until the capsule is clear of the shell
	_ok(_player.global_position.distance_to(spot.global_position) > 1.0 and _player.get_collision_exceptions().is_empty(), "S04 the player steps out on the street side with the collider solid again")
	if _player.has_method("_cancel_hide_tween"):
		_player.call("_cancel_hide_tween")
	_player.global_position = home
	spot.queue_free()
	monster.queue_free()

# ── G21: blueprints, the workbench, and what they build ─────────────────────
func _check_workbench() -> void:
	_playing()
	ProgressTracker.from_dict({})
	InventoryManager.from_dict({})
	_player.set("battery", 80.0)
	_player.set("flashlight_enabled", true)
	var strobe := Logic.find("strobe_flashlight")
	_ok(not Logic.can_craft(strobe), "G21 no recipe without its blueprint")
	_ok(not _player.trigger_strobe(), "G21 the strobe needs its blueprint and a workbench first")
	InventoryManager.try_add(&"blueprint_strobe_flashlight", 1)
	_ok(ProgressTracker.knows_blueprint("strobe_flashlight") and InventoryManager.count_of(&"blueprint_strobe_flashlight") == 0, "G21 a blueprint is learned on pickup and does not take a slot")
	_ok(not Logic.can_craft(strobe), "G21 a learned recipe still needs its parts")
	InventoryManager.try_add(&"fuse", 2)
	InventoryManager.try_add(&"transformer", 1)
	_ok(Logic.can_craft(strobe), "G21 a learned recipe with its parts can be crafted")
	_ok(Logic.craft(strobe) and ProgressTracker.has_crafted("strobe_flashlight") and InventoryManager.count_of(&"fuse") == 0 and InventoryManager.count_of(&"transformer") == 0, "G21 crafting spends the parts and gives the ability")
	_ok(not Logic.can_craft(strobe), "G21 an ability is crafted once")
	_ok(_player.trigger_strobe(), "G21 the built strobe works")
	# the cone is the 52 degrees the constant says, not the 162 that cos(0.45 * PI) made of it (the breaker's E10)
	_player.set("_strobe_cooldown", 0.0)
	_player.set("battery", 100.0)
	_player.set("flashlight_enabled", true)
	var aim: Vector3 = -_player.flashlight_pivot.global_transform.basis.z
	aim.y = 0.0
	aim = aim.normalized()
	var street: Vector3 = _player.global_position
	_player.global_position = FAR  # open ground: the strobe needs a clear line to its target
	var in_cone := _monster("crawler_3d", _player.global_position + aim.rotated(Vector3.UP, deg_to_rad(12.0)) * 6.0)
	var off_cone := _monster("crawler_3d", _player.global_position + aim.rotated(Vector3.UP, deg_to_rad(50.0)) * 6.0)
	await get_tree().physics_frame
	if not is_inside_tree():
		return
	_player.trigger_strobe()
	_ok(int(in_cone.ai_state) == 6 and int(off_cone.ai_state) != 6, "STROBE1 a monster 12 degrees off the aim is stunned, one 50 degrees off is not (%d / %d)" % [in_cone.ai_state, off_cone.ai_state])
	in_cone.queue_free()
	off_cone.queue_free()
	_player.global_position = street
	_player.set("_strobe_cooldown", 0.0)
	# capacity: enhanced battery +20%, level 2 +40%
	InventoryManager.try_add(&"blueprint_enhanced_battery", 1)
	InventoryManager.try_add(&"battery", 2)
	InventoryManager.try_add(&"cable", 1)
	var enhanced := Logic.find("enhanced_battery")
	_ok(Logic.craft(enhanced) and InventoryManager.count_of(&"enhanced_battery") == 1, "G21 the enhanced battery is crafted from two batteries and a cable")
	var max0: float = _player.battery_max
	InventoryManager.use_item(_slot_of(&"enhanced_battery"))
	_ok(is_equal_approx(_player.battery_max, max0 * 1.2) and is_equal_approx(ProgressTracker.battery_bonus, 0.2), "G21 using it raises the flashlight capacity by 20%% (%.0f)" % _player.battery_max)
	InventoryManager.try_add(&"blueprint_battery_l2", 1)
	InventoryManager.try_add(&"battery", 2)
	InventoryManager.try_add(&"cable", 3)
	InventoryManager.try_add(&"transformer", 1)
	Logic.craft(enhanced)
	_ok(Logic.craft(Logic.find("battery_l2")) and InventoryManager.count_of(&"battery_l2") == 1 and InventoryManager.count_of(&"enhanced_battery") == 0, "G21 battery L2 is crafted from an enhanced battery, two cables and a transformer")
	InventoryManager.use_item(_slot_of(&"battery_l2"))
	_ok(is_equal_approx(_player.battery_max, max0 * 1.4), "G21 battery L2 raises the capacity to +40%% (%.0f)" % _player.battery_max)
	# the UV light: 5 damage a second in the cone
	_player.toggle_uv()
	_ok(not bool(_player.get("_uv_on")), "G21 the UV light needs its blueprint and a workbench first")
	InventoryManager.try_add(&"blueprint_uv_flashlight", 1)
	InventoryManager.try_add(&"cable", 3)
	InventoryManager.try_add(&"fuse", 1)
	InventoryManager.try_add(&"battery", 2)
	_ok(Logic.craft(Logic.find("uv_flashlight")), "G21 the UV light is crafted")
	var victim := _monster("crawler_3d", _player.global_position + Vector3(0.0, 0.0, 2.0))
	var pivot := _player.get("flashlight_pivot") as Node3D
	victim.global_position = _player.global_position + (-pivot.global_transform.basis.z).normalized() * 4.0
	await get_tree().physics_frame
	var vhp0: float = float(victim.get("hp"))
	_player.set("flashlight_enabled", true)
	_player.toggle_uv()
	_ok(bool(_player.get("_uv_on")), "G21 the UV light switches on")
	await get_tree().create_timer(1.3).timeout
	var vhp1: float = float(victim.get("hp"))
	_ok(vhp0 - vhp1 >= 3.0, "G21 the UV cone hurts what stands in it (%.1f -> %.1f in 1.3 s)" % [vhp0, vhp1])
	_player.toggle_uv()
	_ok(not bool(_player.get("_uv_on")), "G21 the UV light switches off")
	victim.queue_free()
	# the portable workbench opens the screen anywhere
	InventoryManager.try_add(&"blueprint_portable_workbench", 1)
	InventoryManager.try_add(&"plank", 5)
	InventoryManager.try_add(&"metal", 2)
	InventoryManager.try_add(&"tool", 1)
	_ok(Logic.craft(Logic.find("portable_workbench")), "G21 the portable workbench is crafted from boards, metal and a tool")
	_player.call("_toggle_portable_workbench")
	await get_tree().process_frame
	var screen := UIManager._get_screen(&"workbench")
	_ok(screen != null and screen.visible, "G21 the portable workbench key opens the workbench screen")
	var rows: Array = screen.get("_recipe_btns")
	var shown := 0
	for i in rows.size():
		if (rows[i] as Control).visible:
			shown += 1
	_ok(shown == 8 + 5, "G21 the screen lists the base recipes and the five learned blueprints (%d)" % shown)
	UIManager.close(&"workbench")
	# a result the pack cannot carry gives the parts back: a 2 kg transformer from one transistor, 0.5 kg of room
	InventoryManager.from_dict({})
	var capacity0: float = InventoryManager.stats.capacity_kg
	InventoryManager.try_add(&"scrap", 1)
	InventoryManager.try_add(&"transistor", 1)
	InventoryManager.stats.capacity_kg = InventoryManager.current_weight + 0.5
	var heavy := {"id": "t", "name_key": "x", "result": "transformer", "count": 1, "components": [["transistor", 1]]}
	var crafted: bool = Logic.craft(heavy)
	_ok(not crafted and InventoryManager.count_of(&"transistor") == 1 and InventoryManager.count_of(&"transformer") == 0, "G21 a result the pack cannot carry gives the parts back")
	InventoryManager.stats.capacity_kg = capacity0
	InventoryManager.from_dict({})
	ProgressTracker.from_dict({})
	_player.refresh_battery_max()

# ── G26: the photo album ────────────────────────────────────────────────────
func _check_photos() -> void:
	_playing()
	SaveSystem._photos.clear()
	ProgressTracker.from_dict({})
	_ok(ProgressTracker.photo_total() >= 200, "G26 the game can give 200 photos or more (%d)" % ProgressTracker.photo_total())
	ProgressTracker.unlock_doc("doc_closeout_test")
	ProgressTracker.unlock_doc("doc_closeout_test")
	_ok(SaveSystem.get_photos() == ["doc_doc_closeout_test"], "G26 a found document is a photo, once")
	EventBus.enemy_killed.emit(&"crawler")
	EventBus.enemy_killed.emit(&"minion")
	_ok(SaveSystem.get_photos().has("creature_crawler") and not SaveSystem.get_photos().has("creature_minion"), "G26 the first kill of a monster kind is a photo, a minion is not")
	EventBus.district_stage_changed.emit(&"park", DistrictData.Stage.STREETS)
	EventBus.district_stage_changed.emit(&"park", DistrictData.Stage.FULL)
	_ok(SaveSystem.get_photos().has("district_park_lit") and SaveSystem.get_photos().has("district_park_saved"), "G26 a district lit and saved gives a photo each")
	_ok(not SaveSystem.add_photo("../escape") and not SaveSystem.add_photo("Bad Id"), "G26 a photo id that could be a path is refused")
	_ok(AlbumScript.category_of("creature_crawler") == "creatures" and AlbumScript.category_of("secret_x") == "artifacts" and AlbumScript.category_of("doc_x") == "photos", "G26 the album sorts photos into its three categories")
	AchievementManager._unlocked.erase("ach_09")
	var i := 0
	while SaveSystem.get_photo_count() < 50:
		ProgressTracker.call("_add_photo", "filler_%d" % i)
		i += 1
	_ok(AchievementManager.is_unlocked(&"ach_09"), "G26 the 50th photo unlocks Photographer")
	_ok(not AchievementManager.is_unlocked(&"ach_10"), "G26 Seeker waits for the 100th")
	var album := AlbumScript.new()
	album.set("embedded", true)
	add_child(album)
	await get_tree().process_frame
	_ok(String(album._counter.text).begins_with("%d / " % SaveSystem.get_photo_count()), "G26 the album shows the count (%s)" % album._counter.text)
	album.queue_free()
	var codex_tabs := UIManager._get_screen(&"codex").get_script().TABS as Array
	var has_tab := false
	for tab in codex_tabs:
		if tab["id"] == &"photos":
			has_tab = true
	_ok(has_tab, "G26 the Codex has a Photos tab")
	SaveSystem._photos.clear()
	ProgressTracker.from_dict({})

## One frame counts for a quarter of a second at most, so a long time is many frames.
func _run_achievement_clock(seconds: float) -> void:
	for _i in ceili(seconds / 0.25):
		AchievementManager._process(0.25)

# ── the achievements that had no trigger ────────────────────────────────────
func _check_achievements() -> void:
	_playing()
	for id in ["ach_06", "ach_07", "ach_08", "ach_11", "ach_12", "ach_13", "ach_14", "ach_15", "ach_16", "ach_18", "ach_19", "ach_20"]:
		AchievementManager._unlocked.erase(id)
	AchievementManager._progress.clear()
	var shadow := _monster("shadow_3d")
	_ok(shadow.get("monster_id") == &"shadow", "the Shadow carries its own id (quests, the bestiary and Shadow Hunter read it)")
	shadow.queue_free()
	for n in 9:
		EventBus.combo_chain_landed.emit()
	EventBus.combo_chain_broken.emit()
	for n in 9:
		EventBus.combo_chain_landed.emit()
	_ok(not AchievementManager.is_unlocked(&"ach_07"), "ach_07 a broken chain starts the count again")
	EventBus.combo_chain_landed.emit()
	_ok(AchievementManager.is_unlocked(&"ach_07"), "ach_07 ten combo-3 chains in a row unlock Combo Master")
	CoinWallet.add(5000)
	_run_achievement_clock(1.5)
	_ok(AchievementManager.is_unlocked(&"ach_11"), "ach_11 5000 coins unlock Economist")
	InventoryManager.set("current_weight", 39.5)
	_run_achievement_clock(301.0)
	_ok(AchievementManager.is_unlocked(&"ach_08"), "ach_08 five minutes over 39 kg unlock Overloaded")
	InventoryManager.call("_recompute_weight")
	DistrictManager.current_district = "park"
	EventBus.player_detected.emit(&"crawler")
	AchievementManager._on_district_restored(&"park", 3)
	_ok(not AchievementManager.is_unlocked(&"ach_06"), "ach_06 being noticed in District 3 forfeits Quiet as a Mouse")
	AchievementManager._progress.erase("seen_park")
	AchievementManager._on_district_restored(&"park", 3)
	_ok(AchievementManager.is_unlocked(&"ach_06"), "ach_06 District 3 restored unnoticed unlocks it")
	DistrictManager.current_district = "school"
	EventBus.player_damaged.emit(5.0)
	AchievementManager._on_district_restored(&"school", 3)
	_ok(not AchievementManager.is_unlocked(&"ach_12"), "ach_12 damage in District 4 forfeits Without a Scratch")
	AchievementManager._progress.erase("hurt_school")
	AchievementManager._on_district_restored(&"school", 3)
	_ok(AchievementManager.is_unlocked(&"ach_12"), "ach_12 District 4 restored unhurt unlocks it")
	DistrictManager.current_district = "suburbs"
	for n in 5:
		EventBus.hallucination_heard.emit()
	_ok(AchievementManager.is_unlocked(&"ach_20"), "ach_20 five hallucinations unlock Who's There")
	ProgressTracker.time_played = 100.0
	GameManager.run_hardcore = true
	AchievementManager._on_game_won()
	GameManager.run_hardcore = false
	_ok(AchievementManager.is_unlocked(&"ach_16") and AchievementManager.is_unlocked(&"ach_18") and AchievementManager.is_unlocked(&"ach_13"), "ach_16 / ach_18 a fast hardcore win unlocks Speedrunner and Iron Man")
	var bed := Node3D.new()
	bed.set_script(load("res://scripts/gameplay/bed.gd"))
	add_child(bed)
	bed.global_position = _player.global_position + Vector3(0.0, 0.0, 3.0)
	_player.set("hp", 10.0)
	bed.call("interact", _player)
	await get_tree().create_timer(2.5).timeout
	_ok(AchievementManager.is_unlocked(&"ach_19") and float(_player.get("hp")) > 10.0, "ach_19 sleeping in the bed heals and unlocks Midsummer Night's Dream")
	bed.queue_free()
	ProgressTracker.from_dict({})

# ── the inventory screen (Tab) and the pause menu's new entries ─────────────
func _check_inventory_and_pause() -> void:
	_playing()
	InventoryManager.from_dict({})
	ProgressTracker.from_dict({})
	InventoryManager.try_add(&"battery", 2)
	InventoryManager.try_add(&"medkit", 1)
	UIManager.open(&"inventory")
	await get_tree().process_frame
	await get_tree().process_frame
	var ui: Control = UIManager._get_screen(&"inventory")
	_ok(ui != null and ui.visible, "V.5 the inventory screen opens")
	_ok(_item_cells(ui) == 2, "V.5 one cell per stack (%d)" % _item_cells(ui))
	_ok(ui._grid.get_child_count() == InventoryManager.slots.size(), "I1.1 the free slots of the pack are drawn as empty cells (%d of %d)" % [ui._grid.get_child_count(), InventoryManager.slots.size()])
	ui._on_filter(1)
	await get_tree().process_frame
	_ok(ui._grid.get_child_count() == 1, "I9.13 the Common filter leaves the one common stack of two, no empty cells (%d cells)" % ui._grid.get_child_count())
	ui._on_filter(0)
	await get_tree().process_frame
	_ok(_item_cells(ui) == 2, "I9.13 All shows every stack again (%d cells)" % _item_cells(ui))
	ui._on_sort(1)
	_ok(InventoryManager.slots[0]["item_id"] == &"medkit", "I9.8 sorting by weight puts the heaviest stack, the medkit, first (%s)" % InventoryManager.slots[0]["item_id"])
	var battery_slot := _slot_of(&"battery")
	ui._selected = battery_slot
	ui._refresh()
	await get_tree().process_frame
	var detail: PackedStringArray = []
	for label in ui._detail.find_children("*", "Label", true, false):
		detail.append((label as Label).text)
	var battery_count: int = int(InventoryManager.slots[battery_slot]["count"])
	var battery_weight: float = ItemDatabase.get_item(&"battery").weight
	_ok(detail.size() >= 4 and detail.has(LocalizationManager.tf("INV_ITEM_WEIGHT", [battery_weight * battery_count, battery_count])), "I9.2 the item detail shows name, rarity, weight and effect (%s)" % " | ".join(detail))
	_player.set("battery", 10.0)
	ui._on_use()
	await get_tree().process_frame
	_ok(float(_player.get("battery")) > 10.0 and InventoryManager.count_of(&"battery") == 1, "V.5 Use consumes one battery and recharges the light")
	ui._selected = _slot_of(&"medkit")
	ui._refresh()
	ui._on_drop()
	_ok(InventoryManager.count_of(&"medkit") == 1, "V.5 the first press of Drop only asks")
	ui._on_drop()
	_ok(InventoryManager.count_of(&"medkit") == 0, "V.5 the second press throws the stack away")
	UIManager.close(&"inventory")
	await get_tree().create_timer(0.25).timeout  # the screen fades out for 0.15 s
	_ok(not ui.visible, "V.5 the inventory screen closes")
	UIManager.open(&"pause")
	await get_tree().process_frame
	var pause: Control = UIManager._get_screen(&"pause")
	var texts: Array[String] = []
	for button in pause.find_children("*", "Button", true, false):
		texts.append((button as Button).text)
	for key in ["inventory", "SHOP_COINS", "CRAFT_UPGRADE", "PAUSE_SAVE_QUIT"]:
		_ok(texts.has(LocalizationManager.t(key)), "the pause menu offers %s" % key)
	UIManager.close(&"pause")

# ── I9.4: the workbench's Salvage tab takes a crafted item apart into half its parts ──
func _check_workbench_salvage() -> void:
	_playing()
	InventoryManager.from_dict({})
	InventoryManager.try_add(&"enhanced_battery", 1)
	UIManager.open(&"workbench")
	await get_tree().process_frame
	var bench: Control = UIManager._get_screen(&"workbench")
	bench._refresh_salvage()
	bench._select_salvage(_slot_of(&"enhanced_battery"))
	bench._do_salvage()
	var batteries := InventoryManager.count_of(&"battery")
	var cables := InventoryManager.count_of(&"cable")
	_ok(InventoryManager.count_of(&"enhanced_battery") == 0 and batteries == 1 and cables == 1,
		"I9.4 salvage: an enhanced battery taken apart returns half its parts (battery %d, cable %d, enhanced battery left %d)" % [batteries, cables, InventoryManager.count_of(&"enhanced_battery")])
	UIManager.close(&"workbench")
	InventoryManager.from_dict({})

# ── difficulty scales the monsters ──────────────────────────────────────────
func _check_difficulty() -> void:
	SettingsManager.set_difficulty(1)
	var normal := _monster("crawler_3d")
	var hp_normal: float = normal.max_hp
	var damage_normal: float = normal.attack_damage
	SettingsManager.set_difficulty(0)
	var easy := _monster("crawler_3d")
	SettingsManager.set_difficulty(2)
	var hard := _monster("crawler_3d")
	SettingsManager.set_difficulty(1)
	_ok(is_equal_approx(easy.max_hp, hp_normal * 0.7) and is_equal_approx(easy.attack_damage, damage_normal * 0.75), "difficulty Easy: monsters at 70%% health, 75%% damage (%.1f / %.1f)" % [easy.max_hp, easy.attack_damage])
	_ok(is_equal_approx(hard.max_hp, hp_normal * 1.3) and is_equal_approx(hard.attack_damage, damage_normal * 1.25), "difficulty Hard: monsters at 130%% health, 125%% damage (%.1f / %.1f)" % [hard.max_hp, hard.attack_damage])
	normal.queue_free()
	easy.queue_free()
	hard.queue_free()

# ── the settings screen reached from the main menu has a way back ───────────
func _check_settings_back() -> void:
	GameManager._change_state(GameManager.GameState.MENU)
	await get_tree().process_frame
	var overlay: Control = UIManager._cache.get(&"main_menu", null)
	_ok(overlay != null and overlay.visible, "MENU1 the menu state opens the main-menu screen")
	Routes.goto(Routes.SETTINGS)
	var reached := false
	for n in 50:
		await get_tree().create_timer(0.2).timeout
		var scene := get_tree().current_scene
		if scene != null and scene.scene_file_path == Routes.SETTINGS:
			reached = true
			break
	_ok(reached, "the Settings scene opens")
	if not reached:
		return
	var menu_screen: Control = UIManager._cache.get(&"main_menu", null)
	_ok(menu_screen == null or not menu_screen.visible, "MENU1 the main-menu screen is gone once Settings is the scene (it covered Settings, Difficulty and Credits)")
	await get_tree().create_timer(0.5).timeout
	var back: Button = null
	for button in get_tree().current_scene.find_children("*", "Button", true, false):
		if (button as Button).text == LocalizationManager.t("Back"):
			back = button
	_ok(back != null, "the Settings scene has a Back button")
	if back == null:
		return
	back.pressed.emit()
	var returned := false
	for n in 50:
		await get_tree().create_timer(0.2).timeout
		var scene := get_tree().current_scene
		if scene != null and scene.scene_file_path == Routes.MENU:
			returned = true
			break
	_ok(returned, "Back returns from Settings to the main menu")
	if returned:
		_release_stray_menu()

## Swap out any stray UI current_scene left by menu-navigation checks so
## subsequent gameplay checks run under a non-UI scene (matching real play).
func _release_stray_menu() -> void:
	if not is_inside_tree():
		return
	var tree := get_tree()
	var menu_node := tree.current_scene
	var host := Node.new()
	host.name = "CloseoutCheckHost"
	tree.root.add_child(host)
	tree.current_scene = host
	if is_instance_valid(menu_node) and menu_node != host:
		menu_node.queue_free()

# ── batch 2: the GDD roster table ───────────────────────────────────────────
## GDD 6.2: scene -> [health, damage] at Normal difficulty.
const GDD_ROSTER: Dictionary = {
	"shadow_3d": [30.0, 15.0], "crawler_3d": [50.0, 20.0], "watcher_3d": [80.0, 12.0], "hunter_3d": [120.0, 35.0],
	"destroyer_3d": [200.0, 25.0], "sharpshooter_3d": [60.0, 50.0], "brute_3d": [350.0, 30.0], "burner_3d": [90.0, 15.0],
	"rotter_3d": [140.0, 10.0], "hound_3d": [40.0, 18.0], "tvar_3d": [1200.0, 40.0], "boss_architect_3d": [800.0, 40.0],
	"starukha_3d": [60.0, 16.0],
}
## GDD 6.2 speed column: a multiple of the player's walk. The roster's own figures are rounded, so 0.45 m/s is the margin.
const GDD_SPEED: Dictionary = {
	"shadow_3d": 1.2, "crawler_3d": 1.5, "watcher_3d": 1.0, "hunter_3d": 0.9, "destroyer_3d": 0.7, "sharpshooter_3d": 0.6,
	"brute_3d": 0.5, "burner_3d": 1.0, "rotter_3d": 0.4, "hound_3d": 1.8, "tvar_3d": 1.0, "boss_architect_3d": 1.1,
	"starukha_3d": 1.5,
}
const SPEED_MARGIN: float = 0.45
const LOOT_ROLLS: int = 600

func _check_roster() -> void:
	SettingsManager.set_difficulty(1)
	var ng_hp: float = NewGamePlus.get_enemy_hp_multiplier() if NewGamePlus.is_ng_plus_active() else 1.0
	var ng_damage: float = NewGamePlus.get_enemy_damage_multiplier() if NewGamePlus.is_ng_plus_active() else 1.0
	for scene in GDD_ROSTER:
		var want: Array = GDD_ROSTER[scene]
		var monster := _monster(scene)
		var hp: float = monster.max_hp
		var damage: float = monster.attack_damage
		_ok(is_equal_approx(hp, float(want[0]) * ng_hp) and is_equal_approx(damage, float(want[1]) * ng_damage),
			"MN2 %s has the GDD health %.0f and damage %.0f (%.1f / %.1f)" % [scene, want[0], want[1], hp, damage])
		var walk := float((_player.get("stats") as Resource).get("walk_speed"))
		var want_speed: float = float(GDD_SPEED[scene]) * walk
		_ok(absf(monster.chase_speed - want_speed) <= SPEED_MARGIN,
			"MN2 %s chases at %.1f m/s, the GDD %.1fx of the %.1f m/s walk is %.1f" % [scene, monster.chase_speed, GDD_SPEED[scene], walk, want_speed])
		monster.queue_free()

# ── CT13 / CT6 / Crouch Input: the capsule, the ceiling, the swipe, the three modes ──
func _swipe(from: Vector2, by: Vector2, hold: float) -> void:
	var press := InputEventScreenTouch.new()
	press.index = 7
	press.pressed = true
	press.position = from
	_player._input(press)
	await get_tree().create_timer(hold).timeout
	var release := InputEventScreenTouch.new()
	release.index = 7
	release.pressed = false
	release.position = from + by
	_player._input(release)

func _check_crouch() -> void:
	_playing()
	SettingsManager.set_setting("crouch_input", 0)
	_player.set("gameplay_active", true)
	var body := _player.get_node("CollisionShape3D") as CollisionShape3D
	var capsule := body.shape as CapsuleShape3D
	_ok(is_equal_approx(capsule.height, 1.6), "CT13 the standing capsule is 1.6 m")
	var stood := float((_player.get("_fps_cam") as Node).get("fps_eye_height"))
	_player.set("_crouch_held", true)
	_player.set("_crouch_timer", 1.0)
	await get_tree().create_timer(0.5).timeout
	var cam: Variant = _player.get("_fps_cam")
	_ok(is_equal_approx(capsule.height, 1.2), "CT13 crouching shrinks the capsule to 1.2 m (%.2f)" % capsule.height)
	_ok(cam != null and float(cam.fps_eye_height) < minf(1.4, stood - 0.3), "CT13 crouching lowers the eye (%.2f)" % float(cam.fps_eye_height))
	var ceiling := StaticBody3D.new()
	var slab := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.0, 0.1, 2.0)
	slab.shape = box
	ceiling.add_child(slab)
	add_child(ceiling)
	ceiling.global_position = _player.global_position + Vector3(0.0, 0.6, 0.0)
	_player.set("_crouch_held", false)
	await get_tree().create_timer(0.4).timeout
	_ok(is_equal_approx(capsule.height, 1.2), "CT13 a low ceiling keeps the player crouched (%.2f)" % capsule.height)
	ceiling.queue_free()
	await get_tree().create_timer(0.4).timeout
	_ok(is_equal_approx(capsule.height, 1.6), "CT13 the player stands up once there is room (%.2f)" % capsule.height)
	# GDD 2.2, touch: a quick swipe down in the look zone toggles the crouch; a slow or short one does not
	var view := get_viewport().get_visible_rect().size
	var start := Vector2(view.x * 0.8, view.y * 0.3)
	await _swipe(start, Vector2(10.0, 200.0), 0.05)
	_ok(bool(_player.get("_crouch_toggled")), "CT6 a quick swipe down toggles the crouch")
	await _swipe(start, Vector2(10.0, 200.0), 0.05)
	_ok(not bool(_player.get("_crouch_toggled")), "CT6 a second swipe stands up")
	await _swipe(start, Vector2(10.0, 200.0), 0.6)
	_ok(not bool(_player.get("_crouch_toggled")), "CT6 a slow drag (a look) does not crouch")
	await _swipe(start, Vector2(10.0, 80.0), 0.05)
	_ok(not bool(_player.get("_crouch_toggled")), "CT6 a short swipe does not crouch")
	await _swipe(Vector2(view.x * 0.1, view.y * 0.3), Vector2(10.0, 200.0), 0.05)
	_ok(not bool(_player.get("_crouch_toggled")), "CT6 a swipe on the joystick side does not crouch")
	# Settings > Crouch Input
	SettingsManager.set_setting("crouch_input", 2)
	_player.set("_crouch_toggled", true)
	_ok(not _player._crouch_wanted(), "Crouch Input Disabled: nothing crouches the player")
	SettingsManager.set_setting("crouch_input", 1)
	_player.set("_crouch_toggled", false)
	_player.set("_crouch_held", true)
	_player.set("_crouch_timer", 0.0)
	_ok(_player._crouch_wanted(), "Crouch Input Button: the key crouches at once")
	SettingsManager.set_setting("crouch_input", 0)
	_ok(not _player._crouch_wanted(), "Crouch Input Long Press: a tap does not crouch")
	_player.set("_crouch_timer", 0.6)
	_ok(_player._crouch_wanted(), "Crouch Input Long Press: a hold crouches")
	_player.set("_crouch_held", false)
	_player.set("_crouch_timer", 0.0)

# ── MN4: a corpse drops loot 30% of the time (a part, a supply, or ammunition for the Sharpshooter) ──
func _check_loot() -> void:
	var crawler := _monster("crawler_3d")
	var scene: Node = crawler.get_parent()  # a drop lies beside its monster (CORRECTION_LOG 235)
	var before := scene.get_child_count()
	for n in LOOT_ROLLS:
		crawler._maybe_drop_loot()
	var drops := scene.get_children().slice(before)
	var want: float = BaseMonster.LOOT_CHANCE * NewGamePlus.get_loot_chance_multiplier()
	var share := float(drops.size()) / LOOT_ROLLS
	_ok(absf(share - want) < 0.08, "MN4 a corpse drops loot %.0f%% of the time (%d of %d)" % [want * 100.0, drops.size(), LOOT_ROLLS])
	var in_table := true
	for drop in drops:
		in_table = in_table and BaseMonster.LOOT_TABLE.has(drop.item_id)
		drop.queue_free()
	_ok(in_table, "MN4 every drop is a battery, a medkit or scrap")
	var sharp := _monster("sharpshooter_3d")
	before = scene.get_child_count()
	for n in 60:
		sharp._maybe_drop_loot()
	drops = scene.get_children().slice(before)
	var ammo := not drops.is_empty()
	for drop in drops:
		ammo = ammo and String(drop.scene_file_path).ends_with("ammo_pickup.tscn")
		drop.queue_free()
	_ok(ammo, "MN4 the Sharpshooter drops a box of rounds")
	crawler.queue_free()
	sharp.queue_free()

# ── MN6: the statuses a monster inflicts reach the player, and STUN holds the player in place ──
func _check_statuses() -> void:
	var fx: Node = _player.get("status_fx")
	var inflicted := {"crawler_3d": Status.BLEED, "hunter_3d": Status.BLEED, "destroyer_3d": Status.STUN,
		"burner_3d": Status.BURN, "rotter_3d": Status.POISON}
	for scene in inflicted:
		fx.active.clear()
		fx._immune.clear()
		var monster := _monster(scene)
		monster._inflict_statuses(_player)
		_ok(fx.is_active(inflicted[scene]), "MN6 a %s hit puts %s on the player" % [scene, Status.keys()[inflicted[scene]]])
		monster.queue_free()
	fx.active.clear()
	fx._immune.clear()
	_player.apply_status(Status.SLOW, 2.0, 0.0, 0.5)
	_ok(is_equal_approx(fx.speed_multiplier(), 0.5), "MN6 SLOW halves the player's speed")
	fx.active.clear()
	_player.apply_status(Status.STUN, 1.5)
	_ok(fx.speed_multiplier() == 0.0, "MN6 STUN holds the player in place")
	var hud := _main.get_node_or_null("HUD")
	await get_tree().create_timer(0.4).timeout
	_ok(hud._status_icons.has(Status.STUN), "H3.12 the status row shows the STUN icon")
	fx.active.clear()
	fx._immune.clear()
	await get_tree().create_timer(0.4).timeout
	_ok(not hud._status_icons.has(Status.STUN), "H3.12 the icon goes when the status ends")

# ── MN7: noise sends monsters to its source; Hounds and Hunters shout when they see the player ──
func _check_noise_and_pack() -> void:
	var hunter := _monster("hunter_3d")
	var near := _monster("hound_3d", FAR + Vector3(8.0, 0.0, 0.0))
	var far := _monster("crawler_3d", FAR + Vector3(40.0, 0.0, 0.0))
	for monster in [hunter, near, far]:
		monster._change_state(BaseMonster.State.PATROL)
	hunter._change_state(BaseMonster.State.CHASE)
	_ok(near.ai_state == BaseMonster.State.INVESTIGATE, "MN7 a Hunter that sees the player shouts: a Hound 8 m away comes to look")
	_ok(far.ai_state == BaseMonster.State.PATROL, "MN7 a monster 40 m away does not hear the shout")
	EventBus.noise_emitted.emit(Vector2(far.global_position.x, far.global_position.z), 22.0)
	_ok(far.ai_state == BaseMonster.State.INVESTIGATE, "MN7 a gunshot (22 m) sends the monster beside it to investigate")
	var lone := _monster("shadow_3d", FAR + Vector3(0.0, 0.0, -60.0))
	lone._change_state(BaseMonster.State.PATROL)
	EventBus.noise_emitted.emit(Vector2(FAR.x, FAR.z), 22.0)
	_ok(lone.ai_state == BaseMonster.State.PATROL, "MN7 a gunshot 60 m away is not heard")
	for monster in [hunter, near, far, lone]:
		monster.queue_free()

# ── settings that act: Auto-save, Button Size, Text Size, High Contrast ──────
func _check_settings_effects() -> void:
	_playing()
	var coins_before: int = CoinWallet.get_coins()
	CoinWallet.from_dict({"coins": 424242})
	_ok(CoinWallet.get_coins() == 424242, "Auto-save uses a guarded wallet balance")
	SettingsManager.set_setting("autosave", false)
	SaveSystem.autosave()
	var saved: Dictionary = SaveSystem._read_validated(SaveSystem.SAVE_PATH)
	_ok(not JSON.stringify(saved.get("wallet", {})).contains("424242"), "Auto-save off: the autosave writes nothing")
	SettingsManager.set_setting("autosave", true)
	SaveSystem.autosave()
	saved = SaveSystem._read_validated(SaveSystem.SAVE_PATH)
	_ok(JSON.stringify(saved.get("wallet", {})).contains("424242"), "Auto-save on: the autosave writes")
	CoinWallet.from_dict({"coins": coins_before})
	var hud := _main.get_node_or_null("HUD")
	SettingsManager.set_setting("button_size", 1.4)
	hud._apply_button_size()
	var cluster := hud.get_node("BottomRight") as Control
	_ok(is_equal_approx(cluster.scale.x, 1.4), "Button Size scales the touch buttons (%.2f)" % cluster.scale.x)
	SettingsManager.set_setting("button_size", 1.0)
	hud._apply_button_size()
	SettingsManager.set_setting("text_size", 2)
	_ok(is_equal_approx(get_tree().root.content_scale_factor, 1.15), "AC3 Text Size Large scales the whole UI (%.2f)" % get_tree().root.content_scale_factor)
	SettingsManager.set_setting("text_size", 1)
	_ok(is_equal_approx(get_tree().root.content_scale_factor, 1.0), "AC3 Text Size Medium is the normal scale")
	var tier_before: int = int(SettingsManager.get_setting("graphics_tier", 2))
	SettingsManager.set_setting("high_contrast", true)
	var env: Environment = SettingsManager._find_environment()
	env.adjustment_contrast = 1.1
	SettingsManager.set_graphics_tier(1 if tier_before != 1 else 2)
	await get_tree().create_timer(0.9).timeout
	_ok(env != null and is_equal_approx(env.adjustment_contrast, 1.3), "AC4 High Contrast survives a graphics tier change")
	SettingsManager.set_graphics_tier(tier_before)
	SettingsManager.set_setting("high_contrast", false)

# ── ST7: the statistics screen (4 tabs, 20+ rows) and the counters behind it ──
func _check_stats() -> void:
	var saved := ProgressTracker.to_dict()
	var forged := saved.duplicate(true)
	forged["shots"] = -5
	forged["distance"] = -1.0
	forged["kills_by"] = {"crawler": 4, "shadow": -2, "x".repeat(40): 9}
	ProgressTracker.from_dict(forged)
	_ok(ProgressTracker.shots == 0 and ProgressTracker.distance == 0.0, "ST7 forged counters are clamped")
	_ok(ProgressTracker.kills_by.size() == 1 and int(ProgressTracker.kills_by.get("crawler", 0)) == 4, "ST7 forged kill rows are dropped")
	ProgressTracker.from_dict(saved)
	ProgressTracker._on_kill(&"crawler")
	_ok(int(ProgressTracker.kills_by.get("crawler", 0)) >= 1, "ST7 a kill is counted by type")
	var made: int = ProgressTracker.crafted
	InventoryManager.from_dict({})
	InventoryManager.try_add(&"metal", 2)
	Logic.craft(Logic.find("lockpick"))
	_ok(ProgressTracker.crafted == made + 1, "ST7 crafting is counted")
	var stats := Control.new()
	stats.set_script(load("res://scripts/ui/stats_ui.gd"))
	add_child(stats)
	await get_tree().process_frame
	var tabs := stats.find_children("*", "TabContainer", true, false)[0] as TabContainer
	_ok(tabs.get_tab_count() == 4, "ST7 four tabs: Overall, Combat, Exploration, Collection")
	var rows := 0
	for tab in tabs.get_children():
		rows += tab.get_child(0).get_child_count()
	_ok(rows >= 20, "ST7 twenty or more rows (%d)" % rows)
	var texts: Array[String] = []
	for label in stats.find_children("*", "Label", true, false):
		texts.append((label as Label).text)
	_ok(texts.has(str(XpManager.get_level())) and texts.has(LocalizationManager.t("STATS_LEVEL")), "ST7 the level row shows the real level")
	stats.queue_free()

# ── E7.15 / E7.16: the bestiary detail names the danger, the habitat and the drops ──
func _check_bestiary() -> void:
	var enc := preload("res://scripts/ui/encyclopedia_ui.gd")
	var expected := {&"shadow": 0, &"watcher": 0, &"crawler": 1, &"hound": 1, &"hunter": 2, &"brute": 2, &"boss": 3, &"tvar": 3}
	for id in expected:
		var level: int = enc.danger_level(Encyclopedia.get_data(id))
		_ok(level == expected[id], "E7.15 %s danger is %s (%d)" % [id, enc.DANGER_KEYS[expected[id]], level])
	Encyclopedia.unlock(&"hunter")
	var ui := Control.new()
	ui.set_script(enc)
	add_child(ui)
	await get_tree().process_frame
	ui._open_detail(&"hunter")
	var texts: Array[String] = []
	for label in ui.find_children("*", "Label", true, false):
		texts.append((label as Label).text)
	for key in ["ENC_STAT_DANGER", "ENC_STAT_HABITAT", "ENC_STAT_LOOT"]:
		_ok(texts.has(LocalizationManager.t(key)), "E7.16 the detail has a %s row" % key)
	_ok(texts.has(LocalizationManager.t("DANGER_HIGH")), "E7.15 the Hunter reads High")
	_ok(texts.any(func(t: String) -> bool: return t.contains(LocalizationManager.name_for("DISTRICT_NAME_", &"park", "park"))), "E7.16 the Hunter's habitat names the park")
	ui.queue_free()

# ── H3.8 / AC7 hints and H3.14 the stamped log ───────────────────────────────
func _check_hints_and_log() -> void:
	_playing()
	var hud := _main.get_node_or_null("HUD")
	SettingsManager.set_setting("hints", true)
	hud._hints_shown.clear()
	hud._bat = 0.1
	hud._flashlight_on = true
	var bound: Array = hud._slot_items
	hud._slot_items = [&"battery"] + bound.filter(func(id: StringName) -> bool: return id != &"battery")
	var banner := get_tree().get_first_node_in_group(&"district_banner") as Control
	if banner != null:
		banner.visible = false  # a tip waits for the name of the district to go
	hud._poll_context_hints()
	_ok(hud.notice.text == (LocalizationManager.t("HUD_HINT_BATTERY_TOUCH") if hud.has_touch_ui() else LocalizationManager.tf("HUD_HINT_BATTERY", [1])), "H3.8 a fading light shows the battery hint with the slot the player bound")
	hud._slot_items = bound
	hud.notice.text = ""
	hud._hints_shown.clear()
	SettingsManager.set_setting("hints", false)
	hud._poll_context_hints()
	_ok(hud.notice.text == "", "AC7 Hints off: no hint")
	SettingsManager.set_setting("hints", true)
	NewGamePlus._active_modifiers = ["keepers_pact"]
	hud._poll_context_hints()
	_ok(hud.notice.text == "", "AC7 the Keeper's Pact silences the hints")
	NewGamePlus._active_modifiers = []
	hud._bat = 1.0
	hud.notice.text = ""
	EventBus.inventory_notice.emit("closeout probe")
	var toasts := _main.get_node("ToastManager")
	var last: Dictionary = toasts._history.back()
	_ok(String(last["text"]) == "closeout probe" and String(last["stamp"]).begins_with("["), "H3.14 the log keeps a pickup notice with its stamp (%s)" % last["stamp"])

# ── DL2: the daily reward grows with the streak ──────────────────────────────
func _check_daily() -> void:
	var m := DailyChallengeManager
	var table := {1: 1.0, 2: 1.0, 3: 1.5, 4: 1.5, 5: 2.0, 6: 2.0, 7: 3.0, 30: 3.0}
	var ok := true
	for days in table:
		ok = ok and _DailyChallenges.streak_multiplier(days) == table[days]
	_ok(ok, "DL2 the streak multiplier is x1.5 / x2 / x3 at 3 / 5 / 7 days")
	var streak_before: int = SaveSystem._daily_streak
	var last_before: int = SaveSystem._last_daily_time
	var done_before: bool = m._completed_today
	var day_before: int = m._last_completed_day
	var claim_before: Dictionary = SecurityVault.daily_receipt()
	SecurityVault._commit_profile({SecurityVault.DAILY_RECEIPT: {}}, {})  # no claim yet: the vault settles one a day
	m._completed_today = false
	m._last_completed_day = m._day - 1
	SaveSystem._daily_streak = 4
	SaveSystem._last_daily_time = int(Time.get_unix_time_from_system()) - 86400  # yesterday's claim: a claim of today would block this one (DLY4)
	var base: int = int(m.get_today().get("reward", 0))
	var coins: int = CoinWallet.get_coins()
	var progress_before: int = m._progress
	m._progress = int(m._today.get("target", 0))  # the vault pays a finished task only
	m._complete()
	m._progress = progress_before
	var bonus := 0
	for row in m._streak_rewards:
		if int(row.get("days", -1)) == 5:
			bonus += int(row.get("reward", 0))
	_ok(CoinWallet.get_coins() - coins == roundi(base * 2.0) + bonus, "DL2 the fifth day pays double (%d + %d)" % [roundi(base * 2.0), bonus])
	var persisted: Dictionary = SaveSystem._read_validated(SaveSystem.SAVE_PATH)
	_ok(FinalSource.same_json(persisted.get("wallet", {}), CoinWallet.to_dict()) and int(persisted.get("last_daily_time", 0)) == SaveSystem._last_daily_time, "DAILYSAVE1 the persisted claim includes its entire reward")
	var paid_wallet: Dictionary = CoinWallet.to_dict()
	m._complete()
	_ok(CoinWallet.to_dict() == paid_wallet, "DAILYSAVE2 an already claimed reward cannot pay twice")
	SaveSystem._daily_streak = streak_before
	SaveSystem._last_daily_time = last_before
	SecurityVault._commit_profile({SecurityVault.DAILY_RECEIPT: claim_before}, {})
	# _complete() also wrote "done today" with the progress it had; a later gate on the same profile reads that file
	m._completed_today = done_before
	m._last_completed_day = day_before
	m._save_state()

# ── the play-through's findings (docs/artifacts/rc15/playthrough_*.txt): a person's pace, solid ground, one dodge per
#    double tap, a light that comes back, the onboarding cards, the death screen ──
func _check_movement() -> void:
	_playing()
	_player.set("gameplay_active", true)
	_player.global_position = Vector3(-8.0, 1.0, -8.0)
	_player.rotation.y = 0.0
	await get_tree().create_timer(0.6).timeout
	var from := _player.global_position
	InputService.set_joy_active(true)
	InputService.set_joy_move_dir(Vector2(0.0, -1.0))
	await get_tree().create_timer(1.0).timeout
	InputService.set_joy_active(false)
	InputService.set_joy_move_dir(Vector2.ZERO)
	var camera := get_viewport().get_camera_3d()
	print("[closeout] note this headless run: active camera %s, first-person view %s" % [str(camera.get_path()) if camera != null else "none", _player.call("_is_fps_view")])
	var walked := Vector2(_player.global_position.x - from.x, _player.global_position.z - from.z).length()
	_ok(walked > 2.0 and walked < 3.6, "MV1 one second of the stick forward walks %.2f m (a person walks 1.4 to 3.5 m/s)" % walked)
	await get_tree().create_timer(0.4).timeout
	_player.global_position = Vector3(-8.0, 6.0, -8.0)
	_player.velocity = Vector3.ZERO
	await get_tree().create_timer(0.5).timeout
	var fell := 6.0 - _player.global_position.y
	_ok(fell > 0.9, "MV2 a fall gathers speed: %.2f m in half a second (g = 9.8 gives 1.2)" % fell)
	await get_tree().create_timer(1.2).timeout
	_ok(_player.is_on_floor(), "MV2 the fall ends on the ground (y %.2f)" % _player.global_position.y)
	var space := _player.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0.0, 5.0, 0.0), Vector3(0.0, -2.0, 0.0)))
	_ok(not hit.is_empty() and String(hit["collider"].name) == "GroundBody", "MV3 the block between four streets is floor (hit %s)" % [hit["collider"].name if not hit.is_empty() else "nothing"])
	var plan_mv3 := DistrictArchitect11.blueprint(DistrictManager.current_district)
	var expected_front_x: float = DistrictArchitect11.half_size(plan_mv3).x - 0.2
	hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(20.0, 8.0, 0.0), Vector3(expected_front_x + 12.0, 8.0, 0.0)))
	_ok(not hit.is_empty() and absf(float(hit["position"].x) - expected_front_x) < 0.5, "MV3 a wall stops the player at the building fronts (x %.1f, want %.1f)" % [float(hit["position"].x) if not hit.is_empty() else -1.0, expected_front_x])
	# one press is not a dodge; a press, a release and a press within the window is
	_player.set("stamina", 100.0)
	_player.set("_dodge_cooldown", 0.0)
	_player.set("_stun_timer", 0.0)
	_player.set("_tap_age", 99.0)
	_player.set("_tap_held", false)
	for n in 40:
		_player._track_dodge_tap(Vector2(0.0, -1.0), 0.016)
	_ok(is_equal_approx(float(_player.get("stamina")), 100.0), "MV4 holding a direction is not a dodge (stamina %.0f)" % float(_player.get("stamina")))
	for n in 2:
		_player._track_dodge_tap(Vector2.ZERO, 0.016)
		_player._track_dodge_tap(Vector2(0.0, -1.0), 0.016)
	_ok(float(_player.get("stamina")) < 100.0, "MV4 a quick second press after a release is a dodge (stamina %.0f)" % float(_player.get("stamina")))
	await get_tree().create_timer(1.0).timeout
	# the light that went out with the battery comes back with the next charge; a light put out by hand stays out
	_player.set("flashlight_enabled", true)
	_player.set("battery", 0.0)
	await get_tree().create_timer(0.3).timeout
	_ok(not bool(_player.get("flashlight_enabled")), "FL6 at 0% the light goes out")
	_player.add_battery(35.0)
	_ok(bool(_player.get("flashlight_enabled")), "FL6 a battery lights it again")
	_player.toggle_flashlight()
	_player.add_battery(10.0)
	_ok(not bool(_player.get("flashlight_enabled")), "FL6 a light switched off by hand stays off after a recharge")
	_player.toggle_flashlight()
	_player.set("battery", 100.0)

func _check_onboarding_and_death() -> void:
	var was: bool = SaveSystem.is_onboard_done()
	SaveSystem._onboard_done = false
	var cards := CanvasLayer.new()
	cards.set_script(load("res://scripts/ui/onboarding_overlay.gd"))
	add_child(cards)
	await get_tree().process_frame
	await get_tree().process_frame
	_ok(bool(cards.get("_showing")) and get_tree().paused, "ON1 a running game with no profile mark opens the onboarding cards and holds the game")
	var card := cards.find_children("*", "PanelContainer", true, false)[0] as Control
	var off_centre := (card.get_global_rect().get_center() - get_viewport().get_visible_rect().size / 2.0).length()
	_ok(off_centre < 8.0, "ON1 the card sits in the middle of the screen (%.0f px off)" % off_centre)
	for n in 7:
		cards._on_next()
	_ok(not bool(cards.get("_showing")) and not get_tree().paused and SaveSystem.is_onboard_done(), "ON1 seven cards later the game runs and the profile remembers")
	SaveSystem._onboard_done = was
	cards.queue_free()
	_playing()
	# the death screen: the cause, the time, the city and the documents
	var crawler := _monster("crawler_3d", _player.global_position + Vector3(1.0, 0.0, 0.0))
	_player.set("_damage_grace_timer", 0.0)
	_player.set("_iframes", 0.0)
	_player.take_damage(1.0, crawler.global_position)
	_ok(ProgressTracker.last_hit_by == &"crawler", "CB4 a hit remembers the monster that landed it (%s)" % ProgressTracker.last_hit_by)
	var screen := Control.new()
	screen.set_script(load("res://scripts/ui/death_screen.gd"))
	add_child(screen)
	await get_tree().process_frame
	var lines: Array[String] = []
	for label in screen.find_children("*", "Label", true, false):
		lines.append((label as Label).text)
	var all := "\n".join(lines)
	_ok(all.contains(LocalizationManager.name_for("MONSTER_", &"crawler", "Crawler")), "CB4 the death screen names the monster")
	for key in ["DEATH_TIME", "DEATH_DISTRICTS", "DEATH_DOCS"]:
		_ok(all.contains(LocalizationManager.t(key).split("%")[0].strip_edges()), "CB4 the death screen shows %s" % key)
	screen.queue_free()
	crawler.queue_free()
	ProgressTracker.last_hit_by = &""

# ── the play-through's shop finding (docs/stills/playthrough/A06_shop.png): the card was empty and Buy took coins and gave nothing ──
func _shop_owned_count() -> int:
	var owned := 0
	for kind in [ShopItem.Kind.UPGRADE, ShopItem.Kind.SKIN, ShopItem.Kind.BUNDLE]:
		for it in ShopService.catalog_by_kind(kind):
			owned += int(ShopService.is_owned((it as ShopItem).id))
	return owned

func _check_shop() -> void:
	_playing()
	var screens := _main.get_node_or_null("Screens")
	_ok(screens != null, "SH1 the game scene carries the Screens layer")
	if screens == null:
		return
	CoinWallet.spend_clamped(CoinWallet.get_coins())
	screens.show_screen("Shop")
	await get_tree().process_frame
	var tabs := screens.find_child("ShopTabs", true, false) as Control
	_ok(tabs != null and tabs.get_child_count() == 3, "SH1 the Shop carries three tabs (%s)" % ("none" if tabs == null else str(tabs.get_child_count())))
	var want := 0
	for tab_index in range(3):
		want += (screens.call("_shop_tab_items", tab_index) as Array).size()
	var cards := 0
	for tab_index in range(3):
		screens.call("_on_shop_tab", tab_index)
		await get_tree().process_frame
		var tab_grid := screens.find_child("ShopGrid", true, false) as GridContainer
		cards += tab_grid.get_child_count() if tab_grid != null else 0
	_ok(want > 0 and cards == want, "SH1 the three tabs show every catalog item (%d cards of %d)" % [cards, want])
	screens.call("_on_shop_tab", 0)
	await get_tree().process_frame
	var grid := screens.find_child("ShopGrid", true, false) as GridContainer
	if grid == null or grid.get_child_count() == 0:
		return
	await get_tree().process_frame
	var close_button := ((screens.get("_screen_data") as Dictionary)["Shop"] as Dictionary)["close_btn"] as Button
	var lowest := 0.0
	for c in grid.get_children():
		lowest = maxf(lowest, (c as Control).get_global_rect().end.y)
	# Since the cards grow to their content (rc16 F1) the seven cards scroll: the scroll area clips them above the Close button, and its range
	# must reach the last row (CORRECTION_LOG 149).
	var scroll := grid.get_parent() as ScrollContainer
	var view_end := scroll.get_global_rect().end.y if scroll != null else INF
	var bar := scroll.get_v_scroll_bar() if scroll != null else null
	var reach := bar.max_value - bar.page if bar != null else 0.0
	_ok(view_end <= close_button.get_global_rect().position.y, "SH1 the rows scroll in an area that ends above the Close button (%.0f <= %.0f)" % [view_end, close_button.get_global_rect().position.y])
	_ok(reach + 0.5 >= lowest - view_end, "SH1 the scroll reaches the last row (range %.0f px, rows end %.0f px below the area)" % [reach, lowest - view_end])
	var biggest := 0.0
	for icon in grid.find_children("*", "TextureRect", true, false):
		biggest = maxf(biggest, (icon as Control).size.x)
	_ok(biggest > 0.0 and biggest <= 112.0, "SH1 the pack icons fit their 112 px bay (%.0f px, 128 when the size was lost)" % biggest)
	var buy := grid.get_child(0).find_children("*", "Button", true, false)[0] as Button
	var owned_before := _shop_owned_count()
	buy.pressed.emit()
	_ok(_shop_owned_count() == owned_before and buy.disabled and CoinWallet.get_coins() == 0, "SH1 Buy with an empty wallet is off and buys nothing")
	CoinWallet.add(5000)
	var coins_before := CoinWallet.get_coins()
	buy.pressed.emit()
	_ok(_shop_owned_count() > owned_before and CoinWallet.get_coins() < coins_before and buy.disabled, "SH1 Buy with coins grants the item, spends the price and marks the card (coins %d -> %d)" % [coins_before, CoinWallet.get_coins()])
	var header := screens.find_child("ShopCoinHeader", true, false) as Label
	_ok(header != null and header.text.ends_with(str(CoinWallet.get_coins())), "SH1 the coin header follows the wallet (%s)" % [header.text if header != null else "none"])
	screens.hide_all()
	ShopService.from_dict({})
	UpgradeSystem.reset()
	CoinWallet.spend_clamped(CoinWallet.get_coins())

# ── the play-through's ghost map: MapController built a second city map in the root, and Close, Travel and K closed
#    only one of the two ──
func _city_maps() -> Array[Control]:
	var maps: Array[Control] = []
	for n in get_tree().root.find_children("*", "Control", true, false):
		var script: Script = (n as Control).get_script()
		if script != null and script.resource_path == "res://scripts/ui/city_map.gd":
			maps.append(n as Control)
	return maps

func _check_map() -> void:
	_playing()
	UIManager.open(&"city_map")
	await get_tree().process_frame
	var paths: Array[String] = []
	for m in _city_maps():
		paths.append(str(m.get_path()))
	_ok(paths.size() == 1, "MAP1 one city map exists once K opens it (%d: %s)" % [paths.size(), ", ".join(paths)])
	UIManager.close(&"city_map")
	await get_tree().create_timer(0.25).timeout  # the screen fades out for 0.15 s
	var shown := 0
	for m in _city_maps():
		shown += int(m.is_visible_in_tree())
	_ok(shown == 0, "MAP1 closing it leaves no map on screen (%d visible)" % shown)

# ── the play-through's flip to English after a retry: a fresh profile's settings said "en" whatever the screen showed ──
func _check_language_survives_a_save() -> void:
	var shown: String = LocalizationManager.current_lang
	var other := "ru" if shown != "ru" else "en"
	LocalizationManager.set_language(other)
	_ok(SettingsManager.to_dict()["language"] == other, "LANG1 a save written while the game shows %s carries %s (not the settings default)" % [other, SettingsManager.to_dict()["language"]])
	SettingsManager.save_to_cfg()
	var cfg := ConfigFile.new()
	cfg.load(SettingsManager.CFG_PATH)
	_ok(cfg.get_value("game", "language", "") == other, "LANG1 the settings file carries it too (%s)" % cfg.get_value("game", "language", ""))
	LocalizationManager.set_language(shown)

# ── the play-through's HUD frame: the LOG button of the message log sat on the first label of the stat panel ──
func _check_hud_corner() -> void:
	_playing()
	await get_tree().process_frame
	var log_button := get_tree().root.find_child("LogToggle", true, false) as Button
	var corner := _main.get_node("HUD").get_node("TopLeft") as Control
	_ok(log_button != null and log_button.is_visible_in_tree(), "HUD1 the message-log button is on screen")
	if log_button == null:
		return
	var covered: Array[String] = []
	for c in corner.find_children("*", "Control", true, false):
		var control := c as Control
		if control.is_visible_in_tree() and control.get_global_rect().intersects(log_button.get_global_rect()):
			covered.append(String(control.name))
	_ok(covered.is_empty(), "HUD1 the message-log button covers nothing in the stat panel (%s)" % ", ".join(covered))
	# the touch Map button sits beside it: it too must cover no row of the panel, nor the LOG button
	var map_button := _main.get_node("HUD").get_node_or_null("MapButton") as Control
	var map_hits: Array[String] = []
	for c in corner.find_children("*", "Control", true, false) + [log_button]:
		if map_button != null and (c as Control).get_global_rect().intersects(map_button.get_global_rect()):
			map_hits.append(String((c as Control).name))
	_ok(map_button != null and map_hits.is_empty(), "HUD1b the touch Map button covers neither the stat panel nor the LOG button (%s)" % ", ".join(map_hits))
	# the interact key behind an open screen belongs to that screen: the thing in reach (a generator, the workbench) is not used
	var interactor := get_tree().root.find_child("Interactor", true, false)
	var behind_screen: int = -1
	var stand_in := Node3D.new()
	var probe := GDScript.new()
	probe.source_code = "extends Node3D\nvar used := 0\nfunc can_interact() -> bool:\n\treturn true\nfunc interact() -> void:\n\tused += 1\n"
	probe.reload()
	stand_in.set_script(probe)
	add_child(stand_in)
	if interactor != null:
		interactor.set("_target", stand_in)
		UIManager.open(&"workbench")
		interactor.call("_on_interact_requested")
		behind_screen = int(stand_in.get("used"))
		UIManager.close(&"workbench")
		interactor.set("_target", stand_in)
		interactor.call("_on_interact_requested")
	_ok(behind_screen == 0 and int(stand_in.get("used")) == 1, "INT1 the interact key behind an open workbench uses nothing in reach; with it closed it does (%d then %d)" % [behind_screen, int(stand_in.get("used"))])
	stand_in.queue_free()

# ── the play-through's Retry: the respawn (half health, the battery it died with) went to the dead player of the scene
#    being left, and the reloaded scene started with full health and a full battery ──
func _check_respawn_waits_for_the_new_player() -> void:
	var stand_in := GDScript.new()
	stand_in.source_code = "extends Node
var hp := 0.0
var battery := 100.0
var battery_max := 100.0
var stats = null
"
	stand_in.reload()
	var dead := Node.new()
	dead.set_script(stand_in)
	var fresh := Node.new()
	fresh.set_script(stand_in)
	fresh.set("hp", 100.0)
	GameManager._respawn_battery = 37.0
	GameManager.apply_pending_respawn(dead)
	_ok(GameManager._respawn_battery == 37.0 and float(dead.get("hp")) == 0.0, "RESP1 the dead player of the scene being left does not take the respawn")
	GameManager.apply_pending_respawn(fresh)
	_ok(is_equal_approx(float(fresh.get("hp")), 50.0) and is_equal_approx(float(fresh.get("battery")), 37.0) and GameManager._respawn_battery < 0.0,
		"RESP1 the new player respawns at half health with the battery it died with (hp %.0f, battery %.0f)" % [fresh.get("hp"), fresh.get("battery")])
	dead.free()
	fresh.free()

# ── GDD 10: health, stamina and the battery are saved ──
func _check_vitals_are_saved() -> void:
	_playing()
	_player.set("hp", 61.0)
	_player.set("stamina", 42.0)
	_player.set("battery", 33.0)
	var pose: Dictionary = _player.call("checkpoint_pose")
	SaveSystem.save_all()
	_player.rotation.y += 0.4
	_player.set("flashlight_enabled", not pose.beam_on)
	_player.set("hp", 100.0)
	_player.set("stamina", 100.0)
	_player.set("battery", 100.0)
	_ok(SaveSystem.load_all(), "SV2 the file just written loads")
	SaveSystem.apply_pending_vitals(_player)
	_ok(is_equal_approx(float(_player.get("hp")), 61.0) and is_equal_approx(float(_player.get("stamina")), 42.0) and is_equal_approx(float(_player.get("battery")), 33.0),
		"SV2 health, stamina and battery come back from the save (%.0f / %.0f / %.0f)" % [_player.get("hp"), _player.get("stamina"), _player.get("battery")])
	_ok(SaveSystem._parse_vitals({"hp": NAN, "stamina": 1.0, "battery": 1.0}).is_empty() and SaveSystem._parse_vitals({"hp": "full", "stamina": 1.0, "battery": 1.0}).is_empty() and SaveSystem._parse_vitals(null).is_empty(),
		"SV2 a block with a non-number, a NaN or no dictionary is dropped")
	var loaded: Dictionary = _player.call("checkpoint_pose")
	_ok(absf(angle_difference(float(pose.yaw), float(loaded.yaw))) < 0.001 and is_equal_approx(float(pose.pitch), float(loaded.pitch)) and loaded.beam_on == pose.beam_on and loaded.crouched == pose.crouched,
		"SV2 Continue restores the camera, flashlight and stance")
	_ok(SaveSystem._parse_vitals({"hp": 1, "battery": 1, "stamina": 1, "yaw": INF}).is_empty() and SaveSystem._parse_vitals({"hp": 1, "battery": 1, "stamina": 1, "beam_on": "false"}).is_empty(),
		"SV2 invalid angles and non-boolean switches cannot be applied")
	var forged: Dictionary = SaveSystem._parse_vitals({"hp": 1e9, "stamina": -4.0, "battery": 5.0})
	_ok(forged == {"hp": SaveSystem.MAX_VITAL, "stamina": 0.0, "battery": 5.0}, "SV2 a forged number is clamped (%s)" % str(forged))
	_player.set("hp", 0.0)
	SaveSystem.save_all()
	SaveSystem.load_all()
	_ok(SaveSystem._pending_vitals.is_empty(), "SV2 a dead player saves no vitals (Continue would bring back 0 health)")
	_player.set("hp", 100.0)
	_player.set("stamina", 100.0)
	_player.set("battery", 100.0)
	SaveSystem.save_all()

# ── a person recovers in peace, not in a fight (it was 18 HP/s at every moment) ──
func _check_regeneration_waits_for_peace() -> void:
	_playing()
	_player.set("_damage_grace_timer", 0.0)
	_player.set("_iframes", 0.0)
	_player.set("hp", 50.0)
	_player.set("_since_hurt", 99.0)
	# A rendering hitch can consume a whole idle timer but Godot caps
	# physics catch-up. Measure the same game seconds as the regen ticks.
	await get_tree().create_timer(1.0, false, true).timeout
	if not is_inside_tree() or not is_instance_valid(_player):
		return
	var resting := float(_player.get("hp"))
	# Since Cycle 49 only a badly hurt player recovers, slowly and never past a quarter: medkits do the rest.
	_player.set("hp", 20.0)
	await get_tree().create_timer(1.0, false, true).timeout
	if not is_inside_tree() or not is_instance_valid(_player):
		return
	var weak := float(_player.get("hp"))
	_ok(is_equal_approx(resting, 50.0) and weak >= 20.15 and weak < 20.35, "HP1 in peace only low health comes back, and slowly (50 stays %.1f, 20 becomes %.2f in a second)" % [resting, weak])
	_player.set("hp", 50.0)
	_player.take_damage(10.0, Vector3.ZERO)
	await get_tree().create_timer(2.0, false, true).timeout
	if not is_inside_tree() or not is_instance_valid(_player):
		return
	var fighting := float(_player.get("hp"))
	_ok(fighting <= 40.0, "HP1 two seconds after a hit nothing has come back (%.1f)" % fighting)
	_player.set("hp", 100.0)

# ── the play-through's New Game+ frame: five scenes had their anchors in the node header, where the engine ignores them ──
func _check_scene_screens_fill_the_window() -> void:
	_playing()
	var window := get_viewport().get_visible_rect().size
	UIManager.open(&"new_game_plus")
	await get_tree().process_frame
	await get_tree().process_frame
	var ngp: Control = UIManager._cache.get(&"new_game_plus", null)
	var rect := ngp.get_global_rect() if ngp != null else Rect2()
	_ok(ngp != null and ngp.visible and rect.size.is_equal_approx(window) and rect.position.length() < 1.0,
		"SCR1 the New Game+ screen covers the window (%s of %s at %s)" % [rect.size, window, rect.position])
	var column := ngp.find_child("VBoxContainer", true, false) as Control
	_ok(column != null and absf(column.get_global_rect().get_center().x - window.x / 2.0) < 4.0 and column.size.x <= 600.0,
		"SCR1 the New Game+ column is centred and no wider than 600 px (%s at %s)" % [column.size.x if column != null else -1.0, column.get_global_rect().get_center().x if column != null else -1.0])
	ngp.set("_activated_this_visit", true)
	UIManager.close(&"new_game_plus")
	UIManager.open(&"new_game_plus")
	await get_tree().process_frame
	_ok(not bool(ngp.get("_activated_this_visit")), "SCR1 the cached New Game+ screen starts every visit fresh")
	UIManager.close(&"new_game_plus")
	# the skill tree: reachable from a fresh game with the T key (it toggled itself, so it never opened), then centred
	_ok(UIManager._cache.get(&"skill_tree", null) == null, "SCR1 the skill tree has not been opened yet")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_T
	key.keycode = KEY_T
	key.pressed = true
	Input.parse_input_event(key)
	await get_tree().process_frame
	await get_tree().process_frame
	var tree: Control = UIManager._cache.get(&"skill_tree", null)
	_ok(tree != null and tree.visible, "SCR1 the T key opens the skill tree from a fresh game")
	if tree != null:
		var tree_rect := tree.get_global_rect()
		_ok(tree_rect.size.is_equal_approx(window) and tree_rect.position.length() < 1.0, "SCR1 the skill tree covers the window (%s at %s)" % [tree_rect.size, tree_rect.position])
		var branch_tabs := tree.find_children("*", "TabContainer", true, false)[0] as Control
		_ok(branch_tabs.size.y > 200.0, "SCR1 the branch tabs have room for the skills (%.0f px tall; the tab bar alone is about 30)" % branch_tabs.size.y)
	UIManager.close(&"skill_tree")
	key.pressed = false
	Input.parse_input_event(key)

# ── the play-through's V11 frame was the death screen: the Architect's last beam killed the player behind the victory screen ──
func _check_victory_is_final() -> void:
	_playing()
	var ball := Node3D.new()
	ball.add_to_group("boss_hazard")
	add_child(ball)
	var boss := _monster("boss_architect_3d")
	boss.call("_clear_hazards")
	await get_tree().process_frame
	_ok(not is_instance_valid(ball) or ball.is_queued_for_deletion(), "WIN1 what the Architect threw does not outlive him")
	boss.queue_free()
	_playing()
	GameManager._change_state(GameManager.GameState.WIN)
	_player.set("hp", 5.0)
	_player.set("_damage_grace_timer", 0.0)
	_player.set("_iframes", 0.0)
	_player.take_damage(50.0, Vector3.ZERO)
	_ok(is_equal_approx(float(_player.get("hp")), 5.0), "WIN1 after the victory a hit takes no health (%.0f)" % float(_player.get("hp")))
	GameManager.trigger_death()
	_ok(GameManager.is_win(), "WIN1 a death after the win leaves the win (state %d)" % GameManager.current_state)
	_playing()
	GameManager._change_state(GameManager.GameState.PLAYING)
	_player.set("hp", 100.0)

# ── the breaker's B2: a district was flagged looted when its items SPAWNED, so what lay on the street when the player died
#    or quit (repair parts included) never came back ──
func _items_in(root: Node) -> Array[Node]:
	var found: Array[Node] = []
	for n in root.get_children():
		if n.is_in_group("pickups"):
			found.append(n)
	return found

func _check_loot_survives_a_rebuild() -> void:
	_playing()
	var taken_before: Dictionary = ProgressTracker._loot_taken.duplicate()
	var pack_before: Dictionary = InventoryManager.to_dict()
	ProgressTracker._loot_taken.clear()
	var first := Node3D.new()
	add_child(first)
	DistrictLoot.populate(first, &"suburbs")
	var all := _items_in(first).size()
	var one := _items_in(first)[0]
	var key: String = one.loot_key
	one._on_body_entered(_player)
	first.queue_free()
	await get_tree().process_frame
	var second := Node3D.new()
	add_child(second)
	DistrictLoot.populate(second, &"suburbs")
	var left := _items_in(second).size()
	_ok(all > 3 and left == all - 1, "LOOT2 a rebuilt district lays out what was left on the street (%d of %d, one picked up)" % [left, all])
	_ok(key != "" and ProgressTracker.is_loot_taken(key), "LOOT2 the item that was picked up is the one that stays gone (%s)" % key)
	var third := Node3D.new()
	add_child(third)
	DistrictLoot.populate(third, &"suburbs")
	_ok(_items_in(third).size() == left, "LOOT2 a third visit changes nothing (%d)" % _items_in(third).size())
	second.queue_free()
	third.queue_free()
	ProgressTracker._loot_taken = taken_before
	InventoryManager.from_dict(pack_before)

# ── the breaker's B1: the finale was armed by the moment the last district was restored, so a game loaded with all eleven
#    FULL never met the Architect; and the flag outlived a new game ──
func _check_finale_follows_the_grid() -> void:
	_playing()
	var grid_before: Dictionary = PowerGrid.to_dict()
	var triggered_before: bool = FinaleDirector._triggered
	FinaleDirector._triggered = false
	for district in PowerGrid.all_districts():
		district.stage = DistrictData.Stage.FULL
	FinaleDirector._on_district_entered(&"power_station")
	_ok(FinaleDirector._triggered, "FIN1 a loaded game with every district FULL starts the final night when its player enters the power station")
	FinaleDirector._triggered = false
	PowerGrid.reset()
	FinaleDirector._on_district_entered(&"power_station")
	_ok(not FinaleDirector._triggered, "FIN1 a new game (all DARK) does not")
	FinaleDirector._triggered = true
	FinaleDirector._on_game_started()
	_ok(not FinaleDirector._triggered, "FIN1 a new run clears the announcement flag")
	PowerGrid.from_dict(grid_before)
	FinaleDirector._triggered = triggered_before
	FinaleDirector._spawn_retries = FinaleDirector.MAX_SPAWN_RETRIES + 1  # this run is in the suburbs: the boss would only wait for a rebuild

# ── the breaker's B3: Difficulty > a pick started a new game and wiped the save, with no question ──
func _check_difficulty_pick_is_a_setting() -> void:
	CoinWallet.add(777)
	var coins := CoinWallet.get_coins()
	var screen := (load(Routes.DIFFICULTY) as PackedScene).instantiate() as Control
	add_child(screen)
	await get_tree().process_frame
	screen.call("_pick", 2)
	await get_tree().process_frame
	var picked: int = int(SettingsManager.get_setting("difficulty", -1))
	_ok(picked == 2, "DIFF1 a pick sets the difficulty (%d)" % picked)
	_ok(CoinWallet.get_coins() == coins and not GameManager.is_playing(), "DIFF1 and starts nothing: the wallet is kept (%d of %d) and the game is not running" % [CoinWallet.get_coins(), coins])
	SettingsManager.set_difficulty(1)
	screen.queue_free()
	if is_inside_tree() and Routes.is_changing():
		await get_tree().process_frame
	_release_stray_menu()

# ── the breaker's B4: the slots the skill added vanished on every load, and so did the items in them ──
func _check_bigger_pack_survives_a_load() -> void:
	var pack_before: Dictionary = InventoryManager.to_dict()
	var base: int = InventoryManager.slots.size()
	InventoryManager.add_slots(5)
	InventoryManager.slots[base + 2] = {"item_id": &"battery", "count": 2}
	var saved: Dictionary = InventoryManager.to_dict()
	InventoryManager.from_dict(saved)
	_ok(InventoryManager.slots.size() == base + 5, "INV2 a pack grown by the skill is as big after a load (%d of %d)" % [InventoryManager.slots.size(), base + 5])
	_ok(InventoryManager.slots[base + 2] != null and InventoryManager.slots[base + 2]["item_id"] == &"battery", "INV2 the item in an extra slot is still there")
	var forged: Dictionary = {"slots": []}
	for i in 500:
		forged["slots"].append(null)
	InventoryManager.from_dict(forged)
	_ok(InventoryManager.slots.size() <= InventoryManager.MAX_SAVED_SLOTS, "INV2 a file cannot ask for 500 slots (%d)" % InventoryManager.slots.size())
	InventoryManager.from_dict(pack_before)

# ── the breaker's B5: Hardcore was read live, so the toggle could cancel the wipe or buy Iron Man ──
func _check_hardcore_belongs_to_the_run() -> void:
	GameManager._change_state(GameManager.GameState.PLAYING)
	var screen := Control.new()
	screen.set_script(load("res://scripts/ui/settings_screen.gd"))
	add_child(screen)
	await get_tree().process_frame
	var box: CheckBox = null
	for row in screen.find_children("*", "HBoxContainer", true, false):
		var kids := row.get_children()
		if kids.size() == 2 and kids[0] is Label and (kids[0] as Label).text == LocalizationManager.t("Hardcore Mode") and kids[1] is CheckBox:
			box = kids[1] as CheckBox
	_ok(box != null and box.disabled, "HC1 in a running game the Hardcore box cannot be changed")
	var import_button: Button = null
	for b in screen.find_children("*", "Button", true, false):
		if (b as Button).text == LocalizationManager.t("Import Save"):
			import_button = b as Button
	_ok(import_button != null and import_button.disabled, "HC1 nor can a save be imported under a running world")
	screen.queue_free()
	SaveSystem.save_all()
	SettingsManager.set_setting("hardcore", true)
	GameManager.run_hardcore = false
	GameManager.trigger_death()
	_ok(SaveSystem.has_save(), "HC1 ticking Hardcore in the middle of a run does not make its death delete the save")
	GameManager._change_state(GameManager.GameState.PLAYING)
	GameManager.run_hardcore = true
	SettingsManager.set_setting("hardcore", false)
	PuzzleSystem._solved["fuse_substation"] = true
	GameManager.trigger_death()
	_ok(not SaveSystem.has_save(), "HC1 unticking it in the middle of a hardcore run does not cancel the wipe")
	_ok(not PuzzleSystem.is_solved("fuse_substation"), "PUZ1 the wipe (a new game) clears the solved puzzles")
	GameManager.run_hardcore = false
	# the breaker's E9: a dead player kept walking behind the death screen
	GameManager._change_state(GameManager.GameState.PLAYING)
	_player.set("gameplay_active", true)
	_player.set("hp", 5.0)
	_player.set("_damage_grace_timer", 0.0)
	_player.set("_iframes", 0.0)
	_player.take_damage(12.0, Vector3.ZERO)
	_ok(not bool(_player.get("gameplay_active")), "DEAD1 a lethal hit takes the controls away")
	var deaths_after_the_first := ProgressTracker.deaths
	_player.set("_damage_grace_timer", 0.0)
	_player.take_damage(12.0, Vector3.ZERO)
	_ok(ProgressTracker.deaths == deaths_after_the_first, "DEAD1 a hit on a dead player is not a second death (%d, was %d)" % [ProgressTracker.deaths, deaths_after_the_first])
	var from := _player.global_position
	InputService.set_joy_active(true)
	InputService.set_joy_move_dir(Vector2(0.0, -1.0))
	await get_tree().create_timer(0.6).timeout
	InputService.set_joy_active(false)
	InputService.set_joy_move_dir(Vector2.ZERO)
	var drift := Vector2(_player.global_position.x - from.x, _player.global_position.z - from.z).length()
	_ok(drift < 0.2, "DEAD1 the dead player does not walk (%.2f m in 0.6 s of the stick)" % drift)
	# The next checks use this player again, and the game ends any run whose player stands at 0 health.
	_player.set("hp", 100.0)

# ── the breaker's E7: a Continue overwrote the preferences chosen in the menu with the save's, and nothing but the
#    Difficulty screen wrote the config file, so a relaunch lost the rest ──
func _check_settings_persist_and_survive_a_continue() -> void:
	var master_before: float = SettingsManager.get_volume("Master")
	var size_before: Variant = SettingsManager.get_setting("text_size", 1)
	SettingsManager.set_volume("Master", 0.37)
	SettingsManager.set_setting("text_size", 2)
	await get_tree().create_timer(SettingsManager.SAVE_DELAY_SEC + 0.4).timeout
	var cfg := ConfigFile.new()
	cfg.load(SettingsManager.CFG_PATH)
	var written: Dictionary = cfg.get_value("game", "settings", {})
	var volumes: Dictionary = cfg.get_value("audio", "volumes", {})
	_ok(int(written.get("text_size", -1)) == 2 and is_equal_approx(float(volumes.get("Master", -1.0)), 0.37), "SET1 a change in the Settings screen reaches the config file by itself (text size %s, Master %s)" % [written.get("text_size"), volumes.get("Master")])
	var day_of_the_save := {"volumes": {"Master": 1.0}, "settings": {"difficulty": 2, "hardcore": true, "text_size": 0}}
	SettingsManager.apply_run_settings(day_of_the_save)
	_ok(is_equal_approx(SettingsManager.get_volume("Master"), 0.37) and int(SettingsManager.get_setting("text_size", -1)) == 2,
		"SET1 a game file does not overwrite this device's volume or text size")
	_ok(int(SettingsManager.get_setting("difficulty", -1)) == 2 and bool(SettingsManager.get_setting("hardcore", false)), "SET1 it does put back the run's own rules (difficulty, hardcore)")
	SettingsManager.set_setting("hardcore", false)
	SettingsManager.set_difficulty(1)
	SettingsManager.set_volume("Master", master_before)
	SettingsManager.set_setting("text_size", size_before)

# ── the breaker's E2: a solved puzzle was neither saved nor cleared by a new game ──
func _check_solved_puzzles_are_saved() -> void:
	var before: Dictionary = PuzzleSystem.to_dict()
	PuzzleSystem.reset()
	PuzzleSystem._solved["fuse_substation"] = true
	var saved: Dictionary = PuzzleSystem.to_dict()
	PuzzleSystem.reset()
	PuzzleSystem.from_dict(saved)
	_ok(PuzzleSystem.is_solved("fuse_substation"), "PUZ1 a solved puzzle is still solved after a save and a load")
	PuzzleSystem.from_dict({"solved": ["not_a_puzzle", "fuse_substation"]})
	_ok(PuzzleSystem.get_solved_count() == 1, "PUZ1 a forged puzzle id is ignored (%d solved)" % PuzzleSystem.get_solved_count())
	PuzzleSystem.from_dict(before)

# ── the breaker's E3 and E4: the shop's backpack slots grew the pack only at the next load, and the four blueprints lying
#    in the districts named upgrades that do not exist ──
func _check_blueprints_and_the_shop_grow_the_pack() -> void:
	var pack_before: Dictionary = InventoryManager.to_dict()
	var applied_before: Dictionary = UpgradeSystem.to_dict()
	UpgradeSystem.reset()
	var slots := InventoryManager.slots.size()
	UpgradeSystem._on_pickup(&"blueprint_backpack_slots")
	_ok(UpgradeSystem.is_applied(&"upgrade_backpack_slots"), "UPG1 the backpack blueprint from the warehouses applies its upgrade")
	_ok(InventoryManager.slots.size() == slots + 4, "UPG1 and the pack has the four slots at once (%d of %d)" % [InventoryManager.slots.size(), slots + 4])
	UpgradeSystem._on_pickup(&"blueprint_portable_workbench")
	_ok(not UpgradeSystem.is_applied(&"upgrade_portable_workbench"), "UPG1 a workbench blueprint is not an upgrade")
	UpgradeSystem.from_dict(applied_before)
	InventoryManager.from_dict(pack_before)

# ── the breaker's E5: the daily "30 s in the dark" counted time with the light on, because nobody told it the light starts on ──
func _check_the_dark_segment_knows_the_light_is_on() -> void:
	var seen := [null]
	var watch := func(on: bool) -> void: seen[0] = on
	EventBus.flashlight_state_changed.connect(watch)
	var fresh := (load("res://scenes/player/player_3d.tscn") as PackedScene).instantiate()
	add_child(fresh)
	await get_tree().process_frame
	EventBus.flashlight_state_changed.disconnect(watch)
	_ok(seen[0] == true, "DAILY1 a new player announces its light at once (%s), so the dark-segment daily does not count lit time" % str(seen[0]))
	fresh.queue_free()

# ── the breaker's E12: the temp file is read back before it replaces the save and rotates into the backups ──
func _check_a_written_save_reads_back() -> void:
	SaveSystem.save_all()
	SaveSystem.save_all()
	_ok(not SaveSystem._read_envelope(SaveSystem.SAVE_PATH).is_empty() and not SaveSystem._read_envelope(SaveSystem.SAVE_PATH + ".bak").is_empty(),
		"SAVE2 two saves in a row leave a valid file and a valid backup")
	_ok(not FileAccess.file_exists(SaveSystem.SAVE_PATH + ".tmp"), "SAVE2 and no temp file behind")

# ── the breaker's E14: a position of strings aborted the load half way; equipment survived a reload as a second copy ──
func _check_forged_position_and_equipment() -> void:
	_ok(SaveSystem._parse_player_pos(["a", 1.0, 2.0]) == Vector3.INF and SaveSystem._parse_player_pos([1, 2, 3]) == Vector3(1.0, 2.0, 3.0), "SAVE3 a position with a string is dropped, numbers pass")

# ── the swing is the only attack an unarmed player has: it must land on every kind of monster, whatever the monster is doing ──
func _check_melee_reaches_monsters() -> void:
	_playing()
	for wanderer in get_tree().get_nodes_in_group("monsters"):
		wanderer.queue_free()  # the street's own monsters roam: one of them in reach would take the swing (the nearest body is hit)
	await get_tree().physics_frame
	var aim: Vector3 = -_player.global_transform.basis.z
	aim.y = 0.0
	var missed: PackedStringArray = []
	for scene in ["shadow_3d", "crawler_3d", "hound_3d", "hunter_3d", "brute_3d", "rotter_3d", "watcher_3d", "sharpshooter_3d"]:
		var target := _monster(scene, _player.global_position + aim.normalized() * 1.6)
		target.process_mode = Node.PROCESS_MODE_INHERIT  # a monster on screen: the visibility enabler of the hunter, watcher and destroyer leaves a hidden one out of the physics space
		await get_tree().physics_frame
		var hp0: float = float(target.get("hp"))
		_player.set("stamina", 100.0)
		_player.set("gameplay_active", true)
		_player.set("_stun_timer", 0.0)
		while str(_player.get("_attack_phase")) != "none":
			await get_tree().physics_frame
		_player.call("_handle_attack")  # the melee key: the attack button fires a drawn weapon instead, and earlier checks draw one
		var started: bool = str(_player.get("_attack_phase")) == "windup"
		await get_tree().create_timer(0.9).timeout
		if not started or float(target.get("hp")) >= hp0:
			missed.append("%s%s hp %.0f -> %.0f, combo %d, phase %s" % [scene, "" if started else " (no swing)", hp0, float(target.get("hp")), int(_player.get("_combo_count")), str(_player.get("_attack_phase"))])
		target.queue_free()
	_ok(missed.is_empty(), "MELEE1 a swing damages a monster 1.6 m ahead, for every kind (missed: %s)" % ", ".join(missed))
	var combo: Array = (_player.get_script() as Script).get_script_constant_map()["COMBO_DATA"]
	_ok(int(combo[0]["dmg"]) == 8 and int(combo[1]["dmg"]) == 12 and int(combo[2]["dmg"]) == 20, "G13 the combo deals the GDD 5.1 damage, 8 / 12 / 20 (it was 14 / 21 / 35 while no swing could land on a monster)")

# ── a crawler had no handler for IDLE or INVESTIGATE: it kept its last velocity for good (toward the world origin once a search ended) ──
func _check_crawler_idles_and_investigates() -> void:
	var crawler := _monster("crawler_3d")
	crawler.set("ai_state", 0)
	crawler.velocity = Vector3(4.0, 0.0, 3.0)
	crawler.call("_tick_ai", 0.016)
	_ok(crawler.velocity.length() < 0.01, "CRAWL1 an idle crawler stands still instead of running on at its last velocity (%s)" % crawler.velocity)
	crawler.call("_enter_investigate_at", crawler.global_position + Vector3(10.0, 0.0, 0.0))
	crawler.set("_notice_left", 0.0)
	crawler.velocity = Vector3.ZERO
	crawler.call("_tick_ai", 0.016)
	_ok(crawler.velocity.length() > 0.5, "CRAWL1 an investigating crawler goes to the spot it heard instead of standing (velocity %s)" % crawler.velocity)
	crawler.queue_free()

# ── the tutorial steps waited for touch controls: on a desktop "Turn on your flashlight" stayed up until Skip, and the light starts on ──
func _tutorial_index(id: String) -> int:
	for i in TutorialSystem.STEPS.size():
		if TutorialSystem.STEPS[i]["id"] == id:
			return i
	return -1

func _check_tutorial_follows_the_real_input() -> void:
	_playing()
	var tut := TutorialSystem
	var done_before: Variant = tut.get("_completed_steps")
	var step_before: Variant = tut.get("_current_step")
	var lit_before: Variant = _player.get("flashlight_enabled")
	tut.set("_tutorial_active", true)
	# the light starts on, so "Turn on your flashlight" is skipped; with the light off it stays until a key press
	tut.set("_completed_steps", [])
	_player.set("flashlight_enabled", true)
	tut.set("_current_step", _tutorial_index("flashlight"))
	tut.call("_show_step")
	_ok(int(tut.get("_current_step")) == _tutorial_index("move"), "TUT1 with the light on the flashlight hint is skipped (step %d)" % int(tut.get("_current_step")))
	tut.set("_completed_steps", [])
	_player.set("flashlight_enabled", false)
	tut.set("_current_step", _tutorial_index("flashlight"))
	tut.call("_show_step")
	_ok(int(tut.get("_current_step")) == _tutorial_index("flashlight"), "TUT1 with the light off the flashlight hint stays")
	# every other step ends on the real key, button or stick, not on a touch control
	for pair in [["flashlight", "flashlight_toggle"], ["crouch", "stealth"], ["attack", "attack"], ["inventory", "inventory_toggle"]]:
		tut.set("_completed_steps", [])
		tut.set("_current_step", _tutorial_index(pair[0]))
		tut.set("_waiting_for_action", true)
		tut.set("_step_pending", false)
		UIManager.close_all_blocking()
		_playing()
		_player.set("gameplay_active", true)
		_player.set("stamina", 100.0)
		await get_tree().process_frame  # a press made at the start of a frame is seen by that frame's _process
		for down: bool in [true, false]:
			var press: InputEvent = InputEventAction.new()
			press.set("action", pair[1])
			for bound: InputEvent in InputMap.action_get_events(pair[1]):
				if bound is InputEventKey:  # UIManager opens the pack for a key only
					press = bound.duplicate()
			press.set("pressed", down)
			Input.parse_input_event(press)
			if not is_inside_tree():
				return
			for _i in 4:
				await get_tree().physics_frame
		UIManager.close_all_blocking()
		_ok(pair[0] in (tut.get("_completed_steps") as Array), "TUT2 the %s key completes the %s hint" % [pair[1], pair[0]])
	tut.set("_completed_steps", [])
	tut.set("_current_step", _tutorial_index("move"))
	tut.set("_waiting_for_action", true)
	InputService.set_joy_active(true)
	InputService.set_joy_move_dir(Vector2(0.0, -1.0))
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await get_tree().process_frame
	InputService.set_joy_active(false)
	InputService.set_joy_move_dir(Vector2.ZERO)
	_ok("move" in (tut.get("_completed_steps") as Array), "TUT2 moving completes the move hint")
	# the generator hint waits for a trigger area only the first street has: a repaired district ends it
	tut.set("_completed_steps", [])
	tut.set("_current_step", _tutorial_index("generator"))
	tut.set("_waiting_for_action", true)
	tut.set("_step_pending", false)
	var here := StringName(DistrictManager.current_district)
	var grid_before: Dictionary = PowerGrid.to_dict()
	for district in PowerGrid.all_districts():
		if district.id == here:
			district.stage = DistrictData.Stage.PARTIAL
	EventBus.district_stage_changed.emit(here, DistrictData.Stage.PARTIAL)
	PowerGrid.from_dict(grid_before)
	_ok("generator" in (tut.get("_completed_steps") as Array), "TUT2 repairing a district completes the generator hint")
	# the double tap of a move key is the dodge the hint asks for
	tut.set("_completed_steps", [])
	tut.set("_current_step", _tutorial_index("dodge"))
	tut.set("_waiting_for_action", true)
	tut.set("_step_pending", false)
	_player.set("stamina", 100.0)
	_player.set("_dodge_cooldown", 0.0)
	_player.call("_track_dodge_tap", Vector2(0.0, -1.0), 0.01)
	_player.call("_track_dodge_tap", Vector2.ZERO, 0.01)
	_player.call("_track_dodge_tap", Vector2(0.0, -1.0), 0.01)
	await get_tree().process_frame
	_ok("dodge" in (tut.get("_completed_steps") as Array), "TUT2 a double tap completes the dodge hint")
	_player.call("_track_dodge_tap", Vector2.ZERO, 0.01)
	tut.set("_tutorial_active", false)
	tut.set("_waiting_for_action", false)
	(tut.get("_hint_panel") as Control).visible = false
	tut.set("_completed_steps", done_before)
	tut.set("_current_step", step_before)
	_player.set("flashlight_enabled", lit_before)

# ── the white marking tiles lay on the road tiles at the same height: z-fighting drew stacked dark stripes wherever the road was lit ──
func _check_street_layers_do_not_fight() -> void:
	var builder := StreetBuilder.new()
	builder.district_id = &"suburbs"
	add_child(builder)
	await builder.streets_ready
	# headless the rendering server keeps no instance transforms, so the placement functions are asked, not the multimesh
	var lowest := INF
	for road in builder.roads:
		for step in int(road.length / builder.lane_mark_spacing):
			lowest = minf(lowest, builder.marking_origin(road, step).y - builder.road_step_pos(road, 0).y)
	_ok(builder.roads.size() > 0 and lowest >= 0.01, "STREET1 every marking tile stands at least 1 cm above the road tiles (%.3f m)" % lowest)
	builder.queue_free()

# ── a flat stylebox has no size: the theme's scroll bars were 0 px wide, so the city map's eleven rows (440 px window) had no bar to find ──
func _check_scroll_bars_have_a_width() -> void:
	var bar := VScrollBar.new()
	bar.theme = ThemeProvider.build_theme()
	add_child(bar)
	await get_tree().process_frame
	_ok(bar.get_combined_minimum_size().x >= 8.0, "SCROLL1 a vertical scroll bar of the UI theme is at least 8 px wide (%.0f)" % bar.get_combined_minimum_size().x)
	bar.queue_free()

# ── the victory screen opens on the state change, before the ending is worked out: every win showed the ending left from earlier ──
func _check_victory_screen_shows_this_ending() -> void:
	_playing()
	var grid_before: Dictionary = PowerGrid.to_dict()
	for district in PowerGrid.all_districts():
		district.stage = DistrictData.Stage.FULL
	EndingsManager.force_ending(&"dark")  # what an earlier run (or a death) left behind
	GameManager.trigger_win()
	await get_tree().process_frame
	var title := (UIManager._get_screen(&"win") as Control).get("_title") as Label
	_ok(EndingsManager.get_ending() == &"hope" and title.text == LocalizationManager.t("ENDING_HOPE_TITLE"),
		"WIN2 a win with every district FULL and few documents shows Hope, not the ending left from before (%s, '%s')" % [EndingsManager.get_ending(), title.text])
	GameManager._change_state(GameManager.GameState.PLAYING)
	UIManager.close(&"win")
	# The Truth achievement follows the same bunker requirement as the ending.
	var docs_before: Dictionary = ProgressTracker._docs.duplicate()
	var secrets_before: int = ProgressTracker.secrets
	var secret_ids_before: Dictionary = ProgressTracker._secrets_found.duplicate()
	var truth_before: bool = AchievementManager.is_unlocked(&"ach_14")
	ProgressTracker._secrets_found.erase(ProgressTracker.BUNKER_SECRET_ID)
	AchievementManager._unlocked.erase(&"ach_14")
	for i in Endings.get_total_documents():
		ProgressTracker._docs["closeout_doc_%d" % i] = true
	ProgressTracker.secrets = 3
	GameManager.trigger_win()
	await get_tree().process_frame
	_ok(EndingsManager.get_ending() == &"light" and not AchievementManager.is_unlocked(&"ach_14"), "TRUTH1 other secrets do not substitute for the bunker")
	GameManager._change_state(GameManager.GameState.PLAYING)
	UIManager.close(&"win")
	ProgressTracker._secrets_found[ProgressTracker.BUNKER_SECRET_ID] = true
	var tapes: Dictionary = ProgressTracker._audio_logs
	var pictures: Dictionary = ProgressTracker._lore_photos
	ProgressTracker._audio_logs = ProgressTracker._required_audio_logs.duplicate()
	ProgressTracker._lore_photos = ProgressTracker._required_lore_photos.duplicate()
	GameManager.trigger_win()
	await get_tree().process_frame
	_ok(EndingsManager.get_ending() == &"truth" and AchievementManager.is_unlocked(&"ach_14"), "TRUTH2 the real bunker unlocks Truth and its achievement")
	ProgressTracker._secrets_found = secret_ids_before
	ProgressTracker._audio_logs = tapes
	ProgressTracker._lore_photos = pictures
	if not truth_before:
		AchievementManager._unlocked.erase(&"ach_14")
	ProgressTracker._docs = docs_before
	ProgressTracker.secrets = secrets_before
	GameManager._change_state(GameManager.GameState.PLAYING)
	UIManager.close(&"win")
	PowerGrid.from_dict(grid_before)
	_player.set("gameplay_active", true)

# ── the help screen named the sprint action "sprint" (the project's is "run"), showed a prompt with its "%s" as the label of
#    the interact key and a glossary title that is not the glossary entry's subject ──
func _check_help_rows_are_real() -> void:
	var consts := (load("res://scripts/ui/help_ui.gd") as Script).get_script_constant_map()
	var bad: PackedStringArray = []
	for row in consts["CONTROLS"]:
		if not InputMap.has_action(String(row["action"])):
			bad.append("action %s" % row["action"])
		for key in [row["label"], row["touch"]]:
			if not LocalizationManager.has_key(String(key)) or LocalizationManager.t(String(key)).contains("%"):
				bad.append("%s = '%s'" % [key, LocalizationManager.t(String(key))])
	for entry in consts["GLOSSARY"]:
		for key in [entry["title"], entry["desc"]]:
			if not LocalizationManager.has_key(String(key)) or LocalizationManager.t(String(key)).contains("%"):
				bad.append("%s = '%s'" % [key, LocalizationManager.t(String(key))])
	_ok(LocalizationManager.has_key("HELP_GLOSSARY") and bad.is_empty(), "HELP1 every row of the help screen names a real action and a translated text without a format placeholder (%s)" % ", ".join(bad))

# ── the quick bar was anchored to the left screen edge, so the HUD's own sweep of duplicates in the lower-left corner freed it at the start ──
func _check_quick_bar_is_on_screen() -> void:
	_playing()
	var hud := _main.get_node_or_null("HUD")
	var screen := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	var slots: Array = hud.find_children("Slot?", "Panel", true, false) if hud != null else []
	var inside := 0
	for slot in slots:
		inside += int(screen.encloses((slot as Control).get_global_rect()))
	_ok(hud != null and hud._SLOT_ITEMS == [&"pistol", &"rifle", &"battery", &"medkit", &"molotov", &"flashlight"] and slots.size() == 6 and inside == 6,
		"H3.2 the quick bar holds six slots on screen: two weapons, battery, medkit, grenade and the light as the special (%d slot nodes, %d inside the %s screen)" % [slots.size(), inside, screen.size])

# ── the play-through's tier names: the Graphics Tier dropdown said Low / Medium / High / Ultra in English in every language ──
func _check_tier_names() -> void:
	var shown: String = LocalizationManager.current_lang
	LocalizationManager.set_language("ru")
	var screen := Control.new()
	screen.set_script(load("res://scripts/ui/settings_screen.gd"))
	add_child(screen)
	await get_tree().process_frame
	var items: PackedStringArray = []
	for ob in screen.find_children("*", "OptionButton", true, false):
		var tiers := ob as OptionButton
		if tiers.item_count == 4 and tiers.get_item_text(0).begins_with(LocalizationManager.t("opt_low")):
			for i in 4:
				items.append(tiers.get_item_text(i))
	var keys: Array[String] = ["opt_low", "opt_medium", "opt_high", "opt_ultra"]
	var english: Array[String] = ["Low", "Medium", "High", "Ultra"]
	var named := items.size() == 4
	for i in items.size():
		named = named and items[i].begins_with(LocalizationManager.t(keys[i])) and not items[i].begins_with(english[i])
	_ok(named, "TIER1 the Graphics Tier names follow the language (ru: %s)" % ", ".join(items))
	screen.queue_free()
	LocalizationManager.set_language(shown)

# ── the moon's shadow cost a quarter of the first district's draw calls where it cannot be seen (energy 0.12) ──
func _check_the_moon_shadow_follows_its_light() -> void:
	var env: Node = _main.get_node("WorldEnvSetup")
	var moon := DirectionalLight3D.new()  # earlier checks leave the setup's own moon freed: it is handed a live one
	add_child(moon)
	var moon_before: Variant = env.get("_moon")
	env.set("_moon", moon)
	var setting: Variant = SettingsManager.get_setting("shadows", 2)
	SettingsManager.set_shadow_quality(2)
	env.call("apply_for_stage", 0)
	_ok(not moon.shadow_enabled, "PERF2 the moon casts no shadow in a dark district (energy %.2f)" % moon.light_energy)
	env.call("apply_for_stage", 3)
	_ok(moon.shadow_enabled, "PERF2 and does in a restored one (energy %.2f)" % moon.light_energy)
	SettingsManager.set_shadow_quality(0)
	env.call("apply_for_stage", 3)
	_ok(not moon.shadow_enabled, "PERF2 and not at the Low shadow quality")
	SettingsManager.set_shadow_quality(int(setting))
	env.set("_moon", moon_before)
	moon.queue_free()
