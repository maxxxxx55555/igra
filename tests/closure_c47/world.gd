extends Node3D
## Run on a fresh disposable APPDATA with res://tests/closure_c47/world.tscn -- live <APPDATA>.
## The campaign, map_bonuses and mobile_combat suites cover the rest of the world route.

var checks := 0
var failures := 0
var player: CharacterBody3D


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != "live" or not OS.get_user_data_dir().simplify_path().begins_with(args[1].simplify_path() + "/"):
		printerr("A disposable profile is required")
		get_tree().quit(1)
		return
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func _run() -> void:
	# A script error ends this function without a verdict: the run then ends in red. A quit(1) up here raced the slow quit below.
	get_tree().create_timer(100.0).timeout.connect(get_tree().quit.bind(1))
	SaveSystem.mark_onboard_done()
	GameManager._change_state(GameManager.GameState.PLAYING)
	player = preload("res://scenes/player/player_3d.tscn").instantiate()
	add_child(player)
	player.set_physics_process(false)
	_torch_hand()
	_hand_is_no_wall()
	_photo_daily()
	_modifiers()
	_events()
	_shop()
	_quests()
	_archive()
	_hints()
	print("WORLD_C47 failures=%d checks=%d" % [failures, checks])
	GameManager.quit_game(0 if failures == 0 else 1)


## The torch hangs a hand under the eye, standing and crouched, and a shot lights the ground round its beam.
## The guard makes walls of bare meshes. The hand in front of the eye is none.
func _hand_is_no_wall() -> void:
	var place := Node3D.new()
	var eye := Camera3D.new()
	var hand := MeshInstance3D.new()
	var wall := MeshInstance3D.new()
	hand.mesh = BoxMesh.new()
	wall.mesh = BoxMesh.new()
	add_child(place)
	place.add_child(eye)
	eye.add_child(hand)
	place.add_child(wall)
	var guard: Node = preload("res://scripts/overhaul/AntiTunnelCollisionGuard.gd").new()
	guard.call("harden_world_colliders", place)
	_check(hand.get_child_count() == 0, "the hand in front of the eye is no wall")
	_check(wall.get_child_count() == 1 and wall.get_child(0) is StaticBody3D, "a bare wall still stops the player")
	guard.free()
	place.queue_free()


func _torch_hand() -> void:
	var eye := Camera3D.new()
	eye.set_script(preload("res://scripts/core/camera_follow_3d.gd"))
	add_child(eye)
	eye.set_process(false)
	eye.set_physics_process(false)
	player._fps_cam = eye
	for crouched: bool in [false, true, false]:
		player._crouch_toggled = crouched
		for _i in 60:
			player._update_crouch_body(0.05)
		var over: float = player.flashlight_pivot.position.y - float(eye.fps_eye_height)
		_check(is_equal_approx(over, -0.25), "the torch is %.2f m from the eye, crouched %s" % [over, crouched])
		_check(float(eye.fps_eye_height) < 0.55 if crouched else float(eye.fps_eye_height) > 0.85, "the eye follows the crouch key")
	player._fps_cam = null
	eye.free()
	var flare := preload("res://scripts/effects/muzzle_flare.gd")
	var gun := flare.new()
	gun.setup(&"pistol")
	add_child(gun)
	gun.fire(1.0)
	_check(is_equal_approx(flare.street_glow, 1.0), "a shot opens the dark edge of the beam")
	gun._process(0.0)
	for _i in 12:
		gun._process(0.02)
	_check(is_zero_approx(flare.street_glow), "the dark edge closes after the shot")
	gun.fire(1.0)
	gun.free()
	_check(is_zero_approx(flare.street_glow), "a gun put away in mid shot leaves no open edge")
	var film: CanvasLayer = preload("res://scripts/post_process_overlay.gd").new()
	add_child(film)
	var fire := OmniLight3D.new()
	fire.add_to_group(&"open_fire")
	add_child(fire)
	# Cycle 49 took the dark edge away for good: neither a far fire nor a near one may bring it back.
	for metres: float in [20.0, 5.0]:
		fire.global_position = Vector3(0, 0, -metres)
		film._process(0.1)
		_check(is_zero_approx(_dark_edge(film)), "no dark edge round the beam with a fire at %d m" % int(metres))
	var falloff := preload("res://assets/shaders/torch_falloff.gdshaderinc")
	_check(falloff.code.contains("const float torch_dim = 0.0;"), "the picture passes cannot darken the beam's edge")
	fire.free()
	film.free()


## The most any full-screen pass takes from the picture round the beam.
func _dark_edge(film: CanvasLayer) -> float:
	var most := 0.0
	for pass_rect: ColorRect in [film._vignette, film._grade]:
		var mat := pass_rect.material as ShaderMaterial if pass_rect != null else null
		var dim: Variant = mat.get_shader_parameter(&"torch_dim") if mat != null else null
		if dim != null:
			most = maxf(most, float(dim))
	return most


