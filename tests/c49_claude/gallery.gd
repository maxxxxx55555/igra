extends Node
## Every screen of the game at real window sizes: a picture, a row of measurements and a verdict each. Exit 1 when a caption is cut, a word is
## broken, two controls overlap, something hangs over the edge, or, on a phone, a word or a key is too small to use.
## Windowed: TLS_C49_OUT=<folder> [TLS_C49_SIZES=1600x720,800x360] [TLS_C49_LANGS=en,ru] [TLS_C49_SCREENS=pause,settings]
## TLS_C49_TEXT=2 is the Large text of the settings. TLS_FORCE_MOBILE_TOUCH=1 gives the phone HUD and the density of a 6.5 inch phone.
const Measure := preload("res://tests/c49_claude/measure.gd")
const MENUS := {&"main_menu": "res://scenes/ui/main_menu.tscn", &"difficulty": "res://scenes/ui/difficulty_screen.tscn", &"credits": "res://scenes/ui/credits.tscn"}
const SHEETS: Array[StringName] = [&"hud", &"hud_prompt", &"hud_few", &"hud_rifle", &"hud_lamps", &"pause", &"settings", &"inventory", &"workbench", &"skill_tree", &"city_map", &"journal", &"quest_journal", &"achievements", &"stats", &"encyclopedia", &"help", &"collection", &"new_game_plus", &"shop", &"torch", &"keys", &"full_map", &"block_map", &"death", &"win"]
const GUN_SHEETS: Array[StringName] = [&"hud_few", &"hud_rifle"]
const CARDS := {&"shop": "Shop", &"torch": "FlashlightUpgrade"}
const KEYS := preload("res://scripts/ui/remap_panel.gd")
const PACK: Array = [[&"battery", 2], [&"medkit", 1], [&"molotov", 1], [&"fuse", 2], [&"cable", 3], [&"scrap", 6]]

var _out := OS.get_environment("TLS_C49_OUT").replace("\\", "/")
var _rows: Array[Dictionary] = []
var _bad := 0


func _list(key: String, fallback: String) -> PackedStringArray:
	var raw := OS.get_environment(key)
	return (raw if raw != "" else fallback).split(",", false)


func _ready() -> void:
	if not scene_file_path.is_empty():
		get_tree().root.add_child.call_deferred(get_script().new())
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _out == "" or DisplayServer.get_name() == "headless":
		printerr("GALLERY needs a window and TLS_C49_OUT")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	_run.call_deferred()


