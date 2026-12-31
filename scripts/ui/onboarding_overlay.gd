extends CanvasLayer
## The opening lesson of a fresh profile: why the city is dark, a tour of the live screen, then three things to do by hand.
## A player has no way round it. Skip, and a Next that ends the last page, exist for the test harnesses only (TutorialSystem.harness).
const TRANSITION_SECONDS := 0.14
const READY_SECONDS := 1.1  ## the three green rows stay this long before the street is live
## Widths of the card and sizes of its words, from the best to the least; the smallest words are still 13 px on the glass.
const _WIDTHS: Array[float] = [430.0, 380.0, 330.0, 290.0, 250.0, 220.0, 190.0, 168.0]
const _WORDS: Array[float] = [1.0, 0.92, 0.84, 0.76]
const TOUR := &"onboarding_tour"  ## from the second page on the street and its HUD are live, and nobody in it moves
const _TERMINAL_LAYOUT := preload("res://scripts/ui/terminal_layout.gd")
const _TOUCH_LAYOUT := preload("res://scripts/ui/hud_touch_layout.gd")
const _InputRemap := preload("res://scripts/systems/input_remap.gd")
const _FADE := preload("res://scripts/ui/hud_fade.gd")
## A mark is [what the HUD calls it, its name, how to use it, the same with a keyboard and a mouse].
const PANELS: Array[Dictionary] = [
	{"kind": &"story", "img": "res://assets/textures/onboard_v2/onboard_02_light_256x144.webp"},
	{"kind": &"tour", "marks": [
		[&"move", "ONBOARD_MOVE", "ONBOARD_MOVE_HOW", "ONBOARD_MOVE_KEYS"],
		[&"look", "ONBOARD_LOOK", "ONBOARD_LOOK_HOW", "ONBOARD_LOOK_KEYS"]]},
	{"kind": &"tour", "marks": [
		[&"torch", "ONBOARD_TORCH", "ONBOARD_TORCH_HOW", "ONBOARD_TORCH_KEYS"],
		[&"battery", "ONBOARD_CHARGE", "ONBOARD_CHARGE_HOW", "ONBOARD_CHARGE_HOW"]]},
	{"kind": &"tour", "marks": [
		[&"attack", "ONBOARD_STRIKE", "ONBOARD_STRIKE_HOW", "ONBOARD_STRIKE_KEYS"],
		[&"hand", "ONBOARD_HAND", "ONBOARD_HAND_HOW", "ONBOARD_HAND_KEYS"]]},
	{"kind": &"tour", "marks": [
		[&"health", "ONBOARD_HEALTH", "ONBOARD_HEALTH_HOW", "ONBOARD_HEALTH_HOW"],
		[&"slots", "ONBOARD_MEDKIT", "ONBOARD_MEDKIT_HOW", "ONBOARD_MEDKIT_HOW"]]},
	{"kind": &"tour", "marks": [
		[&"map", "ONBOARD_MAP", "ONBOARD_MAP_HOW", "ONBOARD_MAP_KEYS"],
		[&"goal", "ONBOARD_TASK", "ONBOARD_TASK_HOW", "ONBOARD_TASK_HOW"],
		[&"pause", "ONBOARD_PAUSE", "ONBOARD_PAUSE_HOW", "ONBOARD_PAUSE_KEYS"]]},
	{"kind": &"try", "marks": [
		[&"torch", "ONBOARD_TRY_TORCH", "", ""],
		[&"attack", "ONBOARD_TRY_STRIKE", "", ""],
		[&"hand", "ONBOARD_TRY_HAND", "ONBOARD_TRY_HAND", "ONBOARD_TRY_HAND_KEYS"]]},
]
const AUTO_HIDE_DISTRICT: StringName = &"suburbs"
const AUTO_HIDE_STAGE: int = 2  ## DistrictData.Stage.STREETS

var _root: Control
var _card: PanelContainer
var _art: TextureRect
var _shade: ColorRect
var _marks: Marks
var _body: VBoxContainer
var _heading: Label
var _count: Label
var _bar: HBoxContainer
var _skip: Button
var _next: Button
var _showing := false
var _index := 0
var _touch := false
var _transition: Tween
var _done := {}  ## what the player has done on the last page
var _ready_left := -1.0
var _seat_left := 0.0
var _seated: Array = []  ## what the place of the card was worked out from
var _seat := Rect2()
var _pool: Node  ## lets the creatures near the player go four times a second, so it stands still with them
var _bound_interactor: Node = null
var _held := {}  ## who stands still during the lesson, and how they ran before


