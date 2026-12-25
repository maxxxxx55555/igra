## Standalone four-slot picker. Screens uses the same rows in its three-slot modal.
extends Control
class_name SaveSlotsUI

@onready var slot_container: GridContainer = $MarginContainer/VBoxContainer/SlotContainer
@onready var back_button: Button = $MarginContainer/VBoxContainer/BackButton

const MAX_SLOTS = 4

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = CraftThemeBridge.build()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := get_node_or_null("Background") as ColorRect
	if bg != null:
		bg.color = UnslopThemeStyler.UIWindowFrame.BACKDROP
	var title := get_node_or_null("MarginContainer/VBoxContainer/Title") as Label
	if title != null:
		title.add_theme_font_override("font", ThemeProvider.heading_font())
		title.add_theme_color_override("font_color", UnslopThemeStyler.AMBER)
		CraftThemeBridge.add_rule(title.get_parent(), 48.0)
		title.get_parent().move_child(title.get_parent().get_child(-1), title.get_index() + 1)
	slot_container.add_theme_constant_override("v_separation", 12)
	slot_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	back_button.custom_minimum_size = Vector2(200.0, 48.0)
	back_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	CraftThemeBridge.prepare_action(back_button)
	LocalizationManager.language_changed.connect(_on_language_changed)
	back_button.pressed.connect(_close)
	_refresh_slots()

func _exit_tree() -> void:
	if LocalizationManager != null and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)

func _on_language_changed(_locale: String) -> void:
	for slot: SaveSlotEntry in slot_container.get_children():
		slot.setup(slot.get_index() + 1)

func _refresh_slots() -> void:
	# Clear old
	for child in slot_container.get_children():
		child.queue_free()

	for i in range(MAX_SLOTS):
		var slot = SaveSlotEntry.new()
		slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
		slot_container.add_child(slot)
		slot.setup(i + 1)

func _close() -> void:
	UIManager.close(&"save_slots")
