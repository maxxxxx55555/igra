extends Control

## Встроен во вкладку «Кодекса»: тогда экран не рисует свой затемняющий фон
## и кнопку закрытия — их даёт общая рамка, — а панель растягивается на всю
## вкладку вместо центрирования.
var embedded: bool = false
var _detail: Control = null
var _page: ScrollContainer
var _detail_id: StringName
var _cards: Dictionary[StringName, Control] = {}

## P1 (CONTENT UX wave): same roster EnemyRosterData base_monster.gd reads
## for weak_spot - existing data, no new tracking. get_entry_for_ai returns
## {} for "shadow" (not in AI_TO_ROSTER and no matching roster key), which
## the detail view treats as "no weak-spot data" rather than a blank row.
const _ROSTER := preload("res://data/balance/enemy_stats.tres")

const _ART := "res://assets/textures/portraits_v2/%s_full_512x768.webp"
## Where the card's strip begins in the 512x768 picture, for the creatures whose head is not at the top of it.
const _FACE_TOP: Dictionary[StringName, int] = {&"brute": 90, &"crawler": 262, &"destroyer": 130, &"hound": 236, &"sharpshooter": 130, &"tvar": 150}

## Keys spelled out explicitly, not assembled as "WEAKSPOT_" + value.to_upper() -
## the i18n audit greps for literal t("...") string arguments and finds
## nothing on a concatenated key (see city_map.gd's STAGE_KEYS for the same
## established fix). Covers every weak_spot value in data/balance/enemy_stats.tres.
const _WEAKSPOT_KEY: Dictionary = {
	"head": "WEAKSPOT_HEAD", "body": "WEAKSPOT_BODY", "back": "WEAKSPOT_BACK",
	"blunt": "WEAKSPOT_BLUNT", "fire_electric": "WEAKSPOT_FIRE_ELECTRIC",
	"fire_immune": "WEAKSPOT_FIRE_IMMUNE", "bullet": "WEAKSPOT_BULLET",
	"strobe_combo": "WEAKSPOT_STROBE_COMBO",
}

func _ready() -> void:
	_build()
	if not LocalizationManager.language_changed.is_connected(_on_lang_changed):
		LocalizationManager.language_changed.connect(_on_lang_changed)
	# The Codex keeps its pages and this one read the game when it was built: shown again, it reads the game again.
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			_on_lang_changed(LocalizationManager.current_lang))

func _exit_tree() -> void:
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_lang_changed):
		LocalizationManager.language_changed.disconnect(_on_lang_changed)

func _on_lang_changed(_lang: String) -> void:
	var position_before := _page.scroll_vertical if is_instance_valid(_page) else 0
	_detail = null
	_cards.clear()
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_build()
	_page.set_deferred("scroll_vertical", position_before)
	if is_visible_in_tree() and _cards.has(_detail_id):
		_open_detail(_detail_id)

