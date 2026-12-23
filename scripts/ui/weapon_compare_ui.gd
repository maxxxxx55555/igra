extends CanvasLayer

## T13: сравнение оружия бок о бок — лучше=зелёный, хуже=красный (GDD §V.5 9.8 "сравнение оружия side-by-side").
## The card comes up only when it is asked for (_show_compare). A switch in play leaves the street clear,
## and the inventory's inspector shows the same rows (inventory_ui.gd).

const _Sheet := preload("res://scripts/ui/terminal_layout.gd")
const _ITEM_ICONS := preload("res://scripts/ui/item_icons.gd")
const PANEL := ThemeProvider.COLOR_BG_PANEL
const BRASS_DIM := ThemeProvider.COLOR_AMBER_DIM
const BONE_TEXT := ThemeProvider.COLOR_TEXT
const GOOD := UnslopThemeStyler.EMERALD
const BAD := ThemeProvider.COLOR_DANGER_TEXT
const VISIBLE_TIME := 3.0
## The card at 1:1, in canvas pixels. On a phone it grows with the HUD, up to what leaves the
## crosshair and the log button free.
const TOP: float = 90.0
const WIDTH: float = 368.0
const MAX_UNIT: float = 1.5
const MAX_SHARE: float = 0.4

## Shown, moved or gone: the HUD keeps its notice card clear of this one.
signal placed

## Строка: [i18n_key, поле WeaponBase для figure(), lower_is_better]
const ROWS := [
	["WEAPON_COMPARE_DAMAGE", "damage", false],
	["WEAPON_COMPARE_RATE", "fire_rate", false],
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
var _unit: float = 1.0

func _ready() -> void:
	layer = 15
	_build_ui()
	LocalizationManager.language_changed.connect(_on_language_changed)
	InventoryManager.restored.connect(_reset)
	EventBus.game_started.connect(_reset)
	EventBus.ui_screen_opened.connect(_on_screen_opened)
	get_viewport().size_changed.connect(_on_viewport_resized)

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
	var vp := get_viewport() if is_inside_tree() else null
	if is_instance_valid(vp) and vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.disconnect(_on_viewport_resized)
	if is_instance_valid(_hide_timer) and _hide_timer.timeout.is_connected(_hide):
		_hide_timer.timeout.disconnect(_hide)
	if is_instance_valid(_panel) and _panel.resized.is_connected(_sync_panel_shader_size):
		_panel.resized.disconnect(_sync_panel_shader_size)

func _on_screen_opened(_id: String) -> void:
	if UIManager.is_hud_blocked():
		_reset()

func _on_language_changed(_locale: String) -> void:
	_refill()

func _on_viewport_resized() -> void:
	_refill()

func _refill() -> void:
	if _panel.visible and is_instance_valid(_from_weapon) and is_instance_valid(_prev_weapon):
		_fill_rows(_from_weapon, _prev_weapon)

## The rectangle the card holds on the canvas; empty while it is hidden.
func card_rect() -> Rect2:
	return _panel.get_global_rect() if is_instance_valid(_panel) and _panel.visible else Rect2()

## The title already names both guns, so "Ready: <gun>" would only say it twice.
func says(message: String) -> bool:
	if not is_instance_valid(_panel) or not _panel.visible:
		return false
	for weapon: WeaponBase in [_from_weapon, _prev_weapon]:
		if is_instance_valid(weapon) and message == LocalizationManager.tf("WEAPON_READY", [String(weapon.weapon_name)]):
			return true
	return false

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
		placed.emit()

func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_panel.offset_top = TOP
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
	if _panel.visible:
		placed.emit()

## What a row is worth to the player: every pellet of a shell, and shots a second instead of the pause between two of them.
## What the gun does in these hands: skills and New Game Plus count as in weapon_base.gd. A critical hit is luck and stays out.
static func figure(weapon: WeaponBase, field: String) -> float:
	match field:
		"damage":
			var ranks := SkillTreeManager.get_skill_level(&"damage_boost_1") + SkillTreeManager.get_skill_level(&"damage_boost_2")
			return weapon.damage * weapon.pellets * (1.0 + 0.1 * ranks) * NewGamePlus.get_player_damage_multiplier()
		"fire_rate":
			return 1.0 / maxf(weapon.fire_rate * weapon._fire_rate_multiplier(), 0.01)
		"reload_time":
			return weapon.reload_time * weapon._reload_time_multiplier()
	return float(weapon.get(field))

static func fmt(v: float) -> String:
	return str(roundi(v)) if is_equal_approx(v, roundf(v)) else "%.1f" % v

## Вызывается WeaponManager-ом при смене оружия — запоминает пару для карточки.
func on_weapon_switched(weapon: WeaponBase) -> void:
	if not is_inside_tree() or not is_instance_valid(weapon):
		_reset()
		return
	if is_instance_valid(_prev_weapon) and _prev_weapon != weapon:
		_from_weapon = _prev_weapon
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
	placed.emit()

func _weapon_id(weapon: WeaponBase) -> StringName:
	return StringName(weapon.scene_file_path.get_file().get_basename().trim_prefix("weapon_"))

func _title(weapon: WeaponBase) -> String:
	return LocalizationManager.name_for("ITEM_", _weapon_id(weapon), String(weapon.weapon_name))

func _fill_rows(from_w: WeaponBase, to_w: WeaponBase) -> void:
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	var view := get_viewport().get_visible_rect().size
	_unit = clampf(_Sheet.sheet_scale(get_viewport()), 1.0, MAX_UNIT)
	var half := minf(WIDTH * _unit, view.x * MAX_SHARE) * 0.5
	_panel.offset_left = -half
	_panel.offset_right = half
	_panel.offset_top = TOP
	_panel.offset_bottom = TOP  # the rows set the height
	_rows_box.add_theme_constant_override("separation", roundi(4.0 * _unit))
	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_theme_constant_override("separation", 6)
	_rows_box.add_child(title_row)
	_add_weapon_icon(title_row, from_w)
	var title := Label.new()
	title.text = _title(from_w) + "  ›  " + _title(to_w)
	title.add_theme_color_override("font_color", BONE_TEXT)
	title.add_theme_font_size_override("font_size", _px(16.0))
	title.add_theme_font_override("font", ThemeProvider.heading_font())
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title)
	_add_weapon_icon(title_row, to_w)
	for row in ROWS:
		_rows_box.add_child(_make_row(row[0], figure(from_w, row[1]), figure(to_w, row[1]), row[2]))