## Rings round the live controls, each with its name on a small plate.
class Marks:
	extends Control
	var rings: Array[Rect2] = []
	var green: Array[bool] = []
	var ties: Array = []  ## from the edge of a name to its ring
	var unit := 1.0
	var beat := 0.0

	func _draw() -> void:
		var glow := 1.0 if SettingsManager.get_setting("reduce_ui_motion", false) else 0.72 + 0.28 * sin(beat * 3.4)
		for tie: Array in ties:
			draw_line(tie[0], tie[1], Color(UnslopThemeStyler.AMBER, 0.8), 2.0 * unit, true)
		for i in rings.size():
			var tint: Color = UnslopThemeStyler.EMERALD if green[i] else UnslopThemeStyler.AMBER
			for line: Array in [[9.0, 0.22 * glow], [3.0, 1.0 if green[i] else glow]]:
				var ring := StyleBoxFlat.new()
				ring.draw_center = false
				ring.border_color = Color(tint, line[1])
				ring.set_border_width_all(roundi(float(line[0]) * minf(unit, 1.4)))
				var short := minf(rings[i].size.x, rings[i].size.y)
				var round_key := absf(rings[i].size.x - rings[i].size.y) < 10.0
				ring.set_corner_radius_all(roundi(short * 0.5 if round_key else minf(short * 0.3, 40.0)))
				ring.corner_detail = 16
				draw_style_box(ring, rings[i])


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	layer = 95
	LocalizationManager.language_changed.connect(_on_language_changed)
	UniversalMobileViewport.insets_changed.connect(_fit_plate)
	EventBus.game_started.connect(_request_intro)
	EventBus.district_stage_changed.connect(_on_district_stage_changed)
	EventBus.player_interact_available.connect(_on_reach_changed)
	_bind_interactor()
	# game_started fires before the game scene exists (Routes.start_game), so a new game's first frame is this call.
	if GameManager.is_playing() or GameManager.is_paused():
		_request_intro.call_deferred()


func _exit_tree() -> void:
	if is_instance_valid(_transition):
		_transition.kill()
	if _showing:
		_release_all()
		_set_showing(false)
		var tree := get_tree()
		if is_instance_valid(tree) and is_instance_valid(GameManager) and not GameManager.is_paused():
			tree.paused = false


func _input(event: InputEvent) -> void:
	# Only the story holds the game; after it, Pause is the Pause of the game.
	if not _showing or _index > 0 or event.device == InputEvent.DEVICE_ID_EMULATION or event.is_echo():
		return
	if event.is_action_pressed(&"ui_pause") or event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		finish_back()


## Back never closes the lesson for a player.
func finish_back() -> void:
	if TutorialSystem.harness:
		_finish()


func _trying() -> bool:
	return PANELS[_index]["kind"] == &"try"


func _request_intro() -> void:
	set_process(false)
	# UI-03: Resume unfinished mandatory practice on Continue even when parts > 0.
	if is_inside_tree() and not SaveSystem.is_onboard_done():
		_on_game_started()


func _on_game_started() -> void:
	if SaveSystem.is_onboard_done() or _showing or not ResourceLoader.exists(PANELS[0]["img"]):
		return
	_try_show()


func _process(delta: float) -> void:
	if _showing:
		_run_page(clampf(delta, 0.0, 0.1))
	else:
		_try_show()


func _try_show() -> void:
	# One pending lesson per scene, including when a call interrupts Start.
	if SaveSystem.is_onboard_done() or _showing or not (GameManager.is_playing() or GameManager.is_paused()):
		set_process(false)
		return
	if UIManager.is_hud_blocked() or get_tree().paused:
		set_process(true)
		return
	_build()
	_show_panel()


func _on_district_stage_changed(district_id: StringName, stage: int) -> void:
	# C50-UI-06: NEVER bypass/mark mandatory practice complete merely because stage reached STREETS.
	if _showing and district_id == AUTO_HIDE_DISTRICT and stage >= AUTO_HIDE_STAGE:
		_release_all()
		_seat_left = 0.0


## The story holds the game. The tour and the practice play it.
func _set_showing(showing: bool) -> void:
	_showing = showing
	# The map has its own CanvasLayer, outside the HUD. Notify it synchronously
	# even while paused; a map mounted later reads the same state in _ready.
	remove_from_group(&"onboarding_open")
	remove_from_group(TOUR)
	if showing and _index == 0:
		add_to_group(&"onboarding_open")
	elif showing:
		add_to_group(TOUR)
	if showing:
		InputService.release_touch_input()
		TutorialSystem.suspend_for_intro()
	get_tree().call_group(&"progressive_map", &"_sync_minimap_visibility")


