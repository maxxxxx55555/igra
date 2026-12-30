extends Node

const HUD_SCENE := preload("res://scenes/ui/hud_3d.tscn")
const HUD_SCRIPT := preload("res://scripts/ui/hud_3d.gd")
const WEATHER_SCRIPT := preload("res://scripts/ui/weather_overlay.gd")
const EXPOSURE_SCRIPT := preload("res://scripts/ui/exposure_preview.gd")
const FIXTURE_ARG := "--c38-hud-android-profile"

class MockAdBridge extends RefCounted:
	signal completed(token: String, earned_reward: bool)
	signal privacy_changed

	var online := true
	var receipt := ""
	var reason := ""
	var cancelled := ""

	func isOnline() -> bool:
		return online

	func isAdShowing(_token: String) -> bool:
		return false

	func adFailure(token: String) -> String:
		return reason if token == receipt else ""

	func elapsedMillis() -> int:
		return Time.get_ticks_msec()

	func privacyOptionsRequired() -> bool:
		return false

	func requestReward(token: String, _unit: String, _test_mode: bool) -> void:
		receipt = token

	func takeEarnedReward(_token: String) -> bool:
		return false

	func cancelUnshown(token: String) -> void:
		cancelled = token

var checks := 0
var failures := 0

func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[c38_hud_android] FAIL: ", label)

func _run_isolated() -> int:
	var fixture := DirAccess.create_temp("tls-c38-hud-android")
	if fixture == null:
		printerr("[c38_hud_android] FAIL: could not create temp profile")
		return 1
	var home := fixture.get_current_dir()
	var env_key := "XDG_DATA_HOME"
	match OS.get_name():
		"Windows":
			env_key = "APPDATA"
		"macOS":
			env_key = "HOME"
	var had_home := OS.has_environment(env_key)
	var prior := OS.get_environment(env_key)
	OS.set_environment(env_key, home)
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		scene_file_path, "--quit-after", "300", "--", FIXTURE_ARG, home]), output, true)
	if had_home:
		OS.set_environment(env_key, prior)
	else:
		OS.unset_environment(env_key)
	var log_text := "\n".join(output).replace("\r\n", "\n")
	print(log_text.strip_edges())
	return 0 if code == 0 and log_text.contains("C38_HUD_ANDROID ") and log_text.contains("failures=0") else 1

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or args[0] != FIXTURE_ARG:
		get_tree().quit(_run_isolated())
		return
	if not OS.get_user_data_dir().simplify_path().begins_with(args[1].simplify_path() + "/"):
		printerr("[c38_hud_android] FAIL: profile was not isolated")
		get_tree().quit(1)
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await _test_crosshair_contrast()
	if not is_inside_tree():
		return
	await _test_weather_overlay()
	if not is_inside_tree():
		return
	_test_brightness_neutrality()
	await _test_android_lifecycle_and_back()
	if not is_inside_tree():
		return
	await _test_mobile_screens_ru_en()
	if not is_inside_tree():
		return
	await _test_six_slot_hotbar_clearance()
	if not is_inside_tree():
		return
	await _test_privacy_policy_modal()
	if not is_inside_tree():
		return
	var tree := get_tree()
	_test_ad_fallback_and_retry()
	print("C38_HUD_ANDROID checks=%d failures=%d" % [checks, failures])
	tree.quit(0 if failures == 0 else 1)

