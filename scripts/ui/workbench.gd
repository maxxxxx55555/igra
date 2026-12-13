extends Control

@export var enable_workbench: bool = true

const STAMINA := UnslopThemeStyler.EMERALD
const EMBER := UnslopThemeStyler.CRIMSON

const Logic := preload("res://scripts/crafting/workbench_logic.gd")
const _CRAFT_SFX := preload("res://assets/audio/sfx/interact/workbench_craft_success.ogg")
const _FAIL_SFX := preload("res://assets/audio/sfx/interact/workbench_craft_fail.ogg")
const RECIPES: Array[Dictionary] = Logic.RECIPES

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

var _active_tab: int = 0
var _selected_recipe: int = -1
var _craft_qty: int = 1
var _recipe_btns: Array[Button] = []
var _tabs: Array[Button] = []
var _ingredients: VBoxContainer
var _detail_title: Label
var _qty_label: Label
var _create_btn: Button
var _craft_panel: Control
var _salvage_panel: Control
var _salvage_vbox: VBoxContainer
var _salvage_info: Label
var _salvage_btn: Button
var _selected_salvage: int = -1

func _ready() -> void:
	if not enable_workbench:
		return
	theme = CraftThemeBridge.build()
	var bg := ColorRect.new()
	bg.color = UnslopThemeStyler.COAL
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame := PanelContainer.new()
	add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var fit := func() -> void:
		var inset := UiScale.insets(get_viewport_rect().size)
		var gutter := maxf(24.0, (size.x - 1160.0) * 0.5)
		frame.offset_left = gutter + inset.x
		frame.offset_top = 24.0 + inset.y
		frame.offset_right = -gutter - inset.z
		frame.offset_bottom = -24.0 - inset.w
	resized.connect(fit)
	fit.call()
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	frame.add_child(body)
	var heading := _row(body)
	var title := _label(heading, "WORKBENCH_TITLE")
	var close := _button(heading, "ui_close", UIManager.close.bind(&"workbench"))
	close.autowrap_mode = TextServer.AUTOWRAP_OFF
	close.custom_minimum_size = Vector2(144, 48)
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	var tabs := _row(body)
	var group := ButtonGroup.new()
	for key: String in ["WORKBENCH_CRAFT", "WORKBENCH_SALVAGE"]:
		var tab := _button(tabs, key, _switch_tab.bind(_tabs.size()))
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.toggle_mode = true
		tab.button_group = group
		_tabs.append(tab)
	_build_craft_panel(body)
	_build_salvage_panel(body)
	UnslopThemeStyler.UIWindowFrame.apply(frame, title)
	_switch_tab(0)
	visibility_changed.connect(_refresh_view)
	LocalizationManager.language_changed.connect(func(_locale: String) -> void: _refresh_view())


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
	button.custom_minimum_size = Vector2(64, 48)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _list(parent: Control, panel_name: String) -> VBoxContainer:
	parent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_theme_constant_override("separation", 24)
	var scroll := ScrollContainer.new()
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
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	plate.add_child(column)
	return column


func _switch_tab(idx: int) -> void:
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
	if _selected_recipe < 0 or not Logic.is_available(RECIPES[_selected_recipe]):
		_select_recipe(0)
	else:
		_update_detail()


func _build_craft_panel(body: VBoxContainer) -> void:
	_craft_panel = _row(body)
	var recipes := _list(_craft_panel, "RecipeScroll")
	var group := ButtonGroup.new()
	for i in RECIPES.size():
		var row := _button(recipes, "", _select_recipe.bind(i))
		row.toggle_mode = true
		row.button_group = group
		var labels := _row(row)
		labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
		labels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		labels.offset_left = 18.0
		labels.offset_right = -20.0
		_label(labels, RECIPES[i]["name_key"]).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.custom_minimum_size.y = 56
		var status := CraftThemeBridge.status_pill(68.0)
		status.name = "Status"
		labels.add_child(status)
		_recipe_btns.append(row)
	var details := _details(_craft_panel)
	_detail_title = _label(details, "")
	_detail_title.add_theme_font_override("font", ThemeProvider.heading_font())
	_detail_title.add_theme_font_size_override("font_size", 24)
	_detail_title.add_theme_color_override("font_color", UnslopThemeStyler.GOLD_HOT)
	_detail_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(details, "CRAFT_REQUIRES").add_theme_color_override("font_color", UnslopThemeStyler.MUTED)
	_ingredients = VBoxContainer.new()
	_ingredients.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ingredients.add_theme_constant_override("separation", 8)
	details.add_child(_ingredients)
	var controls := _row(details)
	_button(controls, "−", _change_qty.bind(-1))
	_qty_label = _label(controls, "1")
	_qty_label.custom_minimum_size.x = 48.0
	_qty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(controls, "+", _change_qty.bind(1))
	_create_btn = _button(controls, "WORKBENCH_CREATE_BTN", _do_craft)
	_create_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CraftThemeBridge.prepare_action(_create_btn, true)


func _select_recipe(idx: int) -> void:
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
		ratio.size_flags_horizontal = Control.SIZE_SHRINK_END
		ratio.add_theme_font_override("font", ThemeProvider.mono_font())
		ratio.add_theme_color_override("font_color", STAMINA if have >= needed else EMBER)
	_create_btn.disabled = not _can_craft_qty(_selected_recipe, _craft_qty)
	_qty_label.text = str(_craft_qty)
	_refresh_list()


