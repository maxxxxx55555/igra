extends Node
## The lesson of a fresh profile, as a player gets it: no way round it, every ring on its control with nothing covered, and a street that
## goes live only after the torch, the strike and the hand were really used. Needs a window; pictures go to TLS_C49_OUT when it is set.
const ONBOARDING := preload("res://scripts/ui/onboarding_overlay.gd")
const BREAKER := preload("res://scripts/world/power_switch.gd")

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
	for step: Array in [["BottomRight/BtnFlash", &"torch"], ["BottomRight/BtnAttack", &"attack"]]:
		if touch:
			var key := hud.get_node(step[0] as String) as Control
			_ok(key.is_visible_in_tree(), "%s is on the screen" % step[0])
			await _press(key)
		elif step[1] == &"torch":
			_key(KEY_F)
		else:
			InputService.request_attack()
		if not is_inside_tree():
			return
		await get_tree().create_timer(0.5).timeout
		if not is_inside_tree():
			return
		_ok((lesson.get("_done") as Dictionary).has(step[1]), "%s counts" % step[1])
		await _shoot("lesson7_done_%s" % step[1])
		if not is_inside_tree():
			return
	await _practise_hand(lesson, hud, player, touch)
	if not is_inside_tree():
		return
	await get_tree().create_timer(2.2).timeout
	if not is_inside_tree():
		return
	_ok(not lesson.get("_showing") and SaveSystem.is_onboard_done(), "three green rows and the street is live")
	_ok(not get_tree().paused and player.can_process() and not get_tree().has_group(&"onboarding_tour"), "the player walks")
	_ok(get_tree().get_nodes_in_group(&"enemies").all(func(n: Node) -> bool: return not (lesson.get("_held") as Dictionary).has(n)), "the creatures are let go")
	_ok("flashlight" in TutorialSystem._completed_steps and "attack" in TutorialSystem._completed_steps, "the guide does not teach it twice")

	# the street is live: the same hand takes the next relay, once
	var part := await _stand_by(player, _targets(&"relay"))
	if not is_inside_tree():
		return
	_ok(part != null, "a second relay is in reach")
	var before := _hands
	await _use_hand(hud, touch)
	if not is_inside_tree():
		return
	_ok(_hands == before + 1, "one press is one request (%d)" % (_hands - before))
	_ok(Wave2Flow.parts_collected() == 2, "the second relay is taken (%d)" % Wave2Flow.parts_collected())
	_end()


## The hand counts only for what a player really does: not on empty ground, not at a breaker without its relay, but with the
## first relay of the street. Nothing here speaks for the scanner.
func _practise_hand(lesson: CanvasLayer, hud: Node, player: Node3D, touch: bool) -> void:
	var done := lesson.get("_done") as Dictionary
	var scan := player.get_node(^"Interactor") as Interactor
	var home := player.global_transform
	_ok(scan.get("_target") == null, "nothing is in reach at the arrival")
	await _use_hand(hud, touch)
	if not is_inside_tree():
		return
	_ok(not done.has(&"hand"), "a hand on empty ground does not count")

	var notices: Array[String] = []
	var note := func(text: String) -> void: notices.append(text)
	EventBus.inventory_notice.connect(note)
	var breaker := await _stand_by(player, _targets(&"breaker"))
	if not is_inside_tree():
		return
	_ok(breaker != null, "a breaker of the street is in reach")
	await _use_hand(hud, touch)
	if not is_inside_tree():
		return
	EventBus.inventory_notice.disconnect(note)
	_ok(notices.size() == 1, "the breaker asks for its relay (%s)" % [notices])
	_ok(not done.has(&"hand") and PowerGrid.get_stage(&"suburbs") == 0, "a breaker without its relay does not count")

	player.global_transform = home
	await get_tree().create_timer(0.4).timeout
	if not is_inside_tree():
		return
	var relay := await _stand_by(player, _targets(&"relay"))
	if not is_inside_tree():
		return
	_ok(relay != null, "a relay of the street is in reach")
	if touch:
		for size_: Vector2i in [Vector2i(800, 360), Vector2i(720, 405), Vector2i(1600, 720)]:
			get_window().size = size_
			LocalizationManager.set_language("ru", false)
			await _frames(4)
			if not is_inside_tree():
				return
			var hand := hud.get_node("BottomRight/BtnInteract") as Control
			_ok(hand.is_visible_in_tree() and hand.self_modulate.a > 0.9 and hand.mouse_filter == Control.MOUSE_FILTER_STOP, "%s: the hand is live beside a relay" % size_)
			_measure_vitals((lesson.get("_card") as Control).get_global_rect(), "%s ru, relay in reach" % size_, touch)
			await _shoot("lesson7_hand_%dx%d_ru" % [size_.x, size_.y])
			if not is_inside_tree():
				return
	await _use_hand(hud, touch)
	if not is_inside_tree():
		return
	_ok(Wave2Flow.parts_collected() == 1 and not is_instance_valid(relay), "the relay is taken (%d)" % Wave2Flow.parts_collected())
	_ok(done.has(&"hand"), "the hand that took a relay counts")
	await _shoot("lesson7_done_hand")


