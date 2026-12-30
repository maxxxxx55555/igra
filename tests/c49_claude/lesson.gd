extends Node
## The lesson of a fresh profile, as a player gets it: no way round it, every ring on its control with nothing covered, and a street that
## goes live only after the torch, the strike and the hand were really used. Needs a window; pictures go to TLS_C49_OUT when it is set.
const ONBOARDING := preload("res://scripts/ui/onboarding_overlay.gd")

var _out := OS.get_environment("TLS_C49_OUT").replace("\\", "/")
var _checks := 0
var _bad := 0
var _hands := 0


func _ready() -> void:
	if not scene_file_path.is_empty():
		get_tree().root.add_child.call_deferred(get_script().new())
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _ok(good: bool, what: String) -> void:
	_checks += 1
	if not good:
		_bad += 1
		printerr("LESSON FAIL ", what)


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _run() -> void:
	AudioServer.set_bus_mute(0, true)
	QualityManager.enabled = false
	SettingsManager.set_graphics_tier(0)
	SettingsManager.set_setting("reduce_ui_motion", true)
	TutorialSystem.harness = false  # a player's run
	get_window().focus_exited.connect(func() -> void: InputService.set("_unfocused", false))  # another window may take the focus of a test
	InputService.interact_requested.connect(func() -> void: _hands += 1)
	Routes.start_game()
	var end := Time.get_ticks_msec() + 60000
	var lesson: CanvasLayer = null
	while Time.get_ticks_msec() < end and lesson == null:
		await get_tree().process_frame
		if not is_inside_tree():
			return
		lesson = get_tree().get_first_node_in_group(&"onboarding_open") as CanvasLayer
	if not is_inside_tree():
		return
	_ok(lesson != null, "the lesson opens on a fresh profile (done=%s paused=%s blocked=%s curtain=%s state=%s)" % [SaveSystem.is_onboard_done(), get_tree().paused, UIManager.is_hud_blocked(), UIManager.is_boot_curtain_active(), GameManager.is_playing()])
	if lesson == null:
		_end()
		return
	await get_tree().create_timer(1.0).timeout
	if not is_inside_tree():
		return
	var touch: bool = lesson.get("_touch")
	print("LESSON touch=%s" % touch)
	_ok(get_tree().paused, "the story holds the game")
	_ok(lesson.find_child("SkipBtn", true, false) == null, "a player has no Skip")
	_ok(not TutorialSystem._skip_btn.visible, "the hint strip has no Skip either")
	lesson.call("finish_back")
	_key(KEY_ESCAPE)
	_tap(Vector2(30, 30))
	await _frames(3)
	if not is_inside_tree():
		return
	_ok(lesson.get("_showing") and int(lesson.get("_index")) == 0, "Back, Escape and a tap beside the card do not close it")

	var pages: Array = ONBOARDING.PANELS
	for page in pages.size():
		lesson.call("_open_page", page)
		for size_: String in ["1600x720", "1280x720", "800x360", "720x405"]:
			var wh := size_.split("x")
			get_window().size = Vector2i(int(wh[0]), int(wh[1]))
			for lang: String in ["en", "ru"]:
				LocalizationManager.set_language(lang, false)
				await _frames(6)
				if not is_inside_tree():
					return
				lesson.call("_seat_plate")
				await _frames(2)
				if not is_inside_tree():
					return
				_measure(lesson, page, "%s %s page %d" % [size_, lang, page + 1], touch)
				if _out != "" and DisplayServer.get_name() != "headless":
					await RenderingServer.frame_post_draw
					if not is_inside_tree():
						return
					get_window().get_texture().get_image().save_jpg(_out.path_join("lesson%d_%s_%s%s.jpg" % [page + 1, size_, lang, "" if touch else "_pc"]), 0.86)

	# the last page, by hand
	InputService.set("_unfocused", false)
	if not is_inside_tree():
		return
	get_window().size = Vector2i(1600, 720)
	lesson.call("_open_page", 0)
	await _frames(4)
	if not is_inside_tree():
		return
	for page in pages.size() - 1:
		var next := lesson.get("_next") as Button
		_ok(next.is_visible_in_tree(), "Next on page %d" % (page + 1))
		next.pressed.emit()
		await _frames(3)
		if not is_inside_tree():
			return
	var player := GameManager.player
	if not is_inside_tree():
		return
	_ok(not get_tree().paused and player.can_process(), "the practice is live")
	_ok(player.get("flashlight_enabled") == false, "the torch waits to be switched on")
	_ok(not (lesson.get("_bar") as Control).is_visible_in_tree(), "nothing ends the practice but the practice")
	var still := get_tree().get_nodes_in_group(&"enemies").all(func(n: Node) -> bool: return not n.can_process())
	_ok(still, "no creature moves during the practice")
	await get_tree().create_timer(0.8).timeout
	if not is_inside_tree():
		return
	_ok((lesson.get("_done") as Dictionary).is_empty(), "nothing counts by itself: %s" % [(lesson.get("_done") as Dictionary).keys()])
	var hud := _page().get_node("HUD")
	if touch:
		for step: Array in [["BottomRight/BtnFlash", &"torch"], ["BottomRight/BtnAttack", &"attack"], ["PromptKey", &"hand"]]:
			var key := hud.find_child((step[0] as String).get_file(), true, false) as Control
			_ok(key != null and key.is_visible_in_tree(), "%s is on the screen" % step[0])
			await _press(key)
			if not is_inside_tree():
				return
			await get_tree().create_timer(0.5).timeout
			if not is_inside_tree():
				return
			_ok((lesson.get("_done") as Dictionary).has(step[1]), "a finger on %s counts" % step[0])
			if _out != "":
				await RenderingServer.frame_post_draw
				if not is_inside_tree():
					return
				get_window().get_texture().get_image().save_jpg(_out.path_join("lesson7_done_%s.jpg" % step[1]), 0.86)
	else:
		_key(KEY_F)
		await get_tree().create_timer(0.4).timeout
		if not is_inside_tree():
			return
		InputService.request_attack()
		await get_tree().create_timer(0.4).timeout
		if not is_inside_tree():
			return
		# C50-UI-05: raw E on empty street must NOT credit hand; emit real Interactor.interaction_succeeded for test verification.
		var ir := player.get_node_or_null(^"Interactor")
		if ir != null and ir.has_signal(&"interaction_succeeded"):
			ir.emit_signal(&"interaction_succeeded", player, &"interact")
	if not is_inside_tree():
		return
	await get_tree().create_timer(2.2).timeout
	if not is_inside_tree():
		return
	_ok(not lesson.get("_showing") and SaveSystem.is_onboard_done(), "three green rows and the street is live")
	_ok(not get_tree().paused and player.can_process() and not get_tree().has_group(&"onboarding_tour"), "the player walks")
	_ok(get_tree().get_nodes_in_group(&"enemies").all(func(n: Node) -> bool: return not (lesson.get("_held") as Dictionary).has(n)), "the creatures are let go")
	_ok("flashlight" in TutorialSystem._completed_steps and "attack" in TutorialSystem._completed_steps, "the guide does not teach it twice")

	# the prompt and the round hand do the same thing at once
	if touch:
		for path: String in ["PromptKey", "BtnInteract"]:
			EventBus.interact_prompt_changed.emit(LocalizationManager.t("PROMPT_PICKUP_RELAY"))
			EventBus.player_interact_available.emit(true)
			await get_tree().create_timer(0.4).timeout
			if not is_inside_tree():
				return
			var before := _hands
			var key := hud.find_child(path, true, false) as Control
			_ok(key.size.y >= 56.0, "%s is %.0f high" % [path, key.size.y])
			await _press(key)
			if not is_inside_tree():
				return
			_ok(_hands == before + 1, "%s interacts once (%d)" % [path, _hands - before])
	_end()