func _run() -> void:
	AudioServer.set_bus_mute(0, true)
	QualityManager.enabled = false
	SettingsManager.set_graphics_tier(0)
	SettingsManager.set_setting("reduce_ui_motion", true)
	if OS.has_environment("TLS_C49_TEXT"):
		SettingsManager.set_setting("text_size", int(OS.get_environment("TLS_C49_TEXT")))
	var sizes := _list("TLS_C49_SIZES", "1600x720,1280x720,800x360,720x405")
	var langs := _list("TLS_C49_LANGS", "ru")
	var wanted := _list("TLS_C49_SCREENS", "all")
	var all := wanted.has("all")
	for id: StringName in MENUS:
		if not all and not wanted.has(String(id)):
			continue
		get_tree().change_scene_to_file(MENUS[id])
		await get_tree().create_timer(2.5 if id == &"main_menu" else 0.5).timeout
		if not is_inside_tree():
			return
		for size_ in sizes:
			for lang in langs:
				await _shoot(id, size_, lang)
				if not is_inside_tree():
					return
	var sheets := SHEETS.filter(func(id: StringName) -> bool: return all or wanted.has(String(id)))
	if not sheets.is_empty():
		SaveSystem.mark_onboard_done()
		TutorialSystem.call("_skip_tutorial")
		Routes.start_game()
		if not await _playing():
			printerr("GALLERY the world did not open")
			if not is_inside_tree():
				return
			get_tree().quit(1)
			return
		if not is_inside_tree():
			return
		await get_tree().create_timer(0.6).timeout
		if not is_inside_tree():
			return
		for id: StringName in sheets:
			if id == &"hud_prompt":
				_reach(true)
			elif id in GUN_SHEETS:  # with two guns and nothing else, then with every slot full
				if id == &"hud_rifle":
					for stack: Array in PACK:
						InventoryManager.try_add(stack[0], stack[1])
				var hands := GameManager.player.get_node("WeaponManager") as WeaponManager
				for gun: StringName in [&"pistol", &"rifle"] if id == &"hud_few" else [&"pistol", &"rifle", &"shotgun"]:
					hands.unlock(gun)
				hands.equip(&"rifle")
				_reach(true)
				await get_tree().create_timer(1.2).timeout
				if not is_inside_tree():
					return
			elif id == &"hud_lamps":
				for lamp: String in ["uv_flashlight", "strobe_flashlight"]:
					ProgressTracker.mark_crafted(lamp)
				_reach(true)
			elif id == &"death":
				GameManager.trigger_death()
			elif id == &"keys":
				_reach(false)
				UIManager.open(&"settings")
				get_tree().root.add_child(KEYS.new())
			elif id in [&"full_map", &"block_map"]:
				_reach(false)
				get_tree().get_first_node_in_group(&"progressive_map").open_full_map(1 if id == &"full_map" else 0)
			elif CARDS.has(id):
				_reach(false)
				get_tree().get_first_node_in_group(&"screens").show_screen(CARDS[id])
			elif id != &"hud":
				_reach(false)
				UIManager.open(id)
			await get_tree().create_timer(0.35).timeout
			if not is_inside_tree():
				return
			if id in [&"death", &"win"]:  # the ending speaks first, a tap brings the report
				for size_ in sizes:
					for lang in langs:
						await _shoot(StringName("%s_ending" % id), size_, lang)
						if not is_inside_tree():
							return
				for down: bool in [true, false]:
					var tap := InputEventScreenTouch.new()
					if not is_inside_tree():
						return
					tap.position = Vector2(get_window().size) * 0.5
					tap.pressed = down
					Input.parse_input_event(tap)
				if not is_inside_tree():
					return
				await get_tree().create_timer(1.2).timeout
				if not is_inside_tree():
					return
			for size_ in sizes:
				for lang in langs:
					if String(id) in ["hud_prompt", "hud_few", "hud_rifle", "hud_lamps"]:
						LocalizationManager.set_language(lang, false)
						_reach(true)
					await _shoot(id, size_, lang)
					if not is_inside_tree():
						return
			if id == &"death":
				GameManager.respawn_after_death()
				if not is_inside_tree():
					return
				await get_tree().create_timer(2.5 if id == &"main_menu" else 0.5).timeout
				if not is_inside_tree():
					return
			elif not String(id).begins_with("hud"):
				if CARDS.has(id):
					get_tree().get_first_node_in_group(&"screens").hide_all()
				get_tree().get_first_node_in_group(&"progressive_map").close_full_map()
				for node: Node in get_tree().root.get_children():
					if node.get_script() == KEYS:
						node.queue_free()
				UIManager.close_all_blocking()
				await get_tree().process_frame
				if not is_inside_tree():
					return
	var after := [&"menu_saved", &"menu_confirm"].filter(func(id: StringName) -> bool: return all or wanted.has(String(id)))
	if not after.is_empty():  # the menu of a player who has a run to lose
		SaveSystem.save_all()
		_expect(SaveSystem.has_save(), "no save for the second menu")
		if not is_inside_tree():
			return
		get_tree().paused = false
		get_tree().change_scene_to_file(MENUS[&"main_menu"])
		await get_tree().create_timer(2.5).timeout
		if not is_inside_tree():
			return
		for id: StringName in after:
			for size_ in sizes:
				for lang in langs:
					if id == &"menu_confirm":
						for old: Node in _page().find_children("*", "ConfirmationDialog", true, false):
							old.queue_free()
						_resize(size_, lang)
						for i in 4:
							await get_tree().process_frame
							if not is_inside_tree():
								return
						_page().call("_on_play_pressed")
						for i in 2:
							if not is_inside_tree():
								return
							await get_tree().process_frame
							if not is_inside_tree():
								return
						if not is_inside_tree():
							return
						var asked := _page().find_children("*", "ConfirmationDialog", true, false)
						_expect(not asked.is_empty(), "New game asks nothing")
						_expect(asked.is_empty() or (asked.back() as Window).size.y < 400, "%s the question leaves a hole: %s" % [size_, (asked.back() as Window).size if not asked.is_empty() else Vector2i.ZERO])
					await _shoot(id, size_, lang)
					if not is_inside_tree():
						return
	var file := FileAccess.open(_out.path_join("measure.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(_rows, "\t"))
	file.close()
	print("GALLERY done rows=%d bad=%d" % [_rows.size(), _bad])
	GameManager.quit_game(int(_bad > 0))


func _expect(good: bool, what: String) -> void:
	if not good:
		_bad += 1
		printerr("GALLERY FAIL ", what)


func _judge(id: StringName, stem: String, row: Dictionary) -> void:
	for kind: String in ["cut", "over", "outside"]:
		_expect((row[kind] as Array).is_empty(), "%s %s %s" % [stem, kind, row[kind]])
	if OS.get_environment("TLS_FORCE_MOBILE_TOUCH") != "1":
		return
	_expect(row.min_text >= 18.0, "%s text %.1f at %s" % [stem, row.min_text, row.min_text_at])
	_expect(row.min_touch >= 56.0, "%s touch %.1f at %s" % [stem, row.min_touch, row.min_touch_at])
	if id in [&"main_menu", &"menu_saved"]:
		var title := _page().find_child("Title", true, false) as Label
		var play := _page().find_child("Play", true, false) as Button
		if title != null and play != null:
			var middle := get_window().get_visible_rect().get_center().x
			_expect(absf(play.get_global_rect().get_center().x - middle) < 8.0, "%s Play is off the middle" % stem)
			_expect(play.size.y >= 60.0 and play.get_theme_font_size(&"font_size") >= 26, "%s Play %s, type %d" % [stem, play.size, play.get_theme_font_size(&"font_size")])
			_expect(title.get_theme_font_size(&"font_size") * title.get_global_transform().get_scale().y >= 64.0, "%s the title is small" % stem)
		else:
			_expect(false, "%s has no Title or Play" % stem)
	if String(id).begins_with("hud"):
		var hud := get_tree().root.get_node("Main3D/HUD")
		for key: Array in [["BottomRight/BtnAttack", 104.0], ["BottomRight/BtnFlash", 76.0], ["BottomRight/BtnStealth", 76.0], ["BottomRight/BtnSprint", 76.0], ["BottomRight/BtnInteract", 76.0]]:
			_expect((hud.get_node(key[0]) as Control).size.x >= key[1], "%s %s is %.0f" % [stem, key[0], (hud.get_node(key[0]) as Control).size.x])
		var melee := hud.get_node("BottomCenter").get_child(0) as Control
		_expect(melee.name == &"MeleeSlot" and melee.is_visible_in_tree(), "%s the first slot is not the melee one" % stem)
		if id != &"hud":
			_expect((hud.get_node("PromptKey") as Control).size.y >= 56.0, "%s the prompt is low" % stem)
	if row.has("gun_cover"):
		_expect(row.gun_cover >= 0.0 and row.gun_cover <= 0.12, "%s %.1f%% of the gun is under the keys" % [stem, row.gun_cover * 100.0])


func _reach(on: bool) -> void:
	EventBus.interact_prompt_changed.emit(LocalizationManager.t("PROMPT_PICKUP_RELAY"))
	EventBus.player_interact_available.emit(on)


## The share of the drawn gun that lies under the keys: two frames without the HUD, one with the gun and one without, give its outline.
func _gun_cover(hud: CanvasLayer, stem: String) -> float:
	var hands := GameManager.player.get_node("WeaponManager") as WeaponManager
	var gun := hands.get_current_weapon()
	if gun == null:
		return -1.0
	var keys := {}
	for key: Node in hud.find_children("*", "Button", true, false):
		if (key as Control).is_visible_in_tree() and (key as Control).self_modulate.a > 0.1 and key.name != &"PromptKey":
			keys[String(key.name)] = (key as Control).get_global_rect()
	var layers: Array[CanvasLayer] = []
	for layer: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if (layer as CanvasLayer).visible:
			layers.append(layer)
			(layer as CanvasLayer).hide()
	await get_tree().create_timer(0.3).timeout  # with the HUD hidden the gun stays where it was
	if not is_inside_tree():
		return -1.0
	get_tree().paused = true
	var shots: Array[Image] = []
	for shown: bool in [true, false]:
		gun.visible = shown
		await get_tree().process_frame
		if not is_inside_tree():
			return -1.0
		await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return -1.0
		shots.append(get_window().get_texture().get_image())
	gun.visible = true
	if not is_inside_tree():
		return -1.0
	get_tree().paused = false
	for layer: CanvasLayer in layers:
		layer.show()
	var to_canvas := get_window().get_visible_rect().size.x / float(shots[0].get_width())
	var all := 0
	var under := 0
	var by_key := {}
	var outline := Image.create(shots[0].get_width(), shots[0].get_height(), false, Image.FORMAT_L8)
	for y in range(0, shots[0].get_height(), 2):
		for x in range(0, shots[0].get_width(), 2):
			var a := shots[0].get_pixel(x, y)
			var b := shots[1].get_pixel(x, y)
			if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) < 0.012:
				continue
			all += 1
			outline.set_pixel(x, y, Color.WHITE)
			var at := Vector2(x, y) * to_canvas
			for key: String in keys:
				var box: Rect2 = keys[key]
				if at.distance_to(box.get_center()) < box.size.x * 0.5:
					under += 1
					by_key[key] = int(by_key.get(key, 0)) + 1
					break
	outline.save_png(_out.path_join(stem + "_gun.png"))
	for key: String in by_key:
		print("GALLERY   %s %s %.1f%%" % [stem, key, 100.0 * by_key[key] / maxi(1, all)])
	return float(under) / maxi(1, all)


func _playing() -> bool:
	var end := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < end:
		if GameManager.is_playing() and is_instance_valid(GameManager.player) and not UIManager.is_boot_curtain_active() and not get_tree().paused:
			return true
		await get_tree().process_frame
		if not is_inside_tree():
			return false
	return false


func _resize(size_: String, lang: String) -> void:
	var wh := size_.split("x")
	get_window().size = Vector2i(int(wh[0]), int(wh[1]))
	if LocalizationManager.current_lang != lang:
		LocalizationManager.set_language(lang, false)


func _shoot(id: StringName, size_: String, lang: String) -> void:
	_resize(size_, lang)
	for i in 4:
		await get_tree().process_frame
		if not is_inside_tree():
			return
	if id in GUN_SHEETS:  # the gun looks at the row of slots four times a second and then walks to its place beside it
		if not is_inside_tree():
			return
		await get_tree().create_timer(2.0).timeout
		if not is_inside_tree():
			return
	await RenderingServer.frame_post_draw
	if not is_inside_tree():
		return
	var stem := "%s_%s_%s" % [id, size_, lang]
	get_window().get_texture().get_image().save_jpg(_out.path_join(stem + ".jpg"), 0.86)
	var row := Measure.sweep(get_tree().root)
	row["screen"] = stem
	var hud := get_tree().root.get_node_or_null("Main3D/HUD") as CanvasLayer
	if id in GUN_SHEETS and hud != null:
		var hands := GameManager.player.get_node("WeaponManager") as WeaponManager
		print("GALLERY   pose %s over=%.2f row=%.2f" % [stem, hands.slots_over, hands._row_seen])
		_expect(absf(hands.slots_over - hands._slots_seen) < 0.01, "%s the gun has not settled" % stem)
		row["gun_cover"] = await _gun_cover(hud, stem)
		if not is_inside_tree():
			return
		print("GALLERY gun under keys %s %.1f%%" % [stem, row.gun_cover * 100.0])
	_rows.append(row)
	_judge(id, stem, row)
	print("GALLERY %s min_text=%.1f min_touch=%.1f cut=%d over=%d" % [stem, row.min_text, row.min_touch, (row.cut as Array).size(), (row.over as Array).size()])


## What is open now; the test itself while one scene gives way to the next.
func _page() -> Node:
	var scene := get_tree().current_scene
	return scene if is_instance_valid(scene) else self
