extends Control
## GDD §12.2 INVENTORY / CHARACTER and the V.5 sheet, composed as Plate A of the visual recovery brief on a 1280 x 720 design canvas: the survivor and the five equipment slots on the left, the pack in the
## middle (four columns of 96 px slots at the shown capacity of 12, free slots drawn as empty cells), the selected item's inspector on the right, quick access, the status and the input hints below.
## The firearms stand under the worn gear: pressed there or on the quick bar, a gun fills the same inspector with its figures against the one in the hands.
## Tab opens it (UIManager), Esc or Tab closes it, Delete drops the selected stack. The operations are the ones that were there (use, equip, drop, sort, the rarity filter, the quick bar by drag);
## the kit of inv_kit.gd draws their states.

const _InputRemap := preload("res://scripts/systems/input_remap.gd")

const KIT := preload("res://scripts/ui/inv_kit.gd")
const QUICK_SLOTS := preload("res://scripts/ui/quick_slots.gd")
const QUICK_CELL := preload("res://scripts/ui/quick_slot_cell.gd")
const ITEM_ICONS := preload("res://scripts/ui/item_icons.gd")
const COMPARE := preload("res://scripts/ui/weapon_compare_ui.gd")
const WORKBENCH := preload("res://scripts/crafting/workbench_logic.gd")
const NOISE_BOMB := preload("res://scripts/gameplay/noise_bomb.gd")
const PLAYER := preload("res://scripts/player/player_3d.gd")
const SURVIVOR := "res://assets/textures/screens_v2/survivor_equipment_silhouette.webp"
const CANVAS := Vector2(1280.0, 720.0)
const SLOT := Vector2(96.0, 96.0)
const GAP: int = 8
const COLUMNS: int = 4
const SORT_MODES: Array[String] = ["type", "weight", "rarity"]
const SORT_KEYS: Dictionary = {"type": "INV_SORT_TYPE", "weight": "CHAR_WEIGHT", "rarity": "INV_SORT_RARITY"}
const RARITY_KEYS: Array[String] = ["RARITY_COMMON", "RARITY_UNCOMMON", "RARITY_RARE", "RARITY_EPIC"]
const EQUIP_ORDER: Array = [
	ItemData.EquipSlot.HEAD, ItemData.EquipSlot.BODY, ItemData.EquipSlot.LEGS,
	ItemData.EquipSlot.HOLSTER, ItemData.EquipSlot.BACKPACK,
]
const EQUIP_KEYS: Dictionary = {
	ItemData.EquipSlot.HEAD: "CHAR_HEAD", ItemData.EquipSlot.BODY: "CHAR_BODY", ItemData.EquipSlot.LEGS: "CHAR_LEGS",
	ItemData.EquipSlot.HOLSTER: "CHAR_HOLSTER", ItemData.EquipSlot.BACKPACK: "CHAR_BACKPACK",
}
const WEAPONS: Array[StringName] = [&"pistol", &"rifle", &"shotgun"]
const GUN_TILE := Vector2(98.0, 56.0)
const QUICK_TARGET := Vector2(56.0, 56.0)
const QUICK_ICON: float = 36.0
const QUICK_KEY_POS := Vector2(4.0, 0.0)
const HINT_INK := ThemeProvider.COLOR_TEXT
const USE_GUARD_MS := 280
## A quick slot whose item the player does not have: still a drop target, not a possession.
const UNOWNED_ALPHA := 0.30

var _selected: int = -1
## The gun the inspector describes; empty while it describes the selected stack.
var _gun: StringName = &""
var _filter: int = -1
var _drop_armed: bool = false
var _next_use_ms := 0
var _layout_viewport: Viewport
var _page: ScrollContainer
var _page_content: Control
var _stage: Control
var _section: Control
var _sections: Array[Control] = []
var _frame: Control
var _warning: Control
var _footer_trim: Control
var _pack_surface: Control
var _title: Label
var _load: Label
var _equip_title: Label
var _equip_rows: VBoxContainer
var _guns_title: Label
var _gun_tiles: Array[Button] = []
var _scroll: ScrollContainer
var _grid: GridContainer
var _note: Label
var _preview: TextureRect
var _detail: VBoxContainer
var _actions: VBoxContainer
var _close: Button
var _sort_label: Label
var _quick_title: Label
var _quick_hint: Label
var _vitals: Label
var _signs: HBoxContainer
var _hints: Label
var _sort_buttons: Array[Button] = []
var _filter_buttons: Array[Button] = []
var _quick_targets: Array[Button] = []

var _reopen_pending: bool = false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = CraftThemeBridge.build()
	var dim := ColorRect.new()
	dim.color = ThemeProvider.COLOR_BG_DARK
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page = ScrollContainer.new()
	_page.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_page.follow_focus = true
	add_child(_page)
	_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page_content = Control.new()
	_page_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page.add_child(_page_content)
	_stage = Control.new()
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.size = CANVAS
	_page_content.add_child(_stage)
	_frame = _put(_panel(KIT.box(Color(KIT.BG, 0.96), KIT.EDGE, 1, 2)), Rect2(24, 24, 1232, 672))
	_title = _put(KIT.label("", 28, KIT.TEXT, true), Rect2(60, 52, 360, 40)) as Label
	UnslopThemeStyler.UIWindowFrame.apply(_frame, _title)
	(_frame.material as ShaderMaterial).set_shader_parameter(&"vignette", 0.95)
	(_frame.material as ShaderMaterial).set_shader_parameter(&"panel_color", Color(KIT.RAISED, 0.78))
	_warning = _put(UIManager.make_live_warning(&"inventory", UIManager.close.bind(&"inventory", true)), Rect2(438, 42, 264, 52))
	_load = _put(KIT.label("", 18, KIT.TEXT_DIM), Rect2(720, 58, 376, 30)) as Label
	_load.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_close = _put(_action("", true, "", UIManager.close.bind(&"inventory"), &"ghost"), Rect2(1112, 44, 112, 48)) as Button
	_build_items()
	_build_inspector()
	_build_equipment()
	_build_footer()
	_grid.minimum_size_changed.connect(_fit)
	_wire()

func _enter_tree() -> void:
	if is_instance_valid(_stage):
		_wire()

