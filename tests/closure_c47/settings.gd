extends Node
## Run headless with isolated APPDATA. Exercise the actual screen and reload a disk config.
var checks := 0
var failed := 0
var screen := preload("res://scripts/ui/settings_screen.gd").new()
var hud := preload("res://scenes/ui/hud_3d.tscn").instantiate()
var notices: Array[String] = []
var windowed := false


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error(what)


func field(key: String, suffix: String) -> Node:
	return screen.find_child(key.to_pascal_case() + suffix, true, false)


func choose(key: String, idx: int) -> void:
	var select := field(key, "Select") as OptionButton
	select.select(idx)
	select.item_selected.emit(idx)


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var prior := SettingsManager.to_dict()
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	world.environment = Environment.new()
	add_child(world)
	var rig := preload("res://scripts/world_env_setup.gd").new()
	add_child(rig)
	add_child(hud)
	add_child(screen)
	check(screen._tabs.get_tab_count() == 6, "all tabs")
	var lang := 1 - LocalizationManager.SUPPORTED.find(LocalizationManager.current_lang)
	choose("language", lang)
	check(LocalizationManager.current_lang == LocalizationManager.SUPPORTED[lang], "language applied")
	screen._difficulty_choices[2].pressed.emit()
	check(SettingsManager.difficulty_scale("monster_hp") > 1.0, "difficulty applies")
	choose("touch_tuning_preset", 0)
	check(is_equal_approx((field("deadzone", "Slider") as HSlider).value, 0.22), "preset deadzone UI")
	check(is_equal_approx((field("touch_sensitivity", "Slider") as HSlider).value, 0.7), "preset sensitivity UI")
	check(not (field("haptics", "Toggle") as CheckBox).button_pressed, "preset haptics UI")
	choose("graphics_tier", 0)
	check(not world.environment.glow_enabled, "low effects survive the district grade")
	for key in ["shadows", "textures", "effects", "fps_cap"]:
		check((field(key, "Select") as OptionButton).selected == 0, "tier UI " + key)
	var reticle := hud.get_node("Crosshair") as TextureRect
	for style in 3:
		choose("crosshair_style", style)
		check(reticle.visible == (style != 0), "reticle visibility %d" % style)
		if style:
			check((reticle.material as ShaderMaterial).get_shader_parameter("style") == style, "reticle shader %d" % style)
	var expected := {"difficulty": 2, "language": lang, "touch_tuning_preset": 0, "graphics_tier": 0, "crosshair_style": 2}
	var choices := {"crouch_input": 1, "aim_assist": 2, "resolution": 0, "fps_cap": 2,
		"shadows": 1, "textures": 1, "effects": 1, "colorblind": 1, "text_size": 2,
		"subtitle_size": 2, "subtitle_color": 2, "subtitle_bg": 2}
	# Only a desktop window can change its size: the row is hidden on a phone, and a headless run has no window at all.
	windowed = get_window().mode == Window.MODE_WINDOWED
	check((field("resolution", "Select") != null) == windowed, "resolution is offered only where it works")
	if not windowed:
		choices.erase("resolution")
	for key: String in choices:
		choose(key, choices[key])
	expected.merge(choices)
	for toggle: CheckBox in screen._tabs.find_children("*Toggle", "CheckBox", true, false):
		var key := String(toggle.name).trim_suffix("Toggle").to_snake_case()
		check(not toggle.disabled, "menu toggle enabled " + key)
		toggle.button_pressed = not toggle.button_pressed
		expected[key] = toggle.button_pressed
	var sliders := {"sensitivity": 1.5, "deadzone": 0.1, "hud_opacity": 0.75, "button_size": 1.5,
		"touch_sensitivity": 1.25, "render_scale": 0.85, "brightness": 1.15, "draw_distance": 55.0}
	for key: String in sliders:
		(field(key, "Slider") as HSlider).value = sliders[key]
	expected.merge(sliders)
	for bus: String in SettingsManager.BUSES:
		(field(bus.to_lower(), "Slider") as HSlider).value = 0.35
	check(expected.size() + SettingsManager.BUSES.size() == (55 if windowed else 54), "all settings reached")
	check(hud.get_node("TopLeft/FrameRate").visible and not hud.visible, "show FPS and trailer mode")
	check(is_equal_approx(hud.get_node("TopLeft").modulate.a, 0.75), "HUD opacity")
	check(SettingsManager.is_look_inverted() and SettingsManager.haptics_enabled(), "touch flags")
	check(SettingsManager.get_setting("auto_aim") and hud._one_handed(), "assist and one-handed")
	rig.apply_for_stage(DistrictData.Stage.DARK)
	check(is_equal_approx(world.environment.adjustment_contrast, 1.3), "high contrast survives a stage change")
	check(world.environment.adjustment_contrast > 1.0 and world.environment.adjustment_brightness > 1.0, "contrast and brightness")
	check(get_window().content_scale_factor > 1.0 and SettingsManager._cb_rect.visible, "text and color accessibility")
	var captions := preload("res://scripts/ui/subtitle_manager.gd").new()
	add_child(captions)
	captions.say(tr(&"SND_ROAR"))
	check(captions.shown_text() == tr(&"SND_ROAR") and captions._label.get_theme_font_size("font_size") == 32, "caption size")
	check(captions._label.get_theme_color("font_color") == captions.COLORS[2] and captions._bar.get_theme_stylebox("panel").bg_color.a == 1.0, "caption ink")
	captions.cue(&"SND_STRIKE", true)
	check(captions.shown_text() == tr(&"SND_STRIKE") and captions.flash_alpha() == 0.0, "sound cues without flash")
	_store()
	_verify(expected, "live")
	SettingsManager.flush_pending_settings()
	SettingsManager.set_render_scale(1.0)
	SettingsManager.set_texture_quality(2)
	SettingsManager.set_shadow_quality(2)
	SettingsManager.set_resolution(1)
	SettingsManager.set_deadzone(0.2)
	SettingsManager.set_fps_cap(1)
	for bus: String in SettingsManager.BUSES:
		SettingsManager.set_volume(bus, 1.0)
	SettingsManager._settings.clear()
	SettingsManager._load_defaults()
	check(SettingsManager.load_from_cfg(), "read settings.cfg")
	_verify(expected, "reloaded")
	SettingsManager.from_dict(prior)
	SettingsManager.save_to_cfg()
	print("[c47_settings] checks=%d failed=%d" % [checks, failed])
	get_tree().quit(1 if failed else 0)