func _test_crosshair_contrast() -> void:
	var dark_bg := Color("#0a0c10")
	var sodium_bg := Color("#c89b52")
	var outline_on_sodium := HUD_SCRIPT.blend_over(HUD_SCRIPT.CROSSHAIR_OUTLINE_COLOR, sodium_bg)
	var outline_contrast: float = HUD_SCRIPT.wcag_contrast(outline_on_sodium, sodium_bg)
	expect(outline_contrast >= 3.0, "crosshair outline vs sodium >= 3.0:1 (got %.2f)" % outline_contrast)
	for state_name: String in HUD_SCRIPT._CROSSHAIR_NAMES:
		var fg: Color = HUD_SCRIPT._CROSSHAIR_NAMES[state_name]
		var fg_on_dark := HUD_SCRIPT.blend_over(fg, dark_bg)
		var c_dark: float = HUD_SCRIPT.wcag_contrast(fg_on_dark, dark_bg)
		expect(c_dark >= 3.0, "crosshair[%s] vs #0a0c10 >= 3.0:1 (got %.2f)" % [state_name, c_dark])
		var c_edge: float = HUD_SCRIPT.wcag_contrast(fg, HUD_SCRIPT.CROSSHAIR_OUTLINE_COLOR)
		expect(c_edge >= 3.0, "crosshair[%s] vs outline >= 3.0:1 (got %.2f)" % [state_name, c_edge])
	var reload_dark: float = HUD_SCRIPT.wcag_contrast(ThemeProvider.COLOR_SODIUM, dark_bg)
	expect(reload_dark >= 3.0, "reload arc sodium vs #0a0c10 >= 3.0:1 (got %.2f)" % reload_dark)
	expect(HUD_SCRIPT.RELOAD_OUTLINE_WIDTH >= HUD_SCRIPT.RELOAD_ARC_WIDTH + 2.0, "reload arc has dark outer backing")
	var hit_light: float = HUD_SCRIPT.wcag_contrast(ThemeProvider.COLOR_TEXT_LIGHT, dark_bg)
	expect(hit_light >= 3.0, "hitmarker light vs #0a0c10 >= 3.0:1 (got %.2f)" % hit_light)
	var hud := HUD_SCENE.instantiate()
	add_child(hud)
	await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(hud):
		expect(false, "crosshair test exited tree unexpectedly")
		return
	var xmat := hud._crosshair.material as ShaderMaterial
	var hmat := hud._hit_marker.material as ShaderMaterial
	expect(xmat != null and xmat.shader != null and bool(xmat.get_shader_parameter(&"use_fg_override")), "crosshair uses outline shader with fg override")
	expect(hmat != null and hmat.shader != null and not bool(hmat.get_shader_parameter(&"use_fg_override")), "hitmarker uses outline shader with vertex tint")
	expect(float(xmat.get_shader_parameter(&"outline_px")) >= 1.0, "crosshair outline width >= 1px")
	hud._update_crosshair(&"enemy")
	var shader_fg: Color = xmat.get_shader_parameter(&"fg_color")
	expect(shader_fg.is_equal_approx(HUD_SCRIPT._CROSSHAIR_NAMES["enemy"]), "crosshair state syncs shader fg_color")
	hud.queue_free()
	await get_tree().process_frame
	if not is_inside_tree():
		return

func _test_weather_overlay() -> void:
	for vp: Vector2 in [Vector2(1280, 720), Vector2(2400, 1080), Vector2(720, 405), Vector2(800, 360), Vector2(1600, 720)]:
		for rain: float in [0.25, 0.5, 1.0]:
			var count := int(40 * rain)
			for t: float in [0.0, 0.7, 2.3]:
				var min_x := INF
				var max_x := -INF
				var min_y := INF
				var max_y := -INF
				var quads := [0, 0, 0, 0]
				for i in count:
					var pt: Vector2 = WEATHER_SCRIPT.streak_point(i, vp, t)
					min_x = minf(min_x, pt.x)
					max_x = maxf(max_x, pt.x)
					min_y = minf(min_y, pt.y)
					max_y = maxf(max_y, pt.y)
					var q := (1 if pt.x >= vp.x * 0.5 else 0) + (2 if pt.y >= vp.y * 0.5 else 0)
					quads[q] += 1
				var tag := "%dx%d r=%.2f t=%.1f" % [int(vp.x), int(vp.y), rain, t]
				expect(min_x < vp.x * 0.25 and max_x > vp.x * 0.75, "rain X spans viewport " + tag)
				expect(min_y < vp.y * 0.25 and max_y > vp.y * 0.75, "rain Y spans viewport " + tag)
				expect(quads[0] > 0 and quads[1] > 0 and quads[2] > 0 and quads[3] > 0, "rain covers all 4 quadrants " + tag + " " + str(quads))
	# Check live WeatherOverlay anchor resize and tier/mute guards
	GameManager._change_state(GameManager.GameState.PLAYING)
	SettingsManager.set_setting("graphics_tier", 2)
	var sv := SubViewport.new()
	sv.size = Vector2i(1600, 720)
	add_child(sv)
	var overlay := WEATHER_SCRIPT.new()
	sv.add_child(overlay)
	await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(sv) or not is_instance_valid(overlay):
		expect(false, "weather overlay exited tree unexpectedly")
		return
	expect(overlay.size == Vector2(1600, 720), "WeatherOverlay fills 1600x720 viewport")
	sv.size = Vector2i(800, 360)
	await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(sv) or not is_instance_valid(overlay):
		expect(false, "weather overlay resize step 1 exited tree unexpectedly")
		return
	await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(sv) or not is_instance_valid(overlay):
		expect(false, "weather overlay resize step 2 exited tree unexpectedly")
		return
	expect(overlay.size == Vector2(800, 360), "WeatherOverlay resizes cleanly to 800x360")
	SettingsManager.set_setting("graphics_tier", 0)
	expect(not overlay.visible, "WeatherOverlay hidden on Low tier")
	SettingsManager.set_setting("graphics_tier", 2)
	expect(overlay.visible, "WeatherOverlay visible on High tier while playing")
	sv.queue_free()
	await get_tree().process_frame
	if not is_inside_tree():
		return