func _wire() -> void:
	resized.connect(_fit)
	_layout_viewport = get_viewport()
	_layout_viewport.size_changed.connect(_fit)
	visibility_changed.connect(_on_visibility)
	EventBus.ui_screen_opened.connect(_on_opened)
	EventBus.ui_screen_closed.connect(_on_closed)
	EventBus.inventory_changed.connect(_refresh)
	EventBus.settings_changed.connect(_on_settings_changed)
	EventBus.ammo_changed.connect(_on_ammo_changed)
	EventBus.flashlight_state_changed.connect(_on_hands_changed)
	EventBus.player_health_changed.connect(_on_health_changed)
	LocalizationManager.language_changed.connect(_on_language_changed)
	InventoryManager.restored.connect(_reset_selection)
	EventBus.game_started.connect(_on_visibility)
	_fit()
	_on_visibility()

func _exit_tree() -> void:
	if not resized.is_connected(_fit):
		return
	resized.disconnect(_fit)
	if is_instance_valid(_layout_viewport) and _layout_viewport.size_changed.is_connected(_fit):
		_layout_viewport.size_changed.disconnect(_fit)
	_layout_viewport = null
	visibility_changed.disconnect(_on_visibility)
	EventBus.ui_screen_opened.disconnect(_on_opened)
	EventBus.ui_screen_closed.disconnect(_on_closed)
	EventBus.inventory_changed.disconnect(_refresh)
	EventBus.settings_changed.disconnect(_on_settings_changed)
	EventBus.ammo_changed.disconnect(_on_ammo_changed)
	EventBus.flashlight_state_changed.disconnect(_on_hands_changed)
	EventBus.player_health_changed.disconnect(_on_health_changed)
	LocalizationManager.language_changed.disconnect(_on_language_changed)
	InventoryManager.restored.disconnect(_reset_selection)
	EventBus.game_started.disconnect(_on_visibility)
	_reset_selection()

func _reset_selection() -> void:
	_selected = -1
	_gun = &""
	_filter = -1
	_drop_armed = false
	_next_use_ms = 0
	_page.scroll_vertical = 0
	_scroll.scroll_vertical = 0

# UIManager can cancel a fading close without changing visible at all.
func _on_closed(id: String) -> void:
	if id == "inventory":
		_reopen_pending = has_meta(&"fade_out")
		_reset_selection()

func _on_opened(id: String) -> void:
	if id == "inventory" and _reopen_pending:
		_on_visibility()

func _on_visibility() -> void:
	_reopen_pending = false
	if not is_inside_tree():
		return
	_reset_selection()
	if is_visible_in_tree() and not has_meta(&"fade_out"):
		var weapons := _weapon_manager()
		if weapons != null and not weapons.weapon_switched.is_connected(_on_hands_changed):
			weapons.weapon_switched.connect(_on_hands_changed)
		_refresh()
		_focus_selected()

func _on_settings_changed(key: String, _value: Variant) -> void:
	if key == QUICK_SLOTS.KEY and is_visible_in_tree():
		_refresh_quick_strip()

## Update only the readout. A full refresh would disarm the pending drop
## and rebuild the focused control under the player's finger.
func _on_health_changed(_health: float) -> void:
	if is_visible_in_tree() and not has_meta(&"fade_out"):
		_refresh_status()

func _on_ammo_changed(_current: int, _reserve: int) -> void:
	_on_hands_changed()

func _on_hands_changed(_change: Variant = null) -> void:
	if is_visible_in_tree():
		_refresh_quick_strip()
		_refresh_status()
		_refresh_guns()
		if _carried(_gun) != null:
			var focus := get_viewport().gui_get_focus_owner()
			var acting := focus != null and _actions.is_ancestor_of(focus)
			_refresh_detail()
			if acting:
				_focus_selected()

func _on_language_changed(_language: String) -> void:
	_refresh()

# Tab normally advances focus before UIManager's unhandled-input pass.
# Honour the inventory binding first, but only for the foreground pack.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.is_action_pressed(&"inventory_toggle"):
		return
	if GameManager.is_playing() and UIManager._topmost_closable() == &"inventory":
		get_viewport().set_input_as_handled()
		UIManager.close(&"inventory")

func _unhandled_key_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_DELETE:
		_on_drop()
		get_viewport().set_input_as_handled()

## The full plate stays as authored. When that would shrink its actions,
## wrap its cards in device pixels and scroll the complete sheet vertically.
func _fit() -> void:
	if not is_inside_tree():
		return
	var factor := minf(size.x / CANVAS.x, size.y / CANVAS.y)
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(get_viewport())
	var compact := factor < unit - 0.001
	_page.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if compact else ScrollContainer.SCROLL_MODE_DISABLED
	_footer_trim.visible = not compact
	# A swipe beginning on a pack cell has one owner, even after capacity grows.
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if compact else ScrollContainer.SCROLL_MODE_AUTO
	_scroll.mouse_filter = Control.MOUSE_FILTER_PASS if compact else Control.MOUSE_FILTER_STOP
	# Under the sort row on a phone, where the middle of the card is below the fold.
	_note.position.y = 130.0 if compact else (_note.get_meta(&"plate_rect") as Rect2).position.y
	if not compact:
		_grid.columns = COLUMNS
		_grid.size_flags_horizontal = Control.SIZE_FILL
		for card in _sections:
			_widen(card, float(card.get_meta(&"plate_width")))
		_size_pack(304.0)
		_page_content.custom_minimum_size.y = 0.0
		_stage.scale = Vector2.ONE * factor
		_stage.position = (size - CANVAS * factor) * 0.5
		for section in _sections:
			section.position = section.get_meta(&"plate_origin")
		for control: Control in [_frame, _title, _warning, _load, _close]:
			var plate: Rect2 = control.get_meta(&"plate_rect")
			control.position = plate.position
			control.size = plate.size
		return
	var safe := UiScale.insets(size)
	var scroll_width := _page.get_v_scroll_bar().get_combined_minimum_size().x
	var width := (size.x - safe.x - safe.z - scroll_width) / unit
	_stage.scale = Vector2.ONE * unit
	_stage.position = Vector2(safe.x, safe.y)
	_title.position = Vector2(12, 12)
	_title.size.x = width - _close.size.x - 36.0
	_close.position = Vector2(width - _close.size.x - 12.0, 8)
	_warning.position = Vector2(12, 64)
	_load.position = Vector2(_warning.position.x + _warning.size.x + 8.0, 72)
	_load.size.x = width - _load.position.x - 12.0
	# As many cards to a row as fit; the last of each takes the rest of the width.
	var rows: Array[Array] = [[]]
	var used := 12.0
	for card in _sections:
		if card == _footer_trim:
			continue
		var plate := float(card.get_meta(&"plate_width"))
		if used > 12.0 and used + plate > width - 12.0:
			rows.append([])
			used = 12.0
		rows.back().append(card)
		used += plate + 12.0
	var top := 128.0
	for row in rows:
		var left := 12.0
		var height := 0.0
		for card: Control in row:
			var plate := float(card.get_meta(&"plate_width"))
			var wide := maxf(plate, width - 12.0 - left) if card == row.back() else plate
			if _scroll.get_parent() == card:
				# The columns first: the scroll box is never narrower than its cells.
				var span: float = (_scroll.get_meta(&"plate_rect") as Rect2).size.x + wide - plate
				_grid.columns = maxi(COLUMNS, floori((span + GAP) / (SLOT.x + GAP)))
				_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_widen(card, wide)
			if _scroll.get_parent() == card:
				_size_pack(maxf(SLOT.y * 2.0 + GAP, _grid.get_combined_minimum_size().y))
			card.position = Vector2(left, top)
			left += card.size.x + 12.0
			height = maxf(height, card.size.y)
		top += height + 12.0
	_frame.position = Vector2.ZERO
	_frame.size = Vector2(width, top)
	_page_content.custom_minimum_size.y = safe.y + _frame.size.y * unit + safe.w