func _targets(kind: StringName) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for node in get_tree().get_nodes_in_group(&"interactable"):
		if (kind == &"relay" and node is Wave2Interactable and node.get("kind") == &"relay") or (kind == &"breaker" and node.get_script() == BREAKER):
			out.append(node as Node3D)
	return out


## Sets the player down beside the first of `nodes` the scanner itself takes for its target.
func _stand_by(player: Node3D, nodes: Array[Node3D]) -> Node3D:
	var scan := player.get_node(^"Interactor") as Interactor
	for node in nodes:
		for step in 16:
			var at := node.global_position + Vector3.BACK.rotated(Vector3.UP, step * TAU / 8.0) * (1.3 if step < 8 else 1.8)
			var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.2, at + Vector3.DOWN * 2.0, 1)
			var hit := player.get_world_3d().direct_space_state.intersect_ray(ray)
			if hit.is_empty() or (hit["position"] as Vector3).y > 0.4:
				continue
			player.global_position = (hit["position"] as Vector3) + Vector3.UP * 0.05
			player.look_at(Vector3(node.global_position.x, player.global_position.y, node.global_position.z))
			await get_tree().create_timer(0.35).timeout
			if not is_inside_tree():
				return null
			if scan.get("_target") == node:
				return node
	return null


## What a player presses: E on a desk, the round hand on glass.
func _use_hand(hud: Node, touch: bool) -> void:
	if touch:
		await _press(hud.get_node("BottomRight/BtnInteract") as Control)
	else:
		_key(KEY_E)
	if is_inside_tree():
		await get_tree().create_timer(0.5).timeout


func _shoot(picture: String) -> void:
	if _out == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	if is_inside_tree():
		get_window().get_texture().get_image().save_jpg(_out.path_join(picture + ".jpg"), 0.86)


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
	_measure_vitals(card, where, touch)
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


## The charge, the health, the bag and the hand: whatever the size of the screen, the card stands beside them, also while the
## hand is still faded out.
func _measure_vitals(card: Rect2, where: String, touch: bool) -> void:
	var hud := get_tree().root.get_node_or_null("Main3D/HUD")
	var seen := 0
	for path: String in ["TopLeft/Bat", "TopLeft/HP", "BottomRight/BtnInventory", "BottomRight/BtnInteract"]:
		var item := hud.get_node_or_null(path) as Control if hud != null else null
		if item == null or not item.is_visible_in_tree():
			continue
		var plate := item.get_node_or_null(^"Plate") as Control
		var box := item.get_global_rect() if plate == null else plate.get_global_transform() * Rect2(Vector2.ZERO, plate.size)
		var shared := card.intersection(box)
		seen += 1
		_ok(shared.get_area() <= 0.0, "%s: the card %s over %s %s by %.0f px2" % [where, card, path, box, shared.get_area()])
	_ok(seen >= (3 if touch else 1), "%s: only %d of the status rows and keys are there" % [where, seen])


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
