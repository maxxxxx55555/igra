extends Control

@export var enable_character_screen: bool = true

const BRASS := ThemeProvider.COLOR_AMBER
const EMBER := ThemeProvider.COLOR_DANGER
const STEEL_TEXT := ThemeProvider.COLOR_TEXT_DIM
const BONE_TEXT := ThemeProvider.COLOR_TEXT
const STAMINA := Color("#5f8a4e")

var _player: Node = null
var _inv: Node = null
var _bar_fills: Array = []
var _bar_values: Array = []
## GDD §V.5 9.5 — реальные 5 слотов экипировки (ItemData.EquipSlot), не 4
## декоративных бокса без логики, что было раньше.
var _equip_slots: Array = []  # [{"box": Control, "icon": Control, "slot": EquipSlot}]
var _quick_slots: Array = []  # [Control] — первые GRID_COUNT слотов инвентаря

const _EQUIP_ORDER := [
	ItemData.EquipSlot.HEAD, ItemData.EquipSlot.BODY, ItemData.EquipSlot.LEGS,
	ItemData.EquipSlot.HOLSTER, ItemData.EquipSlot.BACKPACK,
]
const _EQUIP_KEYS := {
	ItemData.EquipSlot.HEAD: "CHAR_HEAD", ItemData.EquipSlot.BODY: "CHAR_BODY",
	ItemData.EquipSlot.LEGS: "CHAR_LEGS", ItemData.EquipSlot.HOLSTER: "CHAR_HOLSTER",
	ItemData.EquipSlot.BACKPACK: "CHAR_BACKPACK",
}
const _GRID_COUNT := 8

func _ready() -> void:
	if not enable_character_screen: return
	_player = get_tree().get_first_node_in_group("player")
	_inv = get_tree().root.get_node_or_null("InventoryManager")
	_build_ui()
	_update_stats()
	_refresh_equipment()
	if not EventBus.inventory_changed.is_connected(_refresh_equipment):
		EventBus.inventory_changed.connect(_refresh_equipment)


func _build_ui() -> void:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	panel.add_child(column)
	var columns := HFlowContainer.new()
	columns.add_theme_constant_override("h_separation", 24)
	column.add_child(columns)
	var gauges := VBoxContainer.new()
	gauges.custom_minimum_size.x = 208
	gauges.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gauges.add_theme_constant_override("separation", 10)
	columns.add_child(gauges)
	var stats := [
		{"key": "CHAR_HEALTH", "color": EMBER},
		{"key": "CHAR_STAMINA", "color": STAMINA},
		{"key": "CHAR_NOISE", "color": STEEL_TEXT},
		{"key": "CHAR_WEIGHT", "color": BRASS},
	]
	for i in stats.size():
		var s = stats[i]
		var row := HBoxContainer.new()
		gauges.add_child(row)
		var lbl := Label.new()
		lbl.text = s.key
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(lbl)
		var val := Label.new()
		val.name = "StatVal" + str(i)
		val.add_theme_color_override("font_color", BONE_TEXT)
		row.add_child(val)
		_bar_values.append(val)
		var bar := ProgressBar.new()
		bar.custom_minimum_size.y = 8
		bar.show_percentage = false
		var fill := StyleBoxFlat.new()
		fill.bg_color = s.color
		bar.add_theme_stylebox_override("fill", fill)
		gauges.add_child(bar)
		_bar_fills.append(bar)

	var equipment := VBoxContainer.new()
	equipment.custom_minimum_size.x = 176
	equipment.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	equipment.add_theme_constant_override("separation", 8)
	columns.add_child(equipment)
	for eq_slot: int in _EQUIP_ORDER:
		var slot := Button.new()
		slot.text = _EQUIP_KEYS[eq_slot]
		slot.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		CraftThemeBridge.prepare_action(slot)
		equipment.add_child(slot)
		var icon_parent := _slot_icon(slot, 28)
		slot.pressed.connect(func() -> void:
			if _inv and _inv.has_method("unequip_item") and not _inv.get_equipped(eq_slot).is_empty():
				_inv.unequip_item(eq_slot))
		_equip_slots.append({"box": slot, "icon": icon_parent, "slot": eq_slot})

	CraftThemeBridge.add_rule(column)
	var grid_label := Label.new()
	grid_label.text = tr("INV_QUICK_ACCESS")
	grid_label.add_theme_color_override("font_color", BRASS)
	column.add_child(grid_label)
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	column.add_child(grid)
	for i in _GRID_COUNT:
		var slot := Button.new()
		slot.custom_minimum_size = Vector2(56, 56)
		grid.add_child(slot)
		slot.pressed.connect(_on_quick_slot_clicked.bind(i))
		_quick_slots.append({"box": slot, "icon": _slot_icon(slot, 36)})

