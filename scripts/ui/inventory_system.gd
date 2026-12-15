extends CanvasLayer

signal inventory_toggled(is_open: bool)
signal item_used(item_id: String)

@onready var inventory_panel: Panel = $InventoryPanel
@onready var item_grid: GridContainer = $InventoryPanel/VBoxContainer/ItemGrid
@onready var weight_bar: ProgressBar = $InventoryPanel/VBoxContainer/WeightBar
@onready var weight_label: Label = $InventoryPanel/VBoxContainer/WeightLabel
@onready var close_button: Button = $InventoryPanel/VBoxContainer/CloseButton

var inventory_slots: Array[Dictionary] = []

const MAX_SLOTS: int = 20
const MAX_WEIGHT: float = 40.0
var current_weight: float = 0.0
var is_open: bool = false
var _using_item: bool = false
var items_db: Dictionary = {
	"medkit": {"weight": 0.5, "icon": "res://assets/textures/items/medkit.webp", "type": "consumable", "effect": "heal", "value": 25},
	"flashlight": {"weight": 0.8, "icon": "res://assets/textures/items/flashlight.webp", "type": "tool"},
	"can_food": {"weight": 0.4, "icon": "res://assets/textures/items/can_food.webp", "type": "consumable", "effect": "hunger", "value": 20},
	"key": {"weight": 0.1, "icon": "res://assets/textures/items/key.webp", "type": "key"},
	"water": {"weight": 0.6, "icon": "res://assets/textures/items/water.webp", "type": "consumable", "effect": "thirst", "value": 30},
	"wrench": {"weight": 1.2, "icon": "res://assets/textures/items/wrench.webp", "type": "tool"},
	"backpack": {"weight": 1.0, "icon": "res://assets/textures/items/backpack.webp", "type": "container"},
	"pistol": {"weight": 1.5, "icon": "res://assets/textures/items/pistol.webp", "type": "weapon"},
	"rag_cloth": { "weight": 0.1, "icon": "res://assets/textures/items/rag_cloth.webp", "type": "consumable", "effect": "wipe_lens", "value": 1}
}

func _ready() -> void:
	inventory_panel.visible = false
	inventory_panel.theme = CraftThemeBridge.build()
	close_button.custom_minimum_size = Vector2(96, 48)
	close_button.focus_mode = Control.FOCUS_ALL
	item_grid.add_theme_constant_override("h_separation", 8)
	item_grid.add_theme_constant_override("v_separation", 8)
	_init_slots()
	_wire()

func _enter_tree() -> void:
	if is_instance_valid(close_button):
		_wire()

func _wire() -> void:
	close_button.pressed.connect(_on_close_pressed)
	LocalizationManager.language_changed.connect(_on_locale_changed)
	InventoryManager.restored.connect(_reset_pack)

func _exit_tree() -> void:
	if LocalizationManager.language_changed.is_connected(_on_locale_changed):
		LocalizationManager.language_changed.disconnect(_on_locale_changed)
	if InventoryManager.restored.is_connected(_reset_pack):
		InventoryManager.restored.disconnect(_reset_pack)
	if is_instance_valid(close_button) and close_button.pressed.is_connected(_on_close_pressed):
		close_button.pressed.disconnect(_on_close_pressed)
	if is_open and GameManager.is_playing() and is_inside_tree():
		get_tree().paused = false
	is_open = false
	if is_instance_valid(inventory_panel):
		inventory_panel.hide()

func _reset_pack() -> void:
	for i in inventory_slots.size():
		inventory_slots[i] = {"item_id": null, "quantity": 0}
	current_weight = 0.0
	if is_open:
		_toggle_inventory()
	else:
		_update_ui()

func _notification(what: int) -> void:
	if what == Control.NOTIFICATION_TRANSLATION_CHANGED and is_instance_valid(weight_label):
		_update_ui()

func _on_locale_changed(_lang: String) -> void:
	if is_instance_valid(weight_label):
		_update_ui()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("inventory"):
		_toggle_inventory()

func _init_slots() -> void:
	for i in range(MAX_SLOTS):
		inventory_slots.append({"item_id": null, "quantity": 0})
		var slot_btn := Button.new()
		slot_btn.focus_mode = Control.FOCUS_ALL
		slot_btn.custom_minimum_size = Vector2(64, 64)
		slot_btn.name = "Slot" + str(i)
		slot_btn.pressed.connect(_on_slot_pressed.bind(i))
		item_grid.add_child(slot_btn)
	_update_ui()

