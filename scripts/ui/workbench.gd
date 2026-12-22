extends Control

@export var enable_workbench: bool = true

const KIT := preload("res://scripts/ui/inv_kit.gd")
const STAMINA := ThemeProvider.COLOR_AMBER_HI
const EMBER := ThemeProvider.COLOR_DANGER_TEXT

const Logic := preload("res://scripts/crafting/workbench_logic.gd")
const _CRAFT_SFX := preload("res://assets/audio/sfx/interact/workbench_craft_success.ogg")
const _FAIL_SFX := preload("res://assets/audio/sfx/interact/workbench_craft_fail.ogg")
const RECIPES: Array[Dictionary] = Logic.RECIPES
const RECIPE_HEIGHT := 59.0  # Eight rows and seven 6 px gaps in the 516 px rail.

## P2 (FINAL INTEGRATION wave): craft material icons -> ingredient chips
## only, result icons stay V1 per the brief. icons_v2/craft/ (delivered
## mid-session via REPORT_UNBLOCK_V2.md, grep-locked to the union of
## RECIPES components + recipes.json "needs") covers every RECIPES
## component id except "tool" - falls back to the older generic
## icons_v2/tools_128.png for that one so coverage is still 9/9, not 8/9.
const _INGREDIENT_ICON: Dictionary = {
	"tool": "res://assets/textures/icons_v2/tools_128.png",
	"battery": "res://assets/textures/icons_v2/craft/battery_64.png",
	"fabric": "res://assets/textures/icons_v2/craft/fabric_64.png",
	"alcohol": "res://assets/textures/icons_v2/craft/alcohol_64.png",
	"cable": "res://assets/textures/icons_v2/craft/cable_64.png",
	"fuse": "res://assets/textures/icons_v2/craft/fuse_64.png",
	"gunpowder": "res://assets/textures/icons_v2/craft/gunpowder_64.png",
	"case": "res://assets/textures/icons_v2/craft/case_64.png",
	"metal": "res://assets/textures/icons_v2/craft/metal_64.png",
	"paper": "res://assets/textures/icons_v2/craft/paper_64.png",
	"bottle": "res://assets/textures/icons_v2/craft/bottle_64.png",
}

# Guarded rows ignore a touch's duplicate mouse events. Native rails use
# that mouse stream to scroll; handle the original finger only if it was blocked.
class ItemRail extends ScrollContainer:
	var _finger := -1
	var _origin := Vector2.ZERO
	var _initial := 0
	var _native_mouse := false
	var _dragged := false

	func _ready() -> void:
		InputService.touch_released.connect(_end_touch)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			if event.device == InputEvent.DEVICE_ID_EMULATION and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
				_native_mouse = true
			return
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if event is InputEventScreenTouch:
			if event.pressed and _finger == -1:
				_finger = event.index
				_origin = event.position
				_initial = scroll_vertical
				_native_mouse = false
			elif not event.pressed and event.index == _finger:
				_end_touch()
		elif event is InputEventScreenDrag and event.index == _finger and not _native_mouse:
			var delta: Vector2 = event.position - _origin
			if not _dragged:
				var bar := get_v_scroll_bar()
				if absf(delta.y) < maxf(8.0, scroll_deadzone) or absf(delta.x) > absf(delta.y) or bar.max_value <= bar.page:
					return
				_dragged = true
				propagate_notification(Control.NOTIFICATION_SCROLL_BEGIN)
				scroll_started.emit()
			scroll_vertical = _initial - roundi(delta.y)
			accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_EXIT_TREE or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
			_end_touch()

	func _end_touch() -> void:
		_finger = -1
		if _dragged:
			_dragged = false
			scroll_ended.emit()
			propagate_notification(Control.NOTIFICATION_SCROLL_END)

var _layout_viewport: Viewport
var _frame: PanelContainer
var _selected_item: StringName = &""
var _active_tab: int = 0
var _selected_recipe: int = -1
var _craft_qty: int = 1
var _recipe_btns: Array[Button] = []
var _recipe_names: Array[Label] = []
var _recipe_status: Array[Label] = []
var _batch_limits: Array[int] = []
var _tabs: Array[Button] = []
var _ingredients: VBoxContainer
var _detail_title: Label
var _qty_label: Label
var _less: Button
var _more: Button
var _create_btn: Button
var _craft_panel: Control
var _salvage_panel: Control
var _salvage_vbox: VBoxContainer
var _salvage_info: Label
var _salvage_btn: Button
var _selected_salvage: int = -1

var _reopen_pending: bool = false

