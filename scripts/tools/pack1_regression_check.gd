extends Node3D

const _Achievements := preload("res://scripts/systems/achievements_manager.gd")

const _SaveStore := preload("res://scripts/core/save_system.gd")
## Focused integration regressions using the real generated world, player and signed saves.
var _fails: int = 0
var _main: Node
var _player: CharacterBody3D

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")

func _run() -> void:
	SaveSystem.reset_all()
	SaveSystem.mark_onboard_done()
	GameManager._change_state(GameManager.GameState.PLAYING)
	await _weather_checks()
	var player_script := load("res://scripts/player/player_3d.gd")
	_ok(is_equal_approx(float(player_script.near_field_multiplier(0.0)), 0.38), "contact beam avoids blowout")
	_ok(is_equal_approx(float(player_script.near_field_multiplier(2.2)), 1.0), "distant cone retains its reach and energy")
	_ok(float(player_script.near_field_multiplier(1.1)) > 0.38 and float(player_script.near_field_multiplier(1.1)) < 1.0, "attenuation is progressive")
	var closed := load("res://scripts/world/manhole.gd").new() as Node3D
	add_child(closed)
	_ok(not closed.open_well and closed.get_node("Steam").amount == 14 and closed.get_node("Cover") != null, "default cover and steam remain intact")
	closed.queue_free()
	_main = load("res://scenes/main_3d.tscn").instantiate()
	add_child(_main)
	await get_tree().create_timer(2.0).timeout
	_player = get_tree().get_first_node_in_group(&"player") as CharacterBody3D
	_ok(_player != null, "real world spawns its player")
	if _player == null:
		_finish()
		return
	_player.set_physics_process(false)
	_freeze_enemies()
	var enemy := get_tree().get_first_node_in_group(&"enemies") as BaseMonster
	enemy._die()
	_ok(enemy.ai_state == BaseMonster.State.DEAD and enemy._death_timer > 0.0, "real enemy death completes its timer and rewards path")
	enemy._update_anim(0.1)
	_ok(enemy._rig._fall_t > 0.0, "dead rig uses its existing collapse animation")
	enemy._death_timer = 0.05
	enemy._flee_timer = 0.01
	enemy.set_physics_process(true)
	await get_tree().create_timer(0.15).timeout
	_ok(not is_instance_valid(enemy), "dead enemies expire without a flee timer reviving them")
	var hud := _main.find_child("HUD", true, false)
	var fills_visible := true
	for path: String in ["TopLeft/HP/HPF", "TopLeft/Stam/StamF", "TopLeft/Bat/BatF"]:
		var fill := hud.get_node(path) as Control
		fills_visible = fills_visible and is_equal_approx(fill.size.y, 3.0) and fill.size.x > 0.0
	_ok(fills_visible, "compact status fills retain positive three-pixel geometry")
	_ok(hud.notice.get_theme_constant("outline_size") == 0 and hud.notice.get_theme_color("font_shadow_color").a == 0.0, "glass-backed notices use one glyph pass")
	var backed_labels := true
	for label: Label in hud.get_node("BottomCenter").find_children("*", "Label", true, false):
		backed_labels = backed_labels and label.get_theme_constant("outline_size") == 0 and label.get_theme_color("font_shadow_color").a == 0.0
	_ok(backed_labels, "glass-backed quickslot counts use one glyph pass")
	var grade := load("res://shaders/overhaul/film_style3_grade.gdshader") as Shader
	_ok(not grade.code.contains("filter_linear_mipmap"), "full-resolution grade avoids unused screen mipmaps")
	var comfort: bool = SettingsManager.get_setting("reduce_flash", false)
	SettingsManager.set_setting("reduce_flash", true)
	_player._strobe_flash()
	await get_tree().create_timer(0.08).timeout
	_player._update_low_battery_flicker()
	_ok(_player._strobe_scale > 1.0 and _player.flashlight.light_energy > _player._base_flashlight_energy * _player._near_field_scale, "strobe feedback composes with near-field attenuation")
	await get_tree().create_timer(0.5).timeout
	SettingsManager.set_setting("reduce_flash", comfort)
	await _transition_checks()
	await _timing_checks()
	_layout_checks()
	await _well_checks()
	_finish()

