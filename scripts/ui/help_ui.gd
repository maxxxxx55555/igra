extends Control
## Help / Codex screen (GOLD MASTER v4 mobile-art pass, STEP 2 onboarding).
## Embeds into the "Codex" tab frame like stats_ui.gd/journal_ui.gd — see
## codex_ui.gd. Two sections: live controls (keyboard actions read from
## InputMap, so this can never drift from project.godot; touch controls as
## a fixed reference list since InputMap has no touch equivalent) and a
## short mechanics glossary. The glossary reuses existing, already-13-
## locale-translated hint/onboarding strings (ponytail: reuse before
## write) rather than authoring new prose.

const _InputRemap := preload("res://scripts/systems/input_remap.gd")

var embedded: bool = false
var _page: ScrollContainer

## action name -> display label key, and the touch HUD control that does
## the same thing (fixed reference text — InputMap has no touch mapping
## to read, unlike the keyboard column).
const CONTROLS: Array[Dictionary] = [
	{"action": "move_up", "label": "HELP_MOVE", "touch": "TOUCH_JOYSTICK"},
	{"action": "run", "label": "KEY_RUN", "touch": "ONBOARD_MOVE_HOW"},
	{"action": "attack", "label": "KEY_ATTACK", "touch": "ONBOARD_STRIKE"},
	{"action": "reload", "label": "KEY_RELOAD", "touch": "KEY_RELOAD"},
	{"action": "jump", "label": "KEY_JUMP", "touch": "HELP_KEYBOARD_ONLY"},
	{"action": "flashlight_toggle", "label": "SCR_FONARIK", "touch": "TOUCH_FLASH_BTN"},
	{"action": "interact", "label": "PROMPT_INTERACT", "touch": "TOUCH_INTERACT_BTN"},
	{"action": "stealth", "label": "HUD_STEALTH", "touch": "TOUCH_STEALTH_BTN"},
	{"action": "inventory_toggle", "label": "KEY_INVENTORY", "touch": "KEY_INVENTORY"},
	{"action": "city_map_toggle", "label": "MAP_TITLE", "touch": "TOUCH_MAP_BTN"},
	{"action": "journal_toggle", "label": "JOURNAL_TITLE", "touch": "TOUCH_MENU_BTN"},
	{"action": "ui_pause", "label": "paused", "touch": "TOUCH_PAUSE_BTN"},
]

## Non-InputMap gesture rows (look drag & double-tap dodge), shown right under
## the mapped CONTROLS list so HELP1 validates every InputMap action strictly.
const GESTURE_CONTROLS: Array[Dictionary] = [
	{"key": "MOUSE", "label": "ONBOARD_LOOK", "touch": "ONBOARD_LOOK_HOW"},
	{"key": "2x MOVE", "label": "TUT_DODGE", "touch": "TUT_DODGE"},
]

## Glossary: title key (existing, short) -> description key (existing,
## already 13-locale). icon: assets/textures/items/<icon>.webp.
const GLOSSARY: Array[Dictionary] = [
	{"title": "HUD_BATTERY", "desc": "TUT_BATTERY_FOUND", "icon": "icon_battery"},
	{"title": "Cable Puzzle", "desc": "ONBOARD_06_CAPTION", "icon": "cable"},
	{"title": "HUD_STEALTH", "desc": "ONBOARD_07_CAPTION", "icon": "icon_eye"},
	{"title": "HELP_STREETLIGHTS", "desc": "ONBOARD_04_CAPTION", "icon": "icon_lamp"},
	{"title": "SCR_FONARIK", "desc": "HINT_FLASHLIGHT", "icon": "flashlight"},
]

func _ready() -> void:
	_build()
	LocalizationManager.language_changed.connect(_on_language_changed)

func _on_language_changed(_language: String) -> void:
	var position_before := _page.scroll_vertical if is_instance_valid(_page) else 0
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_build()
	_page.set_deferred("scroll_vertical", position_before)

func _exit_tree() -> void:
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)