func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = CraftThemeBridge.build()
	if not embedded:
		var bg := ColorRect.new()
		bg.color = Color(ThemeProvider.COLOR_BG_DARK, 0.94)
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(bg)
	var panel := PanelContainer.new()
	if embedded:
		panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	else:
		panel.set_anchors_preset(Control.PRESET_CENTER)
		panel.grow_horizontal = Control.GROW_DIRECTION_BOTH  # centre anchor + grow both = centred
		panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(660, 480)
	add_child(panel)
	var vb := VBoxContainer.new()
	panel.add_child(vb)
	var t := Label.new()
	t.visible = not embedded
	t.text = LocalizationManager.t("enc_title")
	t.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_TITLE)
	t.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page = scroll
	vb.add_child(scroll)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	scroll.resized.connect(func() -> void:
		var width := scroll.size.x - scroll.get_v_scroll_bar().get_combined_minimum_size().x
		grid.columns = clampi(floori((width + 12.0) / 250.0), 1, 3))
	for id in Encyclopedia.all_ids():
		var unlocked := Encyclopedia.is_unlocked(id)
		var data := Encyclopedia.get_data(id)
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(190, 140)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(card)
		# P1: unlocked cards open the detail view; locked ones stay inert -
		# there's nothing to reveal, same as the "???" text already shown.
		if unlocked:
			_cards[id] = card
			card.focus_mode = Control.FOCUS_ALL
			var selected := StyleBoxFlat.new()
			selected.bg_color = ThemeProvider.COLOR_IRON
			selected.border_width_left = 4
			selected.border_color = ThemeProvider.COLOR_SODIUM
			var normal := card.get_theme_stylebox("panel")
			for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
				selected.set_content_margin(side, normal.get_margin(side))
			card.focus_entered.connect(card.add_theme_stylebox_override.bind("panel", selected))
			card.focus_exited.connect(card.remove_theme_stylebox_override.bind("panel"))
			card.mouse_filter = Control.MOUSE_FILTER_STOP
			card.gui_input.connect(func(event: InputEvent) -> void:
				var click: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
				if click or event.is_action_pressed("ui_accept"):
					card.accept_event()
					_open_detail(id))
		var cv := VBoxContainer.new()
		card.add_child(cv)
		var full_art := _ART % String(id)
		if unlocked and data and ResourceLoader.exists(full_art):
			var face := AtlasTexture.new()
			face.atlas = load(full_art)
			face.region = Rect2(0, _FACE_TOP.get(id, 40), 512, 260)
			var portrait := TextureRect.new()
			portrait.custom_minimum_size = Vector2(190, 96)
			portrait.texture = face
			portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			cv.add_child(portrait)
		else:
			var prev := ColorRect.new()
			prev.custom_minimum_size = Vector2(190, 96)
			prev.color = data.body_color if (unlocked and data) else ThemeProvider.COLOR_BG_DARK
			cv.add_child(prev)
		var nm := Label.new()
		nm.text = LocalizationManager.name_for("MONSTER_", data.id, data.display_name) if unlocked else "???"
		nm.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER if unlocked else ThemeProvider.COLOR_TEXT_DIM)
		nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cv.add_child(nm)
		var ds := Label.new()
		ds.text = LocalizationManager.name_for("MONSTER_DESC_", data.id, data.description) if unlocked else LocalizationManager.t("enc_locked")
		ds.add_theme_font_size_override("font_size", 15)
		ds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ds.add_theme_constant_override("line_spacing", 4)
		ds.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE if unlocked else ThemeProvider.COLOR_TEXT_DIM)
		cv.add_child(ds)
	if not embedded:
		var b := Button.new()
		b.text = LocalizationManager.t("ui_close")
		CraftThemeBridge.prepare_action(b)
		b.pressed.connect(func() -> void: UIManager.close(&"encyclopedia"))
		vb.add_child(b)

## V.3 7.15 danger: health and damage weighed together (a Shadow is Low, the Architect Critical).
const DANGER_KEYS: Array[String] = ["DANGER_LOW", "DANGER_MEDIUM", "DANGER_HIGH", "DANGER_CRITICAL"]
const DANGER_STEPS: Array[float] = [20.0, 36.0, 60.0]
const DANGER_HP_WEIGHT: float = 0.05
const _POOL := preload("res://scripts/enemies/enemy_pool.gd")

static func danger_level(data: MonsterData) -> int:
	if _ROSTER.get_entry_for_ai(data.id).get("mini_boss", false):
		return DANGER_KEYS.size() - 1
	var score: float = data.max_hp * DANGER_HP_WEIGHT + data.melee_damage
	var level := 0
	for step in DANGER_STEPS:
		if score >= step:
			level += 1
	return level

## V.3 7.16 habitat: the districts whose roster lists the monster (the Architect keeps the power station).
func _habitat_text(id: StringName) -> String:
	var names: Array[String] = []
	for district in _POOL.ROSTER_BY_DISTRICT:
		for scene in _POOL.ROSTER_BY_DISTRICT[district]:
			if (scene as PackedScene).resource_path.get_file().begins_with(String(id) + "_"):
				names.append(LocalizationManager.name_for("DISTRICT_NAME_", district, String(district)))
				break
	if id == &"tvar":
		for district in _POOL.DISTRICT_TVAR_SLOT:
			names.append(LocalizationManager.name_for("DISTRICT_NAME_", district, String(district)))
	if id == &"boss":
		names.append(LocalizationManager.name_for("DISTRICT_NAME_", &"power_station", "power_station"))
	return ", ".join(names) if not names.is_empty() else "-"

func _loot_key(id: StringName) -> String:
	if id == &"boss" or id == &"tvar":
		return "ENC_LOOT_NONE"
	return "ENC_LOOT_AMMO" if id == &"sharpshooter" else "ENC_LOOT_COMMON"