## The pack card is as tall as its cells; a long pack scrolls inside the desktop card and with the page on a phone.
func _size_pack(cells: float) -> void:
	_scroll.size.y = cells
	_pack_surface.size.y = 424.0 + cells - 304.0
	(_pack_surface.get_parent() as Control).size.y = _pack_surface.size.y


## Stretch a card: what reaches its right edge follows that edge, what stands in the middle stays there.
func _widen(card: Control, width: float) -> void:
	var plate_width: float = card.get_meta(&"plate_width")
	var extra := width - plate_width
	card.size.x = width
	for child: Control in card.get_children():
		var plate: Rect2 = child.get_meta(&"plate_rect")
		var follows := plate.end.x > plate_width * 0.9
		var centred := not follows and absf(plate.get_center().x - plate_width * 0.5) < 2.0
		child.position.x = plate.position.x + (extra * 0.5 if centred else 0.0)
		child.size.x = plate.size.x + (extra if follows else 0.0)


func _start_card(rect: Rect2) -> Control:
	_section = Control.new()
	_section.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_section.set_meta(&"plate_origin", rect.position)
	_section.set_meta(&"plate_width", rect.size.x)
	_section.position = rect.position
	_section.size = rect.size
	_stage.add_child(_section)
	_sections.append(_section)
	return _section

func _put(node: Control, rect: Rect2) -> Control:
	if _section == null:
		_stage.add_child(node)
		node.set_meta(&"plate_rect", rect)
		node.position = rect.position
	else:
		_section.add_child(node)
		node.position = rect.position - _section.position
		node.set_meta(&"plate_rect", Rect2(node.position, rect.size))
	node.size = rect.size
	return node

func _panel(style: StyleBox) -> Panel:
	var panel := Panel.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", style)
	return panel

func _bar(color: Color) -> ColorRect:
	var bar := ColorRect.new()
	bar.color = color
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar

func _draw_schematic(plate: Control) -> void:
	var center := plate.size.x * 0.5
	var ink := ThemeProvider.COLOR_AMBER_DIM
	plate.draw_arc(Vector2(center, 16), 10, 0, TAU, 24, ink, 1.5, true)
	for side: float in [-1.0, 1.0]:
		var edge := PackedVector2Array()
		for point: Vector2 in [Vector2(6, 25), Vector2(19, 31), Vector2(25, 63),
				Vector2(18, 63), Vector2(13, 44), Vector2(11, 103), Vector2(4, 103), Vector2(0, 66)]:
			edge.append(Vector2(center + side * point.x, point.y))
		plate.draw_polyline(edge, ink, 1.5, true)
		for y: float in [32.0, 60.0, 88.0]:
			plate.draw_line(Vector2(center + side * 30, y), Vector2(center + side * 72, y), Color(ink, 0.45))

func _build_equipment() -> void:
	_start_card(Rect2(44, 138, 330, 424))
	_put(_panel(CraftThemeBridge.panel_skin()), Rect2(44, 138, 330, 424))
	_equip_title = _put(KIT.label("", 18, KIT.AMBER, true), Rect2(56, 152, 306, 30)) as Label
	_put(_bar(ThemeProvider.COLOR_BORDER), Rect2(56, 188, 306, 1))
	_put(_panel(CraftThemeBridge.panel_skin(UnslopThemeStyler.Finish.BAY)), Rect2(54, 202, 128, 272))
	var portrait := TextureRect.new()
	portrait.name = &"SurvivorPlate"
	if ResourceLoader.exists(SURVIVOR):
		portrait.texture = load(SURVIVOR) as Texture2D
	if portrait.texture == null:
		portrait.draw.connect(_draw_schematic.bind(portrait))
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_put(portrait, Rect2(56, 208, 124, 260))
	_equip_rows = _put(VBoxContainer.new(), Rect2(190, 202, 174, 272)) as VBoxContainer
	_equip_rows.add_theme_constant_override("separation", GAP)
	_guns_title = _put(KIT.label("", 14, KIT.TEXT_DIM, true), Rect2(56, 477, 306, 18)) as Label
	var rack := _put(HBoxContainer.new(), Rect2(54, 498, 310, 56)) as HBoxContainer
	rack.add_theme_constant_override("separation", GAP)
	for id in WEAPONS:
		var tile := Button.new()
		tile.name = "Gun_%s" % id
		tile.mouse_filter = Control.MOUSE_FILTER_PASS
		tile.custom_minimum_size = GUN_TILE
		InputService.guard_button(tile)
		tile.pressed.connect(_inspect_gun.bind(id))
		var picture := TextureRect.new()
		picture.texture = ITEM_ICONS.texture(id)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(picture)
		picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
		rack.add_child(tile)
		_gun_tiles.append(tile)