func _build() -> void:
	if _showing:
		return
	_index = 0
	_done.clear()
	_ready_left = -1.0
	_set_showing(true)
	get_tree().paused = true
	_touch = _TOUCH_LAYOUT.is_mobile() or InputService.is_touch_device() or Input.emulate_touch_from_mouse
	var hud := _hud()
	if hud != null:
		_touch = hud.call(&"has_touch_ui")
	if not _touch:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_root = Control.new()
	_root.theme = CraftThemeBridge.build()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	if not get_viewport().size_changed.is_connected(_fit_plate):
		get_viewport().size_changed.connect(_fit_plate)

	_art = TextureRect.new()
	_art.texture = load(PANELS[0]["img"]) as Texture2D
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_shade = ColorRect.new()
	_shade.color = Color(UnslopThemeStyler.COAL, 0.5)
	_marks = Marks.new()
	for sheet: Control in [_art, _shade, _marks]:
		sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
		sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(sheet)

	_card = PanelContainer.new()
	_card.name = &"OnboardingFrame"
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_card)
	_card.minimum_size_changed.connect(_seat_plate, CONNECT_DEFERRED)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(column)
	_heading = Label.new()
	_heading.name = &"IntroTitle"
	column.add_child(_heading)
	UnslopThemeStyler.UIWindowFrame.apply(_card, _heading)
	_heading.add_theme_color_override("font_color", UnslopThemeStyler.GOLD_HOT)
	_body = VBoxContainer.new()
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_body)

	_bar = HBoxContainer.new()
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_bar)
	_count = Label.new()
	_count.name = &"PageCount"
	_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_count.add_theme_color_override("font_color", UnslopThemeStyler.MUTED)
	_bar.add_child(_count)
	if TutorialSystem.harness:
		_skip = _add_action(&"SkipBtn", false)
		_skip.pressed.connect(_finish)
	_next = _add_action(&"NextBtn", true)
	_next.pressed.connect(_on_next)
	set_process(true)


func _add_action(node_name: StringName, primary: bool) -> Button:
	var button := Button.new()
	button.name = node_name
	CraftThemeBridge.prepare_action(button, primary)
	button.autowrap_mode = TextServer.AUTOWRAP_OFF  # a word never breaks in the middle
	InputService.guard_button(button)
	_bar.add_child(button)
	return button


func _hud() -> Node:
	var scene := get_tree().current_scene if is_inside_tree() else null
	var hud := scene.get_node_or_null(^"HUD") if scene != null else null
	return hud if hud != null and hud.has_method(&"tour_rects") else null


func _show_panel() -> void:
	_open_page(0)


