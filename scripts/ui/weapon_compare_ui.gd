extends CanvasLayer

## T13: сравнение оружия бок о бок при переключении — лучше=зелёный, хуже=красный.
## GDD §V.5 9.8 "сравнение оружия side-by-side".

const PANEL := ThemeProvider.COLOR_BG_PANEL
const BRASS_DIM := ThemeProvider.COLOR_AMBER_DIM
const BONE_TEXT := ThemeProvider.COLOR_TEXT
const GOOD := UnslopThemeStyler.EMERALD
const BAD := ThemeProvider.COLOR_DANGER_TEXT
const VISIBLE_TIME := 3.0

## Строка: [i18n_key, getter(WeaponBase)->float, lower_is_better]
const _ROWS := [
	["WEAPON_COMPARE_DAMAGE", "damage", false],
	["WEAPON_COMPARE_RATE", "fire_rate", true],
	["WEAPON_COMPARE_RANGE", "range", false],
	["WEAPON_COMPARE_MAG", "max_ammo", false],
	["WEAPON_COMPARE_RELOAD", "reload_time", true],
]

var _panel: PanelContainer = null
var _rows_box: VBoxContainer = null
var _hide_timer: Timer = null
var _prev_weapon: WeaponBase = null
var _from_weapon: WeaponBase = null
var _fade: Tween

func _ready() -> void:
	layer = 15
	_build_ui()
	LocalizationManager.language_changed.connect(_on_language_changed)
	InventoryManager.restored.connect(_reset)
	EventBus.game_started.connect(_reset)
	EventBus.ui_screen_opened.connect(_on_screen_opened)

func _exit_tree() -> void:
	_reset()
	# HUD owns the connection; the player may already have been replaced.
	for connection in get_incoming_connections():
		if connection.callable == on_weapon_switched:
			var source: Signal = connection.signal
			source.disconnect(on_weapon_switched)
	if LocalizationManager.language_changed.is_connected(_on_language_changed):
		LocalizationManager.language_changed.disconnect(_on_language_changed)
	if InventoryManager.restored.is_connected(_reset):
		InventoryManager.restored.disconnect(_reset)
	if EventBus.game_started.is_connected(_reset):
		EventBus.game_started.disconnect(_reset)
	if EventBus.ui_screen_opened.is_connected(_on_screen_opened):
		EventBus.ui_screen_opened.disconnect(_on_screen_opened)
	if is_instance_valid(_hide_timer) and _hide_timer.timeout.is_connected(_hide):
		_hide_timer.timeout.disconnect(_hide)
	if is_instance_valid(_panel) and _panel.resized.is_connected(_sync_panel_shader_size):
		_panel.resized.disconnect(_sync_panel_shader_size)

func _on_screen_opened(_id: String) -> void:
	if UIManager.is_hud_blocked():
		_reset()

func _on_language_changed(_locale: String) -> void:
	if _panel.visible and is_instance_valid(_from_weapon) and is_instance_valid(_prev_weapon):
		_fill_rows(_from_weapon, _prev_weapon)

func _stop_fade() -> void:
	if _fade != null:
		_fade.kill()
		_fade = null

func _reset() -> void:
	_stop_fade()
	_prev_weapon = null
	_from_weapon = null
	if is_instance_valid(_hide_timer):
		_hide_timer.stop()
	if is_instance_valid(_panel):
		_panel.hide()

func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_panel.offset_left = -184
	_panel.offset_right = 184
	_panel.offset_top = 90
	_panel.visible = false
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.border_color = BRASS_DIM
	sb.border_width_left = 3
	sb.set_corner_radius_all(0)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	_panel.add_theme_stylebox_override("panel", sb)
	_apply_panel_shader()
	add_child(_panel)
	_panel.resized.connect(_sync_panel_shader_size)
	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 6)
	_panel.add_child(_rows_box)
	_hide_timer = Timer.new()
	_hide_timer.one_shot = true
	_hide_timer.wait_time = VISIBLE_TIME
	_hide_timer.timeout.connect(_hide)
	add_child(_hide_timer)