func _build_items() -> void:
	_start_card(Rect2(388, 138, 466, 424))
	_pack_surface = _put(_panel(CraftThemeBridge.panel_skin()), Rect2(388, 138, 466, 424))
	var f_scroll := _put(ScrollContainer.new(), Rect2(396, 140, 450, 54)) as ScrollContainer
	f_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	f_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	f_scroll.follow_focus = true
	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", GAP)
	filters.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f_scroll.add_child(filters)
	for i in RARITY_KEYS.size() + 1:
		var tab := _tab(_on_filter.bind(i))
		filters.add_child(tab)
		_filter_buttons.append(tab)
	var s_scroll := _put(ScrollContainer.new(), Rect2(396, 200, 450, 54)) as ScrollContainer
	s_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	s_scroll.follow_focus = true
	var sorts := HBoxContainer.new()
	sorts.add_theme_constant_override("separation", GAP)
	sorts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s_scroll.add_child(sorts)
	_sort_label = KIT.label("", 16, KIT.TEXT_DIM)
	_sort_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sort_label.custom_minimum_size.x = 76.0
	sorts.add_child(_sort_label)
	for i in SORT_MODES.size():
		var tab := _tab(_on_sort.bind(i))
		tab.add_theme_font_size_override("font_size", 16)
		sorts.add_child(tab)
		_sort_buttons.append(tab)
	_scroll = _put(ScrollContainer.new(), Rect2(393, 260, 456, 296)) as ScrollContainer
	_scroll.follow_focus = true
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_grid = GridContainer.new()
	_grid.mouse_filter = Control.MOUSE_FILTER_PASS
	_grid.columns = COLUMNS
	_grid.add_theme_constant_override("h_separation", GAP)
	_grid.add_theme_constant_override("v_separation", GAP)
	_scroll.add_child(_grid)
	_note = _put(KIT.label("", 16, KIT.TEXT_DIM), Rect2(405, 360, 432, 40)) as Label
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _build_inspector() -> void:
	_start_card(Rect2(868, 138, 368, 424))
	_put(_panel(CraftThemeBridge.panel_skin()), Rect2(868, 138, 368, 424))
	_put(_panel(CraftThemeBridge.panel_skin(UnslopThemeStyler.Finish.BAY)), Rect2(884, 154, 336, 128))
	_put(_bar(AntiSlopThemeDirector.COL_SODIUM_DIM), Rect2(884, 287, 336, 1))
	_put(_bar(KIT.EDGE), Rect2(884, 445, 336, 1))
	_preview = TextureRect.new()
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_put(_preview, Rect2(940, 160, 224, 116))
	_detail = _put(VBoxContainer.new(), Rect2(884, 294, 336, 148)) as VBoxContainer
	_detail.add_theme_constant_override("separation", 4)
	# New lines wrap at one letter until they get their width; drop the height that asked for.
	_detail.minimum_size_changed.connect(func() -> void: _detail.size.y = 148.0)
	_actions = _put(VBoxContainer.new(), Rect2(884, 450, 336, 104)) as VBoxContainer
	_actions.add_theme_constant_override("separation", GAP)

func _build_footer() -> void:
	_footer_trim = _start_card(Rect2(44, 584, 1192, 88))
	_put(_panel(CraftThemeBridge.panel_skin()), Rect2(44, 584, 1192, 88))
	for x in [448, 828]:
		_put(_bar(ThemeProvider.COLOR_BORDER), Rect2(x, 596, 1, 64))
	_start_card(Rect2(56, 588, 376, 78))
	_quick_title = _put(KIT.label("", 14, KIT.TEXT_DIM, true), Rect2(56, 588, 240, 20)) as Label
	var strip := _put(HBoxContainer.new(), Rect2(56, 610, 376, 56)) as HBoxContainer
	strip.add_theme_constant_override("separation", GAP)
	for i in QUICK_SLOTS.SLOTS:
		var target: Button = QUICK_CELL.new()
		target.name = "QuickSlot%d" % i
		target.slot = i
		InputService.guard_button(target)
		target.gui_input.connect(_bind_selected.bind(i))
		target.pressed.connect(_inspect_quick.bind(i))
		target.focus_mode = Control.FOCUS_ALL
		target.mouse_filter = Control.MOUSE_FILTER_PASS
		target.custom_minimum_size = QUICK_TARGET
		KIT.style_button(target, &"slot")
		var key := KIT.label(str(i + 1), 14, KIT.AMBER, true)
		key.position = QUICK_KEY_POS
		key.mouse_filter = Control.MOUSE_FILTER_IGNORE
		target.add_child(key)
		var icon_box := Control.new()
		icon_box.name = "IconBox"
		icon_box.position = (QUICK_TARGET - Vector2(QUICK_ICON, QUICK_ICON)) / 2.0
		icon_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		target.add_child(icon_box)
		var count := KIT.label("", 14, KIT.TEXT, true)
		count.name = "Count"
		count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		target.add_child(count)
		count.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
		strip.add_child(target)
		_quick_targets.append(target)
	# Stack both input hints together, leaving the vitals a separate column.
	_start_card(Rect2(466, 590, 344, 76))
	_quick_hint = _put(KIT.label("", 16, HINT_INK), Rect2(466, 590, 344, 40)) as Label
	_hints = _put(KIT.label("", 14, KIT.TEXT_DIM), Rect2(466, 632, 344, 34)) as Label
	_start_card(Rect2(846, 590, 374, 76))
	_signs = _put(HBoxContainer.new(), Rect2(846, 588, 374, 34)) as HBoxContainer
	_signs.name = "Vitals"
	_signs.add_theme_constant_override("separation", 4)
	for vital: String in ["health", "breath", "charge", "ammo"]:  # the still lifes of the status corner, with their numbers
		var picture := TextureRect.new()
		picture.name = vital
		picture.texture = PubgTouchArcLayout.face(StringName("Vital_" + vital))
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		picture.custom_minimum_size = Vector2(32, 32)
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_signs.add_child(picture)
		var number := KIT.label("", 17, KIT.TEXT)
		number.name = vital + "_value"
		number.custom_minimum_size.x = 46.0
		number.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_signs.add_child(number)
	_vitals = _put(KIT.label("", 14, KIT.TEXT), Rect2(846, 626, 374, 40)) as Label
	_vitals.add_theme_constant_override("line_spacing", 2)
	for column: Label in [_quick_hint, _vitals, _hints]:
		column.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		column.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _tab(handler: Callable) -> Button:
	var tab := Button.new()
	tab.focus_mode = Control.FOCUS_ALL
	tab.mouse_filter = Control.MOUSE_FILTER_PASS
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab.custom_minimum_size.y = UISFX.pulse_touch_height()
	tab.autowrap_mode = TextServer.AUTOWRAP_OFF
	tab.add_theme_font_size_override("font_size", 16)
	tab.pressed.connect(handler)
	KIT.style_button(tab, &"tab")
	return tab

func _action(text: String, enabled: bool, reason: String, handler: Callable, kind: StringName = &"action") -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = UISFX.pulse_touch_height()
	button.disabled = not enabled
	button.tooltip_text = "" if enabled else reason
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_filter = Control.MOUSE_FILTER_PASS
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 18)
	InputService.guard_button(button)
	button.pressed.connect(handler)
	if enabled and kind == &"action":
		ThemeProvider.style_control(button, &"primary")
	else:
		KIT.style_button(button, kind)
	return button