func _weather_checks() -> void:
	var particles := load("res://scripts/effects/weather_particles.gd").new() as Node3D
	add_child(particles)
	var lens := load("res://scripts/effects/rain_lens.gd").new() as ColorRect
	add_child(lens)
	var unlocked: bool = MusicManager._audio_unlocked
	MusicManager._audio_unlocked = true  # the beds are silent until the first touch
	for index in 11:
		var district: String = DistrictManager.DISTRICTS[index]
		DistrictManager.current_district = district
		EventBus.district_entered.emit(StringName(district))
		var correct := true
		for cycle in 100:
			var rain: float = WeatherSystem.rain_strength()
			if index < 5:
				correct = correct and WeatherSystem.current in [WeatherSystem.Weather.FOG, WeatherSystem.Weather.WIND] and rain == 0.0
			else:
				correct = correct and WeatherSystem.current in [WeatherSystem.Weather.RAIN, WeatherSystem.Weather.STORM] and rain >= 0.7
			WeatherSystem.call("_process", 46.0)
		_ok(correct, district + " immediately selects and retains its dry/wet weather phase")
		var emitter := particles.get_node("Rain") as GPUParticles3D
		_ok(emitter.emitting == (index >= 5), district + " rain particles follow the gameplay phase")
		var comfort: bool = SettingsManager.get_setting("reduce_camera_motion", false)
		_ok(lens.visible == (index >= 5 and not comfort), district + " unchanged lens follows the weather signal")
		var wet_bed := DistrictAtmosphere.get_node_or_null("WetNightAmbience") as AudioStreamPlayer
		_ok(wet_bed == null or wet_bed.playing == (index >= 5), district + " wet-night audio follows the gameplay phase")
	MusicManager._audio_unlocked = unlocked
	DistrictManager.current_district = "gas_station"
	EventBus.district_entered.emit(&"gas_station")
	var held_weather: int = WeatherSystem.current
	var held_timer: float = WeatherSystem.get("_timer")
	GameManager.pause_game()
	WeatherSystem.call("_process", 46.0)
	_ok(WeatherSystem.current == held_weather and is_equal_approx(float(WeatherSystem.get("_timer")), held_timer), "pause freezes the weather cycle")
	SaveSystem.reset_all()
	# process_frame resumes before node processing; allow the reset watcher a complete frame.
	await get_tree().process_frame
	await get_tree().process_frame
	_ok(WeatherSystem.rain_strength() == 0.0, "silent reset to district one dries the paused run")
	GameManager.resume_game()
	DistrictManager.current_district = "gas_station"
	EventBus.game_started.emit()
	_ok(WeatherSystem.rain_strength() >= 0.7, "Continue event immediately restores district-six rain")
	GameManager.start_new_game()
	_ok(DistrictManager.current_district == "suburbs" and WeatherSystem.rain_strength() == 0.0, "New Game immediately resets wet weather to dry district one")
	SaveSystem.mark_onboard_done()
	particles.queue_free()
	lens.queue_free()
	await get_tree().process_frame

func _transition_checks() -> void:
	FadeTransition.fade_out(0.01)
	await get_tree().create_timer(0.06).timeout
	_ok(FadeTransition._overlay.visible and FadeTransition._overlay.color.a >= 0.99, "fade-out still covers a transition")
	FadeTransition.fade_in(0.01)
	await get_tree().create_timer(0.06).timeout
	_ok(not FadeTransition._overlay.visible and FadeTransition._overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE, "idle fade overlay releases input and its draw call")
	var called := [false]
	FadeTransition.fade_to(func() -> void: called[0] = true, 0.01)
	await get_tree().create_timer(0.10).timeout
	_ok(called[0] and not FadeTransition._busy and not FadeTransition._overlay.visible, "fade-to completes its callback and returns to idle")