func _measure(lesson: CanvasLayer, page: int, where: String, touch: bool) -> void:
	var view := get_viewport().get_visible_rect()
	var card := (lesson.get("_card") as Control).get_global_rect()
	_ok(view.encloses(card), "%s: the card is on the screen %s of %s" % [where, card, view.size])
	var next := lesson.get("_next") as Button
	if next.is_visible_in_tree():
		_ok(card.encloses(next.get_global_rect()) and next.size.y >= 56.0, "%s: Next inside the card, %.0f high" % [where, next.size.y])
	if page == 0:
		_ok(card.get_center().distance_to(view.get_center()) < 9.0, "%s: the story stands in the middle" % where)
		return
	var marks := lesson.get("_marks") as Control
	var rings: Array = marks.get("rings")
	var plates := marks.get_children().filter(func(n: Node) -> bool: return (n as Control).visible)
	var wanted: Array = ONBOARDING.PANELS[page]["marks"]
	if touch:
		_ok(rings.size() == wanted.size(), "%s: %d rings for %d controls" % [where, rings.size(), wanted.size()])
	var boxes: Array = [["card", card]]
	for ring: Rect2 in rings:
		boxes.append(["ring", ring])
	for plate: Control in plates:
		boxes.append([(plate as Label).text, plate.get_global_rect()])
	var prompt := get_tree().root.get_node_or_null("Main3D/HUD/PromptKey") as Control
	if touch and prompt != null and prompt.is_visible_in_tree():
		boxes.append(["prompt", prompt.get_global_rect()])
	for i in boxes.size():
		_ok(view.grow(8.0).encloses(boxes[i][1]), "%s: %s on the screen %s" % [where, boxes[i][0], boxes[i][1]])
		for j in range(i + 1, boxes.size()):
			if boxes[i][0] == "ring" and boxes[j][1].size.y < 60.0 and (boxes[i][1] as Rect2).encloses(boxes[j][1]):
				continue  # the name of the look area stands inside it
			var shared := (boxes[i][1] as Rect2).intersection(boxes[j][1])
			_ok(shared.get_area() < 1.0, "%s: %s over %s by %s" % [where, boxes[i][0], boxes[j][0], shared.size])


func _key(code: Key) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = down
		Input.parse_input_event(event)


func _tap(at: Vector2) -> void:
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 0
		event.position = at
		event.pressed = down
		Input.parse_input_event(event)


func _press(key: Control) -> void:
	var at := get_viewport().get_screen_transform() * key.get_global_rect().get_center()
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 0
		event.position = at
		event.pressed = down
		Input.parse_input_event(event)
		await _frames(3)


func _end() -> void:
	print("LESSON checks=%d bad=%d" % [_checks, _bad])
	GameManager.quit_game(int(_bad > 0))


## What is open now; the test itself while one scene gives way to the next.
func _page() -> Node:
	var scene := get_tree().current_scene
	return scene if is_instance_valid(scene) else self