func _px(base: float) -> int:
	return roundi(base * _unit)

func _make_row(key: String, from_v: float, to_v: float, lower_is_better: bool) -> HBoxContainer:
	var hb := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = LocalizationManager.t(key)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_color_override("font_color", ThemeProvider.COLOR_CAPTION_WHITE)
	lbl.add_theme_font_size_override("font_size", _px(14.0))
	hb.add_child(lbl)
	var ink := BONE_TEXT
	if from_v != to_v:
		ink = GOOD if (to_v < from_v) == lower_is_better else BAD
	hb.add_child(_value(fmt(from_v), BONE_TEXT))
	var arrow := _value("›", BRASS_DIM)
	arrow.custom_minimum_size.x = _px(24.0)
	arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	arrow.add_theme_font_override("font", ThemeProvider.heading_font())
	hb.add_child(arrow)
	hb.add_child(_value(fmt(to_v), ink))
	return hb

func _value(text: String, ink: Color) -> Label:
	var cell := Label.new()
	cell.custom_minimum_size.x = _px(56.0)
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cell.text = text
	cell.add_theme_font_override("font", ThemeProvider.mono_font())
	cell.add_theme_font_size_override("font_size", _px(14.0))
	cell.add_theme_color_override("font_color", ink)
	return cell

func _add_weapon_icon(parent: Node, weapon: WeaponBase) -> void:
	var id := String(_weapon_id(weapon))
	if not ProgressTracker.WEAPON_IDS.has(id):
		return
	# The same picture as on the quick bar: a gun has one face in the HUD.
	var art := _ITEM_ICONS.texture(StringName(id))
	if art == null:
		return
	var icon := TextureRect.new()
	# Wide enough to tell a pistol from a rifle; the old 20 px square was a dark smudge.
	icon.custom_minimum_size = Vector2(_px(52.0), _px(26.0))
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.texture = art
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	parent.add_child(icon)

func _hide() -> void:
	_stop_fade()
	if not is_inside_tree() or SettingsManager.get_setting("reduce_ui_motion", false):
		_panel.hide()
		placed.emit()
		return
	_fade = create_tween()
	_fade.tween_property(_panel, "modulate:a", 0.0, 0.2)
	_fade.tween_callback(func() -> void:
		_panel.hide()
		placed.emit())