## A phone below 20 fps is timed in full, a hitch adds a second at most, and neither a stopped timer nor a raised maximum goes unseen.
func _slow_frame_checks() -> void:
	var tree := get_tree()
	await tree.process_frame
	var from: Array = [Time.get_ticks_usec(), IntegrityGuard.gameplay_clock_usec, ProgressTracker.time_played]
	for frame in 10:
		OS.delay_msec(120)
		await tree.process_frame
	var wall: int = Time.get_ticks_usec() - int(from[0])
	_ok(wall > 1200000 and absi(IntegrityGuard.gameplay_clock_usec - int(from[1]) - wall) < 250000 and absf(ProgressTracker.time_played - float(from[2]) - wall / 1000000.0) < 0.25,
		"frames of 120 ms count in full on the medal and leaderboard clocks")
	from = [0, IntegrityGuard.gameplay_clock_usec, ProgressTracker.time_played]
	OS.delay_msec(1600)
	await tree.process_frame
	await tree.process_frame
	var hitch: Array = [float(IntegrityGuard.gameplay_clock_usec - int(from[1])) / 1000000.0, ProgressTracker.time_played - float(from[2])]
	_ok(hitch.min() > 0.95 and hitch.max() < 1.3, "a hitch adds one second at most to both clocks %s" % [hitch])
	_ok(bool(AchievementManager.speedrun_to_dict().eligible), "slow frames keep the run eligible")
	var tampered: bool = IntegrityGuard.tampered
	IntegrityGuard.tampered = false
	for window in 2:
		IntegrityGuard._window_ticks = Time.get_ticks_usec()
		IntegrityGuard._window_wall = Time.get_unix_time_from_system() - 11.0
		IntegrityGuard._watch_clocks()
	_ok(IntegrityGuard.tampered, "a stopped monotonic timer is flagged")
	IntegrityGuard.tampered = false
	var player: Node = GameManager.player
	var maximum: float = player.stats.max_hp
	player.stats.max_hp = SaveSystem.MAX_VITAL
	player.hp = maximum * 0.5
	IntegrityGuard._watchdog()
	IntegrityGuard.tampered = false
	IntegrityGuard._vault_flagged = false
	player.heal(SaveSystem.MAX_VITAL)
	IntegrityGuard._watchdog()
	_ok(IntegrityGuard.tampered and player.hp <= maximum, "a raised maximum does not carry health with it (%.0f)" % player.hp)
	IntegrityGuard.tampered = false
	IntegrityGuard._vault_flagged = false
	IntegrityGuard._body_run = ""
	player.stats.max_hp = maximum + 60.0
	player.hp = maximum + 60.0
	IntegrityGuard._watchdog()
	_ok(not IntegrityGuard.tampered and player.hp > maximum, "a body that outlives its run for a frame keeps the health of that run")
	IntegrityGuard._body_id = 0
	player.stats.max_hp = maximum
	player.hp = maximum
	IntegrityGuard.tampered = false
	if not is_instance_valid(player):
		IntegrityGuard.tampered = tampered
		return
	var guns := player.get_node("WeaponManager") as WeaponManager
	var held := guns.equipped
	guns.unlock(&"pistol")
	guns.equip(&"pistol")
	var gun := guns.get_current_weapon()
	var magazine := gun.max_ammo
	IntegrityGuard._watchdog()
	_ok(not IntegrityGuard.tampered and gun.max_ammo == magazine, "an untouched magazine is not flagged")
	gun.max_ammo = 9999
	gun.current_ammo = 9999
	IntegrityGuard._watchdog()
	_ok(IntegrityGuard.tampered and gun.max_ammo == magazine and gun.current_ammo <= magazine, "an enlarged magazine is put back to %d" % magazine)
	if held == &"":
		guns.holster()
	else:
		guns.equip(held)
	IntegrityGuard.tampered = tampered

