extends Control

@export var enable_workbench: bool = true

const KIT := preload("res://scripts/ui/inv_kit.gd")
const STAMINA := ThemeProvider.COLOR_AMBER_HI

const Logic := preload("res://scripts/crafting/workbench_logic.gd")
const _CRAFT_SFX := preload("res://assets/audio/sfx/interact/workbench_craft_success.ogg")
const _FAIL_SFX := preload("res://assets/audio/sfx/interact/workbench_craft_fail.ogg")
const RECIPES: Array[Dictionary] = Logic.RECIPES
const RECIPE_HEIGHT := 59.0  # Eight rows and seven 6 px gaps in the 516 px rail.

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
var _detail_icon_bay: PanelContainer
var _detail_icon: TextureRect
var _detail_title: Label
var _requires: Label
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
var _kit_panel: Control
var _kit_vbox: VBoxContainer
var _kit_scroll: ScrollContainer
var _kit_heads: Array[Control] = []
var _kit_info: Label
var _kit_btn: Button
## What the keeper's kit shows: [kind, id], kind one of contract, relic, tint, mastery.
var _kit_pick: Array = ["mastery", ""]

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
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	_frame.add_child(body)
	var heading := _row(body)
	var title := _label(heading, "WORKBENCH_TITLE")
	var close := _button(heading, "ui_close", UIManager.close.bind(&"workbench"))
	close.autowrap_mode = TextServer.AUTOWRAP_OFF
	close.custom_minimum_size.x = 144.0
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	var tabs := _row(body)
	ThemeSetup.reserve_focus_gap(tabs)
	var group := ButtonGroup.new()
	for key: String in ["WORKBENCH_CRAFT", "WORKBENCH_SALVAGE", "WORKBENCH_KIT"]:
		var tab := _button(tabs, key, _switch_tab.bind(_tabs.size()))
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.toggle_mode = true
		tab.button_group = group
		_style_choice(tab)
		_tabs.append(tab)
	_build_craft_panel(body)
	_build_salvage_panel(body)
	_build_kit_panel(body)
	_fit()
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
	var compact := available.y <= 440.0
	var margin := 8.0 if compact else 24.0
	_requires.visible = not compact
	_frame.get_child(0).add_theme_constant_override("separation", 8 if compact else 16)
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
		_kit_scroll.scroll_vertical = 0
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
	button.autowrap_mode = TextServer.AUTOWRAP_WORD
	button.custom_minimum_size = Vector2(64, UISFX.pulse_touch_height())
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_filter = Control.MOUSE_FILTER_PASS
	InputService.guard_button(button)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


## The icon of the pack itself; a recipe that unlocks a tool shows its blueprint.
func _icon(parent: Node, item_id: String, side: float) -> void:
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(side, side)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var item := ItemDatabase.get_item(StringName(item_id))
	if item != null:
		icon.texture = item.icon
	parent.add_child(icon)


func _list(parent: Control, panel_name: String) -> VBoxContainer:
	parent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_theme_constant_override("separation", 24)
	var scroll := ItemRail.new()
	scroll.name = panel_name
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	parent.add_child(scroll)
	return CraftThemeBridge.rail_list(scroll)


## The plate of a selection: the text scrolls, its actions stay in view below it.
func _details(parent: Control) -> VBoxContainer:
	var plate := PanelContainer.new()
	plate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(plate)
	plate.add_theme_stylebox_override("panel", CraftThemeBridge.panel_skin(UnslopThemeStyler.Finish.PLATE, 16.0))
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	plate.add_child(outer)
	return outer


func _copy(outer: Control) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	outer.add_child(scroll)
	var gutter := MarginContainer.new()
	gutter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gutter.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gutter.add_theme_constant_override("margin_right", 14)
	scroll.add_child(gutter)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	gutter.add_child(column)
	return column


func _switch_tab(idx: int) -> void:
	if idx < 0 or idx >= _tabs.size():
		return
	_active_tab = idx
	for i in _tabs.size():
		_tabs[i].set_pressed_no_signal(i == idx)
	var vp := get_viewport()
	var foc := vp.gui_get_focus_owner() if vp != null else null
	if foc is Button and _tabs.has(foc) and foc != _tabs[idx]:
		_tabs[idx].grab_focus()
	CraftThemeBridge.follow_tab(_tabs[idx])
	_craft_panel.visible = idx == 0
	_salvage_panel.visible = idx == 1
	_kit_panel.visible = idx == 2
	_refresh_view()