func _photo_daily() -> void:
	var daily := DailyChallengeManager
	daily._today = daily._templates.filter(func(row: Dictionary) -> bool: return row.id == "photo_01")[0]
	daily._today_id = daily._today.id
	var before := CoinWallet.get_coins()
	var reward := daily.reward_for_days(daily.reward_days())
	var paths: Array[String] = []
	var record := func(path: String) -> void: paths.append(path)
	EventBus.photo_captured.connect(record)
	var mode: Variant = UIManager._photo
	UIManager.toggle_photo()
	_check(mode.active, "photo view opens")
	if mode.has_method("_save_shot"):
		mode._save_shot(null)
		_check(paths.is_empty() and mode._shots == 0 and daily.get_progress() == 0, "an empty frame never counts")
		var frame := Image.create(8, 4, false, Image.FORMAT_RGB8)
		frame.fill(Color.ORANGE)
		mode._save_shot(frame)
		_check(daily.is_completed_today() and CoinWallet.get_coins() == before + reward, "a saved photo pays the daily")
		mode._save_shot(frame)
		_check(CoinWallet.get_coins() == before + reward, "the same daily pays once")
	_check(paths.size() == 2 and paths[0] != paths[1] and mode._shots == 2, "two quick photos produce distinct saves")
	for path in paths:
		var saved := Image.load_from_file(path)
		_check(saved != null and saved.get_size() == Vector2i(8, 4) and saved.get_pixel(0, 0).to_html() == Color.ORANGE.to_html(), "PNG contains captured pixels")
	EventBus.photo_captured.disconnect(record)
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_P
	mode._unhandled_input(key)
	_check(not mode.active, "photo shortcut exits without opening the pause menu")
	if mode.active:
		UIManager.back()


func _modifiers() -> void:
	var crawler := preload("res://scenes/enemies/crawler_3d.tscn").instantiate() as BaseMonster
	var hunter := preload("res://scenes/enemies/hunter_3d.tscn").instantiate() as BaseMonster
	add_child(crawler)
	add_child(hunter)
	crawler.player_ref = player
	var normal := hunter._hearing_scale()
	var loot := NewGamePlus.get_loot_chance_multiplier()
	NewGamePlus._active_modifiers = ["whisper"]
	_check(is_equal_approx(hunter._hearing_scale(), normal * 0.7), "Whisper narrows Hunter hearing")
	_check(is_equal_approx(NewGamePlus.get_loot_chance_multiplier(), loot * 0.9), "Whisper costs loot")
	crawler._change_state(BaseMonster.State.IDLE)
	EventBus.noise_emitted.emit(Vector2(8.5, 0), 10.0)
	_check(crawler.ai_state == BaseMonster.State.INVESTIGATE, "Whisper leaves other creatures' hearing intact")
	crawler._change_state(BaseMonster.State.IDLE)
	NewGamePlus._active_modifiers = ["ghost"]
	EventBus.noise_emitted.emit(Vector2.ZERO, 8.0)
	_check(crawler.ai_state == BaseMonster.State.IDLE, "Ghost suppresses Crawler tracking")
	crawler.take_damage(1.0)
	_check(crawler.ai_state not in BaseMonster.COMBAT_STATES, "a hit cannot provoke a Ghost chase")
	for i in 5:
		EventBus.hallucination_heard.emit()
	_check(not AchievementManager.is_unlocked(&"ach_20"), "Ghost blocks achievements")
	NewGamePlus._active_modifiers = ["sprint"]
	var before := CoinWallet.get_coins()
	EventBus.hallucination_heard.emit()
	_check(AchievementManager.is_unlocked(&"ach_20") and CoinWallet.get_coins() == before + 150, "Sprint scales the achievement payout")
	EventBus.hallucination_heard.emit()
	_check(CoinWallet.get_coins() == before + 150, "achievement pays once")
	NewGamePlus._active_modifiers = []
	crawler.free()
	hunter.free()


## A cover that knocked and a wet lens are each explained once, and never with the hints switched off.
func _hints() -> void:
	var hud := preload("res://scenes/ui/hud_3d.tscn").instantiate()
	add_child(hud)
	var cover: Node = load("res://scripts/overhaul/ManholeAmbushDirector.gd").new()
	var lens := RainLensWipeDirector.new()
	for director: Node in [cover, lens]:
		director.process_mode = Node.PROCESS_MODE_DISABLED
		add_child(director)
	hud._slot_items[3] = &"rag_cloth"
	hud._hp = 100.0
	hud._bat = 1.0
	hud._hints_shown.clear()
	hud._poll_context_hints()
	_check(hud._hints_shown.is_empty(), "no tip without a reason")
	cover.has_knocked = true
	lens.wetness = 0.9
	SettingsManager.set_setting("hints", false)
	hud._poll_context_hints()
	_check(hud._hints_shown.is_empty(), "the Hints switch silences the new tips")
	SettingsManager.set_setting("hints", true)
	hud._poll_context_hints()
	_check(hud._hints_shown.keys() == ["manhole"], "a knocking cover is explained")
	cover.has_knocked = false
	hud._poll_context_hints()
	_check(hud._hints_shown.keys() == ["manhole", "lens"], "a wet lens names the rag")
	_check(LocalizationManager.t("HUD_HINT_LENS_TOUCH") != "HUD_HINT_LENS_TOUCH", "the tip has its text")
	for node: Node in [hud, cover, lens]:
		node.free()