func _timing_checks() -> void:
	AchievementManager.reset_speedrun()
	await get_tree().create_timer(1.15).timeout
	var before: Dictionary = AchievementManager.speedrun_to_dict()
	_ok(bool(before.eligible) and int(before.elapsed_usec) > 1000000, "guarded active timer survives beyond one second")
	await _slow_frame_checks()
	if not is_inside_tree():
		return
	before = AchievementManager.speedrun_to_dict()
	GameManager.pause_game()
	await get_tree().create_timer(0.25, true).timeout
	var paused: Dictionary = AchievementManager.speedrun_to_dict()
	_ok(int(paused.elapsed_usec) - int(before.elapsed_usec) < 100000, "pause menu stops active timing")
	GameManager.resume_game()
	var map := get_tree().get_first_node_in_group(&"progressive_map")
	_ok(map._mini_title.get_theme_constant("outline_size") == 0 and map._mini_title.get_theme_stylebox("normal") is StyleBoxFlat, "district caption has one backed glyph pass")
	map._mini_btn.pressed.emit()
	await get_tree().create_timer(0.25, true).timeout
	var mapped: Dictionary = AchievementManager.speedrun_to_dict()
	_ok(map.is_full_map_open() and int(mapped.elapsed_usec) - int(paused.elapsed_usec) < 100000, "fullscreen map stops active timing")
	var zoom_before: float = map._zoom
	for index in 2:
		var touch := InputEventScreenTouch.new()
		touch.index = index
		touch.position = Vector2(200 + index * 100, 200)
		touch.pressed = true
		map._full_canvas.gui_input.emit(touch)
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = Vector2(350, 200)
	drag.relative = Vector2(50, 0)
	map._full_canvas.gui_input.emit(drag)
	_ok(map._zoom > zoom_before and map._zoom <= 3.5, "real map canvas accepts bounded two-finger zoom")
	for index in 2:
		var release := InputEventScreenTouch.new()
		release.index = index
		map._full_canvas.gui_input.emit(release)
	drag.index = 0
	var pan_before: Vector2 = map._pan
	map._full_canvas.gui_input.emit(drag)
	_ok(map._pan != pan_before, "real map canvas accepts touch pan")
	map._set_tab(1)
	_ok(map._district_buttons.size() == 11 and map._district_buttons[10].visible, "shared map toggles to the complete eleven-district overview")
	map.close_full_map()
	for press in 2:
		var key := InputEventKey.new()
		key.keycode = KEY_M
		key.physical_keycode = KEY_M
		key.pressed = true
		get_viewport().push_input(key, true)
		await get_tree().process_frame
		_ok(map.is_full_map_open() == (press == 0), "M key toggles one shared map exactly once")
		key.pressed = false
		get_viewport().push_input(key, true)
	var held: Dictionary = AchievementManager.speedrun_to_dict()
	AchievementManager.speedrun_from_dict({})
	_ok(not bool(AchievementManager.speedrun_to_dict().eligible), "legacy checkpoints cannot award instant medals")
	AchievementManager.speedrun_from_dict(held)
	_ok(int(AchievementManager.speedrun_to_dict().elapsed_usec) >= int(held.elapsed_usec), "Continue restores monotonic split state")
	AchievementManager._speedrun_clock_anchor = IntegrityGuard.gameplay_clock_usec + 1
	_ok(not bool(AchievementManager.speedrun_to_dict().eligible), "backwards gameplay clock rejects medals")
	AchievementManager.speedrun_from_dict(held)
	SecurityVault.set_guarded_float(&"runtime_speedrun_usec", float(held.elapsed_usec) + 100.0)
	_ok(not bool(AchievementManager.speedrun_to_dict().eligible), "runtime counter mismatch rejects medals")
	AchievementManager.speedrun_from_dict(held)
	AchievementManager._speedrun_district_usec["suburbs"] = 1
	_ok(not bool(AchievementManager.speedrun_to_dict().eligible), "an edited district split rejects medals")
	AchievementManager.speedrun_from_dict(held)
	_ok(_Achievements.speedrun_tier(150000000) == "gold" and _Achievements.speedrun_tier(150000001) == "silver" and _Achievements.speedrun_tier(240000001) == "bronze" and _Achievements.speedrun_tier(360000001).is_empty(), "district medal boundaries are inclusive and bounded")
	_ok(_Achievements.speedrun_tier(2100000000, true) == "gold" and _Achievements.speedrun_tier(2100000001, true) == "silver" and _Achievements.speedrun_tier(4200000001, true).is_empty(), "city medal boundaries match the complete run")
	_ok(SaveSystem._live_payload().has("speedrun"), "authenticated checkpoint carries elapsed time and splits")
	AchievementManager._finish_speedrun_district("suburbs")
	var saved: Variant = _SaveStore.read_signed(AchievementManager._pref_path)
	_ok(saved is Dictionary and saved.get("speedrun_bests", {}).has("suburbs"), "earned medal persists through the authenticated side save")
	var best := int(AchievementManager._speedrun_bests.get("suburbs", 0))
	AchievementManager._finish_speedrun_district("suburbs")
	_ok(best > 0 and int(AchievementManager._speedrun_bests.get("suburbs", 0)) == best, "completed district cannot award a duplicate split")

func _layout_checks() -> void:
	var was_touch: bool = ProjectSettings.get_setting("input_devices/pointing/emulate_touch_from_mouse", false)
	ProjectSettings.set_setting("input_devices/pointing/emulate_touch_from_mouse", true)
	var sizes: Array[Vector2] = [Vector2(1280,720), Vector2(1440,720), Vector2(1560,720), Vector2(2400,1080), Vector2(1600,720), Vector2(1680,720), Vector2(1280,800)]
	var fixture := Control.new()
	add_child(fixture)
	for name_: String in ["BtnInteract", "BtnFlash", "BtnSprint", "BtnStealth", "BtnAttack", "BtnInventory"]:
		var button := Button.new()
		button.name = name_
		fixture.add_child(button)
	for size_: Vector2 in sizes:
		fixture.size = size_
		var report := PubgTouchArcLayout.apply_layout(fixture, size_, Vector2.ZERO)
		var valid: bool = int(report.overlaps) == 0 and int(report.placed) == 6
		for key: String in report.rects:
			var rect: Rect2 = report.rects[key]
			valid = valid and Rect2(Vector2.ZERO, size_).encloses(rect) and rect.size.x >= (72.0 if key == "BtnInteract" else 56.0)
		_ok(valid, "non-overlapping touch arc %s" % str(size_))
	fixture.queue_free()
	ProjectSettings.set_setting("input_devices/pointing/emulate_touch_from_mouse", was_touch)

