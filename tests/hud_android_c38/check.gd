extends Node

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
	await _test_weather_overlay()
	_test_brightness_neutrality()
	await _test_android_lifecycle_and_back()
	await _test_mobile_screens_ru_en()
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
	var hud := preload("res://scenes/ui/hud_3d.tscn").instantiate()
	add_child(hud)
	await get_tree().process_frame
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
	expect(overlay.size == Vector2(1600, 720), "WeatherOverlay fills 1600x720 viewport")
	sv.size = Vector2i(800, 360)
	await get_tree().process_frame
	await get_tree().process_frame
	expect(overlay.size == Vector2(800, 360), "WeatherOverlay resizes cleanly to 800x360")
	SettingsManager.set_setting("graphics_tier", 0)
	expect(not overlay.visible, "WeatherOverlay hidden on Low tier")
	SettingsManager.set_setting("graphics_tier", 2)
	expect(overlay.visible, "WeatherOverlay visible on High tier while playing")
	sv.queue_free()
	await get_tree().process_frame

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
				await get_tree().process_frame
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
		sv.queue_free()
		await get_tree().process_frame