func _open_page(index: int) -> void:
	_index = clampi(index, 0, PANELS.size() - 1)
	var live := _trying()
	var hud := _hud()
	if hud != null:
		hud.call(&"tour_show", _index > 0 and not live)
	_set_showing(true)
	if _index > 0:
		if not GameManager.is_paused():
			get_tree().paused = false
		_hold_creatures()
	if live:
		InputService.refresh_mouse_mode()
		_start_trying()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE if live else Control.MOUSE_FILTER_STOP
	_art.visible = _index == 0
	_shade.visible = _index == 0
	_bar.visible = not live or TutorialSystem.harness
	_write_page()
	if _next.is_visible_in_tree() and not live:
		_next.grab_focus()
	if _transition != null and _transition.is_valid():
		_transition.kill()
	_card.modulate.a = 1.0
	if SettingsManager.get_setting("reduce_ui_motion", false):
		return
	_transition = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_transition.set_ignore_time_scale(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_card.modulate.a = 0.0
	_transition.tween_property(_card, "modulate:a", 1.0, TRANSITION_SECONDS)


func _on_language_changed(_language: String) -> void:
	if _showing:
		_write_page()
		# C50-UI-09: Rebuild active live practice prompt immediately on RU<->EN switch.
		if _trying() and not _done.has(&"hand"):
			EventBus.interact_prompt_changed.emit(LocalizationManager.t("ONBOARD_TRY_PROMPT"))


## The words of the page. The rows are made anew: a page turn and a language switch are the only callers.
func _write_page() -> void:
	for box: Node in [_body, _marks]:
		for old: Node in box.get_children():
			box.remove_child(old)
			old.queue_free()
	var page: Dictionary = PANELS[_index]
	_count.text = "%d / %d" % [_index + 1, PANELS.size()]
	_next.text = LocalizationManager.t("ONBOARD_START" if _trying() else "ONBOARD_NEXT")
	if is_instance_valid(_skip):
		_skip.text = LocalizationManager.t("UI_SKIP")
	_heading.visible = page["kind"] != &"tour"
	if page["kind"] == &"story":
		_heading.text = LocalizationManager.t("ONBOARD_STORY_TITLE")
		for key: String in ["ONBOARD_STORY_DARK", "ONBOARD_STORY_SHADOWS"]:
			_add_words("", LocalizationManager.t(key))
		_add_words(LocalizationManager.t("ONBOARD_GOAL"), LocalizationManager.t("ONBOARD_STORY_TASK"))
	else:
		_heading.text = LocalizationManager.t("TUT_COMPLETE" if _ready_left >= 0.0 else "ONBOARD_TRY_TITLE")
		for mark: Array in page["marks"]:
			var name_ := LocalizationManager.t(mark[1])
			if _trying():
				var key := String(mark[2] if _touch else mark[3]) if mark.size() >= 4 and not String(mark[2]).is_empty() else String(mark[1])
				var task_text := _with_keys(LocalizationManager.t(key)) if key != String(mark[1]) else name_
				_add_task(mark[0], task_text)
			else:
				_add_words(name_, _with_keys(LocalizationManager.t(mark[2] if _touch else mark[3])))
				_add_plate(name_)
	_fit_plate()


func _add_words(name_: String, words: String) -> void:
	var row := RichTextLabel.new()
	row.bbcode_enabled = true
	row.fit_content = true
	row.scroll_active = false
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.autowrap_mode = TextServer.AUTOWRAP_WORD
	row.add_theme_color_override("default_color", UnslopThemeStyler.INK)
	row.text = words if name_.is_empty() else "[color=#%s]%s.[/color] %s" % [UnslopThemeStyler.GOLD_HOT.to_html(false), name_, words]
	_body.add_child(row)


## One thing to do: an empty box that turns green.
func _add_task(id: StringName, words: String) -> void:
	var done := _done.has(id)
	var row := HBoxContainer.new()
	row.name = "Try_%s" % id
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := TextureRect.new()
	box.texture = UnslopThemeStyler.checkbox_icon(done)
	box.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	box.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(box)
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var action: StringName = {&"torch": &"flashlight_toggle", &"attack": &"attack", &"hand": &"interact"}[id]
	label.text = words if _touch else "%s  ·  %s" % [words, _key(action)]
	label.add_theme_color_override("font_color", UnslopThemeStyler.EMERALD.lightened(0.3) if done else UnslopThemeStyler.INK)
	if done:
		box.modulate = UnslopThemeStyler.EMERALD.lightened(0.3)
	row.add_child(label)
	_body.add_child(row)


## The name of a control, on a plate beside its ring.
func _add_plate(words: String) -> void:
	var plate := Label.new()
	plate.text = words
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_theme_color_override("font_color", UnslopThemeStyler.GOLD_HOT)
	_marks.add_child(plate)


func _key(action: StringName) -> String:
	if action == &"attack":
		return LocalizationManager.t("KEY_MOUSE_LEFT")
	var code := _InputRemap.key_of(action)
	return OS.get_keycode_string(code as Key) if DisplayServer.get_name() == "headless" else _InputRemap.key_text(code)


func _with_keys(words: String) -> String:
	if not words.contains("{"):
		return words
	var walk := ""
	for way: StringName in [&"move_up", &"move_left", &"move_down", &"move_right"]:
		walk += (" " if walk != "" else "") + _key(way)
	return words.format({"walk": walk, "run": _key(&"run"), "torch": _key(&"flashlight_toggle"), "strike": _key(&"attack"),
		"hand": _key(&"interact"), "map": _key(&"city_map_toggle")})


## On a small screen the canvas shrinks, so the card and its words grow and stay the size they were drawn for.
func _fit_plate() -> void:
	if not _showing or not is_instance_valid(_card) or not _card.is_inside_tree():
		return
	var unit := _TERMINAL_LAYOUT.sheet_scale(get_viewport())
	_seated.clear()
	_dress(unit)
	# Even the lowest frame of the shared press pulse retains a full touch target, and the pulse reserves its own room.
	_bar.add_theme_constant_override("separation", roundi(16.0 * unit))
	for button: Button in [_skip, _next]:
		if is_instance_valid(button):
			button.add_theme_font_size_override("font_size", ThemeProvider.size_step(18.0 * unit))
			button.custom_minimum_size = Vector2(116.0 * unit, ceilf(48.0 * unit / UISFX.PRESS_SCALE))
	for plate: Node in _marks.get_children():
		var box := StyleBoxFlat.new()
		box.bg_color = Color(UnslopThemeStyler.COAL, 0.9)
		box.border_color = Color(UnslopThemeStyler.AMBER, 0.7)
		box.set_border_width_all(1)
		box.set_corner_radius_all(roundi(5.0 * unit))
		box.content_margin_left = 8.0 * unit
		box.content_margin_right = 8.0 * unit
		box.content_margin_top = 2.0 * unit
		box.content_margin_bottom = 2.0 * unit
		(plate as Label).add_theme_stylebox_override("normal", box)
		(plate as Label).add_theme_font_size_override("font_size", ThemeProvider.size_step(16.0 * unit))
	_seat_plate()


## The words of the card and the air around them. The buttons keep their size: they are for a thumb.
func _dress(unit: float) -> void:
	var story := _index == 0
	var words := ThemeProvider.size_step((21.0 if story else 17.0) * unit)
	_heading.add_theme_font_size_override("font_size", ThemeProvider.size_step((34.0 if story else 22.0) * unit))
	_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if story else HORIZONTAL_ALIGNMENT_LEFT
	_count.add_theme_font_size_override("font_size", ThemeProvider.size_step(16.0 * unit))
	_body.add_theme_constant_override("separation", roundi((12.0 if story else 8.0) * unit))
	(_body.get_parent() as VBoxContainer).add_theme_constant_override("separation", roundi((14.0 if story else 8.0) * unit))
	var face := _card.get_theme_stylebox(&"panel")
	face.content_margin_left = 20.0 * unit
	face.content_margin_right = 20.0 * unit
	face.content_margin_top = 12.0 * unit
	face.content_margin_bottom = 12.0 * unit
	for row: Node in _body.get_children():
		if row is RichTextLabel:
			(row as RichTextLabel).add_theme_font_size_override("normal_font_size", words)
		else:
			(row.get_child(0) as Control).custom_minimum_size = Vector2.ONE * roundf(26.0 * unit)
			(row.get_child(1) as Label).add_theme_font_size_override("font_size", ThemeProvider.size_step(18.0 * unit))
			(row as HBoxContainer).add_theme_constant_override("separation", roundi(10.0 * unit))


## Rings on the controls, names beside the rings, and the card where it covers neither them nor the rest of the HUD.
func _seat_plate() -> void:
	if not _showing or not is_instance_valid(_card) or not _card.is_inside_tree():
		return
	var view := get_viewport().get_visible_rect().size
	var inset := UiScale.insets(view)
	var unit := _TERMINAL_LAYOUT.sheet_scale(get_viewport())
	var safe := Rect2(inset.x, inset.y, view.x - inset.x - inset.z, view.y - inset.y - inset.w).grow(-6.0)
	if _index == 0:
		_marks.rings.clear()
		_marks.green.clear()
		_marks.ties.clear()
		_marks.queue_redraw()
		var width := minf(720.0 * unit, safe.size.x - 24.0)
		_card.size = Vector2(width, 0.0)
		_card.position = (safe.get_center() - _card.size * 0.5).max(safe.position)
		return
	var hud := _hud()
	var keys: Dictionary = hud.call(&"tour_rects") if hud != null else {}
	if _touch and not keys.is_empty():
		keys[&"look"] = _look_area(keys, view)
	# UI-04/UI-11: Reserve ALL visible HUD rects (including the right-side 72x72 Hand button even while faded during practice!).
	var taken: Array[Rect2] = []
	if hud != null:
		var hand_node := hud.get_node_or_null("BottomRight/BtnInteract") as Control
		if hand_node != null and hand_node.is_visible_in_tree():
			var hbox := hand_node.get_global_rect()
			if hbox.has_area():
				keys[&"hand"] = hbox
		for widget_path: String in ["TopLeft/Bat", "TopLeft/HP", "BottomCenter", "BtnPause", "LogToggle", "BottomRight/BtnFlash", "BottomRight/BtnAttack", "BottomRight/BtnStealth", "BottomRight/BtnSprint", "BottomRight/BtnInventory", "BottomRight/BtnBag", "BottomRight/BtnUtility", "TopRight"]:
			var wn := hud.get_node_or_null(widget_path) as Control
			if wn != null and wn.is_visible_in_tree():
				var wr := wn.get_global_rect()
				var wp := wn.get_node_or_null(^"Plate") as Control
				if wp != null:
					wr = wp.get_global_transform() * Rect2(Vector2.ZERO, wp.size)
				if wr.has_area():
					taken.append(wr.grow(6.0))
	for id: StringName in keys:
		if id != &"look":
			taken.append((keys[id] as Rect2).grow(6.0))
	_marks.rings.clear()
	_marks.green.clear()
	var own: Array[Rect2] = []
	var plates := _marks.get_children()
	var marks: Array = PANELS[_index]["marks"]
	var named: Array = []
	for i in marks.size():
		var id: StringName = marks[i][0]
		var plate := plates[i] as Label if i < plates.size() else null
		if plate != null:
			plate.visible = keys.has(id)
		if not keys.has(id):
			continue
		var ring := (keys[id] as Rect2).grow(5.0)
		_marks.rings.append(ring)
		_marks.green.append(_done.has(id))
		taken.append(ring)
		own.append(ring)
		if plate != null:
			named.append([ring, plate, id])
	named.sort_custom(func(a: Array, b: Array) -> bool: return (a[0] as Rect2).end.x > (b[0] as Rect2).end.x)  # a key in the corner has the fewest places
	_marks.ties.clear()
	for item: Array in named:
		var ring: Rect2 = item[0]
		var plate: Label = item[1]
		plate.size = plate.get_minimum_size()
		if item[2] == &"look":
			plate.position = ring.position + Vector2((ring.size.x - plate.size.x) * 0.5, 14.0 * unit)
		else:
			plate.position = beside(plate.size, ring, safe, taken)
			var from := ring.get_center().clamp(plate.position, plate.position + plate.size)
			_marks.ties.append([from, from.clamp(ring.position, ring.end)])
		taken.append(Rect2(plate.position, plate.size).grow(4.0))
		own.append(taken[-1])
	_marks.unit = unit
	_marks.queue_redraw()
	if keys.has(&"prompt"):
		own.append((keys[&"prompt"] as Rect2).grow(6.0))
	# UI-04/UI-11: the card covers no control at all; where that is too much to ask, none of this page's own, and never the
	# charge, the health, the bag or the hand, also while the hand is still faded out.
	var vital: Array[Rect2] = []
	for id: StringName in [&"battery", &"health", &"bag", &"hand"]:
		if keys.has(id):
			vital.append((keys[id] as Rect2).grow(8.0))
	own.append_array(vital)
	var inputs := [safe, unit, taken, own]
	if inputs != _seated:
		_seated = inputs
		_seat = _find_seat(safe, unit, taken, own, vital)
	_card.size = Vector2(_seat.size.x, 0.0)
	_card.position = _seat.position


## The first place that is free: at full size beside everything, then beside what this page is about, then with smaller words.
func _find_seat(safe: Rect2, unit: float, taken: Array[Rect2], own: Array[Rect2], vital: Array[Rect2]) -> Rect2:
	var want := safe.get_center() if not _trying() else Vector2(safe.get_center().x, safe.position.y + 8.0)
	for words: float in _WORDS:
		_dress(unit * words)
		var least := _card.get_combined_minimum_size().x
		var reserves: Array = [taken, own]
		if words == _WORDS[-1]:
			reserves.append(vital)
		for reserved: Array[Rect2] in reserves:
			for width: float in _WIDTHS:
				var size_ := Vector2(clampf(width * unit, least, safe.size.x), 0.0)
				size_.y = _tall(size_.x, unit * words)
				var at := free_place(size_, safe, reserved, want)
				if at.is_finite():
					return Rect2(at, size_)
	return Rect2(safe.position, Vector2(_WIDTHS[-1] * unit, 0.0))


## The height of the card at a width, before the container has laid its words out.
func _tall(width: float, unit: float) -> float:
	var face := _card.get_theme_stylebox(&"panel")
	var column := _body.get_parent() as VBoxContainer
	var gap := float(column.get_theme_constant(&"separation"))
	var out := face.get_minimum_size().y
	if _heading.visible:
		out += _heading.get_minimum_size().y + gap
	if _bar.visible:
		out += _bar.get_combined_minimum_size().y + gap
	out += float(_body.get_theme_constant(&"separation")) * (_body.get_child_count() - 1)
	for row: Control in _body.get_children():
		if row is RichTextLabel:
			var font := row.get_theme_font(&"normal_font")
			var size_ := row.get_theme_font_size(&"normal_font_size")
			out += font.get_multiline_string_size((row as RichTextLabel).get_parsed_text(), HORIZONTAL_ALIGNMENT_LEFT, width - face.get_minimum_size().x, size_).y
		else:
			var icon := row.get_child(0) as Control
			var label := row.get_child(1) as Label
			var font := label.get_theme_font(&"font")
			var size_ := label.get_theme_font_size(&"font_size")
			var room := width - face.get_minimum_size().x - icon.custom_minimum_size.x - row.get_theme_constant(&"separation")
			var high := font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, room, size_).y
			high += (roundf(high / font.get_height(size_)) - 1.0) * label.get_theme_constant(&"line_spacing")
			out += maxf(icon.custom_minimum_size.y, high)
	return ceilf(out + 2.0 * unit)


