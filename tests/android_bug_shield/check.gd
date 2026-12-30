extends Node
## Android interaction and render smoke gate, using the production scenes and modal owners.
const Touch := preload("res://tests/android_bug_shield/touch_guard.gd")
const Mapping := preload("res://tests/android_bug_shield/shot_mapping.gd")
const EngineChecks := preload("res://scripts/tools/rc16/engine_checks.gd")
const PROFILES := [Vector2i(1600, 720), Vector2i(800, 360), Vector2i(720, 405)]
const SAMPLES := 12
const CYCLES := 3
# Hold shared resources across scene swaps and district rebuilds.
const VISUAL_QUALITY := preload("res://assets/config/visual_quality.tres")
const GAME := preload("res://scenes/main_3d.tscn")
const MENU := preload("res://scenes/ui/main_menu.tscn")
const DIFFICULTY := preload("res://scenes/ui/difficulty_screen.tscn")
var _textures: Array[Texture2D] = []
var _tree: SceneTree
var _spy := EngineChecks.Spy.new()
var _touch := Touch.new()
var _headless := DisplayServer.get_name() == "headless"
# Live GLES3 includes cold shader compilation and VSync waits.
var _limit_ms := 35000 if _headless else 65000
var _start: int
var _baseline: int
var _failed := 0
var _screens := 0

func _ready() -> void:
	if not scene_file_path.is_empty():
		# The test scene itself will be replaced by Boot.
		get_tree().root.add_child.call_deferred(get_script().new())
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_tree = get_tree()
	_start = Time.get_ticks_msec()
	preload("res://scripts/tools/qa_watchdog.gd").arm(self, "android_bug_shield", 55000 if _headless else 80000)
	if not _protect_profile():
		printerr("BUG_SHIELD ABORT: cannot protect the save profile")
		_tree.quit(2)
		return
	OS.add_logger(_spy)
	_run.call_deferred()

func _protect_profile() -> bool:
	# QaLaunchGuard auto-detects tools/ but not tests/. Keep actual focus loss
	# enabled: setting qa_launch would suppress the code under test.
	if not OS.is_debug_build():
		return false
	if OS.get_environment("TLS_UDG_GUARDED") == "1" or not QaLaunchGuard._owned_snapshot.is_empty():
		return true
	var base := OS.get_user_data_dir()
	var snap := base + QaLaunchGuard.SNAPSHOT_SUFFIX
	if DirAccess.dir_exists_absolute(snap) or not preload("res://scripts/core/qa_launch_guard.gd").snapshot(base, snap, OS.get_process_id()):
		return false
	QaLaunchGuard._owned_snapshot = snap
	return true

func _require(ok: bool, reason: String) -> bool:
	if not ok:
		_failed += 1
		printerr("BUG_SHIELD FAIL ", reason)
	return ok

func _run() -> void:
	seed(7644)
	var window := _tree.root
	var profile: Vector2i = PROFILES[0]
	for candidate: Vector2i in PROFILES:
		if OS.get_cmdline_user_args().has("--phone-%dx%d" % [candidate.x, candidate.y]):
			profile = candidate
	_touch.bounds = Rect2(Vector2.ZERO, Vector2(profile))
	window.content_scale_size = profile
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	window.size = profile
	AudioServer.set_bus_mute(0, true)
	QualityManager.enabled = false
	SettingsManager.set_graphics_tier(0)
	SettingsManager.set_setting("reduce_ui_motion", true)
	SaveSystem.mark_onboard_done()  # Modal-cycling checks exercise game screens; _onboarding() below resets and tests the lesson.
	await _tree.process_frame
	await _tree.process_frame
	_baseline = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_require(window.get_visible_rect() == _touch.bounds, "viewport: %s" % window.get_visible_rect())
	if not _headless:
		_require(window.size == profile, "physical resolution: %s" % window.size)
	_check_assets()
	_check_translations()
	Routes.goto(Routes.BOOT)
	if not await _wait(Routes.MENU):
		await _finish()
		return
	for cycle in CYCLES:
		if not _press(_tree.current_scene, "Difficulty") or not await _wait(Routes.DIFFICULTY):
			await _finish()
			return
		await _inspect(_tree.current_scene as Control, "Difficulty")
		if not _press(_tree.current_scene, "Back") or not await _wait(Routes.MENU):
			await _finish()
			return
		_require(not _tree.paused, "Difficulty pause leak")
	var packed := load(Routes.GAME) as PackedScene
	if not _require(packed != null, "game scene missing"):
		await _finish()
		return
	MusicManager._unlock_audio()
	SaveSystem.mark_onboard_done()
	TutorialSystem.call("_skip_tutorial")
	Routes.start_game()
	if not await _wait(Routes.GAME, &"suburbs"):
		await _finish()
		return
	await _sample(&"suburbs")
	DistrictManager.current_district = "power_station"
	EventBus.district_entered.emit(&"power_station")
	if not await _wait(Routes.GAME, &"power_station"):
		await _finish()
		return
	await _sample(&"power_station")
	# frame_post_draw can run while the last frame's finished tweens
	# are still valid. Deliver lifecycle events at the next frame boundary.
	await _tree.process_frame
	# Keep the requested VSync mode. The gameplay FPS cap is unnecessary
	# for layout work after both live district samples are complete.
	var cap := Engine.max_fps
	Engine.max_fps = 0
	for cycle in CYCLES:
		await _cycle(cycle)
	Engine.max_fps = cap
	await _finish()