func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = CraftThemeBridge.build()
	if not embedded:
		var bg := ColorRect.new()
		bg.color = Color(ThemeProvider.COLOR_BG_DARK, 0.94)
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(bg)

	var scroll := ScrollContainer.new()
	_page = scroll
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(scroll)
	scroll.offset_left = 24
	scroll.offset_right = -24
	scroll.offset_top = 12
	scroll.offset_bottom = -12
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 14)
	scroll.add_child(col)

	if not embedded:
		var t := Label.new()
		t.text = LocalizationManager.t("Help")
		t.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_TITLE)
		t.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(t)

	_section_header(col, "controls", "tool")
	for row in CONTROLS:
		_control_row(col, LocalizationManager.t(String(row["label"])),
			_keycap_for(String(row["action"])), LocalizationManager.t(String(row["touch"])))
	for grow in GESTURE_CONTROLS:
		_control_row(col, LocalizationManager.t(String(grow["label"])),
			String(grow["key"]), LocalizationManager.t(String(grow["touch"])))

	_section_header(col, "HELP_GLOSSARY", "document")
	for g in GLOSSARY:
		_glossary_entry(col, LocalizationManager.t(String(g["title"])),
			LocalizationManager.t(String(g["desc"])), String(g["icon"]))

	if not embedded:
		var close_btn := Button.new()
		close_btn.text = LocalizationManager.t("ui_close")
		CraftThemeBridge.prepare_action(close_btn)
		close_btn.pressed.connect(func() -> void: UIManager.close(&"help"))
		col.add_child(close_btn)

func _section_header(parent: Node, key: String, icon_id: String) -> void:
	var row := HBoxContainer.new()
	row.focus_mode = Control.FOCUS_ALL
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	_icon(row, icon_id, 40)
	var l := Label.new()
	l.text = LocalizationManager.t(key)
	l.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_TITLE - 4)
	l.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	row.add_child(l)
	CraftThemeBridge.add_rule(parent as Container)

## One control row: action label, then its keyboard keycap and its touch
## HUD equivalent side by side — a player on either input method finds
## their column at a glance.
func _control_row(parent: Node, label: String, keycap: String, touch: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var lk := Label.new()
	lk.text = label
	lk.custom_minimum_size.x = 300  # the three columns sit together: an expanding label put the keycap a screen away from its action
	lk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(lk)
	var lkey := Label.new()
	lkey.text = keycap
	lkey.add_theme_font_override("font", ThemeProvider.mono_font())
	lkey.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lkey.custom_minimum_size.x = 110
	lkey.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	row.add_child(lkey)
	var ltouch := Label.new()
	ltouch.text = touch
	ltouch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ltouch.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ltouch.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	row.add_child(ltouch)

func _glossary_entry(parent: Node, title: String, desc: String, icon_id: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	_icon(row, icon_id, 40)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(vb)
	var t := Label.new()
	t.text = title
	t.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	vb.add_child(t)
	var d := Label.new()
	d.text = desc
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
	d.add_theme_constant_override("line_spacing", 4)
	vb.add_child(d)

func _icon(parent: Node, icon_id: String, px: int) -> void:
	if icon_id == "":
		return
	parent.add_child(preload("res://scripts/ui/item_icons.gd").lit(StringName(icon_id), px))

## First bound key/button for an action, as display text ("E", "Space" ...).
## Falls back to the action name if nothing is bound (still readable, never
## a raw KEY_NONE).
## T3: the key column reads the live binding through InputRemap (the same table the
## remap screen writes), so a rebound action shows the player's own key here, and a
## mouse action shows a localized button name instead of an English "Mouse 1". The
## movement row is the one action drawn as one hint ("WASD", or each key after a remap).
func _keycap_for(action: String) -> String:
	var physical_only := DisplayServer.get_name() == "headless"
	if action == "move_up":
		if physical_only:
			var directions := PackedStringArray()
			for direction: StringName in [&"move_up", &"move_left", &"move_down", &"move_right"]:
				directions.append(OS.get_keycode_string(_InputRemap.key_of(direction) as Key))
			return "/".join(directions)
		return _InputRemap.move_text()
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			var k := ev as InputEventKey
			var code: int = k.physical_keycode if k.physical_keycode != 0 else k.keycode
			var label := OS.get_keycode_string(code as Key) if physical_only else _InputRemap.key_text(code)
			if label != "":
				return label
		elif ev is InputEventMouseButton:
			return _InputRemap.mouse_text((ev as InputEventMouseButton).button_index)
	if not InputMap.has_action(action):
		return action
	return _InputRemap.action_text(action)