func _test_brightness_neutrality() -> void:
	expect(is_equal_approx(float(SettingsManager.get_setting("brightness", -1.0)), 1.0), "default brightness is neutral 1.0")
	expect(EXPOSURE_SCRIPT.swatch(0, 1.0) == Color.BLACK, "DARK_0px stays pure black at default brightness")
	expect(EXPOSURE_SCRIPT.swatch(1, 1.35).r > EXPOSURE_SCRIPT.swatch(1, 1.0).r, "positive daylight trim lifts near-black ramp")
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	var env := Environment.new()
	env.adjustment_enabled = false
	we.environment = env
	add_child(we)
	SettingsManager.set_brightness(1.0)
	expect(not env.adjustment_enabled and is_equal_approx(env.adjustment_brightness, 1.0), "neutral 1.0 leaves adjustment_enabled off when unused")
	SettingsManager.set_brightness(1.25)
	expect(env.adjustment_enabled and is_equal_approx(env.adjustment_brightness, 1.25), "non-neutral brightness enables adjustment")
	SettingsManager.set_brightness(1.0)
	we.free()

func _test_android_lifecycle_and_back() -> void:
	var prev_qa := QaLaunchGuard.qa_launch
	QaLaunchGuard.qa_launch = false
	UIManager.close_all_blocking(true)
	GameManager._change_state(GameManager.GameState.PLAYING)
	get_tree().paused = false
	# Write a debounced setting change and pause immediately (simulating OS background kill before 0.5s timer).
	SettingsManager.set_setting("show_fps", true)
	GameManager.notification(NOTIFICATION_APPLICATION_PAUSED)
	AudioManager.notification(NOTIFICATION_APPLICATION_PAUSED)
	expect(GameManager.is_paused() and get_tree().paused, "APPLICATION_PAUSED auto-pauses active gameplay")
	expect(AudioManager.is_suspended(), "APPLICATION_PAUSED suspends audio cleanly")
	var cfg := ConfigFile.new()
	expect(cfg.load(SettingsManager.CFG_PATH) == OK and bool((cfg.get_value("game", "settings", {}) as Dictionary).get("show_fps", false)),
		"APPLICATION_PAUSED flushes pending settings before OS kill")
	# Resume must keep combat paused until explicit user decision.
	GameManager.notification(NOTIFICATION_APPLICATION_RESUMED)
	AudioManager.notification(NOTIFICATION_APPLICATION_RESUMED)
	expect(GameManager.is_paused() and get_tree().paused, "APPLICATION_RESUMED never auto-resumes combat")
	expect(not AudioManager.is_suspended(), "APPLICATION_RESUMED unsuspends audio")
	# Hardware/gesture Back closes nested settings overlay first, then resumes gameplay.
	UIManager.open(&"settings")
	await get_tree().process_frame
	if not is_inside_tree():
		expect(false, "lifecycle settings test exited tree unexpectedly")
		return
	GameManager.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	expect(GameManager.is_paused() and not UIManager._is_open(&"settings"), "Back closes Settings while keeping Pause")
	GameManager.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	expect(GameManager.is_playing() and not get_tree().paused, "Back on Pause resumes gameplay")
	# Back during active gameplay opens Pause instead of exiting.
	GameManager.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	expect(GameManager.is_paused() and UIManager._is_open(&"pause") and not GameManager._quitting, "Back during gameplay toggles Pause safely")
	# Back during Death never silently quits app.
	UIManager.close_all_blocking(true)
	GameManager._change_state(GameManager.GameState.DEAD)
	get_tree().paused = false
	GameManager.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	expect(GameManager.is_dead() and not GameManager._quitting, "Back on Death never quits app mid-run")
	# FOCUS_OUT on Menu also flushes debounced settings.
	SettingsManager.set_setting("show_fps", false)
	GameManager._change_state(GameManager.GameState.MENU)
	GameManager.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	var cfg2 := ConfigFile.new()
	expect(cfg2.load(SettingsManager.CFG_PATH) == OK and not bool((cfg2.get_value("game", "settings", {}) as Dictionary).get("show_fps", true)),
		"APPLICATION_FOCUS_OUT flushes pending settings on Menu")
	GameManager.notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	UIManager.close_all_blocking(true)
	QaLaunchGuard.qa_launch = prev_qa