## The free glass between the middle and the thumb's keys: the surface that turns the head.
static func _look_area(keys: Dictionary, view: Vector2) -> Rect2:
	var left := view.x * 0.52
	var right := view.x * 0.80
	var low := view.y * 0.78
	if keys.has(&"slots"):
		low = minf(low, (keys[&"slots"] as Rect2).position.y - 16.0)
	for id: StringName in keys:
		var key: Rect2 = keys[id]
		if key.position.x > left and key.position.y < low:
			right = minf(right, key.position.x - 14.0)
	return Rect2(left, view.y * 0.16, maxf(60.0, right - left), low - view.y * 0.16)


## Beside `ring`, on the side of the middle first; where all of that is taken, the nearest free place.
static func beside(size_: Vector2, ring: Rect2, safe: Rect2, taken: Array[Rect2]) -> Vector2:
	var mid := ring.get_center()
	var left := Vector2(ring.position.x - size_.x - 10.0, mid.y - size_.y * 0.5)
	var right := Vector2(ring.end.x + 10.0, mid.y - size_.y * 0.5)
	var over := Vector2(mid.x - size_.x * 0.5, ring.position.y - size_.y - 8.0)
	var under := Vector2(mid.x - size_.x * 0.5, ring.end.y + 8.0)
	var places: Array[Vector2] = [left, over, under, right]
	if mid.x < safe.get_center().x:
		places = [right, over, under, left]
	places.append_array([Vector2(left.x, ring.position.y), Vector2(left.x, ring.end.y - size_.y), Vector2(right.x, ring.position.y), Vector2(right.x, ring.end.y - size_.y)])
	var best := places[0]
	var least := INF
	for at: Vector2 in places:
		var box := Rect2(at.clamp(safe.position, (safe.end - size_).max(safe.position)), size_)
		var hit := 0.0
		for other: Rect2 in taken:
			hit += box.intersection(other).get_area()
		if hit < least:
			least = hit
			best = box.position
		if hit <= 0.0:
			return best.round()
	var free := free_place(size_, safe, taken, mid)
	return free if free.is_finite() else best.round()


