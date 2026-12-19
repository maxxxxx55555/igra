extends Control
## Photo album UI — shows collected photos, creatures, artifacts.

@onready var _grid: GridContainer = $Panel/VBox/Scroll/Grid
@onready var _title: Label = $Panel/VBox/Title
@onready var _close_btn: Button = $Panel/VBox/CloseBtn
@onready var _counter: Label = $Panel/VBox/Counter

func _ready() -> void:
	theme = CraftThemeBridge.build()
	UnslopThemeStyler.UIWindowFrame.apply($Panel, _title)
	CraftThemeBridge.reveal_sheet($Panel)
	_apply_localization()
	_close_btn.pressed.connect(_on_close)
	_load_photos()
	LocalizationManager.language_changed.connect(_apply_localization)

func _apply_localization(_lang: Variant = null) -> void:
	_title.text = LocalizationManager.t("stats_photos")
	_close_btn.text = LocalizationManager.t("ui_close")

func _load_photos() -> void:
	if not is_inside_tree() or not is_instance_valid(_grid):
		return
	for c in _grid.get_children():
		c.queue_free()
	await get_tree().process_frame
	if not is_instance_valid(self) or not is_inside_tree() or is_queued_for_deletion():
		return
	if not is_instance_valid(_grid) or not _grid.is_inside_tree() or not is_instance_valid(_counter) or not _counter.is_inside_tree():
		return
	var collected: Array = SaveSystem.get_photos() if SaveSystem else []
	if collected.is_empty():
		_show_fallback_photos()
		return
	for i in range(collected.size()):
		var tex := TextureRect.new()
		tex.custom_minimum_size = Vector2(64, 64)
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_grid.add_child(tex)
	_counter.text = "%d/%d" % [collected.size(), _get_total()]

const FALLBACK_PHOTOS := {
	"abandoned_street": "res://assets/photos/abandoned_street.webp",
	"dark_alley": "res://assets/photos/abandoned_street.webp",
	"old_park": "res://assets/photos/old_park.webp",
	"broken_lamp": "res://assets/photos/broken_lamp.webp",
	"foggy_avenue": "res://assets/photos/foggy_avenue.webp",
	"ruined_school": "res://assets/photos/ruined_school.webp",
	"empty_hospital": "res://assets/photos/empty_hospital.webp",
	"night_substation": "res://assets/photos/night_substation.webp",
	"warehouse_shadow": "res://assets/photos/warehouse_shadow.webp",
	"last_streetlight": "res://assets/photos/last_streetlight.webp",
}

func _show_fallback_photos() -> void:
	for photo_name: String in FALLBACK_PHOTOS:
		var tex_rect := TextureRect.new()
		tex_rect.custom_minimum_size = Vector2(64, 64)
		tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex_rect.texture = load(FALLBACK_PHOTOS[photo_name]) as Texture2D
		_grid.add_child(tex_rect)
	_counter.text = "0/%d" % _get_total()

func take_photo(photo_name: String) -> void:
	if SaveSystem:
		SaveSystem.add_photo(photo_name)
		_load_photos()

func _get_total() -> int:
	return 200

func _on_close() -> void:
	queue_free()