func _test_ad_fallback_and_retry() -> void:
	var old_bridge: Object = MapBonuses._bridge
	var mock := MockAdBridge.new()
	MapBonuses._bridge = mock
	mock.completed.connect(MapBonuses._on_ad_completed)
	var last_msg := [""]
	var listener := func(msg: String, _kind: String) -> void: last_msg[0] = msg
	EventBus.toast_requested.connect(listener)
	GameManager._change_state(GameManager.GameState.PLAYING)
	for locale: String in ["en", "ru"]:
		LocalizationManager.set_language(locale)
		mock.online = false
		last_msg[0] = ""
		expect(not MapBonuses.watch_ad() and not MapBonuses.ad_in_progress(), "offline watch_ad fails cleanly " + locale)
		expect(last_msg[0] == LocalizationManager.t("MAP_AD_OFFLINE") and not last_msg[0].begins_with("MAP_"), "offline message localized " + locale)
		mock.online = true
		mock.reason = "no_fill"
		last_msg[0] = ""
		expect(MapBonuses.watch_ad(), "online no_fill starts request " + locale)
		mock.completed.emit(mock.receipt, false)
		expect(not MapBonuses.ad_in_progress() and last_msg[0] == LocalizationManager.t("AD_NO_FILL") and not last_msg[0].begins_with("AD_"), "no_fill localized & unlocks " + locale)
	EventBus.toast_requested.disconnect(listener)
	if mock.completed.is_connected(MapBonuses._on_ad_completed):
		mock.completed.disconnect(MapBonuses._on_ad_completed)
	MapBonuses._bridge = old_bridge
	# Death -> Retry is 1 tap.
	GameManager._change_state(GameManager.GameState.DEAD)
	var death := preload("res://scripts/ui/death_screen.gd").new()
	add_child(death)
	expect(is_instance_valid(death._b) and not death._b.disabled, "death screen retry button ready")
	death._b.pressed.emit()
	expect(GameManager.is_playing() and Routes.pending_path == Routes.GAME, "death screen retry returns to PLAYING and routes GAME in 1 tap")
	death.free()

func _has_raw_key(text: String) -> bool:
	for prefix: String in ["KEY_", "HUD_", "SETTINGS_", "DEATH_", "VICTORY_", "UI_", "MAP_STAGE_", "BTN_", "OPT_"]:
		if text.contains(prefix):
			return true
	return false