func _ready() -> void:
	if not enable_workbench:
		return
	theme = CraftThemeBridge.build()
	var bg := ColorRect.new()
	bg.color = ThemeProvider.COLOR_BG_DARK
	var path := "res://assets/textures/screens/%s" % "workbench_bg.webp"
	if ResourceLoader.exists(path):
		var art := TextureRect.new()
		art.texture = load(path) as Texture2D
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(art)
		art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.color.a = 0.70
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame = PanelContainer.new()
	add_child(_frame)
	_frame.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_fit()
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	_frame.add_child(body)
	var heading := _row(body)
	var title := _label(heading, "WORKBENCH_TITLE")
	var close := _button(heading, "ui_close", UIManager.close.bind(&"workbench"))
	close.autowrap_mode = TextServer.AUTOWRAP_OFF
	close.custom_minimum_size = Vector2(144, 48)
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	var tabs := _row(body)
	ThemeSetup.reserve_focus_gap(tabs)
	var group := ButtonGroup.new()
	for key: String in ["WORKBENCH_CRAFT", "WORKBENCH_SALVAGE"]:
		var tab := _button(tabs, key, _switch_tab.bind(_tabs.size()))
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.toggle_mode = true
		tab.button_group = group
		_tabs.append(tab)
	_build_craft_panel(body)
	_build_salvage_panel(body)
	UnslopThemeStyler.UIWindowFrame.apply(_frame, title)
	# Let the desk show through the frame as well as the outer scrim.
	var metal := _frame.material as ShaderMaterial
	metal.set_shader_parameter(&"panel_color", Color(UnslopThemeStyler.SLATE, 0.18))
	metal.set_shader_parameter(&"vignette", 0.72)
	_switch_tab(0)
	_connect_signals()

func _enter_tree() -> void:
	if is_instance_valid(_frame):
		_connect_signals()

func _connect_signals() -> void:
	resized.connect(_fit)
	_layout_viewport = get_viewport()
	_layout_viewport.size_changed.connect(_fit)
	visibility_changed.connect(_on_visibility)
	EventBus.ui_screen_opened.connect(_on_opened)
	EventBus.ui_screen_closed.connect(_on_closed)
	LocalizationManager.language_changed.connect(_on_language_changed)
	EventBus.inventory_changed.connect(_on_inventory_changed)
	InventoryManager.restored.connect(_reset_view)
	EventBus.game_started.connect(_reset_view)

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
	LocalizationManager.language_changed.disconnect(_on_language_changed)
	EventBus.inventory_changed.disconnect(_on_inventory_changed)
	InventoryManager.restored.disconnect(_reset_view)
	EventBus.game_started.disconnect(_reset_view)
	_reset_selection()

func _fit() -> void:
	var inset := UiScale.insets(get_viewport_rect().size)
	var unit := preload("res://scripts/ui/terminal_layout.gd").sheet_scale(get_viewport())
	var available := (size - Vector2(inset.x + inset.z, inset.y + inset.w)) / unit
	var margin := 8.0 if available.y <= 440.0 else 24.0
	var width := minf(1160.0, available.x - 2.0 * margin)
	_frame.scale = Vector2.ONE * unit
	_frame.size = Vector2(width, available.y - 2.0 * margin)
	_frame.position = Vector2(inset.x, inset.y) + Vector2((available.x - width) * 0.5, margin) * unit

func _reset_selection() -> void:
	_selected_recipe = -1
	_selected_salvage = -1
	_selected_item = &""
	_craft_qty = 1
	_active_tab = 0

func _reset_view() -> void:
	_reset_selection()
	if is_visible_in_tree() and not has_meta(&"fade_out"):
		_switch_tab(0)
		(_craft_panel.get_node("RecipeScroll") as ScrollContainer).scroll_vertical = 0
		_recipe_btns[_selected_recipe].grab_focus()

# UIManager can cancel a fading close without changing visible at all.
func _on_closed(id: String) -> void:
	if id == "workbench":
		_reopen_pending = has_meta(&"fade_out")
		_reset_selection()

func _on_opened(id: String) -> void:
	if id == "workbench" and _reopen_pending:
		_on_visibility()

func _on_visibility() -> void:
	_reopen_pending = false
	if is_inside_tree():
		_reset_view()

func _on_language_changed(_locale: String) -> void:
	_on_inventory_changed()

func _on_inventory_changed() -> void:
	if is_visible_in_tree() and not has_meta(&"fade_out"):
		_refresh_view()

func _row(parent: Node) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	return row