func _toggle_inventory() -> void:
	if not is_open and (not GameManager.is_playing() or get_tree().paused or UIManager.is_hud_blocked()):
		return
	is_open = not is_open
	inventory_panel.visible = is_open
	if GameManager.is_playing():
		get_tree().paused = is_open
	if is_open:
		close_button.grab_focus()
	InputService.refresh_mouse_mode()
	inventory_toggled.emit(is_open)
	_update_ui()

func _on_close_pressed() -> void:
	if is_open:
		_toggle_inventory()

func _on_slot_pressed(slot_index: int) -> void:
	if not is_open or slot_index < 0 or slot_index >= inventory_slots.size():
		return
	var slot: Dictionary = inventory_slots[slot_index]
	if slot.item_id:
		_use_item(slot.item_id, slot_index)

func _use_item(item_id: String, slot_index: int) -> void:
	if _using_item or slot_index < 0 or slot_index >= inventory_slots.size():
		return
	var slot: Dictionary = inventory_slots[slot_index]
	if slot.item_id != item_id or slot.quantity <= 0 or not items_db.has(item_id):
		return
	_using_item = true
	var applied := _apply_effect(items_db[item_id])
	_using_item = false
	if not applied or not is_same(slot, inventory_slots[slot_index]):
		return
	slot.quantity -= 1
	if slot.quantity == 0:
		slot.item_id = null
	_recalculate_weight()
	_update_ui()
	item_used.emit(item_id)

func _apply_effect(item: Dictionary) -> bool:
	if item.type != "consumable":
		return false
	if item.effect == "wipe_lens":
		var wiper := get_tree().root.find_child("RainLensWipeDirector", true, false)
		return wiper != null and bool(wiper.call("try_wipe_lens", true))
	var player := GameManager.player
	if item.effect != "heal" or not is_instance_valid(player):
		return false
	var target := player if player.has_method("heal") else player.get_node_or_null("HealthComponent")
	if target == null or not target.has_method("heal"):
		return false
	if "hp" in target and "stats" in target and target.stats != null and target.hp >= target.stats.max_hp:
		return false
	target.heal(item.value)
	return true

func add_item(item_id: String, quantity: int = 1) -> bool:
	if not items_db.has(item_id) or quantity <= 0:
		return false
	var weight := float(items_db[item_id].weight)
	if not is_finite(weight) or weight <= 0 or current_weight + weight * quantity > MAX_WEIGHT + 0.0001:
		return false
	for i in range(inventory_slots.size()):
		if inventory_slots[i].item_id == item_id and inventory_slots[i].quantity > 0:
			inventory_slots[i].quantity += quantity
			_recalculate_weight()
			_update_ui()
			return true
	for i in range(inventory_slots.size()):
		if not inventory_slots[i].item_id:
			inventory_slots[i] = {"item_id": item_id, "quantity": quantity}
			_recalculate_weight()
			_update_ui()
			return true
	return false

func _recalculate_weight() -> void:
	current_weight = 0.0
	for slot in inventory_slots:
		if slot.item_id and items_db.has(slot.item_id):
			current_weight += items_db[slot.item_id].weight * slot.quantity

func _update_ui() -> void:
	var title := inventory_panel.get_node("VBoxContainer/Title") as Label
	title.text = LocalizationManager.t("inventory")
	close_button.text = LocalizationManager.t("ui_close")
	for i in inventory_slots.size():
		var slot_btn := item_grid.get_node("Slot" + str(i)) as Button
		var slot: Dictionary = inventory_slots[i]
		slot_btn.icon = null
		slot_btn.text = ""
		slot_btn.disabled = slot.item_id == null
		if slot.item_id != null and items_db.has(slot.item_id):
			var item: Dictionary = items_db[slot.item_id]
			if ResourceLoader.exists(item.icon):
				slot_btn.icon = load(item.icon) as Texture2D
				slot_btn.expand_icon = true
			if slot.quantity > 1:
				slot_btn.text = str(slot.quantity)
	weight_bar.value = (current_weight / MAX_WEIGHT) * 100.0
	weight_label.text = LocalizationManager.tf("INV_WEIGHT", [current_weight, MAX_WEIGHT])
	if current_weight > MAX_WEIGHT * 0.9:
		weight_bar.modulate = ThemeProvider.COLOR_DANGER  # ember — danger
	elif current_weight > MAX_WEIGHT * 0.7:
		weight_bar.modulate = ThemeProvider.COLOR_AMBER  # brass — warning
	else:
		weight_bar.modulate = ThemeProvider.COLOR_TEXT