func _refresh_view() -> void:
	if _active_tab == 1:
		_refresh_salvage()
		return
	if _active_tab == 2:
		_refresh_kit()
		return
	var first := _refresh_list()
	if _selected_recipe < 0 or not Logic.is_available(RECIPES[_selected_recipe]):
		_select_recipe(first)
	else:
		_update_detail()


func _style_choice(row: Button) -> void:
	KIT.style_choice(row)
	# Recipe captions are children, so the text-button watcher skips these rows.
	var face := row.get_theme_stylebox(&"normal")
	row.add_theme_stylebox_override(&"normal", UnslopThemeStyler.finish_box(face, UnslopThemeStyler.Finish.CARD))
	row.add_theme_stylebox_override(&"hover", UnslopThemeStyler.finish_box(face, UnslopThemeStyler.Finish.LIFT))
	row.add_theme_stylebox_override(&"focus", UnslopThemeStyler.finish_box(face, UnslopThemeStyler.Finish.FOCUS))
	var selected := UnslopThemeStyler.finish_box(face, UnslopThemeStyler.Finish.SELECTED)
	row.add_theme_stylebox_override(&"pressed", selected)
	row.add_theme_stylebox_override(&"hover_pressed", selected)


func _build_craft_panel(body: VBoxContainer) -> void:
	_craft_panel = _row(body)
	var recipes := _list(_craft_panel, "RecipeScroll")
	recipes.add_theme_constant_override("separation", 6)
	recipes.get_parent().add_theme_constant_override("margin_bottom", 12)
	var group := ButtonGroup.new()
	for i in RECIPES.size():
		var row := _button(recipes, "", _select_recipe.bind(i))
		_style_choice(row)
		row.toggle_mode = true
		row.button_group = group
		var labels := _row(row)
		labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
		labels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		labels.offset_left = 18.0
		labels.offset_right = -20.0
		var result := String(RECIPES[i]["result"])
		_icon(labels, result if not result.is_empty() else "blueprint_" + String(RECIPES[i]["id"]), 40.0)
		var copy := VBoxContainer.new()
		copy.alignment = BoxContainer.ALIGNMENT_CENTER
		copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
		copy.add_theme_constant_override("separation", 1)
		labels.add_child(copy)
		var caption := _label(copy, RECIPES[i]["name_key"])
		caption.autowrap_mode = TextServer.AUTOWRAP_WORD
		_recipe_names.append(caption)
		row.custom_minimum_size.y = RECIPE_HEIGHT
		var status := _label(copy, "")
		status.name = "Status"
		status.autowrap_mode = TextServer.AUTOWRAP_WORD
		status.add_theme_font_size_override("font_size", 14)
		labels.minimum_size_changed.connect(_fit_recipe.bind(row, labels))
		_recipe_status.append(status)
		_batch_limits.append(0)
		_recipe_btns.append(row)
	var plate := _details(_craft_panel)
	var details := _copy(plate)
	var detail_head := _row(details)
	detail_head.add_theme_constant_override("separation", 14)
	_detail_icon_bay = PanelContainer.new()
	_detail_icon_bay.add_theme_stylebox_override(&"panel", CraftThemeBridge.panel_skin(UnslopThemeStyler.Finish.BAY, 6.0))
	_detail_icon_bay.custom_minimum_size = Vector2(46, 46)
	_detail_icon_bay.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_detail_icon_bay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	detail_head.add_child(_detail_icon_bay)
	_detail_icon = TextureRect.new()
	_detail_icon.custom_minimum_size = Vector2(36, 36)
	_detail_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_detail_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_detail_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_icon_bay.add_child(_detail_icon)
	var head_copy := VBoxContainer.new()
	head_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_copy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head_copy.add_theme_constant_override("separation", 2)
	detail_head.add_child(head_copy)
	_detail_title = _label(head_copy, "")
	_detail_title.add_theme_font_override("font", ThemeProvider.heading_font())
	_detail_title.add_theme_font_size_override("font_size", 20)
	_detail_title.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER_HI)
	_detail_title.autowrap_mode = TextServer.AUTOWRAP_WORD
	_requires = _label(head_copy, "CRAFT_REQUIRES")
	_requires.add_theme_font_size_override("font_size", 14)
	_requires.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_DIM)
	CraftThemeBridge.add_rule(details, 42.0)
	_ingredients = VBoxContainer.new()
	_ingredients.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ingredients.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ingredients.add_theme_constant_override("separation", 4)
	# C50-UI-12: Single outer ScrollContainer (_copy(plate)) keeps full-width ingredient rows unclipped with clean scroll cue on 800x360.
	details.add_child(_ingredients)
	CraftThemeBridge.add_rule(plate)
	var controls := _row(plate)
	controls.add_theme_constant_override("separation", 8)
	_less = _button(controls, "−", _change_qty.bind(-1))
	_qty_label = _label(controls, "1")
	_qty_label.custom_minimum_size = Vector2(44.0, UISFX.pulse_touch_height())
	_qty_label.add_theme_stylebox_override(&"normal", CraftThemeBridge.panel_skin(UnslopThemeStyler.Finish.BAY, 4.0))
	_qty_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_qty_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_qty_label.add_theme_font_override("font", ThemeProvider.mono_font())
	_qty_label.add_theme_font_size_override("font_size", 20)
	_qty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_qty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_more = _button(controls, "+", _change_qty.bind(1))
	_create_btn = _button(controls, "WORKBENCH_CREATE_BTN", _do_craft)
	_create_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CraftThemeBridge.prepare_action(_create_btn, true)
	_create_btn.autowrap_mode = TextServer.AUTOWRAP_OFF
	for step: Button in [_less, _more]:
		step.custom_minimum_size.x = UISFX.pulse_touch_height()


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
	var result_id := String(recipe["result"])
	var preview_id := result_id if not result_id.is_empty() else "blueprint_" + String(recipe["id"])
	var preview_item := ItemDatabase.get_item(StringName(preview_id))
	_detail_icon.texture = preview_item.icon if preview_item != null else null
	_detail_icon_bay.visible = _detail_icon.texture != null
	var comps: Array = recipe["components"]
	for idx in comps.size():
		var component: Array = comps[idx]
		var item_id := String(component[0])
		var needed := int(component[1]) * _craft_qty
		var have := InventoryManager.count_of(item_id)
		var row := _row(_ingredients)
		_icon(row, item_id, 32.0 if not _requires.visible else 40.0)
		_label(row, "ITEM_" + item_id.to_upper()).autowrap_mode = TextServer.AUTOWRAP_WORD
		var ratio := _label(row, "%d / %d" % [have, needed])
		ratio.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		ratio.custom_minimum_size.x = 68
		ratio.add_theme_stylebox_override(&"normal", CraftThemeBridge.panel_skin(UnslopThemeStyler.Finish.BAY, 4.0))
		ratio.size_flags_horizontal = Control.SIZE_SHRINK_END
		ratio.add_theme_font_override("font", ThemeProvider.mono_font())
		ratio.add_theme_font_size_override("font_size", 18)
		ratio.add_theme_color_override("font_color", STAMINA if have >= needed else ThemeProvider.COLOR_DANGER_TEXT)
		if idx < comps.size() - 1:
			CraftThemeBridge.add_rule(_ingredients)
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
	if not preload("res://scripts/core/input_service.gd").accept_action(self, &"craft"):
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
		var row_icon := row.get_child(0).get_child(0) as CanvasItem if row.get_child_count() > 0 and row.get_child(0).get_child_count() > 0 else null
		if row_icon != null:
			row_icon.modulate.a = 0.45 if row.disabled else 1.0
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
					missing.append("%s\u00a0%d/%d" % [item, have, need])
			if missing.is_empty():
				status.text = LocalizationManager.t("INV_NO_ROOM")
			else:
				status.text = "    ".join(missing)
				status.self_modulate = ThemeProvider.COLOR_DANGER_TEXT
			if missing.size() == 1:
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
	var plate := _details(_salvage_panel)
	var details := _copy(plate)
	_salvage_info = _label(details, "")
	_salvage_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	_salvage_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_salvage_info.add_theme_font_size_override("font_size", 18)
	_salvage_info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_salvage_btn = _button(plate, "WORKBENCH_SALVAGE", _do_salvage)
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
		_style_choice(row)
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


