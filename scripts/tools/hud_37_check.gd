extends Node3D
## Run under an isolated test profile. No gameplay save or hardware is required.

var _checks := 0
var _failures := 0

func _ready() -> void:
	_run.call_deferred()


func _expect(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("[hud37] FAIL ", message)


func _run() -> void:
	GameManager._change_state(GameManager.GameState.PLAYING)
	UIManager.close_all_blocking()
	Input.emulate_touch_from_mouse = true
	SettingsManager.set_setting("reduce_flash", false)
	SettingsManager.set_setting("reduce_ui_motion", false)
	SettingsManager.set_setting("hitmarkers", true)
	SettingsManager.set_setting("objective_markers", true)
	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	for profile: Vector2i in [Vector2i(1600, 720), Vector2i(800, 360), Vector2i(720, 405)]:
		await _layout(profile)
	_check_compass()
	_check_tutorial()
	await get_tree().process_frame
	await get_tree().process_frame
	print("[hud37] checks=", _checks, " failures=", _failures)
	GameManager.quit_game(int(_failures > 0))


func _layout(profile: Vector2i) -> void:
	var viewport := SubViewport.new()
	viewport.size = profile
	add_child(viewport)
	var hud := preload("res://scenes/ui/hud_3d.tscn").instantiate()
	viewport.add_child(hud)
	var plate := hud.get_node("StatusBacking") as Control
	var card := hud.get_node("Ref3NoticeCard") as Control
	var middle := Vector2(profile) * 0.5
	for locale in ["en", "ru"]:
		LocalizationManager.set_language(locale)
		hud._on_hp(0.23)
		hud._on_stam(0.16)
		hud._on_bat(0.12)
		hud._show_notice(LocalizationManager.tf("WEAPON_READY", [LocalizationManager.t("ITEM_PISTOL")]))
		await get_tree().process_frame
		await get_tree().process_frame
		var tag := "%s %s" % [profile, locale]
		var toast := card.get_global_rect()
		_expect(card.visible and not toast.intersects(plate.get_global_rect()) and toast.end.y <= middle.y - 38.0, tag + " weapon toast clears sightline and vitals")
		_expect(card.mouse_filter == Control.MOUSE_FILTER_IGNORE and hud.notice.mouse_filter == Control.MOUSE_FILTER_IGNORE, tag + " toast never consumes a gesture")
		_expect(Rect2(Vector2.ZERO, Vector2(profile)).encloses(plate.get_global_rect()), tag + " status inside viewport")
		for row in ["HP", "Bat", "Stam"]:
			var icon := hud.get_node_or_null("TopLeft/" + row + "/Icon") as Control
			_expect(icon != null and icon.size.x >= 20 and plate.get_global_rect().encloses(icon.get_global_rect()), tag + " icon " + row)
		var help := TutorialSystem.prompt_width(Vector2(profile), Vector4.ZERO)
		_expect((profile.x - help) * 0.5 > plate.get_global_rect().end.x, tag + " tutorial clears vitals")
	if profile.x == 1600:
		_check_combat(hud)
	viewport.queue_free()
	await get_tree().process_frame


func _check_combat(hud: Node) -> void:
	var marker := hud.get_node("HitMarker") as TextureRect
	EventBus.crosshair_state_changed.emit(&"hit")
	var normal := marker.modulate
	EventBus.crosshair_state_changed.emit(&"critical")
	_expect(normal.a > 0 and marker.modulate.a > 0 and marker.modulate != normal, "critical hit has distinct ink")
	SettingsManager.set_setting("hitmarkers", false)
	EventBus.crosshair_state_changed.emit(&"hit")
	_expect(marker.modulate.a == 0.0, "turning off markers cancels a live flash")
	SettingsManager.set_setting("hitmarkers", true)
	SettingsManager.set_setting("reduce_flash", true)
	EventBus.crosshair_state_changed.emit(&"critical")
	_expect(marker.modulate.a == 0.0, "reduced flash suppresses critical hits")
	SettingsManager.set_setting("reduce_flash", false)
	if not hud.has_method("_track_reticle"):
		_expect(false, "reticle tracks equipped weapon")
		return
	var gun := WeaponBase.new()
	gun._bloom = 1.0
	hud._track_reticle(gun)
	_expect(hud._crosshair.scale.x > 1.0 and hud._crosshair.pivot_offset == hud._crosshair.size * 0.5, "centred bloom")
	gun._reloading = true
	gun._reload_duration = 1.0
	gun._reload_timer = 0.25
	hud._track_reticle(gun)
	_expect(is_equal_approx(hud._reload_progress, 0.75), "arc follows weapon time")
	hud._track_reticle(null)
	_expect(hud._reload_progress < 0.0 and hud._crosshair.scale == Vector2.ONE, "holster cancels arc and bloom")
	gun.free()
	SettingsManager.set_setting("show_fps", true)
	_expect(hud._fps.visible and hud._fps.text.contains(str(Engine.get_frames_per_second())), "FPS reports actual frame rate")
	SettingsManager.set_setting("show_fps", false)
	_expect(not hud._fps.visible, "FPS hides")


func _check_compass() -> void:
	var hud := UIManager._quest_hud
	if not hud.has_method("_update_bearing"):
		_expect(false, "objective compass installed")
		return
	var part := Wave2Interactable.new()
	part.part_id = "fixture"
	part.position = Vector3.RIGHT * 3.0
	add_child(part)
	part.add_to_group("interactable")
	hud._update_bearing(1.0)
	_expect(hud._direction.is_equal_approx(Vector2.RIGHT), "relay to the right")
	part._spent = true
	hud._update_bearing(1.0)
	_expect(hud._direction.is_zero_approx(), "spent relay loses bearing")
	part._spent = false
	SettingsManager.set_setting("objective_markers", false)
	hud._update_bearing(1.0)
	_expect(hud._direction.is_zero_approx(), "objective markers opt out")
	part.queue_free()
	var helper := preload("res://scripts/effects/damage_indicator.gd")
	_expect(helper.bearing(get_viewport().get_camera_3d(), Vector3.BACK).is_equal_approx(Vector2.DOWN), "damage arc behind")


func _check_tutorial() -> void:
	var guide := TutorialSystem
	guide._completed_steps = []
	guide._on_game_started()
	guide.finish_intro(false)
	_expect(guide._step_pending and not guide._hint_panel.visible, "intro yields without a second panel")
	guide._show_next_step(guide._step_ticket)
	guide._check_action("flashlight_toggle")
	guide._show_next_step(guide._step_ticket)
	guide._check_action("move")
	_expect("move" in guide._completed_steps and not guide._hint_panel.visible, "movement retires its hint immediately")
	guide._on_game_state_changed(GameManager.GameState.DEAD)
	guide._completed_steps = []
	guide._load_progress()
	_expect("move" in guide._completed_steps and not guide._is_tutorial_complete(), "partial tutorial survives death")
