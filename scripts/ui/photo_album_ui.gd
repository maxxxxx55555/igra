extends Control
## G26 (GDD §24.2): the photo album, a Codex tab. Three categories (Photos, Creatures, Artifacts), a thumbnail
## for every photo earned (the snapshot taken at that moment, ProgressTracker._snap_thumbnail) and the count
## against everything the game can give.

var embedded: bool = false

const CATEGORIES: Array[String] = ["photos", "creatures", "artifacts", "mine"]
const CATEGORY_KEYS: Dictionary = {
	"photos": "PHOTO_CAT_PHOTOS", "creatures": "PHOTO_CAT_CREATURES", "artifacts": "PHOTO_CAT_ARTIFACTS", "mine": "PHOTO_CAT_MINE",
}
## What the player shot in the photo mode: the newest ones, from the small copies it keeps.
const MINE_DIR := preload("res://scripts/ui/photo_mode.gd").SMALL_DIR
const MINE_SHOWN: int = 24
const CELL := Vector2(128, 72)
const COLUMNS: int = 6

var _category: String = "photos"
var _grid: GridContainer = null
var _counter: Label = null
var _buttons: Array[Button] = []
var _textures: Dictionary = {}

## The category a photo id belongs to: creature_*, secret_* and artifact_* have their own tabs.
static func category_of(id: String) -> String:
	if id.begins_with("creature_"):
		return "creatures"
	if id.begins_with("secret_") or id.begins_with("artifact_"):
		return "artifacts"
	return "photos"

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = CraftThemeBridge.build()
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_counter = Label.new()
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_counter.add_theme_color_override("font_color", ThemeProvider.COLOR_AMBER)
	root.add_child(_counter)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	root.add_child(row)
	for category in CATEGORIES:
		var button := Button.new()
		CraftThemeBridge.prepare_action(button)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_show_category.bind(category))
		row.add_child(button)
		_buttons.append(button)
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = COLUMNS
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(_grid)
	scroll.resized.connect(func() -> void:
		var width := scroll.size.x - scroll.get_v_scroll_bar().get_combined_minimum_size().x
		_grid.columns = clampi(floori((width + 8.0) / (CELL.x + 8.0)), 1, COLUMNS))
	LocalizationManager.language_changed.connect(_on_language_changed)
	EventBus.photo_added.connect(_on_photo_added)
	visibility_changed.connect(func() -> void:
		if visible:
			_refresh())
	_refresh()

func _on_language_changed(_language: String) -> void:
	_refresh()

func _on_photo_added(_total: int) -> void:
	if is_visible_in_tree():
		_refresh()

func _exit_tree() -> void:
	if is_instance_valid(EventBus) and EventBus.photo_added.is_connected(_on_photo_added):
		EventBus.photo_added.disconnect(_on_photo_added)
	if is_instance_valid(LocalizationManager) and LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)

func _show_category(category: String) -> void:
	_category = category
	_refresh()

func _refresh() -> void:
	if not is_instance_valid(_counter) or not is_instance_valid(_grid):
		return
	_counter.text = LocalizationManager.tf("PHOTO_COUNT", [SaveSystem.get_photo_count(), ProgressTracker.photo_total()])
	for i in CATEGORIES.size():
		_buttons[i].text = LocalizationManager.t(String(CATEGORY_KEYS[CATEGORIES[i]]))
		var col: Color = ThemeProvider.COLOR_AMBER if CATEGORIES[i] == _category else ThemeProvider.COLOR_TEXT_DIM
		_buttons[i].add_theme_color_override("font_color", col)
	CraftThemeBridge.follow_tab(_buttons[CATEGORIES.find(_category)])
	for cell in _grid.get_children():
		cell.queue_free()
	if _category == "mine":
		var shots := DirAccess.get_files_at(MINE_DIR) if DirAccess.dir_exists_absolute(MINE_DIR) else PackedStringArray()
		shots.reverse()
		for file in shots.slice(0, MINE_SHOWN):
			_grid.add_child(_cell(MINE_DIR + file))
		return
	for id in SaveSystem.get_photos():
		if category_of(String(id)) == _category:
			_grid.add_child(_cell(String(id)))

func _cell(id: String) -> Control:
	var frame := PanelContainer.new()
	frame.custom_minimum_size = CELL
	var mount := StyleBoxFlat.new()
	mount.bg_color = ThemeProvider.COLOR_BG_PANEL
	mount.border_color = ThemeProvider.COLOR_AMBER_DIM
	mount.set_border_width_all(1)
	mount.set_content_margin_all(6)
	frame.add_theme_stylebox_override("panel", mount)
	var tex := _thumbnail(id)
	if tex == null:
		var blank := ColorRect.new()
		blank.color = ThemeProvider.COLOR_BG_PANEL2
		frame.add_child(blank)
		return frame
	var shot := TextureRect.new()
	shot.texture = tex
	shot.clip_contents = true
	shot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shot.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	frame.add_child(shot)
	return frame

## The snapshot taken when the photo was earned; none exists for photos earned headless or before the album.
func _thumbnail(id: String) -> Texture2D:
	if _textures.has(id):
		return _textures[id]
	var path: String = id if id.begins_with(MINE_DIR) else ProgressTracker.PHOTO_DIR + id + ".png"
	if not FileAccess.file_exists(path):
		return null
	var shot := Image.load_from_file(path)
	if shot == null or shot.is_empty():
		return null
	var tex := ImageTexture.create_from_image(shot)
	_textures[id] = tex
	return tex