func _build_kit_panel(body: VBoxContainer) -> void:
	_kit_panel = _row(body)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_kit_panel.add_child(column)
	# On a phone the list is three rows high: a key per section instead of a long pull.
	var jumps := _row(column)
	_kit_vbox = _list(column, "KitScroll")
	_kit_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_kit_panel.add_theme_constant_override("separation", 24)
	column.add_theme_constant_override("separation", 8)
	jumps.add_theme_constant_override("separation", 6)
	_kit_scroll = column.get_node("KitScroll")
	_kit_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for i in _KIT_JUMPS.size():
		var jump := _button(jumps, _KIT_JUMPS[i], _jump_kit.bind(i))
		jump.name = "KitJump%d" % i
		jump.autowrap_mode = TextServer.AUTOWRAP_OFF
		jump.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_choice(jump)
		jump.add_theme_font_size_override("font_size", 14)
	var plate := _details(_kit_panel)
	_kit_info = _label(_copy(plate), "")
	_kit_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	_kit_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_kit_info.add_theme_font_size_override("font_size", 18)
	_kit_btn = _button(plate, "", _use_kit)
	CraftThemeBridge.prepare_action(_kit_btn, true)


const _KIT_JUMPS: Array[String] = ["KIT_JUMP_CONTRACTS", "KIT_JUMP_RELICS", "KIT_JUMP_TINTS", "KIT_JUMP_MASTERY"]


