extends Node

var checks := 0
var failures := 0

func check(valid: bool, reason: String) -> void:
	checks += 1
	if not valid:
		failures += 1
		push_error(reason)

func _ready() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var prior := SettingsManager.to_dict()
	var scene := preload("res://scripts/ui/settings_screen.gd").new()
	add_child(scene)
	var aim := scene.find_child("AimAssistSelect", true, false) as OptionButton
	check(aim != null and aim.item_count == 3, "off / light / standard")
	SettingsManager.set_setting("auto_aim", true)
	check(SettingsManager.get_setting("aim_assist") == 2, "legacy assist")
	SettingsManager.set_setting("aim_assist", 0)
	check(not SettingsManager.get_setting("auto_aim"), "off disables magnetism")
	for key in ["AutoSprintToggle", "HitmarkersToggle", "ShowFpsToggle", "HapticsToggle"]:
		var box := scene.find_child(key, true, false) as CheckBox
		check(box != null and box.custom_minimum_size.y >= 48, key)
	var ramp := scene.find_child("ExposurePreview", true, false)
	var slider := scene.find_child("BrightnessSlider", true, false) as HSlider
	check(ramp != null and slider != null, "live brightness preview")
	if ramp and slider:
		var shadow: Color = ramp.swatch(1, 1.0)
		slider.value = 1.35
		check(ramp.swatch(0, slider.value) == Color.BLACK, "black stays black")
		check(ramp.swatch(1, slider.value).r > shadow.r, "near black responds")
		check(is_equal_approx(SettingsManager.get_setting("brightness"), 1.35), "live trim")
	SettingsManager.set_setting("aim_assist", 1)
	SettingsManager.set_setting("haptics", false)
	SettingsManager.set_setting("show_fps", true)
	SettingsManager.set_setting("auto_sprint", false)
	SettingsManager.set_setting("hitmarkers", false)
	SettingsManager.save_to_cfg()
	SettingsManager.set_auto_aim(false)
	SettingsManager.set_brightness(0.8)
	SettingsManager.set_setting("haptics", true)
	SettingsManager.set_setting("show_fps", false)
	SettingsManager.set_setting("auto_sprint", true)
	SettingsManager.set_setting("hitmarkers", true)
	SettingsManager.load_from_cfg()
	check(SettingsManager.get_setting("aim_assist") == 1 and SettingsManager.get_setting("auto_aim"), "light restored")
	check(is_equal_approx(SettingsManager.get_setting("brightness"), 1.35), "brightness restored")
	check(not SettingsManager.haptics_enabled() and SettingsManager.get_setting("show_fps"), "haptics and FPS restored")
	check(not SettingsManager.get_setting("hitmarkers") and not SettingsManager.get_setting("auto_sprint"), "input options restored")
	SettingsManager.from_dict({"settings": {"auto_aim": false}})
	check(SettingsManager.get_setting("aim_assist") == 0, "legacy preference migrates")
	SettingsManager.from_dict(prior)
	SettingsManager.save_to_cfg()
	scene.queue_free()
	await get_tree().process_frame
	if not is_inside_tree():
		return
	check(_run_lifecycle(), "isolated Android Back and scene lifecycle")
	print("[phone_comfort] checks=%d failures=%d" % [checks, failures])
	get_tree().quit(1 if failures else 0)

## The child starts a real campaign and must never write the player's profile.
func _run_lifecycle() -> bool:
	var fixture := DirAccess.create_temp("tls-phone-lifecycle")
	if fixture == null:
		return false
	var home := fixture.get_current_dir()
	var key: String = {"Windows": "APPDATA", "macOS": "HOME"}.get(OS.get_name(), "XDG_DATA_HOME")
	var old_home := OS.get_environment(key)
	var old_context := OS.get_environment("TLS_PHONE_COMFORT_PROFILE")
	OS.set_environment(key, home)
	OS.set_environment("TLS_PHONE_COMFORT_PROFILE", home)
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"res://tests/phone_comfort/lifecycle_check.tscn"]), output, true)
	if old_home.is_empty():
		OS.unset_environment(key)
	else:
		OS.set_environment(key, old_home)
	if old_context.is_empty():
		OS.unset_environment("TLS_PHONE_COMFORT_PROFILE")
	else:
		OS.set_environment("TLS_PHONE_COMFORT_PROFILE", old_context)
	var log_text := "\n".join(output)
	print(log_text.strip_edges())
	return code == 0 and "PHONE_LIFECYCLE checks=" in log_text and "failures=0" in log_text and not "ERROR:" in log_text and not "WARNING:" in log_text
