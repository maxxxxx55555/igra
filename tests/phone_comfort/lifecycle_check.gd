extends Node
## Run only in an isolated test profile. Uses the production routes and Android Back notification.
var checks := 0
var failures := 0
var tree: SceneTree
var deadline: int
var baseline: int
var finished := false


func _ready() -> void:
	if not scene_file_path.is_empty():
		var home := OS.get_environment("TLS_PHONE_COMFORT_PROFILE")
		if home.is_empty() or not OS.get_user_data_dir().simplify_path().begins_with(home.simplify_path() + "/"):
			printerr("PHONE_LIFECYCLE requires an isolated profile")
			get_tree().quit(2)
			return
		get_tree().root.add_child.call_deferred(get_script().new())
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	tree = get_tree()
	deadline = Time.get_ticks_msec() + 90000
	_run.call_deferred()


func check(ok: bool, description: String) -> bool:
	checks += 1
	if not ok:
		failures += 1
		printerr("PHONE_LIFECYCLE FAIL ", description)
	return ok


func _process(_delta: float) -> void:
	if not finished and Time.get_ticks_msec() > deadline:
		printerr("PHONE_LIFECYCLE timeout")
		finished = true
		GameManager.quit_game(1)


func _frames(count: int = 2) -> bool:
	for i in count:
		await tree.process_frame
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tree):
			return false
	return true


func _wait_route(path: String, world_ready: bool = false) -> bool:
	while Time.get_ticks_msec() < deadline:
		var scene := tree.current_scene
		if is_instance_valid(scene) and scene.scene_file_path == path and not Routes.is_changing():
			if not world_ready:
				return true
			var world := scene.get_node_or_null("WorldRuntime")
			if is_instance_valid(world) and not world.get("_loading") and tree.get_first_node_in_group(&"player") != null:
				return true
		await tree.process_frame
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tree):
			return false
	return check(false, "route timeout " + path)


func _press(parent: Node, button_name: String) -> bool:
	var button := parent.find_child(button_name, true, false) as Button if is_instance_valid(parent) else null
	if not check(is_instance_valid(button) and button.is_visible_in_tree() and not button.disabled, button_name + " accessible"):
		return false
	button.pressed.emit()
	return true


func _back() -> void:
	tree.root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)


func _settings(screen: Control) -> bool:
	if not check(is_instance_valid(screen) and screen.is_visible_in_tree(), "Settings visible"):
		return false
	for locale in ["en", "ru"]:
		LocalizationManager.set_language(locale, false)
		if not await _frames():
			return false
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(screen):
			return false
		var tabs := screen.get("_tabs") as TabContainer
		if not check(is_instance_valid(tabs) and tabs.get_tab_count() == 6, "six settings tabs " + locale):
			return false
		for index in tabs.get_tab_count():
			tabs.current_tab = index
			if not await _frames():
				return false
			if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tabs):
				return false
			check(tabs.get_tab_control(index).is_visible_in_tree(), "visible tab %s/%d" % [locale, index])
		if not _press(screen, "PrivacyPolicy"):
			return false
		if not await _frames():
			return false
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(screen):
			return false
		var layer := screen.get_node_or_null("PrivacyPolicyLayer")
		var body := layer.find_child("PrivacyPolicyBody", true, false) as Label if is_instance_valid(layer) else null
		check(is_instance_valid(body) and body.text == LocalizationManager.t("SETTINGS_PRIVACY_MODAL_BODY") and not body.text.is_empty(), "offline privacy " + locale)
		_back()
		if not await _frames():
			return false
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(screen):
			return false
		check(screen.get_node_or_null("PrivacyPolicyLayer") == null and screen.is_visible_in_tree(), "Back closes privacy before Settings " + locale)
	return true


func _run() -> void:
	SettingsManager.set_setting("reduce_ui_motion", true)
	LocalizationManager.set_language("en", false)
	Routes.goto(Routes.MENU)
	if not await _wait_route(Routes.MENU):
		return
	if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tree):
		return
	baseline = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	if not _press(tree.current_scene, "Settings"):
		_finish()
		return
	if not await _wait_route(Routes.SETTINGS):
		return
	if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tree):
		return
	if not await _settings(tree.current_scene as Control):
		_finish()
		return
	if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tree):
		return
	_back()
	if not await _wait_route(Routes.MENU):
		return
	if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tree):
		return
	if not _press(tree.current_scene, "Play"):
		_finish()
		return
	if not await _wait_route(Routes.GAME, true):
		return
	if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tree):
		return
	# The genuine first-run intro closes with the Android Back action.
	while (not SaveSystem.is_onboard_done() or tree.paused or UIManager.is_hud_blocked()) and Time.get_ticks_msec() < deadline:
		if is_instance_valid(tree.get_first_node_in_group(&"onboarding_open")):
			_back()
		await tree.process_frame
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tree):
			return
	if not check(GameManager.is_playing() and not tree.paused and not UIManager.is_hud_blocked(), "D1 playable after intro"):
		_finish()
		return
	for i in 3:
		_back()
		check(GameManager.is_paused() and UIManager._is_open(&"pause"), "Back pauses %d" % i)
		UIManager.open(&"inventory")
		check(UIManager._is_open(&"inventory"), "Inventory opens above Pause")
		_back()
		check(not UIManager._is_open(&"inventory") and GameManager.is_paused(), "Back closes Inventory first")
		_back()
		check(GameManager.is_playing() and not tree.paused, "Back resumes")
		var current := tree.current_scene
		if not is_instance_valid(current) or not current.is_inside_tree():
			return
		var shop := current.get_node_or_null("Screens")
		if not check(is_instance_valid(shop), "shop host"):
			_finish()
			return
		shop.call("show_screen", "Shop")
		_back()
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tree):
			return
		var map := tree.get_first_node_in_group(&"progressive_map")
		if not check(is_instance_valid(map), "map exists"):
			_finish()
			return
		map.call("open_full_map")
		check(map.call("is_full_map_open"), "Map opens")
		_back()
		check(not map.call("is_full_map_open") and not UIManager.is_hud_blocked() and not tree.paused, "Map Back releases gameplay")
		if not await _frames():
			return
		if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tree):
			return
	_back()
	var pause := UIManager._cache.get(&"pause") as Control
	check(is_instance_valid(pause) and pause.is_visible_in_tree(), "final Pause")
	SaveSystem.save_all()
	check(SaveSystem.has_save(), "normal save from pause")
	GameManager.return_to_menu()
	if not await _wait_route(Routes.MENU):
		return
	if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tree):
		return
	if not await _frames(4):
		return
	if not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(tree):
		return
	check(not tree.paused and GameManager.is_menu(), "menu not paused")
	check(tree.get_first_node_in_group(&"player") == null, "world unloaded")
	check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == baseline, "no orphan growth")
	check(SaveSystem.has_save(), "save retained")
	_finish()


func _finish() -> void:
	finished = true
	print("PHONE_LIFECYCLE checks=%d failures=%d" % [checks, failures])
	GameManager.quit_game(0 if failures == 0 else 1)