func _slot_icon(slot: Button, edge: int) -> Control:
	var icon := Control.new()
	icon.name = "Icon"
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.size = Vector2(edge, edge)
	icon.position = Vector2(10, 10)
	slot.add_child(icon)
	return icon

func _process(delta: float) -> void:
	if not enable_character_screen: return
	_update_stats()

func _update_stats() -> void:
	var hp_val := 100.0
	var stam_val := 100.0
	var noise_val := 0.0
	var weight_val := 0.0
	var weight_max := 40.0

	if _player:
		hp_val = _player.hp if _player else 100.0
		stam_val = _player.stamina if _player else 100.0
		noise_val = _player.noise_level if _player else 0.0
		weight_val = _inv.current_weight if _inv else 0.0
		weight_max = _inv.stats.capacity_kg if _inv and _inv.stats else 40.0

	hp_val = clampf(hp_val, 0.0, 100.0)
	stam_val = clampf(stam_val, 0.0, 100.0)

	var ratios := [hp_val / 100.0, stam_val / 100.0, clampf(noise_val / 100.0, 0.0, 1.0), clampf(weight_val / maxf(weight_max, 0.001), 0.0, 1.0)]
	var vals := [str(int(hp_val)) + "/100", str(int(stam_val)) + "/100", str(int(noise_val)) + "%", str(roundf(weight_val * 10.0) / 10.0) + "/" + str(weight_max)]

	for i in 4:
		if i < _bar_fills.size():
			_bar_fills[i].value = 100.0 * ratios[i]
		if i < _bar_values.size():
			_bar_values[i].text = vals[i]

## Перерисовывает 5 слотов экипировки и превью первых _GRID_COUNT слотов
## инвентаря — вызывается при открытии экрана и на inventory_changed.
func _refresh_equipment() -> void:
	if _inv == null:
		return
	var icons := preload("res://scripts/ui/item_icons.gd")
	for e in _equip_slots:
		var icon_parent: Control = e["icon"]
		for c in icon_parent.get_children():
			c.queue_free()
		var eq: Dictionary = _inv.get_equipped(e["slot"])
		if eq.size() > 0:
			icons.draw_icon(icon_parent, eq.get("item_id", &""), 28.0)
	for i in _quick_slots.size():
		var q: Dictionary = _quick_slots[i]
		var icon_parent: Control = q["icon"]
		for c in icon_parent.get_children():
			c.queue_free()
		if i >= _inv.slots.size():
			continue
		var s = _inv.slots[i]
		if s != null:
			icons.draw_icon(icon_parent, s["item_id"], 36.0)

## Клик по слоту быстрого доступа: экипируемые предметы — экипируем,
## расходуемые — используем (сохраняет прежнее поведение use_item).
func _on_quick_slot_clicked(slot_index: int) -> void:
	if _inv == null or slot_index >= _inv.slots.size():
		return
	var s = _inv.slots[slot_index]
	if s == null:
		return
	var data := ItemDatabase.get_item(s["item_id"])
	if data == null:
		return
	if data.equip_slot != ItemData.EquipSlot.NONE:
		_inv.equip_item(slot_index)
	elif data.consumable:
		_inv.use_item(slot_index)
		_show_toast(tr("INV_ITEM_USED"))

func _show_toast(msg: String) -> void:
	var existing := get_node_or_null("Toast")
	if existing:
		existing.queue_free()
	var toast := Label.new()
	toast.name = "Toast"
	toast.text = msg
	toast.size = Vector2(300, 24)
	toast.position = Vector2(size.x * 0.5 - 150, size.y * 0.5 - 50)
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.add_theme_color_override("font_color", EMBER)
	toast.add_theme_font_size_override("font_size", 14)
	toast.modulate = Color(1, 1, 1, 0)
	add_child(toast)
	var tw := create_tween()
	tw.tween_property(toast, "modulate:a", 1.0, 0.15)
	tw.tween_interval(1.2)
	tw.tween_property(toast, "modulate:a", 0.0, 0.3)
	tw.tween_callback(func(): if toast: toast.queue_free())