func _on_sort(index: int) -> void:
	CraftThemeBridge.follow_tab(_sort_buttons[index])
	_selected = -1
	_gun = &""
	_scroll.scroll_vertical = 0
	InventoryManager.sort_slots(SORT_MODES[index])

func _on_filter(index: int) -> void:
	_filter = index - 1
	_scroll.scroll_vertical = 0
	_selected = -1
	_gun = &""
	_refresh()

func _item_name(data: ItemData) -> String:
	return LocalizationManager.name_for("ITEM_", data.id, data.display_name)

func _shown(index: int) -> bool:
	var slot: Variant = InventoryManager.slots[index] if index >= 0 and index < InventoryManager.slots.size() else null
	var data := ItemDatabase.get_item(slot["item_id"]) if slot != null else null
	return data != null and (_filter < 0 or int(data.rarity) == _filter)

func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _focus_selected() -> void:
	if _gun != &"":
		(_actions.get_child(0) as Button).grab_focus()
		return
	for cell in _grid.get_children():
		if cell is Button and cell.get_meta(&"pack_index", -1) == _selected:
			cell.grab_focus()
			return
	_filter_buttons[_filter + 1].grab_focus()

func _refresh() -> void:
	if not is_visible_in_tree() or has_meta(&"fade_out"):
		return
	var focus := get_viewport().gui_get_focus_owner()
	var restore_focus := focus != null and (_grid.is_ancestor_of(focus) or _actions.is_ancestor_of(focus) or _equip_rows.is_ancestor_of(focus))
	_drop_armed = false
	_title.text = LocalizationManager.t("inventory")
	_close.text = LocalizationManager.t("ui_close")
	_load.text = "%s   %d / %d" % [LocalizationManager.tf("INV_WEIGHT", [InventoryManager.current_weight, InventoryManager.stats.capacity_kg]),
		_used_slots(), InventoryManager.slots.size()]
	_equip_title.text = LocalizationManager.t("INV_EQUIPMENT")
	_quick_title.text = LocalizationManager.t("INV_QUICK_ACCESS")
	# T3: both lines name a control, so neither may hardcode one. On a desktop the
	# inventory key is read live (a rebind shows the new key) and the reset is the right
	# mouse button, named in the player's language; on a phone there is no Tab, Esc, Del
	# or right-click at all, so the lines say the gestures the touch build really has.
	if InputService.is_touch_device() or preload("res://scripts/ui/hud_touch_layout.gd").is_mobile():
		_hints.text = LocalizationManager.t("INV_HINTS_TOUCH")
		_quick_hint.text = LocalizationManager.tf("INV_QUICKSLOT_HINT", [LocalizationManager.t("KEY_DOUBLE_TAP")])
	else:
		_quick_hint.text = LocalizationManager.tf("INV_QUICKSLOT_HINT", [_InputRemap.mouse_text(MOUSE_BUTTON_RIGHT)])
		_hints.text = LocalizationManager.t("INV_HINTS")
	if _used_slots() == 0:
		_quick_hint.text = LocalizationManager.t("INV_FIND_SUPPLIES")
		_hints.text = ""
	_quick_hint.size.y = 76.0 if _hints.text.is_empty() else 40.0
	_sort_label.text = LocalizationManager.t("INV_SORT_LABEL") + " "
	for i in SORT_MODES.size():
		_sort_buttons[i].text = LocalizationManager.t(String(SORT_KEYS[SORT_MODES[i]]))
	_filter_buttons[0].text = LocalizationManager.t("INV_FILTER_ALL")
	for i in RARITY_KEYS.size():
		_filter_buttons[i + 1].text = LocalizationManager.t(RARITY_KEYS[i])
	for i in _filter_buttons.size():
		KIT.style_button(_filter_buttons[i], &"tab", i == _filter + 1)
		KIT.fit(_filter_buttons[i], 83.0, 16, 16)
	CraftThemeBridge.follow_tab(_filter_buttons[_filter + 1])
	for tab in _sort_buttons:
		KIT.fit(tab, 118.0, 16, 16)
	_clear(_grid)
	var first := -1
	var shown := 0
	for index in InventoryManager.slots.size():
		if InventoryManager.slots[index] == null or not _shown(index):
			continue
		var slot: Dictionary = InventoryManager.slots[index]
		_grid.add_child(_cell(index, ItemDatabase.get_item(slot["item_id"]), int(slot["count"])))
		shown += 1
		first = index if first < 0 else first
	if _filter < 0:
		for _free in InventoryManager.slots.size() - _used_slots():
			_grid.add_child(_empty_cell())
	_note.text = LocalizationManager.t("INV_FILTER_EMPTY") if shown == 0 and _filter >= 0 else ""
	if not _shown(_selected):
		_selected = first
	if _carried(_gun) == null:
		_gun = &""
	_mark_selection()
	_refresh_equipment()
	_refresh_guns()
	_refresh_quick_strip()
	_refresh_status()
	if restore_focus:
		_focus_selected()

func _select(index: int) -> void:
	if not is_visible_in_tree() or has_meta(&"fade_out") or not _shown(index):
		return
	if index != _selected:
		_next_use_ms = 0
	_selected = index
	_inspect(&"")

## A gun has no cell in the pack: while one is described nothing there is lit, and Use, Drop and Delete reach no stack.
func _inspect_gun(id: StringName) -> void:
	if is_visible_in_tree() and not has_meta(&"fade_out") and _carried(id) != null:
		_inspect(id)

## A quick target answers with what stands in it: the figures of a gun, or the stack its key would use.
func _inspect_quick(index: int) -> void:
	var id := QUICK_SLOTS.shown_item(StringName(QUICK_SLOTS.read()[index]), _drawn_weapon())
	_inspect_gun(id)
	for i in InventoryManager.slots.size():
		if InventoryManager.slots[i] != null and InventoryManager.slots[i]["item_id"] == id:
			if not _shown(i):
				_on_filter(0)
			_select(i)
			return

func _inspect(gun: StringName) -> void:
	_gun = gun
	_drop_armed = false
	_mark_selection()
	_refresh_guns()
	_reveal_inspector.call_deferred()

## On a phone sheet the inspector is a card of its own, above or below the press: bring its text and buttons into view.
func _reveal_inspector() -> void:
	var view := _page.get_global_rect()
	var card := _actions.get_global_rect().expand(_detail.global_position)  # from the top of the text: its height is still settling
	_page.scroll_vertical += roundi(maxf(minf(0.0, card.position.y - view.position.y), card.end.y - view.end.y))