func _events() -> void:
	var lamp := preload("res://scenes/props/streetlight_3d.tscn").instantiate()
	lamp.district_id = &"suburbs"
	add_child(lamp)
	PowerGrid.advance_district(&"suburbs", DistrictData.Stage.STREETS)
	_check(lamp.is_powered(), "street is live before the outage")
	player.flashlight_enabled = true
	player._beam_ramp = 1.0
	player._update_low_battery_flicker()
	var energy: float = player.flashlight.light_energy
	RandomEvents._play_event(RandomEvents.Ev.SURGE)
	player._update_low_battery_flicker()
	_check(energy > 0.0 and player.flashlight.light_energy < energy, "a surge dips the real beam")
	RandomEvents._play_event(RandomEvents.Ev.BLACKOUT)
	_check(not lamp.is_powered() and lamp._outage > 0.0, "a local outage removes shelter without NG+")
	lamp._process(16.0)
	_check(lamp.is_powered(), "an outage ends without another repair")
	for event in [RandomEvents.Ev.DISTRESS, RandomEvents.Ev.ACCIDENT]:
		NoisePropagation.clear()
		RandomEvents._play_event(event)
		_check(NoisePropagation._sources.size() == 1, "event %s reaches the 3D hearing system" % event)
	lamp.free()


func _shop() -> void:
	CoinWallet.add(20000)
	var slots: int = InventoryManager.stats.base_slots
	var capacity: float = InventoryManager.stats.capacity_kg
	var energy: float = player._base_flashlight_energy
	for id: StringName in UpgradeSystem.UPGRADE_TABLE:
		var before := CoinWallet.get_coins()
		var price := ShopService.upgrade_price(id)
		ShopService.buy(id)
		ShopService.buy(id)
		_check(price > 0 and ShopService.is_owned(id) and CoinWallet.get_coins() == before - price, "%s bought once" % id)
	_check(InventoryManager.stats.base_slots == slots + 4 and InventoryManager.stats.capacity_kg == capacity + 10.0, "shop upgrades expand the pack")
	_check(player._base_flashlight_energy > energy and player._shop_flashlight_drain_mult() < 1.0, "shop upgrades reach the active beam")


func _quests() -> void:
	InventoryManager.from_dict({})
	InventoryManager.try_add(&"metal", 10, false)
	var bench := preload("res://scripts/ui/workbench.gd").new()
	add_child(bench)
	bench.show()
	bench._select_recipe(3)
	bench._change_qty(4)
	bench._create_btn.pressed.emit()
	_check(InventoryManager.count_of(&"lockpick") == 5, "batch crafted through the workbench")
	bench.free()
	for id: StringName in [&"suburbs", &"residential"]:
		PowerGrid.advance_district(id, DistrictData.Stage.FULL)
	for zone in ["industrial", "school"]:
		var scene := load(DistrictSceneFactory.district_scene_path(zone)).instantiate() as Node3D
		for trigger in scene.get_children():
			if trigger.get_script() == preload("res://scripts/world/quest_zone_trigger.gd"):
				scene.remove_child(trigger)
				trigger.owner = null
				add_child(trigger)
				trigger.body_entered.emit(player)
				trigger.free()
		scene.free()
	for i in 3:
		EventBus.secret_found.emit(StringName("secret_suburbs_%02d" % (i + 1)))
	for quest: Dictionary in QuestManager.quests.values():
		if quest.type == "KILL":
			for i in int(quest.target_count):
				EventBus.enemy_killed.emit(StringName(quest.target))
		elif quest.type == "COLLECT":
			EventBus.item_picked_up.emit(StringName(quest.target), int(quest.target_count))
	DistrictManager.current_district = "substation"
	var screens := preload("res://scripts/ui/screens.gd").new()
	screens.name = "Screens"
	add_child(screens)
	_check(PuzzleSystem.start_puzzle("fuse_substation"), "start substation cable puzzle")
	for puzzle in screens.find_children("*", "Control", true, false):
		if puzzle.get_script() == preload("res://scripts/ui/puzzle_cables.gd"):
			for bank: Array in puzzle.LEVELS:
				for pin in bank.size():
					puzzle._selected_source = pin
					puzzle._connect_socket(pin)
	_check(PuzzleSystem.is_grid_shunted(&"substation"), "solving the cable puzzle shunts the grid")
	screens.hide_all()
	_check(QuestManager.quests.size() == 20, "entire quest roster")
	for quest: Dictionary in QuestManager.quests.values():
		_check(quest.done and quest.progress == quest.target_count, "%s completed and paid" % quest.id)


func _archive() -> void:
	var archive := preload("res://scripts/ui/codex_ui.gd").new()
	add_child(archive)
	archive.show()
	for tab: Dictionary in archive.TABS:
		archive.open_tab(tab.id)
		_check(archive.current_tab() == tab.id and archive._pages[tab.id].is_visible_in_tree(), "archive page %s" % tab.id)