func _test_mobile_screens_ru_en() -> void:
	GameManager._change_state(GameManager.GameState.PAUSED)
	var screen_paths := {
		"pause": "res://scripts/ui/pause_menu.gd",
		"settings": "res://scripts/ui/settings_screen.gd",
		"inventory": "res://scripts/ui/inventory_ui.gd",
		"death": "res://scripts/ui/death_screen.gd",
		"win": "res://scripts/ui/win_screen.gd",
	}
	for vp: Vector2i in [Vector2i(1600, 720), Vector2i(800, 360), Vector2i(720, 405)]:
		var sv := SubViewport.new()
		sv.size = vp
		add_child(sv)
		var vp_rect := Rect2(Vector2.ZERO, Vector2(vp)).grow(1.5)
		for locale: String in ["en", "ru"]:
			LocalizationManager.set_language(locale)
			for screen_name: String in screen_paths:
				var scr := (load(screen_paths[screen_name]) as Script).new() as Control
				sv.add_child(scr)
				await get_tree().process_frame
				if not is_inside_tree() or not is_instance_valid(sv) or not is_instance_valid(scr):
					expect(false, "mobile screen frame 1 exited tree unexpectedly")
					return
				await get_tree().process_frame
				if not is_inside_tree() or not is_instance_valid(sv) or not is_instance_valid(scr):
					expect(false, "mobile screen frame 2 exited tree unexpectedly")
					return
				var tag := "%s %dx%d %s" % [screen_name, vp.x, vp.y, locale]
				var raw_hits: Array[String] = []
				var small_btns: Array[String] = []
				var clipped: Array[String] = []
				for node in scr.find_children("*", "Label", true, false):
					var lbl := node as Label
					if lbl != null and lbl.is_visible_in_tree() and _has_raw_key(lbl.text):
						raw_hits.append(lbl.text)
				for node in scr.find_children("*", "Button", true, false):
					var btn := node as Button
					if btn == null or not btn.is_visible_in_tree():
						continue
					if _has_raw_key(btn.text):
						raw_hits.append(btn.text)
					var g: Rect2 = btn.get_global_rect()
					if g.size.x < 47.5 or g.size.y < 47.5:
						small_btns.append("%s(%.1fx%.1f)" % [btn.name, g.size.x, g.size.y])
				if scr.size.x > vp_rect.size.x or scr.size.y > vp_rect.size.y:
					clipped.append("root(%s)" % str(scr.size))
				expect(raw_hits.is_empty(), tag + " zero raw keys: " + str(raw_hits))
				expect(small_btns.is_empty(), tag + " buttons >= 48px: " + str(small_btns))
				expect(clipped.is_empty(), tag + " unclipped: " + str(clipped))
				scr.queue_free()
				await get_tree().process_frame
				if not is_inside_tree() or not is_instance_valid(sv):
					expect(false, "mobile screen teardown exited tree unexpectedly")
					return
		if not is_inside_tree() or not is_instance_valid(sv):
			expect(false, "mobile screen viewport exited tree unexpectedly")
			return
		sv.queue_free()
		await get_tree().process_frame
		if not is_inside_tree():
			return