## The place for `size_` nearest to `want` that touches nothing in `taken`; infinite when there is none.
static func free_place(size_: Vector2, safe: Rect2, taken: Array[Rect2], want: Vector2) -> Vector2:
	var best := Vector2.INF
	var near := INF
	var room := safe.size - size_
	if room.x < 0.0 or room.y < 0.0:
		return best
	for ix in range(0, int(room.x) + 1, 6):
		var down := 0.0
		while down <= room.y:
			var box := Rect2(safe.position + Vector2(ix, down), size_)
			var next := down + 6.0
			var far := box.get_center().distance_squared_to(want)
			if far < near:
				var clear := true
				for other: Rect2 in taken:
					if box.intersects(other):
						clear = false
						next = maxf(next, other.end.y - safe.position.y)  # nothing fits before the end of what is in the way
						break
				if clear:
					near = far
					best = box.position
			down = next
	return best


# --- the last page ---

func _start_trying() -> void:
	_done.clear()
	_ready_left = -1.0
	var player := GameManager.player
	if is_instance_valid(player) and player.get("flashlight_enabled") == true and player.has_method(&"toggle_flashlight"):
		player.call(&"toggle_flashlight")
	# C50-UI-05: Never fake prompt availability for an empty target!
	# Only refresh real Interactor target state so hand practice credits REAL successful interaction only.
	_give_hand_back()