## One of the 2-3 key panels wired to the art pass's chamfered-panel shader
## (per scope). Panel height grows with row count, so rect_px is resynced
## on every resize rather than set once.
func _apply_panel_shader() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/ui_panel.gdshader")
	_panel.material = mat

func _sync_panel_shader_size() -> void:
	if _panel.material is ShaderMaterial:
		(_panel.material as ShaderMaterial).set_shader_parameter("rect_px", _panel.size)

## Вызывается WeaponManager-ом при смене оружия — сравнивает с предыдущим.
func on_weapon_switched(weapon: WeaponBase) -> void:
	if not is_inside_tree() or not is_instance_valid(weapon):
		_reset()
		return
	if is_instance_valid(_prev_weapon) and _prev_weapon != weapon:
		_from_weapon = _prev_weapon
		_show_compare(_from_weapon, weapon)
	_prev_weapon = weapon

func _show_compare(from_w: WeaponBase, to_w: WeaponBase) -> void:
	_stop_fade()
	_fill_rows(from_w, to_w)
	_panel.visible = true
	_panel.modulate.a = 1.0
	if not SettingsManager.get_setting("reduce_ui_motion", false):
		_fade = create_tween()
		_fade.tween_property(_panel, "modulate:a", 1.0, 0.15).from(0.0)
	_hide_timer.start(VISIBLE_TIME)

func _weapon_id(weapon: WeaponBase) -> StringName:
	return StringName(weapon.scene_file_path.get_file().get_basename().trim_prefix("weapon_"))

func _title(weapon: WeaponBase) -> String:
	return LocalizationManager.name_for("ITEM_", _weapon_id(weapon), String(weapon.weapon_name))

func _fill_rows(from_w: WeaponBase, to_w: WeaponBase) -> void:
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_theme_constant_override("separation", 6)
	_rows_box.add_child(title_row)
	_add_weapon_icon(title_row, from_w)
	var title := Label.new()
	title.text = _title(from_w) + "  ›  " + _title(to_w)
	title.add_theme_color_override("font_color", BONE_TEXT)
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_font_override("font", ThemeProvider.heading_font())
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	_add_weapon_icon(title_row, to_w)
	for row in _ROWS:
		_rows_box.add_child(_make_row(row[0], float(from_w.get(row[1])), float(to_w.get(row[1])), row[2]))

func _make_row(key: String, from_v: float, to_v: float, lower_is_better: bool) -> HBoxContainer:
	var hb := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = LocalizationManager.t(key)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
	lbl.add_theme_font_size_override("font_size", 14)
	hb.add_child(lbl)
	var ink := BONE_TEXT
	if from_v != to_v:
		ink = GOOD if (to_v < from_v) == lower_is_better else BAD
	hb.add_child(_value(_fmt(from_v), BONE_TEXT))
	var arrow := _value("›", BRASS_DIM)
	arrow.custom_minimum_size.x = 24
	arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	arrow.add_theme_font_override("font", ThemeProvider.heading_font())
	hb.add_child(arrow)
	hb.add_child(_value(_fmt(to_v), ink))
	return hb

func _value(text: String, ink: Color) -> Label:
	var cell := Label.new()
	cell.custom_minimum_size.x = 64
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cell.text = text
	cell.add_theme_font_override("font", ThemeProvider.mono_font())
	cell.add_theme_font_size_override("font_size", 14)
	cell.add_theme_color_override("font_color", ink)
	return cell

func _add_weapon_icon(parent: Node, weapon: WeaponBase) -> void:
	var id := String(_weapon_id(weapon))
	if not ProgressTracker.WEAPON_IDS.has(id):
		return
	# The render built for this screen.
	var path := "res://assets/textures/renders_v2/weapons/%s_render_256.webp" % id
	if not ResourceLoader.exists(path):
		return
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(20, 20)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.texture = load(path)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	parent.add_child(icon)

func _fmt(v: float) -> String:
	return str(v) if v != roundf(v) else str(int(v))

func _hide() -> void:
	_stop_fade()
	if not is_inside_tree() or SettingsManager.get_setting("reduce_ui_motion", false):
		_panel.hide()
		return
	_fade = create_tween()
	_fade.tween_property(_panel, "modulate:a", 0.0, 0.2)
	_fade.tween_callback(_panel.hide)