func _mark_selection() -> void:
	for cell in _grid.get_children():
		if cell is Button:
			var selected: bool = _gun == &"" and cell.get_meta(&"pack_index") == _selected
			KIT.style_button(cell, &"slot", selected)
			if selected:
				cell.add_theme_stylebox_override(&"normal", UnslopThemeStyler.finish_box(
					cell.get_theme_stylebox(&"normal"), UnslopThemeStyler.Finish.SELECTED))
			else:
				var face := cell.get_theme_stylebox(&"normal") as StyleBoxFlat
				face.border_color = cell.get_meta(&"rim")
				face.border_width_bottom = 2
	_refresh_detail()

func _used_slots() -> int:
	var used := 0
	for slot in InventoryManager.slots:
		if slot != null:
			used += 1
	return used

## A free slot of the pack, drawn as an empty cell, so a pack with little in it does not read as a blank panel.
func _empty_cell() -> Panel:
	var cell := _panel(CraftThemeBridge.panel_skin(UnslopThemeStyler.Finish.BAY))
	cell.custom_minimum_size = SLOT
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return cell

func _cell(index: int, data: ItemData, count: int) -> Button:
	var button: Button = QUICK_CELL.new()
	button.item_id = data.id
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_filter = Control.MOUSE_FILTER_PASS
	button.custom_minimum_size = SLOT
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.icon = ITEM_ICONS.texture(data.id)
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	button.tooltip_text = _item_name(data)
	button.set_meta(&"pack_index", index)
	var grade := clampf(float(data.rarity) / maxf(1.0, RARITY_KEYS.size() - 1), 0.0, 1.0)
	button.set_meta(&"rim", KIT.EDGE.lerp(AntiSlopThemeDirector.COL_SODIUM_DIM, grade))
	InputService.guard_button(button)
	if count > 1:
		var quantity := KIT.label("x%d" % count, 18, KIT.TEXT, true)
		quantity.add_theme_stylebox_override("normal", KIT.badge(ThemeProvider.COLOR_BORDER))
		quantity.mouse_filter = Control.MOUSE_FILTER_IGNORE
		quantity.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		quantity.grow_vertical = Control.GROW_DIRECTION_BEGIN
		button.add_child(quantity)
		quantity.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 4)
	button.pressed.connect(_select.bind(index))
	return button