func _bind_interactor() -> void:
	var player := GameManager.player
	var scanner := player.get_node_or_null(^"Interactor") if is_instance_valid(player) else null
	if scanner == _bound_interactor:
		return
	if is_instance_valid(_bound_interactor) and _bound_interactor.has_signal(&"interaction_succeeded") and _bound_interactor.is_connected(&"interaction_succeeded", _on_interaction_succeeded):
		_bound_interactor.disconnect(&"interaction_succeeded", _on_interaction_succeeded)
	_bound_interactor = scanner
	if is_instance_valid(_bound_interactor) and _bound_interactor.has_signal(&"interaction_succeeded") and not _bound_interactor.is_connected(&"interaction_succeeded", _on_interaction_succeeded):
		_bound_interactor.connect(&"interaction_succeeded", _on_interaction_succeeded)

func _run_page(delta: float) -> void:
	if _index == 0:
		return
	_bind_interactor()
	_root.visible = not UIManager.is_hud_blocked()
	if not _root.visible:
		return
	_marks.beat += delta
	_marks.queue_redraw()
	if _ready_left >= 0.0:
		_ready_left -= delta
		if _ready_left < 0.0:
			_finish(false)
		return
	_seat_left -= delta
	if _seat_left <= 0.0:  # the bag, a drawn gun or a turned phone moves the keys
		_seat_left = 0.25
		_hold_creatures()
		_seat_plate()
	var player := GameManager.player
	if not _trying() or not is_instance_valid(player):
		return
	if player.get("flashlight_enabled") == true:
		_mark_done(&"torch")
	if player.get("_attack_phase") in ["windup", "active"]:
		_mark_done(&"attack")