func _label(parent: Node, key: String) -> Label:
	var label := Label.new()
	label.text = key
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _button(parent: Node, key: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = key
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size = Vector2(64, UISFX.pulse_touch_height())
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_filter = Control.MOUSE_FILTER_PASS
	InputService.guard_button(button)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _list(parent: Control, panel_name: String) -> VBoxContainer:
	parent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_theme_constant_override("separation", 24)
	var scroll := ItemRail.new()
	scroll.name = panel_name
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	parent.add_child(scroll)
	return CraftThemeBridge.rail_list(scroll)


func _details(parent: Control) -> VBoxContainer:
	var plate := PanelContainer.new()
	plate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(plate)
	var style := StyleBoxFlat.new()
	style.set_content_margin_all(20.0)
	plate.add_theme_stylebox_override("panel", UnslopThemeStyler.finish_box(style, UnslopThemeStyler.Finish.CARD))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	plate.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 16)
	scroll.add_child(column)
	return column


func _switch_tab(idx: int) -> void:
	if idx < 0 or idx >= _tabs.size():
		return
	_active_tab = idx
	_tabs[idx].set_pressed_no_signal(true)
	CraftThemeBridge.follow_tab(_tabs[idx])
	_craft_panel.visible = idx == 0
	_salvage_panel.visible = idx == 1
	_refresh_view()


func _refresh_view() -> void:
	if _active_tab == 1:
		_refresh_salvage()
		return
	var first := _refresh_list()
	if _selected_recipe < 0 or not Logic.is_available(RECIPES[_selected_recipe]):
		_select_recipe(first)
	else:
		_update_detail()


func _build_craft_panel(body: VBoxContainer) -> void:
	_craft_panel = _row(body)
	var recipes := _list(_craft_panel, "RecipeScroll")
	recipes.add_theme_constant_override("separation", 6)
	recipes.get_parent().add_theme_constant_override("margin_bottom", 12)
	var group := ButtonGroup.new()
	for i in RECIPES.size():
		var row := _button(recipes, "", _select_recipe.bind(i))
		KIT.style_choice(row)
		row.toggle_mode = true
		row.button_group = group
		var labels := _row(row)
		labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
		labels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		labels.offset_left = 18.0
		labels.offset_right = -20.0
		var caption := _label(labels, RECIPES[i]["name_key"])
		caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_recipe_names.append(caption)
		row.custom_minimum_size.y = RECIPE_HEIGHT
		var status := CraftThemeBridge.status_pill(68.0)
		status.name = "Status"
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		labels.minimum_size_changed.connect(_fit_recipe.bind(row, labels))
		labels.add_child(status)
		_recipe_status.append(status)
		_batch_limits.append(0)
		_recipe_btns.append(row)
	var details := _details(_craft_panel)
	_detail_title = _label(details, "")
	_detail_title.add_theme_font_override("font", ThemeProvider.heading_font())
	_detail_title.add_theme_font_size_override("font_size", 24)
	_detail_title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER_HI)
	_detail_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(details, "CRAFT_REQUIRES").add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	_ingredients = VBoxContainer.new()
	_ingredients.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ingredients.add_theme_constant_override("separation", 8)
	details.add_child(_ingredients)
	var controls := _row(details)
	_less = _button(controls, "−", _change_qty.bind(-1))
	_qty_label = _label(controls, "1")
	_qty_label.custom_minimum_size.x = 48.0
	_qty_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_qty_label.add_theme_font_override("font", ThemeProvider.mono_font())
	_qty_label.add_theme_font_size_override("font_size", 20)
	_qty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_more = _button(controls, "+", _change_qty.bind(1))
	_create_btn = _button(controls, "WORKBENCH_CREATE_BTN", _do_craft)
	_create_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CraftThemeBridge.prepare_action(_create_btn, true)


func _select_recipe(idx: int) -> void:
	if idx < 0 or idx >= RECIPES.size() or not Logic.is_available(RECIPES[idx]):
		return
	_selected_recipe = idx
	_craft_qty = 1
	_recipe_btns[idx].set_pressed_no_signal(true)
	_update_detail()