func _jump_kit(section: int) -> void:
	var into := _kit_scroll.get_global_transform().affine_inverse() * _kit_heads[section].global_position
	_kit_scroll.scroll_vertical += int(into.y)


const _CONTRACT_KEYS := {
	"dead_grid": "CONTRACT_DEAD_GRID",
	"night_hunt": "CONTRACT_NIGHT_HUNT",
	"no_mercy": "CONTRACT_NO_MERCY",
}
const _CONTRACT_FX_KEYS := {
	"dead_grid": "CONTRACT_DEAD_GRID_FX",
	"night_hunt": "CONTRACT_NIGHT_HUNT_FX",
	"no_mercy": "CONTRACT_NO_MERCY_FX",
}
const _RELIC_KEYS := {
	"copper_coil": "RELIC_COPPER_COIL",
	"bakelite_fuse": "RELIC_BAKELITE_FUSE",
	"dispatcher_tape": "RELIC_DISPATCHER_TAPE",
	"cloth_tape": "RELIC_CLOTH_TAPE",
	"brass_lighter": "RELIC_BRASS_LIGHTER",
	"felt_insoles": "RELIC_FELT_INSOLES",
	"camera_lens": "RELIC_CAMERA_LENS",
	"hand_dynamo": "RELIC_HAND_DYNAMO",
	"steel_thermos": "RELIC_STEEL_THERMOS",
}
const _RELIC_FX_KEYS := {
	"copper_coil": "RELIC_COPPER_COIL_FX",
	"bakelite_fuse": "RELIC_BAKELITE_FUSE_FX",
	"dispatcher_tape": "RELIC_DISPATCHER_TAPE_FX",
	"cloth_tape": "RELIC_CLOTH_TAPE_FX",
	"brass_lighter": "RELIC_BRASS_LIGHTER_FX",
	"felt_insoles": "RELIC_FELT_INSOLES_FX",
	"camera_lens": "RELIC_CAMERA_LENS_FX",
	"hand_dynamo": "RELIC_HAND_DYNAMO_FX",
	"steel_thermos": "RELIC_STEEL_THERMOS_FX",
}
const _KIT_KEYS := {
	&"line": "KIT_LINE",
	&"hand": "KIT_HAND",
	&"lamp": "KIT_LAMP",
}
const _TINT_KEYS := ["TINT_0", "TINT_1", "TINT_2", "TINT_3"]

## Contracts, relics, lantern glass and mastery: what MetaLoop holds between nights.
func _refresh_kit() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	var had_focus := focus != null and _kit_vbox.is_ancestor_of(focus)
	_clear_rows(_kit_vbox)
	_kit_heads.clear()
	var group := ButtonGroup.new()
	var here := DistrictManager.current_district
	_kit_head("CONTRACT_RISK_TITLE")
	for id: String in MetaLoop.CONTRACTS:
		_kit_row(group, "contract", id, LocalizationManager.t(_CONTRACT_KEYS[id]),
			"CONTRACT_SIGNED" if MetaLoop.contract_of(here) == id else "")
	_kit_head("RELIC_SLOT_TITLE")
	for id: String in MetaLoop.RELICS:
		var status := "RELIC_WORN" if MetaLoop.worn(id) else ("" if MetaLoop.owns(id) else "RELIC_UNKNOWN")
		_kit_row(group, "relic", id, LocalizationManager.t(_RELIC_KEYS[id]), status)
	_kit_head("TINT_TITLE")
	for i in MetaLoop.TINTS.size():
		_kit_row(group, "tint", str(i), LocalizationManager.t(_TINT_KEYS[i]), "RELIC_WORN" if MetaLoop.tint() == i else "")
	_kit_head("DISTRICT_MASTERY_TITLE")
	_kit_row(group, "mastery", "", LocalizationManager.tf("MASTERY_TOTAL", [MetaLoop.total_ranks(), MetaLoop.RANK_XP.size() * DistrictSceneFactory.DISTRICTS.size()]), "")
	_show_kit()
	if had_focus:
		for row in _kit_vbox.get_children():
			if row is Button and row.button_pressed:
				row.grab_focus()


