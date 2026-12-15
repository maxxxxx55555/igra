## Shared by the Saves modal and the standalone slot picker. The modal owns its callbacks.
extends PanelContainer
class_name SaveSlotEntry

signal load_requested(slot: int)
signal save_requested(slot: int)
signal delete_requested(slot: int)

const KIT := preload("res://scripts/ui/inv_kit.gd")

var slot_label: Label
var info_label: Label
var load_button: Button
var save_button: Button
var delete_button: Button
var _hardcore: Label
var _stamp: Label
var _slot_index: int = 0

func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var face := KIT.box(KIT.PANEL, ThemeProvider.COLOR_BORDER, 0, 2, 12)
	face.border_width_bottom = 1
	add_theme_stylebox_override("panel", face)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	add_child(body)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	body.add_child(header)
	slot_label = KIT.label("", 16, KIT.AMBER, true)
	header.add_child(slot_label)
	info_label = KIT.label("", 16)
	info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_child(info_label)
	_hardcore = KIT.label("", 14, ThemeProvider.COLOR_DANGER_TEXT)
	_hardcore.add_theme_stylebox_override("normal", KIT.badge(ThemeProvider.COLOR_DANGER_TEXT))
	header.add_child(_hardcore)
	_stamp = KIT.label("", 14, ThemeProvider.COLOR_CAPTION_WHITE)
	_stamp.add_theme_font_override("font", ThemeProvider.mono_font())
	header.add_child(_stamp)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	body.add_child(actions)
	load_button = _action(actions, true)
	save_button = _action(actions, false)
	delete_button = _action(actions, false)
	delete_button.add_theme_color_override("font_color", ThemeProvider.COLOR_DANGER_TEXT)
	load_button.pressed.connect(_on_load)
	save_button.pressed.connect(_on_save)
	delete_button.pressed.connect(_on_delete)

func _action(parent: Control, primary: bool) -> Button:
	var button := Button.new()
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CraftThemeBridge.prepare_action(button, primary)
	parent.add_child(button)
	return button

func setup(slot_index: int) -> void:
	_slot_index = slot_index
	slot_label.text = LocalizationManager.t("SCR_SLOT") + str(slot_index)
	var info := SaveSystem.get_slot_info(slot_index)
	load_button.text = LocalizationManager.t("SCR_ZAGRUZIT")
	delete_button.text = LocalizationManager.t("SCR_UDALIT")
	save_button.text = LocalizationManager.t("SCR_PEREZAPISAT" if info.exists else "SCR_SOHRANIT")
	load_button.visible = info.exists
	delete_button.visible = info.exists
	save_button.theme_type_variation = &"Button" if info.exists else &"PrimaryAction"
	_stamp.visible = info.exists
	_hardcore.hide()
	if not info.exists:
		info_label.text = LocalizationManager.t("SCR_PUSTOY_SLOT")
		return
	var district := str(info.level) if info.level is String else "01"
	info_label.text = LocalizationManager.name_for("DISTRICT_NAME_", StringName(district), district)
	var seconds := int(info.playtime)
	var date := Time.get_datetime_string_from_unix_time(int(info.modified), true).left(16)
	_stamp.text = "%02d:%02d   %s" % [int(seconds / 3600.0), int(seconds % 3600 / 60.0), date]
	# Slot summaries omit the run mode. Only show it for a validated matching snapshot.
	var snapshot := SaveSystem._read_validated(SaveSystem._get_slot_path(slot_index))
	var run: Variant = snapshot.get("run")
	_hardcore.text = LocalizationManager.t("Hardcore Mode")
	_hardcore.visible = int(snapshot.get("slot_id", -1)) == slot_index and run is Dictionary and run.get("hardcore") is bool and run.hardcore

func _on_load() -> void:
	if load_requested.has_connections():
		load_requested.emit(_slot_index)
		return
	SaveSystem.load_slot(_slot_index)
	UIManager.close(&"save_slots")

func _on_save() -> void:
	if save_requested.has_connections():
		save_requested.emit(_slot_index)
		return
	SaveSystem.save_slot(_slot_index)
	setup(_slot_index)  # Refresh
	UIManager.show_notification(tr("Game saved to slot %d") % _slot_index)
	EventBus.game_saved.emit()

func _on_delete() -> void:
	if delete_requested.has_connections():
		delete_requested.emit(_slot_index)
		return
	SaveSystem.delete_slot(_slot_index)
	setup(_slot_index)  # Refresh
	UIManager.show_notification(tr("Slot %d deleted") % _slot_index)