func _well_checks() -> void:
	var runtime := _main.find_child("WorldRuntime", true, false)
	for district: String in DistrictManager.DISTRICTS:
		if DistrictManager.current_district != district:
			DistrictManager.current_district = district
			EventBus.district_entered.emit(StringName(district))
		var deadline := Time.get_ticks_msec() + 12000
		while (runtime._loading or String(runtime._current_id) != district) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		for i in 4:
			await get_tree().physics_frame
		_freeze_enemies()
		var wells := get_tree().get_nodes_in_group(&"open_well")
		_ok(wells.size() >= 1 and wells.size() <= 2, district + " has one or two open shafts")
		var cover := runtime.find_child("Manhole0", true, false)
		_ok(cover != null and cover.get_node_or_null("Steam") != null and cover.get_node("Steam").amount == 14, district + " retains Manhole0 steam")
		var road := runtime.find_child("StreetCollision", true, false).get_child(0) as CollisionShape3D
		var cover_shape := cover.get_node("Cover").get_child(0) as CollisionShape3D
		var road_top := road.global_position.y + (road.shape as BoxShape3D).size.y * 0.5
		var cover_top := cover_shape.global_position.y + (cover_shape.shape as CylinderShape3D).height * 0.5
		_ok(absf(cover_top - road_top - cover.COVER_LIFT) < 0.001, district + " closed cover stays flush with the physical road")
		if wells.is_empty():
			continue
		var well: Node3D = wells[0]
		var roads := runtime.find_child("RoadMM", true, false) as MultiMeshInstance3D
		var patch := roads.get_node_or_null("WellRoadSurface") as MeshInstance3D
		_ok(patch == null or (patch.material_override != null and patch.material_override == roads.multimesh.mesh.surface_get_material(0)), district + " cut road retains the actual wet asphalt material")
		var corner := well.global_position + Vector3(1.02, 1.0, 1.02)
		var curb_hit := _player.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(corner, corner + Vector3.DOWN * 5.0, 1, [_player.get_rid(), well._cap.get_rid()]))
		_ok(not curb_hit.is_empty() and Vector3(curb_hit.position).y >= well.global_position.y, district + " physical iron curb bridges the ground cut corners")
		_player.heal(100.0)
		_player.global_position = well.global_position + Vector3(0, 1.0, 0)
		well._fall_in(_player)
		_player.set_physics_process(true)
		for i in 12:
			await get_tree().physics_frame
		_player.set_physics_process(false)
		_ok(absf(_player.global_position.y - well.global_position.y + 3.2) < 0.16, district + " shaft has a real unobstructed floor")
		var checkpoint: Array = SaveSystem._read_player_pos()
		_ok(checkpoint.size() == 3 and float(checkpoint[1]) > well.global_position.y, district + " Continue and slot checkpoints resume safely above the well")
		well.get_node("Stash").interact(_player)
		var coins := CoinWallet.get_coins()
		well._claim_stash()
		_ok(well._spent and coins == CoinWallet.get_coins(), district + " stash cannot duplicate")
		var ladder := well.get_node("Ladder")
		_ok(ladder.can_interact() and _player.global_position.distance_to(ladder.global_position) < 3.2, district + " ladder stays in interaction reach")
		var interactor := _player.get_node("Interactor") as Interactor
		var aim := interactor._aim
		aim.look_at(ladder.global_position)
		interactor._refresh_target()
		_ok(interactor.current_target() == ladder and interactor._has_clear_ray(ladder), district + " real Interact can target the ladder")
		InputService.request_interact()
		_ok(_player.global_position.y > well.global_position.y and not _player.get_meta("inside_well", false), district + " ladder exits safely")
		var cap_hit := _player.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(well.global_position + Vector3.UP * 2.0, well.global_position + Vector3.DOWN * 5.0, 1, [_player.get_rid()]))
		_ok(cap_hit.get("collider") == well._cap, district + " street cap supports enemies over the opening")
		await get_tree().process_frame

func _freeze_enemies() -> void:
	for enemy: Node in get_tree().get_nodes_in_group(&"enemies"):
		enemy.set_process(false)
		enemy.set_physics_process(false)

func _finish() -> void:
	print("[pack1] DONE fails=%d" % _fails)
	GameManager.quit_game(0 if _fails == 0 else 1)

func _ok(condition: bool, message: String) -> void:
	if not condition:
		_fails += 1
	print("[pack1] %s %s" % ["PASS" if condition else "FAIL", message])