func _verify(expected: Dictionary, stage: String) -> void:
	for key: String in expected:
		var actual: Variant = SettingsManager.get_setting(key)
		check(is_same(actual, expected[key]) or (actual is float and is_equal_approx(actual, expected[key])), stage + " " + key)
	for bus: String in SettingsManager.BUSES:
		check(is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(bus))), 0.35), stage + " " + bus)
	check(Engine.max_fps == 120, stage + " FPS")
	check(not windowed or get_window().size == SettingsManager.RESOLUTIONS[0], stage + " resolution")
	check(is_equal_approx(get_viewport().texture_mipmap_bias, 0.5), stage + " texture bias")
	check(get_viewport().positional_shadow_atlas_size == 2048, stage + " shadow atlas")
	check(is_equal_approx(get_viewport().scaling_3d_scale, 0.85), stage + " render scale")
	check(is_equal_approx(InputMap.action_get_deadzone("move_left"), 0.1), stage + " input deadzone")


func _store() -> void:
	screen._tabs.current_tab = 5
	EventBus.toast_requested.connect(func(message: String, _kind: String) -> void: notices.append(message))
	for action in ["RestorePurchases", "AdPrivacy", "PrivacyPolicy"]:
		(screen.find_child(action, true, false) as Button).pressed.emit()
	check(notices.has(LocalizationManager.t("SHOP_PLAY_UNAVAILABLE")), "offline purchase feedback")
	check(notices.has(LocalizationManager.t("SETTINGS_AD_PRIVACY_HINT")), "offline consent feedback")
	var body := screen.find_child("PrivacyPolicyBody", true, false) as Label
	check(body != null and body.text == LocalizationManager.t("SETTINGS_PRIVACY_MODAL_BODY"), "privacy policy")
	(screen.find_child("ClosePrivacyModal", true, false) as Button).pressed.emit()
	check(screen.get_node("PrivacyPolicyLayer").is_queued_for_deletion(), "close policy")