func _change_qty(delta: int) -> void:
	if _selected_recipe < 0: return
	var max_qty := 1 if RECIPES[_selected_recipe].has("flag") else 99
	var r := RECIPES[_selected_recipe]
	for comp in r["components"]:
		var item_id = comp[0] as String
		var have := InventoryManager.count_of(item_id) if InventoryManager else 0
		var per = comp[1]
		if per > 0:
			max_qty = mini(max_qty, floori(have / per))
	_craft_qty = clampi(_craft_qty + delta, 1, maxi(1, max_qty))
	_update_detail()

func _can_craft_recipe(idx: int) -> bool:
	return idx >= 0 and idx < RECIPES.size() and Logic.can_craft(RECIPES[idx])

func _can_craft_qty(idx: int, qty: int) -> bool:
	return idx >= 0 and idx < RECIPES.size() and Logic.can_craft(RECIPES[idx], qty)

func _do_craft() -> void:
	if _selected_recipe < 0:
		return
	if not Logic.craft(RECIPES[_selected_recipe], _craft_qty):
		AudioManager.play_sfx(_FAIL_SFX, -8.0, &"UI")
		return
	AudioManager.play_sfx(_CRAFT_SFX, -6.0, &"UI")
	var r := RECIPES[_selected_recipe]
	# q_craft_items only advanced via crafting_manager.gd, which is never
	# autoloaded/instantiated anywhere - the real crafting path (here)
	# never satisfied it, so the quest was permanently uncompletable.
	var qm := get_node_or_null("/root/QuestManager")
	if qm != null and qm.has_method("complete_objective"):
		qm.complete_objective(&"q_craft_items", &"", _craft_qty)
	if EventBus and EventBus.has_signal("inventory_notice"):
		EventBus.inventory_notice.emit(tr("CRAFT_CREATED") + ": " + tr(r["name_key"]) + " x" + str(_craft_qty))
	_update_detail()
	_refresh_list()

func _refresh_list() -> void:
	for i in _recipe_btns.size():
		var row = _recipe_btns[i]
		if not is_instance_valid(row): continue
		row.visible = Logic.is_available(RECIPES[i])
		if not row.visible:
			continue
		var status := row.find_child("Status", true, false) as Label
		if Logic.is_done(RECIPES[i]):
			status.text = tr("QUEST_STATUS_DONE")
			status.self_modulate = ThemeProvider.COLOR_AMBER
		elif _can_craft_recipe(i):
			status.text = tr("WORKBENCH_CRAFTABLE")
			status.self_modulate = STAMINA.lightened(0.42)
		else:
			# Count satisfied ingredient lines for one unit, not loose items.
			var fulfilled := 0
			var parts: Array = RECIPES[i]["components"]
			for part: Array in parts:
				if InventoryManager.count_of(StringName(part[0])) >= int(part[1]):
					fulfilled += 1
			status.text = "%d / %d" % [fulfilled, parts.size()]
			status.self_modulate = ThemeProvider.COLOR_TEXT_DIM.lightened(0.20)

func _build_salvage_panel(body: VBoxContainer) -> void:
	_salvage_panel = _row(body)
	_salvage_vbox = _list(_salvage_panel, "SalvageScroll")
	var details := _details(_salvage_panel)
	_salvage_info = _label(details, "")
	_salvage_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_salvage_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_salvage_info.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_salvage_btn = _button(details, "WORKBENCH_SALVAGE", _do_salvage)
	CraftThemeBridge.prepare_action(_salvage_btn, true)


func _refresh_salvage() -> void:
	_clear_rows(_salvage_vbox)
	_selected_salvage = -1
	_salvage_info.text = LocalizationManager.t("INV_SELECT")
	_salvage_btn.disabled = true
	var group := ButtonGroup.new()
	for idx in InventoryManager.slots.size():
		var slot: Variant = InventoryManager.slots[idx]
		if slot == null:
			continue
		var key := "ITEM_" + String(slot["item_id"]).to_upper()
		var row := _button(_salvage_vbox, "%s × %d" % [tr(key), slot["count"]], _select_salvage.bind(idx))
		row.toggle_mode = true
		row.button_group = group
	if _salvage_vbox.get_child_count() == 0:
		_salvage_info.text = LocalizationManager.t("INV_PACK_EMPTY")


func _select_salvage(idx: int) -> void:
	_selected_salvage = idx
	var sidx := 0
	for slot in InventoryManager.slots:
		if slot == null: sidx += 1; continue
		if sidx == idx:
			var key := "ITEM_" + String(slot["item_id"]).to_upper()
			var parts := []
			for r in RECIPES:
				if r["result"] == String(slot["item_id"]):
					for comp in r["components"]:
						var ckey = "ITEM_" + comp[0].to_upper()
						parts.append(tr(ckey) + " x" + str(maxi(1, comp[1] / 2)))
					break
			var extra := ""
			if parts.size() > 0:
				extra = "\n\n" + "\n".join(parts)
			_salvage_info.text = tr(key) + extra
			_salvage_btn.disabled = parts.is_empty()
			return
		sidx += 1
	_salvage_info.text = ""
	_salvage_btn.disabled = true

func _do_salvage() -> void:
	var sidx := 0
	for slot in InventoryManager.slots:
		if slot == null: sidx += 1; continue
		if sidx == _selected_salvage:
			var item_id = slot["item_id"]
			for r in RECIPES:
				if r["result"] == String(item_id):
					if not Logic.salvage(r):
						return
					if EventBus and EventBus.has_signal("inventory_notice"):
						var key := "ITEM_" + String(item_id).to_upper()
						EventBus.inventory_notice.emit(tr("WORKBENCH_SALVAGED") % tr(key))
					_selected_salvage = -1
					_refresh_salvage()
					return
			return
		sidx += 1