func _wait(path: String, district: StringName = &"") -> bool:
	var deadline := mini(_start + _limit_ms, Time.get_ticks_msec() + 40000)
	while is_inside_tree() and Time.get_ticks_msec() < deadline:
		var current := _tree.current_scene
		if is_instance_valid(current) and current.scene_file_path == path:
			if district == &"":
				return true
			var world := current.get_node_or_null("WorldRuntime")
			if (GameManager.is_playing() and not _tree.paused and not UIManager.is_boot_curtain_active() and world != null
					and StringName(world.call("current_district")) == district and not world.get("_loading")
					and _tree.get_first_node_in_group(&"player") != null):
				return true
		await _tree.process_frame
	return _require(false, "transition timeout: %s %s" % [path, district])

func _press(screen: Node, button: String) -> bool:
	var target := screen.find_child(button, true, false) as Button if is_instance_valid(screen) else null
	if not _require(target != null and target.is_visible_in_tree() and not target.disabled, button + " unavailable"):
		return false
	target.pressed.emit()
	return true

# Container sorts run before idle timers, so a tab can be checked before drawing.
func _wait_for_layout() -> void:
	await _tree.create_timer(0.0).timeout

func _inspect(screen: Control, label: String, expand_codex: bool = false) -> void:
	_screens += 1
	# Inspect the existing layout first. A language change rebuilds even
	# hidden screens, so switching twice per visit wastes a full rebuild.
	var first := "en" if LocalizationManager.current_lang == "en" else "ru"
	for lang in [first, "en" if first == "ru" else "ru"]:
		LocalizationManager.set_language(lang, false)
		# The first layout only needs the deferred Container sort. A locale
		# rebuild also needs the frame boundary to retire queued controls.
		# Inventory fits its scaled canvas on resize at the frame boundary.
		if lang == first and label != "inventory":
			await _wait_for_layout()
		else:
			await _tree.process_frame
		_require(LocalizationManager.current_lang == lang, label + " locale")
		await _touch.inspect(screen, label + "/" + lang)
		# Every cycle opens and checks Journal. Also exercise all seven
		# lazy, secondary Codex pages in both languages on the final pass.
		if expand_codex and label == "journal" and is_instance_valid(screen):
			var buttons: Array = screen.get("_buttons")
			var content := screen.get("_content") as Control
			var pages: Array = preload("res://scripts/ui/codex_ui.gd").TABS
			if _require(buttons.size() == pages.size(), "missing Codex tabs"):
				for i in range(1, buttons.size()):
					(buttons[i] as Button).pressed.emit()
					await _wait_for_layout()
					if not is_instance_valid(screen):
						_require(false, "Codex closed during tab switch")
						break
					_require(screen.call("current_tab") == pages[i].id, "Codex tab %d" % i)
					await _touch.inspect(content, "codex/%s/%s" % [pages[i].id, lang], false)
				(buttons[0] as Button).pressed.emit()
		if label == "workbench" and is_instance_valid(screen):
			var buttons: Array = screen.get("_tabs")
			if _require(buttons.size() == 3, "missing Workbench tabs"):
				(buttons[1] as Button).pressed.emit()
				await _wait_for_layout()
				if not is_instance_valid(screen):
					_require(false, "Workbench disappeared")
					continue
				_require(screen.get("_active_tab") == 1, "missing Salvage page")
				await _touch.inspect(screen.get("_salvage_panel"), "salvage/" + lang, false)
				(buttons[2] as Button).pressed.emit()
				await _wait_for_layout()
				if not is_instance_valid(screen):
					_require(false, "Workbench disappeared")
					continue
				_require(screen.get("_active_tab") == 2, "missing Kit page")
				await _touch.inspect(screen.get("_kit_panel"), "kit/" + lang, false)
				(buttons[0] as Button).pressed.emit()
		if label == "settings" and is_instance_valid(screen):
			# Locale changes rebuild every page. Visit each after layout,
			# not just the initially visible Game tab.
			var pages := screen.find_children("*", "TabContainer", true, false)
			if not _require(not pages.is_empty(), "missing settings tabs"):
				continue
			var tabs := pages.back() as TabContainer
			for i in range(1, tabs.get_tab_count()):
				tabs.current_tab = i
				await _wait_for_layout()
				if not is_instance_valid(tabs):
					_require(false, "settings disappeared during tab switch")
					break
				await _touch.inspect(tabs.get_tab_control(i), "settings%d/%s" % [i, lang])
			if is_instance_valid(tabs):
				tabs.current_tab = 0