func _test_six_slot_hotbar_clearance() -> void:
	var emulate0 := Input.emulate_touch_from_mouse
	var size0 := float(SettingsManager.get_setting("button_size", 1.0))
	var lang0 := LocalizationManager.current_lang
	Input.emulate_touch_from_mouse = true
	SettingsManager.set_setting("button_size", 1.0)
	GameManager._change_state(GameManager.GameState.PLAYING)
	var dummy_player := Node3D.new()
	var dummy_script := GDScript.new()
	dummy_script.source_code = "extends Node3D\nvar gameplay_active := false\n"
	dummy_script.reload()
	dummy_player.set_script(dummy_script)
	dummy_player.name = "TestPlayerStub"
	dummy_player.add_to_group("player")
	add_child(dummy_player)
	for vp: Vector2i in [Vector2i(1600, 720), Vector2i(1280, 720), Vector2i(800, 360), Vector2i(720, 405)]:
		var sv := SubViewport.new()
		sv.size = vp
		add_child(sv)
		var hud := HUD_SCENE.instantiate()
		sv.add_child(hud)
		await get_tree().process_frame
		if not is_inside_tree() or not is_instance_valid(sv) or not is_instance_valid(hud):
			expect(false, "6-slot hotbar test exited tree unexpectedly")
			if is_instance_valid(dummy_player):
				dummy_player.queue_free()
			Input.emulate_touch_from_mouse = emulate0
			SettingsManager.set_setting("button_size", size0)
			LocalizationManager.set_language(lang0)
			return
		var bar := hud.get_node("BottomCenter") as HBoxContainer
		var bottom_left := hud.get_node("BottomLeft") as Control
		for locale: String in ["en", "ru"]:
			LocalizationManager.set_language(locale)
			for i in 6:
				(bar.get_node("Slot%d" % i) as Control).show()
			hud._set_interact_live(true)
			hud._set_attack_live(true)
			hud._apply_button_size()
			await get_tree().process_frame
			if not is_inside_tree() or not is_instance_valid(sv) or not is_instance_valid(hud) or not is_instance_valid(bar) or not is_instance_valid(bottom_left):
				expect(false, "6-slot hotbar locale frame exited tree unexpectedly")
				if is_instance_valid(dummy_player):
					dummy_player.queue_free()
				Input.emulate_touch_from_mouse = emulate0
				SettingsManager.set_setting("button_size", size0)
				LocalizationManager.set_language(lang0)
				return
			hud._sync_hotbar_spacing()
			var tag := "6slot %dx%d %s" % [vp.x, vp.y, locale]
			# C50-UI-26: Verify MINIMAL hides BtnSprint at idle, then switch to EXPANDED to test full legacy arc clearance.
			var sprint_idle := hud.find_child("BtnSprint", true, false) as Control
			expect(sprint_idle == null or not sprint_idle.visible or int(SettingsManager.get_setting("hud_layout", 0)) == 1, tag + " MINIMAL hides BtnSprint at idle")
			var prev_layout := int(SettingsManager.get_setting("hud_layout", 0))
			SettingsManager.set_hud_layout(1)
			for i in 6:
				(bar.get_node("Slot%d" % i) as Control).show()
			hud._apply_button_size()
			hud._sync_hotbar_spacing()
			var bounds := Rect2(Vector2.ZERO, Vector2(vp))
			var report: Dictionary = hud._pubg_layout_report
			var arc_pairs: Array[String] = []
			var rmap: Dictionary = report.get("rects", {})
			var rkeys := rmap.keys()
			for ia in rkeys.size():
				for ib in range(ia + 1, rkeys.size()):
					if (rmap[rkeys[ia]] as Rect2).grow(8.0).intersects(rmap[rkeys[ib]] as Rect2):
						arc_pairs.append("%s:%s vs %s:%s" % [str(rkeys[ia]), str(rmap[rkeys[ia]]), str(rkeys[ib]), str(rmap[rkeys[ib]])])
			expect(int(report.get("overlaps", -1)) == 0, tag + " arc overlaps=0 " + str(arc_pairs))
			var slot_rects: Array[Rect2] = []
			for i in 6:
				var slot := bar.get_node("Slot%d" % i) as Control
				var sr := slot.get_global_rect()
				expect(slot.visible and sr.size.x >= 47.5 and sr.size.y >= 47.5 and bounds.encloses(sr), tag + " Slot%d >=48px in bounds (%s)" % [i, str(sr)])
				slot_rects.append(sr)
			var bar_rect := bar.get_global_rect()
			var joy_rect := bottom_left.get_global_rect()
			expect(not bar_rect.intersects(joy_rect), tag + " bar clears BottomLeft (%s vs %s)" % [str(bar_rect), str(joy_rect)])
			var right_rects: Array[Rect2] = []
			for btn_name: String in ["BtnAttack", "BtnSprint", "BtnStealth", "BtnInteract", "BtnFlash", "BtnInventory"]:
				var btn := hud.find_child(btn_name, true, false) as Control
				expect(btn != null and btn.is_visible_in_tree(), tag + " %s visible" % btn_name)
				if btn != null and btn.is_visible_in_tree():
					var br := btn.get_global_rect()
					var floor_px := 72.0 if btn_name == "BtnInteract" else 56.0
					expect(minf(br.size.x, br.size.y) >= floor_px - 0.5 and bounds.encloses(br), tag + " %s >=%.0fpx (%s)" % [btn_name, floor_px, str(br)])
					if btn_name != "BtnInventory":
						expect(not bar_rect.intersects(br), tag + " bar clears %s (%s vs %s)" % [btn_name, str(bar_rect), str(br)])
						var bag := hud.find_child("BtnInventory", true, false) as Control
						if bag != null:
							expect(not bag.get_global_rect().intersects(br), tag + " bag clears %s" % btn_name)
					else:
						expect(not bar_rect.intersects(br), tag + " bar clears bag (%s vs %s)" % [str(bar_rect), str(br)])
					right_rects.append(br)
			var btn_overlaps := 0
			for a in right_rects.size():
				for b in range(a + 1, right_rects.size()):
					if right_rects[a].intersects(right_rects[b]):
						btn_overlaps += 1
			expect(btn_overlaps == 0, tag + " button overlaps=0 (got %d)" % btn_overlaps)
			# Also verify armed compact-phone arc clearance (BtnInteract lifted clear of shotgun/rifle trigger glove & >=8px from neighbors)
			if vp.x < 900:
				var prev_wpn: bool = bool(hud._weapon_present)
				hud._weapon_present = true
				hud._set_interact_live(true)
				hud._set_attack_live(true)
				hud._apply_button_size()
				hud._sync_hotbar_spacing()
				var armed_report: Dictionary = hud._pubg_layout_report
				var amap: Dictionary = armed_report.get("rects", {})
				var inter_a: Rect2 = amap.get("BtnInteract", Rect2())
				var glove_top := 187.0 if vp.x == 800 else 209.0
				expect(int(armed_report.get("overlaps", -1)) == 0, tag + " armed arc overlaps=0")
				expect(inter_a.size.x >= 71.5 and inter_a.size.y >= 71.5 and bounds.encloses(inter_a), tag + " armed BtnInteract >=72px in bounds (%s)" % str(inter_a))
				expect(inter_a.end.y <= glove_top - 4.0, tag + " armed BtnInteract clears trigger glove (%s vs y=%.0f)" % [str(inter_a), glove_top])
				for nb_name: String in ["BtnAttack", "BtnFlash", "BtnStealth", "BtnSprint", "BtnInventory"]:
					var nb_r: Rect2 = amap.get(nb_name, Rect2())
					if nb_r.has_area():
						expect(not inter_a.grow(7.5).intersects(nb_r), tag + " armed BtnInteract >=8px gap from %s (%s vs %s)" % [nb_name, str(inter_a), str(nb_r)])
				hud._weapon_present = prev_wpn
				hud._apply_button_size()
			SettingsManager.set_hud_layout(prev_layout)
			hud._apply_button_size()
		if not is_inside_tree() or not is_instance_valid(sv):
			expect(false, "6-slot hotbar viewport exited tree unexpectedly")
			if is_instance_valid(dummy_player):
				dummy_player.queue_free()
			Input.emulate_touch_from_mouse = emulate0
			SettingsManager.set_setting("button_size", size0)
			LocalizationManager.set_language(lang0)
			return
		sv.queue_free()
		await get_tree().process_frame
		if not is_inside_tree():
			if is_instance_valid(dummy_player):
				dummy_player.queue_free()
			Input.emulate_touch_from_mouse = emulate0
			SettingsManager.set_setting("button_size", size0)
			LocalizationManager.set_language(lang0)
			return
	if is_instance_valid(dummy_player):
		dummy_player.queue_free()
	Input.emulate_touch_from_mouse = emulate0
	SettingsManager.set_setting("button_size", size0)
	LocalizationManager.set_language(lang0)