func _on_hand() -> void:
	# UI-02: Raw interact tap never credits Hand practice; only Interactor.interaction_succeeded does.
	pass

func _on_interaction_succeeded(target: Node, _action: StringName) -> void:
	# UI-02: Credit Hand practice ONLY after a committed interaction effect succeeds.
	if not (_showing and _trying() and _root.visible):
		return
	if target == null or not is_instance_valid(target):
		return
	_mark_done(&"hand")


## C50-UI-05: Keep real scanner state truthful (no synthetic prompt offer on empty target).
## The HUD lights its hand first; the card makes way for it before the frame is drawn.
func _on_reach_changed(_available: bool) -> void:
	if _showing and _trying():
		_seat_plate.call_deferred()


func _offer_hand() -> void:
	_give_hand_back()


func _mark_done(id: StringName) -> void:
	if _done.has(id) or _ready_left >= 0.0:
		return
	_done[id] = true
	UISFX.pickup()
	if id == &"hand":
		_give_hand_back()
	if _done.size() == (PANELS[_index]["marks"] as Array).size():
		_ready_left = READY_SECONDS
	_write_page()


## What is really in reach now, or nothing.
func _give_hand_back() -> void:
	var scanner := GameManager.player.get_node_or_null(^"Interactor") if is_instance_valid(GameManager.player) else null
	if scanner != null and scanner.call(&"current_target") != null:
		scanner.call(&"_refresh_target", true)
	else:
		EventBus.player_interact_available.emit(false)


## Creatures stand still to the end of the lesson, the player while the tour points at the keys.
func _hold_creatures() -> void:
	var player := GameManager.player
	var still := get_tree().get_nodes_in_group(&"enemies")
	if not is_instance_valid(_pool):
		_pool = get_tree().root.find_child("EnemyPool", true, false)
	if _pool != null:
		still.append(_pool)
	if is_instance_valid(player):
		if not _trying():
			still.append(player)
		elif _held.has(player):
			player.process_mode = _held[player]
			_held.erase(player)
	for body: Node in still:
		if body.process_mode != Node.PROCESS_MODE_DISABLED:
			_held[body] = body.process_mode
			body.process_mode = Node.PROCESS_MODE_DISABLED


func _release_all() -> void:
	for body: Variant in _held:
		if is_instance_valid(body):
			(body as Node).process_mode = _held[body]
	_held.clear()


func _on_next() -> void:
	if _index < PANELS.size() - 1:
		_open_page(_index + 1)
	elif TutorialSystem.harness:
		_finish(false)


func _finish(skip: bool = true, persist_done: bool = true) -> void:
	if not _showing:
		return
	set_process(false)
	_release_all()
	var hud := _hud()
	if hud != null:
		hud.call(&"tour_show", false)
	if _trying() and not _done.has(&"hand") and persist_done:
		_done[&"hand"] = true
		_give_hand_back()
	_index = 0
	_set_showing(false)
	TutorialSystem.finish_intro(skip, ["flashlight", "attack"] if _done.has(&"torch") and _done.has(&"attack") else [])
	if _transition != null and _transition.is_valid():
		_transition.kill()
	InputService.release_touch_input()
	if not GameManager.is_paused():
		get_tree().paused = false
		InputService.refresh_mouse_mode()
	if persist_done or TutorialSystem.harness:
		SaveSystem.mark_onboard_done()
	if _root != null:
		_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if skip or _ready_left >= 0.0 or SettingsManager.get_setting("reduce_ui_motion", false):
			_root.hide()
			_root.queue_free()
		else:
			_bar.hide()
			var gone := _root.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			gone.tween_property(_root, "modulate:a", 0.0, 0.35)
			gone.tween_callback(_root.queue_free)
		_root = null