func _kit_head(key: String) -> void:
	var head := _label(_kit_vbox, LocalizationManager.t(key).to_upper())
	_kit_heads.append(head)
	head.add_theme_font_size_override("font_size", 16)
	head.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER_HI)
	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0.0, 2.0)
	rule.color = Color(ThemeProvider.COLOR_AMBER.r, ThemeProvider.COLOR_AMBER.g, ThemeProvider.COLOR_AMBER.b, 0.55)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_kit_vbox.add_child(rule)


func _kit_row(group: ButtonGroup, kind: String, id: String, title: String, status: String) -> void:
	var text := title if status.is_empty() else "%s — %s" % [title, LocalizationManager.t(status)]
	var row := _button(_kit_vbox, text, _pick_kit.bind(kind, id))
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_style_choice(row)
	row.toggle_mode = true
	row.button_group = group
	row.set_pressed_no_signal(_kit_pick == [kind, id])


func _pick_kit(kind: String, id: String) -> void:
	_kit_pick = [kind, id]
	_show_kit()


func _show_kit() -> void:
	var id: String = _kit_pick[1]
	var lines := PackedStringArray()
	_kit_btn.visible = _kit_pick[0] != "mastery"
	match _kit_pick[0]:
		"contract":
			var signed := MetaLoop.contract_of(DistrictManager.current_district) == id
			var open := MetaLoop.can_sign(DistrictManager.current_district)
			lines = [LocalizationManager.t(_CONTRACT_KEYS[id]), LocalizationManager.t(_CONTRACT_FX_KEYS[id]),
				LocalizationManager.t("CONTRACT_RISK_DESC" if open else "CONTRACT_DARK_ONLY")]
			_kit_btn.text = LocalizationManager.t("CONTRACT_TEAR" if signed else "CONTRACT_SIGN")
			_kit_btn.disabled = not open
		"relic":
			var known := MetaLoop.owns(id)
			lines = [LocalizationManager.t(_RELIC_KEYS[id]), LocalizationManager.t(_RELIC_FX_KEYS[id]) if known else LocalizationManager.t("RELIC_HINT"),
				LocalizationManager.t(_KIT_KEYS[StringName(MetaLoop.RELICS[id].kit)])]
			_kit_btn.text = LocalizationManager.t("RELIC_REMOVE" if MetaLoop.worn(id) else "RELIC_WEAR")
			_kit_btn.disabled = not known or (not MetaLoop.worn(id) and MetaLoop.worn_count() >= MetaLoop.SLOTS)
		"tint":
			var need := MetaLoop.TINT_AT[int(id)]
			lines = [LocalizationManager.t(_TINT_KEYS[int(id)]), LocalizationManager.tf("TINT_NEEDS", [need])]
			_kit_btn.text = LocalizationManager.t("TINT_FIT")
			_kit_btn.disabled = MetaLoop.total_ranks() < need or MetaLoop.tint() == int(id)
		_:
			lines = [LocalizationManager.t("MASTERY_RULES"), "%s: +%d%%" % [LocalizationManager.t("SURVIVAL_STREAK_BONUS"), roundi(100.0 * MetaLoop.STREAK_STEP * mini(MetaLoop.streak(), MetaLoop.STREAK_CAP))]]
			for district in DistrictSceneFactory.DISTRICTS:
				lines.append(LocalizationManager.tf("MASTERY_LINE", [LocalizationManager.name_for("DISTRICT_NAME_", district), MetaLoop.rank_of(String(district)), MetaLoop.mastery_xp(String(district))]))
	_kit_info.text = "\n\n".join(lines) if _kit_pick[0] != "mastery" else "\n".join(lines)


func _use_kit() -> void:
	if _active_tab != 2 or not is_visible_in_tree() or has_meta(&"fade_out"):
		return
	var id: String = _kit_pick[1]
	var done := false
	match _kit_pick[0]:
		"contract":
			done = MetaLoop.sign_contract(id)
		"relic":
			done = MetaLoop.wear(id)
		"tint":
			done = MetaLoop.set_tint(int(id))
	AudioManager.play_sfx(_CRAFT_SFX if done else _FAIL_SFX, -6.0, &"UI")
	_refresh_kit()