func _released(label: String) -> void:
	_require(not _tree.paused and GameManager.is_playing() and not UIManager.is_hud_blocked(),
		label + " did not release controls: " + str(UIManager._open_blocking))

func _background(focus_first: bool) -> void:
	var events := [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]
	if not focus_first:
		events.reverse()
	events.append_array([NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN])
	for what in events:
		_tree.root.propagate_notification(what)
	_require(_tree.paused and UIManager._is_open(&"pause"), "lifecycle lost foreground pause")

func _cycle(index: int) -> void:
	_background(index % 2 == 0)
	await _inspect(UIManager._cache.get(&"pause"), "Pause")
	_background(index % 2 != 0)
	UIManager.back()
	_released("Pause")
	await _shop()
	for scenario in ["inventory", "map", "map_district"]:
		if not is_instance_valid(_tree) or not is_inside_tree():
			return
		Mapping.Shot.open_capture(_tree, scenario)
		var world_map := _tree.get_first_node_in_group(&"progressive_map")
		var screen := UIManager._cache.get(&"inventory") as Control
		if scenario != "inventory":
			screen = world_map.get("_overlay_root") as Control if world_map != null else null
		await _inspect(screen, scenario)
		_require(Mapping.verify(_tree, scenario), "ShotTool mapping: " + scenario)
		UIManager.back()
		_released(scenario)
	# Leave lazy Codex pages until the other overlays have been checked.
	for id in [&"workbench", &"settings", &"journal"]:
		UIManager.open(id)
		var actual: StringName = &"codex" if id == &"journal" else id
		var screen := UIManager._cache.get(actual) as Control
		await _inspect(screen, id, index == CYCLES - 1)
		if id == &"journal":
			_require(is_instance_valid(screen) and screen.call("current_tab") == &"journal", "journal tab")
		UIManager.back()
		_released(id)
	await _onboarding()
	GameManager.trigger_death()
	await _inspect(UIManager._cache.get(&"death"), "Death")
	GameManager.respawn_after_death()
	await _tree.process_frame
	_released("Death")
	print("BUG_SHIELD cycle=%d screens=%d" % [index + 1, _screens])

func _shop() -> void:
	var current := _tree.current_scene
	var shop := current.get_node_or_null("Screens") if current else null
	if not _require(shop != null, "missing shop host"):
		return
	shop.call("show_screen", "Shop")
	for index in 3:
		var tabs: Array = shop.get("_shop_tab_buttons")
		if not _require(tabs.size() == 3, "shop tab count"):
			break
		(tabs[index] as Button).pressed.emit()
		var data: Dictionary = shop.get("_screen_data")
		await _inspect(data["Shop"]["card"], "Shop%d" % index)
		_require(shop.get("_shop_tab") == index, "wrong shop tab %d" % index)
	UIManager.back()
	_released("Shop")

func _onboarding() -> void:
	var current := _tree.current_scene
	var overlay := current.get_node_or_null("OnboardingOverlay") if current else null
	if not _require(overlay != null, "missing onboarding"):
		return
	SaveSystem._onboard_done = false
	var prev_harness: bool = TutorialSystem.harness
	TutorialSystem.harness = true
	overlay.call("_on_game_started")
	var screen := overlay.get("_root") as Control
	await _inspect(screen, "Onboarding")
	for i in preload("res://scripts/ui/onboarding_overlay.gd").PANELS.size():
		if not _press(screen, "NextBtn"):
			break
	TutorialSystem.harness = prev_harness
	_require(SaveSystem.is_onboard_done() and not overlay.get("_showing"), "onboarding did not finish")
	_released("Onboarding")