## P1: detail panel for one already-unlocked entry, built in place (not a
## new scene) as a full-rect overlay on top of the grid. Real portrait if
## portraits_v2 delivered one for this monster, else the existing thumb
## already used on the card; real stats from MonsterData/EnemyRosterData,
## no invented fields.
func _open_detail(id: StringName) -> void:
	if _detail != null:
		_detail.queue_free()
	var data := Encyclopedia.get_data(id)
	if data == null:
		return
	var d := Control.new()
	d.set_anchors_preset(Control.PRESET_FULL_RECT)
	d.focus_mode = Control.FOCUS_ALL
	d.mouse_filter = Control.MOUSE_FILTER_STOP
	d.gui_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed("ui_cancel"):
			_close_detail()
			d.accept_event())
	add_child(d)
	_detail = d
	_detail_id = id

	var dim := ColorRect.new()
	dim.color = Color(ThemeProvider.COLOR_BG_DARK, 0.92)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	d.add_child(dim)

	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.anchor_top = 0.05
	card.anchor_bottom = 0.95
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH  # centre anchor + grow both = centred
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	card.custom_minimum_size.x = 560
	var page := StyleBoxFlat.new()
	page.bg_color = ThemeProvider.COLOR_BG_PANEL
	page.border_color = ThemeProvider.COLOR_SODIUM
	page.border_width_left = 3
	page.set_content_margin_all(24)
	card.add_theme_stylebox_override("panel", page)
	d.add_child(card)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	card.add_child(content)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The creature stands beside its facts: over them it pushed even the name off a small phone.
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 16)
	content.add_child(row)
	row.add_child(scroll)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vb)

	var full_path := _ART % String(id)
	var art := TextureRect.new()
	art.custom_minimum_size = Vector2(150, 0)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if ResourceLoader.exists(full_path):
		art.texture = load(full_path)
	else:
		art.texture = data.portrait
	row.add_child(art)
	row.move_child(art, 0)

	var nm := Label.new()
	nm.text = LocalizationManager.name_for("MONSTER_", data.id, data.display_name)
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.add_theme_font_size_override("font_size", ThemeProvider.FONT_SIZE_TITLE)
	nm.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	vb.add_child(nm)
	CraftThemeBridge.add_rule(vb)

	var ds := Label.new()
	ds.text = LocalizationManager.name_for("MONSTER_DESC_", data.id, data.description)
	ds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ds.add_theme_constant_override("line_spacing", 4)
	ds.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	vb.add_child(ds)

	var stats := VBoxContainer.new()
	vb.add_child(stats)
	_stat_row(stats, "ENC_STAT_HP", str(int(data.max_hp)))
	_stat_row(stats, "ENC_STAT_DAMAGE", str(int(data.melee_damage)))
	_stat_row(stats, "ENC_STAT_SPEED", "%.1f / %.1f" % [data.move_speed, data.chase_speed])
	var weak_spot: String = String(_ROSTER.get_entry_for_ai(id).get("weak_spot", ""))
	if _WEAKSPOT_KEY.has(weak_spot):
		_stat_row(stats, "ENC_STAT_WEAKNESS", LocalizationManager.t(_WEAKSPOT_KEY[weak_spot]))
	_stat_row(stats, "ENC_STAT_DANGER", LocalizationManager.t(DANGER_KEYS[danger_level(data)]))
	_stat_row(stats, "ENC_STAT_HABITAT", _habitat_text(id))
	_stat_row(stats, "ENC_STAT_LOOT", LocalizationManager.t(_loot_key(id)))
	_stat_row(stats, "ENC_STAT_STATUS", LocalizationManager.t("ENC_DISCOVERED"))
	var note := Label.new()
	note.text = LocalizationManager.t("ENC_STAT_NOTE")
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	vb.add_child(note)

	var close := Button.new()
	close.text = LocalizationManager.t("ui_close")
	CraftThemeBridge.prepare_action(close)
	close.pressed.connect(_close_detail)
	content.add_child(close)
	d.grab_focus()

func _stat_row(parent: Node, label_key: String, value: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var lk := Label.new()
	lk.text = LocalizationManager.t(label_key)
	lk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lk.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	row.add_child(lk)
	var lv := Label.new()
	lv.text = value
	lv.add_theme_font_override("font", ThemeProvider.mono_font())
	lv.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lv.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	row.add_child(lv)

func _close_detail() -> void:
	if _detail != null:
		_detail.queue_free()
		_detail = null
		if _cards.has(_detail_id):
			_cards[_detail_id].grab_focus()
		_detail_id = &""