func _test_privacy_policy_modal() -> void:
	var lang0 := LocalizationManager.current_lang
	GameManager._change_state(GameManager.GameState.MENU)
	for vp: Vector2i in [Vector2i(1600, 720), Vector2i(1280, 720), Vector2i(800, 360), Vector2i(720, 405)]:
		var sv := SubViewport.new()
		sv.size = vp
		add_child(sv)
		var bounds := Rect2(Vector2.ZERO, Vector2(vp)).grow(1.5)
		for locale: String in ["en", "ru"]:
			LocalizationManager.set_language(locale)
			var scr := preload("res://scripts/ui/settings_screen.gd").new() as Control
			sv.add_child(scr)
			await get_tree().process_frame
			if not is_inside_tree() or not is_instance_valid(sv) or not is_instance_valid(scr):
				expect(false, "privacy modal frame exited tree")
				LocalizationManager.set_language(lang0)
				return
			scr._tabs.current_tab = scr._tabs.get_tab_count() - 1
			await get_tree().process_frame
			if not is_inside_tree() or not is_instance_valid(sv) or not is_instance_valid(scr):
				expect(false, "privacy tab frame exited tree")
				LocalizationManager.set_language(lang0)
				return
			var tag := "privacy %dx%d %s" % [vp.x, vp.y, locale]
			var policy_btn := scr.find_child("PrivacyPolicy", true, false) as Button
			expect(policy_btn != null and policy_btn.is_visible_in_tree(), tag + " PrivacyPolicy button visible")
			if policy_btn != null:
				expect(policy_btn.size.y >= 47.5 and not _has_raw_key(policy_btn.text), tag + " PrivacyPolicy >=48px localized")
				policy_btn.pressed.emit()
				await get_tree().process_frame
				if not is_inside_tree() or not is_instance_valid(sv) or not is_instance_valid(scr):
					expect(false, "privacy modal open exited tree")
					LocalizationManager.set_language(lang0)
					return
				var layer := scr.get_node_or_null("PrivacyPolicyLayer") as CanvasLayer
				var panel := scr.find_child("PrivacyPolicyPanel", true, false) as Control
				var body := scr.find_child("PrivacyPolicyBody", true, false) as Label
				var open_btn := scr.find_child("OpenPolicyBrowser", true, false) as Button
				var close_btn := scr.find_child("ClosePrivacyModal", true, false) as Button
				expect(layer != null and panel != null and body != null and open_btn != null and close_btn != null, tag + " modal controls present")
				if panel != null and body != null and open_btn != null and close_btn != null:
					expect(bounds.encloses(panel.get_global_rect()), tag + " modal panel inside viewport (%s vs %s scale=%s)" % [str(panel.get_global_rect()), str(bounds), str(panel.scale)])
					expect(body.text.contains("AdMob 24.9.0") and body.text.contains("Billing 8.3.0") and body.text.contains("In-App Review 2.0.2") and body.text.contains("2026-12-25"), tag + " modal discloses all SDKs & date")
					expect(not _has_raw_key(open_btn.text) and not _has_raw_key(close_btn.text), tag + " modal buttons localized")
					expect(open_btn.size.y >= 47.5 and close_btn.size.y >= 47.5, tag + " modal buttons >=48px")
					close_btn.pressed.emit()
					await get_tree().process_frame
					if not is_inside_tree() or not is_instance_valid(sv) or not is_instance_valid(scr):
						expect(false, "privacy modal close exited tree")
						LocalizationManager.set_language(lang0)
						return
					expect(scr.get_node_or_null("PrivacyPolicyLayer") == null, tag + " modal closes cleanly")
			if not is_inside_tree():
				LocalizationManager.set_language(lang0)
				return
			if is_instance_valid(scr):
				scr.queue_free()
			await get_tree().process_frame
			if not is_inside_tree() or not is_instance_valid(sv):
				LocalizationManager.set_language(lang0)
				return
		if not is_inside_tree():
			LocalizationManager.set_language(lang0)
			return
		if is_instance_valid(sv):
			sv.queue_free()
		await get_tree().process_frame
		if not is_inside_tree():
			LocalizationManager.set_language(lang0)
			return
	LocalizationManager.set_language(lang0)