func _clear_rows(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


func _update_detail() -> void:
	_clear_rows(_ingredients)
	var recipe := RECIPES[_selected_recipe]
	var limit := maxi(1, _batch_limits[_selected_recipe])
	_craft_qty = clampi(_craft_qty, 1, limit)
	_less.disabled = _craft_qty <= 1
	_more.disabled = _craft_qty >= limit
	_detail_title.text = recipe["name_key"]
	for component: Array in recipe["components"]:
		var item_id := String(component[0])
		var needed := int(component[1]) * _craft_qty
		var have := InventoryManager.count_of(item_id)
		var row := _row(_ingredients)
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(40, 40)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var path: String = _INGREDIENT_ICON.get(item_id, "")
		if not path.is_empty() and ResourceLoader.exists(path):
			icon.texture = load(path)
		row.add_child(icon)
		_label(row, "ITEM_" + item_id.to_upper()).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var ratio := _label(row, "%d / %d" % [have, needed])
		if have < needed:
			ratio.text += "  (−%d)" % (needed - have)
		ratio.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		ratio.custom_minimum_size.x = 112
		ratio.add_theme_stylebox_override("normal", KIT.badge(STAMINA if have >= needed else EMBER))
		ratio.size_flags_horizontal = Control.SIZE_SHRINK_END
		ratio.add_theme_font_override("font", ThemeProvider.mono_font())
		ratio.add_theme_color_override("font_color", STAMINA if have >= needed else EMBER)
	_create_btn.disabled = not _can_craft_qty(_selected_recipe, _craft_qty)
	_qty_label.text = str(_craft_qty)


func _change_qty(delta: int) -> void:
	if delta == 0 or _selected_recipe < 0 or _active_tab != 0 or not is_visible_in_tree() or has_meta(&"fade_out"):
		return
	var limit := maxi(1, _batch_limits[_selected_recipe])
	var next := clampi(_craft_qty + clampi(delta, -Logic.MAX_QTY, Logic.MAX_QTY), 1, limit)
	# Spending a complete stack can make the next feasible batch several taps away.
	while next > 1 and next < limit and not _can_craft_qty(_selected_recipe, next):
		next += signi(delta)
	if next == _craft_qty:
		return
	_craft_qty = next
	_update_detail()

func _can_craft_qty(idx: int, qty: int) -> bool:
	return idx >= 0 and idx < RECIPES.size() and Logic.can_craft(RECIPES[idx], qty)

func _do_craft() -> void:
	if _selected_recipe < 0 or _active_tab != 0 or not is_visible_in_tree() or has_meta(&"fade_out"):
		return
	# Craft publishes inventory_changed synchronously, which can clamp the spinner.
	var qty := _craft_qty
	var r := RECIPES[_selected_recipe]
	if not Logic.craft(r, qty):
		AudioManager.play_sfx(_FAIL_SFX, -8.0, &"UI")
		_on_inventory_changed()
		return
	AudioManager.play_sfx(_CRAFT_SFX, -6.0, &"UI")
	# q_craft_items only advanced via crafting_manager.gd, which is never
	# autoloaded/instantiated anywhere - the real crafting path (here)
	# never satisfied it, so the quest was permanently uncompletable.
	var qm := get_node_or_null("/root/QuestManager")
	if qm != null and qm.has_method("complete_objective"):
		qm.complete_objective(&"q_craft_items", &"", qty)
	if EventBus and EventBus.has_signal("inventory_notice"):
		EventBus.inventory_notice.emit(tr("CRAFT_CREATED") + ": " + tr(r["name_key"]) + " x" + str(qty))

func _fit_recipe(row: Button, labels: HBoxContainer) -> void:
	row.custom_minimum_size.y = maxf(RECIPE_HEIGHT, labels.get_combined_minimum_size().y + 8.0)

# Only move controls. Bindings, quantity and selection keep the immutable
# recipe table index even during the synchronous exchange notification.
func _refresh_list() -> int:
	var ready_now: Array[int] = []
	var near: Array[int] = []
	var later: Array[int] = []
	var locked: Array[int] = []
	for i in _recipe_btns.size():
		var row := _recipe_btns[i]
		var recipe := RECIPES[i]
		var status := _recipe_status[i]
		row.disabled = not Logic.is_available(recipe)
		# Recompute once per inventory update. The commit always checks the live pack.
		_batch_limits[i] = Logic.max_craftable(recipe)
		_recipe_names[i].add_theme_color_override("font_color", KIT.TEXT_DIM if row.disabled else KIT.TEXT)
		status.self_modulate = ThemeProvider.COLOR_TEXT_DIM
		if row.disabled:
			status.text = LocalizationManager.t("LOCKED")
			locked.append(i)
		elif Logic.is_done(recipe):
			status.text = LocalizationManager.t("QUEST_STATUS_DONE")
			status.self_modulate = ThemeProvider.COLOR_AMBER
			later.append(i)
		elif _batch_limits[i] > 0:
			status.text = LocalizationManager.t("WORKBENCH_CRAFTABLE")
			if _batch_limits[i] > 1:
				status.text += " ×%d" % _batch_limits[i]
			status.self_modulate = STAMINA
			_recipe_names[i].add_theme_color_override("font_color", STAMINA)
			ready_now.append(i)
		else:
			var missing := PackedStringArray()
			for part: Array in recipe.components:
				var have := InventoryManager.count_of(StringName(part[0]))
				var need := int(part[1])
				if have < need:
					var item := LocalizationManager.name_for("ITEM_", StringName(part[0]))
					missing.append("%s  %d / %d  (−%d)" % [item, have, need, need - have])
			# Keep the rail to two lines. The detail card lists every shortage.
			if missing.is_empty():
				status.text = LocalizationManager.t("INV_NO_ROOM")
			elif missing.size() > 2:
				status.text = "%s\n+%d" % [missing[0], missing.size() - 1]
			else:
				status.text = "\n".join(missing)
			if missing.size() == 1:
				status.self_modulate = EMBER
				near.append(i)
			else:
				later.append(i)
	var order := ready_now + near + later + locked
	for pos in order.size():
		var row := _recipe_btns[order[pos]]
		if row.get_index() != pos:
			row.get_parent().move_child(row, pos)
	return order[0]

func _build_salvage_panel(body: VBoxContainer) -> void:
	_salvage_panel = _row(body)
	_salvage_vbox = _list(_salvage_panel, "SalvageScroll")
	var details := _details(_salvage_panel)
	_salvage_info = _label(details, "")
	_salvage_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_salvage_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_salvage_info.add_theme_font_size_override("font_size", 18)
	_salvage_info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_salvage_btn = _button(details, "WORKBENCH_SALVAGE", _do_salvage)
	CraftThemeBridge.prepare_action(_salvage_btn, true)


func _refresh_salvage() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	var had_focus := focus != null and _salvage_vbox.is_ancestor_of(focus)
	_clear_rows(_salvage_vbox)
	_salvage_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_salvage_info.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
	_salvage_info.text = LocalizationManager.t("INV_SELECT")
	_salvage_btn.disabled = true
	var group := ButtonGroup.new()
	var current: Button
	for idx in InventoryManager.slots.size():
		var slot: Variant = InventoryManager.slots[idx]
		if slot == null:
			continue
		var title := LocalizationManager.name_for("ITEM_", slot.item_id)
		var row := _button(_salvage_vbox, "%s × %d" % [title, slot.count], _select_salvage.bind(idx))
		KIT.style_choice(row)
		row.toggle_mode = true
		row.button_group = group
		if idx == _selected_salvage and slot.item_id == _selected_item:
			current = row
			row.set_pressed_no_signal(true)
			_select_salvage(idx)
	if current == null:
		_selected_salvage = -1
		_selected_item = &""
	if _salvage_vbox.get_child_count() == 0:
		_salvage_info.text = LocalizationManager.t("INV_PACK_EMPTY")
		if had_focus:
			_tabs[1].grab_focus()
	elif had_focus:
		var target := current if current != null else _salvage_vbox.get_child(0) as Button
		target.grab_focus()

func _select_salvage(idx: int) -> void:
	if idx < 0 or idx >= InventoryManager.slots.size() or InventoryManager.slots[idx] == null:
		return
	_selected_salvage = idx
	_selected_item = InventoryManager.slots[idx].item_id
	var recipe := Logic.find(String(_selected_item))
	var title := LocalizationManager.name_for("ITEM_", _selected_item)
	_salvage_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_salvage_info.add_theme_color_override("font_color", KIT.TEXT)
	_salvage_info.text = title
	_salvage_btn.disabled = not Logic.can_salvage(recipe, idx)
	if recipe.is_empty() or recipe.has("flag"):
		return
	var parts := PackedStringArray()
	for part in recipe["components"]:
		var label := LocalizationManager.name_for("ITEM_", StringName(part[0]))
		parts.append("%s × %d" % [label, maxi(1, int(part[1]) >> 1)])
	if _salvage_btn.disabled:
		parts.append(LocalizationManager.t("INV_NO_ROOM"))
	_salvage_info.text = title + "\n\n" + "\n".join(parts)

func _do_salvage() -> void:
	if _selected_salvage < 0 or not is_visible_in_tree() or has_meta(&"fade_out"):
		return
	var id := _selected_item
	if not Logic.salvage(Logic.find(String(id)), _selected_salvage):
		AudioManager.play_sfx(_FAIL_SFX, -8.0, &"UI")
		_on_inventory_changed()
		return
	AudioManager.play_sfx(_CRAFT_SFX, -6.0, &"UI")
	EventBus.inventory_notice.emit(LocalizationManager.tf("WORKBENCH_SALVAGED", [LocalizationManager.name_for("ITEM_", id)]))