func _check_assets() -> void:
	var names: Array[String] = []
	for surface in ["wet_asphalt", "soviet_panel", "aged_brick"]:
		for kind in ["albedo", "normal", "roughness"]:
			names.append("pbr_trillion/%s_%s" % [surface, kind])
	for art in ["gameover_flashlight", "journal_paper", "survivor_equipment_silhouette"]:
		names.append("screens_v2/" + art)
	for card in ["01_spawn", "02_light", "03_streetlight", "04_district"]:
		names.append("onboard_v2/onboard_%s_256x144" % card)
	var valid := 0
	for file in names:
		var texture := ResourceLoader.load("res://assets/textures/%s.webp" % file) as Texture2D
		if _require(texture != null and texture.get_width() > 0 and texture.get_height() > 0, file):
			_textures.append(texture)
			valid += 1
	_require(valid == 16, "texture count")
	print("BUG_SHIELD textures=%d/16" % valid)

func _check_translations() -> void:
	var en := LocalizationManager._read_json("res://data/i18n/en.json")
	var ru := LocalizationManager._read_json("res://data/i18n/ru.json")
	_require(not en.is_empty() and en.size() == ru.size(), "locale counts")
	for key in en:
		for table: Dictionary in [en, ru]:
			var value: Variant = table.get(key)
			_require(value is String and not value.strip_edges().is_empty(), "missing key " + str(key))

func _sample(district: StringName) -> void:
	for i in 3:
		await _tree.process_frame
	var current := _tree.current_scene
	if not is_instance_valid(current) or current.scene_file_path != Routes.GAME:
		_require(false, "lost game scene")
		return
	var materials := 0
	for instance in current.find_children("*", "MeshInstance3D", true, false):
		var mesh := instance as MeshInstance3D
		if mesh.mesh == null:
			continue
		for i in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(i)
			# A surface without an override uses Godot's default material.
			if material != null:
				materials += 1
				_require(material.get_rid().is_valid(), "invalid material: " + str(mesh.get_path()))
				if material is ShaderMaterial:
					var shader := (material as ShaderMaterial).shader
					_require(shader != null and not shader.code.is_empty(), "invalid shader: " + str(mesh.get_path()))
	_require(materials > 0, "empty world: " + String(district))
	var peak_lights := 0
	var peak_draws := 0
	var times: Array[float] = []
	var prior := Time.get_ticks_usec()
	for i in SAMPLES:
		await _tree.process_frame
		var now := Time.get_ticks_usec()
		times.append(float(now - prior) / 1000.0)
		prior = now
		var lights := 0
		for node in _tree.get_nodes_in_group(&"budgeted_world_lights"):
			var light := node as Light3D
			if light != null and light.is_visible_in_tree() and light.light_energy > 0.001:
				lights += 1
		peak_lights = maxi(peak_lights, lights)
		if not _headless:
			await RenderingServer.frame_post_draw
			var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			peak_draws = maxi(peak_draws, draws)
	_require(peak_lights <= 4, "%s lights=%d" % [district, peak_lights])
	var metrics := "HEADLESS_RENDER_SKIP"
	if not _headless:
		_require(RenderingServer.get_current_rendering_method() == &"gl_compatibility", "wrong renderer")
		_require(peak_draws > 0 and peak_draws <= 125, "%s draws=%d" % [district, peak_draws])
		print("BUG_SHIELD vsync_mode=", DisplayServer.window_get_vsync_mode())
		times.sort()
		metrics = "draws=%d fps=%.1f p95_ms=%.2f" % [peak_draws, 1000.0 * SAMPLES / times.reduce(func(a: float, b: float) -> float: return a + b), times[ceili(SAMPLES * 0.95) - 1]]
	print("BUG_SHIELD %s lights=%d materials=%d %s" % [district, peak_lights, materials, metrics])

func _finish() -> void:
	GameManager.return_to_menu()
	Routes.to_menu()
	await _wait(Routes.MENU)
	# Flush deferred teardown before counting orphan nodes.
	await _tree.process_frame
	var delta := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - _baseline
	_require(delta == 0, "orphan delta=%d" % delta)
	for problem: String in _touch.errors:
		_require(false, problem + " " + str(_touch.errors[problem]))
	var elapsed := Time.get_ticks_msec() - _start
	_require(_screens == 39, "screen count=%d" % _screens)
	_require(elapsed < _limit_ms, "elapsed_ms=%d limit_ms=%d" % [elapsed, _limit_ms])
	OS.remove_logger(_spy)
	_require(_spy.seen.is_empty(), "engine errors: %s" % [_spy.seen.slice(0, 5)])
	print("BUG_SHIELD viewport=%s overlaps=%d clipped=%d" % [_touch.bounds.size, _touch.overlaps, _touch.clipped])
	print("BUG_SHIELD DONE screens=%d controls=%d labels=%d touch_or_text=%d errors=%d orphan_delta=%d elapsed_ms=%d fails=%d" % [
		_screens, _touch.controls, _touch.labels, _touch.errors.size(), _spy.seen.size(), delta, elapsed, _failed])
	GameManager.quit_game(0 if _failed == 0 else 1)