func _line(text: String, font_size: int, color: Color = KIT.TEXT) -> Label:
	var label := KIT.label(text, font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label

func _refresh_detail() -> void:
	_clear(_detail)
	_clear(_actions)
	var weapon := _carried(_gun)
	if weapon != null:
		_describe_gun(weapon)
		return
	var slot: Variant = InventoryManager.slots[_selected] if _selected >= 0 and _selected < InventoryManager.slots.size() else null
	var data := ItemDatabase.get_item(slot["item_id"]) if slot != null else null
	_preview.texture = ITEM_ICONS.texture(data.id) if data != null else null
	if data == null:
		_detail.add_child(_line(LocalizationManager.t("INV_PACK_EMPTY" if _used_slots() == 0 else "INV_SELECT"), 18, KIT.TEXT_DIM))
		return
	var count: int = int(slot["count"])
	var name_label := _line(_item_name(data), 24, KIT.TEXT)
	name_label.add_theme_font_override("font", ThemeProvider.heading_font())
	_detail.add_child(name_label)
	var rarity := KIT.label(LocalizationManager.t(RARITY_KEYS[clampi(int(data.rarity), 0, RARITY_KEYS.size() - 1)]), 14, KIT.AMBER)
	rarity.add_theme_stylebox_override("normal", KIT.badge(KIT.AMBER))
	var facts := HBoxContainer.new()
	CraftThemeBridge.inset_rows(facts)
	facts.add_theme_constant_override("separation", 12)
	facts.add_child(rarity)
	facts.add_child(KIT.label(LocalizationManager.tf("INV_ITEM_WEIGHT", [data.weight * count, count]), 15, ThemeProvider.COLOR_CAPTION_WHITE))
	facts.add_child(KIT.label("%s x%d" % [LocalizationManager.t("UPG_MAXED"), data.max_stack if data.stackable else 1], 14, KIT.TEXT_DIM))
	_detail.add_child(facts)
	var effect := _effect_text(data)
	var craft := _craft_text(String(data.id))
	if effect.is_empty() and craft.is_empty():
		effect = LocalizationManager.t("INV_NO_EFFECT")
	if not effect.is_empty():
		_detail.add_child(_line(effect, 16))
	if not craft.is_empty():
		_detail.add_child(_line(craft, 14, ThemeProvider.COLOR_CAPTION_WHITE))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", GAP)
	_actions.add_child(row)
	row.add_child(_action(LocalizationManager.t("INV_USE"), InventoryManager.supports_use(data), LocalizationManager.t("INV_NOT_USABLE"), _on_use))
	row.add_child(_action(LocalizationManager.t("INV_EQUIP"), data.equip_slot != ItemData.EquipSlot.NONE, LocalizationManager.t("INV_NOT_EQUIPPABLE"), _on_equip))
	var drop := _action(LocalizationManager.t("INV_DROP_CONFIRM" if _drop_armed else "INV_DROP"), true, "", _on_drop, &"danger")
	_actions.add_child(drop)
	for button: Button in [row.get_child(0), row.get_child(1)]:
		KIT.fit(button, 164.0, 16, 13)
	KIT.fit(drop, 336.0, 16, 13)

func _effect_text(data: ItemData) -> String:
	match data.id:
		&"rag_cloth": return LocalizationManager.t("INV_EFFECT_RAG")
		&"repair_kit": return LocalizationManager.t("INV_EFFECT_KIT")
		&"serum": return LocalizationManager.t("INV_EFFECT_SERUM")
		&"makeshift_lamp": return LocalizationManager.t("INV_EFFECT_LAMP")
	match data.effect:
		ItemData.Effect.HEAL:
			return LocalizationManager.tf("INV_EFFECT_HEAL", [int(data.effect_value)])
		ItemData.Effect.RECHARGE:
			# Points of charge: a battery made larger takes them as a smaller share.
			var holder := get_tree().get_first_node_in_group("player") as PLAYER
			var full := maxf(holder.battery_max, 1.0) if holder != null else 100.0
			return LocalizationManager.tf("INV_EFFECT_RECHARGE", [roundi(100.0 * data.effect_value / full)])
		ItemData.Effect.CAPACITY:
			return LocalizationManager.tf("INV_EFFECT_CAPACITY", [int(data.effect_value)])
	match data.id:
		&"noise_bomb":
			return "%s: %s" % [LocalizationManager.t("CHAR_NOISE"), _measure("STATS_METERS", NOISE_BOMB.NOISE_RADIUS)]
		&"firework":
			return "%s: %s" % [LocalizationManager.t("CHAR_NOISE"), _measure("STATS_METERS", PLAYER.TacticalThrow.LURE_M)]
		&"molotov":
			return "%s: %s · %s · %s" % [LocalizationManager.t("WEAPON_COMPARE_DAMAGE"),
				_per_second(PLAYER.TacticalThrow.POOL_HIT / PLAYER.TacticalThrow.POOL_TICK),
				_measure("STATS_METERS", PLAYER.TacticalThrow.POOL_RADIUS), _measure("STATS_SECONDS", PLAYER.TacticalThrow.POOL_SEC)]
		&"lockpick":
			return "%s: %s" % [LocalizationManager.t("WEAPON_COMPARE_RANGE"), _measure("STATS_METERS", PLAYER._LOCK_RANGE)]
	return ""

## The unit keys hold whole numbers; the figures here have a decimal when they need one.
func _measure(unit_key: String, value: float) -> String:
	return LocalizationManager.t(unit_key).replace("%d", COMPARE.fmt(value))

func _per_second(value: float) -> String:
	return COMPARE.fmt(value) + " /" + LocalizationManager.tf("STATS_SECONDS", [0]).replace("0", "")

## What the workbench makes of an item and how many of it that takes; of a blueprint, what it teaches.
func _craft_text(id: String) -> String:
	var made := PackedStringArray()
	for recipe: Dictionary in WORKBENCH.RECIPES:
		var product := LocalizationManager.t(recipe["name_key"])
		if id == "blueprint_%s" % recipe.get("blueprint", ""):
			made.append(product)
		for part: Array in recipe["components"]:
			if part[0] == id:
				made.append("x%d › %s" % [part[1], product])
	return "" if made.is_empty() else "%s: %s" % [LocalizationManager.t("WORKBENCH_TITLE"), ", ".join(made)]

func _gun_name(id: StringName) -> String:
	return LocalizationManager.name_for("ITEM_", id, String(id).capitalize())

## Null for a gun still to be found, and for no gun at all.
func _carried(id: StringName) -> WeaponBase:
	var weapons := _weapon_manager()
	return weapons.get_weapon(id) if weapons != null else null

## The rows of the compare card. The last column is the difference to the gun in the hands, which the heading names.
func _describe_gun(weapon: WeaponBase) -> void:
	var drawn := _drawn_weapon()
	var held := _carried(drawn)
	_preview.texture = ITEM_ICONS.texture(_gun)
	var heading := HBoxContainer.new()
	var name_label := KIT.label(_gun_name(_gun), 22, KIT.TEXT, true)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(name_label)
	if held == weapon:
		heading.add_child(KIT.label(LocalizationManager.tf("WEAPON_READY", [""]).get_slice(":", 0), 14, KIT.AMBER))
	elif held != null:
		heading.add_child(KIT.label(LocalizationManager.tf("WEAPON_READY", [_gun_name(drawn)]), 14, KIT.TEXT_DIM))
	_detail.add_child(heading)
	var table := GridContainer.new()
	CraftThemeBridge.inset_rows(table)
	table.columns = 3
	table.add_theme_constant_override("h_separation", 12)
	table.add_theme_constant_override("v_separation", 1)
	for row: Array in COMPARE.ROWS:
		var value := COMPARE.figure(weapon, row[1])
		var gain := value - COMPARE.figure(held, row[1]) if held != null else 0.0
		var caption := KIT.label(LocalizationManager.t(row[0]), 14, ThemeProvider.COLOR_CAPTION_WHITE)
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		table.add_child(caption)
		table.add_child(_figure(_gun_value(weapon, row[1], value), KIT.TEXT))
		var better: bool = (gain < 0.0) == row[2]
		table.add_child(_figure("" if is_zero_approx(gain) else ("+" if gain > 0.0 else "−") + COMPARE.fmt(absf(gain)),
			COMPARE.GOOD if better else COMPARE.BAD))
	_detail.add_child(table)
	_detail.add_child(KIT.label(LocalizationManager.tf("INV_AMMO", [_weapon_manager().reserve()]), 14, ThemeProvider.COLOR_CAPTION_WHITE))
	var button := _action(LocalizationManager.t("CHAR_HOLSTER" if held == weapon else "INV_EQUIP"), true, "", _on_gun_action,
		&"ghost" if held == weapon else &"action")
	_actions.add_child(button)
	KIT.fit(button, 336.0, 16, 13)

func _gun_value(weapon: WeaponBase, field: String, value: float) -> String:
	match field:
		"damage":
			return COMPARE.fmt(value) + ("" if weapon.pellets < 2 else " (%s × %d)" % [COMPARE.fmt(weapon.damage), weapon.pellets])
		"fire_rate":
			return _per_second(value)
		"range":
			return _measure("STATS_METERS", value)
		"max_ammo":
			return "%d / %d" % [weapon.current_ammo, weapon.max_ammo]
	return _measure("STATS_SECONDS", value)

func _figure(text: String, ink: Color) -> Label:
	var cell := KIT.label(text, 14, ink)
	cell.add_theme_font_override("font", ThemeProvider.mono_font())
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cell.custom_minimum_size.x = 48.0
	return cell

func _on_gun_action() -> void:
	# The second tap of a double would put the gun straight back.
	var now := Time.get_ticks_msec()
	if now < _next_use_ms or _carried(_gun) == null or not _in_front():
		return
	_next_use_ms = now + USE_GUARD_MS
	if _drawn_weapon() == _gun:
		_weapon_manager().holster()
	else:
		_weapon_manager().equip(_gun)

func _in_front() -> bool:
	return is_visible_in_tree() and not has_meta(&"fade_out") and UIManager._topmost_closable() in [&"", &"inventory"]

func _can_act() -> bool:
	return _gun == &"" and _shown(_selected) and _in_front()

func _on_use() -> void:
	# inventory_changed replaces the button and may auto-select a different
	# consumable. Keep the guard on the sheet through that synchronous rebuild.
	var now := Time.get_ticks_msec()
	if now < _next_use_ms or not _can_act():
		return
	_next_use_ms = now + USE_GUARD_MS
	if not InventoryManager.use_item(_selected):
		_next_use_ms = 0
		return
	if is_visible_in_tree() and not has_meta(&"fade_out"):
		_refresh_status()
	EventBus.inventory_notice.emit(LocalizationManager.t("INV_ITEM_USED"))

func _on_equip() -> void:
	if _can_act():
		InventoryManager.equip_item(_selected)

## The first press arms the drop (the button asks for confirmation), the second throws the stack away.
func _on_drop() -> void:
	if not _can_act():
		return
	if not _drop_armed:
		_drop_armed = true
		var confirm := _actions.get_child(1) as Button
		confirm.text = LocalizationManager.t("INV_DROP_CONFIRM")
		KIT.fit(confirm, 336.0, 16, 13)
		confirm.grab_focus()
		return
	_drop_armed = false
	var slot: Dictionary = InventoryManager.slots[_selected]
	InventoryManager.remove(slot.item_id, slot.count, _selected)

func _refresh_equipment() -> void:
	_clear(_equip_rows)
	for equip_slot in EQUIP_ORDER:
		var worn := InventoryManager.get_equipped(equip_slot)
		var shown := LocalizationManager.t("INV_EMPTY")
		if not worn.is_empty():
			var worn_data := ItemDatabase.get_item(worn["item_id"])
			shown = _item_name(worn_data) if worn_data != null else String(worn["item_id"])
		var row := _action("%s   %s" % [LocalizationManager.t(String(EQUIP_KEYS[equip_slot])), shown], not worn.is_empty(), "",
			InventoryManager.unequip_item.bind(equip_slot), &"row")
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.tooltip_text = row.text
		row.custom_minimum_size = Vector2(174.0, UISFX.pulse_touch_height())
		row.add_theme_font_size_override("font_size", 14)
		_equip_rows.add_child(row)

## The gun in the inspector wears the frame of a selected cell, the one in the hands an amber foot, a gun still to be found is an empty bay.
func _refresh_guns() -> void:
	_guns_title.text = LocalizationManager.t("INV_WEAPONS")
	var drawn := _drawn_weapon()
	for i in WEAPONS.size():
		var id := WEAPONS[i]
		var tile := _gun_tiles[i]
		var owned := _carried(id) != null
		tile.disabled = not owned
		tile.focus_mode = Control.FOCUS_ALL if owned else Control.FOCUS_NONE
		tile.tooltip_text = _gun_name(id) if owned else ""
		(tile.get_child(0) as TextureRect).visible = owned
		KIT.style_button(tile, &"slot", id == _gun)
		if not owned:
			tile.add_theme_stylebox_override("disabled", UnslopThemeStyler.finish_box(KIT.box(KIT.PANEL, KIT.EDGE_DIM), UnslopThemeStyler.Finish.BAY))
		elif id == drawn and id != _gun:
			var face := tile.get_theme_stylebox(&"normal") as StyleBoxFlat
			face.set_border_width_all(0)
			face.border_width_bottom = 3
			face.border_color = KIT.AMBER

## One target per quick-bar key: drop an item on it to bind it, right-click puts the slot back to its default. A press inspects what is there.
## The picture, the count and the lit frame are the bar's own (quick_slots.gd); a slot without its item is dimmed.
func _refresh_quick_strip() -> void:
	var bound: Array = QUICK_SLOTS.read()
	var player := get_tree().get_first_node_in_group("player")
	var held := QUICK_SLOTS.held_item(player)
	for i in _quick_targets.size():
		var target := _quick_targets[i]
		var icon_box := target.get_node("IconBox") as Control
		var id := QUICK_SLOTS.shown_item(StringName(bound[i]), held)
		if icon_box.get_meta(&"bound_id", &"") != id:
			_clear(icon_box)
			ITEM_ICONS.draw_icon(icon_box, id, QUICK_ICON)
			icon_box.set_meta(&"bound_id", id)
		var owned := QUICK_SLOTS.owns(id)
		icon_box.modulate.a = 1.0 if owned else UNOWNED_ALPHA
		var count := target.get_node("Count") as Label
		count.text = QUICK_SLOTS.count_text(id, player) if owned else "-"
		count.add_theme_color_override("font_color", KIT.TEXT if owned else KIT.TEXT_DIM)
		KIT.style_button(target, &"slot", id == held)
		var face := target.get_theme_stylebox(&"normal") as StyleBoxFlat
		if not owned:
			face.border_color = KIT.EDGE_DIM
		if target.get(&"_base") != null:
			target.set(&"_base", face)  # mid-drag the cell puts this frame back itself
		target.tooltip_text = LocalizationManager.t("HUD_FLASHLIGHT") if id == &"flashlight" else LocalizationManager.name_for("ITEM_", id)

## Keyboard alternative to dragging an item over the quick bar.
func _bind_selected(event: InputEvent, index: int) -> void:
	if not event is InputEventKey or not event.is_action_pressed(&"ui_accept") or not _can_act():
		return
	var id := StringName(InventoryManager.slots[_selected].item_id)
	if QUICK_SLOTS.can_bind(id):
		QUICK_SLOTS.bind(index, id)
		accept_event()

## The status summary of the footer: the vitals, the ammunition and the weapons carried (the drawn one marked). The pause shows no vitals, and neither does a pack opened from it.
func _refresh_status() -> void:
	var lines := PackedStringArray()
	var words := PackedStringArray()
	var player := get_tree().get_first_node_in_group("player")
	var alive := player != null and not GameManager.is_paused()
	var values := {"ammo": int(ProgressTracker.ammo)}
	if alive:
		values.merge({"health": int(player.hp), "breath": int(player.stamina), "charge": int(player.battery)})
		words.append(LocalizationManager.tf("INV_VITALS", [int(player.hp), int(player.stamina), int(player.battery)]))
	words.append(LocalizationManager.tf("INV_AMMO", [ProgressTracker.ammo]))
	for vital: String in ["health", "breath", "charge", "ammo"]:
		(_signs.get_node(vital) as Control).visible = values.has(vital)
		var number := _signs.get_node(vital + "_value") as Label
		number.visible = values.has(vital)
		number.text = str(values.get(vital, ""))
	_signs.tooltip_text = "\n".join(words)  # the words for the pointer and for the reader of the screen
	_signs.accessibility_name = _signs.tooltip_text
	var drawn := _drawn_weapon()
	var carried := PackedStringArray()
	for id in WEAPONS:
		if ProgressTracker.has_weapon(String(id)):
			carried.append(("> " if id == drawn else "") + LocalizationManager.name_for("ITEM_", id, String(id)))
	if not carried.is_empty():
		lines.append("%s: %s" % [LocalizationManager.t("INV_WEAPONS"), ", ".join(carried)])
	_vitals.text = "\n".join(lines)

func _weapon_manager() -> WeaponManager:
	var player := get_tree().get_first_node_in_group("player")
	return player.get_node_or_null("WeaponManager") as WeaponManager if player != null else null

func _drawn_weapon() -> StringName:
	var weapons := _weapon_manager()
	return weapons.equipped if weapons != null else &""
